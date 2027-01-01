#' Store a broker's login
#'
#' Asks for a broker's login and stores it in the system's key store, where
#' [trade()] reads it.
#' What is typed is not shown, and nothing is sent to the broker.
#' A stored login is replaced.
#'
#' It needs an R session you type in.
#' On a Linux without a desktop, `options(keyring_backend = "file")` keeps the
#' logins in an encrypted file.
#' The login is stored as service `ratl` and user `<broker>/<env>`, such as
#' `kis/demo`.
#'
#' @param broker One of the brokers [trade()] takes, such as `"kis"`.
#' @param env `"demo"`, the default where the broker has one, or `"real"`, which
#'   is written out.
#'   Where a demo account reads market data with a real login (KIS), store both;
#'   the real one names an account only if it trades.
#'
#' @return `NULL`, invisibly.
#' @seealso [trade()]
#' @export
#' @examples
#' \dontrun{
#' login("kis")
#' login("upbit", env = "real")
#' }
login <- function(broker, env = NULL) {
  check_string(broker, "broker")
  if (!is.null(env)) {
    check_string(env, "env")
  }
  asked <- login_prompts(broker, env)
  store <- key_store()
  if (is.null(store)) {
    stop(
      "this system has no key store: set ",
      "options(keyring_backend = \"file\") first",
      call. = FALSE
    )
  }
  if (!hides_input()) {
    stop(
      "this session cannot hide what is typed: call login() in another one",
      call. = FALSE
    )
  }
  problem <- ask_and_store(store, broker, asked$env, asked$prompts)
  if (!is.null(problem)) {
    stop(problem, call. = FALSE)
  }
  invisible()
}

# The two below hold a login: they return what to say, and signal nothing.
#' @importFrom askpass askpass
ask_and_store <- function(store, broker, env, prompts) {
  failed <- "the login could not be read"
  cancelled <- "login() was cancelled"
  tryCatch(
    silently(allowInterrupts({
      answers <- character()
      for (prompt in prompts) {
        answer <- askpass(paste0(prompt, ": "))
        if (is.null(answer)) {
          return(cancelled)
        }
        check_string(answer, "answer")
        answers <- c(answers, answer)
      }
      login <- login_document(broker, env, answers)
      if (!is.null(login$problem)) {
        return(login$problem)
      }
      failed <- "the key store did not take the login"
      store$set_with_value("ratl", paste0(broker, "/", env), login$document)
      NULL
    })),
    error = function(e) failed,
    interrupt = function(e) cancelled
  )
}

# C++ calls it; both are NULL where no login is stored as `name`.
stored <- function(name) {
  problem <- function(text) list(document = NULL, problem = text)
  tryCatch(
    silently(allowInterrupts({
      store <- key_store()
      none <- is.null(store) ||
        no_file(store) ||
        !name %in% store$list("ratl")$username
      document <- NULL
      if (!none) {
        document <- store$get("ratl", name)
        check_string(document, "document")
      }
      list(document = document, problem = NULL)
    })),
    error = function(e) {
      problem("the key store could not be read: unlock it and start again")
    },
    interrupt = function(e) problem("reading the login was cancelled")
  )
}

# Whether the file backend's keyring is not there yet: reading it would ask for a
# new password. The list leaves out a name that starts with a dot.
no_file <- function(store) {
  if (store$name != "file") {
    return(FALSE)
  }
  name <- store$keyring_default()
  !startsWith(name, ".") && !name %in% store$keyring_list()$keyring
}

# NULL where keyring would keep a login in this session only.
#' @importFrom keyring default_backend
key_store <- function() {
  store <- suppressWarnings(default_backend())
  if (store$name != "env") store
}

# askpass shows what is typed where a terminal cannot turn its echo off.
hides_input <- function() {
  terminal <- isatty(stdin())
  dialog <- !is.null(getOption("askpass")) ||
    .Platform$OS.type == "windows" ||
    (!terminal && Sys.info()[["sysname"]] == "Darwin")
  turns_off <- function() {
    system("stty -echo && stty echo", ignore.stderr = TRUE) == 0
  }
  interactive() && (dialog || (terminal && turns_off()))
}

silently <- function(expr) suppressMessages(suppressWarnings(expr))
