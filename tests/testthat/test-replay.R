test_that("feeding in parts equals one backtest", {
  data <- list(
    B = bars(c(100, 101, 103, 102, 105)),
    A = bars(c(50, 52, 51, 53), start = "2026-01-06")
  )
  flip <- function() {
    n <- 0
    list(on_bars = function(ctx, bars) {
      n <<- n + 1
      for (bar in bars) {
        ctx$target(bar$symbol, 5 * (n %% 2))
      }
    })
  }
  whole <- backtest(flip(), data)
  expect_identical(nrow(whole$fills), 6L)

  series <- replay(flip(), c("B", "A"))
  series$feed(list(A = data$A[1, ], B = data$B[2:1, ]))
  series$feed(list(B = data$B[3:5, ], A = data$A[c(4, 2, 3), ]))
  expect_identical(series$finish(), whole)

  # The first block ends inside the period both symbols share.
  rows <- rbind(cbind(symbol = "B", data$B), cbind(symbol = "A", data$A))
  rows <- rows[order(rows$time), ]
  blocks <- replay(flip(), c("B", "A"))
  blocks$feed_bars(rows[1:2, ])
  blocks$feed_bars(rows[3:9, ])
  expect_identical(blocks$finish(), whole)
})

test_that("ties follow the order of the symbols", {
  seen <- NULL
  watch <- list(on_bar = function(ctx, bar) seen <<- c(seen, bar$symbol))
  data <- list(B = bars(1:2), A = bars(3:4))
  run <- replay(watch, c("A", "B"))
  run$feed(data)
  run$finish()
  expect_identical(seen, c("A", "B", "A", "B"))
  seen <- NULL
  backtest(watch, data)
  expect_identical(seen, c("B", "A", "B", "A"))
})

test_that("many symbols on their own minutes merge by time", {
  symbols <- sprintf("%06d", 1:120)
  minutes <- utc("2026-01-05") + 60 * 0:59
  data <- lapply(seq_along(symbols), function(i) {
    transform(bars(rep(i, 60)), time = minutes + i / 4)
  })
  seen <- list()
  watch <- list(on_bar = function(ctx, bar) {
    seen[[length(seen) + 1]] <<- c(as.double(bar$time), bar$close)
  })
  backtest(watch, stats::setNames(data, symbols), interval = "1m")
  seen <- do.call(rbind, seen)
  expect_identical(
    seen[, 1],
    as.double(rep(minutes, each = 120)) + 60 + 1:120 / 4
  )
  expect_identical(seen[, 2], as.double(rep(1:120, 60)))
})

test_that("a wrong feed changes nothing", {
  run <- replay(targets(10), c("005930", "000660"))
  block <- function(frame, symbol) cbind(symbol = symbol, frame)
  run$feed_bars(block(distinct[1:2, ], "005930"))
  expect_error(run$feed(list(X = distinct)), "unknown symbol: X")
  expect_error(run$feed_bars(block(distinct, "X")), "unknown symbol: X")
  expect_error(run$feed_bars(distinct), "`symbol` is a column of strings")
  no_symbols <- distinct
  no_symbols$symbol <- I(matrix(character(), nrow = 4, ncol = 0))
  expect_error(run$feed_bars(no_symbols), "as many rows as time")
  expect_error(run$feed(list("005930" = distinct)), "not later than the last")
  expect_error(run$feed(list("000660" = distinct)), "ends before the last bar")
  expect_error(
    run$feed_bars(block(distinct[c(3, 4, 3), ], "005930")),
    "row 3: 005930 is not later"
  )
  expect_error(
    run$feed_bars(block(distinct[4:3, ], c("005930", "000660"))),
    "row 2 ends before"
  )
  expect_error(
    run$feed_bars(block(transform(distinct[3:4, ], low = c(1, Inf)), "005930")),
    "low at row 2"
  )
  run$feed(list("005930" = distinct[3:4, ]))
  whole <- backtest(targets(10), list("005930" = distinct))
  expect_identical(run$finish()$equity, whole$equity)
})

test_that("a replay finishes once and its symbols are read-only", {
  run <- replay(targets(1), "005930")
  expect_error(run$symbols <- "000660", "read-only")
  expect_identical(run$symbols, "005930")
  run$feed(list("005930" = distinct))
  run$finish()
  expect_error(run$finish(), "has finished")
  expect_error(run$feed(list("005930" = distinct)), "has finished")
  expect_error(replay(targets(1), c("A", "A")), "symbol given twice: A")
  expect_error(replay(targets(1), 5930), "`symbols` is strings")
  expect_error(replay(targets(1), ""), "`symbols` is strings")
})

test_that("an error of the strategy keeps its class and ends the replay", {
  for (handler in c("on_start", "on_bar", "on_bars", "on_stop")) {
    failing <- list(on_bar = function(ctx, bar) NULL)
    if (handler == "on_bars") {
      failing <- list()
    }
    failing[[handler]] <- function(...) {
      stop(errorCondition("mine", class = "my_error", data = 42))
    }
    run <- replay(failing, "005930")
    error <- expect_error(
      {
        run$feed(list("005930" = distinct))
        run$finish()
      },
      class = "my_error"
    )
    expect_identical(error$data, 42)
    expect_error(run$finish(), "failed: its strategy stopped it")
  }
})

test_that("an interrupt stops a replay", {
  skip_on_os("windows")
  # R ignores the signal when a shell started it in the background.
  interrupt <- function() tools::pskill(Sys.getpid(), tools::SIGINT)
  ignored <- tryCatch(
    {
      interrupt()
      Sys.sleep(1)
      TRUE
    },
    interrupt = function(condition) FALSE
  )
  skip_if(ignored, "interrupts are ignored")
  seen <- 0
  long <- data.frame(time = utc("2026-01-05") + 60 * 1:20000)
  long[c("high", "low", "close", "volume")] <- 100
  run <- replay(
    list(on_bar = function(ctx, bar) {
      seen <<- seen + 1
      if (seen == 10) {
        interrupt()
      }
    }),
    "005930",
    interval = "1m"
  )
  stopped <- tryCatch(
    run$feed(list("005930" = long)),
    interrupt = function(condition) "stopped"
  )
  expect_identical(stopped, "stopped")
  expect_lt(seen, 20000)
  expect_error(run$finish(), "this replay failed")
})

test_that("a run inside a handler leaves the outer one as it was", {
  inner <- list()
  outer <- targets(c(10, NA, 0))
  plain <- backtest(targets(c(10, NA, 0)), list("005930" = distinct))
  result <- backtest(
    list(on_bar = function(ctx, bar) {
      inner[[length(inner) + 1]] <<- backtest(
        targets(c(10, NA, 0)),
        list("005930" = distinct)
      )
      failed <- list(on_bar = function(ctx, bar) stop("inner"))
      expect_error(backtest(failed, list("005930" = distinct)), "inner")
      outer$on_bar(ctx, bar)
    }),
    list("005930" = distinct)
  )
  expect_identical(result, plain)
  expect_identical(inner, rep(list(plain), 4))

  uncaught <- list(on_bar = function(ctx, bar) {
    backtest(
      list(on_bar = function(ctx, bar) stop("inner")),
      list("005930" = distinct)
    )
  })
  expect_error(backtest(uncaught, list("005930" = distinct)), "inner")
})

test_that("a handler cannot feed or finish its own replay", {
  run <- NULL
  refused <- 0
  run <- replay(
    list(on_bar = function(ctx, bar) {
      expect_error(run$finish(), "inside its own strategy handler")
      expect_error(run$feed(list("005930" = distinct)), "inside its own")
      refused <<- refused + 1
    }),
    "005930"
  )
  run$feed(list("005930" = distinct))
  expect_identical(run$finish()$bars, 4)
  expect_identical(refused, 4)
})

test_that("an unfinished replay that its strategy refers to is collected", {
  collected <- FALSE
  local({
    run <- replay(list(on_bar = function(ctx, bar) run), "005930")
    run$feed(list("005930" = distinct))
    reg.finalizer(run, function(run) collected <<- TRUE)
  })
  gc()
  expect_true(collected)
})

test_that("a finished or failed replay lets its strategy go", {
  for (ends in c("finish", "fail")) {
    collected <- FALSE
    run <- local({
      own <- new.env()
      reg.finalizer(own, function(own) collected <<- TRUE)
      replay(
        list(on_bar = function(ctx, bar) if (ends == "fail") stop(own$x)),
        "005930"
      )
    })
    if (ends == "fail") {
      expect_error(run$feed(list("005930" = distinct)))
    } else {
      run$finish()
    }
    gc()
    expect_true(collected)
  }
})

test_that("a ctx kept after its replay is an error", {
  kept <- NULL
  collected <- FALSE
  local({
    run <- replay(list(on_bar = function(ctx, bar) kept <<- ctx), "005930")
    run$feed(list("005930" = distinct))
    reg.finalizer(run, function(run) collected <<- TRUE)
  })
  gc()
  expect_true(collected)
  expect_error(kept$target("005930", 1), "only inside a strategy handler")
  expect_error(kept$position("005930"), "only inside a strategy handler")
  expect_error(kept$now, "only inside a strategy handler")
})
