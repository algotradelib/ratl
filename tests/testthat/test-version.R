test_that("the library's version is a version", {
  expect_no_error(numeric_version(algotradelib_version()))
})
