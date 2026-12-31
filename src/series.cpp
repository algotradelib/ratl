#include <ratl/arrays.hpp>
#include <ratl/series.hpp>

#include <limits>
#include <memory>
#include <string>
#include <utility>

// [[Rcpp::export(rng = false)]]
SEXP make_series(
  const std::string& symbol, SEXP bars, const std::string& interval, const std::string& stamp, SEXP scale
) {
  const auto columns = ratl::columns_of(bars, symbol);
  const auto n = columns.time.size();
  const auto s = ratl::checked_scale(ratl::whole_of(scale, "scale", std::numeric_limits<int>::max()));
  auto series = std::make_unique<ratl::Series>();
  series->symbol = symbol;
  series->interval = ratl::parse_interval(interval);
  series->stamp = ratl::parse_stamp(stamp);
  series->bars.reserve(n);
  for (std::size_t i = 0; i < n; ++i) {
    series->bars.push_back(
      ratl::bar_of(
        columns.time[i], columns.open[i], columns.high[i], columns.low[i], columns.close[i], columns.volume[i], s, i
      )
    );
  }
  ratl::order_series(*series);
  return Rcpp::XPtr<ratl::Series>(series.release());
}

// [[Rcpp::export(rng = false)]]
SEXP make_settings(
  const std::string& cash, const std::string& commission, const std::string& min_commission,
  const std::string& sell_tax, SEXP slippage_ticks, bool shorts, const std::string& fill, SEXP periods_per_year
) {
  ratl::Settings settings;
  settings.cash = cash;
  settings.commission = commission;
  settings.min_commission = min_commission;
  settings.sell_tax = sell_tax;
  settings.slippage_ticks = ratl::whole_of(slippage_ticks, "slippage_ticks", std::numeric_limits<int>::max());
  settings.shorts = shorts;
  settings.fill = fill;
  if (periods_per_year != R_NilValue) {
    settings.periods_per_year = ratl::number_of(periods_per_year, "periods_per_year");
  }
  return Rcpp::XPtr<ratl::Settings>(new ratl::Settings(std::move(settings)));
}
