# scream

[![Package Version](https://img.shields.io/hexpm/v/scream)](https://hex.pm/packages/scream)
[![Hex Docs](https://img.shields.io/badge/hex-docs-ffaff3)](https://scream.hexdocs.pm/)

Web scraping for Gleam, inspired by Scrapling. Early days: so far it parses
HTML into a `Document`, and the API will change before 1.0.

```sh
gleam add scream
```

```gleam
import scream

pub fn main() {
  let assert Ok(document) = scream.parse("<p>Hello!</p>")
}
```

Further documentation can be found at <https://scream.hexdocs.pm/>.

## Development

```sh
gleam test  # Run the tests
```
