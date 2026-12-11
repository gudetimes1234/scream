import gleam/list
import gleam/string
import gleeunit
import scream

pub fn main() -> Nil {
  gleeunit.main()
}

const page =
  "<div id=\"feed\">"
  <> "<article class=\"post featured\" data-id=\"1\"><h2>Teaming partner wanted</h2><p>We hold an <b>SDVOSB</b> cert.</p></article>"
  <> "<article class=\"post\" data-id=\"2\"><h2>Mentor-protege questions</h2><p>How did you find a mentor?</p></article>"
  <> "<article class=\"ad\">Buy now</article>"
  <> "</div>"

fn feed() -> scream.Element {
  let assert Ok(document) = scream.parse(page)
  let assert Ok(feed) = scream.select_one(scream.root(document), "#feed")
  feed
}

pub fn parse_document_test() {
  let html =
    "<html><body><h1 class=\"title\">Hi</h1><p>One <b>two</b></p></body></html>"
  assert scream.parse(html) != Error(Nil)
}

pub fn root_is_html_test() {
  let assert Ok(document) = scream.parse("<p>just a paragraph</p>")
  assert scream.tag(scream.root(document)) == "html"
}

pub fn children_test() {
  let tags = feed() |> scream.children |> list.map(scream.tag)
  assert tags == ["article", "article", "article"]
}

pub fn attribute_test() {
  let assert [first, ..] = scream.children(feed())
  assert scream.attribute(first, "data-id") == Ok("1")
  assert scream.attribute(first, "DATA-ID") == Ok("1")
  assert scream.attribute(first, "missing") == Error(Nil)
  assert scream.attributes(first)
    == [#("class", "post featured"), #("data-id", "1")]
}

pub fn parent_test() {
  let assert [first, ..] = scream.children(feed())
  assert scream.parent(first) == Ok(feed())
  let assert Ok(document) = scream.parse("")
  assert scream.parent(scream.root(document)) == Error(Nil)
}

pub fn siblings_test() {
  let assert [first, second, third] = scream.children(feed())
  assert scream.next_sibling(first) == Ok(second)
  assert scream.next_sibling(third) == Error(Nil)
  assert scream.previous_sibling(second) == Ok(first)
  assert scream.previous_sibling(first) == Error(Nil)
}

pub fn ancestors_test() {
  let assert Ok(heading) = scream.select_one(feed(), "h2")
  let tags = heading |> scream.ancestors |> list.map(scream.tag)
  assert tags == ["article", "div", "body", "html"]
}

pub fn descendants_test() {
  let tags = feed() |> scream.descendants |> list.map(scream.tag)
  assert tags == ["article", "h2", "p", "b", "article", "h2", "p", "article"]
}

pub fn text_test() {
  let assert [first, ..] = scream.children(feed())
  assert scream.text(first) == "Teaming partner wantedWe hold an SDVOSB cert."
  let assert Ok(paragraph) = scream.select_one(first, "p")
  assert scream.own_text(paragraph) == "We hold an  cert."
}

// --- Tree building -----------------------------------------------------------

/// Text and elements alternate at three depths, so a child that was added to
/// its parent in the wrong place would show up as text out of order.
const interleaved =
  "<div id=\"top\">a<p>b<i>c</i>d<b>e<u>f</u>g</b>h</p>i<span>j</span>k</div>"

fn select_one(from: scream.Element, css: String) -> scream.Element {
  let assert Ok(element) = scream.select_one(from, css)
  element
}

pub fn interleaved_text_and_elements_test() {
  let assert Ok(document) = scream.parse(interleaved)
  let top = select_one(scream.root(document), "#top")
  let p = select_one(top, "p")
  let b = select_one(top, "b")
  let i = select_one(top, "i")

  assert list.map(scream.children(top), scream.tag) == ["p", "span"]
  assert list.map(scream.children(p), scream.tag) == ["i", "b"]
  assert list.map(scream.children(b), scream.tag) == ["u"]
  assert list.map(scream.descendants(top), scream.tag)
    == ["p", "i", "b", "u", "span"]

  assert scream.text(top) == "abcdefghijk"
  assert scream.text(p) == "bcdefgh"
  assert scream.text(b) == "efg"
  assert scream.own_text(top) == "aik"
  assert scream.own_text(p) == "bdh"
  assert scream.own_text(b) == "eg"
  assert scream.own_text(i) == "c"

  assert scream.next_sibling(i) == Ok(b)
  assert scream.previous_sibling(b) == Ok(i)
  assert scream.parent(i) == Ok(p)
  assert list.map(scream.ancestors(select_one(top, "u")), scream.tag)
    == ["b", "p", "div", "body", "html"]
}

pub fn deeply_nested_test() {
  let depth = 400
  let html =
    string.repeat("<div>x", depth)
    <> "<span class=\"leaf\">y</span>"
    <> string.repeat("z</div>", depth)
  let assert Ok(document) = scream.parse(html)
  let root = scream.root(document)
  let leaf = select_one(root, "span.leaf")

  let ancestors = scream.ancestors(leaf)
  assert list.length(ancestors) == depth + 2
  assert list.map(ancestors, scream.tag)
    == list.flatten([list.repeat("div", depth), ["body", "html"]])
  let assert [innermost, ..] = ancestors
  assert scream.parent(leaf) == Ok(innermost)
  assert scream.children(innermost) == [leaf]
  assert scream.own_text(innermost) == "xz"

  let assert Ok(divs) = scream.select(root, "div")
  assert list.length(divs) == depth
  assert scream.text(root)
    == string.repeat("x", depth) <> "y" <> string.repeat("z", depth)
  // Every div holds exactly one element (the next div, or the leaf), and
  // that element's parent is the div.
  assert list.all(divs, fn(div) {
    case scream.children(div) {
      [only] -> scream.parent(only) == Ok(div)
      _ -> False
    }
  })
}

pub fn parse_xml_interleaved_test() {
  let xml = "<r>a<x k=\"1\">b<y>c</y>d<y>e</y></x>f<z/>g<w><v>h</v></w></r>"
  let assert Ok(document) = scream.parse_xml(xml)
  let r = scream.root(document)
  let x = select_one(r, "x")

  assert scream.tag(r) == "r"
  assert list.map(scream.children(r), scream.tag) == ["x", "z", "w"]
  assert list.map(scream.children(x), scream.tag) == ["y", "y"]
  assert list.map(scream.descendants(r), scream.tag)
    == ["x", "y", "y", "z", "w", "v"]
  assert scream.text(r) == "abcdefgh"
  assert scream.own_text(r) == "afg"
  assert scream.own_text(x) == "bd"
  assert scream.attribute(x, "k") == Ok("1")

  let assert Ok(ys) = scream.select(r, "y")
  assert list.map(ys, scream.text) == ["c", "e"]
  assert list.all(ys, fn(y) { scream.parent(y) == Ok(x) })
  assert list.map(scream.ancestors(select_one(r, "v")), scream.tag)
    == ["w", "r"]
}

// Unclosed elements: neither parser lets `finish` see an element that is still
// open. htmerl closes every element it opened before the end of the document
// (`<div><p>unclosed` gives five starts and five ends), and xmerl refuses XML
// with unclosed elements (see `parse_xml_malformed_test`). So there is no
// input that reaches `finish` with open frames to test here.

// --- XML ---------------------------------------------------------------------

/// Shaped like a Reddit subreddit feed, with made-up posts.
const atom =
  "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<feed xmlns=\"http://www.w3.org/2005/Atom\" xmlns:media=\"http://search.yahoo.com/mrss/\">
  <category term=\"GovernmentContracting\" label=\"r/GovernmentContracting\"/>
  <title>newest submissions : GovernmentContracting</title>
  <entry>
    <author><name>/u/example_one</name><uri>https://www.reddit.com/user/example_one</uri></author>
    <content type=\"html\">&lt;div class=&quot;md&quot;&gt;&lt;p&gt;Anyone want to &lt;strong&gt;team&lt;/strong&gt; on a janitorial bid?&lt;/p&gt;&lt;/div&gt;</content>
    <id>t3_aaaaaa</id>
    <media:thumbnail url=\"https://example.com/thumb.jpg\"/>
    <link href=\"https://www.reddit.com/r/GovernmentContracting/comments/aaaaaa/looking_for_a_teaming_partner/\"/>
    <published>2026-11-27T15:04:05+00:00</published>
    <title>Looking for a teaming partner</title>
  </entry>
  <entry>
    <author><name>/u/example_two</name></author>
    <content type=\"html\"><![CDATA[<p>Has anyone joined a mentor-protégé program?</p>]]></content>
    <id>t3_bbbbbb</id>
    <link href=\"https://www.reddit.com/r/GovernmentContracting/comments/bbbbbb/first_contract_mentors/\"/>
    <title>First contract &amp; mentors?</title>
  </entry>
</feed>"

fn atom_root() -> scream.Element {
  let assert Ok(document) = scream.parse_xml(atom)
  scream.root(document)
}

pub fn parse_xml_root_test() {
  assert scream.tag(atom_root()) == "feed"
}

pub fn parse_xml_entries_test() {
  let assert Ok(titles) = scream.select(atom_root(), "feed > entry > title")
  assert list.map(titles, scream.text)
    == ["Looking for a teaming partner", "First contract & mentors?"]
  let assert Ok(authors) = scream.select(atom_root(), "entry author name")
  assert list.map(authors, scream.text) == ["/u/example_one", "/u/example_two"]
  let assert Ok(links) = scream.select(atom_root(), "entry > link[href]")
  let assert [Ok(first), _] = list.map(links, scream.attribute(_, "href"))
  assert first
    == "https://www.reddit.com/r/GovernmentContracting/comments/aaaaaa/looking_for_a_teaming_partner/"
}

pub fn parse_xml_drops_prefixes_test() {
  let assert Ok(thumbnail) = scream.select_one(atom_root(), "thumbnail")
  assert scream.attribute(thumbnail, "url")
    == Ok("https://example.com/thumb.jpg")
}

pub fn parse_xml_escaped_html_test() {
  let assert Ok(contents) = scream.select(atom_root(), "content[type=html]")
  let bodies =
    list.map(contents, fn(content) {
      let assert Ok(body) = scream.parse(scream.text(content))
      scream.text(scream.root(body))
    })
  assert bodies
    == [
      "Anyone want to team on a janitorial bid?",
      "Has anyone joined a mentor-protégé program?",
    ]
}

pub fn parse_xml_malformed_test() {
  assert scream.parse_xml("<feed><entry></feed>") == Error(Nil)
  assert scream.parse_xml("not xml at all") == Error(Nil)
}

pub fn parse_xml_refuses_entities_test() {
  let bomb =
    "<?xml version=\"1.0\"?><!DOCTYPE lolz [<!ENTITY lol \"lol\"><!ENTITY lol2 \"&lol;&lol;&lol;\">]><lolz>&lol2;</lolz>"
  assert scream.parse_xml(bomb) == Error(Nil)
  let external =
    "<?xml version=\"1.0\"?><!DOCTYPE x [<!ENTITY secret SYSTEM \"file:///etc/passwd\">]><x>&secret;</x>"
  assert scream.parse_xml(external) == Error(Nil)
}

@external(erlang, "scream_test_ffi", "min_heap_size")
fn min_heap_size() -> Int

pub fn parse_restores_min_heap_size_test() {
  let before = min_heap_size()
  // Big enough that parse presizes the heap.
  let html =
    "<ul>" <> string.repeat("<li class=\"item\">row</li>", 20_000) <> "</ul>"
  let assert Ok(document) = scream.parse(html)
  let assert Ok(items) = scream.select(scream.root(document), "li.item")
  assert list.length(items) == 20_000
  assert min_heap_size() == before
}

pub fn parse_xml_restores_min_heap_size_test() {
  let before = min_heap_size()
  let xml =
    "<feed>"
    <> string.repeat("<entry><title>t</title></entry>", 20_000)
    <> "</feed>"
  let assert Ok(document) = scream.parse_xml(xml)
  let assert Ok(entries) = scream.select(scream.root(document), "entry")
  assert list.length(entries) == 20_000
  assert min_heap_size() == before
}

fn compiled_page() -> scream.Element {
  let assert Ok(document) =
    scream.parse(
      "<div id=\"top\"><ul><li class=\"a\">1</li><li class=\"b\">2</li>"
      <> "<li class=\"a\"><b>3</b></li></ul><p>x</p></div>",
    )
  scream.root(document)
}

pub fn compiled_selectors_match_string_selectors_test() {
  let root = compiled_page()
  let assert Ok(ul) = scream.select_one(root, "ul")
  let assert Ok(li) = scream.select_one(root, "li.b")
  let css = [
    "li", ".a", "ul > li:nth-child(odd)", "li + li", "#top p", "b", "li:not(.a)",
    "li, p", "nothing",
  ]
  list.each([root, ul, li], fn(from) {
    list.each(css, fn(css) {
      let assert Ok(compiled) = scream.compile(css)
      assert scream.select(from, css) == Ok(scream.select_with(from, compiled))
      assert scream.select_one(from, css)
        == case scream.select_one_with(from, compiled) {
          Ok(found) -> Ok(found)
          Error(Nil) -> Error(scream.NoMatch)
        }
      assert scream.matches(from, css)
        == Ok(scream.matches_with(from, compiled))
    })
  })
}

pub fn compile_invalid_selector_test() {
  let assert Error(error) = scream.compile("li[")
  assert scream.select(compiled_page(), "li[") == Error(error)
  assert scream.matches(compiled_page(), "li[") == Error(error)
  let assert scream.InvalidSelector(selector: "li[", reason: _) = error
}

pub fn select_one_with_no_match_test() {
  let assert Ok(compiled) = scream.compile("table")
  assert scream.select_one_with(compiled_page(), compiled) == Error(Nil)
  assert scream.select_with(compiled_page(), compiled) == []
  assert !scream.matches_with(compiled_page(), compiled)
}

pub fn one_compiled_selector_on_many_elements_test() {
  let root = compiled_page()
  let assert Ok(items) = scream.select(root, "li")
  let assert Ok(bold) = scream.compile("b")
  let found = list.filter_map(items, scream.select_one_with(_, bold))
  assert list.map(found, scream.text) == ["3"]
  let assert Ok(first) = scream.compile("li:first-child")
  assert list.map(items, scream.matches_with(_, first)) == [True, False, False]
}

pub fn contents_test() {
  let assert Ok(document) = scream.parse("<p>a<b>b</b>c</p>")
  let assert Ok(p) = scream.select_one(scream.root(document), "p")
  let assert [
    scream.TextContent("a"),
    scream.ElementContent(b),
    scream.TextContent("c"),
  ] = scream.contents(p)
  assert scream.tag(b) == "b"
}
