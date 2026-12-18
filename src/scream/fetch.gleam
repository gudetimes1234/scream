//// Download pages and feeds politely.
////
//// A `Fetcher` waits before every request, sends the User-Agent you give it,
//// follows up to 5 redirects, and when a server answers 429 (Too Many Requests) or
//// 503 it waits as long as the server asked (`Retry-After`) or backs off
//// exponentially, then tries again. `x-ratelimit-reset` counts as asking,
//// when `Retry-After` is absent.
////
//// ```gleam
//// import scream
//// import scream/fetch
////
//// let fetcher = fetch.new("my-research-bot/1.0 (+https://example.com/bot)")
//// let assert Ok(response) =
////   fetch.get(fetcher, "https://example.com/feed.atom")
//// let assert Ok(feed) = scream.parse_xml(response.body)
//// ```
////
//// For a JSON API, add `fetch.with_header("accept", "application/json")` and
//// decode `response.body` with `gleam_json`.
////
//// Use a User-Agent that says who you are and how to reach you: sites rate
//// limit and block anonymous clients first.
////

import gleam/erlang/process
import gleam/http/request
import gleam/httpc
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import scream/internal/redirect
import scream/internal/retry

/// How to make requests: who to say you are, which headers to send, and how
/// long to wait.
///
pub opaque type Fetcher {
  Fetcher(
    user_agent: String,
    headers: List(#(String, String)),
    delay: Int,
    retries: Int,
    timeout: Int,
    max_wait: Int,
    retry_on: List(Int),
  )
}

/// A server's answer. Every status is returned as `Ok`, including 404 and a
/// 429 that outlasted the retries, so check `status` yourself: some sites
/// send a useful body with an error status.
///
/// `url` is the URL the body came from: the one you asked for, or where its
/// redirects ended. Resolve the page's relative links against it.
///
pub type Response {
  Response(
    url: String,
    status: Int,
    headers: List(#(String, String)),
    body: String,
  )
}

/// Why no response came back.
///
pub type FetchError {
  /// The URL couldn't be read.
  InvalidUrl(url: String)
  /// The server couldn't be reached, after every retry.
  ConnectionFailed(reason: String)
  /// No response arrived within the timeout, after every retry.
  Timeout
  /// The body wasn't UTF-8 text.
  NotText
}

/// A fetcher that sends `user_agent` with every request.
///
/// Defaults: 2 seconds between requests, 3 retries, a 30 second timeout, and
/// at most 60 seconds of waiting before a retry.
///
pub fn new(user_agent: String) -> Fetcher {
  Fetcher(
    user_agent:,
    headers: [],
    delay: 2000,
    retries: 3,
    timeout: 30_000,
    max_wait: 60_000,
    retry_on: [],
  )
}

/// Send an extra header with every request, such as `accept` or
/// `authorization`.
///
pub fn with_header(fetcher: Fetcher, name: String, value: String) -> Fetcher {
  Fetcher(..fetcher, headers: list.append(fetcher.headers, [#(name, value)]))
}

/// Milliseconds to wait before every request. This is also the first backoff
/// step when retrying.
///
pub fn with_delay(fetcher: Fetcher, milliseconds: Int) -> Fetcher {
  Fetcher(..fetcher, delay: int.max(milliseconds, 0))
}

/// How many times to retry after a 429, a 503, a timeout or a failed
/// connection.
///
pub fn with_retries(fetcher: Fetcher, retries: Int) -> Fetcher {
  Fetcher(..fetcher, retries: int.max(retries, 0))
}

/// Also retry on these statuses, as if they were 429. For servers that say
/// "slow down" some other way, such as Arctic Shift's 422.
///
pub fn with_retry_on(fetcher: Fetcher, statuses: List(Int)) -> Fetcher {
  Fetcher(..fetcher, retry_on: list.append(fetcher.retry_on, statuses))
}

/// Milliseconds to wait for each response.
///
pub fn with_timeout(fetcher: Fetcher, milliseconds: Int) -> Fetcher {
  Fetcher(..fetcher, timeout: int.max(milliseconds, 1))
}

/// The longest wait before a retry, in milliseconds. If a server's
/// `Retry-After` asks for longer, the fetcher stops and returns that response
/// instead of sleeping.
///
pub fn with_max_wait(fetcher: Fetcher, milliseconds: Int) -> Fetcher {
  Fetcher(..fetcher, max_wait: int.max(milliseconds, 0))
}

/// The User-Agent the fetcher sends.
///
pub fn user_agent(fetcher: Fetcher) -> String {
  fetcher.user_agent
}

/// Milliseconds the fetcher waits before every request.
///
pub fn delay(fetcher: Fetcher) -> Int {
  fetcher.delay
}

/// GET a URL, waiting and retrying as the fetcher is set up to, and
/// following redirects. After 5 redirects in a row, the fifth redirect
/// response is returned as it is.
///
pub fn get(fetcher: Fetcher, url: String) -> Result(Response, FetchError) {
  follow(fetcher, url, 0)
}

fn follow(
  fetcher: Fetcher,
  url: String,
  hops: Int,
) -> Result(Response, FetchError) {
  use response <- result.try(get_once(fetcher, url))
  case redirect.target(response.status, response.headers, from: url) {
    Ok(next) if hops < redirect.max_hops -> follow(fetcher, next, hops + 1)
    _ -> Ok(response)
  }
}

fn get_once(fetcher: Fetcher, url: String) -> Result(Response, FetchError) {
  use req <- result.try(
    request.to(url) |> result.replace_error(InvalidUrl(url)),
  )
  let req =
    list.fold(fetcher.headers, req, fn(req, header) {
      request.set_header(req, header.0, header.1)
    })
    |> request.set_header("user-agent", fetcher.user_agent)
  let config =
    httpc.configure()
    |> httpc.follow_redirects(False)
    |> httpc.timeout(fetcher.timeout)
  attempt(fetcher, config, req, url, 0)
}

fn attempt(
  fetcher: Fetcher,
  config: httpc.Configuration,
  req: request.Request(String),
  url: String,
  number: Int,
) -> Result(Response, FetchError) {
  process.sleep(fetcher.delay)
  let backoff = retry.backoff_ms(fetcher.delay, number, fetcher.max_wait)
  let can_retry = number < fetcher.retries
  case httpc.dispatch(config, req) {
    Ok(resp) -> {
      let response =
        Response(
          url:,
          status: resp.status,
          headers: resp.headers,
          body: resp.body,
        )
      case can_retry && retry.should_retry(resp.status, fetcher.retry_on) {
        False -> Ok(response)
        True -> {
          let wait =
            retry.retry_after_ms(resp.headers) |> result.unwrap(backoff)
          case wait > fetcher.max_wait {
            True -> Ok(response)
            False -> {
              process.sleep(wait)
              attempt(fetcher, config, req, url, number + 1)
            }
          }
        }
      }
    }
    Error(httpc.InvalidUtf8Response) -> Error(NotText)
    Error(error) ->
      case can_retry {
        True -> {
          process.sleep(backoff)
          attempt(fetcher, config, req, url, number + 1)
        }
        False ->
          case error {
            httpc.ResponseTimeout -> Error(Timeout)
            _ -> Error(ConnectionFailed(string.inspect(error)))
          }
      }
  }
}
