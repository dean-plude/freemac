/* SPDX-License-Identifier: GPL-3.0-or-later
 * XPC objects (freemac 1.319): dictionaries, arrays and the values in
 * them, as QEMU builds one for vmnet and reads vmnet's answer. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <xpc/xpc.h>

int main(void)
{
    xpc_object_t d = xpc_dictionary_create(NULL, NULL, 0);
    xpc_dictionary_set_uint64(d, "mode", 1001);
    xpc_dictionary_set_string(d, "start", "192.168.64.2");
    xpc_dictionary_set_bool(d, "isolated", true);
    xpc_dictionary_set_int64(d, "offset", -5);
    unsigned char u[16];
    for (int i = 0; i < 16; i++) u[i] = (unsigned char)(i * 17);
    xpc_dictionary_set_uuid(d, "id", u);
    xpc_dictionary_set_data(d, "bytes", "abc", 3);
    printf("dictionary: %zu values, a dictionary: %s\n", xpc_dictionary_get_count(d),
           xpc_get_type(d) == XPC_TYPE_DICTIONARY ? "yes" : "no");
    printf("  mode %llu, start %s, isolated %s, offset %lld\n",
           (unsigned long long)xpc_dictionary_get_uint64(d, "mode"), xpc_dictionary_get_string(d, "start"),
           xpc_dictionary_get_bool(d, "isolated") ? "yes" : "no", (long long)xpc_dictionary_get_int64(d, "offset"));
    printf("  uuid kept: %s\n", !memcmp(xpc_dictionary_get_uuid(d, "id"), u, 16) ? "yes" : "no");
    size_t n = 0;
    const char *b = xpc_dictionary_get_data(d, "bytes", &n);
    printf("  data: %zu bytes, %.3s\n", n, b);
    printf("  missing key: %s, wrong kind: %llu\n", xpc_dictionary_get_value(d, "nope") ? "found" : "none",
           (unsigned long long)xpc_dictionary_get_uint64(d, "start"));
    printf("  isolated is the true object: %s\n",
           xpc_dictionary_get_value(d, "isolated") == XPC_BOOL_TRUE ? "yes" : "no");
    xpc_dictionary_set_uint64(d, "mode", 1000);
    xpc_dictionary_set_value(d, "offset", NULL);
    printf("  replaced: %llu, removed: %zu values left\n",
           (unsigned long long)xpc_dictionary_get_uint64(d, "mode"), xpc_dictionary_get_count(d));
    __block int keys = 0;
    xpc_dictionary_apply(d, ^bool(const char *key, xpc_object_t value) {
        keys++;
        return true;
    });
    printf("  applied to %d keys\n", keys);

    xpc_object_t a = xpc_array_create(NULL, 0);
    xpc_array_set_string(a, XPC_ARRAY_APPEND, "eth0");
    xpc_array_set_string(a, XPC_ARRAY_APPEND, "enp3s0");
    xpc_object_t s = xpc_string_create("wlan0");
    xpc_array_append_value(a, s);
    xpc_release(s);
    printf("array: %zu, second %s, third %s\n", xpc_array_get_count(a), xpc_array_get_string(a, 1),
           xpc_string_get_string_ptr(xpc_array_get_value(a, 2)));
    const char *want = "enp3s0";
    bool none = xpc_array_apply(a, ^bool(size_t i, xpc_object_t v) {
        return strcmp(xpc_string_get_string_ptr(v), want) != 0;
    });
    printf("  enp3s0 found by apply: %s\n", none ? "no" : "yes");

    xpc_object_t c = xpc_copy(d);
    printf("copy equal: %s\n", xpc_equal(c, d) ? "yes" : "no");
    xpc_dictionary_set_string(c, "start", "10.0.0.2");
    printf("changed copy equal: %s, original start %s\n", xpc_equal(c, d) ? "yes" : "no",
           xpc_dictionary_get_string(d, "start"));
    xpc_object_t inner = xpc_dictionary_create(NULL, NULL, 0);
    xpc_dictionary_set_value(inner, "list", a);
    xpc_dictionary_set_double(inner, "ratio", 1.5);
    char *desc = xpc_copy_description(inner);
    printf("description: %s\n", desc);
    free(desc);
    xpc_retain(a);
    xpc_release(inner);
    printf("array kept by its own reference: %zu\n", xpc_array_get_count(a));
    xpc_release(a);
    xpc_release(c);
    xpc_release(d);
    printf("not an XPC object: %zu\n", xpc_dictionary_get_count((xpc_object_t)"plain"));
    return 0;
}
