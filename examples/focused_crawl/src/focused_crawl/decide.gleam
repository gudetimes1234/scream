//// What the crawl does with Jev's judgments of a page. All of it is here,
//// as a table, so it can be read and tested without calling Jev.
////
//// | page on topic or a hub | link | action                         |
//// |------------------------|------|--------------------------------|
//// | any                    | no   | skip                           |
//// | yes                    | not no | follow, priority = link      |
//// | no                     | yes  | follow, priority = link × 0.5  |
//// | no                     | unsure | skip                         |
////
//// "Yes" is a probability of at least 0.7, "no" below 0.3, and "unsure" the
//// band between. A page is kept when it is on topic.

import gleam/list

pub const yes = 0.7

pub const no = 0.3

/// Jev's answers for one page: the probabilities that it is on topic and
/// that it is a hub, and for each link judged, its URL and the probability
/// that it leads somewhere about the goal.
pub type Judgment {
  Judgment(on_topic: Float, hub: Float, links: List(#(String, Float)))
}

pub type Decision {
  Decision(keep: Bool, follow: List(#(String, Float)))
}

pub fn decide(judgment: Judgment) -> Decision {
  let good_page = judgment.on_topic >=. yes || judgment.hub >=. yes
  let follow =
    list.filter_map(judgment.links, fn(link) {
      let #(url, p) = link
      case good_page, p {
        _, p if p <. no -> Error(Nil)
        True, p -> Ok(#(url, p))
        False, p if p >=. yes -> Ok(#(url, p *. 0.5))
        False, _ -> Error(Nil)
      }
    })
  Decision(keep: judgment.on_topic >=. yes, follow:)
}
