//// The waiting rules behind `scream/fetch`, kept pure so they can be tested
//// without a network.

import gleam/int
import gleam/list
import gleam/string

/// Whether a response status means "try again later": 429, 503, or one of
/// the `also` statuses a fetcher was told to retry.
pub fn should_retry(status: Int, also: List(Int)) -> Bool {
  status == 429 || status == 503 || list.contains(also, status)
}

/// How long the server asked us to wait. `Retry-After` comes first; without
/// it, `x-ratelimit-reset`, the seconds until the rate-limit window resets,
/// as Reddit and Arctic Shift send it. Both are read as whole seconds; HTTP
/// dates aren't supported and give an error.
pub fn retry_after_ms(headers: List(#(String, String))) -> Result(Int, Nil) {
  case seconds(headers, "retry-after") {
    Ok(ms) -> Ok(ms)
    Error(Nil) -> seconds(headers, "x-ratelimit-reset")
  }
}

fn seconds(headers: List(#(String, String)), name: String) -> Result(Int, Nil) {
  case list.find(headers, fn(header) { string.lowercase(header.0) == name }) {
    Ok(#(_, value)) ->
      // Reddit sends the reset as a decimal ("53.0"); round up.
      case int.parse(string.trim(value)) {
        Ok(seconds) if seconds >= 0 -> Ok(seconds * 1000)
        Ok(_) -> Error(Nil)
        Error(Nil) -> decimal_seconds(string.trim(value))
      }
    Error(Nil) -> Error(Nil)
  }
}

fn decimal_seconds(value: String) -> Result(Int, Nil) {
  case string.split_once(value, ".") {
    Ok(#(whole, fraction)) ->
      case int.parse(whole), int.parse(fraction) {
        Ok(seconds), Ok(rest) if seconds >= 0 && rest >= 0 ->
          case rest > 0 {
            True -> Ok({ seconds + 1 } * 1000)
            False -> Ok(seconds * 1000)
          }
        _, _ -> Error(Nil)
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
