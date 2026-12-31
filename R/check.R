check_string <- function(x, name) {
  if (!is.character(x) || length(x) != 1 || is.na(x)) {
    stop("`", name, "` is one string", call. = FALSE)
  }
}

# As decimal text, which C++ reads exactly; `decimal.mark` because of OutDec.
decimal_text <- function(x, name) {
  if (is.character(x)) {
    check_string(x, name)
    return(x)
  }
  if (!is.numeric(x) || is.object(x) || length(x) != 1 || !is.finite(x)) {
    stop("`", name, "` is one finite number or its text", call. = FALSE)
  }
  format(
    x,
    digits = 15,
    scientific = FALSE,
    trim = TRUE,
    decimal.mark = "."
  )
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
