check_string <- function(x, name) {
  if (!is.character(x) || length(x) != 1 || is.na(x)) {
    stop("`", name, "` is one string", call. = FALSE)
  }
}

# As decimal text, which C++ reads exactly; `decimal.mark` because of OutDec.
decimal_text <- function(x, name, digits = 15) {
  if (is.character(x)) {
    check_string(x, name)
    return(x)
  }
  if (!is.numeric(x) || is.object(x) || length(x) != 1 || !is.finite(x)) {
    stop("`", name, "` is one finite number or its text", call. = FALSE)
  }
  format(
    x,
    digits = digits,
    scientific = FALSE,
    trim = TRUE,
    decimal.mark = "."
  )
}

# A limit is never rounded up.
limit_text <- function(x, name) {
  text <- decimal_text(x, name)
  if (is.numeric(x) && as.numeric(text) > x) decimal_text(x, name, 17) else text
}

check_data <- function(data) {
  names <- names(data)
  named <- !is.null(names) && !anyNA(names) && all(nzchar(names))
  if (!is.list(data) || is.data.frame(data) || (length(data) > 0 && !named)) {
    stop(
      "`data` is a list of data frames, each named by its symbol",
      call. = FALSE
    )
  }
}

check_symbols <- function(symbols) {
  if (
    !is.character(symbols) ||
      length(symbols) == 0 ||
      anyNA(symbols) ||
      !all(nzchar(symbols)) ||
      anyDuplicated(symbols)
  ) {
    stop("at a broker, `data` is symbols, each given once", call. = FALSE)
  }
}

# Base R has it from 4.4.
`%||%` <- function(x, y) if (is.null(x)) y else x
