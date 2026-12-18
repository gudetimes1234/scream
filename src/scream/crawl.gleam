//// Crawl a site: fetch a page, decide which of its links to follow, and
//// repeat, best link first, within limits you set.
////
//// You decide what to follow. `run` hands every page it fetches to your
//// `visit` function, which returns the links to follow and how much each is
//// worth. Links worth more are fetched first, so a `visit` that scores links
//// by how likely they are to lead somewhere useful (by keyword, by a model's
//// judgment) turns the crawl into a focused one. `follow_all` follows every
//// link, breadth-first.
////
//// ```gleam
//// import scream/crawl
//// import scream/fetch
//// import scream/markdown
////
//// let fetcher = fetch.new("my-research-bot/1.0 (+https://example.com/bot)")
//// let #(pages, summary) =
////   crawl.new(fetcher, ["https://example.com/docs/"])
////   |> crawl.with_limit(20)
////   |> crawl.run(from: [], with: fn(pages, page) {
////     let text = markdown.main_content(page.document) |> markdown.to_markdown
////     #([#(page.url, text), ..pages], crawl.follow_all(page))
////   })
//// ```
////
//// The crawl honors robots.txt: it reads each site's file once, with your
//// fetcher, skips the paths it disallows for your User-Agent's product token
//// (`my-research-bot` above), and waits at least the `Crawl-delay` it asks
//// for between requests.
////

import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import gleam/uri.{type Uri}
import scream.{type Document}
import scream/fetch.{type FetchError, type Fetcher}
import scream/internal/frontier.{type Frontier}
import scream/page.{type Link}
import scream/robots.{type Robots}

/// How to crawl: where to start, which URLs are in bounds, and when to stop.
///
pub opaque type Crawler {
  Crawler(
    fetcher: Fetcher,
    start: List(String),
    limit: Int,
    max_depth: Int,
    scope: fn(String) -> Bool,
    robots_token: String,
  )
}

/// A page the crawl fetched and parsed.
///
pub type Page {
  Page(
    /// The URL the page came from, after redirects.
    url: String,
    /// Links followed to get here: 0 for a start URL.
    depth: Int,
    status: Int,
    document: Document,
    /// The page's links that the crawl could still follow: in scope, not yet
    /// visited, and not past the maximum depth. Empty at the maximum depth.
    links: List(Link),
  )
}

/// What to do after a page: follow some links, each with a priority (higher
/// is fetched sooner; links you leave out are not followed), or stop.
///
pub type Next {
  Follow(List(#(String, Float)))
  Stop
}

/// Why a URL gave no page.
///
pub type Failure {
  FetchFailed(FetchError)
  /// A status outside 200-299, after the fetcher's retries.
  BadStatus(Int)
  /// The response wasn't HTML, or couldn't be parsed as HTML.
  NotHtml(content_type: String)
}

/// What a crawl did.
///
pub type Summary {
  Summary(
    /// Pages requested, including the ones that failed. robots.txt requests
    /// are not counted.
    fetched: Int,
    /// URLs not requested because robots.txt disallows them.
    skipped_by_robots: List(String),
    failures: List(#(String, Failure)),
  )
}

/// A crawler that starts from `start` and uses `fetcher` for every request.
///
/// Defaults: at most 50 pages, 3 links deep, only URLs on the same hosts as
/// the start URLs.
///
pub fn new(fetcher: Fetcher, start: List(String)) -> Crawler {
  let hosts =
    list.filter_map(start, fn(url) {
      uri.parse(url) |> result.try(fn(url) { option.to_result(url.host, Nil) })
    })
  Crawler(
    fetcher:,
    start:,
    limit: 50,
    max_depth: 3,
    scope: fn(url) {
      case uri.parse(url) {
        Ok(uri.Uri(host: Some(host), ..)) -> list.contains(hosts, host)
        _ -> False
      }
    },
    robots_token: product_token(fetch.user_agent(fetcher)),
  )
}

/// The most pages to request.
///
pub fn with_limit(crawler: Crawler, pages: Int) -> Crawler {
  Crawler(..crawler, limit: int.max(pages, 0))
}

/// The most links to follow from a start URL.
///
pub fn with_max_depth(crawler: Crawler, depth: Int) -> Crawler {
  Crawler(..crawler, max_depth: int.max(depth, 0))
}

/// Which URLs the crawl may follow. Start URLs are always fetched.
///
pub fn with_scope(crawler: Crawler, in_scope: fn(String) -> Bool) -> Crawler {
  Crawler(..crawler, scope: in_scope)
}

/// The name robots.txt groups are matched against. Defaults to your
/// User-Agent's first word without its version: `"my-research-bot"` for
/// `"my-research-bot/1.0 (+https://example.com/bot)"`.
///
pub fn with_robots_token(crawler: Crawler, token: String) -> Crawler {
  Crawler(..crawler, robots_token: token)
}

fn product_token(user_agent: String) -> String {
  let word = case string.split_once(string.trim(user_agent), " ") {
    Ok(#(word, _)) -> word
    Error(Nil) -> string.trim(user_agent)
  }
  case string.split_once(word, "/") {
    Ok(#(name, _version)) -> name
    Error(Nil) -> word
  }
}

/// Follow every link the page offers, breadth-first.
///
pub fn follow_all(page: Page) -> Next {
  Follow(list.map(page.links, fn(link) { #(link.url, 1.0) }))
}

/// Crawl, calling `visit` with your state and each page, in the order the
/// pages are fetched. Ends when `visit` returns `Stop`, the page limit is
/// reached, or no link is left to follow. Returns your final state and what
/// the crawl did.
///
/// A failure in `visit` (a model call that didn't come back, say) is yours to
/// handle: keep it in your state and return `Stop`, rather than following
/// nothing and letting the crawl run on as if the page were useless.
///
pub fn run(
  crawler: Crawler,
  from state: state,
  with visit: fn(state, Page) -> #(state, Next),
) -> #(state, Summary) {
  let queue =
    list.fold(crawler.start, frontier.new(), fn(queue, url) {
      frontier.push(queue, url, 0, 1.0)
    })
  let summary = Summary(fetched: 0, skipped_by_robots: [], failures: [])
  loop(crawler, Run(queue:, robots: dict.new(), summary:), state, visit)
}

type Run {
  Run(queue: Frontier, robots: Dict(String, Robots), summary: Summary)
}

fn loop(
  crawler: Crawler,
  run: Run,
  state: state,
  visit: fn(state, Page) -> #(state, Next),
) -> #(state, Summary) {
  case run.summary.fetched >= crawler.limit, frontier.pop(run.queue) {
    True, _ | _, Error(Nil) -> #(state, finish(run.summary))
    False, Ok(#(entry, queue)) -> {
      let run = Run(..run, queue:)
      case uri.parse(entry.url) {
        Error(Nil) -> {
          let failure = FetchFailed(fetch.InvalidUrl(entry.url))
          loop(crawler, fail(run, entry.url, failure, False), state, visit)
        }
        Ok(url) -> {
          let #(rules, run) = robots_for(crawler, run, url)
          case robots.allowed(rules, crawler.robots_token, path(url)) {
            False -> {
              let summary =
                Summary(..run.summary, skipped_by_robots: [
                  entry.url,
                  ..run.summary.skipped_by_robots
                ])
              loop(crawler, Run(..run, summary:), state, visit)
            }
            True -> {
              let fetcher = polite_fetcher(crawler, rules)
              case fetch_page(crawler, run, fetcher, entry) {
                Error(#(run, failure)) ->
                  loop(
                    crawler,
                    fail(run, entry.url, failure, True),
                    state,
                    visit,
                  )
                Ok(#(run, page)) -> {
                  let #(state, next) = visit(state, page)
                  case next {
                    Stop -> #(state, finish(run.summary))
                    Follow(links) -> {
                      let run = queue_links(crawler, run, entry.depth, links)
                      loop(crawler, run, state, visit)
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}

fn fail(run: Run, url: String, failure: Failure, requested: Bool) -> Run {
  let fetched = case requested {
    True -> run.summary.fetched + 1
    False -> run.summary.fetched
  }
  Run(
    ..run,
    summary: Summary(..run.summary, fetched:, failures: [
      #(url, failure),
      ..run.summary.failures
    ]),
  )
}

fn finish(summary: Summary) -> Summary {
  Summary(
    ..summary,
    skipped_by_robots: list.reverse(summary.skipped_by_robots),
    failures: list.reverse(summary.failures),
  )
}

/// The URL's path and query, as robots.txt rules are written.
///
fn path(url: Uri) -> String {
  let path = case url.path {
    "" -> "/"
    path -> path
  }
  case url.query {
    Some(query) -> path <> "?" <> query
    None -> path
  }
}

fn origin(url: Uri) -> String {
  uri.Uri(..url, path: "", query: None, fragment: None, userinfo: None)
  |> uri.to_string
}

/// The robots.txt rules for the URL's site, read once and kept.
///
fn robots_for(crawler: Crawler, run: Run, url: Uri) -> #(Robots, Run) {
  let site = origin(url)
  case dict.get(run.robots, site) {
    Ok(rules) -> #(rules, run)
    Error(Nil) -> {
      let rules = case fetch.get(crawler.fetcher, site <> "/robots.txt") {
        Ok(response) -> robots.from_response(response.status, response.body)
        Error(_) -> robots.disallow_all()
      }
      #(rules, Run(..run, robots: dict.insert(run.robots, site, rules)))
    }
  }
}

/// The crawler's fetcher, waiting at least as long as robots.txt asks.
///
fn polite_fetcher(crawler: Crawler, rules: Robots) -> Fetcher {
  case robots.crawl_delay(rules, crawler.robots_token) {
    Ok(seconds) -> {
      let wanted = float.round(seconds *. 1000.0)
      case wanted > fetch.delay(crawler.fetcher) {
        True -> fetch.with_delay(crawler.fetcher, wanted)
        False -> crawler.fetcher
      }
    }
    Error(Nil) -> crawler.fetcher
  }
}

fn fetch_page(
  crawler: Crawler,
  run: Run,
  fetcher: Fetcher,
  entry: frontier.Entry,
) -> Result(#(Run, Page), #(Run, Failure)) {
  case fetch.get(fetcher, entry.url) {
    Error(error) -> Error(#(run, FetchFailed(error)))
    Ok(response) -> {
      // A redirect may land on a page that is queued, or already visited.
      let run =
        Run(..run, queue: frontier.mark_visited(run.queue, response.url))
      let content_type =
        list.find(response.headers, fn(header) {
          string.lowercase(header.0) == "content-type"
        })
        |> result.map(fn(header) { header.1 })
        |> result.unwrap("")
      case response.status >= 200 && response.status < 300 {
        False -> Error(#(run, BadStatus(response.status)))
        True ->
          case string.contains(string.lowercase(content_type), "html") {
            False -> Error(#(run, NotHtml(content_type)))
            True ->
              case scream.parse(response.body) {
                Error(Nil) -> Error(#(run, NotHtml(content_type)))
                Ok(document) -> {
                  let summary =
                    Summary(..run.summary, fetched: run.summary.fetched + 1)
                  let links = case entry.depth < crawler.max_depth {
                    False -> []
                    True ->
                      page.links(document, response.url)
                      |> list.filter(fn(link) {
                        crawler.scope(link.url)
                        && !frontier.is_visited(run.queue, link.url)
                      })
                  }
                  let page =
                    Page(
                      url: response.url,
                      depth: entry.depth,
                      status: response.status,
                      document:,
                      links:,
                    )
                  Ok(#(Run(..run, summary:), page))
                }
              }
          }
      }
    }
  }
}

fn queue_links(
  crawler: Crawler,
  run: Run,
  depth: Int,
  links: List(#(String, Float)),
) -> Run {
  case depth < crawler.max_depth {
    False -> run
    True -> {
      let queue =
        list.fold(links, run.queue, fn(queue, link) {
          let #(url, priority) = link
          case crawler.scope(url) {
            True -> frontier.push(queue, url, depth + 1, priority)
            False -> queue
          }
        })
      Run(..run, queue:)
    }
  }
}
