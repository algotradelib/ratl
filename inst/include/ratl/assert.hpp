#pragma once

// Sets algotradelib's assert to Boost's; include it before any algotradelib header.
#include <boost/assert.hpp>

#include <Rcpp.h>

#include <string>

#define ATL_ASSERT(condition) BOOST_ASSERT(condition)

// Boost calls these with -DBOOST_ENABLE_ASSERT_DEBUG_HANDLER in a package's PKG_CPPFLAGS: a failed assert is then an R
// error instead of the end of R. An installed package has no asserts (NDEBUG).
namespace boost {

inline void assertion_failed(const char* expr, const char* function, const char*, long) {
  Rcpp::stop(std::string("assertion failed: ") + expr + " in " + function);
}

inline void assertion_failed_msg(const char* expr, const char* msg, const char* function, const char*, long) {
  Rcpp::stop(std::string(msg) + ": " + expr + " in " + function);
}

} // namespace boost
