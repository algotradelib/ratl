#include <Rcpp.h>

#include <string>
#include <vector>

#if defined(_WIN32)
#include <stdexcept>

namespace {

[[noreturn]] void not_available() {
  throw std::runtime_error("trading at a broker is not available on Windows");
}

} // namespace
#else
#include <ratl/brokers.hpp>
#include <ratl/steps.hpp>

// src/trade.cpp compiles its source.
#include <boost/json.hpp>

#include <optional>
#include <stdexcept>
#endif

// [[Rcpp::export(rng = false)]]
Rcpp::List trade_broker(
  const Rcpp::List& strategy, const std::string& broker, const Rcpp::Nullable<std::string>& env,
  const std::vector<std::string>& symbols, const std::string& interval, const std::string& journal, SEXP warmup,
  const Rcpp::List& amounts, SEXP max_orders_per_minute, const std::string& lock_folder
) {
#if defined(_WIN32)
  not_available();
#else
  auto asked = ratl::broker_run(env, symbols, interval, journal, warmup, amounts, max_orders_per_minute, lock_folder);
  asked.broker = broker;
  const auto kept = ratl::with_places(strategy);
  return ratl::to_list(ratl::trade_at_broker(kept, asked));
#endif
}

// [[Rcpp::export(rng = false)]]
std::vector<std::string> broker_names() {
#if defined(_WIN32)
  not_available();
#else
  return ratl::broker_names();
#endif
}

// [[Rcpp::export(rng = false)]]
std::string lock_folder() {
#if defined(_WIN32)
  not_available();
#else
  return ratl::lock_folder().string();
#endif
}

// [[Rcpp::export(rng = false)]]
Rcpp::List login_prompts(const std::string& broker, const Rcpp::Nullable<std::string>& env) {
#if defined(_WIN32)
  not_available();
#else
  const auto [found, prompts] =
    ratl::login_prompts(broker, env.isNull() ? std::nullopt : std::optional(Rcpp::as<std::string>(env.get())));
  return Rcpp::List::create(Rcpp::_["env"] = found, Rcpp::_["prompts"] = prompts);
#endif
}

// The document, or what is wrong with a field as text: an R error here would show the frames that hold `answers`.
// [[Rcpp::export(rng = false)]]
Rcpp::List login_document(const std::string& broker, const std::string& env, const std::vector<std::string>& answers) {
#if defined(_WIN32)
  not_available();
#else
  using Rcpp::_;
  try {
    return Rcpp::List::create(_["document"] = ratl::login_document(broker, env, answers), _["problem"] = R_NilValue);
  } catch (const std::invalid_argument& error) {
    return Rcpp::List::create(_["document"] = R_NilValue, _["problem"] = error.what());
  }
#endif
}
