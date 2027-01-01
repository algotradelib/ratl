#include <Rcpp.h>

#include <string>
#include <vector>

#include <ratl/live.hpp>

// src/trade.cpp compiles its source.
#include <boost/json.hpp>

#include <optional>
#include <stdexcept>

// [[Rcpp::export(rng = false)]]
Rcpp::List trade_broker(
  const Rcpp::List& strategy, const std::string& broker, const Rcpp::Nullable<std::string>& env,
  const std::vector<std::string>& symbols, const std::string& interval, const std::string& journal, SEXP warmup,
  const Rcpp::List& amounts, SEXP max_orders_per_minute, const std::string& lock_folder
) {
  auto asked = ratl::broker_run(env, symbols, interval, journal, warmup, amounts, max_orders_per_minute, lock_folder);
  asked.broker_ = broker;
  const auto kept = ratl::with_places(strategy);
  return ratl::to_list(ratl::trade_at_broker(kept, asked));
}

// [[Rcpp::export(rng = false)]]
std::vector<std::string> broker_names() {
  return ratl::broker_names();
}

// [[Rcpp::export(rng = false)]]
std::string lock_folder() {
  return ratl::lock_folder(ratl::LiveRun::lock_folder).string();
}

// [[Rcpp::export(rng = false)]]
Rcpp::List login_prompts(const std::string& broker, const Rcpp::Nullable<std::string>& env) {
  const auto [found, prompts] = ratl::login_prompts(
    ratl::Package{}, broker, env.isNull() ? std::nullopt : std::optional(Rcpp::as<std::string>(env.get()))
  );
  return Rcpp::List::create(Rcpp::_["env"] = found, Rcpp::_["prompts"] = prompts);
}

// The document, or what is wrong with a field as text: an R error here would show the frames that hold `answers`.
// [[Rcpp::export(rng = false)]]
Rcpp::List login_document(const std::string& broker, const std::string& env, const std::vector<std::string>& answers) {
  using Rcpp::_;
  try {
    return Rcpp::List::create(
      _["document"] = ratl::login_document(ratl::Package{}, broker, env, answers), _["problem"] = R_NilValue
    );
  } catch (const std::invalid_argument& error) {
    return Rcpp::List::create(_["document"] = R_NilValue, _["problem"] = error.what());
  }
}
