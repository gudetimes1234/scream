import gleam/list
import scream

const page =
  "<div id=\"feed\">"
  <> "<article class=\"post featured\" data-id=\"1\"><h2>Teaming partner wanted</h2><p>We hold an <b>SDVOSB</b> cert.</p></article>"
  <> "<article class=\"post\" data-id=\"2\"><h2>Mentor-protege questions</h2><p>How did you find a mentor?</p></article>"
  <> "<article class=\"ad\">Buy now</article>"
  <> "</div>"

fn root() -> scream.Element {
  let assert Ok(document) = scream.parse(page)
  scream.root(document)
}

/// The `data-id` (or tag, if it has none) of every match, in order.
fn ids(css: String) -> List(String) {
  let assert Ok(found) = scream.select(root(), css)
  list.map(found, fn(element) {
    case scream.attribute(element, "data-id") {
      Ok(id) -> id
      Error(Nil) -> scream.tag(element)
    }
  })
}

pub fn type_test() {
  assert ids("article") == ["1", "2", "article"]
  assert ids("DIV") == ["div"]
  // head, body, div and the 8 elements inside it; never the root itself.
  assert ids("*") |> list.length == 11
}

pub fn class_and_id_test() {
  assert ids("article.post") == ["1", "2"]
  assert ids(".post.featured") == ["1"]
  assert ids("#feed") == ["div"]
  assert ids("#nope") == []
}

pub fn attribute_test() {
  assert ids("[data-id]") == ["1", "2"]
  assert ids("[data-id=2]") == ["2"]
  assert ids("[data-id=\"2\"]") == ["2"]
  assert ids("[ class ~= 'featured' ]") == ["1"]
  assert ids("[class^=po]") == ["1", "2"]
  assert ids("[class$=red]") == ["1"]
  assert ids("[class*=st]") == ["1", "2"]
  assert ids("[class=post]") == ["2"]
}

pub fn combinator_test() {
  assert ids("#feed > article h2") == ["h2", "h2"]
  assert ids("div > h2") == []
  assert ids("h2 + p") == ["p", "p"]
  assert ids("article ~ article") == ["2", "article"]
  assert ids("article + .ad") == ["article"]
}

pub fn pseudo_test() {
  assert ids("article:first-child") == ["1"]
  assert ids("article:last-child") == ["article"]
  assert ids("article:nth-child(2)") == ["2"]
  assert ids("article:nth-child(odd)") == ["1", "article"]
  assert ids("article:nth-child(even)") == ["2"]
  assert ids("article:nth-child(-n+2)") == ["1", "2"]
  assert ids("article:nth-child(2n + 1)") == ["1", "article"]
  assert ids("article:not(.ad)") == ["1", "2"]
}

pub fn group_keeps_document_order_test() {
  assert ids("b, h2") == ["h2", "b", "h2"]
  assert ids("article, .post") == ["1", "2", "article"]
}

pub fn select_excludes_self_but_sees_ancestors_test() {
  let assert Ok(first) = scream.select_one(root(), "article")
  assert scream.select(first, "article") == Ok([])
  let assert Ok(headings) = scream.select(first, "div h2")
  assert list.map(headings, scream.text) == ["Teaming partner wanted"]
}

pub fn select_one_test() {
  let assert Ok(heading) = scream.select_one(root(), "h2")
  assert scream.text(heading) == "Teaming partner wanted"
  assert scream.select_one(root(), "table") == Error(scream.NoMatch)
}

pub fn matches_test() {
  let assert Ok(first) = scream.select_one(root(), "article")
  assert scream.matches(first, ".post") == Ok(True)
  assert scream.matches(first, ".ad") == Ok(False)
}

pub fn invalid_selector_test() {
  let invalid = [
    "", "article >", "[data-id", "[=x]", ":hover", "a,,b", "#", ".", "a b)",
    ":nth-child(x)", ":not(a b)", "[a='x]",
  ]
  list.each(invalid, fn(css) {
    let assert Error(scream.InvalidSelector(selector:, ..)) =
      scream.select(root(), css)
    assert selector == css
  })
}
