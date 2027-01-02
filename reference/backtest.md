# Backtest a strategy

Replays `data` through a strategy, bar by bar, and reports what it
traded and earned.

## Usage

``` r
backtest(
  strategy,
  data,
  interval = "1d",
  stamp = "open",
  cash = NULL,
  commission = 0,
  min_commission = 0,
  sell_tax = 0,
  slippage_ticks = 0,
  scale = 4,
  shorts = FALSE,
  fill = "next-open",
  periods_per_year = NULL,
  market = "us",
  price_rule = NULL
)
```

## Arguments

- strategy:

  A strategy object, made by a
  [`strategy()`](https://algotradelib.github.io/ratl/reference/strategy.md)
  such as `momentum()`, or a list with the same handlers. It keeps its
  state, so make a new one for each run.

- data:

  A named list of data frames, one per symbol, with the columns `time`,
  `open` (optional), `high`, `low`, `close` and `volume`. `time` is
  `Date`, read as midnight UTC, or `POSIXct`. Use
  [`as.Date()`](https://rdrr.io/r/base/as.Date.html) for daily bars, and
  `tz =` with [`as.POSIXct()`](https://rdrr.io/r/base/as.POSIXlt.html),
  which otherwise takes your computer's time zone. The order of the list
  breaks ties between bars of the same period.

- interval:

  The bars' interval, a count and a unit: `"1m"`, `"5m"`, `"1h"`,
  `"1d"`, `"1w"` or `"1mo"`, for example.

- stamp:

  `"open"` if a bar's time is its period's start, `"close"` if its end.

- cash:

  Starting cash; `NULL` is 100,000, or 100,000,000 on a market in KRW.
  This and the costs are numbers, exact to 15 digits, or decimal text.

- commission:

  Commission rate on every fill: 0.00015 is 0.015 %.

- min_commission:

  Minimum commission per fill.

- sell_tax:

  Tax rate on sales.

- slippage_ticks:

  Price ticks against the order on each fill. They do nothing where the
  market has none: see `price_rule`.

- scale:

  Decimal places kept in prices and volumes.

- shorts:

  Whether a sale may sell shares not held; if not, it is refused whole.
  No borrowing cost or margin is modelled.

- fill:

  The price of a market order, which fills on the symbol's next bar:
  `"next-open"`, that bar's open; `"next-close"`, its close, for bars of
  a day or less; or `"decision-close"`, the last close when the order
  was decided, which is optimistic.

- periods_per_year:

  Periods in a year for `annualized_sharpe`; `NULL` counts them from the
  equity curve.

- market:

  The market of every symbol: `"us"` (USD), `"kr"` (KRX stocks in KRW),
  `"crypto"` (KRW) or `"crypto-usdt"` (USDT). It decides the currency,
  the trading session, the default cash and the prices an order may
  have: KRX's ticks on `"kr"`, any price on the others. Quantities are
  whole numbers on each.

- price_rule:

  `"us-equity"` puts `"us"` on the US equity grid: \$0.01 from \$1,
  \$0.0001 below. Limits are rounded onto it, and `slippage_ticks` steps
  on it. `NULL` is the market's own.

## Value

A list of class `ratl_backtest`. A time is the end of a bar's period,
`POSIXct` in UTC, and a figure the run does not have is `NA`.

- `bars`:

  Bars replayed.

- `fills`:

  A data frame with one row per fill: `time`, `symbol`, `side` (`"buy"`
  or `"sell"`), `order_id`, `tag`, `quantity`, `price` (slippage
  included), `commission`, `tax` and `slippage` (per share).

- `equity`:

  A data frame with the equity curve: `time`, `equity` and
  `period_return`, the return since the point before.

- `opening_equity`, `closing_equity`:

  The first and last equity, as exact decimal text.

- `halted`:

  Why the run stopped early, or `NA`.

- `total_return`, `max_drawdown`:

  Fractions: 0.05 is 5 %.

- `sharpe`, `sortino`:

  Per period, not annualized.

- `annualized_sharpe`, `periods_per_year`:

  `sharpe` times the square root of `periods_per_year`, and that number.
  Counted from a run much shorter than a year, it can be inflated.

- `turnover`:

  Everything traded, divided by the opening equity.

- `commission_paid`, `tax_paid`, `slippage_paid`:

  Costs.

- `rejected`:

  A data frame of targets that gave no order: `symbol` and `reason`.

- `refused`:

  A data frame of orders refused by a limit: `symbol`, `reason`, `limit`
  and `attempted`.

- `unfilled`, `aborted`, `expired_day_orders`:

  Orders still waiting at the end, cleared by a halt, and expired with
  their session.

- `gaps`, `unvalued_bars`:

  Bars that did not follow the bar before them, and bars whose equity
  could not be computed exactly.

- `lowest_cash`, `overdrawn_bars`:

  The lowest cash below zero, and the bars that ended there: a buy is
  not capped at the cash.

- `unchecked_fill_causality`:

  Fill decisions that could not be checked against the time of their
  bar.

- `market_price_rule`, `market_fills_by_rule`:

  The `fill` rule if not the default, and the fills it priced.

- `multiple_instruments`:

  Whether more than one symbol traded: symbols chosen today flatter the
  past.

- `cost_totals_incomplete`:

  Whether a cost could not be summed.

- `volume_ignored`, `bar_tape_unverified`, `sellable_is_whole_holding`,
  `buying_power_is_ledger_cash`:

  Always `TRUE`: fills are not capped by the volume, the bars' exchange
  is not known, every share held can be sold, and cash settles at once.

- `currency`:

  The currency of every amount, the market's.

## Details

An error in the strategy reaches the caller as it is.

## See also

[`replay()`](https://algotradelib.github.io/ratl/reference/replay.md) to
feed the bars in steps.

## Examples

``` r
bars <- data.frame(
  time = as.Date("2026-01-05") + 0:5,
  open = c(12000, 12100, 12500, 12300, 11900, 12200),
  high = c(12200, 12600, 12600, 12400, 12300, 12500),
  low = c(11900, 12000, 12200, 11800, 11900, 12100),
  close = c(12100, 12500, 12300, 11900, 12200, 12400),
  volume = 1000
)

momentum <- strategy("Momentum")
momentum$initialize <- function(quantity = 100) {
  self$quantity <- quantity
  self$last <- NULL
}
momentum$on_bar <- function(ctx, bar) {
  if (!is.null(self$last)) {
    ctx$target(bar$symbol, if (bar$close > self$last) self$quantity else 0)
  }
  self$last <- bar$close
}

result <- backtest(
  momentum(quantity = 1000),
  list("005930" = bars),
  commission = 0.00015,
  market = "kr"
)
result
#> <ratl_backtest>
#> Bars: 6, fills: 3
#> Equity: 100000000 to 99994450 KRW
#> Return: -0.00555 %
#> Max drawdown: 0.204 %
#> Sharpe, annualized: -0.139
result$fills
#>         time symbol side order_id  tag quantity price commission tax slippage
#> 1 2026-01-08 005930  buy        1 ratl     1000 12500       1875   0        0
#> 2 2026-01-09 005930 sell        2 ratl     1000 12300       1845   0        0
#> 3 2026-01-11 005930  buy        3 ratl     1000 12200       1830   0        0
```
