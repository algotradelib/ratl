# Write a strategy

Names a strategy and collects its methods: all in one call, or one at a
time with `$<-`.

## Usage

``` r
strategy(name, ...)
```

## Arguments

- name:

  The strategy's name.

- ...:

  Methods, as named functions: one of `on_bar(ctx, bar)` and
  `on_bars(ctx, bars)`, and optionally `initialize(...)`,
  `on_start(ctx)`, `on_stop(ctx)` and helpers of your own. They keep
  their state in `self`, and see the objects where `strategy()` was
  called.

## Value

A function that makes the strategy object for one run; its arguments go
to `initialize()`.

## Details

The handlers are called with:

- `ctx$target(symbol, quantity)`:

  Hold this many shares; 0 closes the position, and a target below zero
  needs `shorts = TRUE`. Set it once per symbol in a call: two targets
  add up.

- `ctx$buy(symbol, quantity, limit = NULL)`,
  `ctx$sell(symbol, quantity, limit = NULL)`:

  Submit one order for the day, at the market or at a limit, which is
  rounded to the price tick: down for a buy, up for a sell. A symbol
  takes either a target or orders in one call.

- `ctx$position(symbol)`, `ctx$cash()`:

  The shares held, and the cash.

- `ctx$now`:

  The end of the period, `POSIXct` in UTC.

- `bar`:

  `symbol`, `time` (the period's end), `open`, `high`, `low`, `close`
  and `volume`; `open` is `NA` when the data has none.

- `bars`:

  A list with every symbol's bar for the period.

`ctx` works only inside a handler. An error in a handler ends the run.

## See also

[`backtest()`](https://algotradelib.github.io/ratl/reference/backtest.md)

## Examples

``` r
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

momentum(quantity = 10)
#> <Momentum>
#>   Public:
#>     clone: function (deep = FALSE) 
#>     initialize: function (quantity = 100) 
#>     last: NULL
#>     on_bar: function (ctx, bar) 
#>     quantity: 10

# The same in one call
hold <- strategy("Hold", on_bar = function(ctx, bar) ctx$target(bar$symbol, 10))
```
