#include <ratl/arrays.hpp>
#include <ratl/package.hpp>

#include <cstdint>
#include <optional>
#include <string>

namespace ratl {
namespace {

Context& context_of(SEXP ctx) {
  return *Rcpp::XPtr<Context, Rcpp::NoProtectStorage>(ctx);
}

/** Rcpp alone reads NA as "NA". */
std::string symbol_of(SEXP value) {
  if (!Rcpp::is<Rcpp::String>(value) || STRING_ELT(value, 0) == NA_STRING) {
    throw std::invalid_argument("symbol is one string");
  }
  return Rcpp::as<std::string>(value);
}

/** A double holds every whole number up to 1e15. */
std::int64_t quantity_of(SEXP value) {
  return whole_of(value, "quantity", 1e15);
}

template <atl::OrderSide Side>
void order(SEXP ctx, SEXP symbol, SEXP quantity, SEXP limit) {
  std::optional<double> price;
  if (limit != R_NilValue) {
    price = number_of(limit, "limit");
  }
  context_of(ctx).order(Side, symbol_of(symbol), quantity_of(quantity), price);
}

} // namespace
} // namespace ratl

// [[Rcpp::export(rng = false)]]
Rcpp::NumericVector ctx_now(SEXP ctx) {
  return ratl::times({ratl::context_of(ctx).now()});
}

// [[Rcpp::export(rng = false)]]
void ctx_target(SEXP ctx, SEXP symbol, SEXP quantity) {
  ratl::context_of(ctx).target(ratl::symbol_of(symbol), ratl::quantity_of(quantity));
}

// [[Rcpp::export(rng = false)]]
void ctx_buy(SEXP ctx, SEXP symbol, SEXP quantity, SEXP limit) {
  ratl::order<ratl::atl::OrderSide::BUY>(ctx, symbol, quantity, limit);
}

// [[Rcpp::export(rng = false)]]
void ctx_sell(SEXP ctx, SEXP symbol, SEXP quantity, SEXP limit) {
  ratl::order<ratl::atl::OrderSide::SELL>(ctx, symbol, quantity, limit);
}

// [[Rcpp::export(rng = false)]]
double ctx_position(SEXP ctx, SEXP symbol) {
  return ratl::context_of(ctx).position(ratl::symbol_of(symbol));
}

// [[Rcpp::export(rng = false)]]
double ctx_cash(SEXP ctx) {
  return ratl::context_of(ctx).cash().value_or(NA_REAL);
}
