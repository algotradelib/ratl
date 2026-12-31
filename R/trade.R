#' Trade a strategy on a mock broker
#'
#' Runs `strategy` through the live trading loop. No real order is sent: a mock
#' market moves through `data` in 15-minute steps without waiting. When the data
#' ends, open orders are withdrawn and positions are kept.
#'
#' @inheritParams backtest
#' @param strategy As for [backtest()].
#'   Its targets and orders are sent once the handler has returned.
#'   `ctx$cash()` is what may still be spent, and `NA` in `on_start`.
#' @param data A named list of data frames with daily bars, one per symbol, as
#'   [backtest()] takes them.
#' @param journal The path of the file the run writes its orders to.
#'   One that holds an earlier run's orders is refused.
#' @param broker `"mock"`.
#' @param env `NULL`: the mock broker has no environments.
#' @param warmup How many periods the strategy is shown first, as history: its
#'   targets and orders on them are not sent.
#' @param interval `"1d"`.
#' @param limit_offset Sends a target as a limit this far from its symbol's last
#'   close: 0.01 is 1 % above it for a buy and 1 % below for a sell, on the price
#'   grid on the safe side.
#'   At least 0 and below 0.3, a number or decimal text.
#'   A target equal to the position is sent without a price, and one without a
#'   close yet is refused.
#'   `NULL` sends a market order.
#'
#' @return A list of class `ratl_trade`.
#'   Times are `POSIXct` in UTC, on the mock market's clock.
#' \describe{
#'   \item{`ending`}{`"clean"`: every order was filled or withdrawn. Any other
#'     ending is an error.}
#'   \item{`fills`}{A data frame with one row per fill: `time`, `symbol`, `side`
#'     (`"buy"` or `"sell"`), `order_id`, `quantity`, `price` (slippage
#'     included), `commission` and `tax`.}
#'   \item{`orders`}{A data frame with one row per order the broker accepted:
#'     `time`, `symbol`, `side`, `order_id`, `quantity` and `status` (`"filled"`
#'     or `"canceled"`).}
#'   \item{`refused`}{How many orders the run's checks or the broker refused,
#'     such as a buy above the cash left, or a target `limit_offset` could not
#'     price. An order asked for again at the next bar counts again.}
#'   \item{`cash`}{The cash at the end, KRW.}
#'   \item{`positions`}{The shares held at the end, a numeric vector named by
#'     symbol.}
#'   \item{`journal`}{The path of the journal.}
#' }
#'
#' @details
#' An error in a handler, or Ctrl-C, withdraws the open orders and then reaches
#' the caller as it is; no handler is called again, `on_stop` included.
#' With `options(error = )` set to something that ends R, as some scripts do, R
#' ends before the orders are withdrawn.
#'
#' It is also an error if the run did not end cleanly, such as when its journal
#' could not be written.
#' After an error in the strategy, that is only a line on stderr.
#'
#' One order per symbol is sent until it is accounted for.
#' A target waits for that; a buy or sell is dropped, as is one in `on_start`,
#' and is not counted in `refused`.
#' An order asked for in `on_stop` is refused and counted: the run is already
#' stopping.
#'
#' @seealso [backtest()]
#' @export
#' @examples
#' bars <- data.frame(
#'   time = as.Date("2026-01-05") + 0:5,
#'   open = c(12000, 12100, 12500, 12300, 11900, 12200),
#'   high = c(12200, 12600, 12600, 12400, 12300, 12500),
#'   low = c(11900, 12000, 12200, 11800, 11900, 12100),
#'   close = c(12100, 12500, 12300, 11900, 12200, 12400),
#'   volume = 1000
#' )
#' hold <- strategy("Hold", on_bar = function(ctx, bar) ctx$target(bar$symbol, 10))
#'
#' result <- trade(
#'   hold(),
#'   list("005930" = bars),
#'   journal = tempfile(fileext = ".jsonl"),
#'   commission = 0.00015
#' )
#' result
#' result$orders
trade <- function(
  strategy,
  data,
  journal,
  broker = "mock",
  env = NULL,
  warmup = 0,
  interval = "1d",
  stamp = "open",
  cash = 1e8,
  commission = 0,
  min_commission = 0,
  sell_tax = 0,
  slippage_ticks = 0,
  scale = 4,
  limit_offset = NULL
) {
  if (!identical(broker, "mock")) {
    stop("`broker` is \"mock\"", call. = FALSE)
  }
  if (!is.null(env)) {
    stop("env is not for broker = \"mock\"", call. = FALSE)
  }
  check_string(journal, "journal")
  if (!is.null(limit_offset)) {
    limit_offset <- decimal_text(limit_offset, "limit_offset")
  }
  check_string(interval, "interval")
  check_string(stamp, "stamp")
  if (interval != "1d") {
    stop(
      "interval '",
      interval,
      "' is not supported on the mock; it takes daily bars ('1d')",
      call. = FALSE
    )
  }
  check_data(data)
  if (length(data) == 0) {
    stop("no series given", call. = FALSE)
  }
  series <- Map(
    make_series,
    names(data),
    data,
    MoreArgs = list(interval, stamp, scale)
  )
  settings <- make_settings(
    decimal_text(cash, "cash"),
    decimal_text(commission, "commission"),
    decimal_text(min_commission, "min_commission"),
    decimal_text(sell_tax, "sell_tax"),
    slippage_ticks,
    FALSE,
    "next-open",
    NULL
  )
  path <- path.expand(journal)
  result <- trade_mock(
    handlers_of(strategy),
    series,
    settings,
    warmup,
    path,
    limit_offset
  )
  structure(c(result, journal = path), class = "ratl_trade")
}

#' @export
print.ratl_trade <- function(x, ...) {
  number <- function(x) {
    format(x, digits = 15, big.mark = ",", scientific = FALSE, trim = TRUE)
  }
  held <- "none"
  if (length(x$positions) > 0) {
    held <- paste(names(x$positions), number(x$positions), collapse = ", ")
  }
  cat("<ratl_trade>\n")
  cat("Ending: ", x$ending, "\n", sep = "")
  cat(
    "Orders: ",
    number(nrow(x$orders)),
    ", fills: ",
    number(nrow(x$fills)),
    ", refused: ",
    number(x$refused),
    "\n",
    sep = ""
  )
  cat("Cash: ", number(x$cash), " KRW\n", sep = "")
  cat("Positions: ", held, "\n", sep = "")
  invisible(x)
}
