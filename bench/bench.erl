%% Times each function in Blood, in a plain C NIF and in Erlang. Run it with bench/run.sh.
-module(bench).
-export([main/1, sum/1, upcase/1]).

-define(SAMPLES, 7).

main([Ms]) ->
    Goal = list_to_integer(Ms) * 1000,
    io:format("OTP ~s, ~s, ~p ms a sample, median of ~p (slowest)~n~n",
              [erlang:system_info(otp_release), erlang:system_info(system_architecture), Goal div 1000, ?SAMPLES]),
    io:format("~-34s~22s~22s~22s~n", ["", "Blood", "C NIF", "Erlang"]),
    [row(Goal, Name, Calls) || {Name, Calls} <- same_work()],
    io:format("~n~-34s~22s~n", ["Blood only", "Blood"]),
    [row(Goal, Name, [Call]) || {Name, Call} <- blood_only()],
    io:format("~n~-34s~22s~22s~n", ["Millions of calls a second", "Blood", "C NIF"]),
    [parallel(Goal, N) || N <- lists:usort([1, 2, 4, erlang:system_info(schedulers_online)])],
    halt(0).

same_work() ->
    [{"no arguments, no result", [fun() -> probe_nif:nothing() end, fun() -> plain_nif:nothing() end, none]},
     {"add two integers", [fun() -> probe_nif:add(1000, 2) end, fun() -> plain_nif:add(1000, 2) end, none]}]
    ++ [begin
            L = lists:seq(1000, 999 + N),
            {io_lib:format("sum ~p integers", [N]),
             same([fun() -> probe_nif:sum(L) end, fun() -> plain_nif:sum(L) end, fun() -> ?MODULE:sum(L) end])}
        end || N <- [10, 1000, 100000]]
    ++ [begin
            B = binary:copy(<<"abcdefgh">>, N div 8),
            {io_lib:format("upper-case ~s", [Size]),
             same([fun() -> probe_nif:upcase(B) end, fun() -> plain_nif:upcase(B) end, fun() -> ?MODULE:upcase(B) end])}
        end || {N, Size} <- [{64, "64 B"}, {1 bsl 16, "64 KB"}, {1 bsl 20, "1 MB"}]].

blood_only() ->
    Ints = {ints, 1, 2, 3, 4, 5, 6, 7, 8},
    Value = {everything, Ints, <<"blob">>, [ping, {note, <<"a">>, true}, {moved, {1.0, 2.0}, [<<"b">>]}],
             #{<<"k">> => [none, {some, 1}]}, {error, ping}, 50, nil},
    Tree = fun T(0) -> leaf; T(N) -> {node, T(N - 1), N, T(N - 1)} end,
    Thousand = Tree(10),
    Floats = [float(N) || N <- lists:seq(1, 1000)],
    [{"echo a nested struct", fun() -> probe_nif:echo(Value) end},
     {"echo a tree of 1023 nodes", fun() -> probe_nif:echo_tree(Thousand) end},
     {"echo 1000 floats", fun() -> probe_nif:echo_floats(Floats) end},
     {"empty call on a dirty scheduler", fun() -> probe_nif:spin(0) end},
     {"a typed error", fun() -> probe_nif:check([]) end},
     {"a refused argument", fun() -> try probe_nif:add(1, x) catch error:_ -> ok end end},
     {"a trap", fun() -> try probe_nif:divide(1, 0) catch error:_ -> ok end end}].

sum(L) -> sum(L, 0).
sum([X | Rest], Total) -> sum(Rest, Total + X);
sum([], Total) -> Total.

upcase(B) -> << <<(if C >= $a, C =< $z -> C - 32; true -> C end)>> || <<C>> <= B >>.

%% Refuses to compare functions that disagree.
same(Calls) ->
    [_] = lists:usort([Call() || Call <- Calls]),
    Calls.

row(Goal, Name, Calls) ->
    io:format("~-34s~ts~n", [Name, [cell(Goal, Call) || Call <- Calls]]).

cell(_, none) -> io_lib:format("~22s", ["-"]);
cell(Goal, Call) ->
    Times = lists:sort(alone(fun() ->
        Count = calibrate(Goal, Call, 1),
        [begin erlang:garbage_collect(), time(Call, Count) * 1000 / Count end || _ <- lists:seq(1, ?SAMPLES)]
    end)),
    io_lib:format("~22ts", [[show(lists:nth((?SAMPLES + 1) div 2, Times)), " (", show(lists:last(Times)), ")"]]).

show(Ns) when Ns < 1000 -> io_lib:format("~.1f ns", [Ns]);
show(Ns) when Ns < 1000000 -> io_lib:format("~.1f us", [Ns / 1000]);
show(Ns) -> io_lib:format("~.1f ms", [Ns / 1000000]).

%% How many calls fill the goal.
calibrate(Goal, Call, Count) ->
    case time(Call, Count) of
        T when T * 4 < Goal -> calibrate(Goal, Call, Count * 4);
        T -> max(1, Count * Goal div max(T, 1))
    end.

time(Call, Count) ->
    Start = erlang:monotonic_time(),
    repeat(Call, Count),
    erlang:convert_time_unit(erlang:monotonic_time() - Start, native, microsecond).

repeat(_, 0) -> ok;
repeat(Call, N) -> Call(), repeat(Call, N - 1).

%% A fresh process, so one case's garbage doesn't slow the next.
alone(Run) ->
    {Pid, Ref} = spawn_monitor(fun() -> exit({done, Run()}) end),
    receive {'DOWN', Ref, process, Pid, {done, Result}} -> Result end.

parallel(Goal, N) ->
    Rate = fun(Call) ->
        Count = calibrate(Goal, Call, 1),
        Start = erlang:monotonic_time(),
        Workers = [spawn_monitor(fun() -> repeat(Call, Count) end) || _ <- lists:seq(1, N)],
        [receive {'DOWN', Ref, process, _, normal} -> ok end || {_, Ref} <- Workers],
        Us = erlang:convert_time_unit(erlang:monotonic_time() - Start, native, microsecond),
        io_lib:format("~22.1f", [N * Count / max(Us, 1)])
    end,
    io:format("~-34s~s~s~n", [io_lib:format("~p processes adding", [N]),
        Rate(fun() -> probe_nif:add(1000, 2) end), Rate(fun() -> plain_nif:add(1000, 2) end)]).
