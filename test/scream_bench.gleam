//// Benchmark for parse, select and text. Run with:
////
////   prlimit --core=1:1 -- gleam run -m scream_bench
////
//// All inputs are generated, so it needs no network and no fixture files.
//// Each sample runs in a freshly spawned process (see `time_samples` in
//// `scream_test_ffi.erl`). The functions here don't end in `_test`, so
//// `gleam test` doesn't run them.

import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/result
import gleam/string
import htmgrrrl
import scream.{type Element}

/// Samples per case for the 1,000-row page and the nested page, and for the
/// 10,000-row page. One extra warm-up sample is run and dropped.
const samples_small = 30

const samples_large = 8

/// The same heap presizing `scream.parse` applies, so the sax-only rows
/// measure the tokenizer under identical conditions.
@external(erlang, "scream_ffi", "with_heap_for")
fn with_heap_for(input: String, f: fn() -> a) -> a

@external(erlang, "scream_test_ffi", "time_samples")
fn time_samples(f: fn() -> a, count: Int) -> List(Int)

@external(erlang, "scream_test_ffi", "time_prepared")
fn time_prepared(
  prepare: fn() -> input,
  run: fn(input) -> a,
  count: Int,
) -> List(Int)

/// A term's size in words, with sharing and flat (as copied to another
/// process).
@external(erlang, "scream_test_ffi", "term_words")
fn term_words(term: a) -> #(Int, Int)

type Row {
  Row(name: String, input: String, matches: String, samples: List(Int))
}

pub fn main() {
  let table_1k = table_page(1000)
  let table_10k = table_page(10_000)
  let nested = nested_page(200, 50)

  let rows =
    list.flatten([
      table_cases("1k rows", table_1k, 1000, samples_small),
      table_cases("10k rows", table_10k, 10_000, samples_large),
      nested_cases(nested),
    ])

  print_table(rows)
  io.println("")
  builder_share("1k rows", rows)
  builder_share("10k rows", rows)
  io.println("")
  document_size("1k rows", table_1k)
  document_size("10k rows", table_10k)
  document_size("nested 200x50", nested)
}

// INPUTS

fn table_page(count: Int) -> String {
  let early = 3
  let late = count - 3
  let body =
    numbers(1, count)
    |> list.map(fn(n) { table_row(n, n == early, n == late) })
    |> string.concat
  "<!DOCTYPE html><html><head><title>Items</title></head><body>"
  <> "<table class=\"items\"><tbody>"
  <> body
  <> "</tbody></table></body></html>"
}

fn early_id() -> String {
  "early-mark"
}

fn late_id() -> String {
  "late-mark"
}

fn table_row(n: Int, early: Bool, late: Bool) -> String {
  let parity = case n % 2 {
    1 -> "odd"
    _ -> "even"
  }
  let id = int.to_string(n)
  let note = case early, late {
    True, _ -> "some <span id=\"" <> early_id() <> "\">text</span>"
    _, True -> "some <span id=\"" <> late_id() <> "\">text</span>"
    _, _ -> "some text"
  }
  "<tr class=\"row "
  <> parity
  <> "\" data-id=\""
  <> id
  <> "\"><td class=\"cell name\"><a class=\"link\" href=\"/item/"
  <> id
  <> "\">Item "
  <> id
  <> "</a></td><td class=\"cell price\">"
  <> id
  <> ".00</td><td class=\"cell note\">"
  <> note
  <> "</td></tr>"
}

fn nested_page(chains: Int, depth: Int) -> String {
  let chain =
    string.repeat("<div>", depth)
    <> "<span class=\"leaf\">x</span>"
    <> string.repeat("</div>", depth)
  "<html><body>" <> string.repeat(chain, chains) <> "</body></html>"
}

// CASES

/// Time `f` with `count` samples (after one dropped warm-up run) and note
/// progress on stderr, so the table on stdout stays clean.
fn measure(
  name: String,
  input: String,
  matches: String,
  count: Int,
  f: fn() -> a,
) -> Row {
  io.println_error("  running " <> name <> " [" <> input <> "]")
  let samples = time_samples(f, count + 1) |> list.drop(1)
  Row(name, input, matches, samples)
}

fn count_matches(root: Element, css: String) -> String {
  case scream.select(root, css) {
    Ok(found) -> int.to_string(list.length(found))
    Error(_) -> "ERROR"
  }
}

fn table_cases(label: String, html: String, _n: Int, count: Int) -> List(Row) {
  let assert Ok(document) = scream.parse(html)
  let root = scream.root(document)
  let selectors = [
    "td",
    ".price",
    "#" <> late_id(),
    "table tr td a",
    "tr:nth-child(2n+1)",
    "td + td",
    "a[href^=\"/item/1\"]",
  ]
  let assert Ok(trs) = scream.select(root, "tr")
  let small_matches =
    list.count(trs, fn(row) { result.is_ok(scream.select_one(row, ".price")) })
  // Copying a process closure does not preserve sharing, so a list of 10,000
  // rows that all point at one document would copy the document 10,000
  // times. The rows are rebuilt inside each sample's process instead (the
  // `select "tr"` runs before the timer starts).
  let rows_in_process = fn() {
    let assert Ok(rows) = scream.select(root, "tr")
    rows
  }

  list.flatten([
    [
      measure("parse", label, "-", count, fn() { scream.parse(html) }),
      measure("sax only (htmgrrrl)", label, "-", count, fn() {
        use <- with_heap_for(html)
        htmgrrrl.sax(html, 0, fn(n, _line, _event) { n + 1 })
      }),
    ],
    list.map(selectors, fn(css) {
      measure("select " <> css, label, count_matches(root, css), count, fn() {
        scream.select(root, css)
      })
    }),
    list.map([early_id(), late_id()], fn(id) {
      measure(
        "select_one #" <> id,
        label,
        found_one(root, "#" <> id),
        count,
        fn() { scream.select_one(root, "#" <> id) },
      )
    }),
    [
      measure(
        "text(root)",
        label,
        int.to_string(string.length(scream.text(root))) <> " chars",
        count,
        fn() { scream.text(root) },
      ),
      {
        io.println_error(
          "  running select_one_with(row, compiled .price) per row",
        )
        let assert Ok(price) = scream.compile(".price")
        Row(
          "select_one_with(row, compiled .price) per row",
          label,
          int.to_string(small_matches),
          time_prepared(
            rows_in_process,
            fn(rows) {
              list.map(rows, fn(row) { scream.select_one_with(row, price) })
            },
            count + 1,
          )
            |> list.drop(1),
        )
      },
      {
        io.println_error("  running select_one(row, .price) per row")
        Row(
          "select_one(row, .price) per row",
          label,
          int.to_string(small_matches),
          time_prepared(
            rows_in_process,
            fn(rows) {
              list.map(rows, fn(row) { scream.select_one(row, ".price") })
            },
            count + 1,
          )
            |> list.drop(1),
        )
      },
    ],
  ])
}

fn nested_cases(html: String) -> List(Row) {
  let label = "nested 200x50"
  let assert Ok(document) = scream.parse(html)
  let root = scream.root(document)
  let count = samples_small
  let select_row = fn(css) {
    measure("select " <> css, label, count_matches(root, css), count, fn() {
      scream.select(root, css)
    })
  }
  [
    measure("parse", label, "-", count, fn() { scream.parse(html) }),
    select_row("div div div span.leaf"),
    select_row("div > span"),
  ]
}

fn found_one(root: Element, css: String) -> String {
  case scream.select_one(root, css) {
    Ok(element) -> "1 <" <> scream.tag(element) <> ">"
    Error(_) -> "none"
  }
}

// REPORTING

fn print_table(rows: List(Row)) -> Nil {
  let header = ["case", "input", "matches", "median ms", "min ms"]
  let body =
    list.map(rows, fn(row) {
      [
        row.name,
        row.input,
        row.matches,
        ms(median(row.samples)),
        ms(int.to_float(minimum(row.samples))),
      ]
    })
  let all = [header, ..body]
  let widths =
    numbers(0, 4)
    |> list.map(fn(i) {
      list.fold(all, 0, fn(acc, line) {
        int.max(acc, string.length(nth(line, i)))
      })
    })
  let render = fn(line: List(String)) {
    list.index_map(line, fn(cell, i) {
      let width = nth(widths, i)
      case i {
        3 | 4 -> string.pad_start(cell, width, " ")
        _ -> string.pad_end(cell, width, " ")
      }
    })
    |> string.join("  ")
  }
  io.println(render(header))
  io.println(string.repeat("-", string.length(render(header))))
  list.each(body, fn(line) { io.println(render(line)) })
}

fn builder_share(label: String, rows: List(Row)) -> Nil {
  let find = fn(name) {
    list.find(rows, fn(row) { row.input == label && row.name == name })
  }
  let assert Ok(parse) = find("parse")
  let assert Ok(sax) = find("sax only (htmgrrrl)")
  let share = fn(parse_us: Float, sax_us: Float) {
    let diff = parse_us -. sax_us
    ms(diff) <> " ms (" <> tenths(diff /. parse_us *. 100.0) <> "%)"
  }
  io.println(
    "builder share, "
    <> label
    <> ": scream's own work = parse - sax: median "
    <> share(median(parse.samples), median(sax.samples))
    <> ", min "
    <> share(
      int.to_float(minimum(parse.samples)),
      int.to_float(minimum(sax.samples)),
    ),
  )
}

/// The parsed document's size: how much memory it holds in this process, and
/// how much a copy sent to another process would take.
fn document_size(label: String, html: String) -> Nil {
  let assert Ok(document) = scream.parse(html)
  let #(shared, flat) = term_words(document)
  io.println(
    "document size, "
    <> label
    <> ": "
    <> int.to_string(shared)
    <> " words with sharing, "
    <> int.to_string(flat)
    <> " flat (copied to another process)",
  )
}

fn ms(microseconds: Float) -> String {
  let us = float.round(microseconds)
  let abs = int.absolute_value(us)
  sign(us)
  <> int.to_string(abs / 1000)
  <> "."
  <> string.pad_start(int.to_string(abs % 1000), 3, "0")
}

fn tenths(value: Float) -> String {
  let t = float.round(value *. 10.0)
  let abs = int.absolute_value(t)
  sign(t) <> int.to_string(abs / 10) <> "." <> int.to_string(abs % 10)
}

/// `/` and `%` keep the sign on both parts of a negative number, which
/// would print -1.5 as "-1.-500", so the sign is printed once, up front.
fn sign(value: Int) -> String {
  case value < 0 {
    True -> "-"
    False -> ""
  }
}

fn numbers(from: Int, to: Int) -> List(Int) {
  int.range(from, to + 1, [], fn(acc, i) { [i, ..acc] }) |> list.reverse
}

fn minimum(samples: List(Int)) -> Int {
  list.fold(samples, 999_999_999_999, int.min)
}

fn median(samples: List(Int)) -> Float {
  let sorted = list.sort(samples, int.compare)
  let n = list.length(sorted)
  let at = fn(i) {
    let assert Ok(v) = list.drop(sorted, i) |> list.first
    v
  }
  case n % 2 {
    1 -> int.to_float(at(n / 2))
    _ -> int.to_float(at(n / 2 - 1) + at(n / 2)) /. 2.0
  }
}

fn nth(items: List(a), index: Int) -> a {
  let assert Ok(item) = list.drop(items, index) |> list.first
  item
}
