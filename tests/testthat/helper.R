bars <- function(open, close = open, start = "2026-01-05") {
  data.frame(
    time = as.Date(start) + seq_along(open) - 1,
    open = open,
    high = pmax(open, close),
    low = pmin(open, close),
    close = close,
    volume = 1000
  )
}

# Every price differs, so each fill rule gives its own.
distinct <- bars(c(100, 111, 122, 133), c(105, 116, 127, 138))

# Targets these quantities, one per bar; NA sets none.
targets <- function(quantities) {
  n <- 0
  list(on_bar = function(ctx, bar) {
    n <<- n + 1
    if (n <= length(quantities) && !is.na(quantities[n])) {
      ctx$target(bar$symbol, quantities[n])
    }
  })
}

utc <- function(x) as.POSIXct(x, tz = "UTC")
