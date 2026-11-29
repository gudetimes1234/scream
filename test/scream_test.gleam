import gleeunit
import scream

pub fn main() -> Nil {
  gleeunit.main()
}

pub fn parse_document_test() {
  let html =
    "<html><body><h1 class=\"title\">Hi</h1><p>One <b>two</b></p></body></html>"
  assert scream.parse(html) != Error(Nil)
}

pub fn parse_fragment_test() {
  assert scream.parse("<p>just a paragraph</p>") != Error(Nil)
}
