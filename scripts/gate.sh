#!/bin/sh
# Type-checks and tests the library, then builds the example and tests it from Gleam.
set -eu
cd "$(dirname "$0")/.."

echo "== library"
blood check
blood test

echo "== example"
bin/bloodline build examples/geo examples/geo_gleam
cd examples/geo_gleam
gleam test
