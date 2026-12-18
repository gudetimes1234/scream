import gleam/list
import scream/internal/frontier

fn urls(f: frontier.Frontier) -> List(String) {
  frontier.queued(f) |> list.map(fn(entry) { entry.url })
}

pub fn best_first_test() {
  let f =
    frontier.new()
    |> frontier.push("a", 1, 0.2)
    |> frontier.push("b", 1, 0.9)
    |> frontier.push("c", 1, 0.5)
  assert urls(f) == ["b", "c", "a"]
}

pub fn ties_keep_queue_order_test() {
  let f =
    frontier.new()
    |> frontier.push("a", 1, 1.0)
    |> frontier.push("b", 1, 1.0)
    |> frontier.push("c", 1, 1.0)
  assert urls(f) == ["a", "b", "c"]
}

pub fn queued_again_takes_higher_priority_test() {
  let f =
    frontier.new()
    |> frontier.push("a", 2, 0.3)
    |> frontier.push("b", 1, 0.5)
    |> frontier.push("a", 1, 0.8)
    |> frontier.push("b", 3, 0.1)
  assert frontier.queued(f)
    == [frontier.Entry("a", 1, 0.8, 0), frontier.Entry("b", 1, 0.5, 1)]
}

pub fn visited_is_not_queued_again_test() {
  let f = frontier.new() |> frontier.push("a", 0, 1.0)
  let assert Ok(#(entry, f)) = frontier.pop(f)
  assert entry.url == "a"
  let f = f |> frontier.push("a", 1, 1.0)
  assert urls(f) == []
  assert frontier.is_visited(f, "a")
  assert frontier.pop(f) == Error(Nil)
}

pub fn mark_visited_test() {
  let f =
    frontier.new()
    |> frontier.push("a", 0, 1.0)
    |> frontier.push("b", 0, 1.0)
    |> frontier.mark_visited("b")
    |> frontier.push("b", 1, 1.0)
  assert urls(f) == ["a"]
}
