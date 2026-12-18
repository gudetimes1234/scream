# Firecrawl-style features for scream

Firecrawl turns websites into clean data with four features:

- **scrape**: one page to clean markdown, plus its metadata and links;
- **map**: list a site's URLs, from its sitemap and its links;
- **crawl**: follow same-site links from a start URL, with limits, honoring robots.txt;
- **extract**: structured data pulled out by an LLM.

scream already parses HTML and XML, selects with CSS and fetches politely. This document plans
the pieces that bring it closer to Firecrawl, as a library rather than a service: no JavaScript
rendering, no screenshots, no LLM calls.

## Milestone 1: scrape (tsk T363)

- `scream.contents(element)`: the element's children in order, text and elements interleaved.
  Markdown needs this; `children` drops text and `own_text` drops elements.
- `scream/markdown`:
  - `to_markdown(element)`: headings, paragraphs, lists (nested, numbered), block quotes,
    code blocks with their language, rules, line breaks, GFM tables, emphasis, inline code,
    links and images. Scripts, styles, forms, navigation and hidden elements are left out.
  - `main_content(document)`: the page's main content (`main`, `article`, `[role=main]`,
    `#content`, `.content`, else `body`), Firecrawl's `onlyMainContent` kept simple.
- `scream/page`:
  - `metadata(document)`: title, description, language, canonical URL, image and site name,
    from the head and Open Graph tags.
  - `links(document, base_url)`: every link, made absolute (honoring `<base href>`), without
    fragments, `javascript:` or `mailto:` links, and without duplicates.

The base URL is an argument because `fetch.Response.url` is the URL asked for, not the one a
redirect ended at.

## Milestone 2: map

- robots.txt: done in milestone 3 (`scream/robots`); `robots.sitemaps` gives the start points.
- Sitemaps: `urlset` and `sitemapindex` through `parse_xml`, gzip-free first.
- URL normalizing: lowercase scheme and host, drop default ports and fragments, so the same
  page is listed once.

## Milestone 3: focused crawl (tsk T368)

Firecrawl has no loop where a model judges fetched pages and that judgment changes what is
fetched next: its Agent browses on its own with a closed model, crawl's `prompt` sets options
once before the crawl, and its deep-research guide leaves the loop to you. scream's crawl
makes that loop the API.

- `scream/crawl`: a priority queue of URLs. `run` hands each fetched page, with the links it
  could still follow, to a `visit` callback that returns `Follow` (URL and priority) or `Stop`.
  `follow_all` is plain breadth-first. Limits on pages and depth, a scope function, robots.txt
  read once per site and honored.
- `scream/robots`: RFC 9309 parsing and matching.
- `scream/fetch` follows redirects itself, so `Response.url` is the page's real URL.
- scream knows nothing about models. `examples/focused_crawl` shows Jev as the judge: one
  request per page (on topic? a hub? each link worth following?) and a decision table in code.
