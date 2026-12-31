#include <ratl/version.hpp>

#include <string>

//' The version of algotradelib
//'
//' The version of the 'algotradelib' C++ library that ratl was built with.
//'
//' @return A string.
//' @export
//' @examples
//' algotradelib_version()
// [[Rcpp::export(rng = false)]]
std::string algotradelib_version() {
  return ratl::algotradelib_version;
}
