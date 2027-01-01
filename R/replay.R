#' Replay bars in steps
#'
#' One backtest that you feed yourself, in as many steps as you like, and
#' finish once: for a rolling window, a resampled path, or bars made as the run
#' goes. [backtest()] is a replay fed once.
#'
#' @inheritParams backtest
#' @param symbols Every symbol the replay may receive.
#'   Their order breaks ties between bars of the same period.
#'
#' @return An object with:
#' \describe{
#'   \item{`$feed(data)`}{Feeds a named list of data frames, as [backtest()]
#'     takes them, merged by time.}
#'   \item{`$feed_bars(bars)`}{Feeds one data frame in the order of its rows;
#'     its `symbol` column names each bar's symbol.}
#'   \item{`$finish()`}{Ends the replay and returns the `ratl_backtest`.}
#'   \item{`$symbols`}{The symbols.}
#' }
#' Every bar must be later than the last one fed for its symbol, and end no
#' earlier than the last one fed. A feed with a wrong bar is an error and changes
#' nothing. After an error in a handler the replay cannot go on.
#'
#' @export
#' @examples
#' bars <- data.frame(
#'   time = as.Date("2026-01-05") + 0:3,
#'   open = c(100, 111, 122, 133),
#'   high = c(105, 116, 127, 138),
#'   low = c(100, 111, 122, 133),
#'   close = c(105, 116, 127, 138),
#'   volume = 1000
#' )
#' hold <- strategy("Hold", on_bar = function(ctx, bar) ctx$target(bar$symbol, 10))
#'
#' run <- replay(hold(), symbols = "005930", market = "kr")
#' run$feed(list("005930" = bars[1:2, ]))
#' run$feed(list("005930" = bars[3:4, ]))
#' run$finish()
replay <- function(
  strategy,
  symbols,
  interval = "1d",
  stamp = "open",
  cash = NULL,
  commission = 0,
  min_commission = 0,
  sell_tax = 0,
  slippage_ticks = 0,
  scale = 4,
  shorts = FALSE,
  fill = "next-open",
  periods_per_year = NULL,
  market = "us",
  price_rule = NULL
) {
  if (!is.character(symbols) || anyNA(symbols) || !all(nzchar(symbols))) {
    stop("`symbols` is strings, such as \"005930\"", call. = FALSE)
  }
  check_string(interval, "interval")
  check_string(stamp, "stamp")
  check_string(fill, "fill")
  check_string(market, "market")
  if (!is.null(price_rule)) {
    check_string(price_rule, "price_rule")
  }
  if (!isTRUE(shorts) && !isFALSE(shorts)) {
    stop("`shorts` is TRUE or FALSE", call. = FALSE)
  }
  settings <- make_settings(
    market,
    price_rule,
    if (!is.null(cash)) decimal_text(cash, "cash"),
    decimal_text(commission, "commission"),
    decimal_text(min_commission, "min_commission"),
    decimal_text(sell_tax, "sell_tax"),
    slippage_ticks,
    shorts,
    fill,
    periods_per_year
  )
  Replay$new(handlers_of(strategy), symbols, settings, interval, stamp, scale)
}

Replay <- R6Class(
  "Replay",
  cloneable = FALSE,
  public = list(
    initialize = function(handlers, symbols, settings, interval, stamp, scale) {
      private$own_symbols <- symbols
      private$interval <- interval
      private$stamp <- stamp
      private$scale <- scale
      private$pointer <- replay_new(
        handlers,
        symbols,
        settings,
        interval,
        stamp
      )
    },
    feed = function(data) {
      check_data(data)
      series <- Map(
        make_series,
        names(data),
        data,
        MoreArgs = list(private$interval, private$stamp, private$scale)
      )
      replay_feed_series(private$pointer, series)
      invisible(self)
    },
    feed_bars = function(bars) {
      symbol <- bars[["symbol"]]
      if (!is.character(symbol)) {
        stop("bars: `symbol` is a column of strings", call. = FALSE)
      }
      index <- match(symbol, private$own_symbols)
      if (anyNA(index)) {
        unknown <- symbol[is.na(index)][1]
        stop("unknown symbol: ", unknown, call. = FALSE)
      }
      replay_feed_bars(private$pointer, index, bars, private$scale)
      invisible(self)
    },
    finish = function() {
      replay_finish(private$pointer)
    }
  ),
  active = list(
    symbols = function(value) {
      if (!missing(value)) {
        stop("`symbols` is read-only", call. = FALSE)
      }
      private$own_symbols
    }
  ),
  private = list(
    pointer = NULL,
    own_symbols = NULL,
    interval = NULL,
    stamp = NULL,
    scale = NULL
  )
)

# C++ calls it. An environment, not an R6 object: R6's lookups cost more than the call into C++.
new_ctx <- function(pointer) {
  force(pointer)
  ctx <- new.env(parent = emptyenv())
  ctx$target <- function(symbol, quantity) {
    invisible(.Call(`_ratl_ctx_target`, pointer, symbol, quantity))
  }
  ctx$buy <- function(symbol, quantity, limit = NULL) {
    invisible(.Call(`_ratl_ctx_buy`, pointer, symbol, quantity, limit))
  }
  ctx$sell <- function(symbol, quantity, limit = NULL) {
    invisible(.Call(`_ratl_ctx_sell`, pointer, symbol, quantity, limit))
  }
  ctx$position <- function(symbol) {
    .Call(`_ratl_ctx_position`, pointer, symbol)
  }
  ctx$cash <- function() .Call(`_ratl_ctx_cash`, pointer)
  makeActiveBinding("now", function() .Call(`_ratl_ctx_now`, pointer), ctx)
  lockEnvironment(ctx, bindings = TRUE)
  ctx
}
