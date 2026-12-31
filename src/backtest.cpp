#include <ratl/arrays.hpp>
#include <ratl/backtest.hpp>

#include <limits>
#include <memory>
#include <string>
#include <vector>

namespace ratl {
namespace {

using Rcpp::_;

Rcpp::List to_list(const Result& r) {
  Rcpp::List d;
  d["bars"] = r.bars;
  d["fills"] = Rcpp::DataFrame::create(
    _["time"] = times(r.fill_time), _["symbol"] = r.fill_symbol, _["side"] = r.fill_side,
    _["order_id"] = r.fill_order_id, _["tag"] = r.fill_tag, _["quantity"] = array(r.fill_quantity),
    _["price"] = array(r.fill_price), _["commission"] = array(r.fill_commission), _["tax"] = array(r.fill_tax),
    _["slippage"] = array(r.fill_slippage)
  );
  d["equity"] = Rcpp::DataFrame::create(
    _["time"] = times(r.equity_time), _["equity"] = array(r.equity), _["period_return"] = array(r.period_return)
  );
  d["opening_equity"] = r.opening_equity;
  d["closing_equity"] = r.closing_equity;
  d["halted"] = r.halted ? Rcpp::String(*r.halted) : Rcpp::String(NA_STRING);
  d["total_return"] = number(r.total_return);
  d["sharpe"] = number(r.sharpe);
  d["annualized_sharpe"] = number(r.annualized_sharpe);
  d["max_drawdown"] = number(r.max_drawdown);
  d["sortino"] = number(r.sortino);
  d["turnover"] = number(r.turnover);
  d["commission_paid"] = number(r.commission_paid);
  d["tax_paid"] = number(r.tax_paid);
  d["slippage_paid"] = number(r.slippage_paid);
  d["rejected"] = Rcpp::DataFrame::create(_["symbol"] = r.rejected_symbol, _["reason"] = r.rejected_reason);
  d["refused"] = Rcpp::DataFrame::create(
    _["symbol"] = r.refused_symbol, _["reason"] = r.refused_reason, _["limit"] = array(r.refused_limit),
    _["attempted"] = array(r.refused_attempted)
  );
  d["unfilled"] = r.unfilled;
  d["gaps"] = r.gaps;
  d["unvalued_bars"] = r.unvalued_bars;
  d["aborted"] = r.aborted;
  d["overdrawn_bars"] = r.overdrawn_bars;
  d["unchecked_fill_causality"] = r.unchecked_fill_causality;
  d["lowest_cash"] = number(r.lowest_cash);
  d["market_price_rule"] = r.market_price_rule;
  d["market_fills_by_rule"] = r.market_fills_by_rule;
  d["expired_day_orders"] = r.expired_day_orders;
  d["multiple_instruments"] = r.multiple_instruments;
  d["cost_totals_incomplete"] = r.cost_totals_incomplete;
  d["volume_ignored"] = r.volume_ignored;
  d["bar_tape_unverified"] = r.bar_tape_unverified;
  d["sellable_is_whole_holding"] = r.sellable_is_whole_holding;
  d["buying_power_is_ledger_cash"] = r.buying_power_is_ledger_cash;
  d["periods_per_year"] = number(r.periods_per_year);
  d.attr("class") = "ratl_backtest";
  return d;
}

Replay& replay_of(SEXP replay) {
  return *Rcpp::XPtr<Replay>(replay);
}

} // namespace
} // namespace ratl

// [[Rcpp::export(rng = false)]]
SEXP replay_new(
  Rcpp::List strategy, const std::vector<std::string>& symbols, SEXP settings, const std::string& interval,
  const std::string& stamp
) {
  // Adding them makes a list of our own, which the pointer then keeps.
  strategy["ctx"] = R_NilValue;
  strategy["bar"] = R_NilValue;
  strategy["call"] = R_NilValue;
  auto replay =
    std::make_unique<ratl::Replay>(strategy, symbols, *Rcpp::XPtr<ratl::Settings>(settings), interval, stamp);
  return Rcpp::XPtr<ratl::Replay>(replay.release(), true, R_NilValue, strategy);
}

// [[Rcpp::export(rng = false)]]
void replay_feed_series(SEXP replay, const Rcpp::List& series) {
  std::vector<ratl::Series> all;
  all.reserve(series.size());
  for (SEXP one : series) {
    all.push_back(*Rcpp::XPtr<ratl::Series>(one));
  }
  ratl::replay_of(replay).feed_series(all);
}

// [[Rcpp::export(rng = false)]]
void replay_feed_bars(SEXP replay, const std::vector<int>& symbol, SEXP bars, SEXP scale) {
  auto& run = ratl::replay_of(replay);
  const auto columns = ratl::columns_of(bars, "bars");
  const auto n = columns.time.size();
  if (symbol.size() != n) {
    throw std::invalid_argument("symbol must have as many rows as time");
  }
  const auto s = ratl::checked_scale(ratl::whole_of(scale, "scale", std::numeric_limits<int>::max()));
  ratl::Block block;
  block.symbol.reserve(n);
  block.bars.reserve(n);
  block.ends.reserve(n);
  for (std::size_t i = 0; i < n; ++i) {
    block.symbol.push_back(static_cast<std::size_t>(symbol[i] - 1));
    block.bars.push_back(
      ratl::bar_of(
        columns.time[i], columns.open[i], columns.high[i], columns.low[i], columns.close[i], columns.volume[i], s, i
      )
    );
    block.ends.push_back(ratl::atl::bar_period_end(block.bars.back(), run.interval(), run.stamp()));
  }
  run.feed_block(block);
}

// [[Rcpp::export(rng = false)]]
Rcpp::List replay_finish(SEXP replay) {
  return ratl::to_list(ratl::replay_of(replay).finish());
}
