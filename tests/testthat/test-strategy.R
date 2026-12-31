crossing <- function(ctx, bar) {
  ctx$target(bar$symbol, if (bar$close > self$level) self$quantity else 0)
}

test_that("both forms make the same strategy", {
  one_by_one <- strategy("Crossing")
  one_by_one$initialize <- function(level, quantity = 10) {
    self$level <- level
    self$quantity <- quantity
  }
  one_by_one$on_bar <- crossing
  at_once <- strategy(
    "Crossing",
    initialize = function(level, quantity = 10) {
      self$level <- level
      self$quantity <- quantity
    },
    on_bar = crossing
  )
  for (make in list(one_by_one, at_once)) {
    made <- make(105)
    expect_s3_class(made, "Crossing")
    targets <- list()
    ctx <- list(target = function(symbol, quantity) {
      targets[[length(targets) + 1]] <<- quantity
    })
    for (close in c(100, 110)) {
      made$on_bar(ctx, list(symbol = "005930", close = close))
    }
    expect_identical(targets, list(0, 10))
  }
})

test_that("changing a copy leaves the original and its objects alone", {
  original <- strategy("Answer", on_bar = function(ctx, bar) "first")
  made <- original()
  copy <- original
  copy$on_bar <- function(ctx, bar) "second"
  expect_identical(original()$on_bar(), "first")
  expect_identical(made$on_bar(), "first")
  expect_identical(copy()$on_bar(), "second")
})

test_that("a method sees the objects where strategy() was called", {
  double <- function(x) 2 * x
  doubling <- strategy("Doubling")
  doubling$on_bar <- function(ctx, bar) double(bar)
  expect_identical(doubling()$on_bar(NULL, 4), 8)
})

test_that("a wrong method is refused", {
  wrong <- strategy("Wrong")
  expect_error(
    wrong$on_bra <- function(ctx, bar) NULL,
    "unknown handler `on_bra`"
  )
  expect_error(wrong$on_bar <- 1, "`on_bar` is a function")
  expect_error(strategy("Wrong", function(ctx, bar) NULL), "are named")
  expect_error(strategy(1), "`name` is one string")
})
