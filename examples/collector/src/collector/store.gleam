//// A tiny append-only store: items as JSON lines in `<dir>/<yyyy-mm>.jsonl`
//// (by the month they were created), each stored once, and a cursor per
//// query in `<dir>/state.json` so the next run starts where this one stopped.

import collector/item.{type Item}
import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/result
import gleam/set.{type Set}
import gleam/string
import gleam/time/calendar
import gleam/time/timestamp
import simplifile

/// The ids of every stored item.
pub fn seen(dir: String) -> Set(String) {
  simplifile.get_files(dir)
  |> result.unwrap([])
  |> list.filter(string.ends_with(_, ".jsonl"))
  |> list.flat_map(fn(path) {
    simplifile.read(path)
    |> result.unwrap("")
    |> string.split("\n")
    |> list.filter_map(fn(line) {
      json.parse(line, item.id_decoder()) |> result.replace_error(Nil)
    })
  })
  |> set.from_list
}

/// Write the items not stored yet. Returns how many were new, and `seen`
/// with them added.
pub fn append(
  dir: String,
  items: List(Item),
  seen: Set(String),
) -> Result(#(Int, Set(String)), simplifile.FileError) {
  let #(fresh, seen) =
    list.fold(items, #([], seen), fn(acc, found) {
      case set.contains(acc.1, found.id) {
        True -> acc
        False -> #([found, ..acc.0], set.insert(acc.1, found.id))
      }
    })
  use _ <- result.try(simplifile.create_directory_all(dir))
  let by_file =
    list.group(list.reverse(fresh), fn(found) {
      dir <> "/" <> month(found.created) <> ".jsonl"
    })
  use _ <- result.try(
    dict.to_list(by_file)
    |> list.try_each(fn(entry) {
      entry.1
      |> list.map(fn(found) { json.to_string(item.to_json(found)) <> "\n" })
      |> string.concat
      |> simplifile.append(to: entry.0, contents: _)
    }),
  )
  Ok(#(list.length(fresh), seen))
}

/// "2026-11" for a time in November 2026, UTC.
pub fn month(unix: Int) -> String {
  let #(date, _) =
    timestamp.from_unix_seconds(unix)
    |> timestamp.to_calendar(calendar.utc_offset)
  int.to_string(date.year)
  <> "-"
  <> string.pad_start(int.to_string(calendar.month_to_int(date.month)), 2, "0")
}

/// Cursors by query: the newest time (Unix seconds) read so far.
pub fn cursors(dir: String) -> Dict(String, Int) {
  simplifile.read(dir <> "/state.json")
  |> result.replace_error(Nil)
  |> result.try(fn(text) {
    json.parse(text, decode.dict(decode.string, decode.int))
    |> result.replace_error(Nil)
  })
  |> result.unwrap(dict.new())
}

pub fn set_cursor(
  dir: String,
  query: String,
  value: Int,
) -> Result(Nil, simplifile.FileError) {
  let text =
    cursors(dir)
    |> dict.insert(query, value)
    |> dict.to_list
    |> list.map(fn(entry) { #(entry.0, json.int(entry.1)) })
    |> json.object
    |> json.to_string
  use _ <- result.try(simplifile.create_directory_all(dir))
  simplifile.write(dir <> "/state.json", text <> "\n")
}
