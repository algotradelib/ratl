#pragma once

#include <ratl/arrays.hpp>
#include <ratl/package.hpp>

#include <algorithm>
#include <optional>
#include <string>
#include <unordered_map>
#include <utility>

namespace ratl {

/** The strategy's handlers with places for `ctx`, `bar` and `call`: adding them makes a list of the run's own. */
inline Rcpp::List with_places(Rcpp::List strategy) {
  strategy["ctx"] = R_NilValue;
  strategy["bar"] = R_NilValue;
  strategy["call"] = R_NilValue;
  return strategy;
}

/**
 * The R objects one run hands to every call. The replay's external pointer owns `kept`, so that R can free a replay
 * its own strategy refers to; a preserved object would never be freed.
 */
struct Handlers : Package {
  using Function = Rcpp::Function_Impl<Rcpp::NoProtectStorage>;

  std::unordered_map<std::string, atl::InstrumentId> ids; // `ctx` refers to it
  Rcpp::Vector<VECSXP, Rcpp::NoProtectStorage> kept;
  SEXP ctx_obj;
  Context* ctx;
  SEXP bar_obj; // on_bars copies it
  SEXP bar_call = R_NilValue; // on_bar(ctx, bar), the only holder of its `bar`
  SEXP poll = R_NilValue, start_poll = R_NilValue; // the calls of R's `at_broker()` that look for Ctrl-C
  Bar bar;
  bool guard_arguments{false};
  std::optional<Function> on_start, on_bar, on_bars, on_stop; // empty when the strategy lacks it

  /** @param strategy The list `with_places()` made; the caller keeps it. */
  explicit Handlers(
    const Rcpp::List& strategy, std::unordered_map<std::string, atl::InstrumentId> symbols, atl::Currency currency
  )
  : ids(std::move(symbols)), kept(static_cast<SEXP>(strategy)) {
    const Rcpp::XPtr<Context> pointer(new Context(&ids, std::move(currency)));
    ctx = pointer.get();
    kept["ctx"] = Rcpp::Function("new_ctx", "ratl")(pointer);
    ctx_obj = kept["ctx"];
    kept["bar"] = Rcpp::List::create(
      Rcpp::_["symbol"] = "", Rcpp::_["time"] = times({0}), Rcpp::_["open"] = 0.0, Rcpp::_["high"] = 0.0,
      Rcpp::_["low"] = 0.0, Rcpp::_["close"] = 0.0, Rcpp::_["volume"] = 0.0
    );
    bar_obj = kept["bar"];
    auto method = [&](const char* name) {
      return kept.containsElementNamed(name) ? std::optional<Function>(static_cast<SEXP>(kept[name])) : std::nullopt;
    };
    // fill() runs in R's C code at a broker, where copying a symbol must not throw.
    for (const auto& known : ids) {
      bar.symbol_.reserve(std::max(bar.symbol_.capacity(), known.first.size()));
    }
    on_start = method("on_start");
    on_bar = method("on_bar");
    on_bars = method("on_bars");
    on_stop = method("on_stop");
    const auto call_of = [&](const char* name) -> SEXP {
      if (!kept.containsElementNamed(name)) {
        return R_NilValue;
      }
      kept[name] = Rcpp::Language(Rcpp::Function(static_cast<SEXP>(kept[name])));
      return kept[name];
    };
    poll = call_of("poll");
    start_poll = call_of("start_poll");
    if (on_bar) {
      kept["call"] =
        Rcpp::Language(Rcpp::Function(static_cast<SEXP>(*on_bar)), ctx_obj, Rcpp::clone(Rcpp::List(bar_obj)));
      bar_call = kept["call"];
    }
  }

  /** Lets the strategy's data go with the run, not with the replay. */
  ~Handlers() {
    kept.fill(R_NilValue);
  }

  Handlers(const Handlers&) = delete;
  Handlers& operator=(const Handlers&) = delete;

  /** @throws std::invalid_argument unless the strategy has one of `on_bar` and `on_bars`. */
  void check() const {
    if (on_bar.has_value() == on_bars.has_value()) {
      throw std::invalid_argument(
        takes_bar() ?
          "a strategy defines on_bar or on_bars, not both: on_bar receives each bar, "
          "on_bars every instrument's bar for a period at once" :
          "a strategy must define on_bar(ctx, bar) or on_bars(ctx, bars)"
      );
    }
  }

  bool takes_bar() const {
    return on_bar.has_value();
  }

  /**
   * Evaluates the call `make` returns. With `guard_arguments`, Rcpp's guard starts before `make`, where R can fail at
   * its memory limit. `make` then throws nothing and owns nothing, since a jump runs no destructor in it.
   */
  template <class Make>
  SEXP eval(Make make) {
    if (guard_arguments) {
      return Rcpp::unwindProtect([&make]() -> SEXP {
        return Rf_eval(Rcpp::Shield<SEXP>(make()), R_GlobalEnv);
      });
    }
    return Rcpp::Rcpp_fast_eval(Rcpp::Shield<SEXP>(make()), R_GlobalEnv);
  }

  /** Writes `event` into the list `out`. A value the strategy has kept is replaced there, not changed. */
  void fill(SEXP out, const atl::strategy::BarEvent& event) {
    bar.fill(event);
    SET_VECTOR_ELT(out, 0, Rcpp::wrap(bar.symbol_));
    const double numbers[] = {to_seconds(bar.time_), number(bar.open_), bar.high_, bar.low_, bar.close_, bar.volume_};
    for (int i = 0; i < 6; ++i) {
      SEXP value = VECTOR_ELT(out, i + 1);
      if (MAYBE_SHARED(value)) {
        value = Rf_duplicate(value);
        SET_VECTOR_ELT(out, i + 1, value);
      }
      REAL(value)[0] = numbers[i];
    }
  }

  /** Calls on_bar(ctx, bar) with the last call's `bar`, or with a copy if the strategy has kept that one. */
  SEXP call_on_bar(const atl::strategy::BarEvent& event) {
    return eval([&] {
      const SEXP cell = CDDR(bar_call);
      if (MAYBE_SHARED(CAR(cell))) {
        SETCAR(cell, Rf_shallow_duplicate(CAR(cell)));
      }
      fill(CAR(cell), event);
      return bar_call;
    });
  }
};

/** Binds the context for one call and unbinds it however the call ends. */
class Bound {
public:
  template <class Ctx>
  Bound(Handlers& h, Ctx& ctx) : h_(h) {
    h_.ctx->bind(ctx);
  }
  ~Bound() {
    h_.ctx->unbind();
  }
  Bound(const Bound&) = delete;
  Bound& operator=(const Bound&) = delete;

private:
  Handlers& h_;
};

/** A handler's answer is not protected; only a live run at a broker reads it. */
struct LifecycleHandlers {
  Handlers* h;

  void check() const {
    h->check();
  }

  template <class Ctx>
  SEXP on_start(Ctx& ctx) {
    return call(h->on_start, ctx);
  }

  template <class Ctx>
  SEXP on_stop(Ctx& ctx) {
    return call(h->on_stop, ctx);
  }

private:
  template <class Ctx>
  SEXP call(const std::optional<Handlers::Function>& handler, Ctx& ctx) {
    if (!handler) {
      return R_NilValue;
    }
    Bound bound(*h, ctx);
    return h->eval([&] {
      return Rf_lang2(*handler, h->ctx_obj);
    });
  }
};

/** on_bar(ctx, bar): one call per bar. */
struct ROnBar : LifecycleHandlers {
  static constexpr bool reads_bar_history = false;

  template <class Ctx>
  SEXP on_bar(Ctx& ctx, const atl::strategy::BarEvent& event) {
    Bound bound(*h, ctx);
    return h->call_on_bar(event);
  }
};

/** on_bars(ctx, bars): one call per period end, every instrument's bar for it in a list. */
struct ROnBars : LifecycleHandlers {
  static constexpr bool reads_bar_history = false;

  template <class Ctx>
  SEXP on_bars(Ctx& ctx, const atl::strategy::BarSlice& slice) {
    Bound bound(*h, ctx);
    return h->eval([&] {
      const auto size = static_cast<R_xlen_t>(slice.bars_.size());
      Rcpp::Shield<SEXP> bars(Rf_allocVector(VECSXP, size));
      for (R_xlen_t i = 0; i < size; ++i) {
        SET_VECTOR_ELT(bars, i, Rf_duplicate(h->bar_obj));
        h->fill(VECTOR_ELT(bars, i), slice.bars_[i]);
      }
      return Rf_lang3(*h->on_bars, h->ctx_obj, bars);
    });
  }
};

} // namespace ratl
