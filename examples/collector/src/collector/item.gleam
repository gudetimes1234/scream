//// One Hacker News story or comment, in the shape the store keeps.

import gleam/dynamic/decode
import gleam/json
import gleam/option.{type Option}

pub type Item {
  Item(
    /// HN's objectID.
    id: String,
    /// "story" or "comment".
    kind: String,
    /// The story a comment belongs to (a story's own id for a story).
    story_id: String,
    /// The story or comment a comment answers; "" for a story.
    parent_id: String,
    /// Unix seconds.
    created: Int,
    /// A story's title; "" for a comment.
    title: String,
    /// Plain text, turned from HN's HTML with scream.
    text: String,
    url: String,
    points: Option(Int),
    /// Unix seconds.
    fetched: Int,
  )
}

pub fn to_json(item: Item) -> json.Json {
  json.object([
    #("id", json.string(item.id)),
    #("kind", json.string(item.kind)),
    #("story_id", json.string(item.story_id)),
    #("parent_id", json.string(item.parent_id)),
    #("created", json.int(item.created)),
    #("title", json.string(item.title)),
    #("text", json.string(item.text)),
    #("url", json.string(item.url)),
    #("points", json.nullable(item.points, json.int)),
    #("fetched", json.int(item.fetched)),
  ])
}

/// Only the id is needed to read the store back: it's what dedupes.
pub fn id_decoder() -> decode.Decoder(String) {
  decode.at(["id"], decode.string)
}
