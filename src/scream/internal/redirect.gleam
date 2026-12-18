//// Following redirects by hand, so a fetcher knows the URL a body came from.

import gleam/list
import gleam/result
import gleam/string
import gleam/uri

/// The most redirects one `get` follows before returning the redirect itself.
pub const max_hops = 5

/// Where a response redirects to, as an absolute URL: the `Location` header
/// of a 301, 302, 303, 307 or 308, resolved against the URL that was asked
/// for. An error for any other status, or a missing or unreadable `Location`.
pub fn target(
  status: Int,
  headers: List(#(String, String)),
  from url: String,
) -> Result(String, Nil) {
  case status {
    301 | 302 | 303 | 307 | 308 -> {
      use #(_, location) <- result.try(
        list.find(headers, fn(header) {
          string.lowercase(header.0) == "location"
        }),
      )
      use base <- result.try(uri.parse(url))
      use relative <- result.try(uri.parse(string.trim(location)))
      use resolved <- result.map(uri.merge(base, relative))
      uri.to_string(resolved)
    }
    _ -> Error(Nil)
  }
}
