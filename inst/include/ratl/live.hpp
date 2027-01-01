#pragma once

#include <ratl/adapters.hpp>
#include <ratl/arrays.hpp>

#include <algotradelib/bindings>

#include <Rcpp.h>

#include <cstddef>
#include <exception>
#include <limits>
#include <optional>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

namespace ratl {

/** The result as `TradeResult`'s fields; NULL where no market was read. */
inline Rcpp::List to_list(const TradeResult& r) {
  using Rcpp::_;
  Rcpp::List d;
  d["ending"] = r.ending_;
  d["fills"] = R_NilValue;
  d["orders"] = R_NilValue;
  d["refused"] = r.refused_;
  d["cash"] = R_NilValue;
  d["positions"] = R_NilValue;
  if (r.cash_) {
    d["cash"] = *r.cash_;
  }
  if (r.market_read_) {
    d["fills"] = Rcpp::DataFrame::create(
      _["time"] = times(r.fill_time_), _["symbol"] = r.fill_symbol_, _["side"] = r.fill_side_,
      _["order_id"] = r.fill_order_id_, _["quantity"] = array(r.fill_quantity_), _["price"] = array(r.fill_price_),
      _["commission"] = array(r.fill_commission_), _["tax"] = array(r.fill_tax_)
    );
    d["orders"] = Rcpp::DataFrame::create(
      _["time"] = times(r.order_time_), _["symbol"] = r.order_symbol_, _["side"] = r.order_side_,
      _["order_id"] = r.order_id_, _["quantity"] = array(r.order_quantity_), _["status"] = r.order_status_
    );
    std::vector<std::string> symbols;
    std::vector<double> held;
    for (const auto& [symbol, quantity] : r.positions_) {
      symbols.push_back(symbol);
      held.push_back(quantity);
    }
    Rcpp::NumericVector positions = array(held);
    positions.names() = Rcpp::wrap(symbols);
    d["positions"] = positions;
  }
  std::vector<std::string> symbol, side, order_id;
  std::vector<double> quantity, limit;
  for (const auto& order : r.open_orders_) {
    symbol.push_back(order.symbol_);
    side.push_back(order.side_);
    order_id.push_back(order.order_id_);
    quantity.push_back(to_double(order.quantity_));
    limit.push_back(order.limit_ ? to_double(*order.limit_) : NA_REAL);
  }
  d["open_orders"] = Rcpp::DataFrame::create(
    _["symbol"] = symbol, _["side"] = side, _["order_id"] = order_id, _["quantity"] = quantity, _["limit"] = limit
  );
  d["currency"] = r.currency_;
  return d;
}

/** What a live run takes from R, and the run's first R error, interrupt or other jump. */
class LiveRun : public Package {
public:
  /** pyatl's, so that one account has one run, whichever language started it. */
  static constexpr const char* lock_folder = "pyatl";
  static constexpr const char* lock_holders = "ratl or pyatl";
  /** cmdatl's, so that one key has one token on the computer. */
  static constexpr const char* cache_folder = "cmdatl";
  static constexpr const char* stopped_by = "stopped";
  static constexpr const char* login_function = "login";

  /** On the mock, where Ctrl-C is a failure. */
  LiveRun() = default;

  /** At a broker, where Ctrl-C is the normal stop. @param handlers Of R's `at_broker()`. */
  explicit LiveRun(Handlers& handlers) : handlers_(&handlers), poll_(handlers.poll), start_poll_(handlers.start_poll) {
    handlers.guard_arguments = true;
  }

  /** A condition from writing the line would jump over the run; none leaves R_ToplevelExec(). */
  static void print(const std::string& line) {
    const auto print = [](void* text) {
      REprintf("ratl: %s\n", static_cast<const char*>(text));
    };
    R_ToplevelExec(print, const_cast<char*>(line.c_str()));
  }

  /** The document ratl's `stored()` gives, or none. @throws std::runtime_error for what it says instead. */
  static std::optional<std::string> stored_login(const std::string& name) {
    const Rcpp::List answer = Rcpp::Function("stored", "ratl")(name);
    if (!Rf_isNull(answer["problem"])) {
      throw std::runtime_error(Rcpp::as<std::string>(answer["problem"]));
    }
    return Rf_isNull(answer["document"]) ? std::nullopt : std::optional(Rcpp::as<std::string>(answer["document"]));
  }

  atl::runner::StopSource& stop() noexcept {
    return stop_;
  }

  bool raised() const noexcept {
    return error_ != nullptr;
  }

  bool interrupted() const noexcept {
    return interrupted_;
  }

  void keep(std::exception_ptr error) {
    stop_.request(atl::runner::StopIntent::WITHDRAW);
    if (!error_) {
      error_ = std::move(error);
    }
  }

  /** Ctrl-C in a call that has already said so. */
  void interrupt() noexcept {
    interrupted_ = true;
    stop_.request(atl::runner::StopIntent::WITHDRAW);
  }

  /** Looks for Ctrl-C before the run, where it ends the start as it is, and so does an error. */
  void check_start() const {
    Rcpp::Rcpp_fast_eval(start_poll_, R_GlobalEnv);
  }

  void before_login() const {
    handlers_->check();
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

  /** Calls `handler`, and nothing once the run has failed. */
  template <class Handler>
  bool call(Handler handler) {
    if (at_broker()) {
      check_signals();
    }
    if (raised() || interrupted()) {
      return false;
    }
    try {
      return !ended_by(handler());
    } catch (const Rcpp::LongjumpException&) {
      keep(std::current_exception());
      return false;
    }
  }

  template <class Body>
  static decltype(auto) released(Body body) {
    return body();
  }

  [[noreturn]] void raise(const std::string& note) {
    if (!note.empty()) {
      print(note);
    }
    std::rethrow_exception(error_);
  }

private:
  bool at_broker() const noexcept {
    return poll_ != R_NilValue;
  }

  /** Whether a handler's answer ends the run: R's `at_broker()` gives NULL unless it failed or met Ctrl-C. */
  bool ended_by(SEXP answer) noexcept {
    if (!at_broker() || answer == R_NilValue) {
      return false;
    }
    interrupt();
    return true;
  }

  atl::runner::StopSource stop_;
  Handlers* handlers_{nullptr}; // none on the mock
  SEXP poll_{R_NilValue}, start_poll_{R_NilValue};
  std::exception_ptr error_;
  bool interrupted_{false};
  bool begun_{false};
};

/** Trades daily bars on a new mock market until they end. @param strategy As `make_replay`'s. */
inline TradeResult trade(
  const Rcpp::List& strategy, const std::vector<Series>& data, const Settings& settings, int warmup,
  const std::string& journal_path, const std::optional<std::string>& limit_offset
) {
  TargetPricing(limit_offset).read(); // before the warm-up is checked
  Handlers handlers(strategy, ids_of(settings, data), currency_of(settings));
  LiveRun run;
  return hold_back<ROnBar, ROnBars>(handlers, run, limit_offset, [&](auto held) {
    return atl::bindings::trade(std::move(held), run, data, settings, warmup, journal_path);
  });
}

/** @brief `BrokerRun` from what R's `trade()` gives, but for `broker`; NULL and an empty list are none. */
inline BrokerRun broker_run(
  const Rcpp::Nullable<std::string>& env, const std::vector<std::string>& symbols, const std::string& interval,
  const std::string& journal, SEXP warmup, const Rcpp::List& amounts, SEXP max_orders_per_minute,
  const std::string& lock_folder
) {
  constexpr int most = std::numeric_limits<int>::max();
  BrokerRun asked;
  asked.interval_ = interval;
  asked.journal_ = journal;
  if (env.isNotNull()) {
    asked.env_ = Rcpp::as<std::string>(env.get());
  }
  asked.symbols_ = symbols;
  asked.warmup_ = static_cast<int>(whole_of(warmup, "warmup", most));
  if (amounts.size() > 0) {
    const std::vector<std::string> names = amounts.names();
    for (std::size_t i = 0; i < names.size(); ++i) {
      asked.amounts_[names[i]] = Rcpp::as<std::string>(amounts[i]);
    }
  }
  if (!Rf_isNull(max_orders_per_minute)) {
    const auto orders = whole_of(max_orders_per_minute, "max_orders_per_minute", most);
    if (orders < 0) {
      throw std::invalid_argument("max_orders_per_minute is 0 or more");
    }
    asked.max_orders_per_minute_ = static_cast<std::size_t>(orders);
  }
  asked.lock_folder_ = lock_folder;
  return asked;
}

/**
 * @brief Calls `trade` with the strategy held back and its `LiveRun`, for a run at a broker.
 *
 * The handlers are made before any lock: an R error while they are made would jump over one.
 */
template <class Trade>
TradeResult at_market(
  const Rcpp::List& strategy, const atl::BrokerMarket& market, const BrokerRun& asked, Trade trade
) {
  Handlers handlers(strategy, ids_of(market, asked.symbols_), atl::Currency(std::string(market.currency_)));
  LiveRun run(handlers);
  return hold_back<ROnBar, ROnBars>(handlers, run, asked.amount("limit_offset"), [&](auto held) {
    return trade(std::move(held), run);
  });
}

/** @brief Trades at a built-in broker until a stop. **This places orders.** */
inline TradeResult trade_at_broker(const Rcpp::List& strategy, const BrokerRun& asked) {
  return at_broker(asked.broker_, [&](auto tag) {
    using Client = typename decltype(tag)::type;
    return at_market(strategy, *SetupOf<Client>::market, asked, [&asked](auto held, LiveRun& run) {
      return trade_at<Client>(std::move(held), run, asked);
    });
  });
}

} // namespace ratl
