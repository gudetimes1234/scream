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
