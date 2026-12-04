/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * XPC objects, as Apple's XPC reference describes them: dictionaries,
 * arrays, strings, numbers, booleans, UUIDs, data and dates, counted by
 * xpc_retain and xpc_release (freemac 1.319). Ferry has no XPC services,
 * so these are never sent anywhere; programs build them to pass settings
 * to a library, as QEMU builds a dictionary that describes the network it
 * asks vmnet for (vmnet.c), and read the dictionaries a library answers
 * with.
 *
 * A type is named by the address of its type object (XPC_TYPE_DICTIONARY
 * is &_xpc_type_dictionary), and the two booleans are objects of their own
 * (XPC_BOOL_TRUE is &_xpc_bool_true). Objects are not locked: as on a Mac,
 * a program changes one object from one thread at a time. A call given
 * something that isn't one of these objects does nothing and answers
 * nothing (AltTab sets values in a dictionary Ferry never made).
 */
#define _GNU_SOURCE
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "ferry.h"

void *_Block_copy(const void *);
void _Block_release(const void *);

/* the type objects; their contents don't matter, only their addresses */
struct xpc_type { const char *name; };
const struct xpc_type ferry_xpc_type_dictionary = {"dictionary"}, ferry_xpc_type_array = {"array"},
                      ferry_xpc_type_string = {"string"}, ferry_xpc_type_uint64 = {"uint64"},
                      ferry_xpc_type_int64 = {"int64"}, ferry_xpc_type_bool = {"bool"},
                      ferry_xpc_type_uuid = {"uuid"}, ferry_xpc_type_data = {"data"},
                      ferry_xpc_type_double = {"double"}, ferry_xpc_type_date = {"date"},
                      ferry_xpc_type_null = {"null"}, ferry_xpc_type_error = {"error"},
                      ferry_xpc_type_connection = {"connection"}, ferry_xpc_type_endpoint = {"endpoint"},
                      ferry_xpc_type_fd = {"fd"}, ferry_xpc_type_shmem = {"shmem"};

#define XPC_MAGIC 0x58504321u

struct entry { char *key; struct xobj *value; };
struct xobj {
    uint32_t magic;
    int refs;            /* < 0: never freed (the booleans and null) */
    const struct xpc_type *type;
    union {
        struct { struct entry *items; size_t count, cap; } dict;
        struct { struct xobj **items; size_t count, cap; } array;
        struct { char *s; size_t len; } string;
        struct { void *bytes; size_t len; } data;
        uint64_t u;
        int64_t i;
        double d;
        bool b;
        unsigned char uuid[16];
    };
};

struct xobj ferry_xpc_bool_true = {XPC_MAGIC, -1, &ferry_xpc_type_bool, {.b = true}};
struct xobj ferry_xpc_bool_false = {XPC_MAGIC, -1, &ferry_xpc_type_bool, {.b = false}};
static struct xobj xpc_null = {XPC_MAGIC, -1, &ferry_xpc_type_null, {.u = 0}};

static struct xobj *as(void *o, const struct xpc_type *type)
{
    struct xobj *x = o;
    if (!x || x->magic != XPC_MAGIC || (type && x->type != type))
        return NULL;
    return x;
}

static struct xobj *make(const struct xpc_type *type)
{
    struct xobj *x = calloc(1, sizeof *x);
    if (x) {
        x->magic = XPC_MAGIC;
        x->refs = 1;
        x->type = type;
    }
    return x;
}

static void *mac_xpc_retain(void *o)
{
    struct xobj *x = as(o, NULL);
    if (x && x->refs >= 0)
        __atomic_add_fetch(&x->refs, 1, __ATOMIC_RELAXED);
    return o;
}

static void mac_xpc_release(void *o)
{
    struct xobj *x = as(o, NULL);
    if (!x || x->refs < 0 || __atomic_sub_fetch(&x->refs, 1, __ATOMIC_ACQ_REL) > 0)
        return;
    if (x->type == &ferry_xpc_type_dictionary) {
        for (size_t i = 0; i < x->dict.count; i++) {
            free(x->dict.items[i].key);
            mac_xpc_release(x->dict.items[i].value);
        }
        free(x->dict.items);
    } else if (x->type == &ferry_xpc_type_array) {
        for (size_t i = 0; i < x->array.count; i++)
            mac_xpc_release(x->array.items[i]);
        free(x->array.items);
    } else if (x->type == &ferry_xpc_type_string) {
        free(x->string.s);
    } else if (x->type == &ferry_xpc_type_data) {
        free(x->data.bytes);
    }
    x->magic = 0;
    free(x);
}

static const void *mac_xpc_get_type(void *o)
{
    struct xobj *x = as(o, NULL);
    return x ? x->type : NULL;
}

/* ---- simple values --------------------------------------------------------- */

static void *mac_xpc_string_create(const char *s)
{
    struct xobj *x = make(&ferry_xpc_type_string);
    if (x) {
        x->string.s = strdup(s ? s : "");
        x->string.len = strlen(x->string.s);
    }
    return x;
}
static void *mac_xpc_string_create_with_format(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    char *s = NULL;
    if (vasprintf(&s, fmt, ap) < 0)
        s = NULL;
    va_end(ap);
    void *x = mac_xpc_string_create(s);
    free(s);
    return x;
}
static const char *mac_xpc_string_get_string_ptr(void *o)
{
    struct xobj *x = as(o, &ferry_xpc_type_string);
    return x ? x->string.s : NULL;
}
static size_t mac_xpc_string_get_length(void *o)
{
    struct xobj *x = as(o, &ferry_xpc_type_string);
    return x ? x->string.len : 0;
}

static void *mac_xpc_uint64_create(uint64_t v)
{
    struct xobj *x = make(&ferry_xpc_type_uint64);
    if (x) x->u = v;
    return x;
}
static uint64_t mac_xpc_uint64_get_value(void *o)
{
    struct xobj *x = as(o, &ferry_xpc_type_uint64);
    return x ? x->u : 0;
}
static void *mac_xpc_int64_create(int64_t v)
{
    struct xobj *x = make(&ferry_xpc_type_int64);
    if (x) x->i = v;
    return x;
}
static int64_t mac_xpc_int64_get_value(void *o)
{
    struct xobj *x = as(o, &ferry_xpc_type_int64);
    return x ? x->i : 0;
}
static void *mac_xpc_double_create(double v)
{
    struct xobj *x = make(&ferry_xpc_type_double);
    if (x) x->d = v;
    return x;
}
static double mac_xpc_double_get_value(void *o)
{
    struct xobj *x = as(o, &ferry_xpc_type_double);
    return x ? x->d : 0;
}
static void *mac_xpc_bool_create(bool v) { return v ? &ferry_xpc_bool_true : &ferry_xpc_bool_false; }
static bool mac_xpc_bool_get_value(void *o)
{
    struct xobj *x = as(o, &ferry_xpc_type_bool);
    return x ? x->b : false;
}
static void *mac_xpc_null_create(void) { return &xpc_null; }
static void *mac_xpc_uuid_create(const unsigned char *uuid)
{
    struct xobj *x = make(&ferry_xpc_type_uuid);
    if (x && uuid) memcpy(x->uuid, uuid, 16);
    return x;
}
static const unsigned char *mac_xpc_uuid_get_bytes(void *o)
{
    struct xobj *x = as(o, &ferry_xpc_type_uuid);
    return x ? x->uuid : NULL;
}
static void *mac_xpc_data_create(const void *bytes, size_t len)
{
    struct xobj *x = make(&ferry_xpc_type_data);
    if (x) {
        x->data.bytes = malloc(len ? len : 1);
        if (len && bytes) memcpy(x->data.bytes, bytes, len);
        x->data.len = len;
    }
    return x;
}
static const void *mac_xpc_data_get_bytes_ptr(void *o)
{
    struct xobj *x = as(o, &ferry_xpc_type_data);
    return x ? x->data.bytes : NULL;
}
static size_t mac_xpc_data_get_length(void *o)
{
    struct xobj *x = as(o, &ferry_xpc_type_data);
    return x ? x->data.len : 0;
}
static size_t mac_xpc_data_get_bytes(void *o, void *buf, size_t off, size_t len)
{
    struct xobj *x = as(o, &ferry_xpc_type_data);
    if (!x || off >= x->data.len)
        return 0;
    if (len > x->data.len - off) len = x->data.len - off;
    memcpy(buf, (char *)x->data.bytes + off, len);
    return len;
}

/* nanoseconds since 1970 (kitty's kitten, a Go program, asks for the
 * current one at start; freemac 1.269) */
static void *mac_xpc_date_create(int64_t ns)
{
    struct xobj *x = make(&ferry_xpc_type_date);
    if (x) x->i = ns;
    return x;
}
static void *mac_xpc_date_create_from_current(void)
{
    struct timespec t;
    clock_gettime(CLOCK_REALTIME, &t);
    return mac_xpc_date_create((int64_t)t.tv_sec * 1000000000 + t.tv_nsec);
}
static int64_t mac_xpc_date_get_value(void *o)
{
    struct xobj *x = as(o, &ferry_xpc_type_date);
    return x ? x->i : 0;
}

/* ---- dictionaries ---------------------------------------------------------- */

static struct entry *find(struct xobj *d, const char *key)
{
    for (size_t i = 0; i < d->dict.count; i++)
        if (!strcmp(d->dict.items[i].key, key))
            return &d->dict.items[i];
    return NULL;
}

/* Sets a key, taking the value's reference (NULL removes the key). */
static void put(void *dict, const char *key, struct xobj *value)
{
    struct xobj *d = as(dict, &ferry_xpc_type_dictionary);
    if (!d || !key) {
        mac_xpc_release(value);
        return;
    }
    struct entry *e = find(d, key);
    if (e) {
        mac_xpc_release(e->value);
        if (value) {
            e->value = value;
        } else {
            free(e->key);
            *e = d->dict.items[--d->dict.count];
        }
        return;
    }
    if (!value)
        return;
    if (d->dict.count == d->dict.cap) {
        size_t cap = d->dict.cap ? d->dict.cap * 2 : 8;
        struct entry *n = realloc(d->dict.items, cap * sizeof *n);
        if (!n) {
            mac_xpc_release(value);
            return;
        }
        d->dict.items = n;
        d->dict.cap = cap;
    }
    d->dict.items[d->dict.count++] = (struct entry){strdup(key), value};
}

static void *mac_xpc_dictionary_create(const char *const *keys, void *const *values, size_t count)
{
    struct xobj *d = make(&ferry_xpc_type_dictionary);
    for (size_t i = 0; d && keys && values && i < count; i++)
        if (as(values[i], NULL))
            put(d, keys[i], mac_xpc_retain(values[i]));
    return d;
}
static void *mac_xpc_dictionary_create_empty(void) { return make(&ferry_xpc_type_dictionary); }
static size_t mac_xpc_dictionary_get_count(void *o)
{
    struct xobj *d = as(o, &ferry_xpc_type_dictionary);
    return d ? d->dict.count : 0;
}
static void *mac_xpc_dictionary_get_value(void *o, const char *key)
{
    struct xobj *d = as(o, &ferry_xpc_type_dictionary);
    struct entry *e = d && key ? find(d, key) : NULL;
    return e ? e->value : NULL;
}
static void mac_xpc_dictionary_set_value(void *o, const char *key, void *value)
{
    put(o, key, as(value, NULL) ? mac_xpc_retain(value) : NULL);
}
static void mac_xpc_dictionary_set_string(void *o, const char *key, const char *v) { put(o, key, mac_xpc_string_create(v)); }
static void mac_xpc_dictionary_set_uint64(void *o, const char *key, uint64_t v) { put(o, key, mac_xpc_uint64_create(v)); }
static void mac_xpc_dictionary_set_int64(void *o, const char *key, int64_t v) { put(o, key, mac_xpc_int64_create(v)); }
static void mac_xpc_dictionary_set_double(void *o, const char *key, double v) { put(o, key, mac_xpc_double_create(v)); }
static void mac_xpc_dictionary_set_bool(void *o, const char *key, bool v) { put(o, key, mac_xpc_bool_create(v)); }
static void mac_xpc_dictionary_set_uuid(void *o, const char *key, const unsigned char *v) { put(o, key, mac_xpc_uuid_create(v)); }
static void mac_xpc_dictionary_set_data(void *o, const char *key, const void *b, size_t n) { put(o, key, mac_xpc_data_create(b, n)); }
static void mac_xpc_dictionary_set_date(void *o, const char *key, int64_t v) { put(o, key, mac_xpc_date_create(v)); }
static const char *mac_xpc_dictionary_get_string(void *o, const char *key) { return mac_xpc_string_get_string_ptr(mac_xpc_dictionary_get_value(o, key)); }
static uint64_t mac_xpc_dictionary_get_uint64(void *o, const char *key) { return mac_xpc_uint64_get_value(mac_xpc_dictionary_get_value(o, key)); }
static int64_t mac_xpc_dictionary_get_int64(void *o, const char *key) { return mac_xpc_int64_get_value(mac_xpc_dictionary_get_value(o, key)); }
static double mac_xpc_dictionary_get_double(void *o, const char *key) { return mac_xpc_double_get_value(mac_xpc_dictionary_get_value(o, key)); }
static bool mac_xpc_dictionary_get_bool(void *o, const char *key) { return mac_xpc_bool_get_value(mac_xpc_dictionary_get_value(o, key)); }
static const unsigned char *mac_xpc_dictionary_get_uuid(void *o, const char *key) { return mac_xpc_uuid_get_bytes(mac_xpc_dictionary_get_value(o, key)); }
static int64_t mac_xpc_dictionary_get_date(void *o, const char *key) { return mac_xpc_date_get_value(mac_xpc_dictionary_get_value(o, key)); }
static const void *mac_xpc_dictionary_get_data(void *o, const char *key, size_t *len)
{
    void *v = mac_xpc_dictionary_get_value(o, key);
    if (len) *len = mac_xpc_data_get_length(v);
    return mac_xpc_data_get_bytes_ptr(v);
}

/* bool (^applier)(const char *key, xpc_object_t value) */
static bool mac_xpc_dictionary_apply(void *o, void *block)
{
    struct xobj *d = as(o, &ferry_xpc_type_dictionary);
    if (!d || !block)
        return true;
    bool (*invoke)(void *, const char *, void *) = *(bool (**)(void *, const char *, void *))((char *)block + 16);
    for (size_t i = 0; i < d->dict.count; i++)
        if (!invoke(block, d->dict.items[i].key, d->dict.items[i].value))
            return false;
    return true;
}

/* ---- arrays ---------------------------------------------------------------- */

#define XPC_ARRAY_APPEND ((size_t)-1)

static void array_put(void *o, size_t index, struct xobj *value)
{
    struct xobj *a = as(o, &ferry_xpc_type_array);
    if (!a || !value) {
        mac_xpc_release(value);
        return;
    }
    if (index != XPC_ARRAY_APPEND && index < a->array.count) {
        mac_xpc_release(a->array.items[index]);
        a->array.items[index] = value;
        return;
    }
    if (a->array.count == a->array.cap) {
        size_t cap = a->array.cap ? a->array.cap * 2 : 8;
        struct xobj **n = realloc(a->array.items, cap * sizeof *n);
        if (!n) {
            mac_xpc_release(value);
            return;
        }
        a->array.items = n;
        a->array.cap = cap;
    }
    a->array.items[a->array.count++] = value;
}

static void *mac_xpc_array_create(void *const *objects, size_t count)
{
    struct xobj *a = make(&ferry_xpc_type_array);
    for (size_t i = 0; a && objects && i < count; i++)
        if (as(objects[i], NULL))
            array_put(a, XPC_ARRAY_APPEND, mac_xpc_retain(objects[i]));
    return a;
}
static void *mac_xpc_array_create_empty(void) { return make(&ferry_xpc_type_array); }
static size_t mac_xpc_array_get_count(void *o)
{
    struct xobj *a = as(o, &ferry_xpc_type_array);
    return a ? a->array.count : 0;
}
static void *mac_xpc_array_get_value(void *o, size_t i)
{
    struct xobj *a = as(o, &ferry_xpc_type_array);
    return a && i < a->array.count ? a->array.items[i] : NULL;
}
static void mac_xpc_array_append_value(void *o, void *v)
{
    if (as(v, NULL))
        array_put(o, XPC_ARRAY_APPEND, mac_xpc_retain(v));
}
static void mac_xpc_array_set_value(void *o, size_t i, void *v)
{
    if (as(v, NULL))
        array_put(o, i, mac_xpc_retain(v));
}
static void mac_xpc_array_set_string(void *o, size_t i, const char *v) { array_put(o, i, mac_xpc_string_create(v)); }
static void mac_xpc_array_set_uint64(void *o, size_t i, uint64_t v) { array_put(o, i, mac_xpc_uint64_create(v)); }
static void mac_xpc_array_set_int64(void *o, size_t i, int64_t v) { array_put(o, i, mac_xpc_int64_create(v)); }
static void mac_xpc_array_set_bool(void *o, size_t i, bool v) { array_put(o, i, mac_xpc_bool_create(v)); }
static const char *mac_xpc_array_get_string(void *o, size_t i) { return mac_xpc_string_get_string_ptr(mac_xpc_array_get_value(o, i)); }
static uint64_t mac_xpc_array_get_uint64(void *o, size_t i) { return mac_xpc_uint64_get_value(mac_xpc_array_get_value(o, i)); }
static int64_t mac_xpc_array_get_int64(void *o, size_t i) { return mac_xpc_int64_get_value(mac_xpc_array_get_value(o, i)); }
static bool mac_xpc_array_get_bool(void *o, size_t i) { return mac_xpc_bool_get_value(mac_xpc_array_get_value(o, i)); }

/* bool (^applier)(size_t index, xpc_object_t value) */
static bool mac_xpc_array_apply(void *o, void *block)
{
    struct xobj *a = as(o, &ferry_xpc_type_array);
    if (!a || !block)
        return true;
    bool (*invoke)(void *, size_t, void *) = *(bool (**)(void *, size_t, void *))((char *)block + 16);
    for (size_t i = 0; i < a->array.count; i++)
        if (!invoke(block, i, a->array.items[i]))
            return false;
    return true;
}

/* ---- copies, comparisons and descriptions ---------------------------------- */

static void *mac_xpc_copy(void *o)
{
    struct xobj *x = as(o, NULL);
    if (!x)
        return NULL;
    if (x->type == &ferry_xpc_type_dictionary) {
        struct xobj *d = make(&ferry_xpc_type_dictionary);
        for (size_t i = 0; d && i < x->dict.count; i++)
            put(d, x->dict.items[i].key, mac_xpc_copy(x->dict.items[i].value));
        return d;
    }
    if (x->type == &ferry_xpc_type_array) {
        struct xobj *a = make(&ferry_xpc_type_array);
        for (size_t i = 0; a && i < x->array.count; i++)
            array_put(a, XPC_ARRAY_APPEND, mac_xpc_copy(x->array.items[i]));
        return a;
    }
    if (x->type == &ferry_xpc_type_string)
        return mac_xpc_string_create(x->string.s);
    if (x->type == &ferry_xpc_type_data)
        return mac_xpc_data_create(x->data.bytes, x->data.len);
    if (x->refs < 0)
        return x;
    struct xobj *c = make(x->type);
    if (c) {
        uint32_t magic = c->magic;
        int refs = c->refs;
        *c = *x;
        c->magic = magic;
        c->refs = refs;
    }
    return c;
}

static bool mac_xpc_equal(void *a, void *b)
{
    struct xobj *x = as(a, NULL), *y = as(b, NULL);
    if (!x || !y || x->type != y->type)
        return false;
    if (x == y)
        return true;
    if (x->type == &ferry_xpc_type_dictionary) {
        if (x->dict.count != y->dict.count)
            return false;
        for (size_t i = 0; i < x->dict.count; i++) {
            struct entry *e = find(y, x->dict.items[i].key);
            if (!e || !mac_xpc_equal(x->dict.items[i].value, e->value))
                return false;
        }
        return true;
    }
    if (x->type == &ferry_xpc_type_array) {
        if (x->array.count != y->array.count)
            return false;
        for (size_t i = 0; i < x->array.count; i++)
            if (!mac_xpc_equal(x->array.items[i], y->array.items[i]))
                return false;
        return true;
    }
    if (x->type == &ferry_xpc_type_string)
        return !strcmp(x->string.s, y->string.s);
    if (x->type == &ferry_xpc_type_data)
        return x->data.len == y->data.len && !memcmp(x->data.bytes, y->data.bytes, x->data.len);
    if (x->type == &ferry_xpc_type_uuid)
        return !memcmp(x->uuid, y->uuid, 16);
    if (x->type == &ferry_xpc_type_bool)
        return x->b == y->b;
    if (x->type == &ferry_xpc_type_double)
        return x->d == y->d;
    return x->u == y->u;
}

static void describe(struct xobj *x, FILE *f)
{
    if (!x) {
        fputs("(null)", f);
    } else if (x->type == &ferry_xpc_type_dictionary) {
        fputs("{ ", f);
        for (size_t i = 0; i < x->dict.count; i++) {
            fprintf(f, "%s\"%s\" => ", i ? ", " : "", x->dict.items[i].key);
            describe(x->dict.items[i].value, f);
        }
        fputs(" }", f);
    } else if (x->type == &ferry_xpc_type_array) {
        fputs("[ ", f);
        for (size_t i = 0; i < x->array.count; i++) {
            if (i) fputs(", ", f);
            describe(x->array.items[i], f);
        }
        fputs(" ]", f);
    } else if (x->type == &ferry_xpc_type_string) {
        fprintf(f, "\"%s\"", x->string.s);
    } else if (x->type == &ferry_xpc_type_bool) {
        fputs(x->b ? "true" : "false", f);
    } else if (x->type == &ferry_xpc_type_int64 || x->type == &ferry_xpc_type_date) {
        fprintf(f, "%lld", (long long)x->i);
    } else if (x->type == &ferry_xpc_type_double) {
        fprintf(f, "%g", x->d);
    } else if (x->type == &ferry_xpc_type_uuid) {
        for (int i = 0; i < 16; i++)
            fprintf(f, "%s%02X", i == 4 || i == 6 || i == 8 || i == 10 ? "-" : "", x->uuid[i]);
    } else if (x->type == &ferry_xpc_type_data) {
        fprintf(f, "<data: %zu bytes>", x->data.len);
    } else if (x->type == &ferry_xpc_type_null) {
        fputs("null", f);
    } else {
        fprintf(f, "%llu", (unsigned long long)x->u);
    }
}

static char *mac_xpc_copy_description(void *o)
{
    char *s = NULL;
    size_t n = 0;
    FILE *f = open_memstream(&s, &n);
    if (!f)
        return strdup("");
    describe(as(o, NULL), f);
    fclose(f);
    return s;
}

const struct ferry_symbol ferry_xpc_symbols[] = {
    {"xpc_retain", mac_xpc_retain},
    {"xpc_release", mac_xpc_release},
    {"xpc_get_type", mac_xpc_get_type},
    {"xpc_copy", mac_xpc_copy},
    {"xpc_equal", mac_xpc_equal},
    {"xpc_copy_description", mac_xpc_copy_description},
    {"xpc_string_create", mac_xpc_string_create},
    {"xpc_string_create_with_format", mac_xpc_string_create_with_format},
    {"xpc_string_get_string_ptr", mac_xpc_string_get_string_ptr},
    {"xpc_string_get_length", mac_xpc_string_get_length},
    {"xpc_uint64_create", mac_xpc_uint64_create},
    {"xpc_uint64_get_value", mac_xpc_uint64_get_value},
    {"xpc_int64_create", mac_xpc_int64_create},
    {"xpc_int64_get_value", mac_xpc_int64_get_value},
    {"xpc_double_create", mac_xpc_double_create},
    {"xpc_double_get_value", mac_xpc_double_get_value},
    {"xpc_bool_create", mac_xpc_bool_create},
    {"xpc_bool_get_value", mac_xpc_bool_get_value},
    {"xpc_null_create", mac_xpc_null_create},
    {"xpc_uuid_create", mac_xpc_uuid_create},
    {"xpc_uuid_get_bytes", mac_xpc_uuid_get_bytes},
    {"xpc_data_create", mac_xpc_data_create},
    {"xpc_data_get_bytes_ptr", mac_xpc_data_get_bytes_ptr},
    {"xpc_data_get_length", mac_xpc_data_get_length},
    {"xpc_data_get_bytes", mac_xpc_data_get_bytes},
    {"xpc_date_create", mac_xpc_date_create},
    {"xpc_date_create_from_current", mac_xpc_date_create_from_current},
    {"xpc_date_get_value", mac_xpc_date_get_value},
    {"xpc_dictionary_create", mac_xpc_dictionary_create},
    {"xpc_dictionary_create_empty", mac_xpc_dictionary_create_empty},
    {"xpc_dictionary_get_count", mac_xpc_dictionary_get_count},
    {"xpc_dictionary_get_value", mac_xpc_dictionary_get_value},
    {"xpc_dictionary_set_value", mac_xpc_dictionary_set_value},
    {"xpc_dictionary_set_string", mac_xpc_dictionary_set_string},
    {"xpc_dictionary_set_uint64", mac_xpc_dictionary_set_uint64},
    {"xpc_dictionary_set_int64", mac_xpc_dictionary_set_int64},
    {"xpc_dictionary_set_double", mac_xpc_dictionary_set_double},
    {"xpc_dictionary_set_bool", mac_xpc_dictionary_set_bool},
    {"xpc_dictionary_set_uuid", mac_xpc_dictionary_set_uuid},
    {"xpc_dictionary_set_data", mac_xpc_dictionary_set_data},
    {"xpc_dictionary_set_date", mac_xpc_dictionary_set_date},
    {"xpc_dictionary_get_string", mac_xpc_dictionary_get_string},
    {"xpc_dictionary_get_uint64", mac_xpc_dictionary_get_uint64},
    {"xpc_dictionary_get_int64", mac_xpc_dictionary_get_int64},
    {"xpc_dictionary_get_double", mac_xpc_dictionary_get_double},
    {"xpc_dictionary_get_bool", mac_xpc_dictionary_get_bool},
    {"xpc_dictionary_get_uuid", mac_xpc_dictionary_get_uuid},
    {"xpc_dictionary_get_data", mac_xpc_dictionary_get_data},
    {"xpc_dictionary_get_date", mac_xpc_dictionary_get_date},
    {"xpc_dictionary_apply", mac_xpc_dictionary_apply},
    {"xpc_array_create", mac_xpc_array_create},
    {"xpc_array_create_empty", mac_xpc_array_create_empty},
    {"xpc_array_get_count", mac_xpc_array_get_count},
    {"xpc_array_get_value", mac_xpc_array_get_value},
    {"xpc_array_append_value", mac_xpc_array_append_value},
    {"xpc_array_set_value", mac_xpc_array_set_value},
    {"xpc_array_set_string", mac_xpc_array_set_string},
    {"xpc_array_set_uint64", mac_xpc_array_set_uint64},
    {"xpc_array_set_int64", mac_xpc_array_set_int64},
    {"xpc_array_set_bool", mac_xpc_array_set_bool},
    {"xpc_array_get_string", mac_xpc_array_get_string},
    {"xpc_array_get_uint64", mac_xpc_array_get_uint64},
    {"xpc_array_get_int64", mac_xpc_array_get_int64},
    {"xpc_array_get_bool", mac_xpc_array_get_bool},
    {"xpc_array_apply", mac_xpc_array_apply},
    {"_xpc_bool_true", &ferry_xpc_bool_true},
    {"_xpc_bool_false", &ferry_xpc_bool_false},
    {"_xpc_type_dictionary", (void *)&ferry_xpc_type_dictionary},
    {"_xpc_type_array", (void *)&ferry_xpc_type_array},
    {"_xpc_type_string", (void *)&ferry_xpc_type_string},
    {"_xpc_type_uint64", (void *)&ferry_xpc_type_uint64},
    {"_xpc_type_int64", (void *)&ferry_xpc_type_int64},
    {"_xpc_type_bool", (void *)&ferry_xpc_type_bool},
    {"_xpc_type_uuid", (void *)&ferry_xpc_type_uuid},
    {"_xpc_type_data", (void *)&ferry_xpc_type_data},
    {"_xpc_type_double", (void *)&ferry_xpc_type_double},
    {"_xpc_type_date", (void *)&ferry_xpc_type_date},
    {"_xpc_type_null", (void *)&ferry_xpc_type_null},
    {"_xpc_type_error", (void *)&ferry_xpc_type_error},
    {"_xpc_type_connection", (void *)&ferry_xpc_type_connection},
    {"_xpc_type_endpoint", (void *)&ferry_xpc_type_endpoint},
    {"_xpc_type_fd", (void *)&ferry_xpc_type_fd},
    {"_xpc_type_shmem", (void *)&ferry_xpc_type_shmem},
    {NULL, NULL},
};
