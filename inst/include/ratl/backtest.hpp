#pragma once

#include <ratl/adapters.hpp>

#include <Rcpp.h>

#include <memory>
#include <string>
#include <utility>
#include <vector>

namespace ratl {

using Replay = atl::bindings::Replay<Handlers>;

/** Makes a replay of an R strategy. @param strategy The list `with_places()` made; the caller keeps it. */
inline std::unique_ptr<Replay> make_replay(
  const Rcpp::List& strategy, const std::vector<std::string>& symbols, const Settings& settings,
  const std::string& interval, const std::string& stamp
) {
  auto handlers = std::make_unique<Handlers>(strategy, ids_of(settings, symbols), currency_of(settings));
  auto* h = handlers.get();
  if (h->takes_bar()) {
    return std::make_unique<Replay>(ROnBar{{h}}, std::move(handlers), symbols, settings, interval, stamp);
  }
  return std::make_unique<Replay>(ROnBars{{h}}, std::move(handlers), symbols, settings, interval, stamp);
}

} // namespace ratl
