//// Parses the CSS selector subset scream supports into a small AST. Matching
//// lives in `scream`, where the document's internals are visible.

import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string

/// A selector group: an element matches if any of these match.
pub type Selector =
  List(Complex)

/// `a > b c` is stored right to left: the subject `c`, then `#(Descendant, b)`,
/// then `#(Child, a)`, each combinator relating a compound to the one before.
pub type Complex {
  Complex(subject: Compound, rest: List(#(Combinator, Compound)))
}

pub type Combinator {
  Descendant
  Child
  Adjacent
  Sibling
}

pub type Compound {
  Compound(tag: Option(String), simples: List(Simple))
}

pub type Simple {
  Id(String)
  Class(String)
  Attribute(name: String, operator: Operator)
  FirstChild
  LastChild
  NthChild(a: Int, b: Int)
  Not(Compound)
}

pub type Operator {
  Exists
  Equals(String)
  Includes(String)
  Prefix(String)
  Suffix(String)
  Substring(String)
}

pub fn parse(css: String) -> Result(Selector, String) {
  group(skip_ws(string.to_graphemes(css)), [])
}

fn group(chars: List(String), acc: List(Complex)) -> Result(Selector, String) {
  case complex(chars) {
    Error(reason) -> Error(reason)
    Ok(#(found, rest)) ->
      case skip_ws(rest) {
        [] -> Ok(list.reverse([found, ..acc]))
        [",", ..rest] -> group(skip_ws(rest), [found, ..acc])
        [c, ..] -> Error("unexpected \"" <> c <> "\"")
      }
  }
}

/// Reads compounds and combinators left to right, then flips them into the
/// right-to-left `Complex` shape.
fn complex(chars: List(String)) -> Result(#(Complex, List(String)), String) {
  case compound(chars) {
    Error(reason) -> Error(reason)
    Ok(#(first, rest)) -> complex_rest(rest, first, [])
  }
}

fn complex_rest(
  chars: List(String),
  current: Compound,
  left: List(#(Combinator, Compound)),
) -> Result(#(Complex, List(String)), String) {
  let trimmed = skip_ws(chars)
  let had_ws = trimmed != chars
  let combinator = case trimmed {
    [">", ..rest] -> Some(#(Child, skip_ws(rest)))
    ["+", ..rest] -> Some(#(Adjacent, skip_ws(rest)))
    ["~", ..rest] -> Some(#(Sibling, skip_ws(rest)))
    [] | [",", ..] -> None
    _ if had_ws -> Some(#(Descendant, trimmed))
    _ -> None
  }
  case combinator {
    None -> Ok(#(Complex(subject: current, rest: left), chars))
    Some(#(combinator, rest)) ->
      case compound(rest) {
        Error(reason) -> Error(reason)
        Ok(#(next, rest)) ->
          complex_rest(rest, next, [#(combinator, current), ..left])
      }
  }
}

fn compound(chars: List(String)) -> Result(#(Compound, List(String)), String) {
  let #(tag, rest) = case chars {
    ["*", ..rest] -> #(Some("*"), rest)
    _ ->
      case identifier(chars) {
        #("", rest) -> #(None, rest)
        #(name, rest) -> #(Some(string.lowercase(name)), rest)
      }
  }
  case simples(rest, []) {
    Error(reason) -> Error(reason)
    Ok(#([], _)) if tag == None ->
      case chars {
        [] -> Error("expected a selector")
        [c, ..] -> Error("unexpected \"" <> c <> "\"")
      }
    Ok(#(found, rest)) -> {
      let tag = case tag {
        Some("*") -> None
        _ -> tag
      }
      Ok(#(Compound(tag:, simples: found), rest))
    }
  }
}

fn simples(
  chars: List(String),
  acc: List(Simple),
) -> Result(#(List(Simple), List(String)), String) {
  case chars {
    ["#", ..rest] ->
      case identifier(rest) {
        #("", _) -> Error("expected an id after \"#\"")
        #(name, rest) -> simples(rest, [Id(name), ..acc])
      }
    [".", ..rest] ->
      case identifier(rest) {
        #("", _) -> Error("expected a class after \".\"")
        #(name, rest) -> simples(rest, [Class(name), ..acc])
      }
    ["[", ..rest] ->
      case attribute(skip_ws(rest)) {
        Error(reason) -> Error(reason)
        Ok(#(found, rest)) -> simples(rest, [found, ..acc])
      }
    [":", ..rest] ->
      case pseudo(rest) {
        Error(reason) -> Error(reason)
        Ok(#(found, rest)) -> simples(rest, [found, ..acc])
      }
    _ -> Ok(#(list.reverse(acc), chars))
  }
}

fn attribute(chars: List(String)) -> Result(#(Simple, List(String)), String) {
  case identifier(chars) {
    #("", _) -> Error("expected an attribute name after \"[\"")
    #(name, rest) -> {
      let rest = skip_ws(rest)
      let operator = case rest {
        ["]", ..] -> Ok(#(None, rest))
        ["=", ..rest] -> Ok(#(Some(Equals), rest))
        ["~", "=", ..rest] -> Ok(#(Some(Includes), rest))
        ["^", "=", ..rest] -> Ok(#(Some(Prefix), rest))
        ["$", "=", ..rest] -> Ok(#(Some(Suffix), rest))
        ["*", "=", ..rest] -> Ok(#(Some(Substring), rest))
        _ -> Error("expected \"]\" or an operator in [" <> name)
      }
      case operator {
        Error(reason) -> Error(reason)
        Ok(#(None, ["]", ..rest])) ->
          Ok(#(Attribute(string.lowercase(name), Exists), rest))
        Ok(#(None, _)) -> Error("expected \"]\"")
        Ok(#(Some(make), rest)) ->
          case value(skip_ws(rest)) {
            Error(reason) -> Error(reason)
            Ok(#(found, rest)) ->
              case skip_ws(rest) {
                ["]", ..rest] ->
                  Ok(#(Attribute(string.lowercase(name), make(found)), rest))
                _ -> Error("expected \"]\" after the value in [" <> name)
              }
          }
      }
    }
  }
}

fn value(chars: List(String)) -> Result(#(String, List(String)), String) {
  case chars {
    ["\"", ..rest] -> quoted(rest, "\"", [])
    ["'", ..rest] -> quoted(rest, "'", [])
    _ ->
      case identifier(chars) {
        #("", _) -> Error("expected a value")
        found -> Ok(found)
      }
  }
}

fn quoted(
  chars: List(String),
  quote: String,
  acc: List(String),
) -> Result(#(String, List(String)), String) {
  case chars {
    [] -> Error("unclosed " <> quote)
    ["\\", c, ..rest] -> quoted(rest, quote, [c, ..acc])
    [c, ..rest] if c == quote -> Ok(#(string.concat(list.reverse(acc)), rest))
    [c, ..rest] -> quoted(rest, quote, [c, ..acc])
  }
}

fn pseudo(chars: List(String)) -> Result(#(Simple, List(String)), String) {
  case identifier(chars) {
    #("first-child", rest) -> Ok(#(FirstChild, rest))
    #("last-child", rest) -> Ok(#(LastChild, rest))
    #("nth-child", ["(", ..rest]) ->
      case argument(rest, []) {
        Error(reason) -> Error(reason)
        Ok(#(inside, rest)) ->
          case nth(string.lowercase(string.replace(inside, " ", ""))) {
            Ok(#(a, b)) -> Ok(#(NthChild(a:, b:), rest))
            Error(Nil) -> Error("can't read :nth-child(" <> inside <> ")")
          }
      }
    #("not", ["(", ..rest]) ->
      case compound(skip_ws(rest)) {
        Error(reason) -> Error(reason)
        Ok(#(inner, rest)) ->
          case skip_ws(rest) {
            [")", ..rest] -> Ok(#(Not(inner), rest))
            _ -> Error(":not() takes one compound selector")
          }
      }
    #("", _) -> Error("expected a pseudo-class after \":\"")
    #(name, _) -> Error("unsupported pseudo-class :" <> name)
  }
}

fn argument(
  chars: List(String),
  acc: List(String),
) -> Result(#(String, List(String)), String) {
  case chars {
    [] -> Error("unclosed \"(\"")
    [")", ..rest] -> Ok(#(string.concat(list.reverse(acc)), rest))
    [c, ..rest] -> argument(rest, [c, ..acc])
  }
}

/// Reads `an+b` notation, already lowercased with spaces removed.
fn nth(text: String) -> Result(#(Int, Int), Nil) {
  case text {
    "odd" -> Ok(#(2, 1))
    "even" -> Ok(#(2, 0))
    _ ->
      case string.split_once(text, "n") {
        Error(Nil) -> int.parse(text) |> result_map(fn(b) { #(0, b) })
        Ok(#(a, b)) -> {
          let a = case a {
            "" | "+" -> Ok(1)
            "-" -> Ok(-1)
            _ -> int.parse(a)
          }
          let b = case b {
            "" -> Ok(0)
            "+" <> b -> int.parse(b)
            "-" <> b -> int.parse(b) |> result_map(int.negate)
            _ -> Error(Nil)
          }
          case a, b {
            Ok(a), Ok(b) -> Ok(#(a, b))
            _, _ -> Error(Nil)
          }
        }
      }
  }
}

fn result_map(result: Result(a, Nil), f: fn(a) -> b) -> Result(b, Nil) {
  case result {
    Ok(value) -> Ok(f(value))
    Error(Nil) -> Error(Nil)
  }
}

fn identifier(chars: List(String)) -> #(String, List(String)) {
  identifier_loop(chars, [])
}

fn identifier_loop(
  chars: List(String),
  acc: List(String),
) -> #(String, List(String)) {
  case chars {
    // A backslash takes the next character as part of the name, so names CSS
    // can't spell otherwise still read: `dc\:creator` is the tag `dc:creator`.
    ["\\", c, ..rest] -> identifier_loop(rest, [c, ..acc])
    [c, ..rest] ->
      case is_name_char(c) {
        True -> identifier_loop(rest, [c, ..acc])
        False -> #(string.concat(list.reverse(acc)), chars)
      }
    [] -> #(string.concat(list.reverse(acc)), chars)
  }
}

/// Whether `c` can appear in a name without a backslash before it.
pub fn is_name_char(c: String) -> Bool {
  case c {
    "-" | "_" -> True
    _ ->
      case string.to_utf_codepoints(c) {
        [point, ..] -> {
          let code = string.utf_codepoint_to_int(point)
          { code >= 48 && code <= 57 }
          || { code >= 65 && code <= 90 }
          || { code >= 97 && code <= 122 }
          || code >= 128
        }
        [] -> False
      }
  }
}

fn skip_ws(chars: List(String)) -> List(String) {
  case chars {
    [" ", ..rest] | ["\t", ..rest] | ["\n", ..rest] | ["\r", ..rest] ->
      skip_ws(rest)
    _ -> chars
  }
}
