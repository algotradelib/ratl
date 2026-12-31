# Write a broker

Names a broker and collects its methods, as
[`strategy()`](https://algotradelib.github.io/ratl/reference/strategy.md)
does for a strategy: all in one call, or one at a time with `$<-`.
[`trade()`](https://algotradelib.github.io/ratl/reference/trade.md) then
trades at it, such as one around a broker's own R package.

## Usage

``` r
broker(name, market, ..., intervals = "1d", unique_order_references = FALSE)

refused(code, message, retry_after = NULL)
```

## Arguments

- name:

  The broker and its account namespace, such as `"mybroker-eu"`:
  letters, digits, `-` and `_`. The run's lock and the journal are named
  after it.

- market:

  Where the account trades, a list: `country` (`"KR"` or `"US"`),
  `venue` (`"KRX"`, `"NXT"`, `"COMBINED"` or `"unspecified"`) and
  `currency` (such as `"KRW"`); `open` and `close`, the regular session
  as `"HH:MM"` in local time, the whole day by default; and
  `utc_offset`, the fixed offset that dates the market's day, `"+00:00"`
  by default.

- ...:

  Methods, as named functions: those below, `initialize(...)` and
  helpers of your own. They keep their state in `self`.

- intervals:

  The intervals `bars` gives; without `calendar`, `"1d"` too: the run
  proves the market day with the daily bar.

- unique_order_references:

  Whether the broker never gives an order's reference to another order.
  If `FALSE`, the run cancels an order only on the market day it was
  sent.

- code:

  The broker's code for the refusal, a string.

- message:

  Its message, a string.

- retry_after:

  The seconds the broker asked to wait, 0 to 86400: a refusal for its
  rate, and no method is called until then.

## Value

`broker()` returns a function that makes the broker object for a run;
its arguments go to `initialize()`.

`refused()` returns a condition of class `ratl_refused`, to call
[`stop()`](https://rdrr.io/r/base/stop.html) with.

## Details

Every method returns once the broker has answered, and is an error if it
cannot: its last value is its answer, so pass a lost reply on with
[`stop()`](https://rdrr.io/r/base/stop.html).

- `connect(env)`:

  Logs in to `"demo"` or `"real"` and returns the account's number, a
  string that stays the same for the account. Stop for an `env` the
  broker does not have.

- `quote(symbol)`:

  `list(price = )`, the last traded price.

- `bars(symbol, interval, count)`:

  The latest `count` bars, each stamped at its open, in a data frame as
  [`backtest()`](https://algotradelib.github.io/ratl/reference/backtest.md)
  takes it. During the session, `bars(symbol, "1d", 1)` is the market
  day's bar with its volume so far.

- `holdings()`:

  A data frame of `symbol`, `quantity`, `sellable` (what may be sold
  now) and `price` (what the broker values it at).

- `instrument(symbol)`:

  `list(ticks = , lot_size = )`, each `NULL` or left out if there is
  none. `ticks` is the price grid, a data frame of `from` and `size`:
  from each price upward, its tick size, ascending.

- `place(order)`:

  Sends an order and returns its reference, a string. `order` is a list
  of `symbol`, `side` (`"buy"` or `"sell"`), `type` (`"limit"` or
  `"market"`), `quantity`, `limit` (`NULL` at the market),
  `time_in_force` (`"day"`, `"ioc"`, `"fok"` or `"gtc"`) and `session`
  (`"regular"`); `quantity` and `limit` are decimal text.

- `cancel(reference, order)`:

  Cancels the order placed as `order` and returns `NULL` once the broker
  accepts it.

- `working_orders()`:

  Every open order of the account, a data frame of `reference`,
  `symbol`, `side`, `type`, `quantity`, `limit`, `time_in_force`,
  `session`, `status` (`"open"`, `"partially_filled"`, `"filled"`,
  `"canceled"`, `"rejected"` or `"unknown"`), `ordered_at`, `filled`
  (the quantity) and `average_price`. A type, time in force or session
  that is not one of `order`'s is `"unknown"`.

- `order_history(start, end)`:

  The same for every order of the account placed from `start` to `end`,
  the market's own dates.

- `buying_power()`:

  Optional: what the account may spend, in the market's currency.
  Without it,
  [`trade()`](https://algotradelib.github.io/ratl/reference/trade.md)
  needs `cash =`.

- `calendar(start)`:

  Optional: every market date from `start`, today in the market, a week
  or more, in a data frame of `date`, `open` (whether it trades),
  `regular_open`, `regular_close`, `extended_open` and `extended_close`.
  The two hours of a session are both given or both `NA`; an open date
  without regular hours takes the market's.

An amount is decimal text, such as `"0.07"`, or a whole number up to
2^53 - 1; `0.07` itself is refused, since a double is not exactly that
price. Times are `POSIXct` and dates `Date`. A data frame has every
column named, also where it has no rows. `sellable`, `price`, `limit`,
`average_price` and the hours may be `NA`.

A reference names one order of the account for the market day: the same
string from `place`, in `working_orders` and `order_history`, and to
`cancel`. A broker that numbers orders per symbol composes it, such as
`"BTCUSDT:17"`.

Only `stop(refused(...))` from `place` or `cancel` says that the broker
declined the order: use it only where the broker's document says so.
Anything else that they return, and any other error, is an unknown
outcome: the run holds the symbol until the order list or the history
settles it.

## See also

[`trade()`](https://algotradelib.github.io/ratl/reference/trade.md);
[`vignette("brokers", "ratl")`](https://algotradelib.github.io/ratl/articles/brokers.md)
has a whole broker.

## Examples

``` r
paper <- broker(
  "paper",
  market = list(country = "KR", venue = "KRX", currency = "KRW"),
  intervals = c("1m", "1d")
)

paper$quote <- function(symbol) list(price = "70100")

paper$place <- function(order) stop(refused("NO_CASH", "not enough cash"))
```
