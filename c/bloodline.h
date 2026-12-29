/* The part of every Bloodline NIF that doesn't change. The generated <module>_nif.c defines the
 * three names below and includes this once.
 *
 * Arguments go to Blood as one tuple in the external term format. Blood answers through
 * bloodline_reply, before its call returns and frees the buffer. */
#include <erl_nif.h>
#include <stdint.h>
#include <string.h>

#ifndef ERL_NIF_INIT
#error "erl_nif.h is not on the include path"
#endif

typedef struct {
    ErlNifEnv *env;
    ERL_NIF_TERM term;
    enum { BL_NONE, BL_OK, BL_REFUSED, BL_UNREADABLE } status;
} bloodline_answer;

extern void BLOODLINE_CALL(uint32_t index, const uint8_t *args, size_t args_len, uint64_t answer);
extern int32_t BLOODLINE_TRAP_CODE(void);
extern const char *BLOODLINE_TRAP_MSG(void);

/* Blood calls this by name, so it can't be static. Hidden, so two libraries keep their own. */
__attribute__((visibility("hidden")))
void bloodline_reply(uint64_t to, const uint8_t *bytes, size_t len) {
    bloodline_answer *a = (bloodline_answer *)(uintptr_t)to;
    if (len < 2 || enif_binary_to_term(a->env, bytes + 1, len - 1, &a->term, 0) == 0) {
        a->status = BL_UNREADABLE;
        return;
    }
    a->status = bytes[0] == 0 ? BL_OK : BL_REFUSED;
}

static ERL_NIF_TERM bloodline_binary(ErlNifEnv *env, const char *text) {
    ERL_NIF_TERM term;
    size_t len = text ? strlen(text) : 0;
    unsigned char *out = enif_make_new_binary(env, len, &term);
    if (len) memcpy(out, text, len);
    return term;
}

static ERL_NIF_TERM bloodline_call(ErlNifEnv *env, uint32_t index, int argc, const ERL_NIF_TERM argv[]) {
    ErlNifBinary args;
    bloodline_answer answer = {env, 0, BL_NONE};
    if (!enif_term_to_binary(env, enif_make_tuple_from_array(env, argv, (unsigned)argc), &args))
        return enif_raise_exception(env, enif_make_atom(env, "enomem"));
    BLOODLINE_CALL(index, args.data, args.size, (uint64_t)(uintptr_t)&answer);
    /* Read before any other Blood call on this thread, which would overwrite it. */
    int trapped = BLOODLINE_TRAP_CODE() != 0;
    enif_release_binary(&args);
    if (trapped)
        return enif_raise_exception(env, enif_make_tuple2(env, enif_make_atom(env, "blood_trap"),
                                                          bloodline_binary(env, BLOODLINE_TRAP_MSG())));
    if (answer.status == BL_OK) return answer.term;
    if (answer.status == BL_REFUSED) return enif_raise_exception(env, answer.term);
    /* A NaN or infinite float is the one value Blood can encode and Erlang can't read. */
    return enif_raise_exception(env, enif_make_atom(env, "unrepresentable_result"));
}

#define BLOODLINE_NIF(index)                                                                        \
    static ERL_NIF_TERM bloodline_nif_##index(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[]) { \
        return bloodline_call(env, index, argc, argv);                                              \
    }

/* Without it, Erlang refuses to load a new version of the module over a running one. */
static int bloodline_upgrade(ErlNifEnv *env, void **priv, void **old_priv, ERL_NIF_TERM info) {
    (void)env; (void)priv; (void)old_priv; (void)info;
    return 0;
}
