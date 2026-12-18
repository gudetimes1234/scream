//// Read a site's robots.txt and ask whether a path may be fetched, following
//// RFC 9309.
////
//// ```gleam
//// import scream/fetch
//// import scream/robots
////
//// let assert Ok(response) = fetch.get(fetcher, "https://example.com/robots.txt")
//// let rules = robots.from_response(response.status, response.body)
//// robots.allowed(rules, "my-research-bot", "/private/report?id=4")
//// // -> False
//// ```
////
//// The user agent you pass is your crawler's product token, the first word of
//// its User-Agent header without the version, such as `"my-research-bot"`.
//// Groups name it case-insensitively; when none does, the `*` group applies.
////

import gleam/bit_array
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

/// The rules from one robots.txt.
///
pub opaque type Robots {
  Robots(groups: List(Group), sitemaps: List(String))
  AllowAll
  DisallowAll
}

type Group {
  Group(agents: List(String), rules: List(Rule), crawl_delay: Option(Float))
}

type Rule {
  Rule(allow: Bool, pattern: String)
}

/// Rules that allow every path: what a missing robots.txt means.
///
pub fn allow_all() -> Robots {
  AllowAll
}

/// Rules that allow no path: what an unreachable robots.txt means.
///
pub fn disallow_all() -> Robots {
  DisallowAll
}

/// The rules a robots.txt response sets, by its status, as RFC 9309 says: a
/// 2xx body is parsed, a 4xx (no robots.txt) allows everything, and anything
/// else (a server error) allows nothing until it can be read.
///
pub fn from_response(status: Int, body: String) -> Robots {
  case status {
    _ if status >= 200 && status < 300 -> parse(body)
    _ if status >= 400 && status < 500 -> AllowAll
    _ -> DisallowAll
  }
}

/// Parse the text of a robots.txt. Lines that aren't understood are skipped.
///
pub fn parse(text: String) -> Robots {
  let #(groups, current, sitemaps) =
    text
    |> string.split("\n")
    |> list.filter_map(parse_line)
    |> list.fold(#([], None, []), fn(acc, line) {
      let #(groups, current, sitemaps) = acc
      case line, current {
        #("user-agent", agent), Some(Group(agents:, rules: [], ..) as group) -> #(
          groups,
          Some(Group(..group, agents: [string.lowercase(agent), ..agents])),
          sitemaps,
        )
        #("user-agent", agent), _ -> #(
          close(groups, current),
          Some(Group([string.lowercase(agent)], [], None)),
          sitemaps,
        )
        #("allow", pattern), Some(group) -> #(
          groups,
          Some(add_rule(group, True, pattern)),
          sitemaps,
        )
        #("disallow", pattern), Some(group) -> #(
          groups,
          Some(add_rule(group, False, pattern)),
          sitemaps,
        )
        #("crawl-delay", seconds), Some(group) -> #(
          groups,
          Some(Group(..group, crawl_delay: parse_seconds(seconds))),
          sitemaps,
        )
        #("sitemap", url), _ -> #(groups, current, [url, ..sitemaps])
        _, _ -> acc
      }
    })
  Robots(
    groups: close(groups, current) |> list.reverse,
    sitemaps: list.reverse(sitemaps),
  )
}

fn close(groups: List(Group), current: Option(Group)) -> List(Group) {
  case current {
    Some(group) -> [Group(..group, rules: list.reverse(group.rules)), ..groups]
    None -> groups
  }
}

/// An empty `Disallow` disallows nothing, so it adds no rule.
///
fn add_rule(group: Group, allow: Bool, pattern: String) -> Group {
  case pattern {
    "" -> group
    _ -> Group(..group, rules: [Rule(allow:, pattern:), ..group.rules])
  }
}

/// A line as its lowercased field name and its value, without comments.
///
fn parse_line(line: String) -> Result(#(String, String), Nil) {
  let line = case string.split_once(line, "#") {
    Ok(#(before, _comment)) -> before
    Error(Nil) -> line
  }
  use #(field, value) <- result.map(string.split_once(line, ":"))
  #(string.lowercase(string.trim(field)), string.trim(value))
}

fn parse_seconds(text: String) -> Option(Float) {
  case float.parse(text), int.parse(text) {
    Ok(seconds), _ if seconds >=. 0.0 -> Some(seconds)
    _, Ok(seconds) if seconds >= 0 -> Some(int.to_float(seconds))
    _, _ -> None
  }
}

/// Whether `user_agent` may fetch `path`: the URL's path and query, such as
/// `"/search?q=gleam"`. `/robots.txt` itself is always allowed.
///
/// Of the rules that match, the longest pattern wins, and `Allow` wins a tie.
/// `*` in a pattern matches any run of characters and a final `$` anchors it
/// to the end of the path.
///
pub fn allowed(robots: Robots, user_agent: String, path: String) -> Bool {
  case robots, path {
    _, "/robots.txt" -> True
    AllowAll, _ -> True
    DisallowAll, _ -> False
    Robots(..), _ ->
      rules_for(robots, user_agent)
      |> list.filter(fn(rule) { pattern_matches(rule.pattern, path) })
      |> list.fold(None, fn(best: Option(Rule), rule: Rule) {
        case best {
          None -> Some(rule)
          Some(current) -> {
            let length = pattern_length(rule.pattern)
            let best_length = pattern_length(current.pattern)
            case length > best_length || length == best_length && rule.allow {
              True -> Some(rule)
              False -> best
            }
          }
        }
      })
      |> option.map(fn(rule) { rule.allow })
      |> option.unwrap(True)
  }
}

/// A pattern's length in bytes, which is how RFC 9309 compares matches.
///
fn pattern_length(pattern: String) -> Int {
  bit_array.byte_size(bit_array.from_string(pattern))
}

/// Seconds to wait between requests, if the group for `user_agent` sets a
/// `Crawl-delay`. Not part of RFC 9309, but many sites use it.
///
pub fn crawl_delay(robots: Robots, user_agent: String) -> Result(Float, Nil) {
  groups_for(robots, user_agent)
  |> list.find_map(fn(group) { option.to_result(group.crawl_delay, Nil) })
}

/// The sitemap URLs the robots.txt lists, in order.
///
pub fn sitemaps(robots: Robots) -> List(String) {
  case robots {
    Robots(sitemaps:, ..) -> sitemaps
    AllowAll | DisallowAll -> []
  }
}

/// The groups that apply to `user_agent`: every group that names it, or else
/// every `*` group.
///
fn groups_for(robots: Robots, user_agent: String) -> List(Group) {
  case robots {
    AllowAll | DisallowAll -> []
    Robots(groups:, ..) -> {
      let agent = string.lowercase(user_agent)
      case
        list.filter(groups, fn(group) { list.contains(group.agents, agent) })
      {
        [] ->
          list.filter(groups, fn(group) { list.contains(group.agents, "*") })
        named -> named
      }
    }
  }
}

fn rules_for(robots: Robots, user_agent: String) -> List(Rule) {
  groups_for(robots, user_agent) |> list.flat_map(fn(group) { group.rules })
}

/// Whether a robots.txt path pattern matches the start of `path`.
///
fn pattern_matches(pattern: String, path: String) -> Bool {
  let #(pattern, anchored) = case string.ends_with(pattern, "$") {
    True -> #(string.drop_end(pattern, 1), True)
    False -> #(pattern, False)
  }
  case string.split(pattern, "*") {
    [] -> True
    [first, ..rest] ->
      case string.starts_with(path, first) {
        False -> False
        True -> {
          let remaining = string.drop_start(path, string.length(first))
          case rest, anchored {
            [], True -> remaining == ""
            [], False -> True
            _, False -> find_in_order(remaining, rest) |> result.is_ok
            _, True -> {
              let assert Ok(last) = list.last(rest)
              let middle = list.take(rest, list.length(rest) - 1)
              string.ends_with(remaining, last)
              && {
                remaining
                |> string.drop_end(string.length(last))
                |> find_in_order(middle)
                |> result.is_ok
              }
            }
          }
        }
      }
  }
}

/// Find each part in `text` in order, each after the one before; what is left
/// after the last.
///
fn find_in_order(text: String, parts: List(String)) -> Result(String, Nil) {
  case parts {
    [] -> Ok(text)
    ["", ..rest] -> find_in_order(text, rest)
    [part, ..rest] -> {
      use #(_, after) <- result.try(string.split_once(text, part))
      find_in_order(after, rest)
    }
  }
}
