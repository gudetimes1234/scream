//// What a page says about itself, and where it links to.
////
//// ```gleam
//// import scream
//// import scream/page
////
//// let assert Ok(document) = scream.parse(html)
//// page.metadata(document).title
//// // -> Some("Teaming partners")
//// page.links(document, "https://example.com/blog/")
//// // -> ["https://example.com/about", "https://example.com/blog/first-post"]
//// ```
////

import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/uri.{type Uri}
import scream.{type Document, type Element}

/// What a page's `head` and Open Graph tags say about it. A field is `None`
/// when the page doesn't say, or says it with an empty string.
///
pub type Metadata {
  Metadata(
    /// `<title>`, or `og:title` when there is no title.
    title: Option(String),
    /// `<meta name="description">`, or `og:description`.
    description: Option(String),
    /// The `lang` attribute of `<html>`, such as `"en"`.
    language: Option(String),
    /// `<link rel="canonical">`, as written.
    canonical: Option(String),
    /// `og:image`, as written.
    image: Option(String),
    /// `og:site_name`.
    site_name: Option(String),
  )
}

/// Read a page's metadata.
///
pub fn metadata(document: Document) -> Metadata {
  let root = scream.root(document)
  let meta = meta_tags(root)
  let meta_value = fn(key) { dict.get(meta, key) |> option.from_result }
  let title =
    select_one(root, "title")
    |> result.map(scream.text)
    |> option.from_result
    |> option.then(clean)
  Metadata(
    title: option.or(title, meta_value("og:title")),
    description: option.or(
      meta_value("description"),
      meta_value("og:description"),
    ),
    language: scream.attribute(root, "lang")
      |> option.from_result
      |> option.then(clean),
    canonical: select_one(root, "link[rel~=canonical][href]")
      |> result.try(scream.attribute(_, "href"))
      |> option.from_result
      |> option.then(clean),
    image: meta_value("og:image"),
    site_name: meta_value("og:site_name"),
  )
}

/// Every `meta` tag's `content`, by its `name` or `property` lowercased. The
/// first tag with a name wins.
///
fn meta_tags(root: Element) -> Dict(String, String) {
  scream.select(root, "meta[content]")
  |> result.unwrap([])
  |> list.fold(dict.new(), fn(tags, meta) {
    let key =
      scream.attribute(meta, "name")
      |> result.lazy_or(fn() { scream.attribute(meta, "property") })
      |> result.map(fn(key) { string.lowercase(string.trim(key)) })
    let value =
      scream.attribute(meta, "content")
      |> option.from_result
      |> option.then(clean)
    case key, value {
      Ok(key), Some(value) ->
        case dict.has_key(tags, key) {
          True -> tags
          False -> dict.insert(tags, key, value)
        }
      _, _ -> tags
    }
  })
}

/// Whitespace collapsed and trimmed, or `None` if nothing is left.
///
fn clean(text: String) -> Option(String) {
  case collapse_whitespace(text) |> string.trim {
    "" -> None
    text -> Some(text)
  }
}

@external(erlang, "scream_ffi", "collapse_whitespace")
fn collapse_whitespace(text: String) -> String

fn select_one(root: Element, css: String) -> Result(Element, Nil) {
  scream.select_one(root, css) |> result.replace_error(Nil)
}

/// A link on a page: where it goes, and the text a reader sees for it.
///
pub type Link {
  Link(
    /// An absolute `http` or `https` URL, without a fragment.
    url: String,
    /// The anchor's text, whitespace collapsed. For a link with no text, the
    /// `alt` of an image inside it, then the anchor's `title`, else `""`.
    text: String,
  )
}

/// Every link on the page (the `href` of each `a`), as an absolute `http` or
/// `https` URL, in the order they first appear.
///
/// Relative links are resolved against the page's `<base href>` if it has
/// one, and `page_url` otherwise, which should be the URL the page was
/// fetched from (`fetch.Response.url`). Fragments are removed, so
/// `/faq#billing` and `/faq` are one link, and links to other schemes
/// (`mailto:`, `javascript:`, `tel:`) are left out. A URL linked more than
/// once is listed once, with the first text that isn't empty. Returns no
/// links if `page_url` is not an absolute URL.
///
pub fn links(document: Document, page_url: String) -> List(Link) {
  let root = scream.root(document)
  case base_url(root, page_url) {
    Error(Nil) -> []
    Ok(base) ->
      scream.select(root, "a[href]")
      |> result.unwrap([])
      |> list.filter_map(fn(anchor) {
        use href <- result.try(scream.attribute(anchor, "href"))
        use url <- result.map(resolve(base, href))
        Link(url:, text: link_text(anchor))
      })
      |> unique
  }
}

fn link_text(anchor: Element) -> String {
  let text = clean(scream.text(anchor))
  let alt = fn() {
    scream.select(anchor, "img[alt]")
    |> result.unwrap([])
    |> list.find_map(fn(image) {
      scream.attribute(image, "alt")
      |> result.try(fn(alt) { option.to_result(clean(alt), Nil) })
    })
    |> option.from_result
  }
  let title = fn() {
    scream.attribute(anchor, "title")
    |> option.from_result
    |> option.then(clean)
  }
  text
  |> option.lazy_or(alt)
  |> option.lazy_or(title)
  |> option.unwrap("")
}

/// The URL relative links are resolved against: `<base href>` (itself
/// resolved against the page's URL) if there is one, else the page's URL.
///
fn base_url(root: Element, page_url: String) -> Result(Uri, Nil) {
  use page <- result.try(uri.parse(page_url))
  use <- require_http(page)
  case
    select_one(root, "base[href]") |> result.try(scream.attribute(_, "href"))
  {
    Ok(href) -> resolve_uri(page, href) |> result.or(Ok(page))
    Error(Nil) -> Ok(page)
  }
}

fn resolve(base: Uri, href: String) -> Result(String, Nil) {
  resolve_uri(base, href) |> result.map(uri.to_string)
}

fn resolve_uri(base: Uri, href: String) -> Result(Uri, Nil) {
  case string.trim(href) {
    "" | "#" <> _ -> Error(Nil)
    href -> {
      use relative <- result.try(uri.parse(href))
      use merged <- result.try(uri.merge(base, relative))
      use <- require_http(merged)
      Ok(uri.Uri(..merged, fragment: None))
    }
  }
}

fn require_http(url: Uri, next: fn() -> Result(a, Nil)) -> Result(a, Nil) {
  case url.scheme |> option.map(string.lowercase), url.host {
    Some("http"), Some(_) | Some("https"), Some(_) -> next()
    _, _ -> Error(Nil)
  }
}

/// One link per URL, in first-seen order, with the first text that isn't
/// empty.
///
fn unique(links: List(Link)) -> List(Link) {
  let #(texts, order) =
    list.fold(links, #(dict.new(), []), fn(acc, link) {
      let #(texts, order) = acc
      case dict.get(texts, link.url) {
        Error(Nil) -> #(dict.insert(texts, link.url, link.text), [
          link.url,
          ..order
        ])
        Ok("") -> #(dict.insert(texts, link.url, link.text), order)
        Ok(_) -> acc
      }
    })
  order
  |> list.reverse
  |> list.map(fn(url) {
    Link(url:, text: dict.get(texts, url) |> result.unwrap(""))
  })
}
