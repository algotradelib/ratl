#' Trade a strategy on a mock broker or at a real one
#'
#' Runs `strategy` through the live trading loop.
#' On the mock no real order is sent: the market moves through `data` in
#' 15-minute steps without waiting. When the data ends, open orders are withdrawn
#' and positions are kept.
#'
#' **At a broker this places orders.**
#' It runs until Ctrl-C, then withdraws its open orders and returns once the
#' broker shows them gone.
#' `vignette("brokers", "ratl")` says what each broker adds.
#'
#' @param strategy As for [backtest()].
#'   Its targets and orders are sent once the handler has returned.
#'   `ctx$cash()` is what may still be spent, and `NA` in `on_start`; at a broker
#'   that states no buying power, `NA` on every bar.
#' @param data On the mock, a named list of data frames with daily bars, one per
#'   symbol, as [backtest()] takes them.
#'   At a broker, the symbols, such as `c("005930", "000660")`.
#' @param journal The path of the file the run writes its orders to.
#'   On the mock, one that holds an earlier run's orders is refused.
#'   At a broker, give the same file again after a stop or a crash; it belongs to
#'   one broker, environment, key and account, so settle what it still waits for
#'   before changing the key.
#' @param broker `"mock"`; one of the library's brokers: `"kis"`, `"kiwoom"`,
#'   `"tossinvest"`, `"alpaca"`, `"upbit"` or `"binance"`; or a [broker()] of your
#'   own.
#'   [login()] stores a login at one of the library's.
#'   Without one, the broker's environment variables are read, such as
#'   `UPBIT_API_KEY` and `UPBIT_SECRET_KEY`.
#' @param env At a broker, `"demo"`, the default where it has one, or `"real"` to
#'   trade real money, which is always written out.
#' @param warmup How many periods the strategy is shown first, as history: its
#'   targets and orders on them are not sent.
#' @param interval `"1d"` on the mock.
#'   At a broker, one it gives bars for, from `"1m"` to `"4h"` or `"1d"`.
#' @param stamp,slippage_ticks,scale,market,price_rule As for [backtest()], whose
#'   defaults hold; the mock only.
#' @param cash,commission,min_commission,sell_tax As for [backtest()] on the
#'   mock, whose defaults hold.
#'   At a broker that states no buying power `cash` is required: what a new run
#'   may spend, its fees from the other three.
#'   A journal that holds a run goes on with that run's own balance.
#' @param limit_offset Sends a target as a limit this far from its symbol's last
#'   close: 0.01 is 1 % above it for a buy and 1 % below for a sell, on the price
#'   grid on the safe side.
#'   At least 0 and below 0.3, a number or decimal text.
#'   A target equal to the position is sent without a price, and one without a
#'   close yet is refused.
#'   `NULL` sends a market order.
#' @param max_order_value,max_position,max_gross_exposure Limits at a broker: an
#'   order's value, a symbol's quantity, and the value of everything held and on
#'   order.
#'   An order over one is refused, not made smaller.
#'   A market order is valued at the last price and may fill above it.
#' @param max_orders_per_minute A limit at a broker.
#'
#' @return A list of class `ratl_trade`.
#'   Times are `POSIXct` in UTC, on the mock market's clock.
#' \describe{
#'   \item{`ending`}{`"clean"`: every order was filled or withdrawn. Any other
#'     ending is an error.}
#'   \item{`fills`}{A data frame with one row per fill: `time`, `symbol`, `side`
#'     (`"buy"` or `"sell"`), `order_id`, `quantity`, `price` (slippage
#'     included), `commission` and `tax`. `NULL` at a broker.}
#'   \item{`orders`}{A data frame with one row per order the mock broker
#'     accepted: `time`, `symbol`, `side`, `order_id`, `quantity` and `status`
#'     (`"filled"` or `"canceled"`). `NULL` at a broker.}
#'   \item{`refused`}{How many orders the run's checks or the broker refused,
#'     such as a buy above the cash left, or a target `limit_offset` could not
#'     price. An order asked for again at the next bar counts again.}
#'   \item{`cash`}{The cash at the end.
#'     At a broker, with `cash =`, the run's cash as last booked; else `NULL`.}
#'   \item{`positions`}{The shares held at the end, a numeric vector named by
#'     symbol. `NULL` at a broker.}
#'   \item{`open_orders`}{At a broker, a data frame of the orders not the run's
#'     own resting on its symbols at the end, which it left: `symbol`, `side`,
#'     `order_id`, `quantity` and `limit`.}
#'   \item{`journal`}{The path of the journal.}
#'   \item{`currency`}{The run's currency, its market's.}
#' }
#'
#' @details
#' An error in a handler withdraws the open orders and then reaches the caller as
#' it is.
#' So does Ctrl-C on the mock.
#' At a broker Ctrl-C is the normal stop and the result is returned; a request
#' already sent is finished first.
#' After an error or Ctrl-C no handler is called again, `on_stop` included.
#' While the run is starting, Ctrl-C reaches the caller as an interrupt, with no
#' result.
#' If it arrives while a calling handler of your own runs, such as a logger around
#' `trade()`, the orders are withdrawn, and the interrupt then reaches the caller
#' instead of the result.
#'
#' It is also an error if the run did not end cleanly, such as when its journal
#' could not be written or an order of its own is not shown gone, which the
#' message names.
#' After an error in the strategy, that is a line on stderr, and at a broker also
#' the attribute `withdrawal` of the strategy's error.
#' At a broker a handler's `traceback()` is not kept, since its error waits for
#' the withdrawal.
#'
#' On the mock, with `options(error = )` set to something that ends R, as some
#' scripts do, R ends before the orders are withdrawn.
#' At a broker that option waits until they are.
#'
#' One order per symbol is sent until it is accounted for.
#' A target waits for that; a buy or sell is dropped, as is one in `on_start`,
#' and is not counted in `refused`.
#' An order asked for in `on_stop` when the mock's data ends is refused and
#' counted: the run is already stopping.
#' `ctx$target(symbol, 0)` sells the whole holding, fractions included.
#'
#' At a broker:
#' * Only a bar that ends after the start may trade; ask for orders in a bar
#'   handler, not in `on_start`.
#' * Any order resting on the symbols refuses the start, one of an earlier run
#'   too: cancel it by hand.
#'   The run may cancel only the orders the broker acknowledged to it: for the
#'   run's life where the broker never gives an order's number to another, else
#'   only one both sent and acknowledged on the market day it is cancelled on; one
#'   it may no longer cancel makes the stop an error.
#'   Another's order is never cancelled: it, and an order whose cancel was refused
#'   or failed, keeps the run from placing on that symbol while the broker lists
#'   it.
#' * The run sees only listed orders, so its symbols are its alone: no order by
#'   hand, by cmdatl or in an app on them meanwhile.
#'   One ratl or pyatl run of a user trades at a broker and environment on a
#'   computer at a time.
#' * With `cash =`, an order shown "accepted" may still need booking on the same
#'   journal, even when no order is open.
#'
#' @seealso [backtest()], [login()], [broker()]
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
#'   commission = 0.00015,
#'   market = "kr"
#' )
#' result
#' result$orders
#'
#' \dontrun{
#' # Places orders on Binance's testnet, until Ctrl-C.
#' trade(
#'   hold(),
#'   "XRPUSDT",
#'   journal = "run.jsonl",
#'   broker = "binance",
#'   interval = "1m",
#'   limit_offset = 0.01
#' )
#' }
trade <- function(
  strategy,
  data,
  journal,
  broker = "mock",
  env = NULL,
  warmup = 0,
  interval = "1d",
  stamp = NULL,
  cash = NULL,
  commission = NULL,
  min_commission = NULL,
  sell_tax = NULL,
  slippage_ticks = NULL,
  scale = NULL,
  limit_offset = NULL,
  max_order_value = NULL,
  max_position = NULL,
  max_gross_exposure = NULL,
  max_orders_per_minute = NULL,
  market = NULL,
  price_rule = NULL
) {
  own <- NULL
  if (is.character(broker)) {
    check_string(broker, "broker")
  } else {
    own <- broker_of(broker)
  }
  mock <- is.null(own) && broker == "mock"
  given <- function(...) Filter(Negate(is.null), list(...))
  limits <- given(
    max_order_value = max_order_value,
    max_position = max_position,
    max_gross_exposure = max_gross_exposure
  )
  wrong <- if (mock) {
    c(
      given(env = env),
      limits,
      given(max_orders_per_minute = max_orders_per_minute)
    )
  } else {
    given(
      stamp = stamp,
      slippage_ticks = slippage_ticks,
      scale = scale,
      market = market,
      price_rule = price_rule
    )
  }
  if (length(wrong) > 0) {
    stop(
      names(wrong)[1],
      " is not for ",
      if (is.null(own)) {
        paste0("broker = \"", broker, "\"")
      } else {
        "a broker in R"
      },
      call. = FALSE
    )
  }
  check_string(journal, "journal")
  check_string(interval, "interval")
  path <- path.expand(journal)
  if (.Platform$OS.type == "windows") {
    path <- enc2utf8(path) # elsewhere, a journal keeps the bytes of its name
  }
  exact <- given(
    limit_offset = limit_offset,
    cash = cash,
    commission = commission,
    min_commission = min_commission,
    sell_tax = sell_tax
  )
  exact <- c(
    Map(decimal_text, exact, names(exact)),
    Map(limit_text, limits, names(limits))
  )
  if (!mock) {
    if (!is.null(env)) {
      check_string(env, "env")
    }
    check_symbols(data)
    handlers <- handlers_of(strategy)
    # at_broker() holds Ctrl-C off, also while an argument is worked out.
    force(warmup)
    force(max_orders_per_minute)
    run <- if (is.null(own)) trade_broker else trade_r
    result <- at_broker(handlers, function(handlers) {
      run(
        handlers,
        own %||% broker,
        env,
        data,
        interval,
        path,
        warmup,
        exact,
        max_orders_per_minute,
        lock_folder()
      )
    })
    if (inherits(result, "error")) {
      stop(result)
    }
    return(trade_result(result, path))
  }
  stamp <- stamp %||% "open"
  check_string(stamp, "stamp")
  market <- market %||% "us"
  check_string(market, "market")
  if (!is.null(price_rule)) {
    check_string(price_rule, "price_rule")
  }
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
    MoreArgs = list(interval, stamp, scale %||% 4)
  )
  settings <- make_settings(
    market,
    price_rule,
    exact$cash,
    exact$commission %||% "0",
    exact$min_commission %||% "0",
    exact$sell_tax %||% "0",
    slippage_ticks %||% 0,
    FALSE,
    "next-open",
    NULL
  )
  result <- trade_mock(
    handlers_of(strategy),
    series,
    settings,
    warmup,
    path,
    exact$limit_offset
  )
  trade_result(result, path)
}

# What `trade()` returns: the run's list with the journal before the currency.
trade_result <- function(result, path) {
  result <- append(result, list(journal = path), length(result) - 1)
  structure(result, class = "ratl_trade")
}

# Calls `run` with handlers that return NULL, or TRUE to end the run after an
# error or Ctrl-C, and returns its result or the first error: no error is
# signalled while orders may be open, and Ctrl-C waits outside the handlers and
# the two polls.
at_broker <- function(handlers, run) {
  # R runs these for an error, and for a Ctrl-C that nothing catches.
  old <- options("error", "interrupt")
  on.exit(options(old))
  options(error = NULL, interrupt = NULL)
  failed <- NULL
  ending <- function(handler) {
    function(...) {
      tryCatch(
        {
          allowInterrupts(handler(...))
          NULL
        },
        error = function(e) {
          if (is.null(failed)) {
            failed <<- e
          }
          TRUE
        },
        interrupt = function(e) TRUE
      )
    }
  }
  poll <- function() Sys.sleep(0)
  handlers <- lapply(handlers, ending)
  handlers$poll <- ending(poll)
  # Before the run nothing is placed: Ctrl-C or an error ends the start.
  handlers$start_poll <- function() allowInterrupts(poll())
  suspendInterrupts(tryCatch(
    {
      result <- tryCatch(run(handlers), error = function(e) e)
      if (inherits(result, "error")) {
        if (is.null(failed)) {
          failed <- result
        } else {
          left <- conditionMessage(result)
          attr(failed, "withdrawal") <- left
          try(
            suppressWarnings(writeLines(paste("ratl:", left), stderr())),
            silent = TRUE
          )
        }
      }
    },
    # A Ctrl-C still waiting would replace what leaves here.
    finally = handlers$poll()
  ))
  failed %||% result
}

#' @export
print.ratl_trade <- function(x, ...) {
  number <- function(x) {
    format(x, digits = 15, big.mark = ",", scientific = FALSE, trim = TRUE)
  }
  cat("<ratl_trade>\n")
  cat("Ending: ", x$ending, "\n", sep = "")
  if (is.null(x$orders)) {
    cat("Refused: ", number(x$refused), "\n", sep = "")
    if (!is.null(x$cash)) {
      cat("Cash: ", number(x$cash), " ", x$currency, "\n", sep = "")
    }
    cat("Open orders of others: ", number(nrow(x$open_orders)), "\n", sep = "")
    return(invisible(x))
  }
  held <- "none"
  if (length(x$positions) > 0) {
    held <- paste(names(x$positions), number(x$positions), collapse = ", ")
  }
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
  cat("Cash: ", number(x$cash), " ", x$currency, "\n", sep = "")
  cat("Positions: ", held, "\n", sep = "")
  invisible(x)
}
