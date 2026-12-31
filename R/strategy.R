#' Write a strategy
#'
#' Names a strategy and collects its methods: all in one call, or one at a time
#' with `$<-`.
#'
#' @param name The strategy's name.
#' @param ... Methods, as named functions: one of `on_bar(ctx, bar)` and
#'   `on_bars(ctx, bars)`, and optionally `initialize(...)`, `on_start(ctx)`,
#'   `on_stop(ctx)` and helpers of your own.
#'   They keep their state in `self`, and see the objects where `strategy()` was
#'   called.
#'
#' @return A function that makes the strategy object for one run; its arguments
#'   go to `initialize()`.
#'
#' @details
#' The handlers are called with:
#' \describe{
#'   \item{`ctx$target(symbol, quantity)`}{Hold this many shares; 0 closes the
#'     position, and a target below zero needs `shorts = TRUE`.
#'     Set it once per symbol in a call: two targets add up.}
#'   \item{`ctx$buy(symbol, quantity, limit = NULL)`,
#'     `ctx$sell(symbol, quantity, limit = NULL)`}{Submit one order for the day,
#'     at the market or at a limit, which is rounded to the price tick: down
#'     for a buy, up for a sell.
#'     A symbol takes either a target or orders in one call.}
#'   \item{`ctx$position(symbol)`, `ctx$cash()`}{The shares held, and the cash.}
#'   \item{`ctx$now`}{The end of the period, `POSIXct` in UTC.}
#'   \item{`bar`}{`symbol`, `time` (the period's end), `open`, `high`, `low`,
#'     `close` and `volume`; `open` is `NA` when the data has none.}
#'   \item{`bars`}{A list with every symbol's bar for the period.}
#' }
#' `ctx` works only inside a handler. An error in a handler ends the run.
#'
#' @seealso [backtest()]
#' @export
#' @examples
#' momentum <- strategy("Momentum")
#'
#' momentum$initialize <- function(quantity = 100) {
#'   self$quantity <- quantity
#'   self$last <- NULL
#' }
#'
#' momentum$on_bar <- function(ctx, bar) {
#'   if (!is.null(self$last)) {
#'     ctx$target(bar$symbol, if (bar$close > self$last) self$quantity else 0)
#'   }
#'   self$last <- bar$close
#' }
#'
#' momentum(quantity = 10)
#'
#' # The same in one call
#' hold <- strategy("Hold", on_bar = function(ctx, bar) ctx$target(bar$symbol, 10))
strategy <- function(name, ...) {
  check_string(name, "name")
  new_generator("strategy", name, list(...), parent.frame())
}

#' @importFrom R6 R6Class
new_generator <- function(kind, name, methods, env, fields = list()) {
  check_methods(methods, kind)
  generator <- R6Class(
    name,
    public = c(fields, methods),
    lock_objects = FALSE,
    parent_env = env
  )
  structure(function(...) generator$new(...), class = paste0("ratl_", kind))
}

#' @export
`$<-.ratl_strategy` <- function(x, name, value) {
  made <- environment(x)
  methods <- made$methods
  methods[[name]] <- value
  new_generator(made$kind, made$name, methods, made$env, made$fields)
}

#' @export
`$<-.ratl_broker` <- `$<-.ratl_strategy`

handler_names <- c("on_start", "on_bar", "on_bars", "on_stop")

check_methods <- function(methods, kind = "strategy") {
  names <- names(methods)
  if (length(methods) > 0 && (is.null(names) || !all(nzchar(names)))) {
    stop("a ", kind, "'s methods are named", call. = FALSE)
  }
  for (name in names) {
    if (!is.function(methods[[name]])) {
      stop("`", name, "` is a function", call. = FALSE)
    }
  }
  if (kind != "strategy") {
    return()
  }
  unknown <- setdiff(grep("^on_", names, value = TRUE), handler_names)
  if (length(unknown) > 0) {
    stop(
      "unknown handler `",
      unknown[1],
      "`: a strategy's are ",
      paste0("`", handler_names, "`", collapse = ", "),
      call. = FALSE
    )
  }
}

handlers_of <- function(strategy) {
  if (inherits(strategy, "ratl_strategy")) {
    stop("`strategy` makes a strategy: call it, as `momentum()`", call. = FALSE)
  }
  if (!is.list(strategy) && !is.environment(strategy)) {
    stop("`strategy` is an object with `on_bar` or `on_bars`", call. = FALSE)
  }
  handlers <- list()
  for (name in handler_names) {
    handlers[[name]] <- strategy[[name]]
  }
  check_methods(handlers)
  handlers
}
