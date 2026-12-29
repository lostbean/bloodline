%% Failure modes that only a running VM can show.
-module(probe_tests).

-include_lib("eunit/include/eunit.hrl").

-define(refused(Position, Expected, Call), ?assertError({bad_argument, Position, Expected}, Call)).

%% --- values that must survive

any_valid_value_survives_test_() ->
    {timeout, 60, fun() ->
        seed(),
        [begin X = everything(), ?assertEqual(X, probe_nif:echo(X)) end || _ <- lists:seq(1, 3000)]
    end}.

list_encodings_test() ->
    %% Erlang writes up to 65535 small integers as a string, and anything else as a list.
    [begin
        Bytes = [I rem 256 || I <- lists:seq(1, N)],
        ?assertEqual(Bytes, probe_nif:echo_ints(Bytes)),
        ?assertEqual([256 | Bytes], probe_nif:echo_ints([256 | Bytes]))
     end || N <- [0, 1, 2, 65534, 65535, 65536, 200000]].

integer_encodings_test() ->
    Edges = [S * ((1 bsl B) + D) || B <- [7, 8, 15, 16, 31, 32, 55, 56, 62], D <- [-1, 0, 1], S <- [1, -1]],
    All = [0, (1 bsl 63) - 1, -(1 bsl 63) | Edges],
    ?assertEqual(All, probe_nif:echo_ints(All)).

float_encodings_test() ->
    All = [0.0, -0.0, 5.0e-324, 2.2250738585072014e-308, 1.7976931348623157e308, -1.5],
    ?assertEqual([<<F/float>> || F <- All], [<<F/float>> || F <- probe_nif:echo_floats(All)]).

binary_kinds_test() ->
    Big = binary:copy(<<"0123456789abcdef">>, 1 bsl 20),
    Part = binary:part(Big, 7, 1000),
    <<_:3/bytes, Tail/bytes>> = Part,
    Made = <<<<X>> || X <- lists:seq(0, 255)>>,
    [?assertEqual(B, probe_nif:echo_bytes(B)) || B <- [<<>>, <<0>>, Made, binary:copy(<<1>>, 64), Part, Tail, Big]].

%% --- arguments that must be refused

integer_ranges_test() ->
    Types = [{i8, -128, 127}, {i16, -32768, 32767}, {i32, -(1 bsl 31), (1 bsl 31) - 1},
             {i64, -(1 bsl 63), (1 bsl 63) - 1}, {u8, 0, 255}, {u16, 0, 65535},
             {u32, 0, (1 bsl 32) - 1}, {u64, 0, (1 bsl 64) - 1}],
    [begin
        With = fun(V) -> setelement(2, plain(), setelement(At, zeros(), V)) end,
        Expected = <<"Int in the range of ", (atom_to_binary(Type))/binary>>,
        [?assertEqual(With(V), probe_nif:echo(With(V))) || V <- [Min, Max]],
        [?refused(1, Expected, probe_nif:echo(With(V))) || V <- [Min - 1, Max + 1, 1 bsl 64, -(1 bsl 64), 1 bsl 3000]]
     end || {At, {Type, Min, Max}} <- lists:enumerate(2, Types)].

wrong_kinds_test() ->
    ?refused(1, _, probe_nif:add(a, b)),
    ?refused(2, _, probe_nif:add(1, 2.0)),
    ?refused(1, <<"Float">>, probe_nif:echo_floats([1.0, 1])),
    ?refused(1, <<"a proper list">>, probe_nif:echo_ints([300 | 301])),
    ?refused(1, <<"BitArray">>, probe_nif:echo_bytes(<<1:3>>)),
    ?refused(1, <<"BitArray">>, probe_nif:echo_bytes("text")),
    %% Not UTF-8: a stray byte, a cut character, a surrogate and an overlong NUL.
    [?refused(1, <<"String">>, probe_nif:check([B])) || B <- [<<255>>, <<195>>, <<237, 160, 128>>, <<192, 128>>]],
    ?refused(1, _, probe_nif:echo(setelement(7, plain(), 101))).

one_wrong_part_anywhere_is_refused_test_() ->
    {timeout, 60, fun() ->
        seed(),
        [?refused(1, _, probe_nif:echo(spoil(everything()))) || _ <- lists:seq(1, 3000)]
    end}.

any_term_is_answered_or_refused_test_() ->
    {timeout, 60, fun() ->
        seed(),
        Functions = [echo, echo_ints, echo_floats, echo_bytes, echo_tree, echo_tree_dirty, echo_wide, check],
        [begin
            X = term(5),
            [try probe_nif:F(X) of _ -> ok
             catch error:{bad_argument, 1, Expected} when is_binary(Expected) -> ok
             end || F <- Functions]
         end || _ <- lists:seq(1, 3000)]
    end}.

%% --- results that aren't a plain value

typed_errors_carry_data_test() ->
    ?assertEqual({ok, 1}, probe_nif:check([<<"a">>])),
    ?assertEqual({error, empty}, probe_nif:check([])),
    ?assertEqual({error, {too_long, 2, [<<"a">>, <<"b">>, <<"c">>]}}, probe_nif:check([<<"a">>, <<"b">>, <<"c">>])).

infinite_and_nan_results_test() ->
    [?assertError(unrepresentable_result, probe_nif:not_finite(X)) || X <- [1.0, -1.0, 0.0]].

traps_say_what_happened_test() ->
    Max = (1 bsl 63) - 1,
    trapped(<<"integer_overflow">>, fun() -> probe_nif:add(Max, 1) end),
    trapped(<<"integer_overflow">>, fun() -> probe_nif:sum([Max, 1]) end),
    trapped(<<"integer_overflow">>, fun() -> probe_nif:divide(-Max - 1, -1) end),
    trapped(<<"division_by_zero">>, fun() -> probe_nif:divide(1, 0) end),
    trapped(<<"index 9 out of bounds">>, fun() -> probe_nif:pick(<<1>>, 9) end),
    trapped(<<"out_of_memory">>, fun() -> probe_nif:reserve(1 bsl 60) end),
    ?assertEqual(3, probe_nif:add(1, 2)).

%% --- the VM around the calls

each_caller_gets_its_own_answer_test_() ->
    {timeout, 60, fun() ->
        Work = fun(Me) ->
            [begin
                trapped(<<"index ", (integer_to_binary(Me))/binary, " out of">>, fun() -> probe_nif:pick(<<>>, Me) end),
                ?assertEqual(Me + I, probe_nif:add(Me, I)),
                ?refused(2, _, probe_nif:add(Me, x)),
                Tree = {node, leaf, Me, leaf},
                ?assertEqual(Tree, probe_nif:echo_tree_dirty(Tree))
             end || I <- lists:seq(1, 300)]
        end,
        Workers = [spawn_monitor(fun() -> Work(Me) end) || Me <- lists:seq(1, 8 * erlang:system_info(schedulers))],
        [receive {'DOWN', Ref, process, Pid, Why} -> ?assertEqual(normal, Why) end || {Pid, Ref} <- Workers]
    end}.

ordinary_calls_work_while_every_dirty_scheduler_is_busy_test_() ->
    {timeout, 60, fun() ->
        Spinners = [spawn_monitor(fun spin_until_told/0) || _ <- lists:seq(1, erlang:system_info(dirty_cpu_schedulers_online))],
        [?assertEqual(I + 1, probe_nif:add(I, 1)) || I <- lists:seq(1, 1000)],
        [Pid ! stop || {Pid, _} <- Spinners],
        [receive {'DOWN', Ref, process, _, Why} -> ?assertEqual(normal, Why) end || {_, Ref} <- Spinners]
    end}.

%% Compares the call with the busy time of the dirty schedulers over the same period, so a slow
%% machine changes both.
a_dirty_function_runs_on_a_dirty_scheduler_test_() ->
    {timeout, 60, fun() ->
        erlang:system_flag(scheduler_wall_time, true),
        Before = dirty_busy(),
        {Took, _} = timer:tc(fun() -> probe_nif:spin(300000000) end, native),
        Busy = dirty_busy() - Before,
        erlang:system_flag(scheduler_wall_time, false),
        ?assert(Busy > Took / 2)
    end}.

a_caller_killed_mid_call_test_() ->
    {timeout, 60, fun() ->
        Callers = [spawn_monitor(fun spin_until_told/0) || _ <- lists:seq(1, 4)],
        timer:sleep(20),
        [exit(Pid, kill) || {Pid, _} <- Callers],
        [receive {'DOWN', Ref, process, _, Why} -> ?assertEqual(killed, Why) end || {_, Ref} <- Callers],
        %% The native calls end after their callers did.
        ?assert(is_integer(probe_nif:spin(300000000))),
        ?assertEqual(3, probe_nif:add(1, 2))
    end}.

reloading_the_module_test() ->
    [begin
        code:purge(probe_nif),
        ?assertEqual({module, probe_nif}, code:load_file(probe_nif)),
        ?assertEqual(N + 1, probe_nif:add(N, 1))
     end || N <- lists:seq(1, 50)].

a_missing_library_test() ->
    %% The module looks for priv beside its own folder, so a copy elsewhere finds none.
    Real = filename:dirname(code:which(probe_nif)),
    App = string:trim(os:cmd("mktemp -d")),
    Copy = filename:join(App, "ebin"),
    ok = file:make_dir(Copy),
    {ok, _} = file:copy(filename:join(Real, "probe_nif.beam"), filename:join(Copy, "probe_nif.beam")),
    try
        in_new_vm([], fun(Peer) ->
            true = peer:call(Peer, code, del_path, [Real]),
            true = peer:call(Peer, code, add_patha, [Copy]),
            ?assertEqual({error, on_load_failure}, peer:call(Peer, code, load_file, [probe_nif]))
        end)
    after
        file:del_dir_r(App)
    end.

%% A new VM with half the default stacks, because running out of stack kills the VM and because the
%% limit must leave room for types bigger than these.
deep_terms_on_small_stacks_test_() ->
    {timeout, 60, fun() ->
        in_new_vm(["+sssdcpu", "20", "+sss", "64"], fun(Peer) ->
            Call = fun(F, X) -> peer:call(Peer, probe_nif, F, [X], 30000) end,
            [begin
                ?assertEqual(Nest(127), Call(F, Nest(127))),
                [?refused(1, <<"at most 128 levels of nesting">>, Call(F, Nest(N)))
                 || N <- [128, 129, 100000]]
             end || {F, Nest} <- [{echo_tree, fun tree/1}, {echo_tree_dirty, fun tree/1},
                                  {echo_wide, fun wide/1}, {echo_wide_dirty, fun wide/1}]],
            ?assertEqual(3, peer:call(Peer, probe_nif, add, [1, 2]))
        end)
    end}.

%% Each round moves 4 GB, so losing even a twentieth of it would show.
calls_give_their_memory_back_test_() ->
    {timeout, 120, fun() ->
        Ok = binary:copy(<<"a">>, 1 bsl 20),
        Bad = [Ok, <<255>>],
        Round = fun(N) ->
            [begin
                probe_nif:echo_bytes(Ok),
                ?refused(1, _, probe_nif:check(Bad)),
                {error, _} = probe_nif:check([Ok, <<>>, <<>>])
             end || _ <- lists:seq(1, N)],
            erlang:garbage_collect()
        end,
        Round(50),
        Before = resident_mb(),
        Round(1300),
        ?assert(resident_mb() - Before < 200)
    end}.

%% --- helpers

spin_until_told() ->
    probe_nif:spin(50000000),
    receive stop -> ok after 0 -> spin_until_told() end.

dirty_busy() ->
    Normal = erlang:system_info(schedulers),
    Dirty = erlang:system_info(dirty_cpu_schedulers),
    lists:sum([Active || {Id, Active, _} <- erlang:statistics(scheduler_wall_time), Id > Normal, Id =< Normal + Dirty]).

seed() ->
    Seed = erlang:unique_integer([positive]) bxor erlang:system_time(),
    ?debugFmt("rand seed ~p", [Seed]),
    rand:seed(exsss, Seed).

trapped(Text, Call) ->
    try Call() of Value -> error({no_trap, Value})
    catch error:{blood_trap, Message} -> ?assertNotEqual(nomatch, binary:match(Message, Text))
    end.

in_new_vm(Args, Run) ->
    {ok, Peer, _} = peer:start_link(#{connection => standard_io, args => Args ++ ["-pa" | code:get_path()]}),
    try Run(Peer) after peer:stop(Peer) end.

resident_mb() -> list_to_integer(string:trim(os:cmd("ps -o rss= -p " ++ os:getpid()))) div 1024.

tree(0) -> leaf;
tree(N) -> lists:foldl(fun(I, Below) -> {node, Below, I, leaf} end, leaf, lists:seq(1, N)).

wide(N) ->
    Link = fun(_, Below) ->
        {link, <<"a">>, [<<"b">>], #{<<"c">> => 1}, {some, <<"d">>}, {<<"e">>, <<"f">>, <<"g">>}, {ok, <<"h">>}, Below}
    end,
    lists:foldl(Link, 'end', lists:seq(1, N)).

zeros() -> {ints, 0, 0, 0, 0, 0, 0, 0, 0}.
plain() -> {everything, zeros(), <<>>, [], #{}, {error, ping}, 0, nil}.

everything() ->
    Bits = [8, 16, 32, 64],
    Signed = [rand:uniform(1 bsl B) - 1 - (1 bsl (B - 1)) || B <- Bits],
    Unsigned = [rand:uniform(1 bsl B) - 1 || B <- Bits],
    Index = #{text() => many(fun() -> pick([none, {some, rand:uniform(1 bsl 40)}]) end) || _ <- lists:seq(1, rand:uniform(4))},
    Outcome = pick([{ok, {-rand:uniform(1 bsl 50), text(), pick([true, false])}}, {error, event()}]),
    {everything, list_to_tuple([ints | Signed ++ Unsigned]), rand:bytes(rand:uniform(100)), many(fun event/0),
     Index, Outcome, rand:uniform(101) - 1, nil}.

event() ->
    pick([ping, {note, text(), pick([true, false])}, {moved, {rand:normal(), rand:normal()}, many(fun text/0)}]).

text() -> unicode:characters_to_binary([pick([0, $a, $\n, 233, 8364, 128512, 1114111]) || _ <- lists:seq(1, rand:uniform(6))]).
many(Make) -> [Make() || _ <- lists:seq(2, rand:uniform(6))].
pick(Items) -> lists:nth(rand:uniform(length(Items)), Items).

%% Values that no type accepts.
alien() ->
    pick([self(), make_ref(), fun() -> ok end, [300 | 301], <<1:3>>, 1 bsl 70, -(1 bsl 70), {}, {alone}, no_such_name]).

%% Replaces one part, at any depth.
spoil(X) when is_tuple(X), tuple_size(X) > 0 ->
    At = rand:uniform(tuple_size(X)),
    here_or(fun() -> setelement(At, X, spoil(element(At, X))) end);
spoil([_ | _] = X) ->
    {Before, [Item | After]} = lists:split(rand:uniform(length(X)) - 1, X),
    here_or(fun() -> Before ++ [spoil(Item) | After] end);
spoil(X) when map_size(X) > 0 ->
    Key = pick(maps:keys(X)),
    here_or(fun() -> X#{Key := spoil(maps:get(Key, X))} end);
spoil(_) -> alien().

here_or(Deeper) -> case rand:uniform(8) of 1 -> alien(); _ -> Deeper() end.

%% Any term, often close to a valid one.
term(0) -> pick([alien(), text(), rand:uniform(300), rand:normal(), ping, leaf, none, nil, true, [], #{}]);
term(N) ->
    case rand:uniform(7) of
        1 -> term(0);
        2 -> [term(N - 1) || _ <- lists:seq(1, rand:uniform(4))];
        3 -> #{term(N - 1) => term(N - 1)};
        4 -> {pick([some, ok, error]), term(N - 1)};
        5 -> {node, term(N - 1), rand:uniform(1000), leaf};
        6 -> list_to_tuple([term(N - 1) || _ <- lists:seq(1, rand:uniform(9))]);
        7 -> everything()
    end.
