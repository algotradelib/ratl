#pragma once

#include <Rcpp.h>

#include <cmath>
#include <cstdint>
#include <stdexcept>
#include <string>
#include <vector>

namespace ratl {

/** NA where C++ has NaN. */
inline double number(double value) {
  return std::isnan(value) ? NA_REAL : value;
}

inline Rcpp::NumericVector array(const std::vector<double>& values) {
  return Rcpp::NumericVector::import_transform(values.begin(), values.end(), number);
}

/** Seconds since the epoch, to the microsecond: a double holds no more. */
inline double to_seconds(std::int64_t ns) {
  return static_cast<double>(ns / 1000) / 1e6;
}

/** A POSIXct column in UTC from ns since the epoch. */
inline Rcpp::newDatetimeVector times(const std::vector<std::int64_t>& ns) {
  return Rcpp::newDatetimeVector(Rcpp::NumericVector::import_transform(ns.begin(), ns.end(), to_seconds), "UTC");
}

/** Whether R gave `size` plain numbers. Rcpp alone reads a factor's codes, TRUE as 1 and a matrix as one column. */
inline bool are_numbers(SEXP values, R_xlen_t size) {
  return (Rcpp::is<Rcpp::NumericVector>(values) || Rcpp::is<Rcpp::IntegerVector>(values)) && !Rf_isObject(values) &&
    Rf_getAttrib(values, R_DimSymbol) == R_NilValue && Rf_xlength(values) == size;
}

inline double number_of(SEXP value, const char* name) {
  if (!are_numbers(value, 1)) {
    throw std::invalid_argument(std::string(name) + " is one number");
  }
  return Rcpp::as<double>(value);
}

/** Rcpp alone cuts 1.5 to 1. */
inline std::int64_t whole_of(SEXP value, const char* name, double limit) {
  const auto number = number_of(value, name);
  if (!(std::abs(number) <= limit) || number != std::trunc(number)) {
    throw std::invalid_argument(std::string(name) + " is a whole number in range");
  }
  return static_cast<std::int64_t>(number);
}

/** The bars of one data frame; an open of NaN means the source has none. */
struct Columns {
  std::vector<std::int64_t> time; // ns since the epoch
  Rcpp::NumericVector open, high, low, close, volume;
};

inline std::vector<std::int64_t> time_of(SEXP time, const std::string& name) {
  Rcpp::NumericVector seconds;
  if (Rf_inherits(time, "POSIXct")) {
    seconds = Rcpp::as<Rcpp::NumericVector>(time);
  } else if (Rf_inherits(time, "Date")) {
    seconds = Rcpp::floor(Rcpp::as<Rcpp::NumericVector>(time)) * 86400.0;
  } else {
    throw std::invalid_argument(name + ": time is a column of Date or POSIXct");
  }
  std::vector<std::int64_t> ns;
  ns.reserve(seconds.size());
  for (const double at : seconds) {
    // 64 bits of ns end in 2262: this leaves room for the longest period.
    if (!(std::abs(at) <= 9e9)) {
      throw std::invalid_argument(
        name + ": time at row " + std::to_string(ns.size() + 1) + " is missing or out of range"
      );
    }
    ns.push_back(std::llround(at * 1e6) * 1000);
  }
  return ns;
}

inline Columns columns_of(SEXP bars, const std::string& name) {
  // Rcpp alone makes a data frame of a list and repeats its short columns.
  if (!Rcpp::is<Rcpp::DataFrame>(bars)) {
    throw std::invalid_argument(name + ": bars are a data frame");
  }
  const Rcpp::DataFrame frame(bars);
  const auto rows = frame.nrows();
  const auto find = [&](const char* column) -> SEXP {
    return frame.containsElementNamed(column) ? static_cast<SEXP>(frame[column]) : R_NilValue;
  };
  const auto numbers = [&](const char* column) {
    const SEXP values = find(column);
    if (!are_numbers(values, rows)) {
      throw std::invalid_argument(name + ": " + column + " is a column of numbers");
    }
    return Rcpp::as<Rcpp::NumericVector>(values);
  };
  Columns columns;
  columns.time = time_of(find("time"), name);
  if (columns.time.size() != static_cast<std::size_t>(rows)) {
    throw std::invalid_argument(name + ": time has one value per row");
  }
  // read.csv() makes an empty column logical.
  const SEXP open = find("open");
  const bool none = open == R_NilValue ||
    (Rcpp::is<Rcpp::LogicalVector>(open) && Rcpp::is_true(Rcpp::all(Rcpp::is_na(Rcpp::LogicalVector(open)))));
  columns.open = none ? Rcpp::NumericVector(rows, NA_REAL) : numbers("open");
  columns.high = numbers("high");
  columns.low = numbers("low");
  columns.close = numbers("close");
  columns.volume = numbers("volume");
  return columns;
}

} // namespace ratl
