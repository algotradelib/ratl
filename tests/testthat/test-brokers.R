# Nothing here reaches a broker: a run stops at its login, its lock or its journal.
skip_on_os("windows")

kis <- '{"app_key":"planted-key","app_secret":"planted-secret","demo":%s%s}'
kis_real <- sprintf(kis, "false", "")
kis_demo <- function(account = "12345678") {
  sprintf(kis, "true", sprintf(',"account_number":"%s"', account))
}
# Binance's published example.
binance_key <- "MC4CAQAwBQYDK2VwBCIEIIJEYWtGBrhACmb9Dvy+qa8WEf0lQOl1s4CLIAB9m89u"

# A key store in memory by name, in place of the user's, with no broker's
# variable set and every folder a temporary one; a function there is called.
local_logins <- function(env = parent.frame()) {
  logins <- new.env()
  folder <- withr::local_tempdir(.local_envir = env)
  store <- list(
    name = "memory",
    list = function(service) {
      if (exists("fails", logins)) {
        logins$fails()
      }
      data.frame(username = ls(logins))
    },
    get = function(service, name) {
      login <- logins[[name]]
      if (is.function(login)) login() else login
    },
    set_with_value = function(service, name, text) logins[[name]] <- text
  )
  local_mocked_bindings(
    key_store = function() store,
    hides_input = function() TRUE,
    lock_folder = function() file.path(folder, "locks/pyatl"),
    .env = env
  )
  brokers <- paste(c("toss", broker_names()), collapse = "|")
  names <- grep(
    sprintf("^(%s)_", toupper(brokers)),
    names(Sys.getenv()),
    value = TRUE
  )
  hidden <- rep(NA_character_, length(names))
  names(hidden) <- names
  folders <- c(XDG_CACHE_HOME = folder, XDG_STATE_HOME = folder)
  withr::local_envvar(c(hidden, folders), .local_envir = env)
  logins
}

# A folder as the journal refuses the run before anything is sent.
start <- function(broker, env = NULL, journal = tempdir(), ...) {
  idle <- list(on_bar = function(ctx, bar) NULL)
  trade(idle, "005930", journal, broker, env, interval = "1m", ...)
}

# What a calling handler, traceback() or a dumped frame shows of a condition.
shown <- function(call) {
  seen <- NULL
  outside <- sys.nframe()
  text <- function(x) capture.output(print(x), str(x))
  look <- function(e) {
    ours <- Filter(
      function(frame) identical(topenv(frame), asNamespace("ratl")),
      sys.frames()
    )
    seen <<- c(
      seen,
      text(unclass(e)),
      text(tail(as.list(sys.calls()), -outside)),
      unlist(lapply(ours, function(frame) text(as.list(frame))))
    )
  }
  try(withCallingHandlers(call, condition = look), silent = TRUE)
  expect_false(is.null(seen))
  paste(seen, collapse = "\n")
}

test_that("every broker stores each login it takes", {
  logins <- local_logins()
  names <- NULL
  for (broker in broker_names()) {
    for (env in list(NULL, "real")) {
      asked <- tryCatch(login_prompts(broker, env), error = function(e) NULL)
      if (is.null(asked)) {
        next
      }
      prompts <- asked$prompts
      answers <- ifelse(grepl("Enter", prompts), "", "12345678")
      if (broker == "binance") {
        answers[prompts == "secret key"] <- binance_key
      }
      typed <- paste0(prompts, ": ")
      withr::with_options(
        list(askpass = function(prompt) answers[match(prompt, typed)]),
        login(broker, env)
      )
      name <- paste0(broker, "/", asked$env)
      expect_identical(ls(logins), name)
      for (field in gsub(" ", "_", prompts[nzchar(answers)])) {
        expect_match(logins[[name]], paste0('"', field, '":"'), fixed = TRUE)
      }
      names <- c(names, name)
      rm(list = name, envir = logins)
    }
  }
  both <- c("kis", "kiwoom", "alpaca", "binance")
  expect_contains(names, c(paste0(both, "/demo"), paste0(both, "/real")))
})

test_that("login() asks nothing it could show or not keep, and shows nothing", {
  logins <- local_logins()
  answer <- function(prompt) stop("not asked")
  withr::local_options(askpass = function(prompt) answer(prompt))
  local({
    local_mocked_bindings(hides_input = function() FALSE)
    expect_error(login("kis"), "cannot hide what is typed")
    local_mocked_bindings(key_store = function() NULL)
    expect_error(login("kis"), "has no key store")
  })
  expect_error(login("upbit"), "no demo: write env = \"real\"")
  expect_error(login("upbit", c("real", "demo")), "`env` is one string")

  answer <- function(prompt) NULL
  expect_error(login("kis"), "login\\(\\) was cancelled")
  answer <- function(prompt) NA_character_
  expect_error(login("kis"), "the login could not be read")
  answer <- function(prompt) {
    message("planted")
    warning("planted")
    "planted"
  }
  # The key is not in Binance's form.
  refused <- expect_no_message(expect_no_warning(shown(login("binance"))))
  expect_match(refused, "secret_key")
  expect_no_match(refused, "planted")
  answer <- function(prompt) {
    if (grepl("Enter", prompt)) "" else "12345678"
  }
  store <- key_store()
  store$set_with_value <- function(service, name, text) {
    warning(text)
    stop(errorCondition(text, class = text, data = text))
  }
  local_mocked_bindings(key_store = function() store)
  failed <- shown(login("kiwoom"))
  expect_match(failed, "the key store did not take the login")
  expect_no_match(failed, "12345678")
  expect_length(ls(logins), 0)
})

test_that("keyring keeps a login in a file, and its env backend is not used", {
  expect_false(hides_input())
  folder <- withr::local_tempdir()
  withr::local_options(
    keyring_backend = "env",
    keyring_file_dir = folder,
    askpass = function(prompt) if (grepl("Enter", prompt)) "" else "12345678"
  )
  none <- list(document = NULL, problem = NULL)
  expect_null(key_store())
  expect_identical(stored("kiwoom/demo"), none)
  withr::local_options(keyring_backend = "file")
  expect_identical(stored("kiwoom/demo"), none)
  expect_length(list.files(folder), 0)
  key_store()$keyring_create(password = "planted")
  local_mocked_bindings(hides_input = function() TRUE)
  login("kiwoom")
  expect_match(stored("kiwoom/demo")$document, "12345678")
  expect_identical(stored("kiwoom/real"), none)

  # keyring does not list this one.
  withr::local_options(keyring_keyring = ".trading")
  key_store()$keyring_create(password = "planted")
  login("kiwoom")
  expect_match(stored("kiwoom/demo")$document, "12345678")
})

test_that("a limit is not rounded up", {
  below <- 1 - .Machine$double.eps
  expect_identical(limit_text(below, "max_position"), "0.99999999999999978")
  expect_identical(limit_text(1, "max_position"), "1")
  expect_identical(limit_text(0.07, "max_position"), "0.07")
  expect_identical(limit_text("0.10", "max_position"), "0.10")
})

test_that("real money needs env = \"real\" written out", {
  local_logins()
  for (broker in broker_names()) {
    expect_error(start(broker), "has no demo|no login is stored|give cash")
    expect_error(
      start(broker, "real"),
      sprintf("no login is stored as %s/real|give cash", broker)
    )
    expect_error(start(broker, "r"), "env 'r' is not available|give cash")
  }
  expect_error(start("upbit", "demo"), "'demo' is not available at upbit")
  expect_error(start("kiss"), "broker 'kiss' is not supported; 'mock', ")
})

test_that("a login is stored first, and never shown", {
  logins <- local_logins()
  withr::local_envvar(UPBIT_API_KEY = "planted-key")
  text <- shown(start("upbit", "real"))
  expect_match(text, "set UPBIT_API_KEY and UPBIT_SECRET_KEY")
  withr::local_envvar(UPBIT_SECRET_KEY = "planted-secret")
  later <- shown(start("upbit", "real"))
  expect_match(later, "journal")
  expect_no_match(c(text, later), "planted")
})

test_that("a stored login that does not fit never gives way to the variables", {
  logins <- local_logins()
  withr::local_envvar(
    KIS_API_KEY = "planted-key",
    KIS_SECRET_KEY = "planted-secret",
    KIS_ACCOUNT_NUMBER = "12345678",
    KIS_DEMO_API_KEY = "planted-key",
    KIS_DEMO_SECRET_KEY = "planted-secret",
    KIS_DEMO_ACCOUNT_NUMBER = "12345678"
  )
  expect_error(start("kis"), "journal")
  fails <- function() {
    warning("planted")
    stop(errorCondition("planted", class = "planted"))
  }
  wrong <- list(
    list(kis_real, "stored as kis/demo is not for env 'demo'"),
    list("", "kis/demo"),
    list("{\"planted\":", "kis/demo"),
    list(fails, "the key store could not be read"),
    list(function() NULL, "the key store could not be read")
  )
  for (one in wrong) {
    logins[["kis/demo"]] <- one[[1]]
    text <- shown(start("kis"))
    expect_match(text, one[[2]])
    expect_no_match(text, "planted")
  }
  # The login a KIS demo reads market data with.
  logins[["kis/demo"]] <- kis_demo()
  logins[["kis/real"]] <- fails
  expect_error(start("kis"), "the key store could not be read")
  logins[["kis/real"]] <- kis_real
  expect_error(start("kis"), "journal")
  expect_error(start("kis", "real"), "account_number")
  logins$fails <- fails
  expect_error(start("upbit", "real"), "the key store could not be read")
})

test_that("Ctrl-C while a login is read stops the start and shows nothing", {
  logins <- local_logins()
  logins[["upbit/real"]] <- "planted-stored"
  withr::local_envvar(UPBIT_API_KEY = "a", UPBIT_SECRET_KEY = "b")
  check <- check_string
  local_mocked_bindings(check_string = function(x, name) {
    if (name == "document") {
      signalCondition(structure(list(), class = c("interrupt", "condition")))
    }
    check(x, name)
  })
  text <- shown(start("upbit", "real"))
  expect_match(text, "reading the login was cancelled")
  expect_no_match(text, "planted")
})

test_that("a KIS demo reads both logins from variables", {
  local_logins()
  withr::local_envvar(KIS_DEMO_API_KEY = "a", KIS_DEMO_SECRET_KEY = "b")
  expect_error(start("kis"), "KIS_DEMO_ACCOUNT_NUMBER")
  withr::local_envvar(KIS_DEMO_ACCOUNT_NUMBER = "12345678")
  expect_error(start("kis"), "set KIS_API_KEY and KIS_SECRET_KEY$")
  withr::local_envvar(KIS_API_KEY = "a", KIS_SECRET_KEY = "b")
  expect_error(start("kis"), "journal")
})

test_that("one run at a time trades at a broker, whatever the journal", {
  skip_if(!nzchar(Sys.which("perl")), "no perl to hold the lock")
  logins <- local_logins()
  logins[["kis/demo"]] <- kis_demo()
  logins[["kis/real"]] <- kis_real
  expect_error(start("kis"), "journal")
  lock <- file.path(lock_folder(), "kis-demo.lock")
  expect_identical(format(file.mode(dirname(lock))), "700")
  # Holds the lock until its output is closed.
  script <- "$|=1;open F,'<',shift;flock F,2;while(print \"held\\n\"){sleep 1}"
  held <- pipe(paste("perl -e", shQuote(script), shQuote(lock)), "r")
  readLines(held, 1)
  for (journal in c(tempdir(), tempfile())) {
    expect_error(
      start("kis", journal = journal),
      "another ratl or pyatl run trades at kis-demo"
    )
  }
  close(held)
  expect_error(start("kis"), "journal")
})

test_that("the lock is where the account database says", {
  folder <- lock_folder()
  expect_match(folder, "^/.*/\\.local/state/pyatl$")
  withr::local_envvar(HOME = tempdir(), XDG_STATE_HOME = tempdir())
  expect_identical(lock_folder(), folder)
})

test_that("a journal belongs to an account", {
  logins <- local_logins()
  logins[["kis/real"]] <- kis_real
  path <- tempfile()
  data <- bars(c(100, 110, 120))
  # An empty journal would let the runs below go on to the broker.
  trade(targets(c(1, NA, NA)), list("005930" = data), path)
  expect_match(readLines(path, 1), "mock:ratl")
  scopes <- vapply(
    c("11111111", "22222222", "11111111"),
    function(account) {
      logins[["kis/demo"]] <- kis_demo(account)
      conditionMessage(expect_error(
        start("kis", journal = path),
        "belongs to mock:ratl, not to kis-demo-"
      ))
    },
    ""
  )
  expect_identical(scopes[[1]], scopes[[3]])
  expect_false(scopes[[1]] == scopes[[2]])
})

test_that("a handler's error waits for the end of the run", {
  withr::local_options(error = function() NULL)
  mine <- errorCondition("mine", class = "my_error", data = 42)
  handlers <- list(
    on_bar = function(ctx) mine,
    on_stop = function(ctx) stop(mine)
  )
  seen <- NULL
  look <- function(handlers) {
    seen <<- list(getOption("error"), handlers$on_bar(1), handlers$on_stop(1))
    "result"
  }
  expect_identical(at_broker(handlers, look), mine)
  expect_identical(seen, list(NULL, NULL, TRUE))
  expect_false(is.null(getOption("error")))
  expect_identical(at_broker(handlers, function(handlers) 1), 1)

  unclean <- function(handlers) {
    handlers$on_stop(1)
    stop("not every order")
  }
  failed <- at_broker(handlers, unclean)
  expect_identical(attr(failed, "withdrawal"), "not every order")
  expect_s3_class(failed, "my_error")
})

test_that("a broker's result prints what the broker gives", {
  open <- data.frame(symbol = "005930")
  result <- list(ending = "clean", refused = 2, cash = 1500, open_orders = open)
  expect_output(
    print(structure(result, class = "ratl_trade")),
    "clean\nRefused: 2\nCash: 1,500\nOpen orders of others: 1$"
  )
})
