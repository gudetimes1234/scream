//// Hacker News through Algolia's search API (hn.algolia.com), stories and
//// comments together, newest first.
////
//// Algolia stops paging after 1000 hits, so instead of page numbers each
//// request narrows the time window: newer than the cursor, older than the
//// oldest hit seen so far.

import collector/item.{type Item, Item}
import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/uri
import scream

const endpoint = "https://hn.algolia.com/api/v1/search_by_date"

pub const page_size = 100

/// One page of hits for `query` created after `after` and, if given, before
/// `before` (both Unix seconds).
pub fn search_url(query: String, after: Int, before: Option(Int)) -> String {
  let window = "created_at_i>" <> int.to_string(after)
  let window = case before {
    Some(before) -> window <> ",created_at_i<" <> int.to_string(before)
    None -> window
  }
  endpoint
  <> "?"
  <> uri.query_to_string([
    #("query", query),
    #("tags", "(story,comment)"),
    #("numericFilters", window),
    #("hitsPerPage", int.to_string(page_size)),
  ])
}

/// The items on one page of Algolia's JSON.
pub fn decode(body: String, fetched: Int) -> Result(List(Item), String) {
  let hit = {
    use id <- decode.field("objectID", decode.string)
    use created <- decode.field("created_at_i", decode.int)
    use tags <- decode.optional_field("_tags", [], decode.list(decode.string))
    use title <- decode.optional_field(
      "title",
      None,
      decode.optional(decode.string),
    )
    use story_text <- decode.optional_field(
      "story_text",
      None,
      decode.optional(decode.string),
    )
    use comment_text <- decode.optional_field(
      "comment_text",
      None,
      decode.optional(decode.string),
    )
    use story_id <- decode.optional_field(
      "story_id",
      None,
      decode.optional(decode.int),
    )
    use parent_id <- decode.optional_field(
      "parent_id",
      None,
      decode.optional(decode.int),
    )
    use points <- decode.optional_field(
      "points",
      None,
      decode.optional(decode.int),
    )
    let is_comment = list.contains(tags, "comment")
    decode.success(Item(
      id:,
      kind: case is_comment {
        True -> "comment"
        False -> "story"
      },
      story_id: option.map(story_id, int.to_string) |> option.unwrap(id),
      parent_id: case is_comment, parent_id {
        True, Some(parent) -> int.to_string(parent)
        _, _ -> ""
      },
      created:,
      title: case is_comment {
        True -> ""
        False -> option.unwrap(title, "")
      },
      text: html_text(case is_comment {
        True -> option.unwrap(comment_text, "")
        False -> option.unwrap(story_text, "")
      }),
      url: "https://news.ycombinator.com/item?id=" <> id,
      points:,
      fetched:,
    ))
  }
  json.parse(body, decode.at(["hits"], decode.list(hit)))
  |> result.map_error(fn(error) { "can't decode: " <> string.inspect(error) })
}

/// HN bodies are HTML fragments: paragraphs as <p>, entities escaped.
/// scream parses them and reads the text back out.
pub fn html_text(html: String) -> String {
  case html {
    "" -> ""
    _ ->
      case scream.parse(string.replace(html, "<p>", " <p>")) {
        Ok(document) ->
          scream.text(scream.root(document))
          |> string.split(" ")
          |> list.flat_map(string.split(_, "\n"))
          |> list.filter(fn(word) { word != "" })
          |> string.join(" ")
        Error(Nil) -> html
      }
  }
}
