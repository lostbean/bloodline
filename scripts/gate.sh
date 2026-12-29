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

echo "== failure modes in a running VM"
bin/bloodline build checks/probe checks/probe_erlang
(cd checks/probe_erlang && rebar3 eunit)

echo "== build command"
checks/command.sh

# Too short to measure anything: it shows that the benchmarks run and that all versions agree.
echo "== benchmarks"
bench/run.sh 1
