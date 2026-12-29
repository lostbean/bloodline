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

You need Blood 0.0.26, Erlang/OTP, Gleam and a C compiler.

```sh
bin/bloodline build examples/geo examples/geo_gleam
cd examples/geo_gleam && gleam test
```

## From Elixir and Erlang

`bloodline build` also takes a Mix or rebar3 project. It writes the Erlang module and the library there, and Mix and rebar3 compile the module as they would any other:

```elixir
:geo_nif.distance({:point, 0.0, 0.0}, {:point, 3.0, 4.0})
# 5.0
:geo_nif.area({:polygon, []})
# {:error, {:too_few_points, 0}}
```

There are no Elixir structs or typespecs. A struct or enum variant is a tuple that starts with its name in snake case, or only the atom when it has no fields. An `Option` is `{some, Value}` or `none`, a `Result` is `{ok, Value}` or `{error, Reason}`, and `()` is `nil`. Arguments are still checked at run time.

[`examples/geo_elixir`](examples/geo_elixir) and [`examples/geo_erlang`](examples/geo_erlang) are complete projects.

## Your own package

A package has three parts. [`examples/geo`](examples/geo) is a complete one to copy.

- **`package.blood`** depends on `bloodline` and lists two symbols, `<name>_call` and `bloodline_reply`. The package must be in the same Blood workspace as `bloodline`.
- **Your functions**, each with `@derive(bloodline.Nif)`. Use `@derive(bloodline.DirtyNif)` for one that can take a millisecond or more: it runs on a dirty CPU scheduler, so it doesn't hold up Erlang processes.
- **`main.blood`** lists the functions as `Nif_for_<name>` or `DirtyNif_for_<name>`, and has a few fixed lines.

## Types

| Blood                                           | Gleam                            |
| ----------------------------------------------- | -------------------------------- |
| `i8` to `i64`, `u8` to `u64`                    | `Int`, checked against the range |
| `f64`                                           | `Float`                          |
| `bool`, `str`, `()`                             | `Bool`, `String`, `Nil`          |
| `[u8]` parameter, `bloodline.Binary`            | `BitArray`                       |
| `Vec<T>`, `Map<K, V>`                           | `List(T)`, `Dict(K, V)`          |
| `Option<T>`, `Result<T, E>`                     | `Option(T)`, `Result(T, E)`      |
| Tuples of two or three                          | `#(A, B)`, `#(A, B, C)`          |
| A struct or enum with `@derive(bloodline.Term)` | A custom type                    |
| A function that `fails { E }`                   | Returns `Result(T, E)`           |

## When something goes wrong

| Cause                                       | Erlang error                         |
| ------------------------------------------- | ------------------------------------ |
| An argument has the wrong shape or range    | `{bad_argument, Position, Expected}` |
| Blood traps, such as an index out of bounds | `{blood_trap, Message}`              |
| The result has a NaN or infinite float      | `unrepresentable_result`             |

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
