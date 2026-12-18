# focused_crawl

A crawl that Jev steers. From a start URL, [Jev](https://typesafe.ai) judges
each page and each of its links against a goal, and code decides what to
follow: links that look likely to lead somewhere useful are fetched first, and
the rest are never fetched.

```sh
export TYPESAFE_API_KEY=...   # or put it in ~/.config/jev/env
gleam run -- "how a small business finds a mentor-protégé program" https://www.sba.gov/ --limit 30
gleam run -- "how a small business finds a mentor-protégé program" https://www.sba.gov/ --limit 30 --bfs
```

`--bfs` follows every link breadth-first instead and asks Jev only whether
each page is on topic, so the two runs can be compared.

- `src/focused_crawl/questions.gleam`: every question asked, and the state it
  is asked about. One request per page: is the page on topic, is it a hub,
  and, for each of its first 40 links, would someone after the goal expect
  that link to lead there.
- `src/focused_crawl/decide.gleam`: the decision table that turns Jev's
  probabilities into what to keep and what to follow, tested without Jev.
- `src/focused_crawl/jev.gleam`: a small client for TypeSafe's API, pinned to
  `jev-1.14.0`. A failed call stops the crawl; it is never read as "no".
- `scream/crawl` does the fetching, robots.txt and the priority queue.

Each run writes to `out/focused/` or `out/bfs/`: the kept pages as Markdown in
`pages/`, every Jev request and response in `jev.jsonl`, and one line per page
in `pages.jsonl`.

On sba.gov with the goal above (December 2026, 30 pages each): breadth-first
kept 1 page of 30 as on topic, for 21,423 input tokens ($0.0009); the focused
crawl kept 5 of 28, for 100,381 tokens ($0.0042).
