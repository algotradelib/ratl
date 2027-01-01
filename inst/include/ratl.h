#pragma once

// The header for C++ code in R packages: `LinkingTo: ratl, BH, Rcpp`, and this before any algotradelib header.
// It needs OpenSSL's flags; `ratl_lite.h`, for replays alone, does not.
#include <ratl_lite.h>

// RcppExports.cpp of ratl itself needs neither, and they compile slowly.
#ifndef RATL_BUILDING_PACKAGE
#include <ratl/live.hpp>
#include <ratl/r_broker.hpp>
#endif

// On Windows, live.hpp reaches windows.h, whose macros hide R's constants; RcppExports.cpp needs those.
#undef TRUE
#undef FALSE
