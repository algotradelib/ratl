#include <Rcpp.h>

#include <string>
#include <vector>

#if defined(_WIN32)
#include <stdexcept>
#else
#include <ratl/r_broker.hpp>
#include <ratl/steps.hpp>

#include <chrono>
#include <memory>

namespace {

/** Time that starts at `time$start` and moves only when the run waits, which calls `time$tick(now)`; in seconds. */
ratl::RunTime test_time(const Rcpp::List& time) {
  const auto now = std::make_shared<ratl::TimePoint>(std::chrono::seconds(Rcpp::as<int>(time["start"])));
  ratl::RunTime out;
  out.now = [now] {
    return *now;
  };
  out.monotonic = [now] {
    return std::chrono::steady_clock::time_point(now->time_since_epoch());
  };
  out.sleep = [now, tick = Rcpp::Function(static_cast<SEXP>(time["tick"]))](std::chrono::nanoseconds duration) {
    *now += std::chrono::duration_cast<ratl::TimePoint::duration>(duration);
    tick(ratl::to_seconds(ratl::to_ns(*now)));
  };
  return out;
}

} // namespace
#endif

// Apart from brokers.cpp, whose compiler already takes the most memory. Only the tests give `time`.
// [[Rcpp::export(rng = false)]]
Rcpp::List trade_r(
  const Rcpp::List& strategy, const Rcpp::List& broker, const Rcpp::Nullable<std::string>& env,
  const std::vector<std::string>& symbols, const std::string& interval, const std::string& journal, SEXP warmup,
  const Rcpp::List& amounts, SEXP max_orders_per_minute, const std::string& lock_folder,
  const Rcpp::Nullable<Rcpp::List>& time = R_NilValue
) {
#if defined(_WIN32)
  throw std::runtime_error("trading at a broker is not available on Windows");
#else
  const auto asked =
    ratl::broker_run(env, symbols, interval, journal, warmup, amounts, max_orders_per_minute, lock_folder);
  const auto kept = ratl::with_places(strategy);
  return ratl::to_list(
    ratl::trade_r(kept, broker, asked, time.isNull() ? ratl::RunTime{} : test_time(Rcpp::List(time.get())))
  );
#endif
}
