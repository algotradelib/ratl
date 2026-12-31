#pragma once

// The header for C++ code in R packages: `LinkingTo: ratl, BH, Rcpp`, and this before any algotradelib header.
#include <Rcpp.h>

#include <ratl/assert.hpp>

#include <ratl/adapters.hpp>
#include <ratl/arrays.hpp>
#include <ratl/backtest.hpp>
#include <ratl/fills.hpp>
#include <ratl/live.hpp>
#include <ratl/series.hpp>
#include <ratl/version.hpp>
#include <ratl/views.hpp>
// ratl/brokers.hpp, ratl/r_broker.hpp and ratl/steps.hpp are not here: they need OpenSSL, and there is no trading at a
// broker on Windows.

// On Windows, live.hpp reaches windows.h, whose macros hide R's constants; RcppExports.cpp needs those.
#undef TRUE
#undef FALSE
