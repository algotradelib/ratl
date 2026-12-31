# Run by test-trade.R in an R of its own: LIBRARY JOURNAL WHERE
args <- commandArgs(trailingOnly = TRUE)
raised <- tryCatch(
  {
    tools::pskill(Sys.getpid(), tools::SIGINT)
    Sys.sleep(1)
    FALSE
  },
  interrupt = function(c) TRUE
)
if (!raised) {
  cat("ignored\n")
  quit()
}

library(ratl, lib.loc = args[1])
source("helper.R")
calls <- NULL
strategy <- list(
  on_bar = function(ctx, bar) {
    calls <<- c(calls, bar$symbol)
    ctx$target(bar$symbol, 10)
    if (bar$symbol == "000660") {
      # In parentheses, because system() ignores SIGINT until it returns.
      system(paste0("(sleep 0.05; kill -INT ", Sys.getpid(), ")"), wait = FALSE)
      if (args[3] == "in a handler") {
        Sys.sleep(10)
      }
    }
  },
  on_stop = function(ctx) calls <<- c(calls, "stop")
)
# No handler runs in the years between.
data <- bars(c(100, 110))
data$time <- as.Date(c("1990-01-01", "2024-01-01"))
tryCatch(
  trade(strategy, list("005930" = data, "000660" = data), args[2]),
  interrupt = function(c) cat("interrupt\n")
)
cat(calls)
