# Changelog

## Unreleased

- `scream/markdown`: `to_markdown(element)` turns a page, or any part of it, into Markdown:
  headings, paragraphs, nested and numbered lists, block quotes, fenced code blocks with their
  language, rules, line breaks, GitHub-style tables, emphasis, strikethrough, inline code,
  links and images. Scripts, styles, forms, navigation, frames and hidden elements are left
  out, whitespace is collapsed as a browser shows it (except in `pre`), and text that Markdown
  would read as markup is escaped. `main_content(document)` picks the page's `main`,
  `[role=main]`, only `article`, `#content` or `.content`, else `body`.
- `scream/page`: `metadata(document)` reads the title, description, language, canonical URL,
  image and site name from the head and Open Graph tags. `links(document, page_url)` lists
  every link as a `Link(url, text)`: the URL absolute `http` or `https`, resolved against
  `<base href>` or the page's URL, without fragments or duplicates; the text the anchor's,
  else an image's `alt`, else its `title`.
- `scream/crawl`: `run(crawler, from: state, with: visit)` fetches pages best link first.
  `visit` gets each page with the links it could still follow and returns `Follow` with a
  priority per link, or `Stop`. Limits with `with_limit` and `with_max_depth`, bounds with
  `with_scope` (default: the start URLs' hosts). `follow_all` gives a breadth-first crawl.
  robots.txt is read once per site and honored, `Crawl-delay` included.
- `scream/robots`: `parse`, `from_response` and `allowed` per RFC 9309 (groups by product
  token, longest match, `Allow` wins ties, `*` and `$`), plus `crawl_delay` and `sitemaps`.
- `scream/fetch` follows redirects itself, up to 5, and `Response.url` is now the URL the body
  came from, not the one asked for. `fetch.user_agent` and `fetch.delay` read a fetcher's
  settings.
- `examples/focused_crawl`: a crawl steered by Jev. On sba.gov, toward mentor-protégé
  programs, it kept 5 of 28 pages as on topic where breadth-first kept 1 of 30.
- `scream.contents(element)`: what is directly inside an element, text and elements together,
  in document order.
- These are steps 1 and 3 of `docs/prd/firecrawl.md`; the sitemap reader (step 2) follows.

## 0.4.0 (2026-12-05)

- `scream/selector`: build selectors in code instead of CSS strings, after `lustre/dev/query`.
  Parts (`tag`, `id`, `class`, `has_attribute`, `attribute` and the `~= ^= $= *=` forms,
  `first_child`, `last_child`, `nth_child`, `not`, `any`) join with `and`; `element`,
  `child`, `descendant`, `adjacent`, `sibling` and `or` make a `Selector` for `select_with`,
  `select_one_with` and `matches_with`. `to_string` prints it as CSS that `compile` reads back
  as the same selector. `scream.Selector` is now an alias for `scream/selector.Selector`.
- CSS strings accept a backslash before a character in a name, so `dc\:creator` selects the
  tag `dc:creator`.
- Compiled selectors: `compile(css)` reads a CSS selector once (the only error is
  `InvalidSelector`), and `select_with`, `select_one_with` and `matches_with` use it on any
  number of elements. `select_one_with` returns `Error(Nil)` when nothing matches. `select`,
  `select_one` and `matches` are unchanged.
- Faster parsing and selecting, with no change in results. The parser's builder writes each node
  once and copies its strings into small binaries of their own; the matcher no longer lowercases
  names or re-splits the class attribute on every test; `select` walks the tree once, carrying
  each element's position, and `select_one` stops at the first match. Medians from the
  benchmark, on a generated table page of 10,000 rows, before and after:
  - `parse`: 1072 ms to 304 ms.
  - `select` with `tr:nth-child(2n+1)` (5,000 matches): 2371 ms to 46 ms.
  - `select` with `.price` (10,000 matches): 258 ms to 59 ms.
  - `select_one` with `#early-mark`, an element in the third row: 44.6 ms to 0.05 ms.
  - `select_one(row, ".price")` on each of the 10,000 rows: 206 ms to 64 ms, and 46 ms with
    `.price` compiled once and `select_one_with`.
- The benchmark is in the repository: `gleam run -m scream_bench` (about a minute; it generates
  its own pages, so it needs no network).

## 0.3.0 (2026-12-04)

- `parse` and `parse_xml` are 2 to 3 times faster on large pages (a 415 KB Wikipedia page:
  91 ms to 31 ms in the benchmark). Building the tree kept every node alive, so the garbage
  collector copied the growing tree again and again. Both now raise the calling process's
  minimum heap size to one word per byte of input for the duration of the parse, then put it
  back. No API change.

## 0.3.0-rc.1 (2026-12-01)

- `fetch.with_retry_on(statuses)`: retry on extra statuses as if they were 429, for servers
  that say "slow down" some other way (Arctic Shift answers 422).
- Fetchers honor `x-ratelimit-reset` (as Reddit and Arctic Shift send it, including decimal
  seconds like `"53.0"`) when `Retry-After` is absent.
- `examples/collector`: a small app that collects Hacker News posts incrementally and
  politely.
- Added the Apache-2.0 `LICENSE` file that `gleam.toml` already declared, and this changelog.

## 0.2.0 (2026-11-29)

- Reading a document: `root`, `tag`, `attribute`, `attributes`, `text` and `own_text`.
- Navigation: `parent`, `children`, `next_sibling`, `previous_sibling`, `ancestors` and
  `descendants`.
- CSS selectors: `select`, `select_one` and `matches`, covering types, `#id`, `.class`,
  attribute selectors, the four combinators, `,` groups, `:first-child`, `:last-child`,
  `:nth-child()` and `:not()`.
- `parse_xml` for RSS, Atom and other XML.
- `scream/fetch`, a polite fetcher: your User-Agent, a delay between requests, and retries
  that honor `Retry-After`.

The git tag `v0.1.2` points at the same commit as `v0.2.0`; 0.1.2 was never published.

## 0.1.0 (2026-11-29)

- `parse` turns HTML into a `Document`.
