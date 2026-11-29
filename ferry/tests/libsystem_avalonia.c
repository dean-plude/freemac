/* SPDX-License-Identifier: GPL-3.0-or-later
 * What .NET 10's runtime asks of libSystem as an Avalonia app starts
 * (freemac 1.NEXT, for UVtools): a sysctl name's length with no buffer for
 * it, how much memory is free (kern.memorystatus_level, a percentage),
 * reading and writing at an offset from several buffers, the plain call
 * behind a $NOCANCEL name, the NIS domain name, and libproc, which it opens
 * by its path for the proc_ calls. */
#include <dlfcn.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>
#include <sys/uio.h>
#include <unistd.h>

ssize_t preadv_nocancel(int fd, const struct iovec *iov, int n, off_t at) __asm__("_preadv$NOCANCEL");

int main(void)
{
    size_t depth = 0;
    int r = sysctlnametomib("kern.memorystatus_level", NULL, &depth);
    int mib[4];
    size_t n = 4;
    int r2 = sysctlnametomib("kern.memorystatus_level", mib, &n);
    printf("a name's depth with no buffer: %d, %zu; with one: %d, %zu\n", r, depth, r2, n);
    size_t one = 1;
    printf("too small a buffer: %d\n", sysctlnametomib("kern.memorystatus_level", mib, &one));
    int level = -1;
    size_t len = sizeof level;
    r = sysctlbyname("kern.memorystatus_level", &level, &len, NULL, 0);
    printf("memory free: %d, a percentage %d\n", r, level >= 0 && level <= 100);

    char path[] = "/tmp/ferry-avalonia-XXXXXX";
    int fd = mkstemp(path);
    char a[] = "hello ", b[] = "world";
    struct iovec out[2] = {{a, 6}, {b, 5}};
    ssize_t w = pwritev(fd, out, 2, 4);
    char x[5] = {0}, y[7] = {0};
    struct iovec in[2] = {{x, 4}, {y, 6}};
    ssize_t got = preadv(fd, in, 2, 6);
    printf("pwritev %zd, preadv %zd: \"%s\" \"%s\"\n", w, got, x, y);
    memset(x, 0, sizeof x);
    memset(y, 0, sizeof y);
    got = preadv_nocancel(fd, in, 2, 4);
    printf("preadv$NOCANCEL %zd: \"%s\" \"%s\"\n", got, x, y);
    close(fd);
    unlink(path);

    char domain[256];
    printf("domain name: %d\n", getdomainname(domain, sizeof domain));
    void *libproc = dlopen("/usr/lib/libproc.dylib", RTLD_NOW);
    printf("libproc opened %d, proc_pidpath there %d\n", libproc != NULL,
           libproc && dlsym(libproc, "proc_pidpath") != NULL);
    return 0;
}
