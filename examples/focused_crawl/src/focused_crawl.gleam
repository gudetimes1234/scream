//// Crawl a site toward a goal, with Jev judging each page and each link and
//// code deciding what to follow:
////
////     export TYPESAFE_API_KEY=...
////     gleam run -- "<goal>" <start-url> [--limit 30] [--bfs]
////
//// `--bfs` follows every link breadth-first instead, and asks Jev only
//// whether each page is on topic, so the two crawls can be compared.
////
//// Results go to `out/focused/` or `out/bfs/`: the pages kept, as Markdown,
//// in `pages/`; every Jev request and response in `jev.jsonl`; and one line
//// per page judged in `pages.jsonl`.

import argv
import envoy
import focused_crawl/decide
import focused_crawl/jev
import focused_crawl/questions
import gleam/dict
import gleam/float
import gleam/int
import gleam/io
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import scream/crawl
import scream/fetch
import scream/markdown
import scream/page
import simplifile

const usage = "usage: gleam run -- \"<goal>\" <start-url> [--limit N] [--bfs]"

pub type Options {
  Options(goal: String, start: String, limit: Int, bfs: Bool)
}

pub fn main() -> Nil {
  case parse_args(argv.load().arguments, Options("", "", 30, False)) {
    Ok(Options(goal: "", ..)) | Ok(Options(start: "", ..)) | Error(Nil) ->
      io.println_error(usage)
    Ok(options) ->
      case api_key() {
        Ok(key) -> run(options, key)
        Error(Nil) ->
          io.println_error(
            "Set TYPESAFE_API_KEY, or put TYPESAFE_API_KEY=... in ~/.config/jev/env",
          )
      }
  }
}

pub fn parse_args(
  args: List(String),
  options: Options,
) -> Result(Options, Nil) {
  case args {
    [] -> Ok(options)
    ["--bfs", ..rest] -> parse_args(rest, Options(..options, bfs: True))
    ["--limit", n, ..rest] -> {
      use limit <- result.try(int.parse(n))
      parse_args(rest, Options(..options, limit:))
    }
    [arg, ..rest] ->
      case options.goal, options.start {
        "", _ -> parse_args(rest, Options(..options, goal: arg))
        _, "" -> parse_args(rest, Options(..options, start: arg))
        _, _ -> Error(Nil)
      }
  }
}

fn api_key() -> Result(String, Nil) {
  use <- result.lazy_or(envoy.get("TYPESAFE_API_KEY"))
  use home <- result.try(envoy.get("HOME"))
  use text <- result.try(
    simplifile.read(home <> "/.config/jev/env") |> result.replace_error(Nil),
  )
  key_from_env_file(text)
}

/// The key in a jev env file: a `TYPESAFE_API_KEY=...` line, or the key alone
/// on the file's only line.
pub fn key_from_env_file(text: String) -> Result(String, Nil) {
  let lines =
    text
    |> string.split("\n")
    |> list.map(string.trim)
    |> list.filter(fn(line) { line != "" && !string.starts_with(line, "#") })
  let assignment =
    list.find_map(lines, fn(line) {
      case line {
        "export TYPESAFE_API_KEY=" <> key | "TYPESAFE_API_KEY=" <> key ->
          Ok(key |> string.replace("\"", "") |> string.replace("'", ""))
        _ -> Error(Nil)
      }
    })
  case assignment, lines {
    Ok(key), _ -> Ok(key)
    Error(Nil), [key] ->
      case string.contains(key, "=") || string.contains(key, " ") {
        True -> Error(Nil)
        False -> Ok(key)
      }
    Error(Nil), _ -> Error(Nil)
  }
}

/// What the crawl has learned so far.
type Tally {
  Tally(judged: List(Judged), input_tokens: Int, error: Option(jev.JevError))
}

type Judged {
  Judged(url: String, depth: Int, on_topic: Float, kept: Bool, followed: Int)
}

fn fetcher() -> fetch.Fetcher {
  fetch.new(
    "scream-focused-crawl-example/1.0 (+https://tangled.org/gudetimes.tngl.sh/scream)",
  )
  |> fetch.with_delay(1500)
  |> fetch.with_retries(2)
}

fn run(options: Options, key: String) -> Nil {
  let mode = case options.bfs {
    True -> "bfs"
    False -> "focused"
  }
  let dir = "out/" <> mode
  let _ = simplifile.delete(dir)
  let assert Ok(Nil) = simplifile.create_directory_all(dir <> "/pages")
  io.println(
    mode
    <> " crawl of "
    <> options.start
    <> ", "
    <> int.to_string(options.limit)
    <> " pages",
  )
  let #(tally, summary) =
    crawl.new(fetcher(), [options.start])
    |> crawl.with_limit(options.limit)
    |> crawl.with_max_depth(4)
    |> crawl.run(from: Tally([], 0, None), with: fn(tally, page) {
      visit(options, key, dir, tally, page)
    })
  report(dir, tally, summary)
}

fn visit(
  options: Options,
  key: String,
  dir: String,
  tally: Tally,
  page: crawl.Page,
) -> #(Tally, crawl.Next) {
  let text = markdown.main_content(page.document) |> markdown.to_markdown
  let info =
    questions.PageInfo(
      url: page.url,
      title: page.metadata(page.document).title |> option.unwrap(""),
      excerpt: text,
    )
  let links =
    page.links
    |> list.filter(fn(link) { link.url != page.url })
    |> list.take(questions.max_links)
  let request = case options.bfs {
    True -> questions.measure_only(options.goal, info)
    False -> questions.focused(options.goal, info, links)
  }
  let answers =
    jev.ask(key, request, page.url, dir <> "/jev.jsonl")
    |> result.try(fn(answers) {
      judgment(answers, links, options.bfs)
      |> result.map(fn(judgment) { #(answers, judgment) })
      |> result.replace_error(jev.BadResponse(
        "missing answers for " <> page.url,
      ))
    })
  case answers {
    Error(error) -> #(Tally(..tally, error: Some(error)), crawl.Stop)
    Ok(#(answers, judgment)) -> {
      let #(keep, next, followed) = case options.bfs {
        True -> {
          let next = crawl.follow_all(page)
          #(judgment.on_topic >=. decide.yes, next, list.length(page.links))
        }
        False -> {
          let decision = decide.decide(judgment)
          #(
            decision.keep,
            crawl.Follow(decision.follow),
            list.length(decision.follow),
          )
        }
      }
      let index = list.length(tally.judged)
      case keep {
        True -> save(dir, index, page.url, judgment.on_topic, text)
        False -> Nil
      }
      io.println(
        format(judgment.on_topic)
        <> case keep {
          True -> " keep "
          False -> " skip "
        }
        <> "d"
        <> int.to_string(page.depth)
        <> " "
        <> page.url
        <> " (+"
        <> int.to_string(followed)
        <> ")",
      )
      let judged =
        Judged(
          url: page.url,
          depth: page.depth,
          on_topic: judgment.on_topic,
          kept: keep,
          followed:,
        )
      #(
        Tally(
          ..tally,
          judged: [judged, ..tally.judged],
          input_tokens: tally.input_tokens + answers.input_tokens,
        ),
        next,
      )
    }
  }
}

/// The answers as a `Judgment`, or an error if any question went unanswered.
fn judgment(
  answers: jev.Answers,
  links: List(page.Link),
  bfs: Bool,
) -> Result(decide.Judgment, Nil) {
  let get = fn(name) { dict.get(answers.nouls, name) }
  use on_topic <- result.try(get(questions.page_on_topic))
  case bfs {
    True -> Ok(decide.Judgment(on_topic:, hub: 0.0, links: []))
    False -> {
      use hub <- result.try(get(questions.page_is_hub))
      use links <- result.map(
        list.index_map(links, fn(link, index) {
          get(questions.link_name(index))
          |> result.map(fn(p) { #(link.url, p) })
        })
        |> result.all,
      )
      decide.Judgment(on_topic:, hub:, links:)
    }
  }
}

fn save(dir: String, index: Int, url: String, on_topic: Float, text: String) {
  let name =
    dir <> "/pages/" <> string.pad_start(int.to_string(index), 3, "0") <> ".md"
  let header = "<!-- " <> url <> " on_topic=" <> format(on_topic) <> " -->\n\n"
  let _ = simplifile.write(name, header <> text <> "\n")
  Nil
}

fn format(p: Float) -> String {
  float.to_string(float.to_precision(p, 2))
}

fn report(dir: String, tally: Tally, summary: crawl.Summary) -> Nil {
  let judged = list.reverse(tally.judged)
  let kept = list.count(judged, fn(page) { page.kept })
  let total = list.length(judged)
  let cost =
    int.to_float(tally.input_tokens)
    *. jev.dollars_per_million_tokens
    /. 1_000_000.0
  let lines =
    list.map(judged, fn(page) {
      json.object([
        #("url", json.string(page.url)),
        #("depth", json.int(page.depth)),
        #("on_topic", json.float(page.on_topic)),
        #("kept", json.bool(page.kept)),
        #("followed", json.int(page.followed)),
      ])
      |> json.to_string
    })
  let _ =
    simplifile.write(dir <> "/pages.jsonl", string.join(lines, "\n") <> "\n")
  io.println("")
  io.println(
    "judged "
    <> int.to_string(total)
    <> " pages, kept "
    <> int.to_string(kept)
    <> " on topic ("
    <> int.to_string(percent(kept, total))
    <> "%)",
  )
  io.println(
    "jev: "
    <> int.to_string(tally.input_tokens)
    <> " input tokens, $"
    <> float.to_string(float.to_precision(cost, 4)),
  )
  io.println(
    "crawl: "
    <> int.to_string(summary.fetched)
    <> " requested, "
    <> int.to_string(list.length(summary.failures))
    <> " failed, "
    <> int.to_string(list.length(summary.skipped_by_robots))
    <> " disallowed by robots.txt",
  )
  list.each(summary.failures, fn(failure) {
    io.println("  failed: " <> failure.0 <> " " <> string.inspect(failure.1))
  })
  case tally.error {
    Some(error) -> io.println_error("stopped: " <> string.inspect(error))
    None -> Nil
  }
}

fn percent(part: Int, whole: Int) -> Int {
  case whole {
    0 -> 0
    _ -> part * 100 / whole
  }
}
