
<!-- README.md is generated from README.Rmd. Please edit that file -->

# ratl <img src="man/figures/logo.png" align="right" height="139" alt="" />

<!-- badges: start -->

[![R-CMD-check](https://github.com/algotradelib/ratl/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/algotradelib/ratl/actions/workflows/R-CMD-check.yaml)
[![Codecov test
coverage](https://codecov.io/gh/algotradelib/ratl/graph/badge.svg)](https://app.codecov.io/gh/algotradelib/ratl)
<!-- badges: end -->

Write a trading strategy in R, backtest it on historical bars, and run
the same strategy on a mock broker or live. The replay, the trading
loop, the fills and the costs run in the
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

## Acknowledgements

This project was developed with the assistance of generative AI tools.

## Disclaimer

ratl is released under the MIT license; see [LICENSE](LICENSE). The
software is provided as is, without warranty of any kind, and the
authors are not liable for any loss, including trading losses, arising
from its use. Nothing in this repository is investment advice.
