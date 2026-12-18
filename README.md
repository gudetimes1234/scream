# scream

[![Package Version](https://img.shields.io/hexpm/v/scream)](https://hex.pm/packages/scream)
[![Hex Docs](https://img.shields.io/badge/hex-docs-ffaff3)](https://scream.hexdocs.pm/)

Web scraping for Gleam, inspired by Scrapling: fetch pages politely, parse
HTML or XML, find what you want with CSS selectors, and read it out. The API
will change before 1.0.

```sh
gleam add scream
```

```gleam
import gleam/list
import scream
import scream/fetch

pub fn main() {
  // Say who you are: sites rate limit and block anonymous clients first.
  let fetcher = fetch.new("my-research-bot/1.0 (+https://example.com/bot)")

  // Feeds are XML. The fetcher waits between requests and backs off on 429.
  let assert Ok(response) =
    fetch.get(fetcher, "https://example.com/feed.atom")
  let assert Ok(feed) = scream.parse_xml(response.body)

  let assert Ok(titles) = scream.select(scream.root(feed), "entry > title")
  list.map(titles, scream.text)
}
```

- `scream.parse` / `scream.parse_xml` turn a string into a `Document`.
- `scream.select`, `select_one` and `matches` take CSS selectors: types,
  `#id`, `.class`, attribute selectors, the four combinators, `,` groups,
  `:first-child`, `:last-child`, `:nth-child()` and `:not()`.
- `root`, `parent`, `children`, `next_sibling`, `previous_sibling`,
  `ancestors` and `descendants` move around the tree; `tag`, `attribute`,
  `attributes`, `text` and `own_text` read from it; `contents` gives text and
  elements together, in order.
- `scream/fetch` makes GET requests with your User-Agent and headers, a delay
  between requests, redirects followed (`response.url` is where they ended), and retries on 429 and 503 that wait as long as
  `Retry-After` (or `x-ratelimit-reset`) asks. `with_retry_on` adds statuses a
  server uses to say "slow down"; `with_max_wait` caps any one wait. For JSON
  APIs, decode `response.body` with `gleam_json`.

## Compiled selectors

`select`, `select_one` and `matches` read the CSS string on every call. When
you run one selector on many elements, read it once with `compile`:

```gleam
let assert Ok(price) = scream.compile(".price")
let assert Ok(rows) = scream.select(scream.root(document), "tr")
list.filter_map(rows, fn(row) {
  result.map(scream.select_one_with(row, price), scream.text)
})
```

`select_with`, `select_one_with` and `matches_with` take the compiled selector
and return the same results as the string forms. To measure speed on your
machine, run `gleam run -m scream_bench`.

## Selectors in code

`scream/selector` builds the same selectors in Gleam, the way
`lustre/dev/query` does for views. There is no CSS to read, so nothing can go
wrong and there is no `Result`:

```gleam
import scream/selector.{class, tag}

// The same as scream.compile("article.post > h2 + p")
let summary =
  selector.element(tag("article") |> selector.and(class("post")))
  |> selector.child(tag("h2"))
  |> selector.adjacent(tag("p"))

scream.select_with(scream.root(document), summary)
selector.to_string(summary)
// -> "article.post > h2 + p"
```

It covers everything the CSS strings do. `to_string` prints CSS that
`compile` reads back as the same selector, which makes it useful in error
messages and test output.

## Pages to Markdown

`scream/markdown` turns a page into Markdown, ready for a language model or a
search index, and `scream/page` reads what the page says about itself and
where it links:

```gleam
import scream
import scream/fetch
import scream/markdown
import scream/page

let url = "https://example.com/blog/teaming"
let assert Ok(response) = fetch.get(fetcher, url)
let assert Ok(document) = scream.parse(response.body)

// The page's main content, without its header, navigation and footer.
markdown.main_content(document) |> markdown.to_markdown
// -> "# Teaming partners\n\nWe hold an **SDVOSB** cert. [Contact us](/contact)."

page.metadata(document)
// -> Metadata(title: Some("Teaming partners"), description: ..., language: Some("en"), ...)

page.links(document, response.url)
// -> [Link(url: "https://example.com/contact", text: "Contact us"), ...]
```

`to_markdown` keeps headings, paragraphs, lists, block quotes, code blocks,
tables, emphasis, links and images, and leaves out scripts, styles, forms,
navigation and hidden elements. `links` makes every link absolute, keeps its text, honors
`<base href>`, and drops fragments, duplicates and `mailto:` or
`javascript:` links.

## Crawling

`scream/crawl` fetches a page, asks your `visit` function which of its links
to follow and how much each is worth, and repeats, best link first, until a
page limit, a depth limit or your `Stop`. It reads each site's robots.txt once
and honors it (`scream/robots` is usable on its own), and waits at least the
`Crawl-delay` a site asks for.

```gleam
import scream/crawl

let #(pages, summary) =
  crawl.new(fetcher, ["https://example.com/docs/"])
  |> crawl.with_limit(30)
  |> crawl.run(from: [], with: fn(pages, page) {
    // Score the links however you like; higher is fetched sooner.
    let follow =
      list.filter_map(page.links, fn(link) {
        case string.contains(string.lowercase(link.text), "guide") {
          True -> Ok(#(link.url, 1.0))
          False -> Error(Nil)
        }
      })
    #([page.url, ..pages], crawl.Follow(follow))
  })
```

`crawl.follow_all` follows every link, breadth-first. For a crawl that a model
steers, see [`examples/focused_crawl`](examples/focused_crawl): Jev judges
each page and link against a goal, and a small decision table picks what to
follow.

## Examples

- [`examples/collector`](examples/collector): collect Hacker News stories and
  comments for a query, a little more each run, deduped, with a polite fetcher.
- [`examples/focused_crawl`](examples/focused_crawl): a crawl steered by Jev's
  judgments of each page and link, compared with plain breadth-first.

Further documentation can be found at <https://scream.hexdocs.pm/>.

## Development

scream runs on the Erlang target. Its HTML parser, htmerl, is built with
rebar3, so have rebar3 on your PATH.

```sh
gleam test  # Run the tests
```

Changes are listed in [CHANGELOG.md](CHANGELOG.md).
