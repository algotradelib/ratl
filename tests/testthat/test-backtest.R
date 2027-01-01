test_that("each fill rule gives its own price", {
  run <- function(...) {
    backtest(
      targets(c(10, NA, 0)),
      list("005930" = distinct),
      ...,
      market = "kr"
    )
  }
  open <- run()
  expect_identical(open$fills$price, c(111, 133))
  expect_identical(open$fills$side, c("buy", "sell"))
  expect_identical(open$fills$quantity, c(10, 10))
  expect_identical(open$fills$symbol, c("005930", "005930"))
  expect_identical(open$fills$tag, c("ratl", "ratl"))
  expect_identical(open$fills$time, utc(c("2026-01-07", "2026-01-09")))
  # Held 10 from 111: 116, 127, then sold at 133.
  expect_identical(open$equity$equity, 1e8 + c(0, 50, 160, 220))
  expect_identical(open$closing_equity, "100000220")
  expect_identical(open$market_price_rule, "")

  decision <- run(fill = "decision-close")
  expect_identical(decision$fills$price, c(105, 127))
  expect_identical(decision$equity$equity, 1e8 + c(0, 110, 220, 220))
  expect_identical(decision$market_fills_by_rule, 2)

  close <- run(fill = "next-close")
  expect_identical(close$fills$price, c(116, 138))
  expect_identical(close$fills$time, open$fills$time)
  expect_identical(close$equity$equity, 1e8 + c(0, 0, 110, 220))
})

test_that("costs are charged and reported", {
  flat <- bars(rep(12000, 4))
  result <- backtest(
    targets(c(100, 0)),
    list("005930" = flat),
    commission = 0.001,
    min_commission = "1500",
    sell_tax = "0.002",
    slippage_ticks = 1,
    market = "kr"
  )
  # A tick is 10 won here. The buy's 0.1 % is 1,201, so the minimum holds.
  expect_identical(result$fills$price, c(12010, 11990))
  expect_identical(result$fills$slippage, c(10, 10))
  expect_identical(result$fills$commission, c(1500, 1500))
  expect_identical(result$fills$tax, c(0, 2398))
  expect_identical(result$commission_paid, 3000)
  expect_identical(result$tax_paid, 2398)
  expect_identical(result$slippage_paid, 2000)
  expect_identical(result$closing_equity, "99992602")
})

test_that("ctx and bar show the run as the strategy sees it", {
  seen <- list()
  watch <- strategy("Watch")
  watch$on_start <- function(ctx) seen$start <<- ctx$now
  watch$on_bar <- function(ctx, bar) {
    seen$position <<- c(seen$position, ctx$position(bar$symbol))
    seen$cash <<- c(seen$cash, ctx$cash())
    seen$open <<- c(seen$open, bar$open)
    expect_identical(ctx$now, bar$time)
    ctx$target(bar$symbol, 10L)
  }
  watch$on_stop <- function(ctx) seen$stop <<- ctx$now
  missing <- distinct
  missing$open[3] <- NaN
  backtest(watch(), list("005930" = missing), market = "kr")
  expect_identical(seen$start, .POSIXct(0, "UTC"))
  expect_identical(seen$position, c(0, 10, 10, 10))
  expect_identical(seen$cash, 1e8 - c(0, 1110, 1110, 1110))
  expect_identical(seen$open, c(100, 111, NA, 133))
  expect_identical(seen$stop, utc("2026-01-09"))
})

test_that("orders fill at their limit, and a refused one leaves nothing", {
  n <- 0
  result <- backtest(
    list(on_bar = function(ctx, bar) {
      n <<- n + 1
      if (n == 1) {
        for (order in list(ctx$buy, ctx$sell)) {
          expect_error(order("005930", 0), "quantity is above 0")
          expect_error(order("005930", 10.5), "whole number")
          expect_error(order("005930", NA_real_), "whole number")
          expect_error(order("005930", 2^60), "whole number")
          expect_error(order("005930", TRUE), "quantity is one number")
          expect_error(order(NA_character_, 1), "symbol is one string")
          expect_error(
            order("005930", 1, limit = NA_real_),
            "limit is a finite"
          )
          expect_error(order("005930", 1, limit = -1), "limit is a finite")
          expect_error(order("000000", 1), "unknown symbol: 000000")
        }
        ctx$target("005930", 3)
        expect_error(ctx$buy("005930", 1), "both a target and a buy or sell")
      } else if (n == 2) {
        # Between the next bar's low and open, on the grid of 1 won.
        ctx$buy("005930", 1, limit = 119.6)
        ctx$buy("005930", 2)
        expect_error(ctx$target("005930", 0), "both a target and a buy or sell")
      } else if (n == 3) {
        # A sale's limit rounds up: 137 is above the open and below the high.
        ctx$sell("005930", 6, limit = 136.4)
      }
    }),
    list("005930" = transform(distinct, low = low - 5)),
    market = "kr"
  )
  expect_identical(result$fills$quantity, c(3, 1, 2, 6))
  expect_setequal(result$fills$price, c(111, 119, 122, 137))
  expect_identical(nrow(result$refused), 0L)
})

test_that("a sale of shares not held is refused unless shorts are allowed", {
  run <- function(...) backtest(targets(-5), list("005930" = distinct), ...)
  refused <- run()$refused
  expect_identical(refused$symbol, "005930")
  expect_identical(refused$reason, "quantity_not_sellable")
  expect_identical(refused$limit, NA_real_)
  expect_identical(run(shorts = TRUE)$fills$side, "sell")
})

test_that("a column is found by its whole name", {
  frame <- transform(distinct, open_interest = 1e6)
  frame$open <- NULL
  result <- backtest(targets(1), list("005930" = frame))
  # With no open, the order fills at the close.
  expect_identical(result$fills$price, 116)
  frame$open <- NA
  expect_identical(
    backtest(targets(1), list("005930" = frame))$fills,
    result$fills
  )
})

test_that("on_bars receives every symbol's bar for a period", {
  seen <- list()
  slices <- list(on_bars = function(ctx, bars) {
    symbols <- vapply(bars, function(bar) bar$symbol, "")
    closes <- vapply(bars, function(bar) bar$close, 0)
    seen[[length(seen) + 1]] <<- stats::setNames(closes, symbols)
  })
  backtest(
    slices,
    list(B = bars(c(1, 2, 3)), A = bars(c(5, 6), start = "2026-01-06"))
  )
  expect_identical(seen, list(c(B = 1), c(B = 2, A = 5), c(B = 3, A = 6)))
})

test_that("a saved bar keeps its numbers", {
  saved <- list()
  backtest(
    list(on_bar = function(ctx, bar) {
      saved[[length(saved) + 1]] <<- bar
      bar$close <- 99
      expect_error(ctx$now <- 0, "locked")
    }),
    list("005930" = distinct)
  )
  expect_identical(vapply(saved, function(bar) bar$close, 0), distinct$close)

  # The next bar is written over one the strategy kept nothing of.
  closes <- list()
  late <- list()
  keep <- function(ctx, bar) {
    closes[[length(closes) + 1]] <<- bar$close
    late[[length(late) + 1]] <<- function() bar$high
    bar$close <- 0
  }
  backtest(list(on_bar = keep), list("005930" = distinct))
  expect_identical(unlist(closes), distinct$close)
  expect_identical(vapply(late, function(high) high(), 0), distinct$high)
  expect_identical(
    do.call(c, lapply(saved, function(bar) bar$time)),
    .POSIXct(as.double(distinct$time + 1) * 86400, "UTC")
  )
})

test_that("times are the same instants in any zone and storage", {
  times <- function(time, ...) {
    seen <- NULL
    data <- distinct
    data$time <- time
    backtest(
      list(on_bar = function(ctx, bar) seen <<- c(seen, bar$time)),
      list("005930" = data),
      ...
    )
    seen
  }
  days <- 86400 * (as.double(as.Date("2026-01-05")) + 1:4)
  expect_identical(times(as.Date("2026-01-05") + 0:3), days)
  integers <- structure(as.integer(as.Date("2026-01-05")) + 0:3, class = "Date")
  expect_identical(times(integers), days)
  seoul <- as.POSIXct("2026-01-05 09:00", tz = "Asia/Seoul") + 86400 * 0:3
  expect_identical(times(seoul), days)
  parts <- utc("2026-01-05") + c(0, 0.25, 0.5, 60.75)
  expect_identical(
    times(parts, interval = "1m", stamp = "close"),
    as.double(parts)
  )
})

test_that("the market decides prices, cash and currency", {
  run <- function(...) {
    n <- 0
    once <- function(ctx, bar) {
      n <<- n + 1
      if (n == 1) {
        ctx$buy(bar$symbol, 1, limit = 99.99)
      } else if (n == 2) {
        ctx$sell(bar$symbol, 1)
      }
    }
    data <- list(SPY = bars(c(100, 100, 100), c(100, 90, 100)))
    result <- backtest(list(on_bar = once), data, slippage_ticks = 1, ...)
    list(result$fills$price, result$opening_equity, result$currency)
  }
  expect_identical(run(), list(c(99.99, 100), "100000", "USD"))
  expect_identical(
    run(price_rule = "us-equity"),
    list(c(99.99, 99.99), "100000", "USD")
  )
  expect_identical(run(market = "kr"), list(c(99, 99), "100000000", "KRW"))
  expect_error(run(market = "jp"), "unknown market 'jp'")
  expect_error(run(market = "kr", price_rule = "us-equity"), "for market 'us'")
})

test_that("settings are read exactly, or refused", {
  old <- options(OutDec = ",", scipen = -9)
  on.exit(options(old))
  run <- function(...) backtest(targets(1000), list("005930" = distinct), ...)
  korean <- run(commission = 0.00015, market = "kr")
  expect_identical(korean$fills$commission, 16)
  expect_identical(run(cash = 1e15)$opening_equity, "1000000000000000")
  expect_identical(run(cash = "1000.5")$opening_equity, "1000.5")
  expect_error(run(cash = NA_real_), "`cash` is one finite number")
  expect_error(run(cash = TRUE), "`cash` is one finite number")
  expect_error(run(cash = factor(1)), "`cash` is one finite number")
  expect_error(run(scale = 1.5), "scale is a whole number")
  expect_error(run(scale = 19), "scale is 0 to 18")
  expect_error(run(slippage_ticks = 1e10), "slippage_ticks is a whole")
  expect_error(run(shorts = NA), "`shorts` is TRUE or FALSE")
  expect_error(run(interval = "2x"), "unknown interval '2x'")
  expect_error(run(stamp = "end"), "stamp is 'open'")
  expect_error(run(fill = "NEXT-OPEN"), "unknown fill 'NEXT-OPEN'")
  for (bad in list(0, -1, NA_real_, Inf, TRUE, "250")) {
    expect_error(run(periods_per_year = bad), "periods_per_year is")
  }
  result <- run(periods_per_year = 250)
  expect_equal(result$annualized_sharpe, result$sharpe * sqrt(250))
})

test_that("wrong data and strategies are refused", {
  run <- function(frame) backtest(targets(1), list("005930" = frame))
  expect_error(backtest(targets(1), list()), "no series given")
  expect_error(backtest(targets(1), list(distinct)), "named by its symbol")
  expect_error(backtest(targets(1), distinct), "named by its symbol")
  expect_error(run(as.list(distinct)), "005930: bars are a data frame")
  expect_error(run(distinct[-5]), "close is a column of numbers")
  for (class in c("factor", "integer64")) {
    classed <- distinct
    classed$close <- structure(1:4, levels = letters[1:4], class = class)
    expect_error(run(classed), "close is a column of numbers")
  }
  expect_error(run(transform(distinct, time = 1:4)), "Date or POSIXct")
  calendar <- distinct
  calendar$time <- as.POSIXlt(calendar$time)
  expect_error(run(calendar), "Date or POSIXct")
  wide <- distinct[1:2, ]
  wide$close <- I(matrix(100, 2, 2))
  expect_error(run(wide), "close is a column of numbers")
  wide$close <- 100
  wide$open <- matrix(100, 2, 2)
  expect_error(run(wide), "open is a column of numbers")
  expect_error(replay(targets(1), NA_character_), "`symbols` is strings")
  expect_error(
    run(transform(distinct, close = c(1, NA, 1, 1))),
    "close at row 2"
  )
  expect_error(
    run(transform(distinct, time = time + c(0, NA, 0, 0))),
    "time at row 2"
  )
  late <- transform(distinct, time = as.POSIXct(c(0, 0, 1e10, 0), "UTC"))
  expect_error(run(late), "time at row 3 is missing or out of range")
  expect_error(
    run(distinct[c(1, 2, 3, 2), ]),
    "rows 2 and 4 are bars for the same"
  )

  data <- list("005930" = distinct)
  expect_error(backtest(strategy("Late"), data), "call it")
  expect_error(backtest(strategy("Empty")(), data), "must define on_bar")
  both <- list(on_bar = identity, on_bars = identity)
  expect_error(backtest(both, data), "not both")
  expect_error(backtest(sum, data), "an object with `on_bar`")
  expect_error(backtest(list(on_bar = 1), data), "`on_bar` is a function")
  expect_error(backtest(list(on_barr = 1), data), "must define")
})

test_that("a run with nothing to report has typed, empty tables", {
  result <- backtest(targets(1), list("005930" = distinct[0, ]))
  expect_identical(result$bars, 0)
  expect_identical(dim(result$fills), c(0L, 10L))
  expect_identical(result$equity$time, .POSIXct(numeric(), "UTC"))
  expect_identical(result$opening_equity, "")
  expect_identical(result$sharpe, NA_real_)
  expect_identical(result$halted, NA_character_)
  expect_true(result$volume_ignored)
  expect_output(print(result), "Bars: 0, fills: 0$")
})

test_that("a result prints its figures and why it halted", {
  weekly <- transform(distinct, time = time + 0:3 * 6)
  result <- backtest(
    targets(10),
    list("005930" = weekly),
    interval = "1w",
    fill = "next-close",
    market = "kr"
  )
  expect_match(result$halted, "'next-close'")
  expect_output(print(result), "Equity: 100000000 to 100000000 KRW.*Halted:")

  once <- backtest(targets(c(10, 0)), list("005930" = distinct), cash = 1000)
  expect_output(
    print(once),
    "<ratl_backtest>.*Overdrawn: 1 bar ended with cash below zero"
  )
})
