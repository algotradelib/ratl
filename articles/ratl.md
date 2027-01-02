# Get started

``` r

library(ratl)
```

## A first backtest

A strategy has `on_bar(ctx, bar)` (one bar at a time) or
`on_bars(ctx, bars)` (every symbol’s bar for a period at once), and
optionally `on_start(ctx)` and `on_stop(ctx)`.
`ctx$target(symbol, quantity)` states how many shares to hold; the order
fills at the next bar’s open. `ctx$buy()` and `ctx$sell()` submit one
order instead, at the market or at a limit.

This one holds 100 shares while the 5-day mean is above the 20-day mean:

``` r

crossover <- strategy("Crossover")

crossover$initialize <- function(fast = 5, slow = 20) {
  self$fast <- fast
  self$slow <- slow
  self$closes <- numeric()
}

crossover$on_bar <- function(ctx, bar) {
  self$closes <- tail(c(self$closes, bar$close), self$slow)
  if (length(self$closes) == self$slow) {
    above <- mean(tail(self$closes, self$fast)) > mean(self$closes)
    ctx$target(bar$symbol, if (above) 100 else 0)
  }
}
```

The bars are a data frame per symbol, here a made-up year:

``` r

set.seed(7)
days <- seq(as.Date("2024-01-02"), by = "day", length.out = 350)
days <- days[!format(days, "%u") %in% c("6", "7")]
close <- round(50000 * exp(cumsum(rnorm(length(days), 0, 0.01))), -2)
bars <- data.frame(
  time = days,
  open = close,
  high = close,
  low = close,
  close = close,
  volume = 1e6
)

result <- backtest(
  crossover(),
  list("005930" = bars),
  commission = 0.00015,
  sell_tax = 0.002,
  market = "kr"
)
result
#> <ratl_backtest>
#> Bars: 250, fills: 17
#> Equity: 100000000 to 100237370 KRW
#> Return: 0.237 %
#> Max drawdown: 0.684 %
#> Sharpe, annualized: 0.3618
```

With several symbols in one table,
[`split()`](https://rdrr.io/r/base/split.html) makes the list:
`split(prices, ~symbol)`.

## The result

The fills and the equity curve are data frames.

``` r

head(result$fills)
#>         time symbol side order_id  tag quantity price commission   tax slippage
#> 1 2024-01-31 005930  buy        1 ratl      100 55100        826     0        0
#> 2 2024-02-27 005930 sell        2 ratl      100 55700        835 11140        0
#> 3 2024-03-14 005930  buy        3 ratl      100 56200        843     0        0
#> 4 2024-04-20 005930 sell        4 ratl      100 57100        856 11420        0
#> 5 2024-05-16 005930  buy        5 ratl      100 58700        880     0        0
#> 6 2024-05-23 005930 sell        6 ratl      100 58100        871 11620        0
```

The other elements hold the library’s figures and what did not go as
asked;
[`?backtest`](https://algotradelib.github.io/ratl/reference/backtest.md)
lists them.

``` r

result$sharpe
#> [1] 0.02241155
result$max_drawdown
#> [1] 0.006841356
result$commission_paid
#> [1] 15470
nrow(result$refused)
#> [1] 0
```

## A replay you feed yourself

[`backtest()`](https://algotradelib.github.io/ratl/reference/backtest.md)
replays the bars you give it in time order.
[`replay()`](https://algotradelib.github.io/ratl/reference/replay.md)
takes them in as many steps as you like, and is finished once.

``` r

run <- replay(
  crossover(),
  symbols = "005930",
  commission = 0.00015,
  sell_tax = 0.002,
  market = "kr"
)
for (quarter in split(bars, quarters(bars$time))) {
  run$feed(list("005930" = quarter))
}
run$finish()$closing_equity == result$closing_equity
#> [1] TRUE
```

[`vignette("replay")`](https://algotradelib.github.io/ratl/articles/replay.md)
uses it for resampled paths.
