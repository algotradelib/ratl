#pragma once

// Only for a file that compiles Boost.JSON's source, before it: from 1.93 that calls Boost.Charconv, which BH does not
// have compiled. This writes every format as scientific.
// https://github.com/boostorg/json/issues/1233
#if __has_include(<boost/charconv/to_chars.hpp>)

#include <boost/charconv/to_chars.hpp>

#include <charconv>
#include <cstddef>
#include <cstdio>
#include <cstring>
#include <system_error>

namespace boost::charconv {

inline to_chars_result to_chars(char* first, char* last, double value, chars_format) noexcept {
// The second is 0 below macOS 13.3, whose library lacks it for a double.
#if defined(__cpp_lib_to_chars) || _LIBCPP_AVAILABILITY_HAS_TO_CHARS_FLOATING_POINT
  const auto written = std::to_chars(first, last, value, std::chars_format::scientific);
  return {written.ptr, written.ec};
#else
  char text[32];
  const int size = std::snprintf(text, sizeof(text), "%.16e", value);
  if (size <= 0 || last - first < size) {
    return {last, std::errc::value_too_large};
  }
  std::memcpy(first, text, static_cast<std::size_t>(size));
  return {first + size, std::errc()};
#endif
}

} // namespace boost::charconv

#endif
