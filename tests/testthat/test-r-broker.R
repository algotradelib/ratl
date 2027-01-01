# The numbers of pyatl's tests/test_python_broker.py.

none <- opened[NA]
hours <- function(open, date = today, from = none, to = none) {
  data.frame(
    date = date,
    open = open,
    regular_open = from,
    regular_close = to,
    extended_open = NA,
    extended_close = NA
  )
}
today <- as.Date("2024-01-02")
buy <- function(symbol, limit = NULL) {
  function(ctx) ctx$buy(symbol, 1, limit = limit)
}

# With a calendar of `days` and no daily bars.
dated <- function(days) {
  broker <- funded
  broker$calendar <- function(start) {
    self$start <- start
    self$days
  }
  made <- broker()
  made$days <- days
  made$intervals <- "1m"
  made
}

test_that("a broker in R buys, sells and withdraws at Ctrl-C", {
  steps <- list(
    "5" = function(ctx) ctx$buy(A, 2, limit = 110),
    "7" = function(ctx) ctx$sell(A, 1),
    "9" = function(ctx) ctx$buy(A, 1, limit = 90)
  )
  for (one in list(
    list(paper(), cash = 10000),
    list(funded()),
    list(dated(hours(TRUE)))
  )) {
    broker <- one[[1]]
    journal <- tempfile()
    result <- run(broker, steps, journal, cash = one$cash)
    expect_identical(result$ending, "clean")
    expect_identical(broker$held[[A]], 1)
    status <- c("filled", "filled", "canceled")
    expect_identical(broker$orders$status, status)
    expect_contains(outcomes(journal), paste(A, "cancel accepted"))
    expect_match(readLines(journal, 1), '"scope":"paper-demo-')
  }
})

test_that("a calendar's hours say when a buy may be sent", {
  tomorrow <- opened + 86400
  cases <- list(
    list(hours(TRUE), 1, "trading at paper"),
    list(hours(FALSE), 0, "market phase was never established"),
    list(hours(TRUE, today, opened, opened + 360), 0, "market phase stopped"),
    list(
      hours(TRUE, today, tomorrow, tomorrow + 3600),
      0,
      "a calendar read failed: calendar's answer: row 1"
    ),
    list(
      rbind(hours(FALSE), hours(TRUE, today + 1, opened, tomorrow)),
      0,
      "a calendar read failed: calendar's answer: row 2"
    )
  )
  for (case in cases) {
    broker <- dated(case[[1]])
    said <- capture.output(run(broker, list("10" = buy(A))), type = "message")
    expect_identical(sum(broker$calls == "place"), as.integer(case[[2]]))
    expect_identical(broker$start, today)
    expect_match(said, case[[3]], all = FALSE)
    phase <- grepl("market phase", case[[3]])
    expect_identical(any(grepl("market phase", said)), phase)
  }
})

test_that("a refused order is counted, and a wait holds every call", {
  broker <- funded
  broker$place <- function(order) {
    self$called("place")
    stop(refused("40310000", "not enough cash"))
  }
  made <- broker()
  result <- run(made, list("5" = buy(A)), journal <- tempfile())
  expect_identical(result$refused, 1)
  expect_identical(outcomes(journal), paste(A, "place rejected"))

  # The wait is in real time, which this run does not take: it holds every call.
  broker$place <- function(order) {
    self$called("place")
    stop(refused("429", "slow down", 119.5))
  }
  broker$working_orders <- function() {
    self$called("working_orders")
    self$orders
  }
  made <- broker()
  expect_error(run(made, list("5" = buy(A))), "did not end cleanly")
  expect_identical(tail(made$calls, 1), "place")
  expect_identical(sum(made$calls == "place"), 1L)
})

test_that("a place of unknown outcome holds its symbol until it is settled", {
  answers <- list(
    function(number) stop("the reply was lost"),
    function(number) refused("1", "returned, not signalled"),
    function(number) {
      stop(utils::modifyList(refused("1", "m"), list(code = NA)))
    },
    function(number) NA_character_,
    function(number) "",
    function(number) c("1", "2"),
    function(number) as.numeric(number)
  )
  every <- lapply(1:15, function(i) function(ctx) ctx$target(A, 1))
  names(every) <- 1:15
  broker <- funded
  broker$place <- function(order) {
    number <- self$take(order)
    self$answer(number)
  }
  for (answer in answers) {
    made <- broker()
    made$answer <- answer
    result <- run(made, every, journal <- tempfile())
    expect_identical(result$ending, "clean")
    expect_identical(made$held[[A]], 1)
    expect_identical(nrow(made$orders), 1L)
    unknown <- paste(A, "place", c("indeterminate", "resolved"))
    expect_identical(outcomes(journal)[1:2], unknown)
  }

  made <- broker()
  made$answer <- answers[[1]]
  expect_error(
    run(made, list("5" = buy(A, 90))),
    paste("did not end cleanly.*resting: buy 1", A)
  )
  expect_identical(made$orders$status, "open")
})

test_that("a cancel is accepted only where it returns NULL", {
  answers <- list(
    function(reference) FALSE,
    function(reference) press(),
    function(reference) stop("not sent"),
    function(reference) {
      self$withdraw(reference)
      stop("the reply was lost")
    }
  )
  for (i in seq_along(answers)) {
    broker <- funded
    broker$answer <- answers[[i]]
    broker$cancel <- function(reference, order) self$answer(reference)
    made <- broker()
    expect_error(
      run(made, list("5" = buy(A, 90)), journal <- tempfile()),
      "not every order could be withdrawn"
    )
    expect_contains(outcomes(journal), paste(A, "cancel indeterminate"))
    expect_identical(made$orders$status, if (i == 4) "canceled" else "open")
  }
})

test_that("Ctrl-C in a place sends nothing more and withdraws the rest", {
  later <- FALSE
  broker <- funded
  broker$place <- function(order) {
    number <- self$take(order)
    if (order$symbol == A) {
      on.exit(stop("the cleanup failed"))
      press()
    }
    number
  }
  made <- broker()
  steps <- list(
    "5" = buy(B, 40),
    "7" = function(ctx) {
      ctx$buy(A, 1)
      ctx$buy(B, 1)
    },
    "8" = function(ctx) later <<- TRUE
  )
  result <- run(made, steps, journal <- tempfile())
  expect_identical(result$ending, "clean")
  expect_false(later)
  expect_identical(made$orders$symbol, c(B, A))
  expect_identical(made$orders$status, c("canceled", "filled"))
  expect_contains(
    outcomes(journal),
    c(paste(A, "place indeterminate"), paste(B, "cancel accepted"))
  )

  # Also where nothing else holds B.
  made <- broker()
  expect_identical(run(made, steps["7"])$refused, 1)
  expect_identical(made$orders$symbol, A)
})

test_that("Ctrl-C during a place, seen by nobody, sends no second order", {
  broker <- funded
  broker$place <- function(order) {
    self$pressed <- TRUE
    self$take(order)
  }
  made <- broker()
  both <- function(ctx) {
    ctx$buy(A, 1, limit = 90)
    ctx$buy(B, 1, limit = 40)
  }
  result <- run(made, list("5" = both))
  expect_identical(result$ending, "clean")
  expect_identical(result$refused, 1)
  expect_identical(made$orders$symbol, A)
  expect_identical(made$orders$status, "canceled")
})

test_that("the first failure reaches the caller, whatever follows", {
  mine <- function(ctx) stop(errorCondition("mine", class = "my_error"))
  steps <- list("5" = buy(A, 90), "7" = mine)
  broker <- funded
  broker$cancel <- function(reference, order) self$fault()
  for (fault in list(function() stop("no"), press, function() warning("w"))) {
    made <- broker()
    made$fault <- fault
    failed <- tryCatch(
      run(made, steps),
      my_error = identity,
      warning = identity
    )
    expect_s3_class(failed, "my_error")
    expect_match(attr(failed, "withdrawal"), paste("resting: buy 1", A))
  }

  # A caller's handler that leaves trade() waits for the withdrawal, and a
  # cancel does not reach it.
  broker <- funded
  broker$cancel <- function(reference, order) {
    warning("cancel")
    self$withdraw(reference)
    NULL
  }
  broker$place <- function(order) {
    number <- self$take(order)
    if (order$symbol == A) {
      warning("mine")
    }
    number
  }
  made <- broker()
  steps <- list("5" = buy(B, 40), "7" = buy(A))
  warned <- tryCatch(run(made, steps), warning = conditionMessage)
  expect_identical(warned, "mine")
  expect_identical(made$orders$status, c("canceled", "filled"))
})

test_that("a listing with an empty symbol is not read", {
  broker <- funded
  broker$working_orders <- function() {
    row <- data.frame(
      symbol = "",
      reference = "1",
      side = "buy",
      type = "limit",
      quantity = 1,
      limit = 40,
      time_in_force = "day",
      session = "regular",
      status = "open",
      ordered_at = self$now,
      filled = 0,
      average_price = NA
    )
    rbind(transform(row, symbol = B), row)
  }
  expect_error(run(broker()), "symbol is a non-empty string")
})

test_that("another symbol's order under the same number is not cancelled", {
  broker <- funded
  broker$number <- function(symbol) sum(self$orders$symbol == symbol) + 1
  made <- broker()
  other <- function(ctx) {
    made$take(list(
      symbol = B,
      side = "buy",
      type = "limit",
      quantity = "1",
      limit = "40",
      time_in_force = "day",
      session = "regular"
    ))
  }
  expect_error(
    run(made, list("5" = buy(A), "7" = other)),
    paste("did not end cleanly.*resting: buy 1", B)
  )
  expect_identical(made$calls, c("connect", "place"))
})

test_that("a broker is refused before any order", {
  without <- function(...) {
    fields <- as.list(funded())
    fields[c(...)] <- NULL
    fields
  }
  with <- function(...) {
    fields <- without()
    fields[...names()] <- list(...)
    fields
  }
  market <- funded()$market
  refused_with <- function(broker, message, calls = NULL, ...) {
    expect_error(run(broker, ...), message)
    if (is.environment(broker)) {
      expect_identical(broker$calls, calls)
    }
  }
  refused_with(funded, "call it, as `paper\\(\\)`")
  refused_with(1, "a broker's name or an object")
  refused_with(without("cancel"), "no method `cancel`")
  refused_with(with(calendar = 1), "no method `calendar`")
  refused_with(with(intervals = "1m"), "intervals has no '1d'")
  refused_with(with(name = "my broker"), "letters, digits")
  refused_with(with(unique_order_references = NA), "is NA")
  refused_with(with(market = c(market, tick = "1")), "no field `tick`")
  refused_with(with(market = c(market, open = "1")), "given twice")
  refused_with(with(market = market[-1]), "country is one value")
  refused_with(funded(), "env is 'demo' or 'real'", env = "x")
  refused_with(funded(), "paper has no real account", "connect", env = "real")
  refused_with(funded(), "scale is not for a broker in R", scale = 4)
  refused_with(funded(), "cash is for a broker that states no", cash = 1)
  seconds <- with(intervals = c("1s", "1d"))
  refused_with(seconds, "bars of 1m to 4h and 1d", interval = "1s")

  broker <- funded
  broker$connect <- function(env) NA_character_
  refused_with(broker(), "connect returns the account's number")
  broker <- funded
  broker$working_orders <- function() data.frame()
  refused_with(
    broker(),
    "orders could not be read: .*reference is missing",
    "connect"
  )
})

test_that("Ctrl-C while the run is starting is an interrupt, without a lock", {
  for (method in c("connect", "working_orders")) {
    broker <- as.list(funded())
    broker[[method]] <- function(...) press()
    caught <- tryCatch(run(broker), interrupt = function(e) "interrupt")
    expect_identical(caught, "interrupt")
  }
  expect_identical(run(funded(), until = 6)$ending, "clean")
})
