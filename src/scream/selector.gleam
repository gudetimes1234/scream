//// Build selectors in Gleam code instead of writing CSS strings.
////
//// A selector built here can't fail to read, so there is no `Result` to
//// unwrap, and it works with `scream.select_with`, `select_one_with` and
//// `matches_with` exactly like one from `scream.compile`:
////
//// ```gleam
//// import scream
//// import scream/selector.{class, tag}
////
//// // The same as scream.compile("feed > entry a.external")
//// let links =
////   selector.element(tag("feed"))
////   |> selector.child(tag("entry"))
////   |> selector.descendant(tag("a") |> selector.and(class("external")))
////
//// scream.select_with(scream.root(document), links)
//// ```
////
//// The shape follows `lustre/dev/query`: a `Part` describes one element (a
//// tag, an id, classes, attributes, its position), `element` turns a part into
//// a `Selector`, and `child`, `descendant`, `adjacent` and `sibling` relate it
//// to the element before. `to_string` prints any selector back as CSS.
////
//// Names with characters CSS reserves just work: `tag("dc:creator")` here is
//// `dc\:creator` in a CSS string.
////

import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import scream/internal/selector.{
  type Combinator, type Complex, type Compound, type Operator, type Simple,
  Adjacent, Attribute, Child, Class, Complex, Compound, Descendant, Equals,
  Exists, FirstChild, Id, Includes, LastChild, Not, NthChild, Prefix, Sibling,
  Substring, Suffix,
}

/// A whole selector, ready to use with `scream.select_with`: one or more
/// chains of parts, like a CSS selector group.
///
pub opaque type Selector {
  Selector(complexes: List(Complex))
}

/// What one element must be: a tag, an id, classes, attributes or its
/// position, joined with `and`. Use it with `element`, `child` and the other
/// relations to make a `Selector`.
///
pub opaque type Part {
  Part(compound: Compound)
}

// --- Parts -------------------------------------------------------------------

/// Any element: CSS's `*`.
///
pub fn any() -> Part {
  Part(Compound(tag: None, simples: []))
}

/// An element with this tag. Tags match regardless of case.
///
pub fn tag(name: String) -> Part {
  case name {
    "" -> nothing()
    _ -> Part(Compound(tag: Some(string.lowercase(name)), simples: []))
  }
}

/// An element with this id: CSS's `#name`.
///
pub fn id(name: String) -> Part {
  case name {
    "" -> attribute("id", "")
    _ -> simple(Id(name))
  }
}

/// An element with this class among its classes: CSS's `.name`.
///
pub fn class(name: String) -> Part {
  case name {
    "" -> nothing()
    _ -> simple(Class(name))
  }
}

/// An element that has this attribute, whatever its value: `[name]`.
/// Attribute names match regardless of case.
///
pub fn has_attribute(name: String) -> Part {
  attribute_with(name, Exists)
}

/// An element whose attribute is exactly `value`: `[name="value"]`.
///
pub fn attribute(name: String, value: String) -> Part {
  attribute_with(name, Equals(value))
}

/// An element whose attribute, read as words separated by spaces, includes
/// `word`: `[name~="word"]`.
///
pub fn attribute_includes(name: String, word: String) -> Part {
  attribute_with(name, Includes(word))
}

/// An element whose attribute starts with `prefix`: `[name^="prefix"]`.
///
pub fn attribute_starts_with(name: String, prefix: String) -> Part {
  attribute_with(name, Prefix(prefix))
}

/// An element whose attribute ends with `suffix`: `[name$="suffix"]`.
///
pub fn attribute_ends_with(name: String, suffix: String) -> Part {
  attribute_with(name, Suffix(suffix))
}

/// An element whose attribute contains `text` anywhere: `[name*="text"]`.
///
pub fn attribute_contains(name: String, text: String) -> Part {
  attribute_with(name, Substring(text))
}

/// The first element among its parent's element children: `:first-child`.
///
pub fn first_child() -> Part {
  simple(FirstChild)
}

/// The last element among its parent's element children: `:last-child`.
///
pub fn last_child() -> Part {
  simple(LastChild)
}

/// An element whose position among its parent's element children, counting
/// from 1, is `a * n + b` for some `n` of 0 or more: `:nth-child(an+b)`.
/// `nth_child(2, 1)` is every odd one, `nth_child(0, 3)` only the third.
///
pub fn nth_child(a: Int, b: Int) -> Part {
  simple(NthChild(a:, b:))
}

/// An element that does not match `part`: `:not(part)`.
///
pub fn not(part: Part) -> Part {
  simple(Not(part.compound))
}

/// An element that matches both parts: `a.external` is
/// `tag("a") |> and(class("external"))`.
///
/// An element has one tag, so two different tags match nothing.
///
pub fn and(first: Part, second: Part) -> Part {
  let Compound(tag: first_tag, simples: first_simples) = first.compound
  let Compound(tag: second_tag, simples: second_simples) = second.compound
  let simples = list.append(first_simples, second_simples)
  case first_tag, second_tag {
    Some(first_tag), Some(second_tag) if first_tag != second_tag ->
      Part(Compound(tag: Some(first_tag), simples: [never(), ..simples]))
    Some(tag), _ | None, Some(tag) -> Part(Compound(tag: Some(tag), simples:))
    None, None -> Part(Compound(tag: None, simples:))
  }
}

fn simple(simple: Simple) -> Part {
  Part(Compound(tag: None, simples: [simple]))
}

fn attribute_with(name: String, operator: Operator) -> Part {
  case name {
    "" -> nothing()
    _ -> simple(Attribute(name: string.lowercase(name), operator:))
  }
}

/// A part no element matches, for names that can't exist (an empty tag or
/// class). It prints as `:not(*)`.
fn nothing() -> Part {
  simple(never())
}

fn never() -> Simple {
  Not(Compound(tag: None, simples: []))
}

// --- Selectors ---------------------------------------------------------------

/// Elements matching `part`, wherever they are.
///
pub fn element(matching part: Part) -> Selector {
  Selector([Complex(subject: part.compound, rest: [])])
}

/// Elements matching `part` whose parent matches `parent`: `parent > part`.
///
pub fn child(of parent: Selector, matching part: Part) -> Selector {
  relate(parent, Child, part)
}

/// Elements matching `part` anywhere inside an element matching `ancestor`:
/// `ancestor part`.
///
pub fn descendant(of ancestor: Selector, matching part: Part) -> Selector {
  relate(ancestor, Descendant, part)
}

/// Elements matching `part` that come straight after an element matching
/// `previous` under the same parent: `previous + part`.
///
pub fn adjacent(after previous: Selector, matching part: Part) -> Selector {
  relate(previous, Adjacent, part)
}

/// Elements matching `part` that come anywhere after an element matching
/// `previous` under the same parent: `previous ~ part`.
///
pub fn sibling(after previous: Selector, matching part: Part) -> Selector {
  relate(previous, Sibling, part)
}

/// Elements matching either selector: CSS's `,`. Matches come back once each,
/// in document order.
///
pub fn or(first: Selector, second: Selector) -> Selector {
  Selector(list.append(first.complexes, second.complexes))
}

/// Each chain in `before` gets `part` added on its right, so
/// `child(or(a, b), c)` is `a > c, b > c`.
fn relate(before: Selector, combinator: Combinator, part: Part) -> Selector {
  Selector(
    list.map(before.complexes, fn(complex) {
      Complex(subject: part.compound, rest: [
        #(combinator, complex.subject),
        ..complex.rest
      ])
    }),
  )
}

// --- Printing ----------------------------------------------------------------

/// The selector as CSS, for error messages, logs and snapshot tests.
/// `scream.compile` reads it back as the same selector: names CSS can't spell
/// directly get a backslash (`tag("dc:creator")` prints `dc\:creator`).
///
/// ```gleam
/// selector.element(tag("ul"))
/// |> selector.child(tag("li") |> selector.and(nth_child(2, 1)))
/// |> selector.to_string
/// // -> "ul > li:nth-child(2n+1)"
/// ```
///
pub fn to_string(selector: Selector) -> String {
  selector.complexes
  |> list.map(complex_to_string)
  |> string.join(", ")
}

fn complex_to_string(complex: Complex) -> String {
  // `rest` runs right to left, each combinator relating the compound beside
  // it to the one on its right; reversed, it prints left to right.
  let left =
    list.reverse(complex.rest)
    |> list.map(fn(pair) {
      compound_to_string(pair.1) <> combinator_to_string(pair.0)
    })
  string.concat(left) <> compound_to_string(complex.subject)
}

fn combinator_to_string(combinator: Combinator) -> String {
  case combinator {
    Descendant -> " "
    Child -> " > "
    Adjacent -> " + "
    Sibling -> " ~ "
  }
}

fn compound_to_string(compound: Compound) -> String {
  let tag = case compound.tag, compound.simples {
    Some(tag), _ -> escape(tag)
    None, [] -> "*"
    None, _ -> ""
  }
  tag <> string.concat(list.map(compound.simples, simple_to_string))
}

fn simple_to_string(simple: Simple) -> String {
  case simple {
    Id(name) -> "#" <> escape(name)
    Class(name) -> "." <> escape(name)
    Attribute(name:, operator:) ->
      "[" <> escape(name) <> operator_to_string(operator) <> "]"
    FirstChild -> ":first-child"
    LastChild -> ":last-child"
    NthChild(a:, b:) -> ":nth-child(" <> nth_to_string(a, b) <> ")"
    Not(inner) -> ":not(" <> compound_to_string(inner) <> ")"
  }
}

fn operator_to_string(operator: Operator) -> String {
  case operator {
    Exists -> ""
    Equals(value) -> "=" <> quote(value)
    Includes(value) -> "~=" <> quote(value)
    Prefix(value) -> "^=" <> quote(value)
    Suffix(value) -> "$=" <> quote(value)
    Substring(value) -> "*=" <> quote(value)
  }
}

fn nth_to_string(a: Int, b: Int) -> String {
  case a, b {
    0, _ -> int.to_string(b)
    _, 0 -> int.to_string(a) <> "n"
    _, _ if b > 0 -> int.to_string(a) <> "n+" <> int.to_string(b)
    _, _ -> int.to_string(a) <> "n-" <> int.to_string(int.negate(b))
  }
}

/// A name with a backslash before every character that would otherwise end it.
fn escape(name: String) -> String {
  string.to_graphemes(name)
  |> list.map(fn(c) {
    case selector.is_name_char(c) {
      True -> c
      False -> "\\" <> c
    }
  })
  |> string.concat
}

fn quote(value: String) -> String {
  let escaped =
    value
    |> string.replace("\\", "\\\\")
    |> string.replace("\"", "\\\"")
  "\"" <> escaped <> "\""
}

// --- For scream --------------------------------------------------------------

@internal
pub fn from_complexes(complexes: List(Complex)) -> Selector {
  Selector(complexes)
}

@internal
pub fn complexes(selector: Selector) -> List(Complex) {
  selector.complexes
}
