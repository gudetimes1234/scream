import scream/robots

/// The example from RFC 9309, section 5.1.
const rfc =
  "User-Agent: *
Disallow: *.gif$
Disallow: /example/
Allow: /publications/

User-Agent: foobot
Disallow:/
Allow:/example/page.html
Allow:/example/allowed.gif

User-Agent: barbot
User-Agent: bazbot
Disallow: /example/page.html

User-Agent: quxbot
"

pub fn named_group_test() {
  let rules = robots.parse(rfc)
  assert robots.allowed(rules, "foobot", "/example/page.html")
  assert robots.allowed(rules, "FooBot", "/example/allowed.gif")
  assert !robots.allowed(rules, "foobot", "/other")
}

pub fn group_with_several_agents_test() {
  let rules = robots.parse(rfc)
  assert !robots.allowed(rules, "barbot", "/example/page.html")
  assert !robots.allowed(rules, "bazbot", "/example/page.html")
  assert robots.allowed(rules, "bazbot", "/example/other.html")
}

pub fn group_without_rules_allows_everything_test() {
  assert robots.allowed(robots.parse(rfc), "quxbot", "/example/page.html")
}

pub fn star_group_for_everyone_else_test() {
  let rules = robots.parse(rfc)
  assert !robots.allowed(rules, "otherbot", "/images/cat.gif")
  assert robots.allowed(rules, "otherbot", "/images/cat.gif?size=2")
  assert !robots.allowed(rules, "otherbot", "/example/x")
  assert robots.allowed(rules, "otherbot", "/publications/x")
  assert robots.allowed(rules, "otherbot", "/")
}

pub fn longest_match_wins_test() {
  let rules = robots.parse("user-agent: *\nallow: /p\ndisallow: /\n")
  assert robots.allowed(rules, "bot", "/page")
  assert !robots.allowed(rules, "bot", "/other")
}

pub fn allow_wins_a_tie_test() {
  let rules = robots.parse("user-agent: *\ndisallow: /folder\nallow: /folder\n")
  assert robots.allowed(rules, "bot", "/folder/page")
}

pub fn wildcards_test() {
  let rules =
    robots.parse("user-agent: *\ndisallow: /*.php$\ndisallow: /fish*salmon\n")
  assert !robots.allowed(rules, "bot", "/index.php")
  assert robots.allowed(rules, "bot", "/index.php?page=2")
  assert !robots.allowed(rules, "bot", "/fish/atlantic-salmon")
  assert robots.allowed(rules, "bot", "/fish/cod")
}

pub fn empty_disallow_allows_everything_test() {
  assert robots.allowed(robots.parse("user-agent: *\ndisallow:\n"), "bot", "/x")
}

pub fn robots_txt_is_always_allowed_test() {
  let rules = robots.parse("user-agent: *\ndisallow: /\n")
  assert robots.allowed(rules, "bot", "/robots.txt")
  assert !robots.allowed(rules, "bot", "/")
}

pub fn comments_crawl_delay_and_sitemaps_test() {
  let rules =
    robots.parse(
      "# hello\nSitemap: https://example.com/a.xml\nuser-agent: slowbot # us\n"
      <> "crawl-delay: 2.5\ndisallow: /x\nuser-agent: *\ncrawl-delay: 1\n"
      <> "sitemap: https://example.com/b.xml\n",
    )
  assert robots.sitemaps(rules)
    == ["https://example.com/a.xml", "https://example.com/b.xml"]
  assert robots.crawl_delay(rules, "slowbot") == Ok(2.5)
  assert robots.crawl_delay(rules, "otherbot") == Ok(1.0)
  assert !robots.allowed(rules, "slowbot", "/x")
}

pub fn from_response_test() {
  assert robots.allowed(robots.from_response(404, ""), "bot", "/x")
  assert !robots.allowed(robots.from_response(503, ""), "bot", "/x")
  assert !robots.allowed(
    robots.from_response(200, "user-agent: *\ndisallow: /x"),
    "bot",
    "/x",
  )
}
