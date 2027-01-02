# Measures of your own

``` r

library(ratl)
```

[`backtest()`](https://algotradelib.github.io/ratl/reference/backtest.md)
reports the library’s figures, and gives the fills and the equity curve
as data frames, so any other measure is computed from them.

``` r

set.seed(1)
days <- seq(as.Date("2024-01-02"), by = "day", length.out = 700)
days <- days[!format(days, "%u") %in% c("6", "7")]
close <- round(20000 * exp(cumsum(rnorm(length(days), 0.0002, 0.012))), -1)
bars <- data.frame(
  time = days,
  open = close,
  high = close,
  low = close,
  close = close,
  volume = 1e6
)

momentum <- strategy("Momentum")

momentum$initialize <- function() {
  self$closes <- numeric()
}

momentum$on_bar <- function(ctx, bar) {
  self$closes <- tail(c(self$closes, bar$close), 21)
  if (length(self$closes) == 21) {
    ctx$target(bar$symbol, if (bar$close > self$closes[1]) 200 else 0)
  }
}

result <- backtest(
  momentum(),
  list("005930" = bars),
  commission = 0.00015,
  sell_tax = 0.002,
  market = "kr"
)
```

## The library’s figures, recomputed

`result$equity$period_return` is the series the library’s Sharpe and
Sortino are computed from: `NA` on the first point, and wherever the
library has no return.

``` r

equity <- result$equity$equity
returns <- result$equity$period_return
returns <- returns[!is.na(returns)]
data.frame(
  figure = c("total return", "max drawdown", "Sharpe"),
  library = c(result$total_return, result$max_drawdown, result$sharpe),
  recomputed = c(
    equity[length(equity)] / equity[1] - 1,
    max(1 - equity / cummax(equity)),
    mean(returns) / sd(returns)
  )
)
#>         figure      library   recomputed
#> 1 total return -0.001852210 -0.001852210
#> 2 max drawdown  0.007976390  0.007976390
#> 3       Sharpe -0.008030114 -0.008030114
```

Check that `result$unvalued_bars` is 0 first: a bar whose equity could
not be computed has no point in the curve. If the equity fell to zero or
below before the last point, the library’s Sharpe and Sortino are `NA`,
though the returns left would still give a number.

## Measures the library does not report

The yearly growth rate, and the one-day loss that 95% of days stay
under:

``` r

span <- as.numeric(diff(range(result$equity$time)), units = "days")
(equity[length(equity)] / equity[1])^(365.25 / span) - 1
#> [1] -0.0009682677
-quantile(returns, 0.05, names = FALSE)
#> [1] 0.000747581
```

Each fill has its own costs too:

``` r

aggregate(cbind(quantity, commission, tax) ~ side, result$fills, sum)
#>   side quantity commission    tax
#> 1  buy     5600      19935      0
#> 2 sell     5400      19194 256092
```
