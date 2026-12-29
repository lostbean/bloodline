#!/bin/sh
# usage: bench/run.sh [MILLISECONDS_PER_SAMPLE]
# Compares Blood, C and Erlang doing the same work. The default takes about 30 seconds.
set -eu
cd "$(dirname "$0")/.."

out=$(mktemp -d "${TMPDIR:-/tmp}/bloodline-bench.XXXXXX")
trap 'rm -rf -- "$out"' EXIT
mkdir -p "$out/src" "$out/ebin"
touch "$out/rebar.config"
bin/bloodline build checks/probe "$out" >/dev/null

include=$(erl -noshell -eval 'io:format("~s/usr/include", [code:root_dir()]), halt().')
case $(uname -s) in
  Darwin) link='-bundle -undefined dynamic_lookup' ;;
  *) link='-shared' ;;
esac
# shellcheck disable=SC2086  # $link holds several flags.
"${CC:-cc}" -O2 -fPIC -Wall -I"$include" -o "$out/ebin/plain_nif.so" bench/plain_nif.c $link
erlc -o "$out/ebin" "$out/src/probe_nif.erl" bench/plain_nif.erl bench/bench.erl
erl -noshell -pa "$out/ebin" -run bench main "${1:-100}"
