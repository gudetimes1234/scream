//// The waiting rules behind `scream/fetch`, kept pure so they can be tested
//// without a network.

import gleam/int
import gleam/list
import gleam/string

/// Whether a response status means "try again later".
pub fn should_retry(status: Int) -> Bool {
  status == 429 || status == 503
}

/// How long the server asked us to wait, from a `Retry-After` header given in
/// seconds. HTTP dates aren't supported and give an error.
pub fn retry_after_ms(headers: List(#(String, String))) -> Result(Int, Nil) {
  case
    list.find(headers, fn(header) {
      string.lowercase(header.0) == "retry-after"
    })
  {
    Ok(#(_, value)) ->
      case int.parse(string.trim(value)) {
        Ok(seconds) if seconds >= 0 -> Ok(seconds * 1000)
        _ -> Error(Nil)
      }
    Error(Nil) -> Error(Nil)
  }
}

/// Exponential backoff: `delay`, then twice that, then four times, capped at
/// `max`. `attempt` counts retries from 0.
pub fn backoff_ms(delay: Int, attempt: Int, max: Int) -> Int {
  int.min(delay * pow2(attempt), max)
}

fn pow2(n: Int) -> Int {
  case n <= 0 {
    True -> 1
    False -> 2 * pow2(n - 1)
  }
}
