said <- function(what, answer, ...) {
  method <- function(...) answer
  answer_of(what, method, FALSE, ...)
}

test_that("both forms make the same broker, and a copy leaves it alone", {
  market <- list(country = "KR", venue = "KRX", currency = "KRW")
  one_by_one <- broker("mine", market)
  one_by_one$initialize <- function(key) self$key <- key
  one_by_one$connect <- function(env) paste(self$key, env)
  at_once <- broker(
    "mine",
    market,
    initialize = function(key) self$key <- key,
    connect = function(env) paste(self$key, env)
  )
  copy <- one_by_one
  copy$connect <- function(env) "other"
  for (make in list(one_by_one, at_once)) {
    made <- make("a")
    expect_s3_class(made, "mine")
    expect_identical(made$connect("demo"), "a demo")
    expect_identical(made$name, "mine")
    expect_identical(made$intervals, "1d")
    expect_false(made$unique_order_references)
  }
  expect_error(broker("mine", market, function(env) 1), "methods are named")
  expect_error(copy$quote <- 1, "`quote` is a function")
})

test_that("refused() takes what C++ can read", {
  refusal <- refused("1", "declined", 1.5)
  expect_s3_class(refusal, c("ratl_refused", "error", "condition"))
  expect_error(stop(refusal), "declined")
  for (code in list(NULL, NA_character_, 1, c("1", "2"))) {
    expect_error(refused(code, "m"), "code is")
  }
  expect_error(refused("1", NULL), "message is one value")
  for (wait in list(-1, 86401, NaN, NA, "1", c(1, 2), Sys.time())) {
    expect_error(refused("1", "m", wait), "retry_after is 0 to 86400")
  }
})

test_that("an answer that is not of the right form is refused", {
  order <- data.frame(
    reference = "1",
    symbol = "005930",
    side = "buy",
    type = "limit",
    quantity = "0.07",
    limit = "100",
    time_in_force = "day",
    session = "regular",
    status = "open",
    ordered_at = as.POSIXct("2024-01-02", tz = "UTC"),
    filled = 0L,
    average_price = NA
  )
  with <- function(frame, ...) {
    columns <- list(...)
    frame[names(columns)] <- columns
    frame
  }
  day <- data.frame(
    date = as.Date("2024-01-02"),
    open = TRUE,
    regular_open = as.POSIXct("2024-01-02", tz = "UTC"),
    regular_close = as.POSIXct("2024-01-03", tz = "UTC"),
    extended_open = NA,
    extended_close = NA
  )
  lists <- order
  lists$quantity <- list("1")
  matrices <- order
  matrices$quantity <- matrix("1")
  local_times <- order
  local_times$ordered_at <- as.POSIXlt(order$ordered_at)
  hollow <- structure(
    as.list(order),
    row.names = integer(),
    class = "data.frame"
  )
  price <- function(x) list(price = x)
  wrong <- list(
    place = NA_character_,
    place = c("1", "2"),
    place = "",
    place = 1,
    place = factor("1"),
    place = refused("1", "m"),
    place = matrix("1"),
    cancel = TRUE,
    cancel = logical(),
    quote = NULL,
    quote = "70100",
    quote = price(0.07),
    quote = price(1e16),
    quote = price(2^53),
    quote = price(TRUE),
    quote = price(NaN),
    quote = price(NA),
    quote = price(NULL),
    quote = price(c(1, 2)),
    quote = price(factor("100")),
    quote = price(as.Date("2024-01-02")),
    quote = list(price_estimate = "1"),
    quote = list(price = "1", bid = "1"),
    quote = list(price = "1", price = "2"),
    buying_power = Inf,
    instrument = list(tick = data.frame(from = 0, size = 1)),
    instrument = list(ticks = list(from = 0, size = 1)),
    instrument = list(lot_size = NaN),
    holdings = data.frame(symbol = "005930", quantity = 1, price = NA),
    working_orders = NULL,
    working_orders = data.frame(),
    working_orders = as.list(order),
    working_orders = cbind(order, status = "filled"),
    working_orders = hollow,
    working_orders = lists,
    working_orders = matrices,
    working_orders = local_times,
    working_orders = with(order, reference = NA),
    working_orders = with(order, reference = NA_character_),
    working_orders = with(order, side = factor("buy")),
    working_orders = with(order, filled = NA),
    working_orders = with(order, limit = NaN),
    working_orders = with(order, average_price = FALSE),
    working_orders = with(order, ordered_at = Sys.Date()),
    working_orders = with(order, ordered_at = as.POSIXct(NA)),
    working_orders = rbind(order, with(order, quantity = NA)),
    calendar = with(day, open = NA),
    calendar = with(day, open = 1),
    calendar = with(day, date = day$regular_open),
    calendar = with(day, date = day$date + 0.5),
    calendar = with(day, regular_open = NA),
    calendar = with(day, extended_close = day$regular_close),
    calendar = with(day, extended_open = NaN, extended_close = NaN)
  )
  for (i in seq_along(wrong)) {
    what <- names(wrong)[i]
    answer <- said(what, wrong[[i]])
    expect_identical(answer$outcome, "failed", info = paste(i, what))
    expect_match(answer$message, paste0("^", what, "'s answer: "))
  }
  bars <- bars(100)
  expect_match(
    said("bars", bars[-3], "005930", "1d", 1)$message,
    "high is a column of numbers"
  )
  expect_match(
    said("bars", cbind(bars, close = 1), "005930", "1d", 1)$message,
    "a column is there twice"
  )

  read <- said("working_orders", rbind(order, order))$answer
  expect_identical(read$quantity, c("0.07", "0.07"))
  expect_identical(read$filled, c("0", "0"))
  expect_identical(read$average_price, c(NA_character_, NA))
  expect_length(said("order_history", order[0, ])$answer$reference, 0)
  expect_identical(
    said("quote", price(2^53 - 1))$answer$price,
    "9007199254740991"
  )
  expect_identical(said("instrument", list())$answer$lot_size, NA_character_)
  expect_identical(said("calendar", day)$answer$date, 19724 * 86400)
  expect_identical(said("cancel", invisible()), said("cancel", NULL))
  expect_identical(said("cancel", NULL)$outcome, "answered")
})

test_that("only a readable refused() that a method signals is a refusal", {
  outcome <- function(expr, starting = FALSE) {
    answer_of("place", function() expr, starting)$outcome
  }
  expect_identical(outcome(stop(refused("1", "m"))), "refused")
  unreadable <- refused("1", "m")
  unreadable$code <- NA
  notice <- refused("1", "m")
  class(notice) <- c("ratl_refused", "condition")
  silent <- structure(
    class = c("silent", "error", "condition"),
    list(message = NULL)
  )
  expect_identical(outcome(stop(unreadable)), "failed")
  expect_identical(outcome(signalCondition(notice)), "failed")
  expect_identical(outcome(stop("m")), "failed")
  expect_identical(outcome(stop(silent)), "failed")
  withr::with_options(
    list(warn = 2),
    expect_identical(outcome(as.integer("a")), "failed")
  )
  ctrl_c <- structure(list(), class = c("interrupt", "condition"))
  expect_identical(outcome(signalCondition(ctrl_c)), "interrupted")

  # The first to leave the method counts, not what its cleanup does.
  refuse <- function(...) stop(refused("1", "m"))
  lost <- function() stop("lost")
  after <- function(expr, cleanup) {
    on.exit(cleanup)
    expr
  }
  answer_after <- function(expr) {
    on.exit(return("42"))
    expr
  }
  expect_identical(
    outcome(after(signalCondition(ctrl_c), stop("m"))),
    "interrupted"
  )
  expect_identical(outcome(after(lost(), refuse())), "failed")
  expect_identical(outcome(answer_after(lost())), "failed")
  expect_identical(outcome(answer_after(refuse())), "failed")
  pressed <- function() after(refuse(), signalCondition(ctrl_c))
  expect_identical(outcome(after(pressed(), stop("m"))), "interrupted")
  expect_identical(outcome(after(pressed(), refuse()), TRUE), "failed")
  expect_identical(outcome(after(refuse(), stop("m"))), "failed")
  expect_identical(outcome(tryCatch(lost(), error = refuse)), "refused")
})
