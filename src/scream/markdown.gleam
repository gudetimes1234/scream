//// Turn a page into Markdown, the way scraping services hand pages to
//// language models and search indexes.
////
//// ```gleam
//// import scream
//// import scream/markdown
////
//// let assert Ok(document) = scream.parse(html)
//// markdown.main_content(document) |> markdown.to_markdown
//// // -> "# Title\n\nFirst paragraph with a [link](/about)."
//// ```
////
//// Headings, paragraphs, lists, block quotes, code blocks, rules, tables,
//// emphasis, inline code, links and images are kept. Scripts, styles, forms,
//// navigation, embedded frames and hidden elements are left out. Links and
//// images keep their URLs as written: `scream/page.links` makes them absolute.
////

import gleam/int
import gleam/list
import gleam/result
import gleam/string
import scream.{type Document, type Element, ElementContent, TextContent}

// --- Main content ------------------------------------------------------------

/// The part of the page that holds its content, without the site's header,
/// navigation and footer around it, when the page marks it out.
///
/// Tries, in order: `main`, `[role=main]`, the page's only `article` (a page
/// with several is a list of them, so none is picked), `#content` and
/// `.content`. Falls back to `body`, and to the root if there is no `body`.
///
pub fn main_content(document: Document) -> Element {
  let root = scream.root(document)
  let first = fn(css) {
    scream.select_one(root, css) |> result.replace_error(Nil)
  }
  first("main")
  |> result.lazy_or(fn() { first("[role=main]") })
  |> result.lazy_or(fn() { only_article(root) })
  |> result.lazy_or(fn() { first("#content") })
  |> result.lazy_or(fn() { first(".content") })
  |> result.lazy_or(fn() { first("body") })
  |> result.unwrap(root)
}

fn only_article(root: Element) -> Result(Element, Nil) {
  case scream.select(root, "article") {
    Ok([article]) -> Ok(article)
    _ -> Error(Nil)
  }
}

// --- Markdown ----------------------------------------------------------------

/// The element and everything inside it, as Markdown.
///
/// Whitespace is collapsed as a browser shows it, except inside `pre`, and
/// text that Markdown would read as markup (`*`, `_`, `` ` ``, `[`, `]`, `\`,
/// and `#`, `>`, `-`, `+` or `1.` at the start of a line) is escaped.
///
pub fn to_markdown(element: Element) -> String {
  element_blocks(element)
  |> string.join("\n\n")
}

/// Tags whose content is never shown as text.
///
const skipped = [
  "script", "style", "noscript", "template", "svg", "math", "head", "title",
  "meta", "link", "iframe", "object", "embed", "canvas", "form", "button",
  "input", "select", "textarea", "nav",
]

/// Tags that start a block of their own. Any tag not listed here (and not
/// skipped) is treated as inline, like `span`.
///
const block_tags = [
  "html", "body", "main", "article", "section", "div", "header", "footer",
  "aside", "address", "figure", "figcaption", "details", "summary", "center",
  "fieldset", "dl", "dt", "dd", "p", "h1", "h2", "h3", "h4", "h5", "h6", "ul",
  "ol", "li", "blockquote", "pre", "hr", "table", "thead", "tbody", "tfoot",
  "tr", "td", "th", "caption",
]

/// Stands for a `br` while inline text is put together, so it survives the
/// whitespace collapsing. A character from the private use area, which no
/// page should contain.
///
const line_break = "\u{E000}"

fn is_skipped(element: Element) -> Bool {
  list.contains(skipped, scream.tag(element))
  || scream.attribute(element, "hidden") |> result.is_ok
  || scream.attribute(element, "aria-hidden") == Ok("true")
}

fn is_block(element: Element) -> Bool {
  list.contains(block_tags, scream.tag(element))
}

/// The Markdown blocks for one element, to be joined by blank lines.
///
fn element_blocks(element: Element) -> List(String) {
  case is_skipped(element), scream.tag(element) {
    True, _ -> []
    False, "h1" -> heading(element, 1)
    False, "h2" -> heading(element, 2)
    False, "h3" -> heading(element, 3)
    False, "h4" -> heading(element, 4)
    False, "h5" -> heading(element, 5)
    False, "h6" -> heading(element, 6)
    False, "p" -> paragraph(inline(element))
    False, "ul" -> non_empty(list_block(element, False))
    False, "ol" -> non_empty(list_block(element, True))
    False, "blockquote" -> non_empty(blockquote(element))
    False, "pre" -> [code_block(element)]
    False, "hr" -> ["---"]
    False, "table" -> non_empty(table(element))
    False, _ ->
      case is_block(element) {
        True -> children_blocks(element)
        False -> paragraph(inline_element(element))
      }
  }
}

/// The blocks for what is inside a block element. Runs of text and inline
/// elements between child blocks become paragraphs.
///
fn children_blocks(element: Element) -> List(String) {
  let #(blocks, pending) =
    scream.contents(element)
    |> list.fold(#([], []), fn(acc, content) {
      let #(blocks, pending) = acc
      case content {
        TextContent(text) -> #(blocks, [escape(text), ..pending])
        ElementContent(child) ->
          case is_skipped(child) {
            True -> acc
            False ->
              case is_block(child) {
                False -> #(blocks, [inline_element(child), ..pending])
                True -> {
                  let blocks = flush(blocks, pending)
                  #(
                    list.append(list.reverse(element_blocks(child)), blocks),
                    [],
                  )
                }
              }
          }
      }
    })
  flush(blocks, pending) |> list.reverse
}

/// Add the pending inline pieces (newest first) to the blocks (newest first)
/// as one paragraph, if they hold any text.
///
fn flush(blocks: List(String), pending: List(String)) -> List(String) {
  case pending {
    [] -> blocks
    _ ->
      case paragraph(pending |> list.reverse |> string.concat) {
        [] -> blocks
        [text] -> [text, ..blocks]
        _ -> blocks
      }
  }
}

fn non_empty(block: String) -> List(String) {
  case block {
    "" -> []
    _ -> [block]
  }
}

fn heading(element: Element, level: Int) -> List(String) {
  case clean_inline(inline(element)) |> string.replace(line_break, " ") {
    "" -> []
    text -> [string.repeat("#", level) <> " " <> text]
  }
}

/// A paragraph from raw inline Markdown: whitespace collapsed, `br`s turned
/// into hard line breaks, and each line's start escaped where Markdown
/// would read it as a heading, quote or list item.
///
fn paragraph(raw: String) -> List(String) {
  case clean_inline(raw) {
    "" -> []
    text -> [
      text
      |> string.split(line_break)
      |> list.map(escape_line_start)
      |> string.join("  \n"),
    ]
  }
}

/// Collapse whitespace, drop spaces next to line breaks, and trim spaces and
/// line breaks from both ends.
///
fn clean_inline(raw: String) -> String {
  collapse_whitespace(raw)
  |> string.replace(" " <> line_break, line_break)
  |> string.replace(line_break <> " ", line_break)
  |> trim_breaks
}

fn trim_breaks(text: String) -> String {
  let text = string.trim(text)
  case
    string.starts_with(text, line_break),
    string.ends_with(text, line_break)
  {
    True, _ -> trim_breaks(string.drop_start(text, 1))
    _, True -> trim_breaks(string.drop_end(text, 1))
    False, False -> text
  }
}

@external(erlang, "scream_ffi", "collapse_whitespace")
fn collapse_whitespace(text: String) -> String

// --- Inline ------------------------------------------------------------------

/// Inline Markdown for everything inside the element, before whitespace is
/// collapsed. Block elements met here (a `div` in a table cell, say) give
/// their inline content, set off by spaces.
///
fn inline(element: Element) -> String {
  scream.contents(element)
  |> list.map(fn(content) {
    case content {
      TextContent(text) -> escape(text)
      ElementContent(child) -> inline_element(child)
    }
  })
  |> string.concat
}

fn inline_element(element: Element) -> String {
  case is_skipped(element), scream.tag(element) {
    True, _ -> ""
    False, "br" -> line_break
    False, "strong" | False, "b" -> wrap(inline(element), "**")
    False, "em" | False, "i" -> wrap(inline(element), "*")
    False, "del" | False, "s" | False, "strike" -> wrap(inline(element), "~~")
    False, "code" | False, "kbd" | False, "samp" -> code_span(element)
    False, "a" -> link(element)
    False, "img" -> image(element)
    False, "hr" -> " "
    False, _ ->
      case is_block(element) {
        True -> " " <> inline(element) <> " "
        False -> inline(element)
      }
  }
}

/// Put `mark` around the text, outside any whitespace at its ends:
/// `" two "` becomes `" **two** "`, since `** two **` is not emphasis.
///
fn wrap(text: String, mark: String) -> String {
  case clean_inline(text) {
    "" -> text
    trimmed -> {
      let lead = case string.trim_start(text) == text {
        True -> ""
        False -> " "
      }
      let trail = case string.trim_end(text) == text {
        True -> ""
        False -> " "
      }
      lead <> mark <> trimmed <> mark <> trail
    }
  }
}

fn code_span(element: Element) -> String {
  case collapse_whitespace(scream.text(element)) |> string.trim {
    "" -> ""
    code ->
      case string.contains(code, "`") {
        False -> "`" <> code <> "`"
        True -> "`` " <> code <> " ``"
      }
  }
}

fn link(element: Element) -> String {
  let text = inline(element)
  case scream.attribute(element, "href") |> result.map(string.trim) {
    Ok("") | Error(Nil) -> text
    Ok(href) ->
      case clean_inline(text) {
        "" -> ""
        label -> "[" <> label <> "](" <> destination(href) <> ")"
      }
  }
}

fn image(element: Element) -> String {
  case scream.attribute(element, "src") |> result.map(string.trim) {
    Ok("") | Error(Nil) -> ""
    Ok(src) -> {
      let alt =
        scream.attribute(element, "alt")
        |> result.unwrap("")
        |> collapse_whitespace
        |> string.trim
        |> escape
      "![" <> alt <> "](" <> destination(src) <> ")"
    }
  }
}

/// A link destination, in angle brackets when it holds a space or a
/// parenthesis, which would end it otherwise.
///
fn destination(url: String) -> String {
  case
    string.contains(url, " ")
    || string.contains(url, "(")
    || string.contains(url, ")")
  {
    False -> url
    True ->
      "<"
      <> url |> string.replace("<", "%3C") |> string.replace(">", "%3E")
      <> ">"
  }
}

// --- Escaping ----------------------------------------------------------------

/// Escape the characters that are markup anywhere in a line.
///
fn escape(text: String) -> String {
  text
  |> string.replace("\\", "\\\\")
  |> string.replace("*", "\\*")
  |> string.replace("_", "\\_")
  |> string.replace("`", "\\`")
  |> string.replace("[", "\\[")
  |> string.replace("]", "\\]")
}

/// Escape what is markup only at the start of a line: a heading's `#`, a
/// quote's `>`, a list item's `-`, `+` or `1.`.
///
fn escape_line_start(line: String) -> String {
  case line {
    "#" <> _ | ">" <> _ | "- " <> _ | "+ " <> _ | "-" | "+" -> "\\" <> line
    _ -> escape_ordered_marker(line, line, "")
  }
}

/// `1. text` and `1) text` start an ordered list: escape the dot or
/// parenthesis after the number.
///
fn escape_ordered_marker(line: String, rest: String, digits: String) -> String {
  case string.pop_grapheme(rest) {
    Ok(#(digit, rest)) ->
      case int.parse(digit) {
        Ok(_) -> escape_ordered_marker(line, rest, digits <> digit)
        Error(Nil) ->
          case digits, digit, rest {
            "", _, _ -> line
            _, ".", "" | _, ")", "" -> digits <> "\\" <> digit
            _, ".", " " <> _ | _, ")", " " <> _ ->
              digits <> "\\" <> digit <> rest
            _, _, _ -> line
          }
      }
    Error(Nil) -> line
  }
}

// --- Lists -------------------------------------------------------------------

fn list_block(element: Element, ordered: Bool) -> String {
  let start =
    scream.attribute(element, "start")
    |> result.try(int.parse)
    |> result.unwrap(1)
  scream.children(element)
  |> list.filter(fn(child) { !is_skipped(child) })
  |> list.index_map(fn(item, index) {
    let marker = case ordered {
      True -> int.to_string(start + index) <> ". "
      False -> "- "
    }
    let body = case scream.tag(item) {
      "li" -> children_blocks(item)
      _ -> element_blocks(item)
    }
    list_item(marker, body)
  })
  |> string.join("\n")
}

/// One list item: the marker, then its blocks with every line after the first
/// indented to line up under the text.
///
fn list_item(marker: String, blocks: List(String)) -> String {
  let indent = string.repeat(" ", string.length(marker))
  case string.join(blocks, "\n") |> string.split("\n") {
    [] | [""] -> string.trim_end(marker)
    [first, ..rest] ->
      [
        marker <> first,
        ..list.map(rest, fn(line) {
          case line {
            "" -> ""
            _ -> indent <> line
          }
        })
      ]
      |> string.join("\n")
  }
}

// --- Block quotes and code ---------------------------------------------------

fn blockquote(element: Element) -> String {
  children_blocks(element)
  |> string.join("\n\n")
  |> string.split("\n")
  |> list.map(fn(line) {
    case line {
      "" -> ">"
      _ -> "> " <> line
    }
  })
  |> string.join("\n")
  |> fn(quote) {
    case quote {
      ">" -> ""
      _ -> quote
    }
  }
}

/// A fenced code block. The text is kept exactly, except for the newline
/// that HTML drops after `<pre>` and the one before `</pre>`.
///
fn code_block(element: Element) -> String {
  let code = scream.text(element)
  let code = case code {
    "\r\n" <> rest -> rest
    "\n" <> rest -> rest
    _ -> code
  }
  let code = case string.ends_with(code, "\n") {
    True -> string.drop_end(code, 1)
    False -> code
  }
  let fence = fence_for(code, "```")
  fence <> language(element) <> "\n" <> code <> "\n" <> fence
}

/// A fence longer than any run of backticks in the code.
///
fn fence_for(code: String, fence: String) -> String {
  case string.contains(code, fence) {
    True -> fence_for(code, fence <> "`")
    False -> fence
  }
}

/// The code's language, from a `language-x` or `lang-x` class on the `pre`
/// or on a `code` inside it.
///
fn language(pre: Element) -> String {
  let classes =
    [pre, ..scream.select(pre, "code") |> result.unwrap([])]
    |> list.flat_map(fn(element) {
      scream.attribute(element, "class")
      |> result.unwrap("")
      |> string.split(" ")
    })
  list.find_map(classes, fn(class) {
    case class {
      "language-" <> name | "lang-" <> name if name != "" -> Ok(name)
      _ -> Error(Nil)
    }
  })
  |> result.unwrap("")
}

// --- Tables ------------------------------------------------------------------

/// A GitHub-style table, with the first row as its header. Rows with no text
/// are left out, and rows with fewer cells than the widest are padded with
/// empty cells.
///
fn table(element: Element) -> String {
  let rows =
    table_rows(element)
    |> list.map(fn(row) {
      scream.children(row)
      |> list.filter(fn(cell) {
        let tag = scream.tag(cell)
        tag == "td" || tag == "th"
      })
      |> list.map(table_cell)
    })
    |> list.filter(fn(cells) { list.any(cells, fn(cell) { cell != "" }) })
  let width =
    list.fold(rows, 0, fn(width, row) { int.max(width, list.length(row)) })
  let pad = fn(row: List(String)) {
    list.append(row, list.repeat("", width - list.length(row)))
  }
  let line = fn(cells: List(String)) {
    "| " <> string.join(cells, " | ") <> " |"
  }
  case rows {
    [] -> ""
    [header, ..body] ->
      [
        line(pad(header)),
        line(list.repeat("---", width)),
        ..list.map(body, fn(row) { line(pad(row)) })
      ]
      |> string.join("\n")
  }
}

/// The table's rows, directly inside it or inside its `thead`, `tbody` and
/// `tfoot`, but not those of a table nested in a cell.
///
fn table_rows(table: Element) -> List(Element) {
  scream.children(table)
  |> list.flat_map(fn(child) {
    case scream.tag(child) {
      "tr" -> [child]
      "thead" | "tbody" | "tfoot" ->
        scream.children(child)
        |> list.filter(fn(row) { scream.tag(row) == "tr" })
      _ -> []
    }
  })
}

fn table_cell(cell: Element) -> String {
  clean_inline(inline(cell))
  |> string.replace(line_break, " ")
  |> string.replace("|", "\\|")
}
