/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * vmnet.framework, as Apple's vmnet reference describes it, over freemac's
 * networks for virtual machines (freemac 1.319). A virtualization app such
 * as UTM (through QEMU) starts an interface on a shared, host-only or
 * bridged network, then reads and writes the machine's Ethernet frames on
 * it, told by a block when frames arrive.
 *
 * Making a network needs root, so vmnet_start_interface asks the
 * freemac-vmnet service (build/overlay/usr/libexec/freemac-vmnet) over
 * /run/freemac-vmnet.sock, and gets back an open tap device whose frames
 * are the machine's. The connection stays open while the interface runs: a
 * bridged machine's own address is told over it once it sends a frame, and
 * closing it ends a bridged network. FREEMAC_VMNET_SOCKET names another
 * socket, for tests.
 *
 * vmnet_read and vmnet_write move frames with readv and writev; a thread
 * watches the tap and calls the event block on the program's queue when
 * frames wait, once until the program next reads.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/uio.h>
#include <sys/un.h>
#include <unistd.h>

#include "ferry.h"

void dispatch_async_f(void *queue, void *ctx, void (*fn)(void *));
void *_Block_copy(const void *);
void _Block_release(const void *);
void *dispatch_retain(void *);
void dispatch_release(void *);

/* xpc.c's calls, by their Mac names */
static void *(*x_dict_create)(const char *const *, void *const *, size_t);
static void (*x_set_u64)(void *, const char *, uint64_t);
static void (*x_set_str)(void *, const char *, const char *);
static uint64_t (*x_get_u64)(void *, const char *);
static const char *(*x_get_str)(void *, const char *);
static bool (*x_get_bool)(void *, const char *);
static void *(*x_array_create)(void *const *, size_t);
static void (*x_array_set_str)(void *, size_t, const char *);
static void (*x_release)(void *);

static void *xpc_call(const char *name)
{
    for (const struct ferry_symbol *s = ferry_xpc_symbols; s->name; s++)
        if (!strcmp(s->name, name))
            return s->addr;
    return NULL;
}
static void xpc_calls(void)
{
    if (x_release)
        return;
    x_dict_create = xpc_call("xpc_dictionary_create");
    x_set_u64 = xpc_call("xpc_dictionary_set_uint64");
    x_set_str = xpc_call("xpc_dictionary_set_string");
    x_get_u64 = xpc_call("xpc_dictionary_get_uint64");
    x_get_str = xpc_call("xpc_dictionary_get_string");
    x_get_bool = xpc_call("xpc_dictionary_get_bool");
    x_array_create = xpc_call("xpc_array_create");
    x_array_set_str = xpc_call("xpc_array_set_string");
    x_release = xpc_call("xpc_release");
}

enum {
    VMNET_SUCCESS = 1000,
    VMNET_FAILURE = 1001,
    VMNET_MEM_FAILURE = 1002,
    VMNET_INVALID_ARGUMENT = 1003,
    VMNET_SETUP_INCOMPLETE = 1004,
    VMNET_INVALID_ACCESS = 1005,
    VMNET_PACKET_TOO_BIG = 1006,
    VMNET_BUFFER_EXHAUSTED = 1007,
    VMNET_TOO_MANY_PACKETS = 1008,
    VMNET_SHARING_SERVICE_BUSY = 1009,
    VMNET_NOT_AUTHORIZED = 1010,
};
enum { VMNET_HOST_MODE = 1000, VMNET_SHARED_MODE = 1001, VMNET_BRIDGED_MODE = 1002 };
#define VMNET_INTERFACE_PACKETS_AVAILABLE (1u << 0)

/* the dictionary keys: the keys' names are vmnet's, their strings Ferry's */
#define KEY(name) static const char *const ferry_##name = #name;
KEY(vmnet_operation_mode_key)
KEY(vmnet_shared_interface_name_key)
KEY(vmnet_network_identifier_key)
KEY(vmnet_host_ip_address_key)
KEY(vmnet_host_subnet_mask_key)
KEY(vmnet_host_ipv6_address_key)
KEY(vmnet_allocate_mac_address_key)
KEY(vmnet_mac_address_key)
KEY(vmnet_mtu_key)
KEY(vmnet_max_packet_size_key)
KEY(vmnet_start_address_key)
KEY(vmnet_end_address_key)
KEY(vmnet_subnet_mask_key)
KEY(vmnet_enable_isolation_key)
KEY(vmnet_nat66_prefix_key)
KEY(vmnet_interface_id_key)
KEY(vmnet_estimated_packets_available_key)
KEY(vmnet_read_max_packets_key)
KEY(vmnet_write_max_packets_key)
KEY(vmnet_enable_checksum_offload_key)
KEY(vmnet_enable_tso_key)
KEY(vmnet_enable_virtio_header_key)
#undef KEY

struct vmpktdesc {
    size_t vm_pkt_size;
    struct iovec *vm_pkt_iov;
    uint32_t vm_pkt_iovcnt;
    uint32_t vm_flags;
};

#define VMNET_MAGIC 0x564d4e54u

struct iface {
    uint32_t magic;
    int tap;              /* the machine's frames */
    int sock;             /* the connection to freemac-vmnet */
    int stop[2];          /* tells the watching thread to end */
    bool bridged, mac_told;
    size_t max_packet;
    pthread_mutex_t lock;
    pthread_cond_t read_cond;
    pthread_t thread;
    bool watching, pending;
    void *queue, *block;  /* the event block, on the program's queue */
};

/* One line from the service, and the file it passed with it. */
static int ask(int sock, const char *request, char *line, size_t size, int *fd)
{
    if (send(sock, request, strlen(request), MSG_NOSIGNAL) < 0)
        return -1;
    char control[CMSG_SPACE(sizeof(int))];
    size_t got = 0;
    *fd = -1;
    while (got < size - 1) {
        struct iovec iov = {line + got, 1};
        struct msghdr m = {.msg_iov = &iov, .msg_iovlen = 1, .msg_control = control, .msg_controllen = sizeof control};
        ssize_t n = recvmsg(sock, &m, MSG_CMSG_CLOEXEC);
        if (n <= 0)
            return -1;
        for (struct cmsghdr *c = CMSG_FIRSTHDR(&m); c; c = CMSG_NXTHDR(&m, c))
            if (c->cmsg_level == SOL_SOCKET && c->cmsg_type == SCM_RIGHTS)
                memcpy(fd, CMSG_DATA(c), sizeof(int));
        if (line[got++] == '\n')
            break;
    }
    line[got ? got - 1 : 0] = 0;
    return 0;
}

static int connect_service(void)
{
    const char *path = getenv("FREEMAC_VMNET_SOCKET");
    if (!path || !*path)
        path = "/run/freemac-vmnet.sock";
    struct sockaddr_un a = {.sun_family = AF_UNIX};
    snprintf(a.sun_path, sizeof a.sun_path, "%s", path);
    int s = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (s < 0)
        return -1;
    if (connect(s, (struct sockaddr *)&a, sizeof a) < 0) {
        close(s);
        return -1;
    }
    return s;
}

/* ---- starting and stopping ------------------------------------------------- */

struct start_call {
    void *block;
    uint32_t status;
    void *param;
};
static void run_start(void *ctx)
{
    struct start_call *c = ctx;
    void (*invoke)(void *, uint32_t, void *) = *(void (**)(void *, uint32_t, void *))((char *)c->block + 16);
    invoke(c->block, c->status, c->param);
    _Block_release(c->block);
    if (c->param)
        x_release(c->param);
    free(c);
}
static void call_start(void *queue, void *block, uint32_t status, void *param)
{
    struct start_call *c = malloc(sizeof *c);
    if (!c || !block || !queue) {
        free(c);
        if (param)
            x_release(param);
        return;
    }
    c->block = _Block_copy(block);
    c->status = status;
    c->param = param;
    dispatch_async_f(queue, c, run_start);
}

static void *mac_vmnet_start_interface(void *desc, void *queue, void *handler)
{
    xpc_calls();
    if (!desc || !queue || !handler)
        return NULL;
    uint64_t mode = x_get_u64(desc, ferry_vmnet_operation_mode_key);
    char request[64];
    if (mode == VMNET_SHARED_MODE || mode == VMNET_HOST_MODE) {
        snprintf(request, sizeof request, "%s%s\n", mode == VMNET_SHARED_MODE ? "shared" : "host",
                 x_get_bool(desc, ferry_vmnet_enable_isolation_key) ? " isolated" : "");
        const char *start = x_get_str(desc, ferry_vmnet_start_address_key);
        if (start && ferry_verbose && strcmp(start, mode == VMNET_SHARED_MODE ? "192.168.64.2" : "192.168.128.2"))
            fprintf(stderr, "vmnet: freemac's networks for virtual machines have their own addresses; the "
                            "addresses the program asked for are not used\n");
    } else if (mode == VMNET_BRIDGED_MODE) {
        const char *ifname = x_get_str(desc, ferry_vmnet_shared_interface_name_key);
        if (!ifname || !*ifname || strpbrk(ifname, " \n")) {
            call_start(queue, handler, VMNET_INVALID_ARGUMENT, NULL);
            return NULL;
        }
        snprintf(request, sizeof request, "bridged %s\n", ifname);
    } else {
        call_start(queue, handler, VMNET_INVALID_ARGUMENT, NULL);
        return NULL;
    }

    int sock = connect_service(), tap = -1;
    char line[256] = "";
    if (sock < 0 || ask(sock, request, line, sizeof line, &tap) < 0 || strncmp(line, "ok ", 3) || tap < 0) {
        if (sock < 0)
            fprintf(stderr, "vmnet: freemac's network service for virtual machines isn't running "
                            "(freemac-vmnet.socket)\n");
        else if (!strncmp(line, "error ", 6))
            fprintf(stderr, "vmnet: %s\n", line + 6);
        else
            fprintf(stderr, "vmnet: freemac's network service for virtual machines didn't answer\n");
        if (sock >= 0)
            close(sock);
        if (tap >= 0)
            close(tap);
        call_start(queue, handler, VMNET_FAILURE, NULL);
        return NULL;
    }

    /* ok TAP MTU [START END MASK] */
    char name[32] = "", start[32] = "", end[32] = "", mask[32] = "";
    unsigned mtu = 1500;
    sscanf(line + 3, "%31s %u %31s %31s %31s", name, &mtu, start, end, mask);
    struct iface *i = calloc(1, sizeof *i);
    if (!i || pipe2(i->stop, O_CLOEXEC | O_NONBLOCK) < 0) {
        free(i);
        close(sock);
        close(tap);
        call_start(queue, handler, VMNET_MEM_FAILURE, NULL);
        return NULL;
    }
    fcntl(tap, F_SETFL, fcntl(tap, F_GETFL) | O_NONBLOCK);
    i->magic = VMNET_MAGIC;
    i->tap = tap;
    i->sock = sock;
    i->bridged = mode == VMNET_BRIDGED_MODE;
    i->max_packet = mtu + 14;
    pthread_mutex_init(&i->lock, NULL);
    pthread_cond_init(&i->read_cond, NULL);

    void *param = x_dict_create(NULL, NULL, 0);
    x_set_u64(param, ferry_vmnet_operation_mode_key, mode);
    x_set_u64(param, ferry_vmnet_mtu_key, mtu);
    x_set_u64(param, ferry_vmnet_max_packet_size_key, i->max_packet);
    x_set_u64(param, ferry_vmnet_read_max_packets_key, 256);
    x_set_u64(param, ferry_vmnet_write_max_packets_key, 256);
    if (*start) {
        x_set_str(param, ferry_vmnet_start_address_key, start);
        x_set_str(param, ferry_vmnet_end_address_key, end);
        x_set_str(param, ferry_vmnet_subnet_mask_key, mask);
    }
    /* a made-up address of its own, for a program that asked for one */
    unsigned char m[6];
    int r = open("/dev/urandom", O_RDONLY | O_CLOEXEC);
    if (r < 0 || read(r, m, 6) != 6)
        memset(m, 0x5a, 6);
    if (r >= 0)
        close(r);
    m[0] = (m[0] & 0xfe) | 0x02; /* locally administered, not multicast */
    char mac[24];
    snprintf(mac, sizeof mac, "%02x:%02x:%02x:%02x:%02x:%02x", m[0], m[1], m[2], m[3], m[4], m[5]);
    x_set_str(param, ferry_vmnet_mac_address_key, mac);
    call_start(queue, handler, VMNET_SUCCESS, param);
    return i;
}

static struct iface *as_iface(void *ref)
{
    struct iface *i = ref;
    return i && i->magic == VMNET_MAGIC ? i : NULL;
}

static void stop_watching(struct iface *i)
{
    pthread_mutex_lock(&i->lock);
    bool watching = i->watching;
    i->watching = false;
    pthread_cond_broadcast(&i->read_cond);
    pthread_mutex_unlock(&i->lock);
    if (watching) {
        ssize_t n = write(i->stop[1], "x", 1);
        (void)n;
        if (!pthread_equal(pthread_self(), i->thread))
            pthread_join(i->thread, NULL);
        else
            pthread_detach(i->thread);
        char buf[16];
        while (read(i->stop[0], buf, sizeof buf) > 0)
            ;
    }
    pthread_mutex_lock(&i->lock);
    if (i->block) {
        _Block_release(i->block);
        dispatch_release(i->queue);
        i->block = i->queue = NULL;
    }
    pthread_mutex_unlock(&i->lock);
}

struct status_call {
    void *block;
    uint32_t status;
};
static void run_status(void *ctx)
{
    struct status_call *c = ctx;
    void (*invoke)(void *, uint32_t) = *(void (**)(void *, uint32_t))((char *)c->block + 16);
    invoke(c->block, c->status);
    _Block_release(c->block);
    free(c);
}

static uint32_t mac_vmnet_stop_interface(void *ref, void *queue, void *handler)
{
    struct iface *i = as_iface(ref);
    if (!i)
        return VMNET_INVALID_ARGUMENT;
    stop_watching(i);
    i->magic = 0;
    close(i->tap);
    close(i->sock);
    close(i->stop[0]);
    close(i->stop[1]);
    pthread_mutex_destroy(&i->lock);
    pthread_cond_destroy(&i->read_cond);
    free(i);
    if (queue && handler) {
        struct status_call *c = malloc(sizeof *c);
        if (c) {
            c->block = _Block_copy(handler);
            c->status = VMNET_SUCCESS;
            dispatch_async_f(queue, c, run_status);
        }
    }
    return VMNET_SUCCESS;
}

/* ---- events ---------------------------------------------------------------- */

struct event_call {
    void *block;
    void *event;
};
static void run_event(void *ctx)
{
    struct event_call *c = ctx;
    void (*invoke)(void *, uint32_t, void *) = *(void (**)(void *, uint32_t, void *))((char *)c->block + 16);
    invoke(c->block, VMNET_INTERFACE_PACKETS_AVAILABLE, c->event);
    _Block_release(c->block);
    x_release(c->event);
    free(c);
}

static void *watch(void *arg)
{
    struct iface *i = arg;
    for (;;) {
        /* wait until the program has read what the last event told of */
        pthread_mutex_lock(&i->lock);
        while (i->watching && i->pending)
            pthread_cond_wait(&i->read_cond, &i->lock);
        bool go_on = i->watching;
        pthread_mutex_unlock(&i->lock);
        if (!go_on)
            return NULL;
        struct pollfd p[2] = {{i->tap, POLLIN, 0}, {i->stop[0], POLLIN, 0}};
        if (poll(p, 2, -1) < 0) {
            if (errno == EINTR)
                continue;
            return NULL;
        }
        if (p[1].revents)
            return NULL;
        if (!(p[0].revents & POLLIN)) {
            if (p[0].revents & (POLLERR | POLLHUP | POLLNVAL))
                return NULL;
            continue;
        }
        pthread_mutex_lock(&i->lock);
        if (i->watching && i->block) {
            struct event_call *c = malloc(sizeof *c);
            if (c) {
                i->pending = true;
                c->block = _Block_copy(i->block);
                c->event = x_dict_create(NULL, NULL, 0);
                x_set_u64(c->event, ferry_vmnet_estimated_packets_available_key, 1);
                dispatch_async_f(i->queue, c, run_event);
            }
        }
        pthread_mutex_unlock(&i->lock);
    }
}

static uint32_t mac_vmnet_interface_set_event_callback(void *ref, uint32_t mask, void *queue, void *block)
{
    struct iface *i = as_iface(ref);
    if (!i)
        return VMNET_INVALID_ARGUMENT;
    stop_watching(i);
    if (!(mask & VMNET_INTERFACE_PACKETS_AVAILABLE) || !queue || !block)
        return VMNET_SUCCESS; /* events off */
    pthread_mutex_lock(&i->lock);
    i->block = _Block_copy(block);
    i->queue = dispatch_retain(queue);
    i->pending = false;
    i->watching = true;
    pthread_mutex_unlock(&i->lock);
    if (pthread_create(&i->thread, NULL, watch, i)) {
        i->watching = false;
        return VMNET_FAILURE;
    }
    return VMNET_SUCCESS;
}

/* ---- frames ---------------------------------------------------------------- */

static uint32_t mac_vmnet_read(void *ref, struct vmpktdesc *packets, int *count)
{
    struct iface *i = as_iface(ref);
    if (!i || !packets || !count || *count < 0)
        return VMNET_INVALID_ARGUMENT;
    int want = *count, got = 0;
    for (; got < want; got++) {
        struct vmpktdesc *p = &packets[got];
        ssize_t n = readv(i->tap, p->vm_pkt_iov, (int)p->vm_pkt_iovcnt);
        if (n < 0) {
            if (errno == EINTR) {
                got--;
                continue;
            }
            break;
        }
        p->vm_pkt_size = (size_t)n;
        p->vm_flags = 0;
    }
    *count = got;
    pthread_mutex_lock(&i->lock);
    i->pending = false;
    pthread_cond_signal(&i->read_cond);
    pthread_mutex_unlock(&i->lock);
    return VMNET_SUCCESS;
}

static uint32_t mac_vmnet_write(void *ref, struct vmpktdesc *packets, int *count)
{
    struct iface *i = as_iface(ref);
    if (!i || !packets || !count || *count < 0)
        return VMNET_INVALID_ARGUMENT;
    int want = *count, sent = 0;
    for (; sent < want; sent++) {
        struct vmpktdesc *p = &packets[sent];
        if (p->vm_pkt_size > i->max_packet)
            return *count = sent, VMNET_PACKET_TOO_BIG;
        if (i->bridged && !i->mac_told && p->vm_pkt_iovcnt && p->vm_pkt_iov[0].iov_len >= 12) {
            /* a bridged machine's frames come in by its own address, which
             * the network learns from its first frame out */
            const unsigned char *f = p->vm_pkt_iov[0].iov_base;
            char line[32];
            snprintf(line, sizeof line, "mac %02x:%02x:%02x:%02x:%02x:%02x\n", f[6], f[7], f[8], f[9], f[10], f[11]);
            ssize_t n = send(i->sock, line, strlen(line), MSG_NOSIGNAL);
            (void)n;
            i->mac_told = true;
        }
        ssize_t n;
        do
            n = writev(i->tap, p->vm_pkt_iov, (int)p->vm_pkt_iovcnt);
        while (n < 0 && errno == EINTR);
        if (n < 0) {
            if (errno == EAGAIN) {
                struct pollfd w = {i->tap, POLLOUT, 0};
                poll(&w, 1, 100);
                sent--;
                continue;
            }
            break;
        }
    }
    *count = sent;
    return VMNET_SUCCESS;
}

/* ---- interfaces that can be bridged ----------------------------------------- */

static void *mac_vmnet_copy_shared_interface_list(void)
{
    xpc_calls();
    void *list = x_array_create(NULL, 0);
    int sock = connect_service(), fd = -1;
    char line[1024] = "";
    if (sock >= 0 && ask(sock, "list\n", line, sizeof line, &fd) == 0 && !strncmp(line, "list", 4)) {
        char *save = NULL;
        for (char *w = strtok_r(line + 4, " ", &save); w; w = strtok_r(NULL, " ", &save))
            x_array_set_str(list, (size_t)-1, w);
    }
    if (fd >= 0)
        close(fd);
    if (sock >= 0)
        close(sock);
    return list;
}

/* ---- vmnet's network objects (macOS 26), which UTM links for Apple's own
 * virtualization: none are made, so it uses QEMU's networks ------------------- */

static void *mac_vmnet_network_configuration_create(uint32_t mode, uint32_t *status)
{
    if (status)
        *status = VMNET_FAILURE;
    if (ferry_verbose)
        fprintf(stderr, "vmnet: vmnet_network_configuration_create isn't available; Ferry's virtual machines "
                        "use vmnet_start_interface\n");
    return NULL;
}
static uint32_t mac_vmnet_network_configuration_set_ipv4_subnet(void *config, const void *subnet, const void *mask)
{
    return VMNET_FAILURE;
}
static void *mac_vmnet_network_create(void *config, uint32_t *status)
{
    if (status)
        *status = VMNET_FAILURE;
    return NULL;
}

static const struct ferry_symbol vmnet_symbols[] = {
    {"vmnet_start_interface", mac_vmnet_start_interface},
    {"vmnet_stop_interface", mac_vmnet_stop_interface},
    {"vmnet_interface_set_event_callback", mac_vmnet_interface_set_event_callback},
    {"vmnet_read", mac_vmnet_read},
    {"vmnet_write", mac_vmnet_write},
    {"vmnet_copy_shared_interface_list", mac_vmnet_copy_shared_interface_list},
    {"vmnet_network_configuration_create", mac_vmnet_network_configuration_create},
    {"vmnet_network_configuration_set_ipv4_subnet", mac_vmnet_network_configuration_set_ipv4_subnet},
    {"vmnet_network_create", mac_vmnet_network_create},
    {"vmnet_operation_mode_key", (void *)&ferry_vmnet_operation_mode_key},
    {"vmnet_shared_interface_name_key", (void *)&ferry_vmnet_shared_interface_name_key},
    {"vmnet_network_identifier_key", (void *)&ferry_vmnet_network_identifier_key},
    {"vmnet_host_ip_address_key", (void *)&ferry_vmnet_host_ip_address_key},
    {"vmnet_host_subnet_mask_key", (void *)&ferry_vmnet_host_subnet_mask_key},
    {"vmnet_host_ipv6_address_key", (void *)&ferry_vmnet_host_ipv6_address_key},
    {"vmnet_allocate_mac_address_key", (void *)&ferry_vmnet_allocate_mac_address_key},
    {"vmnet_mac_address_key", (void *)&ferry_vmnet_mac_address_key},
    {"vmnet_mtu_key", (void *)&ferry_vmnet_mtu_key},
    {"vmnet_max_packet_size_key", (void *)&ferry_vmnet_max_packet_size_key},
    {"vmnet_start_address_key", (void *)&ferry_vmnet_start_address_key},
    {"vmnet_end_address_key", (void *)&ferry_vmnet_end_address_key},
    {"vmnet_subnet_mask_key", (void *)&ferry_vmnet_subnet_mask_key},
    {"vmnet_enable_isolation_key", (void *)&ferry_vmnet_enable_isolation_key},
    {"vmnet_nat66_prefix_key", (void *)&ferry_vmnet_nat66_prefix_key},
    {"vmnet_interface_id_key", (void *)&ferry_vmnet_interface_id_key},
    {"vmnet_estimated_packets_available_key", (void *)&ferry_vmnet_estimated_packets_available_key},
    {"vmnet_read_max_packets_key", (void *)&ferry_vmnet_read_max_packets_key},
    {"vmnet_write_max_packets_key", (void *)&ferry_vmnet_write_max_packets_key},
    {"vmnet_enable_checksum_offload_key", (void *)&ferry_vmnet_enable_checksum_offload_key},
    {"vmnet_enable_tso_key", (void *)&ferry_vmnet_enable_tso_key},
    {"vmnet_enable_virtio_header_key", (void *)&ferry_vmnet_enable_virtio_header_key},
    {NULL, NULL},
};

void *ferry_vmnet_lookup(const char *name)
{
    for (const struct ferry_symbol *s = vmnet_symbols; s->name; s++)
        if (!strcmp(s->name, name))
            return s->addr;
    return NULL;
}
