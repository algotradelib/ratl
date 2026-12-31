
<!-- README.md is generated from README.Rmd. Please edit that file -->

# ratl <img src="man/figures/logo.png" align="right" height="139" alt="" />

<!-- badges: start -->

[![R-CMD-check](https://github.com/algotradelib/ratl/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/algotradelib/ratl/actions/workflows/R-CMD-check.yaml)
[![Codecov test
coverage](https://codecov.io/gh/algotradelib/ratl/graph/badge.svg)](https://app.codecov.io/gh/algotradelib/ratl)
<!-- badges: end -->

Write a trading strategy in R, backtest it on historical bars, and run
it on a mock broker. The replay, the trading loop, the fills and the
costs run in the
[algotradelib](https://github.com/algotradelib/algotradelib) C++
library.

## Installation

You can install the development version of ratl like so:

``` r
# install.packages("remotes")
remotes::install_github("algotradelib/ratl")
```

It needs OpenSSL 3.0 or later: `libssl-dev` on Debian and Ubuntu,
`openssl-devel` on Fedora, `openssl@3` with Homebrew. On Windows, Rtools
has it.

## Usage

``` r
library(ratl)
```

`strategy()` names a strategy, and its methods are added one by one.
`on_bar()` is called with every bar, and `ctx$target()` sets how many
shares to hold.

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
```

`backtest()` takes one data frame per symbol. A target set at a bar’s
close fills at the next bar’s open.

``` r
bars <- data.frame(
  time = as.Date("2026-01-05") + 0:5,
  open = c(12000, 12100, 12500, 12300, 11900, 12200),
  high = c(12200, 12600, 12600, 12400, 12300, 12500),
  low = c(11900, 12000, 12200, 11800, 11900, 12100),
  close = c(12100, 12500, 12300, 11900, 12200, 12400),
  volume = 1000
)

result <- backtest(
  momentum(quantity = 1000),
  list("005930" = bars),
  commission = 0.00015
)
result
#> <ratl_backtest>
#> Bars: 6, fills: 3
#> Equity: 100000000 to 99994450 KRW
#> Return: -0.00555 %
#> Max drawdown: 0.204 %
#> Sharpe, annualized: -0.139
```

The fills and the equity curve are data frames.

``` r
result$fills
#>         time symbol side order_id  tag quantity price commission tax slippage
#> 1 2026-01-08 005930  buy        1 ratl     1000 12500       1875   0        0
#> 2 2026-01-09 005930 sell        2 ratl     1000 12300       1845   0        0
#> 3 2026-01-11 005930  buy        3 ratl     1000 12200       1830   0        0
```

`replay()` runs the same strategy on bars you feed in steps.

``` r
run <- replay(
  momentum(quantity = 1000),
  symbols = "005930",
  commission = 0.00015
)
run$feed(list("005930" = bars[1:3, ]))
run$feed(list("005930" = bars[4:6, ]))
run$finish()
#> <ratl_backtest>
#> Bars: 6, fills: 3
#> Equity: 100000000 to 99994450 KRW
#> Return: -0.00555 %
#> Max drawdown: 0.204 %
#> Sharpe, annualized: -0.139
```

`trade()` runs it through the live trading loop, on a mock broker: no
real order is sent. The run writes its orders to a journal.

``` r
trade(
  momentum(quantity = 1000),
  list("005930" = bars),
  journal = tempfile(fileext = ".jsonl"),
  commission = 0.00015
)
#> <ratl_trade>
#> Ending: clean
#> Orders: 3, fills: 3, refused: 0
#> Cash: 87,594,450 KRW
#> Positions: 005930 1,000
```

## Acknowledgements

This project was developed with the assistance of generative AI tools.

## Disclaimer

ratl is released under the MIT license. The software is provided as is,
without warranty of any kind, and the authors are not liable for any
loss, including trading losses, arising from its use. Nothing in this
repository is investment advice.
