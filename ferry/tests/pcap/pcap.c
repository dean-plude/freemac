/* SPDX-License-Identifier: GPL-3.0-or-later */
/* libpcap, which a Mac has in /usr/lib and Ferry serves with this system's
 * (freemac 1.440, for Wireshark): the list of interfaces with a Mac's socket
 * addresses, a filter compiled, and packets written to a capture file and
 * read back. The calls are declared here as pcap(3) gives them. */
#include <arpa/inet.h>
#include <netinet/in.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

typedef struct pcap pcap_t;
typedef struct pcap_dumper pcap_dumper_t;
struct pcap_addr {
    struct pcap_addr *next;
    struct sockaddr *addr, *netmask, *broadaddr, *dstaddr;
};
struct pcap_if {
    struct pcap_if *next;
    char *name, *description;
    struct pcap_addr *addresses;
    unsigned flags;
};
struct pcap_pkthdr {
    struct timeval ts;
    unsigned caplen, len;
};
struct bpf_program {
    unsigned bf_len;
    void *bf_insns;
};
const char *pcap_lib_version(void);
int pcap_findalldevs(struct pcap_if **, char *);
void pcap_freealldevs(struct pcap_if *);
pcap_t *pcap_open_dead(int linktype, int snaplen);
pcap_t *pcap_open_live(const char *, int, int, int, char *);
pcap_t *pcap_open_offline(const char *, char *);
void pcap_close(pcap_t *);
int pcap_compile(pcap_t *, struct bpf_program *, const char *, int, unsigned);
void pcap_freecode(struct bpf_program *);
int pcap_setfilter(pcap_t *, struct bpf_program *);
int pcap_datalink(pcap_t *);
const char *pcap_datalink_val_to_name(int);
pcap_dumper_t *pcap_dump_open(pcap_t *, const char *);
void pcap_dump(unsigned char *, const struct pcap_pkthdr *, const unsigned char *);
void pcap_dump_close(pcap_dumper_t *);
int pcap_next_ex(pcap_t *, struct pcap_pkthdr **, const unsigned char **);
#define PCAP_IF_LOOPBACK 1

int main(int argc, char **argv)
{
    char err[256] = "";
    const char *version = pcap_lib_version();
    printf("libpcap answers with its version: %s\n", version && strstr(version, "libpcap") ? "yes" : "no");

    /* the loopback interface, and its address as a Mac lays it out */
    struct pcap_if *all = NULL;
    printf("interfaces listed: %d\n", pcap_findalldevs(&all, err));
    int loops = 0, v4 = 0, masks = 0, other = 0;
    char loop_name[64] = "";
    for (struct pcap_if *d = all; d; d = d->next) {
        if (!(d->flags & PCAP_IF_LOOPBACK))
            continue;
        loops++;
        snprintf(loop_name, sizeof loop_name, "%s", d->name);
        for (struct pcap_addr *a = d->addresses; a; a = a->next) {
            if (a->addr->sa_family == AF_INET && a->addr->sa_len == sizeof(struct sockaddr_in)) {
                struct sockaddr_in *in = (struct sockaddr_in *)a->addr;
                v4 += in->sin_addr.s_addr == htonl(INADDR_LOOPBACK);
                struct sockaddr_in *m = (struct sockaddr_in *)a->netmask;
                masks += m && m->sin_family == AF_INET && m->sin_addr.s_addr == htonl(0xff000000);
            } else if (a->addr->sa_family != AF_INET6 || a->addr->sa_len != sizeof(struct sockaddr_in6)) {
                other++;
            }
        }
    }
    printf("a loopback interface: %s, 127.0.0.1 on it: %s, its mask 255.0.0.0: %s, addresses of other kinds: %d\n",
           loops ? "yes" : "no", v4 ? "yes" : "no", masks ? "yes" : "no", other);
    pcap_freealldevs(all);

    /* may this user capture? The Mac's capture device says what opening the interface does */
    pcap_t *live = pcap_open_live(loop_name, 256, 0, 10, err);
    int bpf = access("/dev/bpf0", R_OK) == 0;
    printf("/dev/bpf0 is there when a capture opens, and only then: %s\n", bpf == (live != NULL) ? "yes" : "no");
    if (live)
        pcap_close(live);

    /* a filter */
    pcap_t *dead = pcap_open_dead(1, 65535);
    struct bpf_program prog = {0};
    printf("Ethernet: %s; a filter compiled: %d, with instructions: %s\n", pcap_datalink_val_to_name(pcap_datalink(dead)),
           pcap_compile(dead, &prog, "tcp port 80 and host 10.0.0.1", 1, 0xffffffff), prog.bf_len > 4 ? "yes" : "no");
    pcap_freecode(&prog);
    printf("one that isn't a filter: %d\n", pcap_compile(dead, &prog, "tcp port and and", 1, 0xffffffff));

    /* two packets out to a file and back */
    char path[512];
    snprintf(path, sizeof path, "%s.pcap", argv[0]);
    (void)argc;
    pcap_dumper_t *out = pcap_dump_open(dead, path);
    printf("a capture file opened: %s\n", out ? "yes" : "no");
    unsigned char frame[60] = {0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 2, 0, 0, 0, 0, 1, 0x08, 0x06};
    struct pcap_pkthdr h;
    memset(&h, 0xee, sizeof h);   /* (the padding after a Mac's microseconds isn't read) */
    h.ts.tv_sec = 1000;
    h.ts.tv_usec = 250000;
    h.caplen = h.len = sizeof frame;
    pcap_dump((unsigned char *)out, &h, frame);
    h.ts.tv_sec = 1001;
    h.ts.tv_usec = 5;
    h.caplen = 42;
    pcap_dump((unsigned char *)out, &h, frame);
    pcap_dump_close(out);
    pcap_close(dead);

    pcap_t *in = pcap_open_offline(path, err);
    printf("read back: %s, as %s\n", in ? "yes" : err, in ? pcap_datalink_val_to_name(pcap_datalink(in)) : "");
    struct pcap_pkthdr *ph;
    const unsigned char *data;
    int r;
    while (in && (r = pcap_next_ex(in, &ph, &data)) == 1)
        printf("a packet at %ld.%06d: %u of %u bytes, to %02x:%02x, type %02x%02x\n", (long)ph->ts.tv_sec,
               (int)ph->ts.tv_usec, ph->caplen, ph->len, data[0], data[5], data[12], data[13]);
    if (in)
        pcap_close(in);
    unlink(path);
    return 0;
}
