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
  d["bars"] = r.bars_;
  d["fills"] = Rcpp::DataFrame::create(
    _["time"] = times(r.fill_time_), _["symbol"] = r.fill_symbol_, _["side"] = r.fill_side_,
    _["order_id"] = r.fill_order_id_, _["tag"] = r.fill_tag_, _["quantity"] = array(r.fill_quantity_),
    _["price"] = array(r.fill_price_), _["commission"] = array(r.fill_commission_), _["tax"] = array(r.fill_tax_),
    _["slippage"] = array(r.fill_slippage_)
  );
  d["equity"] = Rcpp::DataFrame::create(
    _["time"] = times(r.equity_time_), _["equity"] = array(r.equity_), _["period_return"] = array(r.period_return_)
  );
  d["opening_equity"] = r.opening_equity_;
  d["closing_equity"] = r.closing_equity_;
  d["halted"] = r.halted_ ? Rcpp::String(*r.halted_) : Rcpp::String(NA_STRING);
  d["total_return"] = number(r.total_return_);
  d["sharpe"] = number(r.sharpe_);
  d["annualized_sharpe"] = number(r.annualized_sharpe_);
  d["max_drawdown"] = number(r.max_drawdown_);
  d["sortino"] = number(r.sortino_);
  d["turnover"] = number(r.turnover_);
  d["commission_paid"] = number(r.commission_paid_);
  d["tax_paid"] = number(r.tax_paid_);
  d["slippage_paid"] = number(r.slippage_paid_);
  d["rejected"] = Rcpp::DataFrame::create(_["symbol"] = r.rejected_symbol_, _["reason"] = r.rejected_reason_);
  d["refused"] = Rcpp::DataFrame::create(
    _["symbol"] = r.refused_symbol_, _["reason"] = r.refused_reason_, _["limit"] = array(r.refused_limit_),
    _["attempted"] = array(r.refused_attempted_)
  );
  d["unfilled"] = r.unfilled_;
  d["gaps"] = r.gaps_;
  d["unvalued_bars"] = r.unvalued_bars_;
  d["aborted"] = r.aborted_;
  d["overdrawn_bars"] = r.overdrawn_bars_;
  d["unchecked_fill_causality"] = r.unchecked_fill_causality_;
  d["lowest_cash"] = number(r.lowest_cash_);
  d["market_price_rule"] = r.market_price_rule_;
  d["market_fills_by_rule"] = r.market_fills_by_rule_;
  d["expired_day_orders"] = r.expired_day_orders_;
  d["multiple_instruments"] = r.multiple_instruments_;
  d["cost_totals_incomplete"] = r.cost_totals_incomplete_;
  d["volume_ignored"] = r.volume_ignored_;
  d["bar_tape_unverified"] = r.bar_tape_unverified_;
  d["sellable_is_whole_holding"] = r.sellable_is_whole_holding_;
  d["buying_power_is_ledger_cash"] = r.buying_power_is_ledger_cash_;
  d["periods_per_year"] = number(r.periods_per_year_);
  d["currency"] = r.currency_;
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
  const Rcpp::List& strategy, const std::vector<std::string>& symbols, SEXP settings, const std::string& interval,
  const std::string& stamp
) {
  const auto kept = ratl::with_places(strategy);
  auto replay = ratl::make_replay(kept, symbols, *Rcpp::XPtr<ratl::Settings>(settings), interval, stamp);
  return Rcpp::XPtr<ratl::Replay>(replay.release(), true, R_NilValue, kept);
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
  block.symbol_.reserve(n);
  block.bars_.reserve(n);
  block.ends_.reserve(n);
  for (std::size_t i = 0; i < n; ++i) {
    block.symbol_.push_back(static_cast<std::size_t>(symbol[i] - 1));
    block.bars_.push_back(
      ratl::bar_of(
        columns.time[i], columns.open[i], columns.high[i], columns.low[i], columns.close[i], columns.volume[i], s,
        i + ratl::Package::first_row
      )
    );
    block.ends_.push_back(ratl::atl::bar_period_end(block.bars_.back(), run.interval(), run.stamp()));
  }
  run.feed_block(block);
}

// [[Rcpp::export(rng = false)]]
Rcpp::List replay_finish(SEXP replay) {
  return ratl::to_list(ratl::replay_of(replay).finish());
}
