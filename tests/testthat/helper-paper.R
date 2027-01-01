# The paper broker of pyatl's tests/test_python_broker.py, in R, and trade() on
# time that moves only when the run waits.
A <- "005930"
B <- "000660"
seoul <- function(x) as.POSIXct(x, tz = "Asia/Seoul")
locks <- tempfile("locks")
opened <- seoul("2024-01-02 09:00")

no_orders <- data.frame(
  reference = character(),
  symbol = character(),
  side = character(),
  type = character(),
  quantity = character(),
  limit = character(),
  time_in_force = character(),
  session = character(),
  status = character(),
  ordered_at = opened[0],
  filled = character(),
  average_price = character()
)

# A trades at 100 plus the minutes since the open, B at 50; a buy limit below
# the price rests, any other order fills. Tests replace its methods.
paper <- broker(
  "paper",
  market = list(
    country = "KR",
    venue = "KRX",
    currency = "KRW",
    open = "09:00",
    close = "15:30",
    utc_offset = "+09:00"
  ),
  intervals = c("1m", "1d"),
  initialize = function() {
    self$calls <- NULL
    self$orders <- no_orders
    self$held <- c("005930" = 0, "000660" = 0)
    self$cash <- 10000
  },
  tick = function(now) {
    self$now <- seoul(now)
    self$fill()
  },
  minute = function() floor(as.numeric(self$now - opened, "mins")),
  price = function(symbol) if (symbol == A) 100 + self$minute() else 50,
  fill = function() {
    for (i in which(self$orders$status == "open")) {
      order <- self$orders[i, ]
      price <- self$price(order$symbol)
      if (order$side == "buy" && isTRUE(as.numeric(order$limit) < price)) {
        next
      }
      bought <- as.numeric(order$quantity) * if (order$side == "buy") 1 else -1
      self$held[order$symbol] <- self$held[order$symbol] + bought
      self$cash <- self$cash - bought * price
      now <- list("filled", order$quantity, as.character(price))
      self$orders[i, c("status", "filled", "average_price")] <- now
    }
  },
  number = function(symbol) nrow(self$orders) + 1,
  take = function(order) {
    order$limit <- order$limit %||% NA
    order$reference <- as.character(self$number(order$symbol))
    state <- list(status = "open", ordered_at = self$now, filled = "0")
    row <- data.frame(c(order, state), average_price = NA)
    self$orders <- rbind(self$orders, row[names(self$orders)])
    self$fill()
    order$reference
  },
  withdraw = function(reference) {
    row <- self$orders$reference == reference & self$orders$status == "open"
    stopifnot(sum(row) == 1)
    self$orders$status[row] <- "canceled"
  },
  called = function(name) self$calls <- c(self$calls, name),
  connect = function(env) {
    self$called("connect")
    if (env != "demo") {
      stop("paper has no ", env, " account")
    }
    "12345678"
  },
  quote = function(symbol) list(price = self$price(symbol)),
  bars = function(symbol, interval, count) {
    if (!interval %in% self$intervals) {
      stop("no such bars")
    }
    now <- self$minute()
    i <- if (interval == "1d") now else seq(max(0, now - count), now - 1)
    close <- if (symbol == A) 100 + i else rep(50, length(i))
    data.frame(
      time = if (interval == "1d") seoul("2024-01-02") else opened + 60 * i,
      open = close,
      high = close,
      low = close,
      close = close,
      volume = if (interval == "1d") now else 1
    )
  },
  holdings = function() {
    held <- self$held[self$held != 0]
    data.frame(
      symbol = names(held),
      quantity = held,
      sellable = held,
      price = rep(NA, length(held))
    )
  },
  instrument = function(symbol) {
    list(ticks = data.frame(from = 0, size = 1), lot_size = 1)
  },
  place = function(order) {
    self$called("place")
    self$take(order)
  },
  cancel = function(reference, order) {
    self$called(paste("cancel", reference))
    self$withdraw(reference)
    NULL
  },
  working_orders = function() self$orders[self$orders$status == "open", ],
  order_history = function(start, end) {
    day <- as.Date(self$orders$ordered_at, tz = "Asia/Seoul")
    self$orders[start <= day & day <= end, ]
  }
)
funded <- paper
funded$buying_power <- function() self$cash

# Ctrl-C, where nothing holds it off.
press <- function() {
  signalCondition(structure(list(), class = c("interrupt", "condition")))
}

# Trades A and B from 09:05 until Ctrl-C at `until` minutes past the open.
# `steps[["7"]](ctx)` is called on A's bar of 09:07.
run <- function(
  broker,
  steps = list(),
  journal = tempfile(),
  until = 15,
  interval = "1m",
  ...
) {
  start <- opened + 5 * 60
  if (is.environment(broker)) {
    broker$now <- start
  }
  late <- FALSE
  tick <- function(now) {
    stopifnot(now < opened + 86400)
    broker$tick(now)
    late <<- now >= opened + 60 * until
  }
  live <- trade_r
  local_mocked_bindings(
    lock_folder = function() locks,
    trade_r = function(handlers, ...) {
      handlers$poll <- function() if (late || isTRUE(broker$pressed)) TRUE
      live(handlers, ..., time = list(start = as.integer(start), tick = tick))
    }
  )
  plan <- list(on_bar = function(ctx, bar) {
    step <- steps[[as.character(bar$close - 100)]]
    if (bar$symbol == A && !is.null(step)) {
      step(ctx)
    }
  })
  trade(plan, c(A, B), journal, broker, interval = interval, ...)
}

# The journal's "symbol action outcome" of each order line but the pending ones.
outcomes <- function(journal) {
  lines <- grep('"symbol"', readLines(journal)[-1], value = TRUE)
  read <- function(name) {
    sub(sprintf('.*"%s":"([^"]*)".*', name), "\\1", lines)
  }
  outcome <- read("outcome")
  paste(read("symbol"), read("action"), outcome)[outcome != "pending"]
}
