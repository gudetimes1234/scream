# Changelog

## Unreleased

- `parse` and `parse_xml` are 2 to 3 times faster on large pages (a 415 KB Wikipedia page:
  91 ms to 31 ms in the benchmark). Building the tree kept every node alive, so the garbage collector copied the
  growing tree again and again. Both now raise the calling process's minimum heap size to one
  word per byte of input for the duration of the parse, then put it back. No API change.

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
