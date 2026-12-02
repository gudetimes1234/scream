# collector

A small scream example: collect Hacker News stories and comments that match a query, a
little more each run, without ever storing anything twice.

```sh
gleam run -- "web scraping"   # first run: the last 7 days
gleam run -- "web scraping"   # later runs: only what's new
gleam test
```

Run it from this directory. It writes `data/<yyyy-mm>.jsonl` (one item per line) and keeps a
cursor per query in `data/state.json`.

## What it shows

- **A polite fetcher** (`collector.fetcher`):
  - `fetch.new` with a User-Agent that says who you are;
  - `with_delay` between requests;
  - `with_retries`, honoring `Retry-After` and `x-ratelimit-reset`;
  - `with_retry_on` for extra "slow down" statuses;
  - `with_max_wait` to cap how long any one wait lasts.
- **A JSON API:** `fetch.get`, then decoding `response.body` with `gleam_json`
  (`collector/hn.gleam`).
- **HTML to text:** HN bodies are HTML fragments; `scream.parse` and `scream.text` turn them
  into plain text (`hn.html_text`).
- **Incremental collection:** each request narrows a time window instead of paging, because
  Algolia stops at 1000 hits. Items are appended by month and deduped by id
  (`collector/store.gleam`). The cursor only moves when a run finishes cleanly, so a failed
  run is simply repeated next time.

Building needs rebar3 on your PATH, for scream's HTML parser.
