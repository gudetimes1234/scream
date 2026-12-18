//// The URLs a crawl has yet to visit, best first, and the ones it has
//// visited. Kept pure so the order can be tested without a network.

import gleam/list
import gleam/set.{type Set}

/// A URL waiting to be visited. `order` breaks ties between equal
/// priorities: the URL queued first goes first, so a crawl where every
/// priority is equal is breadth-first.
pub type Entry {
  Entry(url: String, depth: Int, priority: Float, order: Int)
}

/// The queue is a list sorted best first. Inserting walks it, which is fine
/// for the hundreds or few thousands of URLs one crawl queues.
pub opaque type Frontier {
  Frontier(queue: List(Entry), visited: Set(String), next_order: Int)
}

pub fn new() -> Frontier {
  Frontier(queue: [], visited: set.new(), next_order: 0)
}

/// Queue a URL. A URL already visited is ignored; one already queued keeps
/// its place in line among equals but takes the higher of its two
/// priorities, and the lower of its two depths.
pub fn push(
  frontier: Frontier,
  url: String,
  depth: Int,
  priority: Float,
) -> Frontier {
  case set.contains(frontier.visited, url) {
    True -> frontier
    False ->
      case list.partition(frontier.queue, fn(entry) { entry.url == url }) {
        #([existing, ..], rest) -> {
          let entry =
            Entry(
              ..existing,
              depth: min_int(existing.depth, depth),
              priority: max_float(existing.priority, priority),
            )
          Frontier(..frontier, queue: insert(rest, entry))
        }
        #([], _) -> {
          let entry = Entry(url:, depth:, priority:, order: frontier.next_order)
          Frontier(
            ..frontier,
            queue: insert(frontier.queue, entry),
            next_order: frontier.next_order + 1,
          )
        }
      }
  }
}

/// Take the best URL and mark it visited.
pub fn pop(frontier: Frontier) -> Result(#(Entry, Frontier), Nil) {
  case frontier.queue {
    [] -> Error(Nil)
    [entry, ..rest] ->
      Ok(#(
        entry,
        Frontier(
          ..frontier,
          queue: rest,
          visited: set.insert(frontier.visited, entry.url),
        ),
      ))
  }
}

/// Mark a URL visited without queueing it, such as the URL a redirect ended
/// at. Takes it out of the queue if it was waiting there.
pub fn mark_visited(frontier: Frontier, url: String) -> Frontier {
  Frontier(
    ..frontier,
    queue: list.filter(frontier.queue, fn(entry) { entry.url != url }),
    visited: set.insert(frontier.visited, url),
  )
}

pub fn is_visited(frontier: Frontier, url: String) -> Bool {
  set.contains(frontier.visited, url)
}

/// The queued URLs, best first.
pub fn queued(frontier: Frontier) -> List(Entry) {
  frontier.queue
}

fn insert(queue: List(Entry), entry: Entry) -> List(Entry) {
  case queue {
    [] -> [entry]
    [first, ..rest] ->
      case goes_before(entry, first) {
        True -> [entry, first, ..rest]
        False -> [first, ..insert(rest, entry)]
      }
  }
}

fn goes_before(a: Entry, b: Entry) -> Bool {
  a.priority >. b.priority || a.priority == b.priority && a.order < b.order
}

fn min_int(a: Int, b: Int) -> Int {
  case a < b {
    True -> a
    False -> b
  }
}

fn max_float(a: Float, b: Float) -> Float {
  case a >. b {
    True -> a
    False -> b
  }
}
