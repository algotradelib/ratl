# Replay bars in steps

One backtest that you feed yourself, in as many steps as you like, and
finish once: for a rolling window, a resampled path, or bars made as the
run goes.
[`backtest()`](https://algotradelib.github.io/ratl/reference/backtest.md)
is a replay fed once.

## Usage

``` r
replay(
  strategy,
  symbols,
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

- symbols:

  Every symbol the replay may receive. Their order breaks ties between
  bars of the same period.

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

An object with:

- `$feed(data)`:

  Feeds a named list of data frames, as
  [`backtest()`](https://algotradelib.github.io/ratl/reference/backtest.md)
  takes them, merged by time.

- `$feed_bars(bars)`:

  Feeds one data frame in the order of its rows; its `symbol` column
  names each bar's symbol.

- `$finish()`:

  Ends the replay and returns the `ratl_backtest`.

- `$symbols`:

  The symbols.

Every bar must be later than the last one fed for its symbol, and end no
earlier than the last one fed. A feed with a wrong bar is an error and
changes nothing. After an error in a handler the replay cannot go on.

## Examples

``` r
bars <- data.frame(
  time = as.Date("2026-01-05") + 0:3,
  open = c(100, 111, 122, 133),
  high = c(105, 116, 127, 138),
  low = c(100, 111, 122, 133),
  close = c(105, 116, 127, 138),
  volume = 1000
)
hold <- strategy("Hold", on_bar = function(ctx, bar) ctx$target(bar$symbol, 10))

run <- replay(hold(), symbols = "005930", market = "kr")
run$feed(list("005930" = bars[1:2, ]))
run$feed(list("005930" = bars[3:4, ]))
run$finish()
#> <ratl_backtest>
#> Bars: 4, fills: 1
#> Equity: 100000000 to 100000270 KRW
#> Return: 0.00027 %
#> Max drawdown: 0 %
#> Sharpe, annualized: 50.12
```
