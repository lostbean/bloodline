-module(geo_gleam_test_ffi).
-export([raises/1, to_bits/1]).

raises(Run) ->
    try Run() of _ -> <<"nothing">>
    catch error:Reason -> unicode:characters_to_binary(io_lib:format("~0tp", [Reason]))
    end.

to_bits(Text) -> Text.
