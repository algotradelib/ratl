#include <ratl/arrays.hpp>
#include <ratl/live.hpp>

// Compiles Boost.JSON in: BH has no library.
#include <algotradelib/charconv>

#include <boost/json/src.hpp>

#include <limits>
#include <optional>
#include <string>
#include <vector>

// [[Rcpp::export(rng = false)]]
Rcpp::List trade_mock(
  const Rcpp::List& strategy, const Rcpp::List& series, SEXP settings, SEXP warmup, const std::string& journal,
  const Rcpp::Nullable<std::string>& limit_offset
) {
  const auto kept = ratl::with_places(strategy);
  std::vector<ratl::Series> all;
  all.reserve(series.size());
  for (SEXP one : series) {
    all.push_back(*Rcpp::XPtr<ratl::Series>(one));
  }
  const auto periods = ratl::whole_of(warmup, "warmup", std::numeric_limits<int>::max());
  std::optional<std::string> offset;
  if (limit_offset.isNotNull()) {
    offset = Rcpp::as<std::string>(limit_offset.get());
  }
  return ratl::to_list(
    ratl::trade(kept, all, *Rcpp::XPtr<ratl::Settings>(settings), static_cast<int>(periods), journal, offset)
  );
}
