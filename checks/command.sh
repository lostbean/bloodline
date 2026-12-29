#!/bin/sh
# Tests what `bloodline build` writes and refuses, in a workspace of its own.
set -eu
cd "$(dirname "$0")/.."

work=$(mktemp -d "${TMPDIR:-/tmp}/bloodline check.XXXXXX") # The space is part of the test.
trap 'rm -rf -- "$work"' EXIT
cp -R bin c "$work/"
mkdir "$work/bloodline" "$work/app" "$work/app/src" "$work/empty"
cp bloodline/*.blood "$work/bloodline/"
rm "$work/bloodline/bloodline_tests.blood"
sed 's/members: \[.*\]/members: ["bloodline", "demo"]/' workspace.blood >"$work/workspace.blood"
touch "$work/app/mix.exs"

failures=0
fail() { printf 'FAIL %s\n' "$1"; sed 's/^/     /' "$work/log"; failures=$((failures + 1)); }
build() { "$work/bin/bloodline" build "$1" "$2" >"$work/log" 2>&1; }

# demo SOURCE LIST: a package with these functions.
demo() {
  rm -rf "$work/demo"
  mkdir "$work/demo"
  sed 's/probe/demo/g; s|\.\./\.\./bloodline|../bloodline|' checks/probe/package.blood >"$work/demo/package.blood"
  printf 'namespace demo\n%s\n' "$1" >"$work/demo/demo.blood"
  cat >"$work/demo/main.blood" <<EOF
namespace demo
fn nifs() -> Vec<fn([u8], mut bloodline.Call) -> ()> { [$2] }
priv extern service Reply { fn send(to: u64, bytes: [u8]) = "bloodline_reply" }
@export("demo_call")
pub fn demo_call(index: u32, args: [u8], to: u64) {
    let reply = bloodline.run(nifs(), index, args)
    provide { Reply } { Reply.send(to, reply.view_of()) }
}
pub fn main() -> u8 { provide { std.sys.Host } { bloodline.main_with("demo", nifs()) } }
EOF
}

written() { (cd "$work/app" && find src priv -type f -exec cksum {} + | sort); }

# refuses NAME TEXT [PACKAGE] [PROJECT]: the build fails, says TEXT and leaves the last build alone.
refuses() {
  before=$(written)
  if build "${3:-$work/demo}" "${4:-$work/app}"; then fail "$1: it built"
  elif ! grep -qF -- "$2" "$work/log"; then fail "$1: no \"$2\" in the message"
  elif [ "$before" != "$(written)" ]; then fail "$1: it changed the last build"
  else printf 'ok   %s\n' "$1"; fi
}

demo '@derive(bloodline.Nif) pub fn double(a: i64) -> i64 { a * 2 }' Nif_for_double
if ! build "$work/demo" "$work/app"; then fail 'a Mix project builds'
elif [ "$(cd "$work/app" && find src priv -type f | sort | tr '\n' ' ')" != 'priv/demo_nif.so src/demo_nif.erl ' ]; then
  fail 'a Mix project gets the module and the library only'
else echo 'ok   a Mix project gets the module and the library only'; fi

refuses 'a missing package' 'no package directory' "$work/nowhere"
refuses 'a folder that is no package' 'no package.blood' "$work/empty"
refuses 'a missing project' 'no project directory' "$work/demo" "$work/nowhere"
refuses 'a folder that is no project' 'no gleam.toml, mix.exs or rebar.config' "$work/demo" "$work/empty"

touch "$work/app/gleam.toml"
echo 'pub fn mine() { 1 }' >"$work/app/src/demo.gleam"
refuses "a module of the project's own with the package's name" "isn't Bloodline's"
rm "$work/app/gleam.toml" "$work/app/src/demo.gleam"

demo '@derive(bloodline.Nif) pub fn broken(a: i64) -> str { a }' Nif_for_broken
refuses 'a type error' 'demo.blood'
demo '@derive(bloodline.Nif) pub fn grow(mut a: Vec<i64>) { a.push(1) }' Nif_for_grow
refuses 'a mut parameter' "a NIF can't take a \`mut\` parameter"
demo '@derive(bloodline.Nif) pub fn now() -> u64 needs { std.sys.Fs } { 1 }' Nif_for_now
refuses 'a service' "a NIF can't need a service"
demo 'type Small = u64 where self < 9
@derive(bloodline.Nif) pub fn small(a: Small) -> u64 { 1 }' Nif_for_small
refuses 'a refined parameter' "a refined parameter isn't supported yet"
demo '@derive(bloodline.Nif) pub fn same<T>(move a: T) -> T { a }' Nif_for_same
refuses 'a generic function' 'type parameters'
demo 'pub struct Plain { a: i64 }
@derive(bloodline.Nif) pub fn plain(a: Plain) -> i64 { a.a }' Nif_for_plain
refuses 'a type without Term' 'Term'
demo '@derive(bloodline.Term) pub enum Left { Same }
@derive(bloodline.Term) pub enum Right { Same }
@derive(bloodline.Nif) pub fn clash(a: Left, b: Right) {}' Nif_for_clash
refuses 'two constructors with one name' '`Same` is defined twice'
demo 'pub fn unused() {}' ''
refuses 'a package without functions' 'the package lists no functions'

[ "$failures" = 0 ] || { printf '%s failed\n' "$failures"; exit 1; }
