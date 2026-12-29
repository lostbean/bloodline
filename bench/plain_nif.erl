-module(plain_nif).
-export([nothing/0, add/2, sum/1, upcase/1]).
-on_load(init/0).

init() -> erlang:load_nif(filename:rootname(code:which(?MODULE)), 0).

nothing() -> erlang:nif_error(not_loaded).
add(_, _) -> erlang:nif_error(not_loaded).
sum(_) -> erlang:nif_error(not_loaded).
upcase(_) -> erlang:nif_error(not_loaded).
