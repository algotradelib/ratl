#pragma once

// The header for C++ code in R packages: `LinkingTo: ratl, BH, Rcpp`, and this before any algotradelib header.
#include <Rcpp.h>

#include <ratl/assert.hpp>

#include <ratl/adapters.hpp>
#include <ratl/arrays.hpp>
#include <ratl/backtest.hpp>
#include <ratl/live.hpp>
#include <ratl/package.hpp>
#include <ratl/version.hpp>
// ratl/brokers.hpp, ratl/r_broker.hpp and ratl/steps.hpp are not here: they need OpenSSL.

// On Windows, live.hpp reaches windows.h, whose macros hide R's constants; RcppExports.cpp needs those.
#undef TRUE
#undef FALSE
