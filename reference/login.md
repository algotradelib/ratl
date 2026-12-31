# Store a broker's login

Asks for a broker's login and stores it in the system's key store, where
[`trade()`](https://algotradelib.github.io/ratl/reference/trade.md)
reads it. What is typed is not shown, and nothing is sent to the broker.
A stored login is replaced.

## Usage

``` r
login(broker, env = NULL)
```

## Arguments

- broker:

  One of the brokers
  [`trade()`](https://algotradelib.github.io/ratl/reference/trade.md)
  takes, such as `"kis"`.

- env:

  `"demo"`, the default where the broker has one, or `"real"`, which is
  written out. Where a demo account reads market data with a real login
  (KIS), store both; the real one names an account only if it trades.

## Value

`NULL`, invisibly.

## Details

It needs an R session you type in, and Linux or macOS. On a Linux
without a desktop, `options(keyring_backend = "file")` keeps the logins
in an encrypted file. The login is stored as service `ratl` and user
`<broker>/<env>`, such as `kis/demo`.

## See also

[`trade()`](https://algotradelib.github.io/ratl/reference/trade.md)

## Examples

``` r
if (FALSE) { # \dontrun{
login("kis")
login("upbit", env = "real")
} # }
```
