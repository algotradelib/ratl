#include <ratl/arrays.hpp>
#include <ratl/live.hpp>

// Compiles Boost.JSON in: BH has no library.
#include <algotradelib/charconv>

#include <boost/json/src.hpp>

#include <limits>
#include <optional>
#include <string>
#include <vector>

namespace ratl {
namespace {

using Rcpp::_;

Rcpp::List to_list(const TradeResult& r) {
  Rcpp::List d;
  d["ending"] = r.ending;
  d["fills"] = Rcpp::DataFrame::create(
    _["time"] = times(r.fill_time), _["symbol"] = r.fill_symbol, _["side"] = r.fill_side,
    _["order_id"] = r.fill_order_id, _["quantity"] = array(r.fill_quantity), _["price"] = array(r.fill_price),
    _["commission"] = array(r.fill_commission), _["tax"] = array(r.fill_tax)
  );
  d["orders"] = Rcpp::DataFrame::create(
    _["time"] = times(r.order_time), _["symbol"] = r.order_symbol, _["side"] = r.order_side, _["order_id"] = r.order_id,
    _["quantity"] = array(r.order_quantity), _["status"] = r.order_status
  );
  d["refused"] = r.refused;
  d["cash"] = r.cash.value_or(NA_REAL);
  std::vector<std::string> symbols;
  std::vector<double> held;
  for (const auto& [symbol, quantity] : r.positions) {
    symbols.push_back(symbol);
    held.push_back(quantity);
  }
  Rcpp::NumericVector positions = array(held);
  positions.names() = Rcpp::wrap(symbols);
  d["positions"] = positions;
  return d;
}

} // namespace
} // namespace ratl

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
