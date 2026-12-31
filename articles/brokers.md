# Trading at a broker

``` r

library(ratl)
```

[`trade()`](https://algotradelib.github.io/ratl/reference/trade.md) runs
a strategy at one of algotradelib’s brokers as it does on the mock, with
`broker =` and the symbols in place of the bars. **It places orders.**
It runs until Ctrl-C, withdraws its own open orders, and returns once
the broker shows them gone. Trading at a broker is available on Linux
and macOS, not on Windows.

## A login

[`login()`](https://algotradelib.github.io/ratl/reference/login.md) asks
for a broker’s login and stores it in the system’s key store. Nothing
typed is shown, and nothing is sent to the broker.

``` r

login("kis") # the demo
login("upbit", env = "real") # a real account
```

On a Linux without a desktop, `options(keyring_backend = "file")` keeps
the logins in an encrypted file.

Without a stored login,
[`trade()`](https://algotradelib.github.io/ratl/reference/trade.md)
reads the broker’s environment variables. A stored login that cannot be
read, or that is not for the environment asked for, stops the start
instead.

| Broker | `env = "demo"` | `env = "real"` |
|----|----|----|
| KIS | `KIS_DEMO_API_KEY`, `KIS_DEMO_SECRET_KEY`, `KIS_DEMO_ACCOUNT_NUMBER` | `KIS_API_KEY`, `KIS_SECRET_KEY`, `KIS_ACCOUNT_NUMBER` |
| Kiwoom | `KIWOOM_DEMO_API_KEY`, `KIWOOM_DEMO_SECRET_KEY` | `KIWOOM_API_KEY`, `KIWOOM_SECRET_KEY` |
| Toss Securities | none | `TOSS_API_KEY` (the client ID), `TOSS_SECRET_KEY` |
| Alpaca | `ALPACA_DEMO_API_KEY`, `ALPACA_DEMO_SECRET_KEY` | `ALPACA_API_KEY`, `ALPACA_SECRET_KEY` |
| Upbit | none | `UPBIT_API_KEY` (the access key), `UPBIT_SECRET_KEY` |
| Binance | `BINANCE_DEMO_API_KEY`, `BINANCE_DEMO_SECRET_KEY` | `BINANCE_API_KEY`, `BINANCE_SECRET_KEY` |

The names are algotradelib’s:
[`login_variables.hpp`](https://algotradelib.github.io/algotradelib/login__variables_8hpp.html)
lists them all.

## A run

``` r

hold <- strategy("Hold", on_bar = function(ctx, bar) ctx$target(bar$symbol, 1))

result <- trade(
  hold(),
  "005930",
  journal = "kis-demo.jsonl",
  broker = "kis",
  interval = "1m",
  limit_offset = 0.01
)
result$open_orders
```

`interval` is one the broker gives bars for, such as `"1m"` or `"1d"`.
`env = "demo"` trades the broker’s demo account and is the default; Toss
Securities and Upbit have none. `env = "real"` trades real money at any
of the brokers, and is always written out. `limit_offset` sends each
target as a limit that far from the last close; without it a target is a
market order. `fills`, `orders` and `positions` are `NULL` at a broker,
and `cash` too unless the run has `cash =`; `open_orders` is a data
frame of the others’ orders left on the symbols.

## What every run does

- Ctrl-C is the normal stop. A request already sent is finished first,
  so the stop can take some seconds. While the run is starting it
  reaches the caller as an interrupt, with no result. It does so too,
  once the orders are withdrawn, if it arrives while a calling handler
  of your own runs, such as a logger around
  [`trade()`](https://algotradelib.github.io/ratl/reference/trade.md).
- An error in a handler withdraws the run’s orders before it reaches
  you. If an order could not be withdrawn, the attribute `withdrawal` of
  the error says what is left. The handler’s
  [`traceback()`](https://rdrr.io/r/base/traceback.html) is not kept,
  since the error waits for the withdrawal.
- Any order resting on the run’s symbols refuses the start, one of an
  earlier run too: cancel it by hand.
- The run may cancel only the orders the broker acknowledged to it.
  Where the broker never gives an order’s number to another (Alpaca,
  Upbit), that is for the run’s life; elsewhere only on the market day
  on which it was both sent and acknowledged. An order of the run’s from
  an earlier market day is no longer its own: Ctrl-C does not cancel it
  and is an error that names it.
- Another’s order is never cancelled. It holds its symbol: nothing is
  placed there while the broker lists it, and so does an order whose
  cancel was refused or failed.
- The run sees only the orders the broker lists, so its symbols are its
  alone meanwhile: no order on them by hand, in an app or by cmdatl.
- One ratl or pyatl run of a user trades at a broker and environment on
  a computer at a time, whatever the journal.
- A journal belongs to one broker, environment, key and account. Give
  the same file again after a stop or a crash, and settle what it still
  waits for before changing the key.
- `ctx$target(symbol, 0)` sells the whole holding, fractions included.
- `max_order_value` values a market order at the last price; it may fill
  above it.
- A read at the start refused for the broker’s rate is tried twice more,
  as cmdatl does.
- Access tokens and market calendars are kept where cmdatl keeps them
  (`$XDG_CACHE_HOME/cmdatl`, else `~/.cache/cmdatl`), so ratl, pyatl and
  cmdatl share one token per key.

## Brokers

### KIS (`kis`)

- The demo reads market data with a real login: store both,
  `login("kis")` and `login("kis", env = "real")`, or set both columns
  of variables. That real login needs no account number, unless it
  trades too.
- KIS gives one access token a minute: a start right after another waits
  that minute once.

### Kiwoom (`kiwoom`)

- The run assumes what Kiwoom does not document: a holdings read lists
  every position, and a row’s tradable quantity covers the whole
  holding.
- Kiwoom states no trading calendar: the run checks every minute that
  the market trades that day.

### Toss Securities (`tossinvest`)

- No demo: `env = "real"` trades real money.
- Conditional orders are not listed, so the run does not see them: place
  none on its symbols.

### Alpaca (`alpaca`)

- The demo is Alpaca’s paper trading.
- Alpaca states no buying power: `cash =` is required, what a new run
  may spend, with its fees from `commission`, `min_commission` and
  `sell_tax`. A journal that holds a run goes on with that run’s own
  balance; `result$cash` is its cash as last booked. An order shown
  “accepted” may still need booking on the same journal, even when no
  order is open.
- `ctx$cash()` is `NA` on every bar, since Alpaca states no buying
  power.
- Every buy needs a limit: give `limit_offset`, or `limit =` to
  `ctx$buy()`.
- Positions are the account’s; the run sells only what it bought.

### Upbit (`upbit`)

- No demo: `env = "real"` trades real money.
- A market buy is refused: give `limit_offset`, or `limit =` to
  `ctx$buy()`.

### Binance (`binance`)

- The demo is Binance’s testnet; the login is an API key and its Ed25519
  private key.
  [`login()`](https://algotradelib.github.io/ratl/reference/login.md)
  takes the key’s whole base64 body if it fits on one line; otherwise
  its full PEM text goes through `BINANCE_SECRET_KEY`, or
  `BINANCE_DEMO_SECRET_KEY` for the testnet.
- A buy’s fee can be taken from the coin bought, so a position can be a
  little under its target.
- A limit is good until cancelled, but an order’s number may come back
  on another day: one resting past 00:00 UTC is no longer the run’s.
  Ctrl-C is then an error that names it; cancel it by hand.

## Your own broker

`broker =` also takes an object: a broker written in R, such as one
around a broker’s own R package.
[`broker()`](https://algotradelib.github.io/ratl/reference/broker.md)
collects its methods as
[`strategy()`](https://algotradelib.github.io/ratl/reference/strategy.md)
does a strategy’s, and
[`?broker`](https://algotradelib.github.io/ratl/reference/broker.md)
says what each takes and returns; nothing is compiled.

This is a whole one: a paper account in memory, on a market open all
day. A broker around its own package keeps the methods’ shape and calls
the package where this one reads its own table.

``` r

paper <- broker(
  "paper",
  market = list(country = "KR", venue = "unspecified", currency = "KRW"),
  intervals = "1m"
)

paper$initialize <- function(cash = 1000000) {
  self$cash <- cash
  self$held <- c()
  # Every column is there before the first order: no rows then mean no orders.
  self$orders <- data.frame(
    reference = character(),
    symbol = character(),
    side = character(),
    type = character(),
    quantity = character(),
    limit = character(),
    time_in_force = character(),
    session = character(),
    status = character(),
    ordered_at = Sys.time()[0],
    filled = character(),
    average_price = character()
  )
}

# A price for each minute, a whole number of KRW.
paper$price <- function(minute = floor(as.numeric(Sys.time()) / 60)) {
  round(10000 + 100 * sin(minute / 5))
}

# Fills the open orders the price has reached; a real broker does this itself.
paper$match <- function() {
  price <- self$price()
  for (i in which(self$orders$status == "open")) {
    order <- self$orders[i, ]
    sign <- if (order$side == "buy") 1 else -1
    limit <- as.numeric(order$limit)
    if (!is.na(limit) && sign * price > sign * limit) {
      next
    }
    quantity <- sign * as.numeric(order$quantity)
    self$held[order$symbol] <- sum(self$held[order$symbol], quantity, na.rm = TRUE)
    self$cash <- self$cash - quantity * price
    self$orders$status[i] <- "filled"
    self$orders$filled[i] <- order$quantity
    self$orders$average_price[i] <- sprintf("%.0f", price)
  }
}
```

The login, and what the run reads:

``` r

paper$connect <- function(env) {
  if (env != "demo") {
    stop("the paper account is demo only")
  }
  "paper-1"
}

paper$quote <- function(symbol) list(price = self$price())

paper$bars <- function(symbol, interval, count) {
  # A minute's bar is there once the minute is over.
  minute <- floor(as.numeric(Sys.time()) / 60)
  minutes <- seq(minute - count, minute - 1)
  close <- self$price(minutes)
  data.frame(
    time = as.POSIXct(minutes * 60, tz = "UTC"),
    open = close,
    high = close,
    low = close,
    close = close,
    volume = 1
  )
}

paper$instrument <- function(symbol) {
  list(ticks = data.frame(from = 0, size = 1), lot_size = 1)
}

paper$holdings <- function() {
  self$match()
  held <- self$held[self$held != 0]
  data.frame(
    symbol = as.character(names(held)),
    quantity = as.numeric(held),
    sellable = as.numeric(held),
    price = rep(NA, length(held))
  )
}

# It holds no cash back for open buys; a real broker does.
paper$buying_power <- function() {
  self$match()
  self$cash
}

paper$working_orders <- function() {
  self$match()
  self$orders[self$orders$status == "open", ]
}

paper$order_history <- function(start, end) {
  self$match()
  day <- as.Date(self$orders$ordered_at, tz = "UTC")
  self$orders[start <= day & day <= end, ]
}

paper$calendar <- function(start) {
  data.frame(
    date = start + 0:6,
    open = TRUE,
    regular_open = NA,
    regular_close = NA,
    extended_open = NA,
    extended_close = NA
  )
}
```

And what it sends:

``` r

paper$place <- function(order) {
  self$match()
  limit <- if (is.null(order$limit)) NA_character_ else order$limit
  price <- if (is.na(limit)) self$price() else as.numeric(limit)
  if (order$side == "buy" && as.numeric(order$quantity) * price > self$cash) {
    stop(refused("NO_CASH", "not enough cash"))
  }
  # The broker's order number.
  reference <- as.character(nrow(self$orders) + 1)
  self$orders[nrow(self$orders) + 1, ] <- list(
    reference,
    order$symbol,
    order$side,
    order$type,
    order$quantity,
    limit,
    order$time_in_force,
    order$session,
    "open",
    Sys.time(),
    "0",
    NA
  )
  self$match()
  reference
}

paper$cancel <- function(reference, order) {
  self$match()
  row <- self$orders$reference == reference
  if (!identical(self$orders$status[row], "open")) {
    stop(refused("NOT_OPEN", paste("order", reference, "is not open")))
  }
  self$orders$status[row] <- "canceled"
  NULL
}
```

It trades each minute until Ctrl-C:

``` r

# The account starts anew each time, so its journal does too.
account <- paper()
trade(hold(), "PAPER1", journal = tempfile(), broker = account, interval = "1m")
account$orders
```

- `connect` reads the broker’s own login, for example from environment
  variables; `env` says demo or real.
- A missing method, an `env` other than `"demo"` or `"real"`, or,
  without `calendar`, `intervals` without `"1d"` refuses the start
  before `connect`.
- An amount is decimal text or a whole number. A double such as `0.07`
  is refused, since it is not exactly that price: keep the text the
  broker sent. Text is plain digits: `as.character(1e-5)` gives
  `"1e-05"`, which is refused; `sprintf("%.8f", x)` writes it out.
- The run reads `calendar(start)` every six hours, `start` being today
  in the market. Its hours govern orders that open or increase a
  position; an order that only closes toward flat can still be sent
  outside them. Hours outside their own date, or a row that cannot be
  read, fail the read, and each failed read is written to stderr.
- A frame with a wrong or a missing column is a failed read as a whole,
  never “no orders”: without rows it still has every column.
- Without `buying_power`, the run needs `cash =`, and every buy a limit:
  give `limit_offset`, or `limit =` to `ctx$buy()`.
- `place` and `cancel` call `stop(refused(...))` only where the broker’s
  document says the order was declined. Any other error, a returned
  [`refused()`](https://algotradelib.github.io/ratl/reference/broker.md)
  and any other answer are an unknown outcome: the journal records it,
  and the run holds the symbol until the order list or the history
  settles it.
- [`refused()`](https://algotradelib.github.io/ratl/reference/broker.md)
  with `retry_after` is a refusal for the broker’s rate: no method is
  called until then. ratl holds no other call; a broker with a request
  limit keeps to it itself.
- Ctrl-C during a method is the run’s: a read fails, a place or a cancel
  is an unknown outcome, and the run sends no more orders, stops and
  withdraws the orders the broker acknowledged. An order whose place had
  an unknown outcome and still rests is not withdrawn: Ctrl-C is then an
  error that names it; cancel it by hand.
- A reference names one order of the account for the market day, the
  same string everywhere. With `unique_order_references = TRUE` it names
  that order for good, and the run may cancel it on a later day too.
- The journal belongs to the broker’s `name`, `env` and the account
  number from `connect`.
- The broker takes limit and market orders, in the regular session,
  without a client order id; no replacement, partial cancel or order
  stream.
- Without `calendar`, the run checks the market day with the daily bar,
  every minute, within the stated hours.
