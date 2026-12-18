import gleam/list
import gleam/option.{None, Some}
import scream
import scream/page

fn doc(html: String) -> scream.Document {
  let assert Ok(document) = scream.parse(html)
  document
}

fn urls(document: scream.Document, page_url: String) -> List(String) {
  page.links(document, page_url) |> list.map(fn(link) { link.url })
}

pub fn metadata_test() {
  let document =
    doc(
      "<html lang=\"en\"><head><title>\n  Teaming   partners </title>"
      <> "<meta name=\"Description\" content=\"Find a partner\">"
      <> "<meta property=\"og:description\" content=\"ignored\">"
      <> "<meta property=\"og:image\" content=\"/card.png\">"
      <> "<meta property=\"og:site_name\" content=\"Bids\">"
      <> "<link rel=\"canonical\" href=\"https://example.com/teaming\">"
      <> "</head><body></body></html>",
    )
  assert page.metadata(document)
    == page.Metadata(
      title: Some("Teaming partners"),
      description: Some("Find a partner"),
      language: Some("en"),
      canonical: Some("https://example.com/teaming"),
      image: Some("/card.png"),
      site_name: Some("Bids"),
    )
}

pub fn metadata_falls_back_to_open_graph_test() {
  let document =
    doc(
      "<head><meta property=\"og:title\" content=\"OG title\">"
      <> "<meta property=\"og:description\" content=\"OG text\">"
      <> "<meta name=\"description\" content=\"  \"></head>",
    )
  let metadata = page.metadata(document)
  assert metadata.title == Some("OG title")
  assert metadata.description == Some("OG text")
  assert metadata.language == None
  assert metadata.canonical == None
}

pub fn links_are_absolute_test() {
  let document =
    doc(
      "<a href=\"/about\">a</a><a href=\"next\">b</a><a href=\"../up\">c</a>"
      <> "<a href=\"//cdn.example.org/x\">d</a><a href=\"https://other.net/\">e</a>"
      <> "<a href=\"?page=2\">f</a>",
    )
  assert urls(document, "https://example.com/blog/post")
    == [
      "https://example.com/about",
      "https://example.com/blog/next",
      "https://example.com/up",
      "https://cdn.example.org/x",
      "https://other.net/",
      "https://example.com/blog/post?page=2",
    ]
}

pub fn links_drop_junk_and_duplicates_test() {
  let document =
    doc(
      "<a href=\"#top\">a</a><a href=\"mailto:x@example.com\">b</a>"
      <> "<a href=\"javascript:void(0)\">c</a><a href=\"\">d</a>"
      <> "<a href=\"/faq#billing\">e</a><a href=\"/faq\">f</a><a>g</a>",
    )
  assert page.links(document, "https://example.com/")
    == [page.Link("https://example.com/faq", "e")]
}

pub fn links_honor_base_href_test() {
  let document =
    doc(
      "<head><base href=\"/docs/\"></head><body><a href=\"intro\">i</a></body>",
    )
  assert urls(document, "https://example.com/x/y")
    == ["https://example.com/docs/intro"]
}

pub fn links_need_an_absolute_page_url_test() {
  assert page.links(doc("<a href=\"/a\">a</a>"), "/relative") == []
}

pub fn link_text_test() {
  let document =
    doc(
      "<a href=\"/a\">  Mentor\n  <b>program</b> </a>"
      <> "<a href=\"/b\"><img src=\"x.png\" alt=\"Teaming guide\"></a>"
      <> "<a href=\"/c\" title=\"Contact us\"></a><a href=\"/d\"></a>"
      <> "<a href=\"/d\">Later text</a>",
    )
  assert page.links(document, "https://example.com/")
    == [
      page.Link("https://example.com/a", "Mentor program"),
      page.Link("https://example.com/b", "Teaming guide"),
      page.Link("https://example.com/c", "Contact us"),
      page.Link("https://example.com/d", "Later text"),
    ]
}
