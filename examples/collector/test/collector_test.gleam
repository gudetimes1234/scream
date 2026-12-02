import collector/hn
import collector/store
import gleam/dict
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import gleeunit
import simplifile

pub fn main() -> Nil {
  gleeunit.main()
}

pub fn decode_test() {
  let assert Ok(body) = simplifile.read("test/fixtures/hn.json")
  let assert Ok([comment, story]) = hn.decode(body, 1)
  assert comment.kind == "comment"
  assert comment.story_id == "42"
  assert comment.parent_id == "42"
  assert comment.text == "Polite scrapers say who they are. Second 'para'"
  assert comment.points == None
  assert story.kind == "story"
  assert story.title == "Show HN: A web scraping library for Gleam"
  assert story.story_id == "42"
  assert story.points == Some(17)
  assert story.url == "https://news.ycombinator.com/item?id=42"
}

pub fn search_url_test() {
  let url = hn.search_url("web scraping", 100, Some(200))
  assert string.contains(
    url,
    "numericFilters=created_at_i%3E100%2Ccreated_at_i%3C200",
  )
  assert string.contains(url, "query=web%20scraping")
}

pub fn store_dedupes_test() {
  let dir = "build/test-store"
  let _ = simplifile.delete(dir)
  let assert Ok(body) = simplifile.read("test/fixtures/hn.json")
  let assert Ok(items) = hn.decode(body, 1)
  let assert Ok(#(2, seen)) = store.append(dir, items, set.new())
  let assert Ok(#(0, _)) = store.append(dir, items, seen)
  // A fresh run reads the ids back from disk and still skips them.
  let assert Ok(#(0, _)) = store.append(dir, items, store.seen(dir))
  let assert Ok(Nil) = store.set_cursor(dir, "q", 5)
  let assert Ok(5) = store.cursors(dir) |> dict.get("q")
}
