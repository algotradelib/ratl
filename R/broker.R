#' Write a broker
#'
#' Names a broker and collects its methods, as [strategy()] does for a strategy:
#' all in one call, or one at a time with `$<-`.
#' [trade()] then trades at it, such as one around a broker's own R package.
#'
#' @param name The broker and its account namespace, such as `"mybroker-eu"`:
#'   letters, digits, `-` and `_`.
#'   The run's lock and the journal are named after it.
#' @param market Where the account trades, a list:
#'   `country` (`"KR"` or `"US"`), `venue` (`"KRX"`, `"NXT"`, `"COMBINED"` or
#'   `"unspecified"`) and `currency` (such as `"KRW"`);
#'   `open` and `close`, the regular session as `"HH:MM"` in local time, the whole
#'   day by default; and `utc_offset`, the fixed offset that dates the market's
#'   day, `"+00:00"` by default.
#' @param ... Methods, as named functions: those below, `initialize(...)` and
#'   helpers of your own.
#'   They keep their state in `self`.
#' @param intervals The intervals `bars` gives; without `calendar`, `"1d"` too:
#'   the run proves the market day with the daily bar.
#' @param unique_order_references Whether the broker never gives an order's
#'   reference to another order.
#'   If `FALSE`, the run cancels an order only on the market day it was sent.
#'
#' @return `broker()` returns a function that makes the broker object for a run;
#'   its arguments go to `initialize()`.
#'
#' @details
#' Every method returns once the broker has answered, and is an error if it
#' cannot: its last value is its answer, so pass a lost reply on with `stop()`.
#' \describe{
#'   \item{`connect(env)`}{Logs in to `"demo"` or `"real"` and returns the
#'     account's number, a string that stays the same for the account.
#'     Stop for an `env` the broker does not have.}
#'   \item{`quote(symbol)`}{`list(price = )`, the last traded price.}
#'   \item{`bars(symbol, interval, count)`}{The latest `count` bars, each stamped
#'     at its open, in a data frame as [backtest()] takes it.
#'     During the session, `bars(symbol, "1d", 1)` is the market day's bar with its
#'     volume so far.}
#'   \item{`holdings()`}{A data frame of `symbol`, `quantity`, `sellable` (what may
#'     be sold now) and `price` (what the broker values it at).}
#'   \item{`instrument(symbol)`}{`list(ticks = , lot_size = )`, each `NULL` or left
#'     out if there is none.
#'     `ticks` is the price grid, a data frame of `from` and `size`: from each
#'     price upward, its tick size, ascending.}
#'   \item{`place(order)`}{Sends an order and returns its reference, a string.
#'     `order` is a list of `symbol`, `side` (`"buy"` or `"sell"`), `type`
#'     (`"limit"` or `"market"`), `quantity`, `limit` (`NULL` at the market),
#'     `time_in_force` (`"day"`, `"ioc"`, `"fok"` or `"gtc"`) and `session`
#'     (`"regular"`); `quantity` and `limit` are decimal text.}
#'   \item{`cancel(reference, order)`}{Cancels the order placed as `order` and
#'     returns `NULL` once the broker accepts it.}
#'   \item{`working_orders()`}{Every open order of the account, a data frame of
#'     `reference`, `symbol`, `side`, `type`, `quantity`, `limit`,
#'     `time_in_force`, `session`, `status` (`"open"`, `"partially_filled"`,
#'     `"filled"`, `"canceled"`, `"rejected"` or `"unknown"`), `ordered_at`,
#'     `filled` (the quantity) and `average_price`.
#'     A type, time in force or session that is not one of `order`'s is
#'     `"unknown"`.}
#'   \item{`order_history(start, end)`}{The same for every order of the account
#'     placed from `start` to `end`, the market's own dates.}
#'   \item{`buying_power()`}{Optional: what the account may spend, in the market's
#'     currency.
#'     Without it, [trade()] needs `cash =`.}
#'   \item{`calendar(start)`}{Optional: every market date from `start`, today in the
#'     market, a week or more, in a data frame of `date`, `open` (whether it
#'     trades), `regular_open`, `regular_close`, `extended_open` and
#'     `extended_close`.
#'     The two hours of a session are both given or both `NA`; an open date
#'     without regular hours takes the market's.}
#' }
#'
#' An amount is decimal text, such as `"0.07"`, or a whole number up to 2^53 - 1;
#' `0.07` itself is refused, since a double is not exactly that price.
#' Times are `POSIXct` and dates `Date`.
#' A data frame has every column named, also where it has no rows.
#' `sellable`, `price`, `limit`, `average_price` and the hours may be `NA`.
#'
#' A reference names one order of the account for the market day: the same string
#' from `place`, in `working_orders` and `order_history`, and to `cancel`.
#' A broker that numbers orders per symbol composes it, such as `"BTCUSDT:17"`.
#'
#' Only `stop(refused(...))` from `place` or `cancel` says that the broker declined
#' the order: use it only where the broker's document says so.
#' Anything else that they return, and any other error, is an unknown outcome: the
#' run holds the symbol until the order list or the history settles it.
#'
#' @seealso [trade()]; `vignette("brokers", "ratl")` has a whole broker.
#' @export
#' @examples
#' paper <- broker(
#'   "paper",
#'   market = list(country = "KR", venue = "KRX", currency = "KRW"),
#'   intervals = c("1m", "1d")
#' )
#'
#' paper$quote <- function(symbol) list(price = "70100")
#'
#' paper$place <- function(order) stop(refused("NO_CASH", "not enough cash"))
broker <- function(
  name,
  market,
  ...,
  intervals = "1d",
  unique_order_references = FALSE
) {
  check_string(name, "name")
  fields <- list(
    name = name,
    market = market,
    intervals = intervals,
    unique_order_references = unique_order_references
  )
  new_generator("broker", name, list(...), parent.frame(), fields)
}

#' @rdname broker
#' @param code The broker's code for the refusal, a string.
#' @param message Its message, a string.
#' @param retry_after The seconds the broker asked to wait, 0 to 86400: a refusal
#'   for its rate, and no method is called until then.
#' @return `refused()` returns a condition of class `ratl_refused`, to call `stop()`
#'   with.
#' @export
refused <- function(code, message, retry_after = NULL) {
  refusal <- errorCondition(
    message,
    class = "ratl_refused",
    code = code,
    retry_after = retry_after
  )
  refusal_of(refusal)
  refusal
}

broker_methods <- c(
  "connect",
  "quote",
  "bars",
  "holdings",
  "instrument",
  "place",
  "cancel",
  "working_orders",
  "order_history"
)

# A broker's settings, and a function for each of its methods, as C++ calls them.
broker_of <- function(broker) {
  if (inherits(broker, "ratl_broker")) {
    stop("`broker` makes a broker: call it, as `paper()`", call. = FALSE)
  }
  if (!is.list(broker) && !is.environment(broker)) {
    stop("`broker` is a broker's name or an object of one", call. = FALSE)
  }
  methods <- list()
  for (name in c(broker_methods, "buying_power", "calendar")) {
    method <- broker[[name]]
    if (is.null(method) && !name %in% broker_methods) {
      next
    }
    if (!is.function(method)) {
      stop("the broker has no method `", name, "`", call. = FALSE)
    }
    if (name %in% c("order_history", "calendar")) {
      method <- dated(method)
    }
    methods[[name]] <- asker(name, method)
  }
  methods$connect <- connector(broker[["connect"]])
  methods$first_orders <- asker(
    "working_orders",
    broker[["working_orders"]],
    TRUE
  )
  intervals <- broker[["intervals"]] %||% "1d"
  unique <- broker[["unique_order_references"]] %||% FALSE
  list(
    name = column(broker[["name"]], "name", "text"),
    market = market_of(broker[["market"]]),
    intervals = column(intervals, "intervals", "text", length(intervals)),
    unique_order_references = column(unique, "unique_order_references", "flag"),
    methods = methods
  )
}

asker <- function(what, method, starting = FALSE) {
  # A loop calls this: a later method's name would take its place.
  force(what)
  force(method)
  function(...) answer_of(what, method, starting, ...)
}

# C++ gives dates as text.
dated <- function(method) {
  force(method)
  function(...) do.call(method, lapply(list(...), as.Date))
}

# Before the run nothing is placed: an error or Ctrl-C ends the start.
connector <- function(method) {
  force(method)
  function(env) {
    account <- allowInterrupts(method(env))
    if (!is_reference(account)) {
      stop(
        "connect returns the account's number, one non-empty string",
        call. = FALSE
      )
    }
    account
  }
}

# Calls a method where Ctrl-C is otherwise held off, and says what came of it.
# Only a readable refused() that the method signalled is a refusal.
answer_of <- function(what, method, starting, ...) {
  answered <- FALSE
  # What leaves the method: its cleanup can end in another error, or in an
  # answer.
  pressed <- FALSE
  first <- NULL
  ask <- function() {
    refusal <- NULL
    answer <- tryCatch(
      withCallingHandlers(
        allowInterrupts(method(...)),
        interrupt = function(e) pressed <<- TRUE,
        error = function(e) if (is.null(first)) first <<- e
      ),
      ratl_refused = function(e) refusal <<- refusal_of(e)
    )
    declined <- !is.null(refusal) && inherits(first, "ratl_refused")
    if (pressed || (!is.null(first) && !declined)) {
      return(failed(first))
    }
    if (declined) {
      return(c(outcome = "refused", refusal))
    }
    answered <<- TRUE
    list(outcome = "answered", answer = forms[[what]](answer, ...))
  }
  interrupted <- function(e) {
    list(outcome = "interrupted", message = paste(what, "was interrupted"))
  }
  failed <- function(e) {
    if (pressed && !starting) {
      return(interrupted())
    }
    message <- tryCatch(
      paste(conditionMessage(e), collapse = " "),
      error = function(e) "an error without a message"
    )
    text <- paste0(what, if (answered) "'s answer", ": ", message)
    list(outcome = "failed", message = text)
  }
  if (starting) {
    # Ctrl-C goes on to the caller.
    return(tryCatch(ask(), error = failed))
  }
  tryCatch(ask(), error = failed, interrupt = interrupted)
}

# An error if a field cannot be read, since then nothing says what was declined.
refusal_of <- function(e) {
  if (!inherits(e, "error")) {
    stop("a refusal is an error, as refused() makes it", call. = FALSE)
  }
  wait <- e[["retry_after"]]
  if (!is.null(wait)) {
    plain <- is.numeric(wait) &&
      !is.object(wait) &&
      length(wait) == 1 &&
      is.null(dim(wait))
    if (!plain || !isTRUE(wait >= 0 && wait <= 86400)) {
      stop("retry_after is 0 to 86400 seconds", call. = FALSE)
    }
    wait <- as.double(wait)
  }
  code <- column(e[["code"]], "code", "text")
  message <- column(e[["message"]], "message", "text")
  list(code = code, message = message, retry_after = wait)
}

is_reference <- function(x) {
  is.character(x) &&
    !is.object(x) &&
    length(x) == 1 &&
    is.null(dim(x)) &&
    !is.na(x) &&
    nzchar(x)
}

# What each method's answer must be: these return plain vectors for C++, where a
# missing name, a factor or an NA would pass for something else.
forms <- list(
  quote = function(answer, ...) {
    check_fields(answer, "price")
    list(price = column(answer[["price"]], "price", "amount"))
  },
  bars = function(answer, symbol, interval, count) {
    read <- c("time", "open", "high", "low", "close", "volume")
    if (anyDuplicated(names(answer)[names(answer) %in% read])) {
      stop("a column is there twice")
    }
    make_series(symbol, answer, interval, "open", 8)
  },
  holdings = function(answer) {
    columns(answer, position_columns)
  },
  buying_power = function(answer) {
    list(amount = column(answer, "buying power", "amount"))
  },
  instrument = function(answer, ...) {
    check_fields(answer, c("ticks", "lot_size"))
    none <- data.frame(from = character(), size = character())
    ticks <- answer[["ticks"]] %||% none
    lot_size <- answer[["lot_size"]] %||% NA
    c(
      columns(ticks, c(from = "amount", size = "amount")),
      list(lot_size = column(lot_size, "lot_size", "amount?"))
    )
  },
  place = function(answer, ...) {
    if (!is_reference(answer)) {
      stop("place returns the order's reference, one non-empty string")
    }
    list(reference = answer)
  },
  cancel = function(answer, ...) {
    if (!is.null(answer)) {
      stop("cancel returns NULL once the broker accepts it")
    }
    NULL
  },
  working_orders = function(answer) {
    columns(answer, order_columns)
  },
  order_history = function(answer, ...) {
    columns(answer, order_columns)
  },
  calendar = function(answer, ...) {
    days <- columns(answer, day_columns)
    for (session in c("regular", "extended")) {
      ends <- paste0(session, c("_open", "_close"))
      if (any(is.na(days[[ends[1]]]) != is.na(days[[ends[2]]]))) {
        stop(ends[1], " and ", ends[2], " are both given or both NA")
      }
    }
    days
  }
)

# The kinds column() reads; with "?", NA is an answer.
position_columns <- c(
  symbol = "text",
  quantity = "amount",
  sellable = "amount?",
  price = "amount?"
)

order_columns <- c(
  reference = "text",
  symbol = "text",
  side = "text",
  type = "text",
  quantity = "amount",
  limit = "amount?",
  time_in_force = "text",
  session = "text",
  status = "text",
  ordered_at = "time",
  filled = "amount",
  average_price = "amount?"
)

day_columns <- c(
  date = "date",
  open = "flag",
  regular_open = "time?",
  regular_close = "time?",
  extended_open = "time?",
  extended_close = "time?"
)

columns <- function(frame, kinds) {
  if (!is.data.frame(frame)) {
    stop("it is a data frame, also with no rows")
  }
  out <- list()
  for (name in names(kinds)) {
    found <- sum(names(frame) %in% name)
    if (found != 1) {
      how <- if (found == 0) "is missing" else "is there twice"
      stop("the column ", name, " ", how)
    }
    out[[name]] <- column(frame[[name]], name, kinds[[name]], nrow(frame))
  }
  out
}

check_fields <- function(x, known) {
  if (!is.list(x) || length(names(x)) != length(x)) {
    stop("it is a list of named fields")
  }
  unknown <- setdiff(names(x), known)
  if (length(unknown) > 0) {
    stop("there is no field `", unknown[1], "`")
  }
  if (anyDuplicated(names(x))) {
    stop("a field is given twice")
  }
}

# `n` values as C++ reads them: amounts as decimal text, times and dates in
# seconds.
column <- function(x, name, kind, n = 1) {
  optional <- endsWith(kind, "?")
  kind <- sub("?", "", kind, fixed = TRUE)
  if (length(x) != n || !is.null(dim(x))) {
    stop(name, " is one value", if (n != 1) " a row", call. = FALSE)
  }
  plain <- !is.object(x)
  if (optional && plain && is.logical(x) && all(is.na(x))) {
    return(rep(if (kind == "time") NA_real_ else NA_character_, n))
  }
  out <- switch(
    kind,
    text = if (plain && is.character(x)) x,
    flag = if (plain && is.logical(x)) x,
    amount = if (plain && is.character(x)) {
      x
    } else if (plain) {
      whole_text(x)
    },
    time = if (inherits(x, "POSIXct")) seconds_of(x, 1),
    date = if (inherits(x, "Date")) seconds_of(x, 86400)
  )
  if (is.null(out)) {
    stop(name, " is ", kind_names[[kind]], call. = FALSE)
  }
  if (!optional && anyNA(out)) {
    stop(name, " is NA", call. = FALSE)
  }
  out
}

kind_names <- c(
  text = "text",
  flag = "TRUE or FALSE",
  amount = "decimal text or a whole number up to 2^53 - 1",
  time = "a POSIXct",
  date = "a whole Date"
)

# These two give NULL for a value that is not one; is.na(NaN) is TRUE too.
whole_text <- function(x) {
  if (!is.numeric(x) || any(is.nan(x))) {
    return(NULL)
  }
  if (all(x == trunc(x) & abs(x) < 2^53, na.rm = TRUE)) {
    text <- sprintf("%.0f", x)
    text[is.na(x)] <- NA
    text
  }
}

seconds_of <- function(x, unit) {
  x <- unclass(x)
  if (!is.numeric(x) || any(is.nan(x))) {
    return(NULL)
  }
  # 64 bits of ns end in 2262.
  valid <- abs(x) <= 9e9 / unit & (unit == 1 | x == trunc(x))
  if (all(valid, na.rm = TRUE)) as.double(x) * unit
}

market_of <- function(market) {
  known <- c("country", "venue", "currency", "open", "close", "utc_offset")
  tryCatch(
    check_fields(market, known),
    error = function(e) stop("`market`: ", conditionMessage(e), call. = FALSE)
  )
  defaults <- list(open = "00:00", close = "24:00", utc_offset = "+00:00")
  read <- function(name) {
    column(market[[name]] %||% defaults[[name]], name, "text")
  }
  vapply(known, read, "")
}
