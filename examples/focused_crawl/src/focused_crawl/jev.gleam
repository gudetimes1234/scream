//// A small client for Jev, TypeSafe's model that answers typed questions
//// with calibrated probabilities. Only Noul questions (the probability that
//// a statement is true) are needed here.
////
//// Every request and its response are appended, exactly as sent and
//// received, to a JSON Lines log, so any answer can be looked at and asked
//// again.

import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/http
import gleam/http/request
import gleam/httpc
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/result
import gleam/string
import simplifile

const endpoint = "https://api.typesafe.ai/v1/systemone"

/// A versioned model, not `jev-latest`: the thresholds in `decide` were
/// chosen against this one, and an alias can move under them.
pub const model = "jev-1.14.0"

/// Dollars per million input tokens. Output tokens are free.
pub const dollars_per_million_tokens = 0.042

/// A yes/no question: the probability that `instructions` is true, with a
/// description of the situation that makes it true and the one that makes
/// it false.
pub type Question {
  Noul(instructions: String, yes: String, no: String)
}

/// One request: the state the questions are about, and the questions by
/// name. Names are not shown to the model.
pub type Request {
  Request(state: Json, questions: List(#(String, Question)))
}

pub type Answers {
  Answers(nouls: Dict(String, Float), input_tokens: Int)
}

pub type JevError {
  /// The request never got an answer: no connection, or a timeout.
  HttpFailed(reason: String)
  /// The API answered with an error status.
  ApiError(status: Int, body: String)
  /// The answer didn't have the shape this client expects.
  BadResponse(body: String)
}

pub fn request_json(request: Request) -> Json {
  json.object([
    #("model", json.string(model)),
    #("state", request.state),
    #(
      "questions",
      json.object(
        list.map(request.questions, fn(question) {
          let #(name, Noul(instructions:, yes:, no:)) = question
          #(
            name,
            json.object([
              #("type", json.string("noul")),
              #("instructions", json.string(instructions)),
              #(
                "criteria",
                json.object([
                  #("true", json.string(yes)),
                  #("false", json.string(no)),
                ]),
              ),
            ]),
          )
        }),
      ),
    ),
  ])
}

pub fn decode_answers(body: String) -> Result(Answers, JevError) {
  let noul = {
    use noul <- decode.field("noul", decode.float)
    decode.success(noul)
  }
  let decoder = {
    use nouls <- decode.field("answers", decode.dict(decode.string, noul))
    use input_tokens <- decode.subfield(["usage", "input_tokens"], decode.int)
    decode.success(Answers(nouls:, input_tokens:))
  }
  json.parse(body, decoder) |> result.replace_error(BadResponse(body))
}

/// Ask every question in `request`, logging the exchange to `log` with
/// `label` (the page URL, say). Retries up to 3 times when the API says to
/// slow down (429), waiting as long as it asks.
pub fn ask(
  key: String,
  request: Request,
  label: String,
  log: String,
) -> Result(Answers, JevError) {
  let body = json.to_string(request_json(request))
  let assert Ok(req) = request.to(endpoint)
  let req =
    req
    |> request.set_method(http.Post)
    |> request.set_header("authorization", "Bearer " <> key)
    |> request.set_header("content-type", "application/json")
    |> request.set_body(body)
  let result = send(req, 0)
  let response_text = case result {
    Ok(#(_, text)) -> text
    Error(ApiError(_, text)) | Error(BadResponse(text)) -> text
    Error(HttpFailed(reason)) -> json.to_string(json.string(reason))
  }
  append_log(log, label, body, response_text)
  use #(_status, text) <- result.try(result)
  decode_answers(text)
}

fn send(
  req: request.Request(String),
  attempt: Int,
) -> Result(#(Int, String), JevError) {
  let config = httpc.configure() |> httpc.timeout(120_000)
  case httpc.dispatch(config, req) {
    Error(error) -> Error(HttpFailed(string.inspect(error)))
    Ok(response) if response.status == 429 && attempt < 3 -> {
      let wait =
        list.key_find(response.headers, "retry-after")
        |> result.try(int.parse)
        |> result.map(fn(seconds) { seconds * 1000 })
        |> result.unwrap(2000 * { attempt + 1 })
      process.sleep(wait)
      send(req, attempt + 1)
    }
    Ok(response) ->
      case response.status {
        200 -> Ok(#(200, response.body))
        status -> Error(ApiError(status, response.body))
      }
  }
}

/// One line of JSON: `{"label": ..., "request": ..., "response": ...}`, with
/// the request and response embedded as sent and received.
fn append_log(log: String, label: String, request: String, response: String) {
  let response = case json.parse(response, decode.dynamic) {
    Ok(_) -> response
    Error(_) -> json.to_string(json.string(response))
  }
  let line =
    "{\"label\":"
    <> json.to_string(json.string(label))
    <> ",\"request\":"
    <> request
    <> ",\"response\":"
    <> string.replace(response, "\n", " ")
    <> "}\n"
  let _ = simplifile.append(log, line)
  Nil
}
