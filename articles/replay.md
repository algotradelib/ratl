# Defining the replay sequence

``` r

library(ratl)
```

[`backtest()`](https://algotradelib.github.io/ratl/reference/backtest.md)
replays history as it happened. To test a strategy on other sequences,
such as windows of the history or paths resampled from it, make the bars
yourself.

The prices here are made up, in one table with a `symbol` column, and
[`split()`](https://rdrr.io/r/base/split.html) gives the list
[`backtest()`](https://algotradelib.github.io/ratl/reference/backtest.md)
takes.

``` r

set.seed(11)
days <- seq(as.Date("2023-01-02"), by = "day", length.out = 700)
days <- days[!format(days, "%u") %in% c("6", "7")]

make_bars <- function(symbol, time, close) {
  close <- round(close, -1)
  data.frame(
    symbol = symbol,
    time = time,
    open = close,
    high = close,
    low = close,
    close = close,
    volume = 1e6
  )
}

series <- lapply(c("000660", "005930", "035420"), function(symbol) {
  moves <- rnorm(length(days), 0, 0.012)
  make_bars(symbol, days, 30000 * exp(cumsum(moves)))
})
prices <- do.call(rbind, series)
data <- split(prices, ~symbol)
```

Each day, the strategy holds 1,000,000 KRW of the symbol that fell most.

``` r

reversal <- strategy("Reversal")

reversal$initialize <- function() {
  self$previous <- NULL
  self$held <- NULL
}

reversal$on_bars <- function(ctx, bars) {
  close <- sapply(bars, function(bar) bar$close)
  names(close) <- sapply(bars, function(bar) bar$symbol)
  if (!is.null(self$previous)) {
    pick <- names(which.min(close / self$previous[names(close)]))
    if (!is.null(self$held) && self$held != pick) {
      ctx$target(self$held, 0)
    }
    ctx$target(pick, 1e6 %/% close[[pick]])
    self$held <- pick
  }
  self$previous <- close
}
```

## Rolling windows

Each window is its own run, with a new strategy.

``` r

starts <- seq(1, length(days) - 119, by = 60)
windows <- lapply(starts, function(start) {
  window <- lapply(data, function(bars) bars[start:(start + 119), ])
  result <- backtest(reversal(), window, market = "kr")
  data.frame(
    start = days[start],
    total_return = result$total_return,
    sharpe = result$sharpe
  )
})
do.call(rbind, windows)
#>        start total_return       sharpe
#> 1 2023-01-02   -0.0000606 -0.004321692
#> 2 2023-03-27    0.0002282  0.016348470
#> 3 2023-06-19    0.0005717  0.041120882
#> 4 2023-09-11    0.0005874  0.044001461
#> 5 2023-12-04    0.0002676  0.019795842
#> 6 2024-02-26    0.0001760  0.012860714
#> 7 2024-05-20   -0.0014581 -0.110811140
```

## A block bootstrap of the history

Resampling draws blocks of days and joins them into a new path. Two
rules keep the path valid:

- **Draw days, not symbols**, so every symbol’s bars in a block come
  from the same days and keep their correlation. Every data frame must
  then have the same dates in the same order.
- **Give the path its own dates.** Drawn blocks come out of order and
  may repeat, while a replay needs time to move forward.

Prices are rebuilt from the drawn daily returns, so blocks join without
jumps.

``` r

bootstrap_path <- function(data, block) {
  days <- data[[1]]$time
  same_days <- sapply(data, function(bars) identical(bars$time, days))
  stopifnot("every symbol needs the same dates" = same_days)
  n <- length(days) - 1
  starts <- sample(n - block + 1, n %/% block, replace = TRUE)
  drawn <- unlist(lapply(starts, function(start) start + seq_len(block) - 1))
  lapply(data, function(bars) {
    ratio <- bars$close[-1] / bars$close[-nrow(bars)]
    close <- bars$close[1] * cumprod(c(1, ratio[drawn]))
    make_bars(bars$symbol[1], days[seq_along(close)], close)
  })
}

sharpe <- replicate(50, {
  backtest(reversal(), bootstrap_path(data, 20), market = "kr")$sharpe
})
quantile(sharpe, c(0.05, 0.5, 0.95))
#>            5%           50%           95% 
#> -0.0669950896 -0.0003415054  0.0629258726
```

## Feeding a path in blocks

When a path is made as the run goes,
[`replay()`](https://algotradelib.github.io/ratl/reference/replay.md)
takes each block as it comes. `feed_bars()` takes one table with a
`symbol` column, in the order of its rows.

``` r

path <- do.call(rbind, bootstrap_path(data, 20))
path <- path[order(path$time, path$symbol), ]

run <- replay(reversal(), names(data), market = "kr")
for (month in split(path, format(path$time, "%Y-%m"))) {
  run$feed_bars(month)
}
run$finish()
#> <ratl_backtest>
#> Bars: 1,443, fills: 709
#> Equity: 100000000 to 99726360 KRW
#> Return: -0.274 %
#> Max drawdown: 0.33 %
#> Sharpe, annualized: -0.7662
```
