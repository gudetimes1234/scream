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

// --- Names match regardless of case; class words match exactly --------------

const feed =
  "<Feed><Item pubDate=\"d1\" ID=\"one\"><Link isPermaLink=\"true\">x</Link></Item><item PUBDATE=\"d2\"/></Feed>"

fn feed_root() -> scream.Element {
  let assert Ok(document) = scream.parse_xml(feed)
  scream.root(document)
}

fn count(from: scream.Element, css: String) -> Int {
  let assert Ok(found) = scream.select(from, css)
  list.length(found)
}

pub fn xml_names_match_in_any_case_test() {
  let feed = feed_root()
  // Written `Item`, `Link`, `pubDate`, `isPermaLink`.
  assert count(feed, "item") == 2
  assert count(feed, "ITEM") == 2
  assert count(feed, "Item") == 2
  assert count(feed, "link") == 1
  assert count(feed, "LINK") == 1
  assert count(feed, "Link") == 1
  assert count(feed, "[pubdate]") == 2
  assert count(feed, "[PUBDATE]") == 2
  assert count(feed, "[pubDate]") == 2
  assert count(feed, "[pubDate=d1]") == 1
  assert count(feed, "[ispermalink]") == 1
  assert count(feed, "[isPermaLink=true]") == 1
  assert count(feed, "item:not(ITEM)") == 0
  assert count(feed, "#one") == 1
  assert count(feed, "Item > LINK") == 1
}

pub fn original_spelling_is_kept_test() {
  let feed = feed_root()
  let assert Ok([item, _]) = scream.select(feed, "item")
  assert scream.tag(item) == "Item"
  assert scream.attributes(item) == [#("pubDate", "d1"), #("ID", "one")]
  assert scream.attribute(item, "pubdate") == Ok("d1")
  assert scream.attribute(item, "PUBDATE") == Ok("d1")
  assert scream.attribute(item, "pubDate") == Ok("d1")
  assert scream.attribute(item, "id") == Ok("one")
  assert scream.attribute(item, "missing") == Error(Nil)
  let assert Ok([link]) = scream.select(feed, "link")
  assert scream.tag(link) == "Link"
  assert scream.attributes(link) == [#("isPermaLink", "true")]
}

pub fn attribute_name_in_any_case_on_html_test() {
  let assert Ok(document) = scream.parse("<a href=\"/x\" data-Id=\"7\">go</a>")
  let assert Ok(a) = scream.select(scream.root(document), "a")
  let assert [a] = a
  assert scream.attribute(a, "HREF") == Ok("/x")
  assert scream.attribute(a, "Href") == Ok("/x")
  assert scream.attribute(a, "href") == Ok("/x")
  assert scream.attribute(a, "DATA-ID") == Ok("7")
}

pub fn svg_view_box_test() {
  let assert Ok(document) =
    scream.parse(
      "<svg viewBox=\"0 0 10 10\"><foreignObject><p>x</p></foreignObject></svg>",
    )
  let root = scream.root(document)
  assert count(root, "[viewbox]") == 1
  assert count(root, "[viewBox]") == 1
  assert count(root, "[VIEWBOX]") == 1
  assert count(root, "svg[viewBox=\"0 0 10 10\"]") == 1
  assert count(root, "foreignobject") == 1
  assert count(root, "foreignObject") == 1
  let assert Ok([svg]) = scream.select(root, "svg")
  assert scream.attribute(svg, "viewBox") == Ok("0 0 10 10")
  assert scream.attribute(svg, "VIEWBOX") == Ok("0 0 10 10")
}

fn class_hits(class: String, css: String) -> Int {
  let assert Ok(document) =
    scream.parse("<p id=\"t\" class=\"" <> class <> "\">x</p>")
  count(scream.root(document), "p" <> css)
}

pub fn class_word_matching_test() {
  // Exactly one word equal to the value.
  assert class_hits("price", ".price") == 1
  assert class_hits("price", "[class~=price]") == 1
  assert class_hits("a price b", ".price") == 1
  assert class_hits("price a", ".price") == 1
  assert class_hits("a price", ".price") == 1
  // Substring of a longer word is not a match.
  assert class_hits("price-old", ".price") == 0
  assert class_hits("old-price", ".price") == 0
  assert class_hits("prices", ".price") == 0
  assert class_hits("price-old price", ".price") == 1
  assert class_hits("price-old price-new", ".price") == 0
  assert class_hits("a priceprice b", ".price") == 0
  // Repeated classes.
  assert class_hits("price price", ".price") == 1
  assert class_hits("pricey price price", ".price") == 1
  // Tabs, newlines, carriage returns and runs of whitespace separate words.
  assert class_hits("a\tprice\tb", ".price") == 1
  assert class_hits("a\nprice\nb", ".price") == 1
  assert class_hits("a\rprice\rb", ".price") == 1
  assert class_hits("a \t\n price \r\n b", ".price") == 1
  // Leading and trailing whitespace.
  assert class_hits("  price", ".price") == 1
  assert class_hits("price  ", ".price") == 1
  assert class_hits("\tprice\n", ".price") == 1
  assert class_hits("  price-old  ", ".price") == 0
  // No class, or only whitespace.
  assert class_hits("", ".price") == 0
  assert class_hits("   ", ".price") == 0
}

pub fn includes_operator_edge_cases_test() {
  // An empty value never matches, even against an empty or blank attribute.
  assert class_hits("", "[class~=\"\"]") == 0
  assert class_hits("a b", "[class~=\"\"]") == 0
  assert class_hits("  ", "[class~=\"\"]") == 0
  // A value holding whitespace can never equal a word.
  assert class_hits("a b", "[class~=\"a b\"]") == 0
  assert class_hits("a b", "[class~=\"a \"]") == 0
  assert class_hits(" ", "[class~=\" \"]") == 0
  assert class_hits("a\tb", "[class~=\"a\tb\"]") == 0
  assert class_hits("a b", "[class~=a]") == 1
  assert class_hits("a b", "[class~=b]") == 1
  assert class_hits("a b", "[class~=ab]") == 0
}

// --- Searching from inside the tree ------------------------------------------

/// Text sits between element children and after the last one at every level,
/// so a matcher that counted text as siblings would get positions wrong.
const shop =
  "<body>"
  <> "<h1>Shop</h1> intro "
  <> "<div id=\"main\"> lead <h2>Items</h2> list: "
  <> "<ul> <li id=\"l1\"><a href=\"/1\">one</a></li> and "
  <> "<li id=\"l2\" class=\"on\"><a href=\"/2\">two</a> <b>new</b></li> and "
  <> "<li id=\"l3\"><a href=\"/3\">three</a></li> end </ul> after "
  <> "</div> outro "
  <> "</body>"

fn shop_root() -> scream.Element {
  let assert Ok(document) = scream.parse(shop)
  scream.root(document)
}

fn find(from: scream.Element, css: String) -> scream.Element {
  let assert Ok(element) = scream.select_one(from, css)
  element
}

/// The `href` of every match, or its tag if it has none.
fn hrefs(from: scream.Element, css: String) -> List(String) {
  let assert Ok(found) = scream.select(from, css)
  list.map(found, fn(element) {
    case scream.attribute(element, "href") {
      Ok(href) -> href
      Error(Nil) -> scream.tag(element)
    }
  })
}

pub fn select_from_inner_element_test() {
  let main = find(shop_root(), "#main")
  let ul = find(main, "ul")
  // The start element itself.
  assert hrefs(main, "div a") == ["/1", "/2", "/3"]
  assert hrefs(main, "#main > ul > li > a") == ["/1", "/2", "/3"]
  assert hrefs(ul, "ul > li.on > a") == ["/2"]
  // Its ancestors.
  assert hrefs(ul, "body > div li a") == ["/1", "/2", "/3"]
  assert hrefs(ul, "html body ul a") == ["/1", "/2", "/3"]
  // A sibling of an ancestor (`h1` is next to `div#main`), and of the start.
  assert hrefs(ul, "h1 + div li:last-child a") == ["/3"]
  assert hrefs(ul, "h1 ~ div a") == ["/1", "/2", "/3"]
  assert hrefs(ul, "h2 + ul a") == ["/1", "/2", "/3"]
  assert hrefs(ul, "h2 ~ ul > li + li > a") == ["/2", "/3"]
  // Nothing matches when the named sibling isn't there.
  assert hrefs(ul, "h1 + ul a") == []
  assert hrefs(ul, "h2 + div a") == []
  // The start element is never a result.
  assert hrefs(ul, "ul") == []
}

pub fn select_one_returns_first_in_document_order_test() {
  let assert Ok(document) =
    scream.parse(
      "<div><section><div><p class=\"hit\" id=\"deep\">a</p></div></section>"
      <> "<p class=\"hit\" id=\"shallow\">b</p></div>",
    )
  let root = scream.root(document)
  // The deep match comes first in the document, before the shallow one.
  assert scream.attribute(find(root, ".hit"), "id") == Ok("deep")
  assert scream.attribute(find(root, "div p"), "id") == Ok("deep")
  assert scream.attribute(find(root, "p, section"), "id") == Error(Nil)
  assert scream.attribute(find(root, "p:last-child"), "id") == Ok("deep")
  assert scream.attribute(find(root, "section ~ p, div > p"), "id")
    == Ok("deep")
}

pub fn positions_skip_text_between_children_test() {
  let root = shop_root()
  assert hrefs(root, "li:first-child > a") == ["/1"]
  assert hrefs(root, "li:last-child > a") == ["/3"]
  assert hrefs(root, "li:nth-child(2) > a") == ["/2"]
  assert hrefs(root, "li:nth-child(odd) > a") == ["/1", "/3"]
  assert hrefs(root, "li:nth-child(-n+2) > a") == ["/1", "/2"]
  assert hrefs(root, "li + li > a") == ["/2", "/3"]
  assert hrefs(root, "li ~ li > a") == ["/2", "/3"]
  assert hrefs(root, "li:first-child + li > a") == ["/2"]
  assert hrefs(root, "li:first-child ~ li:last-child > a") == ["/3"]
  // In the second `li`, the `a` is first and the `b` last, with text between.
  assert hrefs(root, "li.on > :first-child") == ["/2"]
  assert hrefs(root, "li.on > :last-child") == ["b"]
  assert hrefs(root, "a + b") == ["b"]
  // `h1` and `div` are the body's only children, with text around them.
  assert hrefs(root, "body > :last-child > :first-child") == ["h2"]
  assert hrefs(root, "body > :nth-child(2) > ul:last-child > li:last-child a")
    == ["/3"]
}

pub fn positions_of_start_and_ancestors_test() {
  let root = shop_root()
  let first = find(root, "#l1")
  let second = find(root, "#l2")
  let third = find(root, "#l3")
  // On the start element itself.
  assert hrefs(second, "li:nth-child(2) a") == ["/2"]
  assert hrefs(second, "li:first-child a") == []
  assert hrefs(second, "li:last-child a") == []
  assert hrefs(first, "li:first-child a") == ["/1"]
  assert hrefs(third, "li:last-child > a") == ["/3"]
  assert hrefs(third, "li + li a") == ["/3"]
  assert hrefs(third, "li.on + li a") == ["/3"]
  assert hrefs(third, "li.on ~ li a") == ["/3"]
  assert hrefs(second, "li.on ~ li a") == []
  assert hrefs(first, "li + li a") == []
  // On an ancestor: the `ul` is the last of the div's two element children.
  assert hrefs(second, "ul:last-child a") == ["/2"]
  assert hrefs(second, "ul:nth-child(2) > li > a") == ["/2"]
  assert hrefs(second, "ul:first-child a") == []
  assert hrefs(second, "div:last-child ul a") == ["/2"]
  assert hrefs(second, "div:first-child ul a") == []
  // `matches` on the start element works the same way.
  assert scream.matches(second, ":nth-child(2)") == Ok(True)
  assert scream.matches(second, ":first-child") == Ok(False)
  assert scream.matches(second, ":last-child") == Ok(False)
  assert scream.matches(third, ":last-child") == Ok(True)
  assert scream.matches(first, ":first-child:not(:last-child)") == Ok(True)
}

pub fn matches_with_combinators_test() {
  let root = shop_root()
  let a2 = find(root, "#l2 > a")
  let a3 = find(root, "#l3 > a")
  let selector = "body > div h2 ~ ul > li:nth-child(2) + li > a"
  assert scream.matches(a3, selector) == Ok(True)
  assert scream.matches(a2, selector) == Ok(False)
  assert scream.matches(a2, "h1 + div#main ul li.on > a[href]") == Ok(True)
  assert scream.matches(a2, "h1 ~ div > ul > li:first-child > a") == Ok(False)
  assert scream.matches(a2, "table a, li ~ li > a") == Ok(True)
}
