import scream
import scream/markdown

fn md(html: String) -> String {
  let assert Ok(document) = scream.parse(html)
  let assert Ok(body) = scream.select_one(scream.root(document), "body")
  markdown.to_markdown(body)
}

pub fn headings_and_paragraphs_test() {
  assert md("<h1>Title</h1><p>One\n   <b>two</b>  three</p><h3>Sub</h3>")
    == "# Title\n\nOne **two** three\n\n### Sub"
}

pub fn text_between_blocks_is_a_paragraph_test() {
  assert md("<div>Loose text<p>Para</p>tail <i>end</i></div>")
    == "Loose text\n\nPara\n\ntail *end*"
}

pub fn emphasis_stays_outside_spaces_test() {
  assert md("<p>a<b> bold </b>b<em>em</em></p>") == "a **bold** b*em*"
}

pub fn inline_code_test() {
  assert md("<p>Run <code>gleam  test</code> or <code>a`b</code></p>")
    == "Run `gleam test` or `` a`b ``"
}

pub fn links_and_images_test() {
  assert md(
      "<p><a href=\"/about\">About <b>us</b></a> <a href=\"/x\"></a>"
      <> "<a>plain</a> <img src=\"cat.png\" alt=\"A [cat]\">"
      <> "<a href=\"/a b\">spaced</a></p>",
    )
    == "[About **us**](/about) plain ![A \\[cat\\]](cat.png)[spaced](</a b>)"
}

pub fn line_breaks_test() {
  assert md("<p>one<br>two <br> three<br></p>") == "one  \ntwo  \nthree"
}

pub fn unordered_list_test() {
  assert md("<ul><li>One</li><li>Two <b>bold</b></li><li></li></ul>")
    == "- One\n- Two **bold**\n-"
}

pub fn ordered_list_with_start_test() {
  assert md("<ol start=\"3\"><li>Three</li><li>Four</li></ol>")
    == "3. Three\n4. Four"
}

pub fn nested_list_test() {
  assert md(
      "<ul><li>Fruit<ol><li>Apple</li><li>Pear</li></ol></li><li>Veg</li></ul>",
    )
    == "- Fruit\n  1. Apple\n  2. Pear\n- Veg"
}

pub fn blockquote_test() {
  assert md("<blockquote><p>One</p><p>Two</p></blockquote>")
    == "> One\n>\n> Two"
}

pub fn code_block_keeps_whitespace_test() {
  assert md(
      "<pre><code class=\"language-gleam\">fn main() {\n  io.println(\"*hi*\")\n}\n</code></pre>",
    )
    == "```gleam\nfn main() {\n  io.println(\"*hi*\")\n}\n```"
}

pub fn code_block_with_backticks_test() {
  assert md("<pre>a ``` b</pre>") == "````\na ``` b\n````"
}

pub fn rule_test() {
  assert md("<p>a</p><hr><p>b</p>") == "a\n\n---\n\nb"
}

pub fn table_test() {
  assert md(
      "<table><thead><tr><th>Name</th><th>Price</th></tr></thead>"
      <> "<tbody><tr><td>Tea</td><td>$1 | cheap</td></tr><tr><td></td><td> </td></tr><tr><td>Cake</td></tr></tbody></table>",
    )
    == "| Name | Price |\n| --- | --- |\n| Tea | $1 \\| cheap |\n| Cake |  |"
}

pub fn skipped_elements_test() {
  assert md(
      "<nav><a href=\"/\">Home</a></nav><script>alert(1)</script>"
      <> "<style>p{}</style><p>Kept</p><div hidden>secret</div>"
      <> "<span aria-hidden=\"true\">icon</span><form><button>Go</button></form>",
    )
    == "Kept"
}

pub fn escapes_text_test() {
  assert md("<p>2 * 3 = [six] snake_case</p>")
    == "2 \\* 3 = \\[six\\] snake\\_case"
}

pub fn escapes_line_starts_test() {
  assert md("<p># not a heading</p><p>- not a list</p><p>1. not a list</p>")
    == "\\# not a heading\n\n\\- not a list\n\n1\\. not a list"
}

pub fn to_markdown_on_an_inline_element_test() {
  let assert Ok(document) = scream.parse("<p>x <a href=\"/y\">why</a></p>")
  let assert Ok(link) = scream.select_one(scream.root(document), "a")
  assert markdown.to_markdown(link) == "[why](/y)"
}

fn main_of(html: String) -> String {
  let assert Ok(document) = scream.parse(html)
  markdown.main_content(document) |> markdown.to_markdown
}

pub fn main_content_prefers_main_test() {
  assert main_of(
      "<header>Site</header><main><p>Body</p></main><footer>Foot</footer>",
    )
    == "Body"
}

pub fn main_content_uses_a_single_article_test() {
  assert main_of("<div>Menu</div><article><h1>Post</h1></article>") == "# Post"
}

pub fn main_content_skips_several_articles_test() {
  assert main_of("<p>Intro</p><article>A</article><article>B</article>")
    == "Intro\n\nA\n\nB"
}

pub fn main_content_falls_back_to_body_test() {
  assert main_of("<p>Just this</p>") == "Just this"
}
