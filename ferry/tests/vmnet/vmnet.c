/* SPDX-License-Identifier: GPL-3.0-or-later
 * vmnet (freemac 1.319), as QEMU uses it for UTM's Shared and Bridged
 * networks: the interfaces that can be bridged, an interface started with
 * its addresses, a frame written and the answer read when the event block
 * says one waits, a bridged machine's own address told to the network,
 * and the failures a program shows. Run against tests/vmnet/service.py,
 * a stand-in for freemac-vmnet on FREEMAC_VMNET_SOCKET. */
#include <dispatch/dispatch.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <vmnet/vmnet.h>

static dispatch_queue_t q;

static interface_ref start(xpc_object_t desc, vmnet_return_t *status, size_t *max)
{
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block vmnet_return_t st = 0;
    __block size_t mp = 0;
    interface_ref i = vmnet_start_interface(desc, q, ^(vmnet_return_t s, xpc_object_t param) {
        st = s;
        if (s == VMNET_SUCCESS) {
            mp = xpc_dictionary_get_uint64(param, vmnet_max_packet_size_key);
            const char *a = xpc_dictionary_get_string(param, vmnet_start_address_key);
            printf("  started: mtu %llu, largest frame %zu", (unsigned long long)xpc_dictionary_get_uint64(param, vmnet_mtu_key), mp);
            if (a)
                printf(", addresses %s to %s, mask %s", a, xpc_dictionary_get_string(param, vmnet_end_address_key),
                       xpc_dictionary_get_string(param, vmnet_subnet_mask_key));
            const char *mac = xpc_dictionary_get_string(param, vmnet_mac_address_key);
            printf(", an address of its own: %s\n", mac && strlen(mac) == 17 ? "yes" : "no");
        }
        dispatch_semaphore_signal(done);
    });
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    *status = st;
    if (max)
        *max = mp;
    return i;
}

/* Writes one frame, waits for the event block, and prints what comes back. */
static void round_trip(interface_ref i, size_t max, const char *payload)
{
    dispatch_semaphore_t ready = dispatch_semaphore_create(0);
    vmnet_interface_set_event_callback(i, VMNET_INTERFACE_PACKETS_AVAILABLE, q,
                                       ^(interface_event_t event, xpc_object_t param) {
        if (event == VMNET_INTERFACE_PACKETS_AVAILABLE)
            dispatch_semaphore_signal(ready);
    });
    unsigned char frame[64] = {0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x02, 0, 0, 0, 0, 0x01, 0x88, 0xb5};
    size_t len = 14 + strlen(payload);
    memcpy(frame + 14, payload, strlen(payload));
    struct iovec out = {frame, len};
    struct vmpktdesc w = {len, &out, 1, 0};
    int n = 1;
    vmnet_return_t s = vmnet_write(i, &w, &n);
    printf("  wrote %d frame%s: %s\n", n, n == 1 ? "" : "s", s == VMNET_SUCCESS ? "ok" : "failed");
    if (dispatch_semaphore_wait(ready, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC))) {
        printf("  no event\n");
        return;
    }
    char *buf = malloc(4 * max);
    struct iovec in[4];
    struct vmpktdesc r[4];
    for (int k = 0; k < 4; k++) {
        in[k] = (struct iovec){buf + k * max, max};
        r[k] = (struct vmpktdesc){max, &in[k], 1, 0};
    }
    n = 4;
    s = vmnet_read(i, r, &n);
    printf("  event, then read %d frame%s (%s)\n", n, n == 1 ? "" : "s", s == VMNET_SUCCESS ? "ok" : "failed");
    for (int k = 0; k < n; k++) {
        const char *f = buf + k * max;
        printf("    %.*s, to %s\n", (int)r[k].vm_pkt_size - 14, f + 14,
               !memcmp(f, "\x02\0\0\0\0\x01", 6) ? "the machine" : "everyone");
    }
    n = 4;
    vmnet_read(i, r, &n);
    printf("  nothing more waits: %s\n", n == 0 ? "yes" : "no");
    free(buf);
}

static void stop(interface_ref i)
{
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block vmnet_return_t st = 0;
    vmnet_return_t s = vmnet_stop_interface(i, q, ^(vmnet_return_t status) {
        st = status;
        dispatch_semaphore_signal(done);
    });
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    printf("  stopped: %s, %s\n", s == VMNET_SUCCESS ? "ok" : "failed", st == VMNET_SUCCESS ? "ok" : "failed");
}

int main(void)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    q = dispatch_queue_create("vmnet test", DISPATCH_QUEUE_SERIAL);

    xpc_object_t list = vmnet_copy_shared_interface_list();
    printf("can be bridged:");
    xpc_array_apply(list, ^bool(size_t n, xpc_object_t v) {
        printf(" %s", xpc_string_get_string_ptr(v));
        return true;
    });
    printf("\n");
    xpc_release(list);

    printf("shared network:\n");
    xpc_object_t d = xpc_dictionary_create(NULL, NULL, 0);
    xpc_dictionary_set_uint64(d, vmnet_operation_mode_key, VMNET_SHARED_MODE);
    xpc_dictionary_set_bool(d, vmnet_allocate_mac_address_key, false);
    xpc_dictionary_set_bool(d, vmnet_enable_isolation_key, true);
    vmnet_return_t s;
    size_t max;
    interface_ref i = start(d, &s, &max);
    xpc_release(d);
    printf("  status %d, interface %s\n", s, i ? "yes" : "none");
    if (i) {
        round_trip(i, max, "hello");
        stop(i);
    }

    printf("bridged to eth9:\n");
    d = xpc_dictionary_create(NULL, NULL, 0);
    xpc_dictionary_set_uint64(d, vmnet_operation_mode_key, VMNET_BRIDGED_MODE);
    xpc_dictionary_set_string(d, vmnet_shared_interface_name_key, "eth9");
    i = start(d, &s, &max);
    xpc_release(d);
    printf("  status %d, interface %s\n", s, i ? "yes" : "none");
    if (i) {
        /* the echo, then the network's note of the machine's address */
        round_trip(i, max, "dhcp");
        stop(i);
    }

    printf("bridged to a connection that isn't there:\n");
    d = xpc_dictionary_create(NULL, NULL, 0);
    xpc_dictionary_set_uint64(d, vmnet_operation_mode_key, VMNET_BRIDGED_MODE);
    xpc_dictionary_set_string(d, vmnet_shared_interface_name_key, "nope0");
    i = start(d, &s, NULL);
    printf("  status %d, interface %s\n", s, i ? "yes" : "none");

    printf("with the service not running:\n");
    setenv("FREEMAC_VMNET_SOCKET", "/nonexistent/vmnet.sock", 1);
    xpc_dictionary_set_uint64(d, vmnet_operation_mode_key, VMNET_HOST_MODE);
    i = start(d, &s, NULL);
    printf("  status %d, interface %s\n", s, i ? "yes" : "none");
    xpc_release(d);
    return 0;
}
