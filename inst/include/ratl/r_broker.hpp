#pragma once

#include <ratl/live.hpp>

#include <algotradelib/adapter>
#include <algotradelib/broker>
#include <algotradelib/live>

#include <Rcpp.h>

#include <array>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <exception>
#include <functional>
#include <memory>
#include <optional>
#include <stdexcept>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace ratl {

/** @brief A checked answer's vectors by name, one value a row. Once `work_out()` has seen them, reading allocates nothing. */
class Fields {
public:
  explicit Fields(SEXP list) : list_(list) {}

  SEXP operator[](const char* name) const {
    const SEXP names = Rf_getAttrib(list_, R_NamesSymbol);
    for (R_xlen_t i = 0; i < Rf_xlength(names); ++i) {
      if (std::strcmp(CHAR(STRING_ELT(names, i)), name) == 0) {
        return VECTOR_ELT(list_, i);
      }
    }
    throw std::logic_error(std::string("there is no ") + name);
  }

  R_xlen_t rows(const char* name) const {
    return Rf_xlength((*this)[name]);
  }

  std::string text(const char* name, R_xlen_t row = 0) const {
    return CHAR(STRING_ELT((*this)[name], row));
  }

  bool flag(const char* name, R_xlen_t row = 0) const {
    return LOGICAL_RO((*this)[name])[row] != 0;
  }

  atl::Decimal64 amount(const char* name, R_xlen_t row = 0) const {
    const auto stated = text(name, row);
    try {
      return atl::Decimal64::parse(stated);
    } catch (const std::exception& error) {
      throw std::invalid_argument(std::string(name) + " '" + stated + "': " + error.what());
    }
  }

  std::optional<atl::Decimal64> optional_amount(const char* name, R_xlen_t row = 0) const {
    return STRING_ELT((*this)[name], row) == NA_STRING ? std::nullopt : std::optional(amount(name, row));
  }

  std::optional<TimePoint> time(const char* name, R_xlen_t row) const {
    const double seconds = REAL_RO((*this)[name])[row];
    if (std::isnan(seconds)) {
      return std::nullopt;
    }
    const std::chrono::microseconds micros(std::llround(seconds * 1e6));
    return TimePoint{std::chrono::duration_cast<TimePoint::duration>(micros)};
  }

private:
  SEXP list_;
};

/** @brief Works out what R has left for later, as in `as.character(1:8)`, where it can still fail. */
inline void work_out(SEXP answer) {
  if (TYPEOF(answer) == VECSXP) {
    for (R_xlen_t i = 0; i < Rf_xlength(answer); ++i) {
      work_out(VECTOR_ELT(answer, i));
    }
  } else if (Rf_isVectorAtomic(answer)) {
    (void)DATAPTR_RO(answer);
  }
}

/** @brief Evaluates the call `make` returns and works its answer out, for the two functions below. */
template <class Make>
SEXP evaluate_unguarded(Make& make, bool& called) {
  const Rcpp::Shield<SEXP> call(make());
  called = true;
  const Rcpp::Shield<SEXP> answer(Rf_eval(call, R_GlobalEnv));
  work_out(answer);
  return answer;
}

/**
 * @brief Evaluates the call `make` returns, in Rcpp's guard, and works its answer out.
 * @param make As for `Handlers::eval`: throws nothing and owns nothing.
 * @param called Set once the call may have begun.
 * @return The answer, not protected.
 */
template <class Make>
SEXP evaluate(Make make, bool& called) {
  return Rcpp::unwindProtect([&]() -> SEXP {
    return evaluate_unguarded(make, called);
  });
}

/**
 * @brief `evaluate()` out of reach of the caller's condition handlers, for once the run is ending: a second jump to one
 *   would replace what the first gives it.
 * @return The answer, not protected; `NULL` if R left the call.
 */
template <class Make>
SEXP evaluate_apart(Make make, bool& called) {
  struct Call {
    Make& make;
    bool& called;
    SEXP answer;
  } call{make, called, R_NilValue};
  R_ToplevelExec(
    [](void* data) {
      auto& call = *static_cast<Call*>(data);
      call.answer = evaluate_unguarded(call.make, call.called);
    },
    &call
  );
  return call.answer;
}

/** @brief An order as text, whose list `place` and `cancel` are given. */
class OrderText {
public:
  explicit OrderText(const atl::OrderRequest& request)
  : fields_{{
      {"symbol", request.instrument_.symbol_},
      {"side", names::name_of(names::sides, request.side_)},
      {"type", names::name_of(names::types, request.type_)},
      {"quantity", request.quantity_.str()},
      {"limit", request.price_ ? std::optional(request.price_->str()) : std::nullopt},
      {"time_in_force", names::name_of(names::times_in_force, request.time_in_force_)},
      {"session", names::name_of(names::sessions, request.session_)},
    }} {}

  /** @brief The list, `NULL` for no limit; call it in `evaluate()`. */
  SEXP list() const {
    const auto size = static_cast<R_xlen_t>(fields_.size());
    const Rcpp::Shield<SEXP> list(Rf_allocVector(VECSXP, size)), names(Rf_allocVector(STRSXP, size));
    for (R_xlen_t i = 0; i < size; ++i) {
      const auto& [name, text] = fields_[i];
      SET_STRING_ELT(names, i, Rf_mkChar(name));
      if (text) {
        SET_VECTOR_ELT(list, i, Rf_mkString(text->c_str()));
      }
    }
    Rf_setAttrib(list, R_NamesSymbol, names);
    return list;
  }

private:
  std::array<std::pair<const char*, std::optional<std::string>>, 7> fields_;
};

/** @brief `date` as "YYYY-MM-DD", of which R makes a `Date`. */
inline std::string date_text(const atl::Date& date) {
  std::array<char, 34> text{}; // GCC counts the longest numbers these fields can hold
  std::snprintf(text.data(), text.size(), "%04d-%02u-%02u", date.year_, date.month_, date.day_);
  return text.data();
}

/** @brief A string; call it in `evaluate()`. */
inline SEXP string_of(const std::string& text) {
  return Rf_mkString(text.c_str());
}

/**
 * @brief A broker written in R, as `adapter::BasicBroker`'s operations: calls the functions of R's `broker_of()`, which
 *   check an answer's form, and converts what they return.
 *
 * `refused()` signalled by a method is the broker's refusal; any other error, and an answer that does not convert, is
 * `PROTOCOL` with `reached_broker_`: a failed read, or for a write an unknown outcome. Ctrl-C is that too, and stops the
 * run; before the run begins it goes up. Each method checks the hold just before calling R.
 * @tparam WithBuyingPower Whether the broker has `buying_power()`.
 */
template <bool WithBuyingPower>
class ROperations {
public:
  static constexpr std::string_view name = "r";
  static constexpr bool has_buying_power = WithBuyingPower;
  static constexpr bool unique_order_references = false; // the runs send day orders; the gate reads the broker's own

  /**
   * @brief Looks up the functions; calls none.
   * @param methods `broker_of()`'s, which the caller keeps.
   * @param now The clock answers are stamped with.
   */
  ROperations(const Fields& methods, const atl::BrokerMarket& market, std::function<TimePoint()> now)
  : country_(market.country_),
    venue_(market.venue_),
    currency_(std::string(market.currency_)),
    now_(std::move(now)),
    connect_(methods["connect"]),
    quote_(methods["quote"]),
    bars_(methods["bars"]),
    holdings_(methods["holdings"]),
    instrument_(methods["instrument"]),
    place_(methods["place"]),
    cancel_(methods["cancel"]),
    first_orders_(methods["first_orders"]),
    working_orders_(methods["working_orders"]),
    order_history_(methods["order_history"]) {
    if constexpr (WithBuyingPower) {
      buying_power_ = methods["buying_power"];
    }
  }

  /** @brief Logs in to `env`. @return The account's number. @throws What it raises, Ctrl-C too. */
  std::string connect(const std::string& env) {
    bool called = false;
    const Rcpp::Shield<SEXP> account(evaluate(
      [&] {
        return Rf_lang2(connect_, string_of(env));
      },
      called
    ));
    return CHAR(STRING_ELT(account, 0));
  }

  /** @brief Keeps what stops a later call in `run`, which must outlive those calls, once its run has begun. */
  void keep_interrupts_in(LiveRun& run) noexcept {
    run_ = &run;
  }

  atl::Result<atl::QuoteSnapshot> quote(const atl::InstrumentId& id, const atl::adapter::HoldCheck& held) {
    return ask<atl::QuoteSnapshot>(
      "quote", held,
      [&] {
        return Rf_lang2(quote_, string_of(id.symbol_));
      },
      [&](SEXP answer) {
        atl::QuoteSnapshot quote;
        quote.instrument_ = id;
        quote.last_price_ = Fields(answer).amount("price");
        quote.currency_ = currency_;
        quote.received_at_ = now_();
        return quote;
      }
    );
  }

  atl::Result<atl::BarSeries> bars(const atl::BarQuery& query, const atl::adapter::HoldCheck& held) {
    const std::string interval(atl::bar_interval_name(query.interval_));
    return ask<atl::BarSeries>(
      "bars", held,
      [&] {
        const Rcpp::Shield<SEXP> symbol(string_of(query.instrument_.symbol_)), every(string_of(interval)),
          count(Rf_ScalarInteger(query.count_));
        return Rf_lang4(bars_, symbol, every, count);
      },
      [&](SEXP answer) {
        auto out = own_bars(*static_cast<const Series*>(R_ExternalPtrAddr(answer)), query, currency_);
        out.received_at_ = now_();
        return out;
      }
    );
  }

  atl::Result<atl::HoldingsSnapshot> holdings(const atl::adapter::HoldCheck& held) {
    return ask<atl::HoldingsSnapshot>(
      "holdings", held,
      [&] {
        return Rf_lang1(holdings_);
      },
      [&](SEXP answer) {
        const Fields rows(answer);
        atl::HoldingsSnapshot holdings;
        for (R_xlen_t i = 0; i < rows.rows("symbol"); ++i) {
          atl::HoldingPosition position;
          position.instrument_ = id_of(rows.text("symbol", i));
          position.quantity_ = rows.amount("quantity", i);
          position.sellable_quantity_ = rows.optional_amount("sellable", i);
          position.last_price_ = rows.optional_amount("price", i).value_or(atl::Decimal64(0, 0));
          holdings.positions_.push_back(std::move(position));
        }
        holdings.sellable_basis_.coverage_ = atl::SellableBasis::Coverage::WHOLE_HOLDING;
        holdings.sellable_basis_.resting_ = atl::SellableBasis::RestingTreatment::DEDUCT;
        holdings.received_at_ = now_();
        return holdings;
      }
    );
  }

  atl::Result<atl::BuyingPower> buying_power(const atl::Currency& currency, const atl::adapter::HoldCheck& held) {
    return ask<atl::BuyingPower>(
      "buying_power", held,
      [&] {
        return Rf_lang1(buying_power_);
      },
      [&](SEXP answer) {
        return atl::BuyingPower{atl::Money{Fields(answer).amount("amount"), currency}, now_()};
      }
    );
  }

  atl::Result<atl::Instrument> instrument(const atl::InstrumentId& id, const atl::adapter::HoldCheck& held) {
    return ask<atl::Instrument>(
      "instrument", held,
      [&] {
        return Rf_lang2(instrument_, string_of(id.symbol_));
      },
      [&](SEXP answer) {
        const Fields stated(answer);
        atl::Instrument out;
        out.id_ = id;
        out.name_ = id.symbol_;
        out.currency_ = currency_;
        out.lot_size_ = stated.optional_amount("lot_size");
        for (R_xlen_t i = 0; i < stated.rows("from"); ++i) {
          out.price_rule_.bands_.push_back({stated.amount("from", i), stated.amount("size", i)});
        }
        out.price_rule_.kind_ =
          out.price_rule_.bands_.empty() ? atl::PriceRule::Kind::UNCONSTRAINED : atl::PriceRule::Kind::STATED;
        out.price_rule_.source_ = "the broker's instrument()";
        return out;
      }
    );
  }

  atl::Result<std::string> place(const atl::OrderRequest& request, const atl::adapter::HoldCheck& held) {
    const OrderText order(request);
    return ask<std::string>(
      "place", held,
      [&] {
        return Rf_lang2(place_, order.list());
      },
      [](SEXP answer) {
        return Fields(answer).text("reference");
      }
    );
  }

  /** @brief Cancels `request`, as it was placed; `BasicBroker` keeps it. */
  std::optional<atl::BrokerError> cancel(
    const std::string& reference, const atl::OrderRequest& request, const atl::adapter::HoldCheck& held
  ) {
    const OrderText order(request);
    auto cancelled = ask<bool>(
      "cancel", held,
      [&] {
        const Rcpp::Shield<SEXP> number(string_of(reference)), placed(order.list());
        return Rf_lang3(cancel_, number, placed);
      },
      [](SEXP) {
        return true;
      }
    );
    return cancelled ? std::nullopt : std::optional(std::move(cancelled.error()));
  }

  atl::Result<std::vector<atl::OrderSnapshot>> working_orders(const atl::adapter::HoldCheck& held) {
    return ask<std::vector<atl::OrderSnapshot>>(
      "working_orders", held,
      [&] {
        return Rf_lang1(begun() ? working_orders_ : first_orders_);
      },
      [&](SEXP answer) {
        return orders_of(Fields(answer));
      }
    );
  }

  atl::Result<std::vector<atl::OrderSnapshot>> order_history(
    const atl::Date& start, const atl::Date& end, const atl::adapter::HoldCheck& held
  ) {
    const auto first = date_text(start), last = date_text(end);
    return ask<std::vector<atl::OrderSnapshot>>(
      "order_history", held,
      [&] {
        const Rcpp::Shield<SEXP> from(string_of(first)), to(string_of(last));
        return Rf_lang3(order_history_, from, to);
      },
      [&](SEXP answer) {
        return orders_of(Fields(answer));
      }
    );
  }

protected:
  /** Calls what `make` returns and `convert` on its answer, unless `held`. */
  template <class T, class Make, class Convert>
  atl::Result<T> ask(const char* what, const atl::adapter::HoldCheck& held, Make make, Convert convert) {
    if (auto waiting = held()) {
      return atl::Result<T>(std::move(*waiting));
    }
    bool called = false;
    const auto evaluated = [&]() -> SEXP {
      if (begun() && (run_->raised() || run_->interrupted())) {
        return evaluate_apart(make, called);
      }
      try {
        return evaluate(make, called);
      } catch (const Rcpp::LongjumpException&) {
        if (!begun()) {
          throw;
        }
        run_->keep(std::current_exception());
        return R_NilValue;
      }
    };
    const Rcpp::Shield<SEXP> said(evaluated());
    if (said == R_NilValue) {
      return own_error(atl::ErrorCategory::PROTOCOL, called, std::string(what) + " did not return");
    }
    const Fields result(said);
    const auto outcome = result.text("outcome");
    try {
      if (outcome == "answered") {
        return atl::Result<T>(convert(result["answer"]));
      }
      if (outcome == "refused") {
        return atl::Result<T>(refusal(result));
      }
    } catch (const std::exception& unreadable) {
      return own_error(atl::ErrorCategory::PROTOCOL, true, std::string(what) + "'s answer: " + unreadable.what());
    }
    if (outcome == "interrupted") {
      run_->interrupt();
    }
    return own_error(atl::ErrorCategory::PROTOCOL, true, result.text("message"));
  }

  static atl::BrokerError refusal(const Fields& refused) {
    const SEXP wait = refused["retry_after"];
    return own_refusal(
      refused.text("code"), refused.text("message"), wait == R_NilValue ? std::nullopt : std::optional(REAL_RO(wait)[0])
    );
  }

  bool begun() const noexcept {
    return run_ != nullptr && run_->begun();
  }

  atl::InstrumentId id_of(const std::string& symbol) const {
    if (symbol.empty()) {
      throw std::invalid_argument("symbol is a non-empty string");
    }
    return atl::InstrumentId{country_, venue_, symbol};
  }

  std::vector<atl::OrderSnapshot> orders_of(const Fields& rows) const {
    std::vector<atl::OrderSnapshot> out;
    for (R_xlen_t i = 0; i < rows.rows("reference"); ++i) {
      out.push_back(order_of(rows, i));
    }
    return out;
  }

  atl::OrderSnapshot order_of(const Fields& rows, R_xlen_t row) const {
    const auto named = [&](const auto& values, const char* field) {
      return names::value_of(values, rows.text(field, row), field);
    };
    atl::OrderSnapshot order;
    order.order_id_ = rows.text("reference", row);
    if (order.order_id_.empty()) {
      throw std::invalid_argument("reference is a non-empty string");
    }
    order.instrument_ = id_of(rows.text("symbol", row));
    order.side_ = named(names::sides, "side");
    order.type_ = named(names::types, "type");
    order.time_in_force_ = named(names::times_in_force, "time_in_force");
    order.session_ = named(names::sessions, "session");
    order.status_ = named(names::statuses, "status");
    order.quantity_ = rows.amount("quantity", row);
    order.price_ = rows.optional_amount("limit", row);
    order.currency_ = currency_;
    order.ordered_at_ = rows.time("ordered_at", row);
    order.execution_.filled_quantity_ = rows.amount("filled", row);
    order.execution_.average_filled_price_ = rows.optional_amount("average_price", row);
    return order;
  }

  atl::Country country_;
  atl::Venue venue_;
  atl::Currency currency_;
  std::function<TimePoint()> now_;
  LiveRun* run_{nullptr};
  SEXP connect_, quote_, bars_, holdings_, instrument_, place_, cancel_, first_orders_, working_orders_, order_history_;
  SEXP buying_power_{R_NilValue};
};

/**
 * @brief `ROperations` with the broker's `calendar(start)`, whose hours the run trades in.
 *
 * An open day without hours takes the market's. A row that does not convert, or whose hours leave its market day, fails
 * the read; each failed read is written to stderr.
 */
template <bool WithBuyingPower>
class RCalendarOperations : public ROperations<WithBuyingPower> {
public:
  static constexpr bool has_calendar_sessions = true;

  /** @brief As `ROperations`'s, with the broker's `calendar`. */
  RCalendarOperations(const Fields& methods, const atl::BrokerMarket& market, std::function<TimePoint()> now)
  : ROperations<WithBuyingPower>(methods, market, std::move(now)),
    calendar_(methods["calendar"]),
    window_(atl::live::session_window(market)) {}

  atl::Result<atl::TradingCalendar> calendar(
    atl::Country country, const std::optional<atl::Date>& from, const atl::adapter::HoldCheck& held
  ) {
    auto answer = read(country, from, held);
    if (!answer) {
      failed_ = true;
      LiveRun::print(calendar_failure(answer.error()));
    }
    return answer;
  }

  /** @brief Whether a calendar read failed. */
  bool failed() const noexcept {
    return failed_;
  }

private:
  atl::Result<atl::TradingCalendar> read(
    atl::Country country, const std::optional<atl::Date>& from, const atl::adapter::HoldCheck& held
  ) {
    if (country != this->country_) {
      return own_error(atl::ErrorCategory::INVALID_ARGUMENT, false, "not sent: the broker's calendar is its market's");
    }
    const auto start = date_text(from.value_or(window_.local_date(this->now_())));
    return this->template ask<atl::TradingCalendar>(
      "calendar", held,
      [&] {
        return Rf_lang2(calendar_, string_of(start));
      },
      [&](SEXP answer) {
        const Fields rows(answer);
        atl::TradingCalendar out;
        out.country_ = this->country_;
        for (R_xlen_t i = 0; i < rows.rows("date"); ++i) {
          try {
            add_day(out, day_of(rows, i));
          } catch (const std::exception& unusable) {
            throw std::invalid_argument("row " + std::to_string(i + 1) + ": " + unusable.what());
          }
        }
        return out;
      }
    );
  }

  atl::TradingDay day_of(const Fields& rows, R_xlen_t row) const {
    const auto midnight = *rows.time("date", row) - window_.utc_offset_;
    atl::TradingDay day;
    day.date_ = window_.local_date(midnight);
    day.open_ = rows.flag("open", row);
    day.regular_ = hours_of(rows.time("regular_open", row), rows.time("regular_close", row));
    day.extended_ = hours_of(rows.time("extended_open", row), rows.time("extended_close", row));
    check_day(day, midnight, window_);
    return day;
  }

  static std::optional<atl::SessionHours> hours_of(std::optional<TimePoint> open, std::optional<TimePoint> close) {
    return open && close ? std::optional(atl::SessionHours{*open, *close}) : std::nullopt;
  }

  SEXP calendar_;
  atl::strategy::SessionWindow window_;
  bool failed_{false};
};

/** @brief `trade_r` with the operations `Operations`. */
template <class Operations>
TradeResult trade_r_as(
  const Rcpp::List& strategy, const Rcpp::List& broker, const BrokerRun& asked, const RunTime& time
) {
  using Client = atl::adapter::BasicBroker<Operations>;
  const Rcpp::CharacterVector market = broker["market"];
  OwnBroker stated(
    Package{}, Rcpp::as<std::string>(broker["name"]),
    [&market](const char* name) {
      return Rcpp::as<std::string>(market[name]);
    },
    [&broker](auto add) {
      for (const auto& interval : Rcpp::as<std::vector<std::string>>(broker["intervals"])) {
        add(interval);
      }
    },
    atl::BrokerTraits<Client>::has_calendar
  );
  stated.unique_references_ = Rcpp::as<bool>(broker["unique_order_references"]);
  const auto client =
    std::make_shared<Client>(Operations(Fields(broker["methods"]), stated.market_, time.now_), time.now_);
  return at_market(strategy, stated.market_, asked, [&](auto held, LiveRun& run) {
    return trade_at_own<Operations>(std::move(held), run, client, stated, asked, time);
  });
}

/**
 * @brief Trades at a broker written in R until a stop. **This places orders.**
 * @param broker What R's `broker_of()` returns.
 * @throws Before `connect`, for an unknown `env` or a bad setting; what `connect` raises.
 */
inline TradeResult trade_r(
  const Rcpp::List& strategy, const Rcpp::List& broker, const BrokerRun& asked, const RunTime& time = {}
) {
  const Rcpp::List methods = broker["methods"];
  const bool funded = methods.containsElementNamed("buying_power");
  if (methods.containsElementNamed("calendar")) {
    return funded ?
      trade_r_as<RCalendarOperations<true>>(strategy, broker, asked, time) :
      trade_r_as<RCalendarOperations<false>>(strategy, broker, asked, time);
  }
  return funded ?
    trade_r_as<ROperations<true>>(strategy, broker, asked, time) :
    trade_r_as<ROperations<false>>(strategy, broker, asked, time);
}

} // namespace ratl
