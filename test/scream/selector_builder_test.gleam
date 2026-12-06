import gleam/list
import scream
import scream/selector.{
  type Selector, adjacent, and, any, attribute, attribute_contains,
  attribute_ends_with, attribute_includes, attribute_starts_with, child, class,
  descendant, element, first_child, has_attribute, id, last_child, not,
  nth_child, or, sibling, tag,
}

const page =
  "<div id=\"feed\">"
  <> "<article class=\"post featured\" data-id=\"1\"><h2>Teaming partner wanted</h2><p>We hold an <b>SDVOSB</b> cert.</p></article>"
  <> "<article class=\"post\" data-id=\"2\"><h2>Mentor-protege questions</h2><p>How did you find a <a href=\"https://example.com/mentors\" rel=\"external nofollow\">mentor</a>?</p></article>"
  <> "<article class=\"ad\" data-id=\"3\">Buy now</article>"
  <> "</div>"

fn root() -> scream.Element {
  let assert Ok(document) = scream.parse(page)
  scream.root(document)
}

/// Every selector here, built in code, next to the CSS a person would write.
fn cases() -> List(#(Selector, String)) {
  [
    #(element(tag("article")), "article"),
    #(element(any()), "*"),
    #(element(id("feed")), "#feed"),
    #(element(tag("article") |> and(class("post"))), "article.post"),
    #(element(class("post") |> and(class("featured"))), ".post.featured"),
    #(element(has_attribute("data-id")), "[data-id]"),
    #(element(attribute("data-id", "2")), "[data-id=\"2\"]"),
    #(element(attribute_includes("rel", "external")), "[rel~=\"external\"]"),
    #(element(attribute_starts_with("href", "https:")), "[href^=\"https:\"]"),
    #(element(attribute_ends_with("href", "/mentors")), "[href$=\"/mentors\"]"),
    #(element(attribute_contains("href", "example")), "[href*=\"example\"]"),
    #(element(tag("h2") |> and(first_child())), "h2:first-child"),
    #(element(tag("article") |> and(last_child())), "article:last-child"),
    #(
      element(tag("article") |> and(nth_child(2, 1))),
      "article:nth-child(2n+1)",
    ),
    #(element(tag("article") |> and(nth_child(0, 2))), "article:nth-child(2)"),
    #(
      element(tag("article") |> and(nth_child(-1, 2))),
      "article:nth-child(-1n+2)",
    ),
    #(
      element(tag("article") |> and(nth_child(2, -1))),
      "article:nth-child(2n-1)",
    ),
    #(element(tag("article") |> and(not(class("ad")))), "article:not(.ad)"),
    #(element(tag("div")) |> child(tag("article")), "div > article"),
    #(element(id("feed")) |> descendant(tag("b")), "#feed b"),
    #(element(tag("h2")) |> adjacent(tag("p")), "h2 + p"),
    #(element(class("featured")) |> sibling(class("ad")), ".featured ~ .ad"),
    #(
      element(tag("div"))
        |> child(tag("article") |> and(class("post")))
        |> descendant(tag("a")),
      "div > article.post a",
    ),
    #(or(element(tag("h2")), element(tag("b"))), "h2, b"),
    #(
      or(element(tag("h2")), element(tag("b"))) |> child(any()),
      "h2 > *, b > *",
    ),
  ]
}

pub fn to_string_test() {
  list.each(cases(), fn(pair) {
    let #(built, css) = pair
    assert selector.to_string(built) == css
  })
}

/// Printed and read back, a built selector is the same selector.
pub fn round_trip_test() {
  list.each(cases(), fn(pair) {
    let #(built, _) = pair
    assert scream.compile(selector.to_string(built)) == Ok(built)
  })
}

/// A built selector finds exactly what the same CSS finds.
pub fn same_elements_test() {
  list.each(cases(), fn(pair) {
    let #(built, css) = pair
    let assert Ok(from_css) = scream.select(root(), css)
    assert scream.select_with(root(), built) == from_css
  })
}

pub fn select_one_and_matches_test() {
  let link = element(tag("article")) |> descendant(tag("a"))
  let assert Ok(found) = scream.select_one_with(root(), link)
  assert scream.text(found) == "mentor"
  assert scream.matches_with(found, element(has_attribute("href")))
  assert !scream.matches_with(found, element(tag("b")))
}

pub fn case_test() {
  // Tag and attribute names match regardless of case, as in CSS.
  let assert Ok(found) =
    scream.select_one_with(
      root(),
      element(tag("ARTICLE") |> and(has_attribute("DATA-ID"))),
    )
  assert scream.attribute(found, "data-id") == Ok("1")
  assert selector.to_string(element(tag("ARTICLE"))) == "article"
}

pub fn two_tags_match_nothing_test() {
  let impossible = element(tag("h2") |> and(tag("p")))
  assert scream.select_with(root(), impossible) == []
  assert selector.to_string(impossible) == "h2:not(*)"
  assert scream.compile(selector.to_string(impossible)) == Ok(impossible)
  // The same tag twice is just that tag.
  assert element(tag("p") |> and(tag("p"))) == element(tag("p"))
}

pub fn empty_names_test() {
  assert scream.select_with(root(), element(tag(""))) == []
  assert scream.select_with(root(), element(class(""))) == []
  assert scream.select_with(root(), element(has_attribute(""))) == []
  assert selector.to_string(element(id(""))) == "[id=\"\"]"
}

/// Names and values CSS can't spell plainly are escaped, and read back.
pub fn escaping_test() {
  // `parse` keeps a prefixed tag's whole name (`parse_xml` keeps only the
  // part after the colon, so there it is just `creator`).
  let html = "<div><dc:creator>Ada</dc:creator></div>"
  let assert Ok(document) = scream.parse(html)
  let creator = element(tag("dc:creator"))
  assert selector.to_string(creator) == "dc\\:creator"
  assert scream.compile(selector.to_string(creator)) == Ok(creator)
  let assert Ok(found) = scream.select_one_with(scream.root(document), creator)
  assert scream.text(found) == "Ada"
  // The same name, escaped by hand in a CSS string.
  let assert Ok(found) =
    scream.select_one(scream.root(document), "dc\\:creator")
  assert scream.text(found) == "Ada"

  let odd = element(id("a b") |> and(attribute("title", "say \"hi\" \\ bye")))
  assert selector.to_string(odd) == "#a\\ b[title=\"say \\\"hi\\\" \\\\ bye\"]"
  assert scream.compile(selector.to_string(odd)) == Ok(odd)
}
