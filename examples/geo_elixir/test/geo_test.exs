defmodule GeoTest do
  use ExUnit.Case, async: true

  test "structs, options and maps are plain terms" do
    assert :geo_nif.distance({:point, 0.0, 0.0}, {:point, 3.0, 4.0}) == 5.0
    assert :geo_nif.rightmost([]) == :none
    assert :geo_nif.rightmost([{:point, 1.0, 0.0}]) == {:some, {:point, 1.0, 0.0}}
    assert :geo_nif.word_counts("a né a") == %{"a" => 2, "né" => 1}
  end

  test "typed errors are error tuples" do
    assert :geo_nif.area({:polygon, []}) == {:error, {:too_few_points, 0}}
  end

  test "a crash is an ErlangError" do
    error = assert_raise ErlangError, fn -> :geo_nif.byte_at(<<1, 2>>, 5) end
    assert {:blood_trap, _} = error.original
  end
end
