#pragma once

#include <ratl/assert.hpp>

#include <algotradelib/bindings_lite>

#include <Rcpp.h>

#include <cstddef>
#include <string>

namespace ratl {

namespace atl = algotradelib;

using namespace atl::bindings;

/** What `<algotradelib/bindings_lite>` takes from R. */
struct Package {
  static constexpr const char* name = "ratl";
  static constexpr const char* none = "NULL";
  static constexpr std::size_t first_row = 1;
  using Error = Rcpp::LongjumpException;

  static std::string describe(const Error&) {
    return "its strategy stopped it";
  }
};

using Context = atl::bindings::Context<Package>;

} // namespace ratl
