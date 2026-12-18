import focused_crawl
import focused_crawl/decide.{Decision, Judgment}
import focused_crawl/jev
import focused_crawl/questions
import gleam/dict
import gleam/json
import gleam/string
import gleeunit
import scream/page

pub fn main() -> Nil {
  gleeunit.main()
}

// --- The decision table ------------------------------------------------------

pub fn bad_links_are_never_followed_test() {
  let decision =
    decide.decide(Judgment(on_topic: 0.95, hub: 0.9, links: [#("/a", 0.29)]))
  assert decision == Decision(keep: True, follow: [])
}

pub fn good_page_follows_links_that_are_not_bad_test() {
  let decision =
    decide.decide(
      Judgment(on_topic: 0.8, hub: 0.1, links: [#("/a", 0.3), #("/b", 0.9)]),
    )
  assert decision == Decision(keep: True, follow: [#("/a", 0.3), #("/b", 0.9)])
}

pub fn off_topic_hub_follows_links_but_is_not_kept_test() {
  let decision =
    decide.decide(Judgment(on_topic: 0.2, hub: 0.75, links: [#("/a", 0.5)]))
  assert decision == Decision(keep: False, follow: [#("/a", 0.5)])
}

pub fn off_topic_page_follows_only_clear_links_at_half_priority_test() {
  let decision =
    decide.decide(
      Judgment(on_topic: 0.1, hub: 0.1, links: [#("/a", 0.8), #("/b", 0.6)]),
    )
  assert decision == Decision(keep: False, follow: [#("/a", 0.4)])
}

pub fn unsure_page_is_not_kept_test() {
  let decision = decide.decide(Judgment(on_topic: 0.5, hub: 0.5, links: []))
  assert decision == Decision(keep: False, follow: [])
}

// --- Requests and answers ----------------------------------------------------

pub fn request_json_test() {
  let request =
    jev.Request(state: json.string("hello"), questions: [
      #("q", jev.Noul("Is it?", "It is.", "It isn't.")),
    ])
  assert json.to_string(jev.request_json(request))
    == "{\"model\":\"jev-1.14.0\",\"state\":\"hello\",\"questions\":{\"q\":"
    <> "{\"type\":\"noul\",\"instructions\":\"Is it?\","
    <> "\"criteria\":{\"true\":\"It is.\",\"false\":\"It isn't.\"}}}}"
}

pub fn focused_request_names_each_link_test() {
  let info = questions.PageInfo("https://example.com/", "Home", "Welcome")
  let links = [
    page.Link("https://example.com/mentor", "Mentor-protégé program"),
    page.Link("https://example.com/x", ""),
  ]
  let jev.Request(questions:, ..) =
    questions.focused("find a mentor", info, links)
  let assert [
    #("page_on_topic", _),
    #("page_is_hub", _),
    #("link_0", jev.Noul(instructions: first, ..)),
    #("link_1", jev.Noul(instructions: second, ..)),
  ] = questions
  assert string.contains(
    first,
    "the link \"Mentor-protégé program\" (https://example.com/mentor)",
  )
  assert string.contains(second, "the link to https://example.com/x")
}

pub fn decode_answers_test() {
  let body =
    "{\"model\":\"jev-1.14.0\",\"answers\":{\"page_on_topic\":{\"type\":\"noul\",\"noul\":0.91},"
    <> "\"link_0\":{\"type\":\"noul\",\"noul\":0.12}},"
    <> "\"usage\":{\"input_tokens\":812,\"output_tokens\":4}}"
  let assert Ok(answers) = jev.decode_answers(body)
  assert answers.input_tokens == 812
  assert dict.get(answers.nouls, "page_on_topic") == Ok(0.91)
  assert dict.get(answers.nouls, "link_0") == Ok(0.12)
}

pub fn decode_answers_refuses_other_shapes_test() {
  assert jev.decode_answers("{\"detail\":\"bad key\"}")
    == Error(jev.BadResponse("{\"detail\":\"bad key\"}"))
}

// --- Arguments ---------------------------------------------------------------

pub fn parse_args_test() {
  let defaults = focused_crawl.Options("", "", 30, False)
  assert focused_crawl.parse_args(
      ["find a mentor", "https://example.com/", "--limit", "12", "--bfs"],
      defaults,
    )
    == Ok(focused_crawl.Options(
      "find a mentor",
      "https://example.com/",
      12,
      True,
    ))
  assert focused_crawl.parse_args(["a", "b", "c"], defaults) == Error(Nil)
}

pub fn key_from_env_file_test() {
  assert focused_crawl.key_from_env_file("TYPESAFE_API_KEY=abc\n") == Ok("abc")
  assert focused_crawl.key_from_env_file("export TYPESAFE_API_KEY=\"abc\"")
    == Ok("abc")
  assert focused_crawl.key_from_env_file("apikey_abc\n") == Ok("apikey_abc")
  assert focused_crawl.key_from_env_file("OTHER=x\n") == Error(Nil)
  assert focused_crawl.key_from_env_file("") == Error(Nil)
}
