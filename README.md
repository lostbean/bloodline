# Bloodline

Write Erlang NIFs in [Blood](https://github.com/anomalyco/blood) and call them from Gleam with typed bindings, or from Elixir and Erlang.

> **Early experiment.** Blood is pre-alpha, and so is this. Don't use it in production.

You write an ordinary function:

```rust
@derive(bloodline.Term)
pub struct Point { x: f64, y: f64 }

/// The straight-line distance between two points.
@derive(bloodline.Nif)
pub fn distance(a: Point, b: Point) -> f64 { ... }
```

Bloodline writes the C, the Erlang module and this Gleam:

```gleam
pub type Point {
  Point(x: Float, y: Float)
}

/// The straight-line distance between two points.
@external(erlang, "geo_nif", "distance")
pub fn distance(a: Point, b: Point) -> Float
```

## Try the example

You need Blood 0.0.26, Erlang/OTP, a C compiler and your language's build tool. `nix develop` provides them all.

```sh
bin/bloodline build examples/geo examples/geo_gleam && (cd examples/geo_gleam && gleam test)
bin/bloodline build examples/geo examples/geo_elixir && (cd examples/geo_elixir && mix test)
bin/bloodline build examples/geo examples/geo_erlang && (cd examples/geo_erlang && rebar3 eunit)
```

## Use it in your project

These steps add a Blood function to a Gleam, Mix or rebar3 project. The first three are the same for each.

### 1. Get the build command

You need Blood 0.0.26, Erlang/OTP and a C compiler.

```sh
git clone https://github.com/lostbean/bloodline ~/bloodline
export PATH="$HOME/bloodline/bin:$PATH"
```

### 2. Write the Blood package

Put three files in `native/stats/` in your project. The package's name decides the other names, so pick one that isn't a module in your project already.

`native/stats/stats.blood` holds your functions and types:

```rust
namespace stats

@derive(bloodline.Term)
pub struct Summary { count: u64, mean: f64, highest: f64 }

@derive(bloodline.Term)
pub enum StatsError { Empty, Negative { at: u64 } }

/// Summarizes a list of measurements, which can't be negative.
@derive(bloodline.Nif)
pub fn summarize(values: Vec<f64>) -> Summary fails { StatsError } {
    if values.len() == 0 { fail .Empty }
    let total = 0.0
    let highest = 0.0
    for i in 0..values.len() {
        let v = values[i]
        if v < 0.0 { fail .Negative { at: i } }
        if v > highest { highest = v }
        total += v
    }
    Summary { count: values.len(), mean: total / values.len().to_f64(), highest }
}
```

Use `@derive(bloodline.DirtyNif)` for a function that can take a millisecond or more. It runs on a dirty CPU scheduler, so it doesn't hold up Erlang processes.

`native/stats/main.blood` lists the functions. Only the list changes when you add one: `Nif_for_<name>`, or `DirtyNif_for_<name>`.

```rust
namespace stats

fn nifs() -> Vec<fn([u8], mut bloodline.Call) -> ()> {
    [Nif_for_summarize]
}

priv extern service Reply { fn send(to: u64, bytes: [u8]) = "bloodline_reply" }

@export("stats_call")
pub fn stats_call(index: u32, args: [u8], to: u64) {
    let reply = bloodline.run(nifs(), index, args)
    provide { Reply } { Reply.send(to, reply.view_of()) }
}

pub fn main() -> u8 { provide { std.sys.Host } { bloodline.main_with("stats", nifs()) } }
```

`native/stats/package.blood` names the package and its dependency:

```rust
Package {
    name: "stats"
    entry: "stats.main"
    toolchain: "0.0.26"
    deps: [Dep {
        name: "bloodline"
        source: .Git { url: "https://github.com/lostbean/bloodline.git", branch: "main", path: "bloodline" }
        caps: [.Env, .Fs, .Stdio]
    }]
    ffi: Ffi { symbols: ["stats_call", "bloodline_reply"] }
}
```

To use another name, replace `stats` in all three files, and in the names of the folder and `stats.blood`.

### 3. Build it

```sh
(cd native/stats && blood pkg lock)   # once: writes package.lock, which you commit
bloodline build native/stats .        # after every change to the Blood code
```

The build writes these files to your project:

| File                | What it is                                             |
| ------------------- | ------------------------------------------------------ |
| `src/stats_nif.erl` | The Erlang module that loads the library               |
| `priv/stats_nif.so` | The library, for the system and processor you built on |
| `src/stats.gleam`   | Typed functions and types, only in a Gleam project     |

Add them to `.gitignore` and build in CI and before each release, because the library works only on the kind of machine that built it. `gleam export erlang-shipment` and `mix release` include it.

### 4. Call it

#### From Gleam

Import the generated module like any other. The compiler checks every argument and result.

`src/my_gleam.gleam`:

```gleam
import gleam/float
import gleam/int
import gleam/io
import stats.{Empty, Negative, Summary}

pub fn main() -> Nil {
  case stats.summarize([1.0, 2.0, 6.0]) {
    Ok(Summary(mean:, ..)) -> io.println("mean " <> float.to_string(mean))
    Error(Empty) -> io.println("no measurements")
    Error(Negative(at:)) -> io.println("negative at " <> int.to_string(at))
  }
}
```

`gleam run` prints `mean 3.0`.

#### From Elixir

Mix compiles `src/stats_nif.erl` by itself, so `mix.exs` stays as it is. The functions are in `:stats_nif` and use plain tuples and atoms. Wrap them once to give the rest of your code structs and specs.

`lib/stats.ex`:

```elixir
defmodule Stats do
  defmodule Summary do
    defstruct [:count, :mean, :highest]
  end

  @type reason :: :empty | {:negative, non_neg_integer()}

  @spec summarize([float()]) :: {:ok, %Summary{}} | {:error, reason()}
  def summarize(values) do
    with {:ok, {:summary, count, mean, highest}} <- :stats_nif.summarize(values) do
      {:ok, %Summary{count: count, mean: mean, highest: highest}}
    end
  end
end
```

```elixir
Stats.summarize([1.0, 2.0, 6.0])
# {:ok, %Stats.Summary{count: 3, mean: 3.0, highest: 6.0}}
Stats.summarize([1.0, -2.0])
# {:error, {:negative, 1}}
```

#### From Erlang

rebar3 compiles `src/stats_nif.erl` with your other modules.

`src/my_erlang.erl`:

```erlang
-module(my_erlang).
-export([mean/1]).

-spec mean([float()]) -> {ok, float()} | {error, empty | {negative, non_neg_integer()}}.
mean(Values) ->
    case stats_nif:summarize(Values) of
        {ok, {summary, _Count, Mean, _Highest}} -> {ok, Mean};
        {error, Reason} -> {error, Reason}
    end.
```

`my_erlang:mean([1.0, 2.0, 6.0])` returns `{ok, 3.0}`.

The examples have complete projects with tests: [Gleam](examples/geo_gleam), [Elixir](examples/geo_elixir) and [Erlang](examples/geo_erlang), all calling [`examples/geo`](examples/geo).

## Types

| Blood                                            | Gleam                     | Elixir                         | Erlang                       |
| ------------------------------------------------ | ------------------------- | ------------------------------ | ---------------------------- |
| `i8` to `i64`, `u8` to `u64`                     | `Int`                     | `5`                            | `5`                          |
| `f64`                                            | `Float`                   | `5.0`, not `5`                 | `5.0`, not `5`               |
| `bool`                                           | `Bool`                    | `true`, `false`                | `true`, `false`              |
| `str`                                            | `String`                  | `"text"`                       | `<<"text">>`                 |
| `[u8]` parameter, `bloodline.Binary`             | `BitArray`                | `<<1, 2>>`                     | `<<1, 2>>`                   |
| `()`                                             | `Nil`                     | `nil`                          | `nil`                        |
| `Vec<T>`                                         | `List(T)`                 | `[1, 2]`                       | `[1, 2]`                     |
| `Map<K, V>`                                      | `Dict(K, V)`              | `%{"a" => 1}`                  | `#{<<"a">> => 1}`            |
| `Option<T>`                                      | `Option(T)`               | `{:some, 1}`, `:none`          | `{some, 1}`, `none`          |
| `Result<T, E>`, or a function that `fails { E }` | `Result(T, E)`            | `{:ok, 1}`, `{:error, :empty}` | `{ok, 1}`, `{error, empty}`  |
| Tuples of two or three                           | `#(1, 2)`                 | `{1, 2}`                       | `{1, 2}`                     |
| `Point { x: 1.0, y: 2.0 }`                       | `Point(x: 1.0, y: 2.0)`   | `{:point, 1.0, 2.0}`           | `{point, 1.0, 2.0}`          |
| `.HttpError { code: 404 }`, `.Empty`             | `HttpError(404)`, `Empty` | `{:http_error, 404}`, `:empty` | `{http_error, 404}`, `empty` |

Put `@derive(bloodline.Term)` on each struct and enum. Its fields cross in the order you declare them, so changing the order changes the tuple. An `Option` isn't `nil` or `undefined` when empty: it's `none`.

## When something goes wrong

| Cause                                       | Erlang error                         |
| ------------------------------------------- | ------------------------------------ |
| An argument has the wrong shape or range    | `{bad_argument, Position, Expected}` |
| Blood traps, such as an index out of bounds | `{blood_trap, Message}`              |
| The result has a NaN or infinite float      | `unrepresentable_result`             |

These are `error` exceptions. In Gleam the types prevent most bad arguments, but not an `Int` outside the range of its Blood type, and an exception crashes the process as `panic` does. In Elixir and Erlang you can catch them:

```elixir
try do
  :stats_nif.summarize([1])
rescue
  e in ErlangError -> e.original
end
# {:bad_argument, 1, "Float"}
```

```erlang
try stats_nif:summarize([1])
catch error:{bad_argument, Position, Expected} -> {Position, Expected}
end.
%% {1, <<"Float">>}
```

If a call says that the function is undefined (`undef`, or `UndefinedFunctionError` in Elixir), the library didn't load. The VM logs an `on_load` warning with the reason. Usually `priv/` has no `.so` file, or it was built on another kind of machine: run `bloodline build` again.

The VM keeps running after each of these. A trap leaks the memory that the call held, so don't use traps for expected failures: use `fails`.

## Limits

- There are no resources (`ResourceArc` in Rustler), callbacks into Erlang, or access to processes.
- Arguments and results are copied through Erlang's external term format.
- Generic types, `mut` parameters, refined parameters and services (`needs`) are refused at compile time. A refined struct field works.
- Results aren't checked for nesting depth. Arguments may nest 128 levels.
- Running out of stack kills the VM, as in any NIF, so don't recurse without a bound. A dirty scheduler has only 320 KB by default (`+sssdcpu`).
- CI tests OTP 28 on Linux (x86-64 and ARM64). macOS (Apple Silicon) is tested by hand, with `scripts/gate.sh`. There is no Windows build.

## Speed

Every call costs about 0.2 µs more than a hand-written C NIF, for encoding the arguments and decoding the result. Lists and structs are copied item by item, so give Blood work that outweighs the copy, and pass bulk data as a binary.

| Same work                   | Blood   | C NIF   | Erlang |
| --------------------------- | ------- | ------- | ------ |
| Add two integers            | 221 ns  | 14 ns   |        |
| Sum a list of 1000 integers | 14.7 µs | 2.7 µs  | 1.4 µs |
| Upper-case 64 bytes         | 287 ns  | 50 ns   | 384 ns |
| Upper-case 1 MB             | 0.56 ms | 0.58 ms | 5.2 ms |

An empty call on a dirty scheduler takes 1.5 µs. A list of 100,000 integers takes 1.5 ms to copy and sum, which is long enough to need one. These are medians on an Apple M2 Max with OTP 28. `bench/run.sh` measures them and more on your machine in about 30 seconds.

## Work on Bloodline

`nix develop` provides every tool, including Blood. `scripts/gate.sh` runs all the tests, including the failure modes in `checks/`, and `nix fmt` formats everything except Blood, which has no formatter yet. Run `lefthook install` once to format on commit.

## License

[MIT](LICENSE)
