//// Every question this example asks Jev, and the state it asks them about,
//// in one place: this is the part to read, audit and change.
////
//// Jev judges; `decide` turns the judgments into what the crawl does.

import focused_crawl/jev
import gleam/int
import gleam/json
import gleam/list
import gleam/string
import scream/page.{type Link}

/// The most links judged per page. The crawl offers every link it could
/// still follow; past the first 40 on a page, they are mostly footer.
pub const max_links = 40

/// The most characters of the page's text shown to Jev.
pub const excerpt_length = 1500

/// What Jev sees of a page: enough for a person to tell, at a glance, what
/// the page is.
pub type PageInfo {
  PageInfo(url: String, title: String, excerpt: String)
}

/// The name of the question about the link at `index`.
pub fn link_name(index: Int) -> String {
  "link_" <> int.to_string(index)
}

pub const page_on_topic = "page_on_topic"

pub const page_is_hub = "page_is_hub"

fn state(goal: String, info: PageInfo) -> json.Json {
  json.object([
    #("goal", json.string(goal)),
    #(
      "page",
      json.object([
        #("url", json.string(info.url)),
        #("title", json.string(info.title)),
        #("excerpt", json.string(string.slice(info.excerpt, 0, excerpt_length))),
      ]),
    ),
  ])
}

fn on_topic() -> jev.Question {
  jev.Noul(
    instructions: "Is `page` about `goal`?",
    yes: "The page's own text gives information that helps with the goal.",
    no: "The page's text is about another topic, or is only a menu, a sign-in form or an error message.",
  )
}

fn hub() -> jev.Question {
  jev.Noul(
    instructions: "Does `page` mostly list links to other pages?",
    yes: "Most of the page is a list or grid of links, like an index, a topic hub or search results.",
    no: "Most of the page is its own article, form or text.",
  )
}

/// One question per link, naming the link in the question itself rather
/// than pointing into a list in the state.
fn link(link: Link) -> jev.Question {
  let named = case link.text {
    "" -> "the link to " <> link.url
    text -> "the link \"" <> text <> "\" (" <> link.url <> ")"
  }
  jev.Noul(
    instructions: "Would someone looking for `goal` expect "
      <> named
      <> " on `page` to lead to a page about it?",
    yes: "The link's text or address names something the goal is about, such as a program, guide or requirement.",
    no: "The link goes to site navigation, a sign-in, legal, contact or social media page, or to another topic.",
  )
}

/// The request for a page in a focused crawl: is it on topic, is it a hub,
/// and is each of its first links worth following.
pub fn focused(goal: String, info: PageInfo, links: List(Link)) -> jev.Request {
  let link_questions =
    links
    |> list.take(max_links)
    |> list.index_map(fn(item, index) { #(link_name(index), link(item)) })
  jev.Request(state: state(goal, info), questions: [
    #(page_on_topic, on_topic()),
    #(page_is_hub, hub()),
    ..link_questions
  ])
}

/// The request for a page in a breadth-first crawl: only whether it is on
/// topic, so the two crawls are measured the same way.
pub fn measure_only(goal: String, info: PageInfo) -> jev.Request {
  jev.Request(state: state(goal, info), questions: [
    #(page_on_topic, on_topic()),
  ])
}
