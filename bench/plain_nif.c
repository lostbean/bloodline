/* The benchmark's functions as a C programmer would write them, without Bloodline. */
#include <erl_nif.h>
#include <string.h>

static ERL_NIF_TERM nothing(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[]) {
    (void)argc; (void)argv;
    return enif_make_atom(env, "nil");
}

static ERL_NIF_TERM add(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[]) {
    ErlNifSInt64 a, b, total;
    (void)argc;
    if (!enif_get_int64(env, argv[0], &a) || !enif_get_int64(env, argv[1], &b) || __builtin_add_overflow(a, b, &total))
        return enif_make_badarg(env);
    return enif_make_int64(env, total);
}

static ERL_NIF_TERM sum(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[]) {
    ERL_NIF_TERM head, tail = argv[0];
    ErlNifSInt64 item, total = 0;
    (void)argc;
    while (enif_get_list_cell(env, tail, &head, &tail))
        if (!enif_get_int64(env, head, &item) || __builtin_add_overflow(total, item, &total)) return enif_make_badarg(env);
    return enif_is_empty_list(env, tail) ? enif_make_int64(env, total) : enif_make_badarg(env);
}

static ERL_NIF_TERM upcase(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[]) {
    ErlNifBinary in;
    ERL_NIF_TERM term;
    (void)argc;
    if (!enif_inspect_binary(env, argv[0], &in)) return enif_make_badarg(env);
    unsigned char *out = enif_make_new_binary(env, in.size, &term);
    for (size_t i = 0; i < in.size; i++) out[i] = in.data[i] >= 'a' && in.data[i] <= 'z' ? in.data[i] - 32 : in.data[i];
    return term;
}

static ErlNifFunc functions[] = {{"nothing", 0, nothing, 0}, {"add", 2, add, 0}, {"sum", 1, sum, 0}, {"upcase", 1, upcase, 0}};
ERL_NIF_INIT(plain_nif, functions, NULL, NULL, NULL, NULL)
