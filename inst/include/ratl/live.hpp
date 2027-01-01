#pragma once

#include <ratl/adapters.hpp>
#include <ratl/arrays.hpp>

#include <algotradelib/live>
#include <algotradelib/mock>

#include <Rcpp.h>

#include <algorithm>
#include <chrono>
#include <cstddef>
#include <cstdint>
#include <exception>
#include <functional>
#include <memory>
#include <optional>
#include <stdexcept>
#include <string>
#include <type_traits>
#include <unordered_map>
#include <utility>
#include <variant>
#include <vector>

namespace ratl {

/** How far each wait moves the mock market, and how often the loop reads it. */
inline constexpr std::chrono::minutes MARKET_STEP{15};

/** How long after its last bar a run may take to withdraw and account for its orders, in market time. */
inline constexpr std::chrono::hours SETTLE_WITHIN{24};

/** How often a wait looks for Ctrl-C, in real time. */
inline constexpr std::chrono::milliseconds INTERRUPT_EVERY{100};

/** Writes a line on stderr. A condition from writing it would jump over the run; none leaves R_ToplevelExec(). */
inline void print_stderr(const std::string& line) {
  const auto print = [](void* text) {
    REprintf("ratl: %s\n", static_cast<const char*>(text));
  };
  R_ToplevelExec(print, const_cast<char*>(line.c_str()));
}

/** Notes a wait before a read before the run is tried again. */
inline void note_start_wait(const std::string& what, const atl::live::StartWait& wait) {
  const auto why = wait.kind_ == atl::live::StartRead::TOKEN ? "the broker's one access token a minute" : "its rate";
  print_stderr(what + " was refused for " + why + "; reading again in " + std::to_string(wait.wait_.count()) + " s");
}

/** Another's order resting on a run's symbol when it ended. */
struct OpenOrder {
  std::string symbol, side, order_id;
  atl::Decimal64 quantity;
  std::optional<atl::Decimal64> limit;
};

/** What a run left, in plain types for the R side. */
struct TradeResult {
  std::string ending;
  bool market_read{false}; // the orders, fills, cash and positions: the mock market's
  std::vector<std::int64_t> order_time, fill_time;
  std::vector<std::string> order_symbol, order_side, order_id, order_status;
  std::vector<std::string> fill_symbol, fill_side, fill_order_id;
  std::vector<double> order_quantity, fill_quantity, fill_price, fill_commission, fill_tax;
  std::size_t refused{0};
  std::optional<double> cash; // a broker's only with a run budget
  std::string currency;
  std::vector<std::pair<std::string, double>> positions;
  std::vector<OpenOrder> open_orders;
};

/** The result as `TradeResult`'s fields; NULL where no market was read. */
inline Rcpp::List to_list(const TradeResult& r) {
  using Rcpp::_;
  Rcpp::List d;
  d["ending"] = r.ending;
  d["fills"] = R_NilValue;
  d["orders"] = R_NilValue;
  d["refused"] = r.refused;
  d["cash"] = R_NilValue;
  d["positions"] = R_NilValue;
  if (r.cash) {
    d["cash"] = *r.cash;
  }
  if (r.market_read) {
    d["fills"] = Rcpp::DataFrame::create(
      _["time"] = times(r.fill_time), _["symbol"] = r.fill_symbol, _["side"] = r.fill_side,
      _["order_id"] = r.fill_order_id, _["quantity"] = array(r.fill_quantity), _["price"] = array(r.fill_price),
      _["commission"] = array(r.fill_commission), _["tax"] = array(r.fill_tax)
    );
    d["orders"] = Rcpp::DataFrame::create(
      _["time"] = times(r.order_time), _["symbol"] = r.order_symbol, _["side"] = r.order_side,
      _["order_id"] = r.order_id, _["quantity"] = array(r.order_quantity), _["status"] = r.order_status
    );
    std::vector<std::string> symbols;
    std::vector<double> held;
    for (const auto& [symbol, quantity] : r.positions) {
      symbols.push_back(symbol);
      held.push_back(quantity);
    }
    Rcpp::NumericVector positions = array(held);
    positions.names() = Rcpp::wrap(symbols);
    d["positions"] = positions;
  }
  std::vector<std::string> symbol, side, order_id;
  std::vector<double> quantity, limit;
  for (const auto& order : r.open_orders) {
    symbol.push_back(order.symbol);
    side.push_back(order.side);
    order_id.push_back(order.order_id);
    quantity.push_back(to_double(order.quantity));
    limit.push_back(order.limit ? to_double(*order.limit) : NA_REAL);
  }
  d["open_orders"] = Rcpp::DataFrame::create(
    _["symbol"] = symbol, _["side"] = side, _["order_id"] = order_id, _["quantity"] = quantity, _["limit"] = limit
  );
  d["currency"] = r.currency;
  return d;
}

/** The first R error, interrupt or other jump of a run, which withdraws it; at a broker Ctrl-C is the normal stop. */
class Failure {
public:
  /** @param poll At a broker, `Handlers::poll`; none on the mock. */
  explicit Failure(atl::runner::StopSource& stop, SEXP poll = R_NilValue) : stop_(&stop), poll_(poll) {}

  bool at_broker() const noexcept {
    return poll_ != R_NilValue;
  }

  bool raised() const noexcept {
    return error_ != nullptr;
  }

  bool interrupted() const noexcept {
    return interrupted_;
  }

  void request_stop() noexcept {
    stop_->request(atl::runner::StopIntent::WITHDRAW);
  }

  void keep(std::exception_ptr error) {
    request_stop();
    if (!error_) {
      error_ = std::move(error);
    }
  }

  /** Whether a handler's answer ends the run: R's `at_broker()` gives NULL unless it failed or met Ctrl-C. */
  bool ended_by(SEXP answer) noexcept {
    if (!at_broker() || answer == R_NilValue) {
      return false;
    }
    interrupt();
    return true;
  }

  /** Ctrl-C in a call that has already said so. */
  void interrupt() noexcept {
    interrupted_ = true;
    request_stop();
  }

  /** From here orders may be open: what stops the run is kept, no longer raised. */
  void begin() noexcept {
    begun_ = true;
  }

  bool begun() const noexcept {
    return begun_;
  }

  /** Looks for Ctrl-C and keeps it, until the run is ending. */
  void check_signals() {
    if (raised() || interrupted()) {
      return;
    }
    try {
      if (at_broker()) {
        ended_by(Rcpp::Rcpp_fast_eval(poll_, R_GlobalEnv));
      } else {
        Rcpp::checkUserInterrupt();
      }
    } catch (const Rcpp::internal::InterruptedException&) {
      keep(std::current_exception());
    } catch (const Rcpp::LongjumpException&) {
      keep(std::current_exception());
    }
  }

  [[noreturn]] void raise(const std::string& note) {
    if (!note.empty()) {
      print_stderr(note);
    }
    std::rethrow_exception(error_);
  }

private:
  atl::runner::StopSource* stop_;
  SEXP poll_;
  std::exception_ptr error_;
  bool interrupted_{false};
  bool begun_{false};
};

/** Prices each target as a limit `offset` from its symbol's last close, on the instrument's grid, as atls does. */
class TargetPricing {
public:
  /** @throws std::invalid_argument unless `offset` is none, or at least 0 and below 0.3. */
  explicit TargetPricing(const std::optional<std::string>& offset) {
    if (!offset) {
      return;
    }
    pricing_ = atl::strategy::OffsetPricing::of(atl::Decimal64::parse(*offset));
    if (!pricing_) {
      throw std::invalid_argument("limit_offset is at least 0 and below 0.3");
    }
  }

  /** Keeps a completed bar's close as its symbol's basis. */
  void saw(const atl::strategy::BarEvent& event) {
    if (pricing_) {
      closes_[event.instrument_.symbol_] = event.bar_.close_;
    }
  }

  /** Sets a target's limit, but not where it equals the position. @return False after counting a refusal. */
  template <class Ctx>
  bool price(Ctx& ctx, atl::strategy::TargetPosition& target) {
    if (!pricing_) {
      return true;
    }
    const auto net = ctx.portfolio().net_quantity_of(target.instrument_);
    const auto side = net ? atl::strategy::OffsetPricing::side_of(*net, target.target_quantity_) : std::nullopt;
    if (net && !side) {
      return true;
    }
    const auto close = closes_.find(target.instrument_.symbol_);
    if (side && close != closes_.end()) {
      const auto* instrument = ctx.find_instrument(target.instrument_);
      atl::strategy::PricingRefusal refusal{};
      target.limit_ = pricing_->limit(*side, close->second, instrument ? &instrument->price_rule_ : nullptr, refusal);
    }
    if (target.limit_ && target.limit_->value().coefficient() > 0) {
      return true;
    }
    ++refused_;
    return false;
  }

  std::size_t refused() const noexcept {
    return refused_;
  }

private:
  std::optional<atl::strategy::OffsetPricing> pricing_;
  std::unordered_map<std::string, atl::Decimal64> closes_;
  std::size_t refused_{0};
};

/** The account as a handler reads it; live, the library states buying power and leaves `cash_in` empty. */
template <class Portfolio>
struct LiveAccount {
  const Portfolio& portfolio;

  std::optional<atl::Decimal64> net_quantity_of(const atl::InstrumentId& id) const {
    return portfolio.net_quantity_of(id);
  }

  std::optional<atl::Decimal64> cash_in(const atl::Currency& currency) const {
    return portfolio.buying_power_in(currency);
  }
};

/** The library's context, holding a handler's targets and orders back until the handler has returned. */
template <class Ctx>
struct DeferredContext {
  Ctx& ctx;
  std::vector<std::variant<atl::strategy::TargetPosition, atl::strategy::OrderIntent>> stated; // in call order

  void submit(atl::strategy::TargetPosition target) {
    stated.emplace_back(std::move(target));
  }

  void submit(atl::strategy::OrderIntent intent) {
    stated.emplace_back(std::move(intent));
  }

  auto portfolio() const {
    return LiveAccount<std::decay_t<decltype(ctx.portfolio())>>{ctx.portfolio()};
  }

  auto now() const {
    return ctx.now();
  }

  const atl::Instrument* find_instrument(const atl::InstrumentId& id) const {
    return ctx.find_instrument(id);
  }
};

/** `Adapter` in a live run: calls nothing once the run has failed. */
template <class Adapter>
struct LiveLifecycle {
  static constexpr bool reads_bar_history = false;

  Adapter adapter;
  Failure* failure;
  TargetPricing* pricing;
  TimePoint first_trading_end;

  template <class Ctx>
  void on_start(Ctx& ctx) {
    call(ctx, [&](auto& deferred) {
      return adapter.on_start(deferred);
    });
  }

  template <class Ctx>
  void on_stop(Ctx& ctx) {
    call(ctx, [&](auto& deferred) {
      return adapter.on_stop(deferred);
    });
  }

protected:
  template <class Ctx, class Handler>
  void call(Ctx& ctx, Handler handler, bool sends = true) {
    if (failure->at_broker()) {
      failure->check_signals();
    }
    if (failure->raised() || failure->interrupted()) {
      return;
    }
    DeferredContext<Ctx> deferred{ctx, {}};
    try {
      if (failure->ended_by(handler(deferred))) {
        return;
      }
    } catch (const Rcpp::LongjumpException&) {
      failure->keep(std::current_exception());
      return;
    }
    if (!sends) {
      return;
    }
    for (auto& instruction : deferred.stated) {
      auto* target = std::get_if<atl::strategy::TargetPosition>(&instruction);
      if (target != nullptr && !pricing->price(ctx, *target)) {
        continue;
      }
      std::visit(
        [&ctx](auto& one) {
          ctx.submit(std::move(one));
        },
        instruction
      );
    }
  }
};

struct LiveOnBar : LiveLifecycle<ROnBar> {
  template <class Ctx>
  void on_bar(Ctx& ctx, const atl::strategy::BarEvent& event) {
    pricing->saw(event);
    const auto handler = [&](auto& deferred) {
      return adapter.on_bar(deferred, event);
    };
    call(ctx, handler, first_trading_end <= event.period_end_);
  }
};

struct LiveOnBars : LiveLifecycle<ROnBars> {
  template <class Ctx>
  void on_bars(Ctx& ctx, const atl::strategy::BarSlice& slice) {
    for (const auto& bar : slice.bars_) {
      pricing->saw(bar);
    }
    const auto handler = [&](auto& deferred) {
      return adapter.on_bars(deferred, slice);
    };
    call(ctx, handler, first_trading_end <= slice.period_end_);
  }
};

/** The mock market's clock, which stops the run after its last bar and on Ctrl-C. */
class TradeClock : public atl::mock::MarketClock {
public:
  TradeClock(atl::mock::Market& market, TimePoint last_bar, Failure& failure)
  : MarketClock(market), last_bar_(last_bar), failure_(&failure) {}

  void wait_for(std::chrono::nanoseconds duration) {
    const auto left = last_bar_ + SETTLE_WITHIN - now();
    if (left <= left.zero()) {
      throw std::runtime_error("its orders were not accounted for within a day of the last bar");
    }
    MarketClock::wait_for(std::min<std::chrono::nanoseconds>(duration, left));
    if (last_bar_ + MARKET_STEP <= now()) {
      failure_->request_stop();
    }
    check_interrupt();
  }

private:
  void check_interrupt() {
    const auto real = std::chrono::steady_clock::now();
    if (failure_->raised() || real - checked_ < INTERRUPT_EVERY) {
      return;
    }
    checked_ = real;
    failure_->check_signals();
  }

  TimePoint last_bar_;
  Failure* failure_;
  std::chrono::steady_clock::time_point checked_{std::chrono::steady_clock::now()};
};

/** How a run ended, for a person. */
inline std::string ending_text(const atl::live::RunResult& result) {
  using End = atl::live::RunEnd;
  const auto name = [&]() -> std::string {
    switch (result.end_) {
      case End::CLEAN:
        return "clean";
      case End::RECOVERY_HALTED:
        return "the journal could not be used";
      case End::REFERENCE_UNREADABLE:
        return "an instrument could not be read";
      case End::LOCAL_FAILURE:
        return "the run halted itself, usually because its journal could not be written";
      case End::LOOP_ABANDONED:
        return "the broker's reads kept failing";
      case End::CLOSING_INCOMPLETE:
        return "not every order could be withdrawn";
      case End::OWED_ORDER:
      case End::OWED_AT_END:
        return "an order is not accounted for";
      case End::NOT_STARTED:
        return "not started";
      default:
        return "the run did not finish";
    }
  }();
  return result.detail_.empty() ? name : name + ": " + result.detail_;
}

/** How many instructions the run's checks or the broker refused. */
inline std::size_t refused_in(const atl::runner::LoopReport& report) {
  return report.orders_unbuildable_ + report.orders_guard_refused_ + report.orders_binding_refused_ +
    report.orders_broker_refused_ + report.stop_handler_refused_;
}

inline const char* side_text(atl::OrderSide side) {
  return side == atl::OrderSide::BUY ? "buy" : "sell";
}

inline const char* order_status_text(atl::OrderStatus status) {
  switch (status) {
    case atl::OrderStatus::FILLED:
      return "filled";
    case atl::OrderStatus::CANCELED:
      return "canceled";
    default:
      return "open";
  }
}

inline TradeResult trade_result_of(const atl::mock::Market& market, std::string ending, std::size_t refused) {
  TradeResult out;
  out.market_read = true;
  out.ending = std::move(ending);
  out.refused = refused;
  for (const auto& order : market.order_history({}).orders_) {
    const std::string side = side_text(order.side_);
    out.order_time.push_back(to_ns(*order.ordered_at_));
    out.order_symbol.push_back(order.instrument_.symbol_);
    out.order_side.push_back(side);
    out.order_id.push_back(order.order_id_);
    out.order_quantity.push_back(to_double(order.quantity_));
    out.order_status.emplace_back(order_status_text(order.status_));
    if (order.status_ != atl::OrderStatus::FILLED) {
      continue;
    }
    const auto& fill = order.execution_;
    out.fill_time.push_back(to_ns(*fill.filled_at_));
    out.fill_symbol.push_back(order.instrument_.symbol_);
    out.fill_side.push_back(side);
    out.fill_order_id.push_back(order.order_id_);
    out.fill_quantity.push_back(to_double(fill.filled_quantity_));
    out.fill_price.push_back(to_double(*fill.average_filled_price_));
    out.fill_commission.push_back(to_double(fill.commission_->amount_));
    out.fill_tax.push_back(to_double(fill.tax_->amount_));
  }
  const auto cash = market.cash();
  out.cash = to_double(cash.amount_);
  out.currency = cash.currency_.str();
  const auto holdings = market.holdings();
  if (!holdings) {
    throw std::runtime_error("the final positions could not be read: " + holdings.error().message_);
  }
  for (const auto& row : holdings.value().positions_) {
    out.positions.emplace_back(row.instrument_.symbol_, to_double(row.quantity_));
  }
  return out;
}

/** A run's hooks: reference reads tried again, the cancels refused as another's at the stop, and the run's cash. */
template <class Others>
struct RunHooks : atl::live::RunHooks {
  Failure& failure;
  atl::live::StartBudget* budget; // none: one read
  Others& refused_as_others;
  std::optional<double>& cash;
  std::string& interrupted_at; // the symbol whose reference read was stopped
  std::string& owed; // the orders owed at the end

  template <class Market, class Clock>
  auto reference(Market& market, const atl::InstrumentId& id, Clock& clock) {
    const auto read = [&market, &id] {
      return market.instrument(id);
    };
    if (budget == nullptr) {
      return read();
    }
    const auto note = [&id](const atl::live::StartWait& wait) {
      note_start_wait("reference data for " + id.symbol_, wait);
    };
    const auto stopped = [this] {
      return failure.interrupted() || failure.raised();
    };
    auto answer = atl::live::read_at_start(read, clock, note, *budget, atl::live::StartRetries{}, stopped);
    if (answer.refused_ == atl::live::StartRead::INTERRUPTED) {
      interrupted_at = id.symbol_;
    }
    return std::move(answer.answer_);
  }

  template <class Runner>
  std::size_t others(Runner& runner) {
    return refused_as_others(runner);
  }

  template <class Runner>
  void ended(Runner& runner, const atl::live::RunResult&) {
    if (const auto booked = runner.run_cash()) {
      cash = to_double(booked->amount_);
    }
    for (const auto& one : runner.obligations()) {
      owed += std::string(owed.empty() ? "" : ", ") + side_text(one.side_) + " " + one.quantity_.str() + " " +
        one.instrument_.symbol_ +
        (one.order_id_.empty() ? " (journal id " + one.journal_id_ : " (order id " + one.order_id_) + ")";
    }
  }
};

/** How `trade_live` ended. */
struct LiveEnd {
  std::string ending;
  std::size_t refused{0};
  std::optional<double> cash; // a budgeted run's, as last booked
};

/** The loop's note on a final phase it could not establish, or "". */
inline std::string phase_note_in(const atl::runner::LoopReport& report) {
  for (const auto& note : report.notes_) {
    if (note.rfind("the market phase ", 0) == 0) {
      return note;
    }
  }
  return "";
}

/**
 * Runs `live::trade`: a stop withdraws the run's orders, and the run confirms them.
 * @param market_budget The market session's start waits; none: a reference is read once.
 * @param others Called with the runner at the stop: how many cancels were refused as another's.
 * @param left Text for an unclean ending's message: what the run left.
 * @param phase_note Whether to write the loop's final-phase note on stderr; none: never.
 * @throws What stopped the strategy, or for an unclean ending.
 */
template <class Session, class Market, class Clock, class Others, class Rests, class Left>
LiveEnd trade_live(
  Handlers& handlers, Failure& failure, TargetPricing& pricing, TimePoint first_trading_end, Session& session,
  Market& market, atl::runner::FileJournal& journal, const atl::live::RunSettings& run, atl::runner::StopSource& stop,
  Clock clock, atl::live::StartBudget* market_budget, Others others, Rests nothing_rests, const std::string& what,
  Left left, const std::function<bool()>& phase_note = {}
) {
  LiveEnd out;
  std::string unclean;
  std::string note;
  std::string interrupted_at;
  std::string owed;
  const auto steps = [&](auto adapter) {
    RunHooks<Others> hooks{{}, failure, market_budget, others, out.cash, interrupted_at, owed};
    return atl::live::trade(session, market, journal, std::move(adapter), run, stop, clock, nothing_rests, hooks);
  };
  try {
    auto result = handlers.takes_bar() ?
      steps(LiveOnBar{{ROnBar{{&handlers}}, &failure, &pricing, first_trading_end}}) :
      steps(LiveOnBars{{ROnBars{{&handlers}}, &failure, &pricing, first_trading_end}});
    // Stopped while a reference read waited: the normal stop, unless recovery left an order owed.
    if (!interrupted_at.empty() && failure.interrupted()) {
      result.end_ = owed.empty() ? atl::live::RunEnd::CLEAN : atl::live::RunEnd::OWED_AT_END;
      result.detail_ = "stopped while reference data for " + interrupted_at + " waited to be read again" +
        (owed.empty() ? "" : "; owed: " + owed);
    }
    out.ending = ending_text(result);
    if (const auto& report = result.report_) {
      out.refused = refused_in(*report);
      note = phase_note_in(*report);
    }
    if (result.end_ != atl::live::RunEnd::CLEAN) {
      unclean = out.ending;
    }
  } catch (const std::exception& error) {
    unclean = error.what();
  } catch (...) {
    unclean = "an unknown error";
  }
  if (!note.empty() && phase_note && phase_note()) {
    print_stderr(note);
  }
  if (!unclean.empty()) {
    unclean = what + " did not end cleanly: " + unclean + left();
  }
  if (failure.raised()) {
    failure.raise(unclean);
  }
  if (!unclean.empty()) {
    throw std::runtime_error(unclean);
  }
  out.refused += pricing.refused();
  return out;
}

/** Trades daily bars on a new mock market until they end. */
inline TradeResult trade(
  const Rcpp::List& strategy, const std::vector<Series>& data, const Settings& settings, int warmup,
  const std::string& journal_path, const std::optional<std::string>& limit_offset
) {
  TargetPricing pricing(limit_offset);
  const auto currency = currency_of(settings);
  std::unordered_map<std::string, atl::InstrumentId> ids;
  std::vector<atl::BarSeries> bars;
  std::vector<atl::Instrument> instruments;
  std::vector<TimePoint> ends;
  atl::live::RunSettings run;
  for (const auto& series : data) {
    instruments.push_back(instrument_of(settings, series.symbol));
    const auto& id = instruments.back().id_;
    ids.emplace(series.symbol, id);
    run.universe_.push_back(id);
    ends.insert(ends.end(), series.ends.begin(), series.ends.end());
    atl::BarSeries listed;
    listed.instrument_ = id;
    listed.interval_ = series.interval;
    listed.stamp_ = series.stamp;
    listed.currency_ = currency;
    listed.bars_ = series.bars;
    bars.push_back(std::move(listed));
  }
  std::sort(ends.begin(), ends.end());
  ends.erase(std::unique(ends.begin(), ends.end()), ends.end());
  if (warmup < 0 || ends.size() <= static_cast<std::size_t>(warmup)) {
    throw std::invalid_argument(
      "warmup is 0 or more and leaves a period to trade; the data has " + std::to_string(ends.size())
    );
  }

  Handlers handlers(strategy, std::move(ids), currency);
  handlers.check();
  atl::mock::MarketSettings market_settings;
  market_settings.cash_ = atl::Money{cash_of(settings), currency};
  market_settings.start_ = ends[static_cast<std::size_t>(warmup)];
  market_settings.fills_ = fill_model_of(settings);
  market_settings.session_ = session_of(settings);
  atl::mock::Market mock(std::move(bars), market_settings, std::move(instruments));
  atl::BlockingSession<atl::mock::MockClient> session(
    std::make_shared<atl::mock::MockClient>(mock), atl::mock::MockAccount{}
  );

  run.limits_.permitted_phases_ = std::nullopt;
  run.limits_.enforce_buying_power_ = true;
  run.schedule_.tick_ = MARKET_STEP;
  run.schedule_.bars_ = MARKET_STEP;
  run.schedule_.holdings_ = MARKET_STEP;
  run.schedule_.working_orders_ = MARKET_STEP;
  run.schedule_.buying_power_ = MARKET_STEP;
  run.bar_count_ = warmup + 1;
  run.window_ = market_settings.session_;
  run.country_ = market_of(settings).market_.country_;
  run.currency_ = currency;

  // Opened first, so the check is made under the journal's own lock.
  atl::runner::FileJournal journal(journal_path, "mock:ratl");
  if (!journal.open()) {
    throw std::invalid_argument(journal.rejection());
  }
  const auto& held = journal.replay();
  if (!held.entries_.empty() || !held.intact() || !journal.repaired().empty()) {
    throw std::invalid_argument("the journal at " + journal_path + " already holds a run; a mock run starts a new one");
  }

  atl::runner::StopSource stop;
  Failure failure(stop);
  auto ended = trade_live(
    handlers, failure, pricing, market_settings.start_, session, session, journal, run, stop,
    TradeClock(mock, ends.back(), failure), nullptr,
    [](const auto&) {
      return std::size_t{0};
    },
    [&mock] {
      return mock.working_orders().orders_.empty();
    },
    "the mock run",
    [&journal_path] {
      return " (journal: " + journal_path + ")";
    }
  );
  return trade_result_of(mock, std::move(ended.ending), ended.refused);
}

} // namespace ratl
