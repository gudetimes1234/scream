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

- robots.txt: parse groups, `Allow`/`Disallow` with `*` and `$`, `Sitemap:` lines,
  `Crawl-delay`. (T345 also plans robots.txt support; do it once, in whichever lands first.)
- Sitemaps: `urlset` and `sitemapindex` through `parse_xml`, gzip-free first.
- URL normalizing: lowercase scheme and host, drop default ports and fragments, so the same
  page is listed once.

## Milestone 3: crawl

- Breadth-first from a start URL over same-site links, with `limit`, `max_depth`, and
  include/exclude path patterns, honoring robots.txt, through a `fetch.Fetcher` so delays and
  retries come for free.
- `scream/fetch` reports the final URL after redirects, so relative links resolve against
  the right page.
- Each page comes back as a scrape result (markdown, metadata, links).
