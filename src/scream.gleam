//// Web scraping for Gleam. Start by turning HTML into a `Document` with
//// `parse`.

import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import htmgrrrl.{type SaxEvent}

/// A parsed HTML document.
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
/// Returns an error if the HTML can't be parsed or holds no elements.
///
pub fn parse(html: String) -> Result(Document, Nil) {
  let start = Builder(nodes: dict.new(), open: [], next_id: 0)
  case htmgrrrl.sax(html, start, handle_event) {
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
