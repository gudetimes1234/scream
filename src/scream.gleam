//// Web scraping for Gleam.
////
//// Turn HTML into a `Document` with `parse` (or XML, such as an RSS or Atom
//// feed, with `parse_xml`), then find what you want with CSS selectors and
//// read it out:
////
//// ```gleam
//// let assert Ok(document) =
////   scream.parse("<ul><li class=\"post\">Teaming on a cleaning bid</li></ul>")
//// let assert Ok(posts) = scream.select(scream.root(document), "li.post")
//// list.map(posts, scream.text)
//// // -> ["Teaming on a cleaning bid"]
//// ```
////
//// To download pages politely, see `scream/fetch`.
////

import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/string_tree.{type StringTree}
import htmgrrrl.{type SaxEvent}
import scream/internal/selector.{
  type Combinator, type Complex, type Compound, type Operator, type Simple,
}

/// A parsed HTML or XML document.
///
pub opaque type Document {
  Document(nodes: Dict(Int, Node), root: Int)
}

/// One element in a `Document`: the document plus where you are in it.
///
pub opaque type Element {
  Element(document: Document, id: Int)
}

type Node {
  Node(
    tag: String,
    attributes: List(#(String, String)),
    parent: Option(Int),
    children: List(Child),
  )
}

type Child {
  ElementChild(id: Int)
  TextChild(content: String)
}

/// The state `parse` carries from one SAX event to the next.
///
/// `open` is the stack of elements we're inside, innermost first. Each node's
/// `children` are kept newest first while it is open, and put back in order
/// when it closes.
///
type Builder {
  Builder(nodes: Dict(Int, Node), open: List(Int), next_id: Int)
}

/// Parse an HTML string into a `Document`.
///
/// HTML is parsed the way browsers do it, so missing `html`, `head` and
/// `body` elements are filled in: the root is always `html`.
///
/// Returns an error if the HTML can't be parsed or holds no elements.
///
pub fn parse(html: String) -> Result(Document, Nil) {
  use <- with_heap_for(html)
  let start = Builder(nodes: dict.new(), open: [], next_id: 0)
  finish(htmgrrrl.sax(html, start, handle_event))
}

/// Parse an XML string, such as an RSS or Atom feed, into a `Document`.
///
/// Element and attribute names are stored without their namespace prefix, so
/// `<media:thumbnail>` is selected as `thumbnail`. Documents that declare
/// entities are refused, and external entities are never loaded.
///
/// Feeds often carry HTML as escaped text (Atom's `<content type="html">`,
/// RSS's `<description>`). `text` gives you that HTML back as a string, ready
/// for `parse`:
///
/// ```gleam
/// let assert Ok(feed) = scream.parse_xml(atom)
/// let assert Ok(content) = scream.select_one(scream.root(feed), "entry content")
/// let assert Ok(body) = scream.parse(scream.text(content))
/// ```
///
/// Returns an error if the XML is malformed.
///
pub fn parse_xml(xml: String) -> Result(Document, Nil) {
  use <- with_heap_for(xml)
  let start = Builder(nodes: dict.new(), open: [], next_id: 0)
  finish(sax_xml(xml, start, handle_event))
}

/// Run `f` with the heap presized for parsing `input`, so the collector
/// doesn't copy the growing tree over and over. See `scream_ffi.erl`.
///
@external(erlang, "scream_ffi", "with_heap_for")
fn with_heap_for(input: String, f: fn() -> a) -> a

@external(erlang, "scream_ffi", "sax_xml")
fn sax_xml(
  xml: String,
  state: state,
  handle: fn(state, Int, SaxEvent) -> state,
) -> Result(state, Nil)

fn finish(result: Result(Builder, Nil)) -> Result(Document, Nil) {
  case result {
    Ok(Builder(nodes:, ..)) ->
      case dict.has_key(nodes, 0) {
        True -> Ok(Document(nodes:, root: 0))
        False -> Error(Nil)
      }
    Error(Nil) -> Error(Nil)
  }
}

fn handle_event(builder: Builder, _line: Int, event: SaxEvent) -> Builder {
  case event {
    htmgrrrl.StartElement(local_name:, attributes:, ..) ->
      open_element(builder, local_name, attributes)
    htmgrrrl.EndElement(..) -> close_element(builder)
    htmgrrrl.Characters(content) -> add_text(builder, content)
    _ -> builder
  }
}

fn open_element(
  builder: Builder,
  tag: String,
  attributes: List(htmgrrrl.Attribute),
) -> Builder {
  let Builder(nodes:, open:, next_id: id) = builder
  let parent = case open {
    [parent, ..] -> Some(parent)
    [] -> None
  }
  let attributes =
    list.map(attributes, fn(attribute) { #(attribute.name, attribute.value) })
  let node = Node(tag:, attributes:, parent:, children: [])
  let nodes = case parent {
    Some(parent) -> add_child(nodes, parent, ElementChild(id))
    None -> nodes
  }
  Builder(
    nodes: dict.insert(nodes, id, node),
    open: [id, ..open],
    next_id: id + 1,
  )
}

fn close_element(builder: Builder) -> Builder {
  case builder.open {
    [id, ..rest] -> {
      let nodes =
        dict.upsert(builder.nodes, id, fn(node) {
          let assert Some(node) = node
          Node(..node, children: list.reverse(node.children))
        })
      Builder(..builder, nodes:, open: rest)
    }
    [] -> builder
  }
}

fn add_text(builder: Builder, content: String) -> Builder {
  case builder.open {
    [id, ..] ->
      Builder(
        ..builder,
        nodes: add_child(builder.nodes, id, TextChild(content)),
      )
    [] -> builder
  }
}

fn add_child(
  nodes: Dict(Int, Node),
  parent: Int,
  child: Child,
) -> Dict(Int, Node) {
  dict.upsert(nodes, parent, fn(node) {
    let assert Some(node) = node
    Node(..node, children: [child, ..node.children])
  })
}

// --- Navigation --------------------------------------------------------------

/// The document's outermost element. For HTML this is always `html`.
///
pub fn root(document: Document) -> Element {
  Element(document:, id: document.root)
}

/// The element's tag name, such as `"div"`, without any namespace prefix.
///
pub fn tag(element: Element) -> String {
  node(element).tag
}

/// The value of one attribute, if the element has it.
///
pub fn attribute(element: Element, name: String) -> Result(String, Nil) {
  node_attribute(node(element), name)
}

/// All of the element's attributes, in the order they were written.
///
pub fn attributes(element: Element) -> List(#(String, String)) {
  node(element).attributes
}

/// The element this one is inside, or an error for the root.
///
pub fn parent(element: Element) -> Result(Element, Nil) {
  case node(element).parent {
    Some(id) -> Ok(Element(..element, id:))
    None -> Error(Nil)
  }
}

/// The elements directly inside this one, in document order. Text is not
/// included: use `text` or `own_text` for that.
///
pub fn children(element: Element) -> List(Element) {
  child_ids(element.document, element.id)
  |> list.map(fn(id) { Element(..element, id:) })
}

/// The element right after this one under the same parent.
///
pub fn next_sibling(element: Element) -> Result(Element, Nil) {
  let #(_before, after) = siblings(element.document, element.id)
  list.first(after) |> result.map(fn(id) { Element(..element, id:) })
}

/// The element right before this one under the same parent.
///
pub fn previous_sibling(element: Element) -> Result(Element, Nil) {
  let #(before, _after) = siblings(element.document, element.id)
  list.first(before) |> result.map(fn(id) { Element(..element, id:) })
}

/// The elements this one is inside, nearest first, ending with the root.
///
pub fn ancestors(element: Element) -> List(Element) {
  ancestor_ids(element.document, element.id, [])
  |> list.reverse
  |> list.map(fn(id) { Element(..element, id:) })
}

/// Every element inside this one, at any depth, in document order.
///
pub fn descendants(element: Element) -> List(Element) {
  descendant_ids(element.document, element.id)
  |> list.map(fn(id) { Element(..element, id:) })
}

// --- Text --------------------------------------------------------------------

/// All the text inside the element, at any depth, joined in document order.
///
/// Whitespace is kept as written; trim or collapse it as you need.
///
pub fn text(element: Element) -> String {
  collect_text(element.document, node(element).children, string_tree.new())
  |> string_tree.to_string
}

/// Only the text directly inside the element, not inside its children.
///
pub fn own_text(element: Element) -> String {
  node(element).children
  |> list.filter_map(fn(child) {
    case child {
      TextChild(content) -> Ok(content)
      ElementChild(_) -> Error(Nil)
    }
  })
  |> string.concat
}

fn collect_text(
  document: Document,
  children: List(Child),
  acc: StringTree,
) -> StringTree {
  case children {
    [] -> acc
    [TextChild(content), ..rest] ->
      collect_text(document, rest, string_tree.append(acc, content))
    [ElementChild(id), ..rest] -> {
      let acc = collect_text(document, get(document, id).children, acc)
      collect_text(document, rest, acc)
    }
  }
}

// --- Selectors ---------------------------------------------------------------

/// Why `select` or `select_one` found nothing.
///
pub type SelectorError {
  /// The selector couldn't be read; `reason` says where it went wrong.
  InvalidSelector(selector: String, reason: String)
  /// `select_one` found no matching element.
  NoMatch
}

/// Find every element inside `element` that matches a CSS selector, in
/// document order. The element itself is never included, but the selector
/// may refer to its ancestors (`"feed > entry"` works from the feed's root).
///
/// Supported: type (`li`), `*`, `#id`, `.class`, attributes (`[href]`,
/// `[rel=alternate]`, `~=`, `^=`, `$=`, `*=`), compound selectors (`a.post`),
/// the descendant, `>`, `+` and `~` combinators, groups with `,`, and
/// `:first-child`, `:last-child`, `:nth-child(an+b)` and `:not(...)`.
///
/// Tag and attribute names match regardless of case; values are exact.
///
pub fn select(
  element: Element,
  css: String,
) -> Result(List(Element), SelectorError) {
  use complexes <- result.map(compile(css))
  descendant_ids(element.document, element.id)
  |> list.filter(fn(id) {
    list.any(complexes, matches_complex(element.document, id, _))
  })
  |> list.map(fn(id) { Element(..element, id:) })
}

/// Like `select`, but only the first match.
///
pub fn select_one(
  element: Element,
  css: String,
) -> Result(Element, SelectorError) {
  use complexes <- result.try(compile(css))
  descendant_ids(element.document, element.id)
  |> list.find(fn(id) {
    list.any(complexes, matches_complex(element.document, id, _))
  })
  |> result.map(fn(id) { Element(..element, id:) })
  |> result.replace_error(NoMatch)
}

/// Whether the element itself matches a CSS selector.
///
pub fn matches(element: Element, css: String) -> Result(Bool, SelectorError) {
  use complexes <- result.map(compile(css))
  list.any(complexes, matches_complex(element.document, element.id, _))
}

fn compile(css: String) -> Result(List(Complex), SelectorError) {
  selector.parse(css)
  |> result.map_error(fn(reason) { InvalidSelector(selector: css, reason:) })
}

fn matches_complex(document: Document, id: Int, complex: Complex) -> Bool {
  matches_compound(document, id, complex.subject)
  && matches_rest(document, id, complex.rest)
}

fn matches_rest(
  document: Document,
  id: Int,
  rest: List(#(Combinator, Compound)),
) -> Bool {
  case rest {
    [] -> True
    [#(combinator, compound), ..rest] -> {
      let candidates = case combinator {
        selector.Child ->
          case get(document, id).parent {
            Some(parent) -> [parent]
            None -> []
          }
        selector.Descendant -> ancestor_ids(document, id, []) |> list.reverse
        selector.Adjacent -> siblings(document, id).0 |> list.take(1)
        selector.Sibling -> siblings(document, id).0
      }
      list.any(candidates, fn(candidate) {
        matches_compound(document, candidate, compound)
        && matches_rest(document, candidate, rest)
      })
    }
  }
}

fn matches_compound(document: Document, id: Int, compound: Compound) -> Bool {
  let node = get(document, id)
  let tag_matches = case compound.tag {
    None -> True
    Some(tag) -> string.lowercase(tag) == string.lowercase(node.tag)
  }
  tag_matches
  && list.all(compound.simples, matches_simple(document, id, node, _))
}

fn matches_simple(
  document: Document,
  id: Int,
  node: Node,
  simple: Simple,
) -> Bool {
  case simple {
    selector.Id(value) -> node_attribute(node, "id") == Ok(value)
    selector.Class(value) ->
      case node_attribute(node, "class") {
        Ok(classes) -> list.contains(words(classes), value)
        Error(Nil) -> False
      }
    selector.Attribute(name, operator) ->
      case node_attribute(node, name) {
        Ok(found) -> matches_operator(found, operator)
        Error(Nil) -> False
      }
    selector.FirstChild -> previous_count(document, id) == 0
    selector.LastChild -> siblings(document, id).1 == []
    selector.NthChild(a, b) ->
      nth_matches(a, b, previous_count(document, id) + 1)
    selector.Not(inner) -> !matches_compound(document, id, inner)
  }
}

fn matches_operator(found: String, operator: Operator) -> Bool {
  case operator {
    selector.Exists -> True
    selector.Equals(value) -> found == value
    selector.Includes(value) -> list.contains(words(found), value)
    selector.Prefix(value) -> value != "" && string.starts_with(found, value)
    selector.Suffix(value) -> value != "" && string.ends_with(found, value)
    selector.Substring(value) -> value != "" && string.contains(found, value)
  }
}

/// Whether `position` (counting from 1) is `a * n + b` for some `n >= 0`.
fn nth_matches(a: Int, b: Int, position: Int) -> Bool {
  case a {
    0 -> position == b
    _ -> {
      let offset = position - b
      offset % a == 0 && offset / a >= 0
    }
  }
}

fn words(text: String) -> List(String) {
  text
  |> string.replace("\t", " ")
  |> string.replace("\n", " ")
  |> string.replace("\r", " ")
  |> string.split(" ")
  |> list.filter(fn(word) { word != "" })
}

// --- Tree helpers ------------------------------------------------------------

/// Every `Element` points at a node that exists: ids only come from the tree.
fn get(document: Document, id: Int) -> Node {
  let assert Ok(node) = dict.get(document.nodes, id)
  node
}

fn node(element: Element) -> Node {
  get(element.document, element.id)
}

fn node_attribute(node: Node, name: String) -> Result(String, Nil) {
  let name = string.lowercase(name)
  list.find(node.attributes, fn(pair) { string.lowercase(pair.0) == name })
  |> result.map(fn(pair) { pair.1 })
}

fn child_ids(document: Document, id: Int) -> List(Int) {
  list.filter_map(get(document, id).children, fn(child) {
    case child {
      ElementChild(id) -> Ok(id)
      TextChild(_) -> Error(Nil)
    }
  })
}

/// The element siblings before `id` (nearest first) and after it (nearest
/// first). The root has none.
fn siblings(document: Document, id: Int) -> #(List(Int), List(Int)) {
  case get(document, id).parent {
    None -> #([], [])
    Some(parent) -> split_at(child_ids(document, parent), id, [])
  }
}

fn split_at(
  ids: List(Int),
  id: Int,
  before: List(Int),
) -> #(List(Int), List(Int)) {
  case ids {
    [] -> #(before, [])
    [first, ..rest] if first == id -> #(before, rest)
    [first, ..rest] -> split_at(rest, id, [first, ..before])
  }
}

fn previous_count(document: Document, id: Int) -> Int {
  list.length(siblings(document, id).0)
}

/// Ancestors of `id`, root first (built by prepending while walking up).
fn ancestor_ids(document: Document, id: Int, acc: List(Int)) -> List(Int) {
  case get(document, id).parent {
    Some(parent) -> ancestor_ids(document, parent, [parent, ..acc])
    None -> acc
  }
}

/// Every element below `id`, in document order.
fn descendant_ids(document: Document, id: Int) -> List(Int) {
  collect_ids(document, child_ids(document, id), [])
  |> list.reverse
}

/// Pre-order walk: each id, then everything under it, then its later siblings.
/// The accumulator is newest first.
fn collect_ids(
  document: Document,
  ids: List(Int),
  acc: List(Int),
) -> List(Int) {
  case ids {
    [] -> acc
    [id, ..rest] -> {
      let acc = collect_ids(document, child_ids(document, id), [id, ..acc])
      collect_ids(document, rest, acc)
    }
  }
}
