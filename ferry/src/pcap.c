/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * libpcap, which a Mac has at /usr/lib/libpcap.A.dylib and Ferry serves with
 * this system's copy of the same library (freemac 1.440, for Wireshark; see
 * "libraries with Linux twins" in host.c). The two agree on every call
 * Wireshark makes but one: pcap_findalldevs hands back each interface's
 * addresses as socket addresses, which a Mac lays out its own way (a length
 * byte first, and other numbers for the address families). That list is
 * given to the program as a Mac's would be, and freed as one.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <netinet/in.h>

#include "ferry.h"

/* the same on both systems, pointers and all */
struct pcap_addr_ {
    struct pcap_addr_ *next;
    struct sockaddr *addr, *netmask, *broadaddr, *dstaddr;
};
struct pcap_if_ {
    struct pcap_if_ *next;
    char *name, *description;
    struct pcap_addr_ *addresses;
    uint32_t flags;
};

static int (*real_findalldevs)(struct pcap_if_ **, char *);
static void (*real_freealldevs)(struct pcap_if_ *);

static struct sockaddr *mac_address(const struct sockaddr *a)
{
    if (!a)
        return NULL;
    socklen_t have = a->sa_family == AF_INET ? sizeof(struct sockaddr_in) : sizeof(struct sockaddr_in6);
    socklen_t len = sizeof(struct sockaddr_storage);
    void *out = calloc(1, len);
    if (out)
        ferry_sockaddr_to_mac(a, have, out, &len);
    return out;
}

static void mac_freealldevs(struct pcap_if_ *list)
{
    while (list) {
        struct pcap_if_ *next = list->next;
        for (struct pcap_addr_ *a = list->addresses; a;) {
            struct pcap_addr_ *after = a->next;
            free(a->addr);
            free(a->netmask);
            free(a->broadaddr);
            free(a->dstaddr);
            free(a);
            a = after;
        }
        free(list->name);
        free(list->description);
        free(list);
        list = next;
    }
}

/* Each interface with its Internet addresses; a link's own address, which
 * this system gives as a packet-socket address no Mac program knows, is left
 * out, as a Mac's libpcap leaves out what it can't describe. */
static int mac_findalldevs(struct pcap_if_ **out, char *errbuf)
{
    struct pcap_if_ *list = NULL;
    int r = real_findalldevs(&list, errbuf);
    if (out)
        *out = NULL;
    if (r != 0 || !out)
        return r;
    struct pcap_if_ **tail = out;
    for (struct pcap_if_ *d = list; d; d = d->next) {
        struct pcap_if_ *m = calloc(1, sizeof *m);
        if (!m)
            break;
        m->name = d->name ? strdup(d->name) : NULL;
        m->description = d->description ? strdup(d->description) : NULL;
        m->flags = d->flags;
        struct pcap_addr_ **atail = &m->addresses;
        for (struct pcap_addr_ *a = d->addresses; a; a = a->next) {
            if (!a->addr || (a->addr->sa_family != AF_INET && a->addr->sa_family != AF_INET6))
                continue;
            struct pcap_addr_ *ma = calloc(1, sizeof *ma);
            if (!ma)
                break;
            ma->addr = mac_address(a->addr);
            ma->netmask = mac_address(a->netmask);
            ma->broadaddr = mac_address(a->broadaddr);
            ma->dstaddr = mac_address(a->dstaddr);
            *atail = ma;
            atail = &ma->next;
        }
        *tail = m;
        tail = &m->next;
    }
    real_freealldevs(list);
    return 0;
}

/* The calls answered here, given this system's libpcap; *shimmed is set when
 * name is one of them. */
void *ferry_pcap_shim(const char *name, void *libpcap, int *shimmed)
{
    *shimmed = 0;
    if (strcmp(name, "pcap_findalldevs") && strcmp(name, "pcap_freealldevs"))
        return NULL;
    *shimmed = 1;
    if (!libpcap)
        return NULL;
    if (!real_findalldevs) {
        real_freealldevs = (void (*)(struct pcap_if_ *))dlsym(libpcap, "pcap_freealldevs");
        real_findalldevs = (int (*)(struct pcap_if_ **, char *))dlsym(libpcap, "pcap_findalldevs");
    }
    if (!real_findalldevs || !real_freealldevs)
        return NULL;
    return name[5] == 'f' && name[6] == 'i' ? (void *)mac_findalldevs : (void *)mac_freealldevs;
}
