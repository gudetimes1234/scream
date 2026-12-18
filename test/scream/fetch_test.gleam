import scream/fetch
import scream/internal/redirect
import scream/internal/retry

pub fn should_retry_test() {
  assert retry.should_retry(429, [])
  assert retry.should_retry(503, [])
  assert !retry.should_retry(200, [])
  assert !retry.should_retry(404, [])
  assert !retry.should_retry(422, [])
  assert retry.should_retry(422, [422])
}

pub fn ratelimit_reset_test() {
  assert retry.retry_after_ms([#("x-ratelimit-reset", "53")]) == Ok(53_000)
  assert retry.retry_after_ms([#("X-Ratelimit-Reset", "53.0")]) == Ok(53_000)
  assert retry.retry_after_ms([#("x-ratelimit-reset", "12.4")]) == Ok(13_000)
  // Retry-After wins when both are there.
  assert retry.retry_after_ms([
      #("x-ratelimit-reset", "53"),
      #("retry-after", "2"),
    ])
    == Ok(2000)
  assert retry.retry_after_ms([#("x-ratelimit-reset", "soon")]) == Error(Nil)
}

pub fn retry_after_test() {
  assert retry.retry_after_ms([#("Retry-After", "7")]) == Ok(7000)
  assert retry.retry_after_ms([#("retry-after", " 0 ")]) == Ok(0)
  assert retry.retry_after_ms([
      #("retry-after", "Wed, 21 Oct 2026 07:28:00 GMT"),
    ])
    == Error(Nil)
  assert retry.retry_after_ms([#("retry-after", "-5")]) == Error(Nil)
  assert retry.retry_after_ms([]) == Error(Nil)
}

pub fn backoff_test() {
  assert retry.backoff_ms(2000, 0, 60_000) == 2000
  assert retry.backoff_ms(2000, 1, 60_000) == 4000
  assert retry.backoff_ms(2000, 2, 60_000) == 8000
  assert retry.backoff_ms(2000, 10, 60_000) == 60_000
}

pub fn invalid_url_test() {
  let fetcher = fetch.new("scream-test") |> fetch.with_delay(0)
  assert fetch.get(fetcher, "not a url") == Error(fetch.InvalidUrl("not a url"))
}

pub fn redirect_target_test() {
  let from = "https://example.com/blog/post"
  assert redirect.target(301, [#("Location", "/new")], from:)
    == Ok("https://example.com/new")
  assert redirect.target(302, [#("location", "next")], from:)
    == Ok("https://example.com/blog/next")
  assert redirect.target(308, [#("location", "https://other.net/x")], from:)
    == Ok("https://other.net/x")
  assert redirect.target(200, [#("location", "/new")], from:) == Error(Nil)
  assert redirect.target(301, [], from:) == Error(Nil)
}
