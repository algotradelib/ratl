# Trade a strategy on a mock broker or at a real one

Runs `strategy` through the live trading loop. On the mock no real order
is sent: the market moves through `data` in 15-minute steps without
waiting. When the data ends, open orders are withdrawn and positions are
kept.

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
  stamp = NULL,
  cash = NULL,
  commission = NULL,
  min_commission = NULL,
  sell_tax = NULL,
  slippage_ticks = NULL,
  scale = NULL,
  limit_offset = NULL,
  max_order_value = NULL,
  max_position = NULL,
  max_gross_exposure = NULL,
  max_orders_per_minute = NULL,
  market = NULL,
  price_rule = NULL
)
```

## Arguments

- strategy:

  As for
  [`backtest()`](https://algotradelib.github.io/ratl/reference/backtest.md).
  Its targets and orders are sent once the handler has returned.
  `ctx$cash()` is what may still be spent, and `NA` in `on_start`; at a
  broker that states no buying power, `NA` on every bar.

- data:

  On the mock, a named list of data frames with daily bars, one per
  symbol, as
  [`backtest()`](https://algotradelib.github.io/ratl/reference/backtest.md)
  takes them. At a broker, the symbols, such as `c("005930", "000660")`.

- journal:

  The path of the file the run writes its orders to. On the mock, one
  that holds an earlier run's orders is refused. At a broker, give the
  same file again after a stop or a crash; it belongs to one broker,
  environment, key and account, so settle what it still waits for before
  changing the key.

- broker:

  `"mock"`; one of the library's brokers: `"kis"`, `"kiwoom"`,
  `"tossinvest"`, `"alpaca"`, `"upbit"` or `"binance"`; or a
  [`broker()`](https://algotradelib.github.io/ratl/reference/broker.md)
  of your own.
  [`login()`](https://algotradelib.github.io/ratl/reference/login.md)
  stores a login at one of the library's. Without one, the broker's
  environment variables are read, such as `UPBIT_API_KEY` and
  `UPBIT_SECRET_KEY`.

- env:

  At a broker, `"demo"`, the default where it has one, or `"real"` to
  trade real money, which is always written out.

- warmup:

  How many periods the strategy is shown first, as history: its targets
  and orders on them are not sent.

- interval:

  `"1d"` on the mock. At a broker, one it gives bars for, from `"1m"` to
  `"4h"` or `"1d"`.

- stamp, slippage_ticks, scale, market, price_rule:

  As for
  [`backtest()`](https://algotradelib.github.io/ratl/reference/backtest.md),
  whose defaults hold; the mock only.

- cash, commission, min_commission, sell_tax:

  As for
  [`backtest()`](https://algotradelib.github.io/ratl/reference/backtest.md)
  on the mock, whose defaults hold. At a broker that states no buying
  power `cash` is required: what a new run may spend, its fees from the
  other three. A journal that holds a run goes on with that run's own
  balance.

- limit_offset:

  Sends a target as a limit this far from its symbol's last close: 0.01
  is 1 % above it for a buy and 1 % below for a sell, on the price grid
  on the safe side. At least 0 and below 0.3, a number or decimal text.
  A target equal to the position is sent without a price, and one
  without a close yet is refused. `NULL` sends a market order.

- max_order_value, max_position, max_gross_exposure:

  Limits at a broker: an order's value, a symbol's quantity, and the
  value of everything held and on order. An order over one is refused,
  not made smaller. A market order is valued at the last price and may
  fill above it.

- max_orders_per_minute:

  A limit at a broker.

## Value

A list of class `ratl_trade`. Times are `POSIXct` in UTC, on the mock
market's clock.

- `ending`:

  `"clean"`: every order was filled or withdrawn. Any other ending is an
  error.

- `fills`:

  A data frame with one row per fill: `time`, `symbol`, `side` (`"buy"`
  or `"sell"`), `order_id`, `quantity`, `price` (slippage included),
  `commission` and `tax`. `NULL` at a broker.

- `orders`:

  A data frame with one row per order the mock broker accepted: `time`,
  `symbol`, `side`, `order_id`, `quantity` and `status` (`"filled"` or
  `"canceled"`). `NULL` at a broker.

- `refused`:

  How many orders the run's checks or the broker refused, such as a buy
  above the cash left, or a target `limit_offset` could not price. An
  order asked for again at the next bar counts again.

- `cash`:

  The cash at the end. At a broker, with `cash =`, the run's cash as
  last booked; else `NULL`.

- `positions`:

  The shares held at the end, a numeric vector named by symbol. `NULL`
  at a broker.

- `open_orders`:

  At a broker, a data frame of the orders not the run's own resting on
  its symbols at the end, which it left: `symbol`, `side`, `order_id`,
  `quantity` and `limit`.

- `journal`:

  The path of the journal.

- `currency`:

  The run's currency, its market's.

## Details

**At a broker this places orders.** It runs until Ctrl-C, then withdraws
its open orders and returns once the broker shows them gone.
[`vignette("brokers", "ratl")`](https://algotradelib.github.io/ratl/articles/brokers.md)
says what each broker adds.

An error in a handler withdraws the open orders and then reaches the
caller as it is. So does Ctrl-C on the mock. At a broker Ctrl-C is the
normal stop and the result is returned; a request already sent is
finished first. After an error or Ctrl-C no handler is called again,
`on_stop` included. While the run is starting, Ctrl-C reaches the caller
as an interrupt, with no result. If it arrives while a calling handler
of your own runs, such as a logger around `trade()`, the orders are
withdrawn, and the interrupt then reaches the caller instead of the
result.

It is also an error if the run did not end cleanly, such as when its
journal could not be written or an order of its own is not shown gone,
which the message names. After an error in the strategy, that is a line
on stderr, and at a broker also the attribute `withdrawal` of the
strategy's error. At a broker a handler's
[`traceback()`](https://rdrr.io/r/base/traceback.html) is not kept,
since its error waits for the withdrawal.

On the mock, with `options(error = )` set to something that ends R, as
some scripts do, R ends before the orders are withdrawn. At a broker
that option waits until they are.

One order per symbol is sent until it is accounted for. A target waits
for that; a buy or sell is dropped, as is one in `on_start`, and is not
counted in `refused`. An order asked for in `on_stop` when the mock's
data ends is refused and counted: the run is already stopping.
`ctx$target(symbol, 0)` sells the whole holding, fractions included.

At a broker:

- Only a bar that ends after the start may trade; ask for orders in a
  bar handler, not in `on_start`.

- Any order resting on the symbols refuses the start, one of an earlier
  run too: cancel it by hand. The run may cancel only the orders the
  broker acknowledged to it: for the run's life where the broker never
  gives an order's number to another, else only one both sent and
  acknowledged on the market day it is cancelled on; one it may no
  longer cancel makes the stop an error. Another's order is never
  cancelled: it, and an order whose cancel was refused or failed, keeps
  the run from placing on that symbol while the broker lists it.

- The run sees only listed orders, so its symbols are its alone: no
  order by hand, by cmdatl or in an app on them meanwhile. One ratl or
  pyatl run of a user trades at a broker and environment on a computer
  at a time.

- With `cash =`, an order shown "accepted" may still need booking on the
  same journal, even when no order is open.

## See also

[`backtest()`](https://algotradelib.github.io/ratl/reference/backtest.md),
[`login()`](https://algotradelib.github.io/ratl/reference/login.md),
[`broker()`](https://algotradelib.github.io/ratl/reference/broker.md)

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
  commission = 0.00015,
  market = "kr"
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

if (FALSE) { # \dontrun{
# Places orders on Binance's testnet, until Ctrl-C.
trade(
  hold(),
  "XRPUSDT",
  journal = "run.jsonl",
  broker = "binance",
  interval = "1m",
  limit_offset = 0.01
)
} # }
```
