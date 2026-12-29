#!/bin/sh
# Type-checks and tests the library, then builds the example and tests it from each language.
set -eu
cd "$(dirname "$0")/.."

echo "== library"
blood check
blood test

for language in gleam elixir erlang; do
  echo "== example from $language"
  bin/bloodline build examples/geo "examples/geo_$language"
done
(cd examples/geo_gleam && gleam test)
(cd examples/geo_elixir && mix test)
(cd examples/geo_erlang && rebar3 eunit)
