# Trade a strategy on a mock broker

Runs `strategy` through the live trading loop. No real order is sent: a
mock market moves through `data` in 15-minute steps without waiting.
When the data ends, open orders are withdrawn and positions are kept.

## Usage

``` r
trade(
  strategy,
  data,
  journal,
  broker = "mock",
  env = NULL,
  warmup = 0,
  interval = "1d",
  stamp = "open",
  cash = 1e+08,
  commission = 0,
  min_commission = 0,
  sell_tax = 0,
  slippage_ticks = 0,
  scale = 4,
  limit_offset = NULL
)
```

## Arguments

- strategy:

  As for
  [`backtest()`](https://algotradelib.github.io/ratl/reference/backtest.md).
  Its targets and orders are sent once the handler has returned.
  `ctx$cash()` is what may still be spent, and `NA` in `on_start`.

- data:

  A named list of data frames with daily bars, one per symbol, as
  [`backtest()`](https://algotradelib.github.io/ratl/reference/backtest.md)
  takes them.

- journal:

  The path of the file the run writes its orders to. One that holds an
  earlier run's orders is refused.

- broker:

  `"mock"`.

- env:

  `NULL`: the mock broker has no environments.

- warmup:

  How many periods the strategy is shown first, as history: its targets
  and orders on them are not sent.

- interval:

  `"1d"`.

- stamp:

  `"open"` if a bar's time is its period's start, `"close"` if its end.

- cash:

  Starting cash, KRW. This and the costs are numbers, exact to 15
  digits, or decimal text.

- commission:

  Commission rate on every fill: 0.00015 is 0.015 %.

- min_commission:

  Minimum commission per fill, KRW.

- sell_tax:

  Tax rate on sales.

- slippage_ticks:

  Price ticks against the order on each fill.

- scale:

  Decimal places kept in prices and volumes.

- limit_offset:

  Sends a target as a limit this far from its symbol's last close: 0.01
  is 1 % above it for a buy and 1 % below for a sell, on the price grid
  on the safe side. At least 0 and below 0.3, a number or decimal text.
  A target equal to the position is sent without a price, and one
  without a close yet is refused. `NULL` sends a market order.

## Value

A list of class `ratl_trade`. Times are `POSIXct` in UTC, on the mock
market's clock.

- `ending`:

  `"clean"`: every order was filled or withdrawn. Any other ending is an
  error.

- `fills`:

  A data frame with one row per fill: `time`, `symbol`, `side` (`"buy"`
  or `"sell"`), `order_id`, `quantity`, `price` (slippage included),
  `commission` and `tax`.

- `orders`:

  A data frame with one row per order the broker accepted: `time`,
  `symbol`, `side`, `order_id`, `quantity` and `status` (`"filled"` or
  `"canceled"`).

- `refused`:

  How many orders the run's checks or the broker refused, such as a buy
  above the cash left, or a target `limit_offset` could not price. An
  order asked for again at the next bar counts again.

- `cash`:

  The cash at the end, KRW.

- `positions`:

  The shares held at the end, a numeric vector named by symbol.

- `journal`:

  The path of the journal.

## Details

An error in a handler, or Ctrl-C, withdraws the open orders and then
reaches the caller as it is; no handler is called again, `on_stop`
included. With `options(error = )` set to something that ends R, as some
scripts do, R ends before the orders are withdrawn.

It is also an error if the run did not end cleanly, such as when its
journal could not be written. After an error in the strategy, that is
only a line on stderr.

One order per symbol is sent until it is accounted for. A target waits
for that; a buy or sell is dropped, as is one in `on_start`, and is not
counted in `refused`. An order asked for in `on_stop` is refused and
counted: the run is already stopping.

## See also

[`backtest()`](https://algotradelib.github.io/ratl/reference/backtest.md)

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
hold <- strategy("Hold", on_bar = function(ctx, bar) ctx$target(bar$symbol, 10))

result <- trade(
  hold(),
  list("005930" = bars),
  journal = tempfile(fileext = ".jsonl"),
  commission = 0.00015
)
result
#> <ratl_trade>
#> Ending: clean
#> Orders: 1, fills: 1, refused: 0
#> Cash: 99,878,982 KRW
#> Positions: 005930 10
result$orders
#>         time symbol side order_id quantity status
#> 1 2026-01-06 005930  buy        1       10 filled
```
