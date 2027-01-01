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

  /** `name = value` as R writes it. */
  static std::string argument(const std::string& name, const std::string& value) {
    return name + " = \"" + value + "\"";
  }

  static std::string property(const std::string& object, const std::string& name) {
    return object + "'s " + name;
  }
};

using Context = atl::bindings::Context<Package>;

} // namespace ratl
