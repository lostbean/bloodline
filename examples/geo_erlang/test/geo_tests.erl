-module(geo_tests).

-include_lib("eunit/include/eunit.hrl").

terms_test() ->
    ?assertEqual(5.0, geo_nif:distance({point, 0.0, 0.0}, {point, 3.0, 4.0})),
    ?assertEqual({some, {point, 1.0, 0.0}}, geo_nif:rightmost([{point, 1.0, 0.0}])),
    ?assertEqual(#{<<"a">> => 2, <<"b">> => 1}, geo_nif:word_counts(<<"a b a">>)).

typed_error_test() ->
    ?assertEqual({error, {too_few_points, 0}}, geo_nif:area({polygon, []})).

crash_test() ->
    ?assertError({blood_trap, _}, geo_nif:byte_at(<<1, 2>>, 5)).
