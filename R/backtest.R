#' Backtest a strategy
#'
#' Replays `data` through a strategy, bar by bar, and reports what it traded and
#' earned. Every symbol is a KRX stock in KRW.
#'
#' @param strategy A strategy object, made by a [strategy()] such as
#'   `momentum()`, or a list with the same handlers.
#'   It keeps its state, so make a new one for each run.
#' @param data A named list of data frames, one per symbol, with the columns
#'   `time`, `open` (optional), `high`, `low`, `close` and `volume`.
#'   `time` is `Date`, read as midnight UTC, or `POSIXct`.
#'   Use `as.Date()` for daily bars, and `tz =` with `as.POSIXct()`, which
#'   otherwise takes your computer's time zone.
#'   The order of the list breaks ties between bars of the same period.
#' @param interval The bars' interval, a count and a unit: `"1m"`, `"5m"`,
#'   `"1h"`, `"1d"`, `"1w"` or `"1mo"`, for example.
#' @param stamp `"open"` if a bar's time is its period's start, `"close"` if its
#'   end.
#' @param cash Starting cash, KRW.
#'   This and the costs are numbers, exact to 15 digits, or decimal text.
#' @param commission Commission rate on every fill: 0.00015 is 0.015 %.
#' @param min_commission Minimum commission per fill, KRW.
#' @param sell_tax Tax rate on sales.
#' @param slippage_ticks Price ticks against the order on each fill.
#' @param scale Decimal places kept in prices and volumes.
#' @param shorts Whether a sale may sell shares not held; if not, it is refused
#'   whole. No borrowing cost or margin is modelled.
#' @param fill The price of a market order, which fills on the symbol's next bar:
#'   `"next-open"`, that bar's open; `"next-close"`, its close, for bars of a day
#'   or less; or `"decision-close"`, the last close when the order was decided,
#'   which is optimistic.
#' @param periods_per_year Periods in a year for `annualized_sharpe`; `NULL`
#'   counts them from the equity curve.
#'
#' @return A list of class `ratl_backtest`.
#'   A time is the end of a bar's period, `POSIXct` in UTC, and a figure the run
#'   does not have is `NA`.
#' \describe{
#'   \item{`bars`}{Bars replayed.}
#'   \item{`fills`}{A data frame with one row per fill: `time`, `symbol`, `side`
#'     (`"buy"` or `"sell"`), `order_id`, `tag`, `quantity`, `price` (slippage
#'     included), `commission`, `tax` and `slippage` (per share).}
#'   \item{`equity`}{A data frame with the equity curve: `time`, `equity` and
#'     `period_return`, the return since the point before.}
#'   \item{`opening_equity`, `closing_equity`}{The first and last equity, as
#'     exact decimal text.}
#'   \item{`halted`}{Why the run stopped early, or `NA`.}
#'   \item{`total_return`, `max_drawdown`}{Fractions: 0.05 is 5 %.}
#'   \item{`sharpe`, `sortino`}{Per period, not annualized.}
#'   \item{`annualized_sharpe`, `periods_per_year`}{`sharpe` times the square
#'     root of `periods_per_year`, and that number.
#'     Counted from a run much shorter than a year, it can be inflated.}
#'   \item{`turnover`}{Everything traded, divided by the opening equity.}
#'   \item{`commission_paid`, `tax_paid`, `slippage_paid`}{Costs, KRW.}
#'   \item{`rejected`}{A data frame of targets that gave no order: `symbol` and
#'     `reason`.}
#'   \item{`refused`}{A data frame of orders refused by a limit: `symbol`,
#'     `reason`, `limit` and `attempted`.}
#'   \item{`unfilled`, `aborted`, `expired_day_orders`}{Orders still waiting at
#'     the end, cleared by a halt, and expired with their session.}
#'   \item{`gaps`, `unvalued_bars`}{Bars that did not follow the bar before them,
#'     and bars whose equity could not be computed exactly.}
#'   \item{`lowest_cash`, `overdrawn_bars`}{The lowest cash below zero, and the
#'     bars that ended there: a buy is not capped at the cash.}
#'   \item{`unchecked_fill_causality`}{Fill decisions that could not be checked
#'     against the time of their bar.}
#'   \item{`market_price_rule`, `market_fills_by_rule`}{The `fill` rule if not
#'     the default, and the fills it priced.}
#'   \item{`multiple_instruments`}{Whether more than one symbol traded: symbols
#'     chosen today flatter the past.}
#'   \item{`cost_totals_incomplete`}{Whether a cost could not be summed.}
#'   \item{`volume_ignored`, `bar_tape_unverified`, `sellable_is_whole_holding`,
#'     `buying_power_is_ledger_cash`}{Always `TRUE`: fills are not capped by the
#'     volume, the bars' exchange is not known, every share held can be sold, and
#'     cash settles at once.}
#' }
#'
#' @details
#' An error in the strategy reaches the caller as it is.
#'
#' @seealso [replay()] to feed the bars in steps.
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
#'
#' momentum <- strategy("Momentum")
#' momentum$initialize <- function(quantity = 100) {
#'   self$quantity <- quantity
#'   self$last <- NULL
#' }
#' momentum$on_bar <- function(ctx, bar) {
#'   if (!is.null(self$last)) {
#'     ctx$target(bar$symbol, if (bar$close > self$last) self$quantity else 0)
#'   }
#'   self$last <- bar$close
#' }
#'
#' result <- backtest(
#'   momentum(quantity = 1000),
#'   list("005930" = bars),
#'   commission = 0.00015
#' )
#' result
#' result$fills
backtest <- function(
  strategy,
  data,
  interval = "1d",
  stamp = "open",
  cash = 1e8,
  commission = 0,
  min_commission = 0,
  sell_tax = 0,
  slippage_ticks = 0,
  scale = 4,
  shorts = FALSE,
  fill = "next-open",
  periods_per_year = NULL
) {
  check_data(data)
  if (length(data) == 0) {
    stop("no series given", call. = FALSE)
  }
  run <- replay(
    strategy,
    names(data),
    interval = interval,
    stamp = stamp,
    cash = cash,
    commission = commission,
    min_commission = min_commission,
    sell_tax = sell_tax,
    slippage_ticks = slippage_ticks,
    scale = scale,
    shorts = shorts,
    fill = fill,
    periods_per_year = periods_per_year
  )
  run$feed(data)
  run$finish()
}

#' @export
print.ratl_backtest <- function(x, ...) {
  number <- function(x) format(x, digits = 4, big.mark = ",")
  percent <- function(x) paste(format(100 * x, digits = 3), "%")
  cat("<ratl_backtest>\n")
  cat(
    "Bars: ",
    number(x$bars),
    ", fills: ",
    number(nrow(x$fills)),
    "\n",
    sep = ""
  )
  if (nrow(x$equity) > 0) {
    cat(
      "Equity: ",
      x$opening_equity,
      " to ",
      x$closing_equity,
      " KRW\n",
      sep = ""
    )
    cat("Return: ", percent(x$total_return), "\n", sep = "")
    cat("Max drawdown: ", percent(x$max_drawdown), "\n", sep = "")
    cat("Sharpe, annualized: ", number(x$annualized_sharpe), "\n", sep = "")
  }
  if (x$overdrawn_bars > 0) {
    cat(
      "Overdrawn: ",
      number(x$overdrawn_bars),
      if (x$overdrawn_bars == 1) " bar" else " bars",
      " ended with cash below zero\n",
      sep = ""
    )
  }
  if (!is.na(x$halted)) {
    cat("Halted: ", x$halted, "\n", sep = "")
  }
  invisible(x)
}
