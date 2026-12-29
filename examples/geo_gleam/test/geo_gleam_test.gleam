import geo.{Circle, NegativeRadius, Point, Polygon, TooFewPoints}
import gleam/dict
import gleam/option.{None, Some}
import gleam/string
import gleeunit

pub fn main() -> Nil {
  gleeunit.main()
}

pub fn records_cross_both_ways_test() {
  assert geo.distance(Point(0.0, 0.0), Point(3.0, 4.0)) == 5.0
  assert geo.rightmost([Point(1.0, 0.0), Point(9.0, 2.0)])
    == Some(Point(9.0, 2.0))
  assert geo.rightmost([]) == None
}

pub fn typed_errors_become_results_test() {
  assert geo.area(Polygon([Point(0.0, 0.0), Point(2.0, 0.0), Point(0.0, 2.0)]))
    == Ok(2.0)
  assert geo.area(Circle(Point(0.0, 0.0), -1.0)) == Error(NegativeRadius)
  assert geo.area(Polygon([])) == Error(TooFewPoints(got: 0))
}

pub fn strings_and_dicts_test() {
  assert geo.word_counts("a né a") == dict.from_list([#("a", 2), #("né", 1)])
}

pub fn binaries_and_big_integers_test() {
  assert geo.upcase(<<"hello":utf8>>) == <<"HELLO":utf8>>
  assert geo.hash(<<>>) == 14_695_981_039_346_656_037
  assert geo.hash(string.repeat("a", 100_000) |> to_bits) > 0
}

@external(erlang, "geo_gleam_test_ffi", "raises")
fn raises(run: fn() -> a) -> String

@external(erlang, "geo_gleam_test_ffi", "to_bits")
fn to_bits(text: String) -> BitArray

pub fn a_crash_becomes_an_exception_test() {
  assert string.contains(
    raises(fn() { geo.byte_at(<<1, 2>>, 5) }),
    "blood_trap",
  )
  assert geo.byte_at(<<1, 2>>, 1) == 2
}

pub fn a_bad_argument_names_its_position_test() {
  let raised = raises(fn() { geo.byte_at(<<1, 2>>, -1) })
  assert string.contains(raised, "bad_argument,2")
  assert string.contains(raised, "u64")
}
