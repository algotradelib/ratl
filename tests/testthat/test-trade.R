# Daily bars that open at the close before.
daily <- function(close, ...) bars(c(close[1], head(close, -1)), close, ...)

# The journal's lines as "symbol action outcome".
journaled <- function(path) {
  lines <- readLines(path)[-1]
  field <- function(name) {
    sub(sprintf('.*"%s":"([^"]*)".*', name), "\\1", lines)
  }
  paste(field("symbol"), field("action"), field("outcome"))
}

test_that("the fills equal a backtest's for targets and for limit orders", {
  set.seed(3)
  data <- lapply(c("005930" = 1, "000660" = 2), function(i) {
    daily(round(50000 + cumsum(rnorm(60, 0, 400)), -2))
  })
  crossover <- strategy("Crossover")
  crossover$initialize <- function() self$closes <- list()
  crossover$on_bar <- function(ctx, bar) {
    closes <- c(self$closes[[bar$symbol]], bar$close)
    self$closes[[bar$symbol]] <- closes
    if (length(closes) >= 8) {
      up <- mean(tail(closes, 3)) > mean(tail(closes, 8))
      ctx$target(bar$symbol, if (up) 100 else 0)
    }
  }
  # Off the grid of 50 or 100 won.
  limits <- strategy("Limits")
  limits$initialize <- function() self$seen <- list("005930" = 0, "000660" = 0)
  limits$on_bar <- function(ctx, bar) {
    seen <- self$seen[[bar$symbol]]
    self$seen[[bar$symbol]] <- seen + 1
    if (seen %% 2 == 0) {
      ctx$buy(bar$symbol, 3, limit = bar$close - 250.5)
    } else if (ctx$position(bar$symbol) >= 2) {
      ctx$sell(bar$symbol, 2, limit = bar$close + 250.5)
    }
  }
  for (made in list(crossover, limits)) {
    run <- function(call, ...) {
      call(
        made(),
        data,
        ...,
        commission = 0.00015,
        sell_tax = 0.002,
        slippage_ticks = 1,
        market = "kr"
      )
    }
    result <- run(trade, journal = tempfile())
    expected <- run(backtest)$fills
    expect_identical(result$ending, "clean")
    expect_setequal(result$fills$side, c("buy", "sell"))
    expect_identical(result$fills, expected[names(result$fills)])
    expect_length(result$fills, 8)
  }
})

test_that("the handlers are called in order", {
  calls <- NULL
  record <- function(name) function(...) calls <<- c(calls, name)
  watch <- list(
    on_start = function(ctx) calls <<- c(calls, "start", ctx$cash()),
    on_bar = record("bar"),
    on_stop = record("stop")
  )
  trade(watch, list("005930" = daily(c(100, 110))), tempfile())
  expect_identical(calls, c("start", NA, "bar", "bar", "stop"))
})

test_that("a warmup target is not sent when the symbols' dates differ", {
  once <- list(on_bar = function(ctx, bar) {
    if (bar$close == 100) {
      ctx$target(bar$symbol, 5)
    }
  })
  data <- list("005930" = daily(c(100, 110)), "000660" = daily(c(200, 210)))
  data[["005930"]]$time <- as.Date(c("2024-01-02", "2024-01-04"))
  data[["000660"]]$time <- as.Date(c("2024-01-03", "2024-01-04"))
  result <- trade(once, data, tempfile(), warmup = 1)
  expect_identical(nrow(result$orders), 0L)
})

test_that("refused orders are counted", {
  one <- list("005930" = daily(c(100, 110)))
  # By the run's own check of the cash.
  buys <- list(on_bar = function(ctx, bar) ctx$target(bar$symbol, 100))
  result <- trade(buys, one, tempfile(), cash = 1000)
  expect_identical(result$ending, "clean")
  expect_identical(nrow(result$orders), 0L)
  expect_gt(result$refused, 0)

  # Priced at the bar before, the check passes it and the broker does not.
  early <- list(on_bar = function(ctx, bar) {
    if (bar$symbol == "005930") {
      ctx$target("000660", 8)
    }
  })
  two <- list("005930" = daily(c(100, 100)), "000660" = daily(c(100, 200)))
  result <- trade(early, two, tempfile(), cash = 1000, warmup = 1)
  expect_identical(result$refused, 1)
  expect_identical(nrow(result$orders), 0L)

  late <- list(
    on_bar = function(ctx, bar) ctx$target(bar$symbol, 5),
    on_stop = function(ctx) ctx$target("005930", 0)
  )
  result <- trade(late, one, tempfile())
  expect_identical(result$refused, 1)
  expect_identical(result$positions, c("005930" = 5))
})

test_that("two buys in one call send one order", {
  twice <- list(on_bar = function(ctx, bar) {
    if (bar$close == 100) {
      ctx$buy(bar$symbol, 5)
      ctx$buy(bar$symbol, 5)
    }
  })
  data <- list("005930" = daily(c(100, 110, 120)))
  expect_identical(backtest(twice, data)$fills$quantity, c(5, 5))
  result <- trade(twice, data, tempfile())
  expect_identical(result$orders$quantity, 5)
  expect_identical(result$positions, c("005930" = 5))
})

mine <- function() {
  stop(errorCondition("from the strategy", class = "my_error", data = 42))
}

test_that("an error withdraws the run and sends nothing its handler asked for", {
  data <- lapply(c("005930" = 1, "000660" = 2, "035420" = 3), function(i) {
    daily(c(100, 110, 120))
  })
  for (ask in c("target", "buy")) {
    calls <- NULL
    breaks <- list(
      on_bar = function(ctx, bar) {
        calls <<- c(calls, bar$symbol)
        ctx[[ask]](bar$symbol, 10)
        if (bar$symbol == "000660") {
          mine()
        }
      },
      on_stop = function(ctx) calls <<- c(calls, "stop")
    )
    path <- tempfile()
    error <- expect_error(trade(breaks, data, path), class = "my_error")
    expect_identical(class(error), c("my_error", "error", "condition"))
    expect_identical(conditionMessage(error), "from the strategy")
    expect_identical(error$data, 42)
    expect_identical(calls, c("005930", "000660"))
    lines <- journaled(path)
    expect_match(lines, "^005930 ")
    expect_true("005930 place accepted" %in% lines)
    expect_true("005930 cancel accepted" %in% lines)
    expect_error(trade(breaks, data, path), "already holds a run")
  }
})

test_that("an error in any handler reaches the caller", {
  data <- list("005930" = daily(c(100, 110)))
  for (name in c("on_start", "on_bars", "on_stop")) {
    calls <- 0
    handlers <- list(on_bars = function(ctx, bars) {
      calls <<- calls + 1
      ctx$buy("005930", 1, limit = 90)
    })
    handlers[[name]] <- function(...) mine()
    path <- tempfile()
    expect_error(trade(handlers, data, path), class = "my_error")
    expect_identical(calls, if (name == "on_stop") 2 else 0)
    if (name == "on_stop") {
      expect_true("005930 cancel accepted" %in% journaled(path))
    }
  }
})

test_that("Ctrl-C withdraws the run and is raised", {
  skip_on_cran()
  skip_on_os("windows")
  lib <- dirname(find.package("ratl"))
  skip_if_not(file.exists(file.path(lib, "ratl", "Meta")), "not installed")
  for (where in c("between handlers", "in a handler")) {
    path <- tempfile()
    out <- system2(
      file.path(R.home("bin"), "Rscript"),
      c("--vanilla", "ctrl-c.R", shQuote(c(lib, path, where))),
      stdout = TRUE
    )
    skip_if(identical(out, "ignored"), "R ignores SIGINT")
    expect_identical(out, c("interrupt", "005930 000660"))
    expect_true("005930 cancel accepted" %in% journaled(path))
  }
})

test_that("wrong arguments are refused", {
  buys <- list(on_bar = function(ctx, bar) ctx$target(bar$symbol, 5))
  data <- list("005930" = daily(c(100, 110)))
  path <- tempfile()
  run <- function(..., journal = path) trade(buys, data, journal, ...)
  expect_error(run(broker = c("mock", "kis")), "`broker` is one string")
  expect_error(run(env = "demo"), "env is not for broker = \"mock\"")
  expect_error(run(max_position = 1), "max_position is not for broker = \"mock")
  expect_error(
    run(broker = "kis", scale = 4),
    "scale is not for broker = \"kis"
  )
  expect_error(run(broker = "kis"), "`data` is symbols")
  expect_error(run(warmup = -1), "leaves a period to trade; the data has 2")
  expect_error(run(warmup = 2), "leaves a period to trade; the data has 2")
  expect_error(run(warmup = 0.5), "warmup is a whole number")
  expect_error(run(limit_offset = 0.3), "at least 0 and below 0.3")
  expect_error(run(limit_offset = NA), "`limit_offset` is one finite number")
  expect_error(run(interval = "5m"), "interval '5m' is not supported")
  expect_error(run(journal = NA_character_), "`journal` is one string")
  expect_error(run(journal = file.path(path, "none")), "not be opened")
  expect_error(trade(buys, list(), path), "no series given")
  expect_error(trade(list(), data, path), "must define on_bar")
  expect_false(file.exists(path))
})

test_that("a result has typed tables and prints its figures", {
  path <- tempfile()
  data <- list("005930" = daily(c(100, 110, 120)), "000660" = daily(1:3 * 100))
  result <- trade(list(on_bar = function(...) NULL), data, path, market = "kr")
  expect_s3_class(result, "ratl_trade")
  expect_named(
    result,
    c(
      "ending",
      "fills",
      "orders",
      "refused",
      "cash",
      "positions",
      "open_orders",
      "journal",
      "currency"
    )
  )
  expect_identical(dim(result$fills), c(0L, 8L))
  expect_identical(result$fills$time, .POSIXct(numeric(), "UTC"))
  expect_identical(result$orders$status, character())
  expect_identical(result$cash, 1e8)
  expect_identical(dim(result$open_orders), c(0L, 5L))
  expect_length(result$positions, 0)
  expect_identical(result$journal, path)
  expect_output(print(result), "Cash: 100,000,000 KRW\nPositions: none$")

  holds <- list(on_bar = function(ctx, bar) {
    ctx$target(bar$symbol, if (bar$symbol == "005930") 1000 else 5)
  })
  expect_output(
    print(trade(
      holds,
      data,
      tempfile(),
      limit_offset = "0.01",
      market = "kr"
    )),
    "Ending: clean\nOrders: 2, .*Positions: 005930 1,000, 000660 5$"
  )
})
