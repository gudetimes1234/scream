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
import scream/selector as built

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
/// `open` is the stack of elements we're inside, innermost first. `done`
/// holds every element that has closed, as an id and its finished `Node`. No
/// node is written to a `Dict` until the end: `finish` builds the whole map
/// in one go, so each node is built exactly once.
///
type Builder {
  Builder(open: List(Frame), done: List(#(Int, Node)), next_id: Int)
}

/// An element that has started but not ended. Its `children` are kept newest
/// first, and put in document order when it closes.
///
/// An element is added to its parent's children when it closes, not when it
/// opens. That still keeps document order: while a child is open, every event
/// goes to it or deeper, so nothing can reach the parent between the child's
/// start and its end.
///
type Frame {
  Frame(
    id: Int,
    tag: String,
    attributes: List(#(String, String)),
    parent: Option(Int),
    children: List(Child),
  )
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
  let start = Builder(open: [], done: [], next_id: 0)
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
  let start = Builder(open: [], done: [], next_id: 0)
  finish(sax_xml(xml, start, handle_event))
}

@external(erlang, "scream_ffi", "lower_name")
fn lower_name(name: String) -> String

/// Whether `name` lowercased is `lower`. Names are kept as written and
/// compared this way when a selector is matched, rather than stored a second
/// time in lowercase: a copy of a document sent to another process would
/// carry both. See `scream_ffi.erl`.
@external(erlang, "scream_ffi", "same_name")
fn same_name(name: String, lower: String) -> Bool

/// The first attribute whose name lowercased is `lower`.
@external(erlang, "scream_ffi", "find_attribute")
fn find_attribute(
  attributes: List(#(String, String)),
  lower: String,
) -> Result(String, Nil)

@external(erlang, "scream_ffi", "has_word")
fn has_word(text: String, word: String) -> Bool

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
    Ok(builder) ->
      case close_all(builder) {
        // No element was ever opened.
        Builder(done: [], ..) -> Error(Nil)
        Builder(done:, ..) -> Ok(Document(nodes: dict.from_list(done), root: 0))
      }
    Error(Nil) -> Error(Nil)
  }
}

/// Close every element still open at the end of the input, innermost first.
///
fn close_all(builder: Builder) -> Builder {
  case builder.open {
    [] -> builder
    _ -> close_all(close_element(builder))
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
  let Builder(open:, next_id: id, ..) = builder
  let parent = case open {
    [Frame(id: parent, ..), ..] -> Some(parent)
    [] -> None
  }
  let attributes =
    list.map(attributes, fn(attribute) {
      #(compact(attribute.name), compact(attribute.value))
    })
  let frame = Frame(id:, tag: compact(tag), attributes:, parent:, children: [])
  Builder(..builder, open: [frame, ..open], next_id: id + 1)
}

fn close_element(builder: Builder) -> Builder {
  case builder.open {
    [Frame(id:, tag:, attributes:, parent:, children:), ..rest] -> {
      let node =
        Node(tag:, attributes:, parent:, children: list.reverse(children))
      let open = case rest {
        [parent, ..rest] -> [
          Frame(..parent, children: [ElementChild(id), ..parent.children]),
          ..rest
        ]
        [] -> []
      }
      Builder(..builder, open:, done: [#(id, node), ..builder.done])
    }
    [] -> builder
  }
}

fn add_text(builder: Builder, content: String) -> Builder {
  case builder.open {
    [frame, ..rest] ->
      Builder(..builder, open: [
        Frame(..frame, children: [TextChild(compact(content)), ..frame.children]),
        ..rest
      ])
    [] -> builder
  }
}

/// Copy a string the parser gave us into a fresh binary of its own.
///
/// htmerl hands over almost every tag name, attribute and text run as a
/// reference to an off-heap binary, even when it is two bytes long: each one
/// takes 8 words in the tree, and thousands of them make the collector run
/// far more often. A copy of 64 bytes or less is stored in the tree itself
/// in 3 to 10 words. On a 10,000-row table this shrinks the tree by 30% and
/// cuts the time spent collecting garbage during the parse by more than 80%.
///
@external(erlang, "binary", "copy")
fn compact(string: String) -> String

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
  node_attribute(node(element), lower_name(name))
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

/// One piece of what is directly inside an element: a child element or a run
/// of text.
///
pub type Content {
  ElementContent(Element)
  TextContent(String)
}

/// What is directly inside the element, text and elements together, in
/// document order. Use this when the order of text and markup matters, as
/// when turning a page into another format:
///
/// ```gleam
/// let assert Ok(document) = scream.parse("<p>One <b>two</b> three</p>")
/// let assert Ok(p) = scream.select_one(scream.root(document), "p")
/// scream.contents(p)
/// // -> [TextContent("One "), ElementContent(b), TextContent(" three")]
/// ```
///
pub fn contents(element: Element) -> List(Content) {
  node(element).children
  |> list.map(fn(child) {
    case child {
      ElementChild(id) -> ElementContent(Element(..element, id:))
      TextChild(content) -> TextContent(content)
    }
  })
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
/// may refer to it, its ancestors and their siblings (`"feed > entry"` works
/// from the feed's root, `"h1 + div p"` from the `div`).
///
/// Supported: type (`li`), `*`, `#id`, `.class`, attributes (`[href]`,
/// `[rel=alternate]`, `~=`, `^=`, `$=`, `*=`), compound selectors (`a.post`),
/// the descendant, `>`, `+` and `~` combinators, groups with `,`, and
/// `:first-child`, `:last-child`, `:nth-child(an+b)` and `:not(...)`.
///
/// Tag and attribute names match regardless of case; values are exact.
///
/// This reads the selector on every call. To run the same selector on many
/// elements (say `".price"` on each row of a table), read it once with
/// `compile` and use `select_with`.
///
pub fn select(
  element: Element,
  css: String,
) -> Result(List(Element), SelectorError) {
  use compiled <- result.map(compile(css))
  select_with(element, compiled)
}

/// Like `select`, but only the first match. The search stops there, so a
/// match near the top of a big page is found quickly.
///
pub fn select_one(
  element: Element,
  css: String,
) -> Result(Element, SelectorError) {
  use compiled <- result.try(compile(css))
  select_one_with(element, compiled)
  |> result.replace_error(NoMatch)
}

/// Whether the element itself matches a CSS selector.
///
pub fn matches(element: Element, css: String) -> Result(Bool, SelectorError) {
  use compiled <- result.map(compile(css))
  matches_with(element, compiled)
}

/// A selector ready to use on any number of elements: read once from CSS by
/// `compile`, or built in code with `scream/selector`.
///
pub type Selector =
  built.Selector

/// Read a CSS selector once, to use with `select_with`, `select_one_with`
/// and `matches_with`. It accepts what `select` does; the only error is
/// `InvalidSelector`, the same one `select` would return.
///
/// ```gleam
/// let assert Ok(price) = scream.compile(".price")
/// list.filter_map(rows, scream.select_one_with(_, price))
/// ```
///
pub fn compile(css: String) -> Result(Selector, SelectorError) {
  selector.parse(css)
  |> result.map(built.from_complexes)
  |> result.map_error(fn(reason) { InvalidSelector(selector: css, reason:) })
}

/// Like `select`, with a selector from `compile`.
///
pub fn select_with(element: Element, compiled: Selector) -> List(Element) {
  search(element, built.complexes(compiled), False)
  |> list.reverse
  |> list.map(fn(id) { Element(..element, id:) })
}

/// Like `select_one`, with a selector from `compile`. There is no selector
/// to get wrong here, so no match is plain `Error(Nil)`.
///
pub fn select_one_with(
  element: Element,
  compiled: Selector,
) -> Result(Element, Nil) {
  case search(element, built.complexes(compiled), True) {
    [id, ..] -> Ok(Element(..element, id:))
    [] -> Error(Nil)
  }
}

/// Like `matches`, with a selector from `compile`.
///
pub fn matches_with(element: Element, compiled: Selector) -> Bool {
  let complexes = built.complexes(compiled)
  let position = start_position(element.document, element.id, complexes)
  matches_any(element.document, position, complexes)
}

/// An element as the matcher sees it: its node and where it sits, which is
/// all a selector can ask about.
///
type Position {
  /// An element the walk in `select` reached. Its place is known for free on
  /// the way down: `index` among its parent's element children (from 1),
  /// whether it is the last of them, the element siblings `before` it
  /// (nearest first, shared with the next sibling's list) and its parent.
  Walked(
    id: Int,
    node: Node,
    index: Int,
    is_last: Bool,
    before: List(Position),
    parent: Position,
  )
  /// The element a search starts from, one of its ancestors, or a sibling of
  /// one of those. Its place among its siblings is worked out from the tree
  /// only if a selector asks for it, so starting a search costs nothing per
  /// sibling (a scraper may call `select_one` on each of 10,000 rows).
  /// `parent` is `None` for the root, and also when no part of the selector
  /// has a combinator, as nothing reads it then.
  Outer(id: Int, node: Node, parent: Option(Position))
}

/// The ids of the elements below `element` that match, newest first; with
/// `first_only`, only the first in document order.
///
fn search(
  element: Element,
  complexes: List(Complex),
  first_only: Bool,
) -> List(Int) {
  let Element(document:, id:) = element
  let start = start_position(document, id, complexes)
  walk(document, complexes, first_only, start.node.children, start, 1, [], [])
}

/// The position to start from. Its ancestors are only looked up when the
/// selector has a combinator that might reach them: one lookup per level.
///
fn start_position(
  document: Document,
  id: Int,
  complexes: List(Complex),
) -> Position {
  case list.any(complexes, fn(complex) { complex.rest != [] }) {
    True -> outer(document, id)
    False -> Outer(id:, node: get(document, id), parent: None)
  }
}

fn outer(document: Document, id: Int) -> Position {
  let node = get(document, id)
  let parent = case node.parent {
    Some(parent) -> Some(outer(document, parent))
    None -> None
  }
  Outer(id:, node:, parent:)
}

/// Walk `children` and everything below them in document order, testing
/// each element as it is reached. `parent` is their parent's position;
/// `index` and `before` describe the next element child. Returns the ids
/// that match, newest first; with `first_only`, stops at the first.
///
fn walk(
  document: Document,
  complexes: List(Complex),
  first_only: Bool,
  children: List(Child),
  parent: Position,
  index: Int,
  before: List(Position),
  found: List(Int),
) -> List(Int) {
  case children {
    [] -> found
    [TextChild(_), ..rest] ->
      walk(document, complexes, first_only, rest, parent, index, before, found)
    [ElementChild(id), ..rest] -> {
      let node = get(document, id)
      let is_last = no_element(rest)
      let position = Walked(id:, node:, index:, is_last:, before:, parent:)
      let found = case matches_any(document, position, complexes) {
        True -> [id, ..found]
        False -> found
      }
      case first_only, found {
        True, [_, ..] -> found
        _, _ -> {
          let found =
            walk(
              document,
              complexes,
              first_only,
              node.children,
              position,
              1,
              [],
              found,
            )
          case first_only, found {
            True, [_, ..] -> found
            _, _ ->
              walk(
                document,
                complexes,
                first_only,
                rest,
                parent,
                index + 1,
                [position, ..before],
                found,
              )
          }
        }
      }
    }
  }
}

/// Whether no element follows among these children.
fn no_element(children: List(Child)) -> Bool {
  case children {
    [] -> True
    [ElementChild(_), ..] -> False
    [TextChild(_), ..rest] -> no_element(rest)
  }
}

fn matches_any(
  document: Document,
  position: Position,
  complexes: List(Complex),
) -> Bool {
  case complexes {
    [] -> False
    [complex, ..rest] ->
      matches_here(document, position, complex.subject, complex.rest)
      || matches_any(document, position, rest)
  }
}

/// Whether `position` matches `compound`, and its surroundings match the
/// rest of the chain (right to left, as in `Complex`).
fn matches_here(
  document: Document,
  position: Position,
  compound: Compound,
  rest: List(#(Combinator, Compound)),
) -> Bool {
  matches_compound(document, position, compound)
  && matches_rest(document, position, rest)
}

fn matches_rest(
  document: Document,
  position: Position,
  rest: List(#(Combinator, Compound)),
) -> Bool {
  case rest {
    [] -> True
    [#(combinator, compound), ..rest] ->
      case combinator, position {
        selector.Child, Walked(parent:, ..)
        | selector.Child, Outer(parent: Some(parent), ..)
        -> matches_here(document, parent, compound, rest)
        selector.Child, Outer(parent: None, ..) -> False
        selector.Descendant, _ ->
          any_ancestor(document, position, compound, rest)
        selector.Adjacent, Walked(before: [previous, ..], ..) ->
          matches_here(document, previous, compound, rest)
        selector.Adjacent, Walked(before: [], ..) -> False
        selector.Adjacent, Outer(id:, parent:, ..) ->
          case siblings(document, id).0 {
            [previous, ..] ->
              matches_here(
                document,
                sibling(document, previous, parent),
                compound,
                rest,
              )
            [] -> False
          }
        selector.Sibling, Walked(before:, ..) ->
          list.any(before, matches_here(document, _, compound, rest))
        selector.Sibling, Outer(id:, parent:, ..) ->
          list.any(siblings(document, id).0, fn(id) {
            matches_here(
              document,
              sibling(document, id, parent),
              compound,
              rest,
            )
          })
      }
  }
}

/// Whether some ancestor of `position`, nearest first, matches `compound`
/// and the rest of the chain.
fn any_ancestor(
  document: Document,
  position: Position,
  compound: Compound,
  rest: List(#(Combinator, Compound)),
) -> Bool {
  case position {
    Walked(parent:, ..) | Outer(parent: Some(parent), ..) ->
      matches_here(document, parent, compound, rest)
      || any_ancestor(document, parent, compound, rest)
    Outer(parent: None, ..) -> False
  }
}

/// A sibling of an `Outer` position, which shares its parent.
fn sibling(document: Document, id: Int, parent: Option(Position)) -> Position {
  Outer(id:, node: get(document, id), parent:)
}

fn matches_compound(
  document: Document,
  position: Position,
  compound: Compound,
) -> Bool {
  let tag_matches = case compound.tag {
    None -> True
    Some(tag) -> same_name(position.node.tag, tag)
  }
  tag_matches
  && list.all(compound.simples, matches_simple(document, position, _))
}

fn matches_simple(
  document: Document,
  position: Position,
  simple: Simple,
) -> Bool {
  let node = position.node
  case simple {
    selector.Id(value) -> node_attribute(node, "id") == Ok(value)
    selector.Class(value) ->
      case node_attribute(node, "class") {
        Ok(classes) -> has_word(classes, value)
        Error(Nil) -> False
      }
    selector.Attribute(name, operator) ->
      case node_attribute(node, name) {
        Ok(found) -> matches_operator(found, operator)
        Error(Nil) -> False
      }
    selector.FirstChild -> index(document, position) == 1
    selector.LastChild ->
      case position {
        Walked(is_last:, ..) -> is_last
        Outer(id:, ..) -> siblings(document, id).1 == []
      }
    selector.NthChild(a, b) -> nth_matches(a, b, index(document, position))
    selector.Not(inner) -> !matches_compound(document, position, inner)
  }
}

/// The position's index among its parent's element children, from 1.
fn index(document: Document, position: Position) -> Int {
  case position {
    Walked(index:, ..) -> index
    Outer(id:, ..) -> previous_count(document, id) + 1
  }
}

fn matches_operator(found: String, operator: Operator) -> Bool {
  case operator {
    selector.Exists -> True
    selector.Equals(value) -> found == value
    selector.Includes(value) -> has_word(found, value)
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

// --- Tree helpers ------------------------------------------------------------

/// Every `Element` points at a node that exists: ids only come from the tree.
fn get(document: Document, id: Int) -> Node {
  let assert Ok(node) = dict.get(document.nodes, id)
  node
}

fn node(element: Element) -> Node {
  get(element.document, element.id)
}

/// `name` must already be lowercase.
fn node_attribute(node: Node, name: String) -> Result(String, Nil) {
  find_attribute(node.attributes, name)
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
