/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * libSystem calls that Firefox's official Mac build makes (freemac 1.273),
 * each written from its Mac man page or the Mac SDK's public headers:
 *
 * - fegetround(3): a Mac on Intel numbers the rounding modes as the x87
 *   and SSE control words do (FE_TONEAREST 0, FE_DOWNWARD 0x400,
 *   FE_UPWARD 0x800, FE_TOWARDZERO 0xc00), as this system does.
 * - mkfifo(2), the permission bits being the same on both systems.
 * - chflags(2): this system's files have no BSD flags, so clearing them
 *   all succeeds and setting any is not supported.
 * - setiopolicy_np(3) and getiopolicy_np: hints about disk priority,
 *   taken and reported as the default (IOPOL_DEFAULT, 0).
 * - pthread_override_qos_class_start_np and _end_np: a temporary raise of
 *   another thread's quality of service, a hint here, with a token to end it.
 * - responsibility_spawnattrs_setdisclaim: who answers for a child's
 *   privacy permissions, which this system doesn't ask about.
 * - getsectdatafromheader_64(3): a section's address and size, read from
 *   a loaded image's header.
 */
#include "ferry.h"
#include <errno.h>
#include <fenv.h>
#include <stdint.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#ifndef SEEK_DATA
#define SEEK_DATA 3
#define SEEK_HOLE 4
#endif

static int mac_fegetround(void) { return fegetround(); }

static int mac_mkfifo(const char *path, uint16_t mode) { return mkfifo(path, (mode_t)mode); }

static int mac_chflags(const char *path, uint32_t flags)
{
    struct stat st;
    if (stat(path, &st) != 0)
        return -1;
    if (flags) {
        errno = ENOTSUP;
        return -1;
    }
    return 0;
}

static int mac_setiopolicy_np(int iotype, int scope, int policy)
{
    (void)iotype;
    (void)scope;
    (void)policy;
    return 0;
}

static int mac_getiopolicy_np(int iotype, int scope)
{
    (void)iotype;
    (void)scope;
    return 0;
}

static char override_token;
static void *mac_pthread_override_qos_class_start_np(void *thread, unsigned qos, int relpri)
{
    (void)thread;
    (void)qos;
    (void)relpri;
    return &override_token;
}
static int mac_pthread_override_qos_class_end_np(void *override)
{
    (void)override;
    return 0;
}

static int mac_responsibility_spawnattrs_setdisclaim(void *attrs, int disclaim)
{
    (void)attrs;
    (void)disclaim;
    return 0;
}

/* The 64-bit Mach-O header and segment layout (mach-o/loader.h). */
struct mh64 {
    uint32_t magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, reserved;
};
struct seg64 {
    uint32_t cmd, cmdsize;
    char segname[16];
    uint64_t vmaddr, vmsize, fileoff, filesize;
    uint32_t maxprot, initprot, nsects, flags;
};
struct sect64 {
    char sectname[16], segname[16];
    uint64_t addr, size;
    uint32_t offset, align, reloff, nreloc, flags, reserved1, reserved2, reserved3;
};

/* The section's address as the header's image has it, before any slide,
 * as the Mac call answers. */
static char *mac_getsectdatafromheader_64(const struct mh64 *mh, const char *segname, const char *sectname,
                                          uint64_t *size)
{
    if (size)
        *size = 0;
    if (!mh || mh->magic != 0xfeedfacf)
        return NULL;
    const uint8_t *p = (const uint8_t *)(mh + 1);
    for (uint32_t i = 0; i < mh->ncmds; i++) {
        const struct seg64 *sg = (const struct seg64 *)p;
        if (sg->cmd == 0x19 /* LC_SEGMENT_64 */ && !strncmp(sg->segname, segname, 16)) {
            const struct sect64 *sc = (const struct sect64 *)(sg + 1);
            for (uint32_t j = 0; j < sg->nsects; j++)
                if (!strncmp(sc[j].sectname, sectname, 16)) {
                    if (size)
                        *size = sc[j].size;
                    return (char *)(uintptr_t)sc[j].addr;
                }
        }
        p += sg->cmdsize;
    }
    return NULL;
}


/* madvise: the Mac's advice numbers from 5 up aren't Linux's, and its MADV_DONTNEED keeps the
 * pages' contents where Linux's throws them away. Firefox's JavaScript engine marks its code
 * memory MADV_FREE_REUSABLE (7) and stops if that fails. */
static int mac_madvise(void *addr, size_t len, int advice)
{
    int r;
    switch (advice) {
    case 0: case 1: case 2: case 3: /* normal, random, sequential, will need: the same numbers */
        return madvise(addr, len, advice);
    case 4: /* MADV_DONTNEED: a hint, contents kept */
#ifdef MADV_COLD
        if (madvise(addr, len, MADV_COLD) == 0)
            return 0;
#endif
        return 0;
    case 5: /* MADV_FREE */
    case 7: /* MADV_FREE_REUSABLE: the contents may go */
        r = madvise(addr, len, MADV_FREE);
        if (r != 0 && errno == EINVAL) /* not private anonymous memory, or an old kernel */
            return 0;
        return r;
    case 10: /* MADV_PAGEOUT */
#ifdef MADV_PAGEOUT
        if (madvise(addr, len, MADV_PAGEOUT) == 0)
            return 0;
#endif
        return 0;
    case 6: /* MADV_ZERO_WIRED_PAGES */
    case 8: /* MADV_FREE_REUSE: about to be used again */
    case 9: /* MADV_CAN_REUSE */
        return 0;
    default:
        errno = EINVAL;
        return -1;
    }
}

/* lseek: the Mac's SEEK_HOLE is 3 and SEEK_DATA 4, the other way round from
 * Linux. QEMU (UTM, freemac 1.310) asks where a disk or firmware file's data
 * starts with SEEK_DATA; passed through as Linux's SEEK_HOLE, the answer said
 * the whole file was a hole, so its UEFI firmware read as zeros. */
static off_t mac_lseek(int fd, off_t offset, int whence)
{
    if (whence == 3)
        whence = SEEK_HOLE;
    else if (whence == 4)
        whence = SEEK_DATA;
    return lseek(fd, offset, whence);
}

/* ---- DNS-SD record queries (freemac 1.273) ------------------------------------------------ *
 * Firefox asks the system's DNS service for a name's HTTPS records next to
 * its own lookups. This system has no mDNSResponder, so the service says it
 * isn't running (kDNSServiceErr_ServiceNotRunning) and Firefox carries on
 * with its own resolver, as on a Mac whose service is down. */
#define kDNSServiceErr_ServiceNotRunning (-65563)
#define kDNSServiceErr_BadReference (-65541)
static int32_t mac_DNSServiceQueryRecord(void **ref, uint32_t flags, uint32_t interface, const char *name,
                                         uint16_t rrtype, uint16_t rrclass, void *callback, void *context)
{
    if (ref)
        *ref = NULL;
    return kDNSServiceErr_ServiceNotRunning;
}
/* Browsing, resolving and registering services on the local network
 * (freemac 1.338): the same answer, which Mumble takes as "no servers on
 * the LAN" and carries on with its own list. */
static int32_t mac_DNSServiceBrowse(void **ref, uint32_t flags, uint32_t interface, const char *type,
                                    const char *domain, void *callback, void *context)
{
    if (ref)
        *ref = NULL;
    return kDNSServiceErr_ServiceNotRunning;
}
static int32_t mac_DNSServiceResolve(void **ref, uint32_t flags, uint32_t interface, const char *name,
                                     const char *type, const char *domain, void *callback, void *context)
{
    if (ref)
        *ref = NULL;
    return kDNSServiceErr_ServiceNotRunning;
}
static int32_t mac_DNSServiceRegister(void **ref, uint32_t flags, uint32_t interface, const char *name,
                                      const char *type, const char *domain, const char *host, uint16_t port,
                                      uint16_t txt_len, const void *txt, void *callback, void *context)
{
    if (ref)
        *ref = NULL;
    return kDNSServiceErr_ServiceNotRunning;
}
static int32_t mac_DNSServiceGetAddrInfo(void **ref, uint32_t flags, uint32_t interface, uint32_t protocol,
                                         const char *host, void *callback, void *context)
{
    if (ref)
        *ref = NULL;
    return kDNSServiceErr_ServiceNotRunning;
}
static int32_t mac_DNSServiceCreateConnection(void **ref)
{
    if (ref)
        *ref = NULL;
    return kDNSServiceErr_ServiceNotRunning;
}
static int32_t mac_DNSServiceProcessResult(void *ref) { return kDNSServiceErr_BadReference; }
static int mac_DNSServiceRefSockFD(void *ref) { return -1; }
static void mac_DNSServiceRefDeallocate(void *ref) {}

#define F(name) {#name, (void *)mac_##name}
const struct ferry_symbol ferry_libc_firefox_symbols[] = {
    F(DNSServiceQueryRecord),
    F(DNSServiceBrowse),
    F(DNSServiceResolve),
    F(DNSServiceRegister),
    F(DNSServiceGetAddrInfo),
    F(DNSServiceCreateConnection),
    F(DNSServiceProcessResult),
    F(DNSServiceRefSockFD),
    F(DNSServiceRefDeallocate),
    F(fegetround),
    F(madvise),
    F(lseek),
    F(mkfifo),
    F(chflags),
    F(setiopolicy_np),
    F(getiopolicy_np),
    F(pthread_override_qos_class_start_np),
    F(pthread_override_qos_class_end_np),
    F(responsibility_spawnattrs_setdisclaim),
    F(getsectdatafromheader_64),
    {NULL, NULL},
};
