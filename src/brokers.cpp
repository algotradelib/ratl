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
#include <ratl/arrays.hpp>
#include <ratl/brokers.hpp>

// src/trade.cpp compiles its source.
#include <boost/json.hpp>

#include <cstddef>
#include <limits>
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
  constexpr int most = std::numeric_limits<int>::max();
  ratl::BrokerRun asked;
  asked.broker = broker;
  asked.interval = interval;
  asked.journal = journal;
  if (env.isNotNull()) {
    asked.env = Rcpp::as<std::string>(env.get());
  }
  asked.symbols = symbols;
  asked.warmup = static_cast<int>(ratl::whole_of(warmup, "warmup", most));
  if (amounts.size() > 0) {
    const std::vector<std::string> names = amounts.names();
    for (std::size_t i = 0; i < names.size(); ++i) {
      asked.amounts[names[i]] = Rcpp::as<std::string>(amounts[i]);
    }
  }
  if (!Rf_isNull(max_orders_per_minute)) {
    const auto orders = ratl::whole_of(max_orders_per_minute, "max_orders_per_minute", most);
    if (orders < 0) {
      throw std::invalid_argument("max_orders_per_minute is 0 or more");
    }
    asked.max_orders_per_minute = static_cast<std::size_t>(orders);
  }
  asked.lock_folder = lock_folder;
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
