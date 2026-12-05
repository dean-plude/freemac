/* SPDX-License-Identifier: GPL-3.0-or-later
 * libffi's closures as a Mac program sees them (freemac 1.330, Gaphor's GTK
 * callbacks through GObject Introspection): a closure keeps its cif, its
 * function and its user data at the places a Mac's libffi puts them, after
 * 24 bytes of trampoline, and calling its code runs the function. */
#include <dlfcn.h>
#include <stdio.h>
#include <stddef.h>

typedef struct ffi_type {
    size_t size;
    unsigned short alignment, type;
    struct ffi_type **elements;
} ffi_type;
typedef struct {
    int abi;
    unsigned nargs;
    ffi_type **arg_types, *rtype;
    unsigned bytes, flags;
} ffi_cif;
/* a Mac's x86-64 libffi: 24 bytes of trampoline, then these */
typedef struct {
    char tramp[24];
    ffi_cif *cif;
    void (*fun)(ffi_cif *, void *, void **, void *);
    void *user_data;
} ffi_closure;

static void add(ffi_cif *cif, void *ret, void **args, void *user_data)
{
    *(long *)ret = *(int *)args[0] + *(int *)args[1] + *(int *)user_data;
}

int main(void)
{
    void *lib = dlopen("/usr/lib/libffi.dylib", RTLD_NOW);
    if (!lib) {
        printf("no libffi\n");
        return 1;
    }
    void *(*closure_alloc)(size_t, void **) = dlsym(lib, "ffi_closure_alloc");
    void (*closure_free)(void *) = dlsym(lib, "ffi_closure_free");
    int (*prep_cif)(ffi_cif *, int, unsigned, ffi_type *, ffi_type **) = dlsym(lib, "ffi_prep_cif");
    int (*prep_closure)(ffi_closure *, ffi_cif *, void *, void *, void *) = dlsym(lib, "ffi_prep_closure_loc");
    ffi_type *sint = dlsym(lib, "ffi_type_sint32"), *slong = dlsym(lib, "ffi_type_sint64");
    if (!closure_alloc || !closure_free || !prep_cif || !prep_closure || !sint || !slong) {
        printf("missing calls\n");
        return 1;
    }
    ffi_type *args[2] = {sint, sint};
    ffi_cif cif;
    printf("prep cif: %d\n", prep_cif(&cif, 2 /* FFI_UNIX64, the default */, 2, slong, args));
    void *code = NULL;
    ffi_closure *c = closure_alloc(sizeof(ffi_closure), &code);
    printf("closure: %s, code: %s\n", c ? "yes" : "no", code ? "yes" : "no");
    int extra = 100;
    printf("prep closure: %d\n", prep_closure(c, &cif, add, &extra, code));
    printf("cif at 24: %s\n", c->cif == &cif ? "yes" : "no");
    printf("function at 32: %s\n", c->fun == add ? "yes" : "no");
    printf("user data at 40: %s\n", c->user_data == &extra ? "yes" : "no");
    long (*f)(int, int) = (long (*)(int, int))code;
    printf("called: %ld\n", f(2, 3));
    extra = 1000;
    printf("called again: %ld\n", f(20, 22));
    closure_free(c);
    printf("freed\n");
    return 0;
}
