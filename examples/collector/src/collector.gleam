//// Collect Hacker News stories and comments that match a query into
//// `data/`, a little more each run:
////
////     gleam run -- "web scraping"
////
//// The first run reads the last 7 days. Later runs read only what's new
//// since the last one (the cursor is in `data/state.json`), and nothing is
//// ever stored twice.

import argv
import collector/hn
import collector/item
import collector/store
import gleam/dict
import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string
import gleam/time/timestamp
import scream/fetch

const dir = "data"

const first_run_days = 7

pub fn main() -> Nil {
  case argv.load().arguments {
    [query] -> collect(query)
    _ -> io.println_error("usage: gleam run -- <query>")
  }
}

/// A fetcher that says who it is, waits a second between requests, and
/// retries when the server asks it to slow down: 429 and 503 always, plus
/// any status given to `with_retry_on`. It waits as long as `Retry-After`
/// (or `x-ratelimit-reset`) says, up to `with_max_wait`.
pub fn fetcher() -> fetch.Fetcher {
  fetch.new(
    "scream-collector-example/1.0 (+https://tangled.org/gudetimes.tngl.sh/scream)",
  )
  |> fetch.with_header("accept", "application/json")
  |> fetch.with_delay(1000)
  |> fetch.with_retries(4)
  |> fetch.with_retry_on([502, 504])
  |> fetch.with_max_wait(60_000)
}

fn collect(query: String) -> Nil {
  let now = now()
  let after =
    store.cursors(dir)
    |> dict.get(query)
    |> result.unwrap(now - first_run_days * 86_400)
  let #(added, newest) =
    walk(fetcher(), query, after, None, store.seen(dir), 0, after)
  let assert Ok(Nil) = store.set_cursor(dir, query, newest)
  io.println(
    int.to_string(added) <> " new items for \"" <> query <> "\" in " <> dir,
  )
}

/// Read pages newest first until the window back to `after` is empty,
/// storing each page as it arrives.
fn walk(
  fetcher: fetch.Fetcher,
  query: String,
  after: Int,
  before: Option(Int),
  seen: Set(String),
  added: Int,
  newest: Int,
) -> #(Int, Int) {
  let page = case fetch.get(fetcher, hn.search_url(query, after, before)) {
    Ok(fetch.Response(status: 200, body:, ..)) -> hn.decode(body, now())
    Ok(response) -> Error("status " <> int.to_string(response.status))
    Error(error) -> Error(string.inspect(error))
  }
  case page {
    Error(reason) -> {
      io.println_error("stopped: " <> reason)
      // Keep the old cursor so the next run reads what this one missed.
      #(added, after)
    }
    Ok([]) -> #(added, newest)
    Ok(items) -> {
      let assert Ok(#(new, seen)) = store.append(dir, items, seen)
      let times = list.map(items, fn(found: item.Item) { found.created })
      let newest = list.fold(times, newest, int.max)
      let oldest = list.fold(times, newest, int.min)
      case list.length(items) < hn.page_size || Some(oldest) == before {
        True -> #(added + new, newest)
        False ->
          walk(fetcher, query, after, Some(oldest), seen, added + new, newest)
      }
    }
  }
}

fn now() -> Int {
  timestamp.system_time() |> timestamp.to_unix_seconds |> float.truncate
}
