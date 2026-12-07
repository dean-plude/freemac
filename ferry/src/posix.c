/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * POSIX calls whose numbers or structures differ between macOS and Linux:
 * file flags, stat and directory entries, memory maps, clocks, signals,
 * system limits and a few others. Each converts the Mac form to this
 * system's, calls the real function, and converts the answer back.
 */
#define _GNU_SOURCE
#include <dirent.h>
#include <dlfcn.h>
#include <ucontext.h>
#include <errno.h>
#include <fcntl.h>
#include <getopt.h>
#include <limits.h>
#include <locale.h>
#include <pthread.h>
#include <pwd.h>
#include <signal.h>
#include <sched.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <net/if.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/ipc.h>
#include <sys/resource.h>
#include <sys/sem.h>
#include <sys/shm.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/uio.h>
#include <sys/sendfile.h>
#include <grp.h>
#include <sys/sysmacros.h>
#include <sys/time.h>
#include <sys/utsname.h>
#include <spawn.h>
#include <dirent.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "ferry.h"

/* ---- open flags ------------------------------------------------------------------ */

static const struct { int mac, lnx; } open_bits[] = {
    {0x0004, O_NONBLOCK}, {0x0008, O_APPEND}, {0x0080, O_SYNC}, {0x0100, O_NOFOLLOW},
    {0x0200, O_CREAT}, {0x0400, O_TRUNC}, {0x0800, O_EXCL}, {0x20000, O_NOCTTY},
    {0x100000, O_DIRECTORY}, {0x400000, O_DSYNC}, {0x1000000, O_CLOEXEC},
};
#define NBITS (sizeof open_bits / sizeof open_bits[0])

static int open_to_linux(int mac)
{
    int out = mac & O_ACCMODE;
    for (size_t i = 0; i < NBITS; i++)
        if (mac & open_bits[i].mac)
            out |= open_bits[i].lnx;
    return out;
}

/* for dispatch I/O's paths (src/objc/dispatch_io.c) */
int ferry_open_flags_from_mac(int mac) { return open_to_linux(mac); }

static int open_to_mac(int lnx)
{
    int out = lnx & O_ACCMODE;
    for (size_t i = 0; i < NBITS; i++)
        if ((lnx & open_bits[i].lnx) == open_bits[i].lnx)
            out |= open_bits[i].mac;
    return out;
}

#define MAC_AT_FDCWD -2
#define MAC_AT_SYMLINK_NOFOLLOW 0x20
#define MAC_AT_REMOVEDIR 0x80

static int at_fd(int fd) { return fd == MAC_AT_FDCWD ? AT_FDCWD : fd; }

/* O_EVTONLY opens a file only to watch it (with kqueue's EVFILT_VNODE):
 * read-only, or, where the file can't be read, as a path (O_PATH), which
 * fstat and inotify still take. */
#define MAC_O_EVTONLY 0x8000
static int evtonly_open(int fd, const char *path, int flags)
{
    int lf = open_to_linux(flags & ~(MAC_O_EVTONLY | O_ACCMODE));
    int r = openat(fd, path, lf | O_RDONLY);
    if (r < 0 && (errno == EACCES || errno == EPERM))
        r = openat(fd, path, (lf & (O_NOFOLLOW | O_CLOEXEC | O_DIRECTORY)) | O_PATH);
    return r;
}

/* O_SYMLINK opens a symbolic link itself rather than what it points to
 * (freemac 1.223, Ferry 0.47.0): anything else is opened as asked, and a
 * link, which Linux can't open for reading or writing, as a path
 * (O_PATH), which fstat and fchown take. */
#define MAC_O_SYMLINK 0x200000
static int symlink_open(int fd, const char *path, int flags, mode_t mode)
{
    int lf = open_to_linux(flags & ~MAC_O_SYMLINK);
    int r = openat(fd, path, lf | O_NOFOLLOW, mode);
    if (r < 0 && errno == ELOOP)
        r = openat(fd, path, (lf & O_CLOEXEC) | O_PATH | O_NOFOLLOW);
    return r;
}

/* fchown takes a descriptor opened as a path (above) too, as a Mac's takes a link's. */
static int mac_fchown(int fd, uid_t owner, gid_t group)
{
    int r = fchown(fd, owner, group);
    if (r < 0 && errno == EBADF)
        r = fchownat(fd, "", owner, group, AT_EMPTY_PATH | AT_SYMLINK_NOFOLLOW);
    return r;
}

/* O_NOFOLLOW_ANY (freemac 1.224, Ferry 0.48.0) follows no symbolic link
 * anywhere in the path, as Linux's openat2 does with RESOLVE_NO_SYMLINKS. */
#define MAC_O_NOFOLLOW_ANY 0x20000000
struct linux_open_how { uint64_t flags, mode, resolve; };
#define LINUX_RESOLVE_NO_SYMLINKS 0x04
static int nofollow_any_open(int fd, const char *path, int flags, mode_t mode)
{
    struct linux_open_how how = {(uint64_t)open_to_linux(flags & ~MAC_O_NOFOLLOW_ANY),
                                 (flags & 0x200) ? (uint64_t)mode : 0, LINUX_RESOLVE_NO_SYMLINKS};
    return (int)syscall(SYS_openat2, fd, path, &how, sizeof how);
}

/* qsort_r(3) on a Mac takes its context before the comparison, and passes
 * it first; the C library here takes them the other way round (1.267). */
struct mac_qsort_ctx { void *thunk; int (*cmp)(void *, const void *, const void *); };
static int mac_qsort_cmp(const void *a, const void *b, void *arg)
{
    struct mac_qsort_ctx *c = arg;
    return c->cmp(c->thunk, a, b);
}
static void mac_qsort_r(void *base, size_t n, size_t size, void *thunk, int (*cmp)(void *, const void *, const void *))
{
    struct mac_qsort_ctx c = {thunk, cmp};
    qsort_r(base, n, size, mac_qsort_cmp, &c);
}

/* mergesort(3) and heapsort(3) of the BSDs, which the C library here
 * doesn't have (freemac 1.NEXT, BibDesk): a merge sort keeps equal items in
 * order, which is why a program asks for it; heapsort needn't. */
static void merge_run(char *base, char *tmp, size_t n, size_t size, int (*cmp)(const void *, const void *))
{
    if (n < 2)
        return;
    size_t h = n / 2;
    merge_run(base, tmp, h, size, cmp);
    merge_run(base + h * size, tmp, n - h, size, cmp);
    if (cmp(base + (h - 1) * size, base + h * size) <= 0)
        return;   /* already in order */
    size_t i = 0, j = h, k = 0;
    while (i < h && j < n) {
        if (cmp(base + j * size, base + i * size) < 0)
            memcpy(tmp + k++ * size, base + j++ * size, size);
        else
            memcpy(tmp + k++ * size, base + i++ * size, size);
    }
    while (i < h)
        memcpy(tmp + k++ * size, base + i++ * size, size);
    memcpy(base, tmp, k * size);   /* what is left of the right half is in place */
}
static int mac_mergesort(void *base, size_t n, size_t size, int (*cmp)(const void *, const void *))
{
    if (!size) {
        errno = EINVAL;
        return -1;
    }
    if (n < 2)
        return 0;
    char *tmp = malloc(n * size);
    if (!tmp)
        return -1;
    merge_run(base, tmp, n, size, cmp);
    free(tmp);
    return 0;
}
static int mac_heapsort(void *base, size_t n, size_t size, int (*cmp)(const void *, const void *))
{
    if (!size) {
        errno = EINVAL;
        return -1;
    }
    qsort(base, n, size, cmp);
    return 0;
}
/* fls(3): the place of the highest bit set, counting from 1; 0 for none */
static int mac_fls(int x) { return x ? 32 - __builtin_clz((unsigned)x) : 0; }
static int mac_flsl(long x) { return x ? 64 - __builtin_clzl((unsigned long)x) : 0; }
/* the allocator's own messages: to the error output */
static void mac_malloc_printf(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    vfprintf(stderr, fmt, ap);
    va_end(ap);
}

/* A missing path tried again as a Mac's disk would find it, ignoring the
 * case of letters (casefold.c, freemac 1.371). */
const char *ferry_case_path(int dirfd, const char *path, int creating, char *buf, size_t size);
#define CASE_AGAIN(rc, fail, fd, path, creating, call)                             \
    do {                                                                           \
        if ((rc) == (fail) && errno == ENOENT) {                                   \
            char folded_[PATH_MAX];                                                \
            const char *p_ = ferry_case_path(fd, path, creating, folded_, sizeof folded_); \
            if (p_) {                                                              \
                const char *path_ = p_;                                            \
                (void)path_;                                                       \
                rc = call;                                                         \
            }                                                                      \
        }                                                                          \
    } while (0)

/* POSIX shared memory (shm_open(2)): a Mac's open flags, and the mode only
 * when it creates (freemac 1.267; FreeCAD's Qt shares a memory segment). */
static int mac_shm_open(const char *name, int flags, ...)
{
    mode_t mode = 0;
    if (flags & 0x200) {
        va_list ap;
        va_start(ap, flags);
        mode = va_arg(ap, int);
        va_end(ap);
    }
    return shm_open(name, open_to_linux(flags), mode);
}

static int mac_open(const char *path, int flags, ...)
{
    char font[PATH_MAX];
    path = ferry_font_path(path, font, sizeof font);
    mode_t mode = 0;
    if (flags & 0x200) {
        va_list ap;
        va_start(ap, flags);
        mode = va_arg(ap, int);
        va_end(ap);
    }
    if (ferry_is_virtual(path))
        return ferry_virtual_open(path, open_to_linux(flags));
    if (flags & MAC_O_EVTONLY)
        return evtonly_open(AT_FDCWD, path, flags);
    if (flags & MAC_O_SYMLINK)
        return symlink_open(AT_FDCWD, path, flags, mode);
    if (flags & MAC_O_NOFOLLOW_ANY)
        return nofollow_any_open(AT_FDCWD, path, flags, mode);
    int fd = open(path, open_to_linux(flags), mode);
    CASE_AGAIN(fd, -1, AT_FDCWD, path, flags & 0x200, open(path_, open_to_linux(flags), mode));
    return fd;
}

static int mac_openat(int fd, const char *path, int flags, ...)
{
    char font[PATH_MAX];
    path = ferry_font_path(path, font, sizeof font);
    mode_t mode = 0;
    if (flags & 0x200) {
        va_list ap;
        va_start(ap, flags);
        mode = va_arg(ap, int);
        va_end(ap);
    }
    if (ferry_is_virtual(path))
        return ferry_virtual_open(path, open_to_linux(flags));
    if (flags & MAC_O_EVTONLY)
        return evtonly_open(at_fd(fd), path, flags);
    if (flags & MAC_O_SYMLINK)
        return symlink_open(at_fd(fd), path, flags, mode);
    if (flags & MAC_O_NOFOLLOW_ANY)
        return nofollow_any_open(at_fd(fd), path, flags, mode);
    int got = openat(at_fd(fd), path, open_to_linux(flags), mode);
    CASE_AGAIN(got, -1, at_fd(fd), path, flags & 0x200, openat(at_fd(fd), path_, open_to_linux(flags), mode));
    return got;
}

/* renamex_np and renameatx_np (freemac 1.224, Ferry 0.48.0): RENAME_SWAP
 * exchanges the two items and RENAME_EXCL keeps an existing destination, as
 * Linux's renameat2 does with RENAME_EXCHANGE and RENAME_NOREPLACE;
 * RENAME_NOFOLLOW_ANY refuses (ELOOP) a path whose folders hold a symbolic
 * link, which is checked by opening each item's folder that way. */
#define MAC_RENAME_SWAP 0x2
#define MAC_RENAME_EXCL 0x4
#define MAC_RENAME_NOFOLLOW_ANY 0x10
#define LINUX_RENAME_NOREPLACE 1
#define LINUX_RENAME_EXCHANGE 2
static int no_link_in_folders(int fd, const char *path)
{
    char folder[PATH_MAX];
    const char *slash = strrchr(path, '/');
    if (!slash)
        return 0;
    size_t n = slash == path ? 1 : (size_t)(slash - path);
    if (n >= sizeof folder) {
        errno = ENAMETOOLONG;
        return -1;
    }
    memcpy(folder, path, n);
    folder[n] = 0;
    struct linux_open_how how = {O_PATH | O_DIRECTORY, 0, LINUX_RESOLVE_NO_SYMLINKS};
    int d = (int)syscall(SYS_openat2, fd, folder, &how, sizeof how);
    if (d < 0)
        return -1;
    close(d);
    return 0;
}
/* A path under /Applications reaches ~/Applications where the program is
 * (fonts.c, freemac 1.391): what open and stat find there, the calls that
 * make, rename, remove and change files find there too. */
#define APPS(p) char p##_buf[PATH_MAX]; p = ferry_apps_path(p, p##_buf, sizeof p##_buf)
static int mac_renameatx_np(int fromfd, const char *from, int tofd, const char *to, unsigned flags)
{
    APPS(from);
    APPS(to);
    if (flags & ~(unsigned)(MAC_RENAME_SWAP | MAC_RENAME_EXCL | MAC_RENAME_NOFOLLOW_ANY)) {
        errno = EINVAL;
        return -1;
    }
    if ((flags & MAC_RENAME_NOFOLLOW_ANY) &&
        (no_link_in_folders(at_fd(fromfd), from) < 0 || no_link_in_folders(at_fd(tofd), to) < 0))
        return -1;
    unsigned lf = ((flags & MAC_RENAME_SWAP) ? LINUX_RENAME_EXCHANGE : 0) |
                  ((flags & MAC_RENAME_EXCL) ? LINUX_RENAME_NOREPLACE : 0);
    return (int)syscall(SYS_renameat2, at_fd(fromfd), from, at_fd(tofd), to, lf);
}
/* utimes, futimes and lutimes (freemac 1.224, Ferry 0.48.0): a Mac's
 * struct timeval keeps its microseconds in 32 bits, followed by padding,
 * where Linux's keeps them in a long. */
struct mac_timeval { int64_t tv_sec; int32_t tv_usec; int32_t pad; };
static const struct timeval *linux_times(const struct mac_timeval *m, struct timeval out[2])
{
    if (!m)
        return NULL;
    for (int i = 0; i < 2; i++) {
        out[i].tv_sec = (time_t)m[i].tv_sec;
        out[i].tv_usec = m[i].tv_usec;
    }
    return out;
}
static int mac_utimes(const char *path, const struct mac_timeval *m)
{
    APPS(path);
    struct timeval t[2];
    return utimes(path, linux_times(m, t));
}
static int mac_futimes(int fd, const struct mac_timeval *m)
{
    struct timeval t[2];
    return futimes(fd, linux_times(m, t));
}
static int mac_lutimes(const char *path, const struct mac_timeval *m)
{
    APPS(path);
    struct timeval t[2];
    return lutimes(path, linux_times(m, t));
}
/* setitimer and getitimer (freemac 1.333, Ferry 0.151.0): an itimerval is
 * two Mac timevals (Surge XT's JUCE timer code calls setitimer). The timer
 * numbers and the signals they send are the same on both. */
static void mac_from_timeval(const struct timeval *t, struct mac_timeval *m)
{
    m->tv_sec = t->tv_sec;
    m->tv_usec = (int32_t)t->tv_usec;
    m->pad = 0;
}
static int mac_setitimer(int which, const struct mac_timeval *value, struct mac_timeval *old)
{
    struct itimerval v, o;
    if (!value) {
        errno = EFAULT;
        return -1;
    }
    v.it_interval.tv_sec = value[0].tv_sec;
    v.it_interval.tv_usec = value[0].tv_usec;
    v.it_value.tv_sec = value[1].tv_sec;
    v.it_value.tv_usec = value[1].tv_usec;
    if (setitimer(which, &v, old ? &o : NULL) < 0)
        return -1;
    if (old) {
        mac_from_timeval(&o.it_interval, &old[0]);
        mac_from_timeval(&o.it_value, &old[1]);
    }
    return 0;
}
static int mac_getitimer(int which, struct mac_timeval *out)
{
    struct itimerval o;
    if (!out) {
        errno = EFAULT;
        return -1;
    }
    if (getitimer(which, &o) < 0)
        return -1;
    mac_from_timeval(&o.it_interval, &out[0]);
    mac_from_timeval(&o.it_value, &out[1]);
    return 0;
}
/* chflags(2): a Mac file's flags (hidden, immutable...). Linux files keep
 * none and stat reports none, so clearing them, or setting only the ones a
 * Mac treats as hints (no dump, hidden, tracked), succeeds once the file is
 * found; the rest can't be kept. Eclipse sets a saved file's flags back as
 * it found them (freemac 1.NEXT, DBeaver saving a script). */
#define MAC_FLAG_HINTS (0x1u /* UF_NODUMP */ | 0x40u /* UF_TRACKED */ | 0x8000u /* UF_HIDDEN */)
static int flags_settable(int found, unsigned flags)
{
    if (found != 0)
        return -1;
    if (flags & ~MAC_FLAG_HINTS) {
        errno = ENOTSUP;
        return -1;
    }
    return 0;
}
static int mac_chflags(const char *path, unsigned flags)
{
    APPS(path);
    struct stat st;
    return flags_settable(stat(path, &st), flags);
}
static int mac_lchflags(const char *path, unsigned flags)
{
    APPS(path);
    struct stat st;
    return flags_settable(lstat(path, &st), flags);
}
static int mac_fchflags(int fd, unsigned flags)
{
    struct stat st;
    return flags_settable(fstat(fd, &st), flags);
}
static int mac_renameat(int fromfd, const char *from, int tofd, const char *to)
{
    APPS(from);
    APPS(to);
    return renameat(at_fd(fromfd), from, at_fd(tofd), to);
}
static int mac_renamex_np(const char *from, const char *to, unsigned flags)
{
    return mac_renameatx_np(MAC_AT_FDCWD, from, MAC_AT_FDCWD, to, flags);
}

static int mac_creat(const char *path, mode_t mode) { APPS(path); return creat(path, mode); }
static int mac_chmod(const char *path, mode_t mode) { APPS(path); return chmod(path, mode); }
static int mac_chown(const char *path, uid_t u, gid_t g) { APPS(path); return chown(path, u, g); }
static int mac_lchown(const char *path, uid_t u, gid_t g) { APPS(path); return lchown(path, u, g); }
static int mac_truncate(const char *path, off_t n) { APPS(path); return truncate(path, n); }

static int mac_unlinkat(int fd, const char *path, int flags)
{
    APPS(path);
    return unlinkat(at_fd(fd), path, (flags & MAC_AT_REMOVEDIR) ? AT_REMOVEDIR : 0);
}

static int mac_mkdirat(int fd, const char *path, mode_t mode) { APPS(path); return mkdirat(at_fd(fd), path, mode); }

/* Making, renaming and removing under /Applications, in ~/Applications
 * where the folder is: see APPS above. */
static int mac_mkdir(const char *path, mode_t mode) { APPS(path); return mkdir(path, mode); }
static int mac_rmdir(const char *path) { APPS(path); return rmdir(path); }
static int mac_unlink(const char *path) { APPS(path); return unlink(path); }
static int mac_chdir(const char *path) { APPS(path); return chdir(path); }
static int mac_rename(const char *from, const char *to)
{
    APPS(from);
    APPS(to);
    return rename(from, to);
}
static int mac_remove(const char *path) { APPS(path); return remove(path); }

/* faccessat(2) and fchmodat(2) with a Mac's AT_FDCWD and flag numbers
 * (AT_EACCESS 0x10, AT_SYMLINK_NOFOLLOW 0x20), as Go programs use them
 * (freemac 1.269, for kitty's kitten). */
#define MAC_AT_EACCESS 0x10
static int mac_faccessat(int fd, const char *path, int mode, int flags)
{
    int how = (flags & MAC_AT_EACCESS ? AT_EACCESS : 0) | (flags & MAC_AT_SYMLINK_NOFOLLOW ? AT_SYMLINK_NOFOLLOW : 0);
    int rc = faccessat(at_fd(fd), path, mode, how);
    CASE_AGAIN(rc, -1, at_fd(fd), path, 0, faccessat(at_fd(fd), path_, mode, how));
    return rc;
}

static int mac_fchmodat(int fd, const char *path, mode_t mode, int flags)
{
    return fchmodat(at_fd(fd), path, mode, flags & MAC_AT_SYMLINK_NOFOLLOW ? AT_SYMLINK_NOFOLLOW : 0);
}

static int mac_chroot(const char *path) { return chroot(path); }
static int mac_setgroups(int n, const gid_t *groups) { return setgroups((size_t)(n < 0 ? 0 : n), groups); }

/* sendfile(2) as a Mac has it: sendfile(file, socket, offset, &len, hdtr,
 * flags) sends len bytes of the file from offset (0: to the end), with
 * optional header and trailer buffers, and says in len how much went. */
struct mac_sf_hdtr { struct iovec *headers; int hdr_cnt; struct iovec *trailers; int trl_cnt; };
static int mac_sendfile(int fd, int s, off_t offset, off_t *len, struct mac_sf_hdtr *hdtr, int flags)
{
    (void)flags;
    off_t sent = 0;
    if (hdtr && hdtr->headers && hdtr->hdr_cnt > 0) {
        ssize_t n = writev(s, hdtr->headers, hdtr->hdr_cnt);
        if (n < 0) {
            if (len)
                *len = 0;
            return -1;
        }
        sent += n;
    }
    off_t want = len ? *len : 0, done = 0;
    off_t pos = offset;
    for (;;) {
        size_t chunk = want ? (size_t)(want - done) : 1 << 20;
        if (want && done >= want)
            break;
        ssize_t n = sendfile(s, fd, &pos, chunk);
        if (n < 0) {
            if (len)
                *len = sent + done;
            return -1;
        }
        if (n == 0)
            break;
        done += n;
    }
    sent += done;
    if (hdtr && hdtr->trailers && hdtr->trl_cnt > 0) {
        ssize_t n = writev(s, hdtr->trailers, hdtr->trl_cnt);
        if (n > 0)
            sent += n;
    }
    if (len)
        *len = sent;
    return 0;
}

/* Record locks: different command numbers, lock types and field order. */
struct mac_flock { int64_t start, len; int32_t pid; int16_t type, whence; };
#define MAC_F_GETLK 7
#define MAC_F_SETLK 8
#define MAC_F_SETLKW 9
#define MAC_F_FULLFSYNC 51
#define MAC_F_DUPFD_CLOEXEC 67

static int lock_type_to_linux(int t) { return t == 1 ? F_RDLCK : t == 3 ? F_WRLCK : F_UNLCK; }
static int lock_type_to_mac(int t) { return t == F_RDLCK ? 1 : t == F_WRLCK ? 3 : 2; }

static int mac_fcntl(int fd, int cmd, ...)
{
    va_list ap;
    va_start(ap, cmd);
    long arg = va_arg(ap, long);
    va_end(ap);
    switch (cmd) {
    case 0: /* F_DUPFD */
    case 1: /* F_GETFD */
    case 2: /* F_SETFD: FD_CLOEXEC is 1 on both */
        return fcntl(fd, cmd, arg);
    case 3: { /* F_GETFL */
        int rc = fcntl(fd, F_GETFL);
        return rc < 0 ? rc : open_to_mac(rc);
    }
    case 4: /* F_SETFL */
        return fcntl(fd, F_SETFL, open_to_linux((int)arg));
    case MAC_F_DUPFD_CLOEXEC:
        return fcntl(fd, F_DUPFD_CLOEXEC, arg);
    case MAC_F_FULLFSYNC:
        return fsync(fd);
    case 48: /* F_NOCACHE: a hint to keep the file's data out of the cache */
        if (arg)
            posix_fadvise(fd, 0, 0, POSIX_FADV_DONTNEED);
        return 0;
    case 45: /* F_RDAHEAD: a hint to read ahead, or not */
        posix_fadvise(fd, 0, 0, arg ? POSIX_FADV_SEQUENTIAL : POSIX_FADV_RANDOM);
        return 0;
    case MAC_F_GETLK:
    case MAC_F_SETLK:
    case MAC_F_SETLKW: {
        struct mac_flock *m = (void *)arg;
        struct flock l = {.l_type = lock_type_to_linux(m->type), .l_whence = m->whence,
                          .l_start = m->start, .l_len = m->len, .l_pid = m->pid};
        int rc = fcntl(fd, cmd == MAC_F_GETLK ? F_GETLK : cmd == MAC_F_SETLK ? F_SETLK : F_SETLKW, &l);
        if (rc == 0 && cmd == MAC_F_GETLK) {
            m->type = lock_type_to_mac(l.l_type);
            m->whence = l.l_whence;
            m->start = l.l_start;
            m->len = l.l_len;
            m->pid = l.l_pid;
        }
        return rc;
    }
    default:
        errno = EINVAL;
        return -1;
    }
}

/* ---- stat --------------------------------------------------------------------------
 * The 64-bit-inode struct stat that Mac programs for Intel use (the "$INODE64"
 * variants of the calls). */

struct mac_timespec { int64_t sec, nsec; };
struct mac_stat {
    int32_t dev;
    uint16_t mode, nlink;
    uint64_t ino;
    uint32_t uid, gid;
    int32_t rdev;
    struct mac_timespec atime, mtime, ctime, birthtime;
    int64_t size, blocks;
    int32_t blksize;
    uint32_t flags, gen;
    int32_t lspare;
    int64_t qspare[2];
};
_Static_assert(sizeof(struct mac_stat) == 144, "Mac struct stat is 144 bytes");
_Static_assert(__builtin_offsetof(struct mac_stat, size) == 96, "st_size offset");

#define mac_dev ferry_mac_dev

static void to_mac_stat(const struct stat *s, struct mac_stat *m)
{
    memset(m, 0, sizeof *m);
    m->dev = mac_dev(s->st_dev);
    m->mode = s->st_mode;
    m->nlink = s->st_nlink > 0xffff ? 0xffff : s->st_nlink;
    m->ino = s->st_ino;
    m->uid = s->st_uid;
    m->gid = s->st_gid;
    m->rdev = mac_dev(s->st_rdev);
    m->atime = (struct mac_timespec){s->st_atim.tv_sec, s->st_atim.tv_nsec};
    m->mtime = (struct mac_timespec){s->st_mtim.tv_sec, s->st_mtim.tv_nsec};
    m->ctime = (struct mac_timespec){s->st_ctim.tv_sec, s->st_ctim.tv_nsec};
    m->birthtime = m->ctime; /* Linux's stat has no creation time */
    m->size = s->st_size;
    m->blocks = s->st_blocks;
    m->blksize = s->st_blksize;
}

/* For the calls elsewhere that answer a Mac struct stat (fts in libc_more.c). */
void ferry_to_mac_stat(const struct stat *s, void *out) { to_mac_stat(s, out); }

#define STAT_WRAPPER(name, call)                                   \
    static int name                                                \
    {                                                              \
        struct stat s;                                             \
        int rc = call;                                             \
        if (rc == 0)                                               \
            to_mac_stat(&s, out);                                  \
        return rc;                                                 \
    }

/* The Mac's version file is one Ferry makes (sysversion.c). */
#define VIRTUAL_OR(path, call) (ferry_virtual_stat(path, &s) ? 0 : (call))
/* A font in a Mac Fonts folder is a link in Ferry's (fonts.c), and a file to
 * the program, as on a Mac: lstat follows it. */
static int font_stat(const char *path, struct stat *s, int follow)
{
    char font[PATH_MAX];
    const char *p = ferry_font_path(path, font, sizeof font);
    if (p != path)
        return stat(p, s);
    int rc = follow ? stat(path, s) : lstat(path, s);
    CASE_AGAIN(rc, -1, AT_FDCWD, path, 0, follow ? stat(path_, s) : lstat(path_, s));
    return rc;
}
static int relative_stat(int fd, const char *path, struct stat *s, int how)
{
    int rc = fstatat(fd, path, s, how);
    CASE_AGAIN(rc, -1, fd, path, 0, fstatat(fd, path_, s, how));
    return rc;
}
/* The older struct stat, of a program built for Intel without 64-bit
 * inodes (plain stat, lstat and fstat, as Free Pascal's Darwin library
 * calls them, freemac 1.NEXT, Double Commander): a 32-bit inode number
 * after the device, 120 bytes in all, as Mac OS X 10.4's <sys/stat.h>
 * laid it out. Answering the newer, longer one there overwrites what the
 * program keeps after its buffer. */
struct mac_stat_old {
    int32_t dev;
    uint32_t ino;
    uint16_t mode, nlink;
    uint32_t uid, gid;
    int32_t rdev;
    struct mac_timespec atime, mtime, ctime;
    int64_t size, blocks;
    int32_t blksize;
    uint32_t flags, gen;
    int32_t lspare;
    int64_t qspare[2];
};
_Static_assert(sizeof(struct mac_stat_old) == 120, "the older Mac struct stat is 120 bytes");
_Static_assert(__builtin_offsetof(struct mac_stat_old, mtime) == 40, "st_mtimespec offset");

static void to_mac_stat_old(const struct stat *s, struct mac_stat_old *o)
{
    struct mac_stat m;
    to_mac_stat(s, &m);
    memset(o, 0, sizeof *o);
    o->dev = m.dev;
    o->ino = (uint32_t)m.ino;
    o->mode = m.mode;
    o->nlink = m.nlink;
    o->uid = m.uid;
    o->gid = m.gid;
    o->rdev = m.rdev;
    o->atime = m.atime;
    o->mtime = m.mtime;
    o->ctime = m.ctime;
    o->size = m.size;
    o->blocks = m.blocks;
    o->blksize = m.blksize;
}

#define STAT_WRAPPER_OLD(name, call)                               \
    static int name                                                \
    {                                                              \
        struct stat s;                                             \
        int rc = call;                                             \
        if (rc == 0)                                               \
            to_mac_stat_old(&s, out);                              \
        return rc;                                                 \
    }
STAT_WRAPPER(mac_stat64(const char *path, struct mac_stat *out), VIRTUAL_OR(path, font_stat(path, &s, 1)))
STAT_WRAPPER(mac_lstat64(const char *path, struct mac_stat *out), VIRTUAL_OR(path, font_stat(path, &s, 0)))
STAT_WRAPPER(mac_fstat64(int fd, struct mac_stat *out), fstat(fd, &s))
STAT_WRAPPER_OLD(mac_stat_plain(const char *path, struct mac_stat_old *out), VIRTUAL_OR(path, font_stat(path, &s, 1)))
STAT_WRAPPER_OLD(mac_lstat_plain(const char *path, struct mac_stat_old *out), VIRTUAL_OR(path, font_stat(path, &s, 0)))
STAT_WRAPPER_OLD(mac_fstat_plain(int fd, struct mac_stat_old *out), fstat(fd, &s))
STAT_WRAPPER(mac_fstatat64(int fd, const char *path, struct mac_stat *out, int flags),
             VIRTUAL_OR(path, path && path[0] == '/' ? font_stat(path, &s, !(flags & MAC_AT_SYMLINK_NOFOLLOW))
                                  : relative_stat(at_fd(fd), path, &s, (flags & MAC_AT_SYMLINK_NOFOLLOW) ? AT_SYMLINK_NOFOLLOW : 0)))

/* access's mode bits are the same on both systems (R_OK 4, W_OK 2, X_OK 1). */
static int mac_access(const char *path, int mode)
{
    if (ferry_is_virtual(path)) {
        if (mode & (W_OK | X_OK)) {
            errno = EACCES;
            return -1;
        }
        return 0;
    }
    char font[PATH_MAX];
    const char *p = ferry_font_path(path, font, sizeof font);
    int rc = access(p, mode);
    CASE_AGAIN(rc, -1, AT_FDCWD, p, 0, access(path_, mode));
    return rc;
}

/* ---- directories ------------------------------------------------------------------- */

struct mac_dirent {
    uint64_t ino, seekoff;
    uint16_t reclen, namlen;
    uint8_t type;
    char name[1024];
};

struct mac_DIR {
    int fd; /* Mac headers may read the descriptor from the start of DIR */
    DIR *dir;
    struct mac_dirent entry;
};

static struct mac_DIR *wrap_dir(DIR *d)
{
    if (!d)
        return NULL;
    struct mac_DIR *m = calloc(1, sizeof *m);
    if (!m) {
        closedir(d);
        errno = ENOMEM;
        return NULL;
    }
    m->dir = d;
    m->fd = dirfd(d);
    return m;
}

static struct mac_DIR *mac_opendir(const char *path)
{
    char font[PATH_MAX];
    const char *p = ferry_font_path(path, font, sizeof font);
    DIR *d = opendir(p);
    CASE_AGAIN(d, NULL, AT_FDCWD, p, 0, opendir(path_));
    return wrap_dir(d);
}
static struct mac_DIR *mac_fdopendir(int fd) { return wrap_dir(fdopendir(fd)); }

static struct mac_dirent *mac_readdir(struct mac_DIR *m)
{
    struct dirent *e = readdir(m->dir);
    if (!e)
        return NULL;
    size_t len = strlen(e->d_name); /* at most 255 on Linux */
    m->entry.ino = e->d_ino;
    m->entry.seekoff = e->d_off;
    m->entry.namlen = len;
    m->entry.type = e->d_type;
    m->entry.reclen = (uint16_t)((__builtin_offsetof(struct mac_dirent, name) + len + 1 + 3) & ~3u);
    memcpy(m->entry.name, e->d_name, len);
    m->entry.name[len] = 0;
    return &m->entry;
}

/* The older struct dirent, of a program built for Intel without 64-bit
 * inodes (the calls without "$INODE64", as Free Pascal's Darwin library
 * makes them, freemac 1.NEXT, Double Commander): a 32-bit inode number and
 * a name of at most 255 bytes, as Mac OS X 10.4's <sys/dirent.h> has it. */
struct mac_dirent_old {
    uint32_t ino;
    uint16_t reclen;
    uint8_t type, namlen;
    char name[256];
};
_Static_assert(sizeof(struct mac_dirent_old) == 264, "the older Mac struct dirent is 264 bytes");

static struct mac_dirent_old *mac_readdir_old(struct mac_DIR *m)
{
    static __thread struct mac_dirent_old entry;
    struct mac_dirent *e = mac_readdir(m);
    if (!e)
        return NULL;
    size_t len = e->namlen > 255 ? 255 : e->namlen;
    memset(&entry, 0, sizeof entry);
    entry.ino = (uint32_t)e->ino;
    entry.type = e->type;
    entry.namlen = (uint8_t)len;
    entry.reclen = (uint16_t)((__builtin_offsetof(struct mac_dirent_old, name) + len + 1 + 3) & ~3u);
    memcpy(entry.name, e->name, len);
    return &entry;
}

/* readdir_r(3): the next entry copied into the caller's Mac dirent, or
 * *result NULL at the end. */
static int mac_readdir_r(struct mac_DIR *m, struct mac_dirent *entry, struct mac_dirent **result)
{
    int saved = errno;
    errno = 0;
    struct mac_dirent *e = mac_readdir(m);
    if (!e) {
        *result = NULL;
        int err = errno;
        errno = saved;
        return err;
    }
    memcpy(entry, e, __builtin_offsetof(struct mac_dirent, name) + e->namlen + 1);
    *result = entry;
    errno = saved;
    return 0;
}

static int mac_closedir(struct mac_DIR *m)
{
    int rc = closedir(m->dir);
    free(m);
    return rc;
}

static void mac_rewinddir(struct mac_DIR *m) { rewinddir(m->dir); }

/* scandir(3) (freemac 1.221, Ferry 0.45.0): each entry is copied out in
 * the Mac's layout, as long as its own record says, and sorted with the
 * program's comparison, which is handed the Mac entries. */
static int mac_alphasort(const struct mac_dirent **a, const struct mac_dirent **b)
{
    return strcoll((*a)->name, (*b)->name);
}

static int (*scandir_compare)(const struct mac_dirent **, const struct mac_dirent **);
static int scandir_trampoline(const void *a, const void *b)
{
    return scandir_compare((const struct mac_dirent **)a, (const struct mac_dirent **)b);
}

static int mac_scandir(const char *path, struct mac_dirent ***out, int (*select)(const struct mac_dirent *),
                       int (*compare)(const struct mac_dirent **, const struct mac_dirent **))
{
    static pthread_mutex_t sort_lock = PTHREAD_MUTEX_INITIALIZER;
    struct mac_DIR *d = mac_opendir(path);
    if (!d)
        return -1;
    struct mac_dirent **list = NULL;
    size_t n = 0, cap = 0;
    struct mac_dirent *e;
    while ((e = mac_readdir(d))) {
        if (select && !select(e))
            continue;
        if (n == cap) {
            cap = cap ? cap * 2 : 32;
            struct mac_dirent **bigger = realloc(list, cap * sizeof *list);
            if (!bigger)
                goto nomem;
            list = bigger;
        }
        struct mac_dirent *copy = malloc(e->reclen);
        if (!copy)
            goto nomem;
        memcpy(copy, e, e->reclen);
        list[n++] = copy;
    }
    mac_closedir(d);
    if (compare && n > 1) {
        pthread_mutex_lock(&sort_lock);
        scandir_compare = compare;
        qsort(list, n, sizeof *list, scandir_trampoline);
        pthread_mutex_unlock(&sort_lock);
    }
    *out = list;
    return (int)n;
nomem:
    while (n)
        free(list[--n]);
    free(list);
    mac_closedir(d);
    errno = ENOMEM;
    return -1;
}
static int mac_dirfd(struct mac_DIR *m) { return m->fd; }
static long mac_telldir(struct mac_DIR *m) { return telldir(m->dir); }
static void mac_seekdir(struct mac_DIR *m, long pos) { seekdir(m->dir, pos); }

/* ---- memory maps and clocks --------------------------------------------------------- */

static void *mac_mmap(void *addr, size_t len, int prot, int flags, int fd, off_t off)
{
    int lf = flags & 0x3;                 /* MAP_SHARED / MAP_PRIVATE */
    if (flags & 0x0010) lf |= MAP_FIXED;
    if (flags & 0x0040) lf |= MAP_NORESERVE;
    if (flags & 0x1000) lf |= MAP_ANONYMOUS;
    /* A Mac never refuses a private anonymous map for want of memory: pages
     * are only counted once touched. Linux's default heuristic refuses one
     * larger than its memory and swap, as WebKit's 100 GB reservation for
     * JavaScript in JavaFX's web view is (freemac 1.NEXT, JabRef), so a
     * large one is not counted up front, as on the Mac. */
    if ((flags & 0x1003) == 0x1002 && len >= ((size_t)1 << 30)) lf |= MAP_NORESERVE;
    return mmap(addr, len, prot, lf, (flags & 0x1000) ? -1 : fd, off);
}

static clockid_t clock_to_linux(int c)
{
    switch (c) {
    case 0: return CLOCK_REALTIME;
    case 4: case 5: return CLOCK_MONOTONIC_RAW;
    case 6: case 8: case 9: return CLOCK_MONOTONIC;
    case 12: return CLOCK_PROCESS_CPUTIME_ID;
    case 16: return CLOCK_THREAD_CPUTIME_ID;
    default: return (clockid_t)-1;
    }
}

static int mac_clock_gettime(int c, struct timespec *ts)
{
    clockid_t id = clock_to_linux(c);
    if (id == (clockid_t)-1) {
        errno = EINVAL;
        return -1;
    }
    return clock_gettime(id, ts);
}

static int mac_clock_getres(int c, struct timespec *ts)
{
    clockid_t id = clock_to_linux(c);
    if (id == (clockid_t)-1) {
        errno = EINVAL;
        return -1;
    }
    return clock_getres(id, ts);
}

static uint64_t mac_clock_gettime_nsec_np(int c)
{
    struct timespec ts;
    if (mac_clock_gettime(c, &ts) < 0)
        return 0;
    return (uint64_t)ts.tv_sec * 1000000000ull + ts.tv_nsec;
}

/* ---- signals ----------------------------------------------------------------------- */

static const int mac_to_linux_sig[32] = {
    0, SIGHUP, SIGINT, SIGQUIT, SIGILL, SIGTRAP, SIGABRT, 0 /* EMT */, SIGFPE, SIGKILL,
    SIGBUS, SIGSEGV, SIGSYS, SIGPIPE, SIGALRM, SIGTERM, SIGURG, SIGSTOP, SIGTSTP, SIGCONT,
    SIGCHLD, SIGTTIN, SIGTTOU, SIGIO, SIGXCPU, SIGXFSZ, SIGVTALRM, SIGPROF, SIGWINCH,
    0 /* INFO */, SIGUSR1, SIGUSR2,
};

/* for posix_spawn's open actions (libc_apps.c; freemac 1.233) */
int ferry_open_flags_to_linux(int mac) { return open_to_linux(mac); }

int ferry_signal_to_linux(int s) { return s > 0 && s < 32 ? mac_to_linux_sig[s] : 0; }

int ferry_signal_to_mac(int s)
{
    for (int i = 1; i < 32; i++)
        if (mac_to_linux_sig[i] == s)
            return i;
    return 0;
}

static int sig_or_fail(int mac)
{
    if (mac == 0)
        return 0;
    int s = ferry_signal_to_linux(mac);
    if (!s)
        errno = EINVAL;
    return s ? s : -1;
}

static uint32_t set_to_mac(const sigset_t *set)
{
    uint32_t out = 0;
    for (int i = 1; i < 32; i++)
        if (mac_to_linux_sig[i] && sigismember(set, mac_to_linux_sig[i]) == 1)
            out |= 1u << (i - 1);
    return out;
}

static void set_to_linux(uint32_t mac, sigset_t *set)
{
    sigemptyset(set);
    for (int i = 1; i < 32; i++)
        if ((mac & (1u << (i - 1))) && mac_to_linux_sig[i])
            sigaddset(set, mac_to_linux_sig[i]);
}

static int mac_sigemptyset(uint32_t *set) { *set = 0; return 0; }
static int mac_sigfillset(uint32_t *set) { *set = 0xffffffffu; return 0; }
static int mac_sigaddset(uint32_t *set, int s)
{
    if (s <= 0 || s >= 32) { errno = EINVAL; return -1; }
    *set |= 1u << (s - 1);
    return 0;
}
static int mac_sigdelset(uint32_t *set, int s)
{
    if (s <= 0 || s >= 32) { errno = EINVAL; return -1; }
    *set &= ~(1u << (s - 1));
    return 0;
}
static int mac_sigismember(const uint32_t *set, int s)
{
    if (s <= 0 || s >= 32) { errno = EINVAL; return -1; }
    return (*set >> (s - 1)) & 1;
}

static int mac_sigprocmask(int how, const uint32_t *set, uint32_t *old)
{
    sigset_t in, out;
    int lhow = how == 1 ? SIG_BLOCK : how == 2 ? SIG_UNBLOCK : how == 3 ? SIG_SETMASK : -1;
    if (lhow < 0 && set) {
        errno = EINVAL;
        return -1;
    }
    if (set)
        set_to_linux(*set, &in);
    int rc = sigprocmask(lhow < 0 ? SIG_BLOCK : lhow, set ? &in : NULL, &out);
    if (rc == 0 && old)
        *old = set_to_mac(&out);
    return rc;
}

/* The same for the calling thread only, returning an error number instead of setting errno. */
static int mac_pthread_sigmask(int how, const uint32_t *set, uint32_t *old)
{
    sigset_t in, out;
    int lhow = how == 1 ? SIG_BLOCK : how == 2 ? SIG_UNBLOCK : how == 3 ? SIG_SETMASK : -1;
    if (lhow < 0 && set)
        return ferry_errno_to_mac(EINVAL);
    if (set)
        set_to_linux(*set, &in);
    int rc = pthread_sigmask(lhow < 0 ? SIG_BLOCK : lhow, set ? &in : NULL, &out);
    if (rc == 0 && old)
        *old = set_to_mac(&out);
    return ferry_errno_to_mac(rc);
}

static int mac_pthread_kill(pthread_t t, int sig)
{
    int lsig = sig ? ferry_signal_to_linux(sig) : 0;
    if (sig && !lsig)
        return ferry_errno_to_mac(EINVAL);
    return ferry_errno_to_mac(pthread_kill((pthread_t)ferry_pthread_to_host((unsigned long)t), lsig));
}

/* The Mac program's handlers get Mac signal numbers, so they run behind a trampoline. */
struct mac_siginfo {
    int32_t signo, err, code, pid;
    uint32_t uid;
    int32_t status;
    void *addr;
    uint64_t value;
    long band;
    unsigned long pad[7];
};

struct mac_sigaction {
    void *handler;
    uint32_t mask;
    int32_t flags;
};

#define MAC_SA_ONSTACK   0x0001
#define MAC_SA_RESTART   0x0002
#define MAC_SA_RESETHAND 0x0004
#define MAC_SA_NOCLDSTOP 0x0008
#define MAC_SA_NODEFER   0x0010
#define MAC_SA_NOCLDWAIT 0x0020
#define MAC_SA_SIGINFO   0x0040

static void *mac_handler[65];

static void trampoline(int s)
{
    ferry_thread_tsd_signal();
    ((void (*)(int))mac_handler[s])(ferry_signal_to_mac(s));
}

/* The context a Mac signal handler gets as its third argument: a Mac's
 * ucontext_t, whose uc_mcontext points at the x86-64 machine state, the
 * exception state, then the 21 thread-state registers (rax rbx rcx rdx rdi
 * rsi rbp rsp r8-r15 rip rflags cs fs gs), then the float state (the
 * layouts of a Mac's <sys/_types/_ucontext.h> and <mach/i386/_structs.h>,
 * as Go's runtime and other public projects also lay them out). A handler
 * that reads the registers, or changes them to resume elsewhere as Go's
 * goroutine preemption does, gets them, and what it changes is put back
 * (freemac 1.269, for kitty's kitten and other Go programs). */
struct mac_mcontext64 {
    uint16_t trapno, cpu;
    uint32_t err;
    uint64_t faultvaddr;
    uint64_t r[21];
    uint8_t fs[524];
};
struct mac_ucontext {
    int32_t onstack;
    uint32_t sigmask;
    struct mac_stack_t { void *sp; size_t size; int32_t flags; } stack;
    struct mac_ucontext *link;
    uint64_t mcsize;
    struct mac_mcontext64 *mcontext;
};
static const int mac_reg_order[18] = {REG_RAX, REG_RBX, REG_RCX, REG_RDX, REG_RDI, REG_RSI, REG_RBP, REG_RSP, REG_R8,
                                      REG_R9, REG_R10, REG_R11, REG_R12, REG_R13, REG_R14, REG_R15, REG_RIP, REG_EFL};

static void trampoline_info(int s, siginfo_t *info, void *ctx)
{
    ferry_thread_tsd_signal();
    struct mac_siginfo mi = {.signo = ferry_signal_to_mac(s)};
    if (info) {
        mi.code = info->si_code;
        mi.pid = info->si_pid;
        mi.uid = info->si_uid;
        mi.addr = info->si_addr;
        mi.err = ferry_errno_to_mac(info->si_errno);
    }
    ucontext_t *uc = ctx;
    if (!uc) {
        ((void (*)(int, struct mac_siginfo *, void *))mac_handler[s])(mi.signo, &mi, NULL);
        return;
    }
    struct mac_mcontext64 mc;
    memset(&mc, 0, offsetof(struct mac_mcontext64, fs));
    mc.trapno = (uint16_t)uc->uc_mcontext.gregs[REG_TRAPNO];
    mc.err = (uint32_t)uc->uc_mcontext.gregs[REG_ERR];
    mc.faultvaddr = (uint64_t)(uintptr_t)(info ? info->si_addr : 0);
    for (int i = 0; i < 18; i++)
        mc.r[i] = (uint64_t)uc->uc_mcontext.gregs[mac_reg_order[i]];
    uint64_t csgsfs = (uint64_t)uc->uc_mcontext.gregs[REG_CSGSFS];
    mc.r[18] = csgsfs & 0xffff;
    mc.r[19] = (csgsfs >> 32) & 0xffff;
    mc.r[20] = (csgsfs >> 16) & 0xffff;
    struct mac_ucontext mu = {
        .onstack = (uc->uc_stack.ss_flags & SS_ONSTACK) != 0,
        .sigmask = set_to_mac(&uc->uc_sigmask),
        .stack = {uc->uc_stack.ss_sp, uc->uc_stack.ss_size, uc->uc_stack.ss_flags & SS_ONSTACK ? 1 : 0},
        .mcsize = sizeof mc,
        .mcontext = &mc,
    };
    ((void (*)(int, struct mac_siginfo *, void *))mac_handler[s])(mi.signo, &mi, &mu);
    for (int i = 0; i < 18; i++)
        uc->uc_mcontext.gregs[mac_reg_order[i]] = (greg_t)mc.r[i];
}

/* SIGEMT and SIGINFO have no Linux signal, so nothing ever raises them; a
 * program may still set and read their handlers (Node.js resets every
 * signal at start), so those are kept here. */
static struct mac_sigaction unraised[32];

/* FERRY_CRASH_REPORT=1: a program that crashes says where, in which image
 * and near which symbol, with the frames its frame pointers lead to, and
 * the program's own handlers for crashes aren't installed, so that the
 * report comes first (freemac 1.266, for finding why an app's helper
 * process ends). */
static int crash_report;

static int crash_read(uintptr_t a, void *out, size_t n)
{
    struct iovec l = {out, n}, r = {(void *)a, n};
    return syscall(SYS_process_vm_readv, getpid(), &l, 1, &r, 1, 0) == (long)n ? 0 : -1;
}

static void crash_where(uintptr_t a)
{
    struct image *im = ferry_image_containing((void *)a);
    if (im) {
        void *sa = NULL;
        const char *sn = ferry_image_nearest(im, (void *)a, &sa);
        /* a stripped program: the nearer of its symbols and its
         * Objective-C methods (freemac 1.307) */
        const void *ms = NULL;
        const char *mn = ferry_objc_method_near((void *)a, &ms);
        if (mn && (uintptr_t)ms > (uintptr_t)sa && ferry_image_containing(ms) == im) {
            sn = mn;
            sa = (void *)ms;
        }
        const char *path = ferry_image_path(im), *base = strrchr(path, '/');
        fprintf(stderr, "  %#lx %s+%#lx %s+%#lx\n", (unsigned long)a, base ? base + 1 : path,
                (unsigned long)(a - (uintptr_t)ferry_image_header(im)), sn ? sn : "?",
                (unsigned long)(sn ? a - (uintptr_t)sa : 0));
        return;
    }
    Dl_info d;
    if (dladdr((void *)a, &d) && d.dli_fname) {
        /* this system's library by name, which an address in it alone doesn't tell */
        const char *lib = strrchr(d.dli_fname, '/');
        lib = lib ? lib + 1 : d.dli_fname;
        fprintf(stderr, "  %#lx %s %s+%#lx\n", (unsigned long)a, *lib ? lib : "ferry",
                d.dli_sname ? d.dli_sname : "?",
                (unsigned long)(a - (uintptr_t)(d.dli_saddr ? d.dli_saddr : d.dli_fbase)));
    }
    else
        fprintf(stderr, "  %#lx\n", (unsigned long)a);
}

static void crash_handler(int sig, siginfo_t *si, void *ctx)
{
    ucontext_t *uc = ctx;
    uintptr_t ip = (uintptr_t)uc->uc_mcontext.gregs[REG_RIP], bp = (uintptr_t)uc->uc_mcontext.gregs[REG_RBP];
    fprintf(stderr, "ferry: process %d thread %ld crashed: signal %d (code %d), address %p\n", getpid(),
            (long)syscall(SYS_gettid), sig, si->si_code, si->si_addr);
    char sel[64] = {0};
    crash_read((uintptr_t)uc->uc_mcontext.gregs[REG_RSI], sel, sizeof sel - 1);
    for (unsigned i = 0; i < sizeof sel; i++)
        if (sel[i] && (sel[i] < 0x20 || sel[i] > 0x7e)) {
            sel[i] = 0;
            break;
        }
    fprintf(stderr, "  rdi %#llx rsi %#llx (\"%s\") rdx %#llx rsp %#llx\n",
            (unsigned long long)uc->uc_mcontext.gregs[REG_RDI], (unsigned long long)uc->uc_mcontext.gregs[REG_RSI], sel,
            (unsigned long long)uc->uc_mcontext.gregs[REG_RDX], (unsigned long long)uc->uc_mcontext.gregs[REG_RSP]);
    crash_where(ip);
    for (int i = 0; i < 24 && bp; i++) {
        uintptr_t frame[2];
        if (crash_read(bp, frame, sizeof frame) < 0 || !frame[1])
            break;
        crash_where(frame[1]);
        if (frame[0] <= bp)
            break;
        bp = frame[0];
    }
    /* Code built without frame pointers breaks that chain, so with
     * FERRY_CRASH_REPORT=2 the stack's words that point into a program's
     * code follow: likely return addresses, the callers (freemac 1.267). */
    const char *e = getenv("FERRY_CRASH_REPORT");
    if (e && *e == '2') {
        fprintf(stderr, "  stack words into code:\n");
        uintptr_t sp = (uintptr_t)uc->uc_mcontext.gregs[REG_RSP];
        int shown = 0;
        for (int i = 0; i < 4096 && shown < 40; i++) {
            uintptr_t w;
            if (crash_read(sp + 8 * (uintptr_t)i, &w, sizeof w) < 0)
                break;
            if (w > 4096 && ferry_image_containing((void *)w)) {
                crash_where(w);
                shown++;
            }
        }
    }
    _exit(128 + sig);
}

/* The same report from where it is called, for an error Ferry raises
 * itself (an unrecognized selector), which an app's own abort handler
 * would otherwise end without one (freemac 1.370). */
void ferry_crash_report_here(void)
{
    const char *e = getenv("FERRY_CRASH_REPORT");
    if (!e || !*e || *e == '0')
        return;
    uintptr_t sp = (uintptr_t)__builtin_frame_address(0), bp = sp;
    fprintf(stderr, "ferry: frames:\n");
    for (int i = 0; i < 24 && bp; i++) {
        uintptr_t frame[2];
        if (crash_read(bp, frame, sizeof frame) < 0 || !frame[1])
            break;
        crash_where(frame[1]);
        if (frame[0] <= bp)
            break;
        bp = frame[0];
    }
    fprintf(stderr, "ferry: stack words into code:\n");
    int shown = 0;
    for (int i = 0; i < 4096 && shown < 40; i++) {
        uintptr_t w;
        if (crash_read(sp + 8 * (uintptr_t)i, &w, sizeof w) < 0)
            break;
        if (w > 4096 && ferry_image_containing((void *)w)) {
            crash_where(w);
            shown++;
        }
    }
}

void ferry_crash_report_init(void)
{
    const char *e = getenv("FERRY_CRASH_REPORT");
    if (!e || !*e || *e == '0')
        return;
    crash_report = 1;
    struct sigaction sa = {0};
    sa.sa_sigaction = crash_handler;
    sa.sa_flags = SA_SIGINFO | SA_ONSTACK;
    /* SIGABRT too: an uncaught exception ends in abort(), and where it was
     * thrown is the useful part (freemac 1.271) */
    int sigs[] = {SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGFPE, SIGABRT};
    for (unsigned i = 0; i < sizeof sigs / sizeof sigs[0]; i++)
        sigaction(sigs[i], &sa, NULL);
}

/* A Mac stack_t (ss_size before ss_flags) and its flags. */
struct mac_stack {
    void *sp;
    size_t size;
    int flags;
};
#define MAC_SS_ONSTACK 0x0001
#define MAC_SS_DISABLE 0x0004

/* The alternate stack signal handlers run on (Vim sets one up). */
static int mac_sigaltstack(const struct mac_stack *ss, struct mac_stack *old)
{
    stack_t in, out;
    if (ss) {
        in.ss_sp = ss->sp;
        in.ss_size = ss->size;
        in.ss_flags = ss->flags & MAC_SS_DISABLE ? SS_DISABLE : 0;
    }
    if (sigaltstack(ss ? &in : NULL, old ? &out : NULL) != 0)
        return -1;
    if (old) {
        old->sp = out.ss_sp;
        old->size = out.ss_size;
        old->flags = (out.ss_flags & SS_ONSTACK ? MAC_SS_ONSTACK : 0) | (out.ss_flags & SS_DISABLE ? MAC_SS_DISABLE : 0);
    }
    return 0;
}

/* A program that ignores SIGCHLD (or asks with SA_NOCLDWAIT) wants its
 * children gone when they end, with no zombies. Linux would do that for
 * every child of the process, the children that this system's libraries
 * start too, and their own waits then fail: PoCL, the OpenCL that Ferry's
 * OpenCL.framework is served by, links each kernel with a linker it runs
 * and waits for, and Erlang (Wings 3D, freemac 1.346) ignores SIGCHLD. So
 * here the children the program itself starts are noted and reaped when
 * one ends, and other children are left to whoever waits for them. */
#define MAC_CHILDREN 256
static pid_t mac_children[MAC_CHILDREN];
static int children_ignored;   /* 1: SIG_IGN, 2: SIG_DFL with SA_NOCLDWAIT */

static void reap_mac_children(void)
{
    for (int i = 0; i < MAC_CHILDREN; i++) {
        pid_t c = __atomic_load_n(&mac_children[i], __ATOMIC_SEQ_CST);
        if (c > 0 && waitpid(c, NULL, WNOHANG) != 0)
            __atomic_compare_exchange_n(&mac_children[i], &c, 0, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
    }
}

static void children_ended(int s)
{
    (void)s;
    int saved = errno;
    reap_mac_children();
    errno = saved;
}

void ferry_note_child(int pid)
{
    if (pid <= 0)
        return;
    for (int i = 0; i < MAC_CHILDREN; i++) {
        pid_t none = 0;
        if (__atomic_compare_exchange_n(&mac_children[i], &none, pid, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST))
            break;
    }
    /* it may have ended before it was noted */
    if (__atomic_load_n(&children_ignored, __ATOMIC_SEQ_CST))
        reap_mac_children();
}

static int mac_sigaction(int mac, const struct mac_sigaction *act, struct mac_sigaction *old)
{
    if (mac > 0 && mac < 32 && !mac_to_linux_sig[mac]) {
        if (old)
            *old = unraised[mac];
        if (act)
            unraised[mac] = *act;
        return 0;
    }
    int s = sig_or_fail(mac);
    if (s <= 0)
        return s == 0 ? (errno = EINVAL, -1) : -1;
    if (crash_report && act && (s == SIGSEGV || s == SIGBUS || s == SIGILL || s == SIGTRAP || s == SIGFPE))
        return 0; /* the crash report stays */
    struct sigaction in = {0}, out;
    if (act) {
        int f = act->flags;
        in.sa_flags = (f & MAC_SA_ONSTACK ? SA_ONSTACK : 0) | (f & MAC_SA_RESTART ? SA_RESTART : 0)
            | (f & MAC_SA_RESETHAND ? SA_RESETHAND : 0) | (f & MAC_SA_NOCLDSTOP ? SA_NOCLDSTOP : 0)
            | (f & MAC_SA_NODEFER ? SA_NODEFER : 0) | (f & MAC_SA_NOCLDWAIT ? SA_NOCLDWAIT : 0)
            | (f & MAC_SA_SIGINFO ? SA_SIGINFO : 0);
        set_to_linux(act->mask, &in.sa_mask);
        if (act->handler == SIG_DFL || act->handler == SIG_IGN) {
            in.sa_handler = act->handler;
        } else {
            mac_handler[s] = act->handler;
            if (f & MAC_SA_SIGINFO)
                in.sa_sigaction = trampoline_info;
            else
                in.sa_handler = trampoline;
        }
    }
    int ignoring = 0;
    if (s == SIGCHLD && act && (act->handler == SIG_IGN || (act->handler == SIG_DFL && (act->flags & MAC_SA_NOCLDWAIT)))) {
        ignoring = act->handler == SIG_IGN ? 1 : 2;
        in.sa_handler = children_ended;
        in.sa_flags = (in.sa_flags & ~(SA_NOCLDWAIT | SA_SIGINFO | SA_RESETHAND)) | SA_RESTART;
    }
    int was_ignoring = __atomic_load_n(&children_ignored, __ATOMIC_SEQ_CST);
    void *previous = mac_handler[s];
    int rc = ferry_sigaction(s, act ? &in : NULL, &out);
    if (rc == 0 && s == SIGCHLD && act) {
        __atomic_store_n(&children_ignored, ignoring, __ATOMIC_SEQ_CST);
        if (ignoring)
            reap_mac_children();
    }
    if (rc == 0 && s == SIGCHLD && out.sa_handler == children_ended) {
        out.sa_handler = was_ignoring == 1 ? SIG_IGN : SIG_DFL;
        if (was_ignoring == 2)
            out.sa_flags |= SA_NOCLDWAIT;
    }
    if (rc == 0 && old) {
        int f = out.sa_flags;
        old->handler = (out.sa_handler == trampoline || (void *)out.sa_sigaction == (void *)trampoline_info)
            ? previous : (void *)out.sa_handler;
        old->mask = set_to_mac(&out.sa_mask);
        old->flags = (f & SA_ONSTACK ? MAC_SA_ONSTACK : 0) | (f & SA_RESTART ? MAC_SA_RESTART : 0)
            | (f & SA_RESETHAND ? MAC_SA_RESETHAND : 0) | (f & SA_NOCLDSTOP ? MAC_SA_NOCLDSTOP : 0)
            | (f & SA_NODEFER ? MAC_SA_NODEFER : 0) | (f & SA_NOCLDWAIT ? MAC_SA_NOCLDWAIT : 0)
            | (f & SA_SIGINFO ? MAC_SA_SIGINFO : 0);
    }
    return rc;
}

static void *mac_signal(int mac, void *handler)
{
    struct mac_sigaction act = {.handler = handler, .flags = MAC_SA_RESTART}, old;
    if (mac_sigaction(mac, &act, &old) < 0)
        return SIG_ERR;
    return old.handler;
}

static int mac_kill(pid_t pid, int mac)
{
    int s = sig_or_fail(mac);
    return s < 0 ? -1 : kill(pid, s);
}

static int mac_killpg(pid_t pg, int mac)
{
    int s = sig_or_fail(mac);
    return s < 0 ? -1 : killpg(pg, s);
}

static int mac_raise(int mac)
{
    int s = sig_or_fail(mac);
    return s < 0 ? -1 : raise(s);
}

static char *mac_strsignal(int mac) { return strsignal(ferry_signal_to_linux(mac)); }

/* A child killed by a signal reports that signal's number inside the status. */
static int status_to_mac(int st)
{
    if (WIFSIGNALED(st))
        return (st & ~0x7f) | ferry_signal_to_mac(WTERMSIG(st));
    if (WIFSTOPPED(st))
        return (ferry_signal_to_mac(WSTOPSIG(st)) << 8) | 0x7f;
    return st;
}

static pid_t mac_waitpid(pid_t pid, int *status, int options)
{
    /* WNOHANG 1 and WUNTRACED 2 are the same on both systems. */
    int st = 0;
    pid_t rc = waitpid(pid, &st, options & 3);
    if (rc > 0 && status)
        *status = status_to_mac(st);
    return rc;
}

static pid_t mac_wait(int *status) { return mac_waitpid(-1, status, 0); }

/* freemac 1.232, Ferry 0.56.0: what Qt's process launcher waits with. The
 * use figures (struct rusage) are laid out the same on both systems. */
static pid_t mac_wait4(pid_t pid, int *status, int options, struct rusage *ru)
{
    int st = 0;
    pid_t rc = wait4(pid, &st, options & 3, ru);
    if (rc > 0 && status)
        *status = status_to_mac(st);
    return rc;
}

static pid_t mac_wait3(int *status, int options, struct rusage *ru) { return mac_wait4(-1, status, options, ru); }

#define MAC_WEXITED    0x04
#define MAC_WSTOPPED   0x08
#define MAC_WCONTINUED 0x10
#define MAC_WNOWAIT    0x20

/* P_ALL, P_PID and P_PGID are 0, 1 and 2 on both, and so are the CLD_
 * codes; the wait flags and the record differ. */
static int mac_waitid(int idtype, id_t id, struct mac_siginfo *info, int options)
{
    int o = (options & 1 ? WNOHANG : 0) | (options & MAC_WEXITED ? WEXITED : 0)
          | (options & MAC_WSTOPPED ? WSTOPPED : 0) | (options & MAC_WCONTINUED ? WCONTINUED : 0)
          | (options & MAC_WNOWAIT ? WNOWAIT : 0);
    siginfo_t li;
    memset(&li, 0, sizeof li);
    int rc = waitid((idtype_t)idtype, id, &li, o);
    if (rc == 0 && info) {
        memset(info, 0, sizeof *info);
        if (li.si_pid) {
            info->signo = ferry_signal_to_mac(li.si_signo);
            info->code = li.si_code;
            info->pid = li.si_pid;
            info->uid = li.si_uid;
            /* an exit code, or the number of the signal that ended or stopped the child */
            info->status = li.si_code == CLD_EXITED ? li.si_status : ferry_signal_to_mac(li.si_status);
        }
    }
    return rc;
}

/* ---- system information --------------------------------------------------------------- */

static long mac_sysconf(int name)
{
    switch (name) {
    case 1: return sysconf(_SC_ARG_MAX);
    case 2: return sysconf(_SC_CHILD_MAX);
    case 3: return sysconf(_SC_CLK_TCK);
    case 4: return sysconf(_SC_NGROUPS_MAX);
    case 5: return sysconf(_SC_OPEN_MAX);
    case 6: return 200112L;   /* _SC_JOB_CONTROL */
    case 7: return 200112L;   /* _SC_SAVED_IDS */
    case 8: return 200112L;   /* _SC_VERSION */
    case 15: return sysconf(_SC_LINE_MAX);
    case 26: return sysconf(_SC_STREAM_MAX);
    case 27: return sysconf(_SC_TZNAME_MAX);
    case 29: return sysconf(_SC_PAGESIZE);
    /* Erlang's socket module asks for the most buffers one sendmsg takes
     * and stops if the answer isn't positive (Wings 3D, freemac 1.346). */
    /* Semaphores: Python's process pools ask how many a process may have,
     * and take an error as a reason not to start; this system says -1 with
     * no error, meaning no fixed limit (conda's installer, freemac 1.371). */
    case 37: return sysconf(_SC_SEMAPHORES);
    case 49: return sysconf(_SC_SEM_NSEMS_MAX);
    case 50: return sysconf(_SC_SEM_VALUE_MAX);
    case 56: return sysconf(_SC_IOV_MAX);
    case 57: return sysconf(_SC_NPROCESSORS_CONF);
    case 58: return sysconf(_SC_NPROCESSORS_ONLN);
    case 70: return sysconf(_SC_GETGR_R_SIZE_MAX);
    case 71: return sysconf(_SC_GETPW_R_SIZE_MAX);
    case 73: return sysconf(_SC_LOGIN_NAME_MAX);
    case 72: return sysconf(_SC_HOST_NAME_MAX);
    case 74: return 200112L;  /* _SC_MONOTONIC_CLOCK */
    case 82: return 200112L;  /* _SC_THREAD_ATTR_STACKADDR */
    case 83: return 200112L;  /* _SC_THREAD_ATTR_STACKSIZE */
    /* Threads: the OpenMP runtime Mac apps bring sizes the threads it
     * starts by the least stack a thread may have, and took an error as a
     * size too big to give (Hugin's preview stopped, freemac 1.386). */
    case 85: return sysconf(_SC_THREAD_DESTRUCTOR_ITERATIONS);
    case 86: return sysconf(_SC_THREAD_KEYS_MAX);
    case 93: return sysconf(_SC_THREAD_STACK_MIN);
    case 94: return sysconf(_SC_THREAD_THREADS_MAX);
    case 96: return 200112L;  /* _SC_THREADS */
    case 200: return sysconf(_SC_PHYS_PAGES);
    default:
        errno = EINVAL;
        return -1;
    }
}

struct mac_utsname { char sysname[256], nodename[256], release[256], version[256], machine[256]; };

static int mac_uname(struct mac_utsname *u)
{
    struct utsname l;
    if (uname(&l) < 0)
        return -1;
    memset(u, 0, sizeof *u);
    /* Programs check these names to pick Mac behaviour. Report the macOS
     * family Ferry imitates, and say in the version where it really runs
     * (sysversion.c; sysctl's kern.version is the same text). */
    snprintf(u->sysname, sizeof u->sysname, "Darwin");
    snprintf(u->nodename, sizeof u->nodename, "%s", l.nodename);
    snprintf(u->release, sizeof u->release, "%s", FERRY_DARWIN_RELEASE);
    snprintf(u->version, sizeof u->version, "%s", ferry_kernel_version());
    snprintf(u->machine, sizeof u->machine, "x86_64");
    return 0;
}

struct mac_passwd {
    char *name, *passwd;
    uint32_t uid, gid;
    long change;
    char *class_, *gecos, *dir, *shell;
    long expire;
};

static struct mac_passwd *to_mac_passwd(struct passwd *p)
{
    static __thread struct mac_passwd m;
    if (!p)
        return NULL;
    m = (struct mac_passwd){.name = p->pw_name, .passwd = p->pw_passwd, .uid = p->pw_uid,
                            .gid = p->pw_gid, .class_ = "", .gecos = p->pw_gecos,
                            .dir = p->pw_dir, .shell = p->pw_shell};
    return &m;
}

static struct mac_passwd *mac_getpwuid(uid_t uid) { return to_mac_passwd(getpwuid(uid)); }

/* BSD's names for a user's and a group's id, as ls -l prints them: the
 * name, or the number when there is none and nomatch is 0, or NULL when
 * nomatch isn't (Sloth, freemac 1.379). */
static const char *mac_user_from_uid(uid_t uid, int nomatch)
{
    static __thread char number[24];
    struct passwd *p = getpwuid(uid);
    if (p && p->pw_name)
        return p->pw_name;
    if (nomatch)
        return NULL;
    snprintf(number, sizeof number, "%u", (unsigned)uid);
    return number;
}
static const char *mac_group_from_gid(gid_t gid, int nomatch)
{
    static __thread char number[24];
    struct group *g = getgrgid(gid);
    if (g && g->gr_name)
        return g->gr_name;
    if (nomatch)
        return NULL;
    snprintf(number, sizeof number, "%u", (unsigned)gid);
    return number;
}
static struct mac_passwd *mac_getpwnam(const char *name) { return to_mac_passwd(getpwnam(name)); }
/* The user list in turn (Vim completes ~user names with it). */
static struct mac_passwd *mac_getpwent(void) { return to_mac_passwd(getpwent()); }
static void mac_setpwent(void) { setpwent(); }
static void mac_endpwent(void) { endpwent(); }

/* Access control lists: Linux's are another kind (and libacl isn't always
 * there), so a file has none here; setting one isn't supported, which
 * programs take as a file system without them, as on a Mac's FAT disk. */
static void *mac_acl_get_file(const char *path, int type)
{
    errno = ENOTSUP;
    return NULL;
}
static int mac_acl_set_file(const char *path, int type, void *acl)
{
    errno = ENOTSUP;
    return -1;
}
static int mac_acl_free(void *p) { return 0; }
static void mac_sync(void) { sync(); }

#define MAC_TIOCGWINSZ 0x40087468ul
#define MAC_FIONREAD   0x4004667ful
#define MAC_FIONBIO    0x8004667eul
#define MAC_TIOCPTYGNAME 0x40807453ul /* _IOC_OUT 't' 83, char[128] */
#define MAC_TIOCPTYGRANT 0x20007454ul
#define MAC_TIOCPTYUNLK  0x20007452ul
#define MAC_SIOCGIFMTU 0xc0206933ul /* a Mac's struct ifreq is 32 bytes, Linux's 40 */

/* Requests whose argument is the same on both, by their Mac numbers
 * (<sys/filio.h>, <sys/ttycom.h>). Rust's standard library marks its
 * descriptors close-on-exec with FIOCLEX; terminals size and own their
 * pseudo-terminals with the tty ones (freemac 1.268). */
static const struct { unsigned long mac, linux_; } same_ioctls[] = {
    {0x20006601ul, FIOCLEX},   {0x20006602ul, FIONCLEX},  {0x8004667dul, FIOASYNC},
    {0x80087467ul, TIOCSWINSZ}, {0x40047477ul, TIOCGPGRP}, {0x80047476ul, TIOCSPGRP},
    {0x20007461ul, TIOCSCTTY}, {0x20007471ul, TIOCNOTTY}, {0x40047473ul, TIOCOUTQ},
    {0x2000740dul, TIOCEXCL},  {0x2000740eul, TIOCNXCL},  {0x80017472ul, TIOCSTI},
};

static int mac_ioctl(int fd, unsigned long req, ...)
{
    va_list ap;
    va_start(ap, req);
    void *arg = va_arg(ap, void *);
    va_end(ap);
    if (req == MAC_TIOCGWINSZ) /* struct winsize is the same on both */
        return ioctl(fd, TIOCGWINSZ, arg);
    if (req == MAC_FIONREAD)
        return ioctl(fd, FIONREAD, arg);
    if (req == MAC_FIONBIO) /* an int, nonzero for non-blocking */
        return ioctl(fd, FIONBIO, arg);
    for (size_t i = 0; i < sizeof same_ioctls / sizeof *same_ioctls; i++)
        if (req == same_ioctls[i].mac)
            return ioctl(fd, same_ioctls[i].linux_, req == 0x20007461ul ? 0 : arg);
    /* A Mac's pseudo-terminal master: its other end's name (128 bytes),
     * and the grant and unlock that grantpt and unlockpt make. node-pty,
     * which VS Code's terminal uses, asks with these (freemac 1.322). */
    if (req == MAC_TIOCPTYGNAME) {
        char name[128];
        if (!arg) {
            errno = EFAULT;
            return -1;
        }
        if (ptsname_r(fd, name, sizeof name) != 0) {
            errno = ENOTTY;
            return -1;
        }
        memcpy(arg, name, sizeof name);
        return 0;
    }
    if (req == MAC_TIOCPTYGRANT)
        return grantpt(fd);
    if (req == MAC_TIOCPTYUNLK)
        return unlockpt(fd);
    if (req == MAC_SIOCGIFMTU && arg) { /* both put the name first and the MTU after it */
        struct ifreq lr;
        memset(&lr, 0, sizeof lr);
        memcpy(lr.ifr_name, arg, IFNAMSIZ);
        lr.ifr_name[IFNAMSIZ - 1] = 0;
        if (ioctl(fd, SIOCGIFMTU, &lr) < 0)
            return -1;
        memcpy((char *)arg + IFNAMSIZ, &lr.ifr_mtu, sizeof(int));
        return 0;
    }
    if (ferry_verbose)
        fprintf(stderr, "ferry: ioctl %#lx on %d isn't translated yet\n", req, fd);
    errno = ENOTTY;
    return -1;
}

/* Resource numbers differ, and so does the "no limit" value. */
#define MAC_RLIM_INFINITY 0x7fffffffffffffffull

static int rlimit_to_linux(int r)
{
    static const int map[] = {RLIMIT_CPU, RLIMIT_FSIZE, RLIMIT_DATA, RLIMIT_STACK, RLIMIT_CORE,
                              RLIMIT_AS, RLIMIT_MEMLOCK, RLIMIT_NPROC, RLIMIT_NOFILE};
    return r >= 0 && r < 9 ? map[r] : -1;
}

static int mac_getrlimit(int r, uint64_t lim[2])
{
    int lr = rlimit_to_linux(r);
    struct rlimit l;
    if (lr < 0) {
        errno = EINVAL;
        return -1;
    }
    if (getrlimit(lr, &l) < 0)
        return -1;
    lim[0] = l.rlim_cur == RLIM_INFINITY ? MAC_RLIM_INFINITY : l.rlim_cur;
    lim[1] = l.rlim_max == RLIM_INFINITY ? MAC_RLIM_INFINITY : l.rlim_max;
    return 0;
}

/* The same layout as Linux's, but a Mac counts ru_maxrss in bytes and
 * Linux in kilobytes (FFmpeg's -benchmark prints it; freemac 1.233,
 * Ferry 0.57.0). RUSAGE_SELF and RUSAGE_CHILDREN are the same numbers. */
static int mac_getrusage(int who, struct rusage *r)
{
    if (getrusage(who, r) < 0)
        return -1;
    r->ru_maxrss *= 1024;
    return 0;
}

static int mac_setrlimit(int r, const uint64_t lim[2])
{
    int lr = rlimit_to_linux(r);
    if (lr < 0) {
        errno = EINVAL;
        return -1;
    }
    struct rlimit l = {lim[0] >= MAC_RLIM_INFINITY ? RLIM_INFINITY : lim[0],
                       lim[1] >= MAC_RLIM_INFINITY ? RLIM_INFINITY : lim[1]};
    return setrlimit(lr, &l);
}

/* Locale categories are numbered differently. */
static int category_to_linux(int c)
{
    static const int map[] = {LC_ALL, LC_COLLATE, LC_CTYPE, LC_MONETARY, LC_NUMERIC, LC_TIME, LC_MESSAGES};
    return c >= 0 && c < 7 ? map[c] : -1;
}

/* The name a program asked for, by Mac category, when glibc had to stand
 * another in for it (see ferry_host_locale): asking back gives what was
 * set, as on a Mac. */
static char locale_asked[7][64];
static const char *const locale_env[7] = {"", "LC_COLLATE", "LC_CTYPE", "LC_MONETARY", "LC_NUMERIC", "LC_TIME", "LC_MESSAGES"};

/* What "" means for one category: LC_ALL, then the category's own, then LANG. */
static const char *locale_from_env(int c)
{
    const char *v = getenv("LC_ALL");
    if ((!v || !*v) && c > 0)
        v = getenv(locale_env[c]);
    if (!v || !*v)
        v = getenv("LANG");
    return v && *v ? v : "C";
}

static char *mac_setlocale(int c, const char *name)
{
    int lc = category_to_linux(c);
    if (lc < 0)
        return NULL;
    if (!name) {
        if (c > 0)
            return locale_asked[c][0] ? locale_asked[c] : setlocale(lc, NULL);
        /* all six, in a Mac's order, joined by "/" when they differ */
        static char all[7 * 64];
        const char *first = mac_setlocale(1, NULL);
        int same = 1;
        for (int i = 2; i < 7; i++)
            same &= strcmp(mac_setlocale(i, NULL), first) == 0;
        if (same)
            return strcpy(all, first);
        all[0] = 0;
        for (int i = 1; i < 7; i++) {
            if (i > 1)
                strcat(all, "/");
            strncat(all, mac_setlocale(i, NULL), 63);
        }
        return all;
    }
    char *r = setlocale(lc, name);
    if (r) {
        for (int i = 1; i < 7; i++)
            if (c == 0 || i == c)
                locale_asked[i][0] = 0;
        return c == 0 ? mac_setlocale(0, NULL) : r;
    }
    if (c == 0 && !*name) {
        /* each category from the environment, standing in where needed */
        for (int i = 1; i < 7; i++)
            if (!mac_setlocale(i, ""))
                return NULL;
        return mac_setlocale(0, NULL);
    }
    const char *want = *name ? name : locale_from_env(c);
    const char *host = ferry_host_locale(want);
    if (!host || !setlocale(lc, host))
        return NULL;
    for (int i = 1; i < 7; i++)
        if (c == 0 || i == c)
            snprintf(locale_asked[i], sizeof locale_asked[i], "%s", want);
    return mac_setlocale(c, NULL);
}

/* Mac paths are at most 1024 bytes, and callers size their buffers to that. */
static char *mac_realpath(const char *path, char *out)
{
    APPS(path);
    char *full = realpath(path, NULL);
    CASE_AGAIN(full, NULL, AT_FDCWD, path, 0, realpath(path_, NULL));
    if (!full || !out)
        return full;
    if (strlen(full) >= 1024) {
        free(full);
        errno = ENAMETOOLONG;
        return NULL;
    }
    strcpy(out, full);
    free(full);
    return out;
}

/* ---- getopt ---------------------------------------------------------------------------
 * BSD getopt stops at the first non-option; this C library's moves options
 * forward unless the option string starts with '+'. Mac programs also reset
 * scanning through a variable called optreset. */

static int mac_optreset;

static const char *bsd_optstring(const char *opts)
{
    static const char *last_in;
    static char *last_out;
    if (opts == last_in && last_out)
        return last_out;
    char *s = malloc(strlen(opts) + 2);
    if (!s)
        return opts;
    s[0] = '+';
    strcpy(s + 1, opts[0] == '+' ? opts + 1 : opts);
    free(last_out);
    last_in = opts;
    last_out = s;
    return s;
}

static void check_reset(void)
{
    if (mac_optreset) {
        mac_optreset = 0;
        optind = 0;
    }
}

static int mac_getopt(int argc, char *const argv[], const char *opts)
{
    check_reset();
    return getopt(argc, argv, bsd_optstring(opts));
}

static int mac_getopt_long(int argc, char *const argv[], const char *opts, const struct option *lo, int *idx)
{
    check_reset();
    return getopt_long(argc, argv, bsd_optstring(opts), lo, idx);
}

static int mac_getopt_long_only(int argc, char *const argv[], const char *opts, const struct option *lo, int *idx)
{
    check_reset();
    return getopt_long_only(argc, argv, bsd_optstring(opts), lo, idx);
}

/* ---- libkern's atomics (OSAtomic.h), on the compiler's atomic builtins.
 * (Its spin locks and os_unfair_lock are in pthread.c, with the other locks.) */
static void mac_OSMemoryBarrier(void) { __atomic_thread_fence(__ATOMIC_SEQ_CST); }
static int32_t mac_OSAtomicAdd32(int32_t v, volatile int32_t *p) { return __atomic_add_fetch(p, v, __ATOMIC_SEQ_CST); }
static int64_t mac_OSAtomicAdd64(int64_t v, volatile int64_t *p) { return __atomic_add_fetch(p, v, __ATOMIC_SEQ_CST); }
static int32_t mac_OSAtomicIncrement32(volatile int32_t *p) { return __atomic_add_fetch(p, 1, __ATOMIC_SEQ_CST); }
static int32_t mac_OSAtomicDecrement32(volatile int32_t *p) { return __atomic_sub_fetch(p, 1, __ATOMIC_SEQ_CST); }
static int64_t mac_OSAtomicIncrement64(volatile int64_t *p) { return __atomic_add_fetch(p, 1, __ATOMIC_SEQ_CST); }
static int64_t mac_OSAtomicDecrement64(volatile int64_t *p) { return __atomic_sub_fetch(p, 1, __ATOMIC_SEQ_CST); }
static int32_t mac_OSAtomicOr32(uint32_t v, volatile uint32_t *p) { return (int32_t)__atomic_or_fetch(p, v, __ATOMIC_SEQ_CST); }
static int32_t mac_OSAtomicAnd32(uint32_t v, volatile uint32_t *p) { return (int32_t)__atomic_and_fetch(p, v, __ATOMIC_SEQ_CST); }
static int32_t mac_OSAtomicOr32Orig(uint32_t v, volatile uint32_t *p) { return (int32_t)__atomic_fetch_or(p, v, __ATOMIC_SEQ_CST); }
static int32_t mac_OSAtomicAnd32Orig(uint32_t v, volatile uint32_t *p) { return (int32_t)__atomic_fetch_and(p, v, __ATOMIC_SEQ_CST); }
static bool mac_OSAtomicCompareAndSwap32(int32_t o, int32_t n, volatile int32_t *p)
{
    return __atomic_compare_exchange_n(p, &o, n, false, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
}
static bool mac_OSAtomicCompareAndSwap64(int64_t o, int64_t n, volatile int64_t *p)
{
    return __atomic_compare_exchange_n(p, &o, n, false, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
}
static bool mac_OSAtomicCompareAndSwapPtr(void *o, void *n, void *volatile *p)
{
    return __atomic_compare_exchange_n(p, &o, n, false, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
}
static bool mac_OSAtomicTestAndSet(uint32_t n, volatile void *addr)
{
    volatile uint8_t *b = (volatile uint8_t *)addr + (n >> 3);
    uint8_t mask = (uint8_t)(0x80 >> (n & 7));
    return (__atomic_fetch_or(b, mask, __ATOMIC_SEQ_CST) & mask) != 0;
}
static bool mac_OSAtomicTestAndClear(uint32_t n, volatile void *addr)
{
    volatile uint8_t *b = (volatile uint8_t *)addr + (n >> 3);
    uint8_t mask = (uint8_t)(0x80 >> (n & 7));
    return (__atomic_fetch_and(b, (uint8_t)~mask, __ATOMIC_SEQ_CST) & mask) != 0;
}

/* ---- System V shared memory and semaphores (freemac 1.232) ---------------------------
 * shmget, shmat, shmdt, semget, semop and ftok take the same arguments on
 * both systems and pass through. A segment's or set's description has a
 * Mac's layout, and semctl's commands a Mac's numbers, so those two are
 * translated. */
struct mac_ipc_perm {
    uint32_t uid, gid, cuid, cgid;
    uint16_t mode, seq;
    int32_t key;
};
#pragma pack(push, 4)
struct mac_shmid_ds {
    struct mac_ipc_perm perm;
    uint64_t segsz;
    int32_t lpid, cpid;
    uint16_t nattch;
    int64_t atime, dtime, ctime;
    void *internal;
};
struct mac_semid_ds {
    struct mac_ipc_perm perm;
    int32_t base;
    uint16_t nsems;
    int64_t otime;
    int32_t pad1;
    int64_t ctime;
    int32_t pad2, pad3[4];
};
#pragma pack(pop)
_Static_assert(sizeof(struct mac_ipc_perm) == 24, "Mac struct ipc_perm is 24 bytes");
_Static_assert(sizeof(struct mac_shmid_ds) == 76, "Mac struct shmid_ds is 76 bytes");

static void perm_to_mac(const struct ipc_perm *l, struct mac_ipc_perm *m)
{
    m->uid = l->uid;
    m->gid = l->gid;
    m->cuid = l->cuid;
    m->cgid = l->cgid;
    m->mode = (uint16_t)(l->mode & 07777);
    m->seq = (uint16_t)l->__seq;
    m->key = l->__key;
}

static int mac_shmctl(int id, int cmd, struct mac_shmid_ds *buf)
{
    struct shmid_ds l;
    memset(&l, 0, sizeof l);
    switch (cmd) {
    case 0: /* IPC_RMID */
        return shmctl(id, IPC_RMID, NULL);
    case 1: /* IPC_SET */
        if (!buf || shmctl(id, IPC_STAT, &l))
            return buf ? -1 : (errno = EFAULT, -1);
        l.shm_perm.uid = buf->perm.uid;
        l.shm_perm.gid = buf->perm.gid;
        l.shm_perm.mode = buf->perm.mode & 0777;
        return shmctl(id, IPC_SET, &l);
    case 2: /* IPC_STAT */
        if (!buf)
            return errno = EFAULT, -1;
        if (shmctl(id, IPC_STAT, &l))
            return -1;
        memset(buf, 0, sizeof *buf);
        perm_to_mac(&l.shm_perm, &buf->perm);
        buf->segsz = l.shm_segsz;
        buf->lpid = l.shm_lpid;
        buf->cpid = l.shm_cpid;
        buf->nattch = (uint16_t)l.shm_nattch;
        buf->atime = l.shm_atime;
        buf->dtime = l.shm_dtime;
        buf->ctime = l.shm_ctime;
        return 0;
    }
    errno = EINVAL;
    return -1;
}

union linux_semun {
    int val;
    struct semid_ds *buf;
    unsigned short *array;
};

/* The fourth argument is a union semun, passed as one 8-byte word. */
static int mac_semctl(int id, int num, int cmd, ...)
{
    va_list ap;
    va_start(ap, cmd);
    union {
        int val;
        void *ptr;
    } arg;
    arg.ptr = va_arg(ap, void *);
    va_end(ap);
    union linux_semun u;
    struct semid_ds l;
    switch (cmd) {
    case 0: return semctl(id, num, IPC_RMID);
    case 1: { /* IPC_SET */
        struct mac_semid_ds *m = arg.ptr;
        memset(&l, 0, sizeof l);
        u.buf = &l;
        if (!m || semctl(id, 0, IPC_STAT, u))
            return m ? -1 : (errno = EFAULT, -1);
        l.sem_perm.uid = m->perm.uid;
        l.sem_perm.gid = m->perm.gid;
        l.sem_perm.mode = m->perm.mode & 0777;
        return semctl(id, 0, IPC_SET, u);
    }
    case 2: { /* IPC_STAT */
        struct mac_semid_ds *m = arg.ptr;
        if (!m)
            return errno = EFAULT, -1;
        memset(&l, 0, sizeof l);
        u.buf = &l;
        if (semctl(id, 0, IPC_STAT, u))
            return -1;
        memset(m, 0, sizeof *m);
        perm_to_mac(&l.sem_perm, &m->perm);
        m->nsems = (uint16_t)l.sem_nsems;
        m->otime = l.sem_otime;
        m->ctime = l.sem_ctime;
        return 0;
    }
    case 3: return semctl(id, num, GETNCNT);
    case 4: return semctl(id, num, GETPID);
    case 5: return semctl(id, num, GETVAL);
    case 7: return semctl(id, num, GETZCNT);
    case 6: /* GETALL */
        u.array = arg.ptr;
        return semctl(id, num, GETALL, u);
    case 8: /* SETVAL */
        u.val = arg.val;
        return semctl(id, num, SETVAL, u);
    case 9: /* SETALL */
        u.array = arg.ptr;
        return semctl(id, num, SETALL, u);
    }
    errno = EINVAL;
    return -1;
}


/* ptrace, from the BSD ptrace(2) manual page: Mac apps that guard secrets
 * (KeePassXC) ask PT_DENY_ATTACH (31) at start, so that no debugger may
 * attach later; Linux's own rules on who may trace whom stand for that, so
 * it succeeds and changes nothing. Tracing another program isn't here. */
static int mac_ptrace(int request, int pid, void *addr, int data)
{
    (void)pid; (void)addr; (void)data;
    if (request == 31)
        return 0;
    errno = ENOTSUP;
    return -1;
}

/* Whether this process is a child forked from a process that had other
 * threads (freemac 1.380). Such a child has only the thread that forked;
 * exit handlers that wait for one of the others, as GLib's does for its
 * D-Bus thread, wait for ever (tlv.c's mac_exit). */
static int forked_from_threads;
int ferry_forked_from_threads(void) { return forked_from_threads; }

static int thread_count(void)
{
    DIR *d = opendir("/proc/self/task");
    int n = 0;
    if (!d)
        return 1;
    for (struct dirent *e; (e = readdir(d));)
        if (e->d_name[0] != '.')
            n++;
    closedir(d);
    return n;
}

/* vfork as fork: a vfork child may only exec or _exit, and fork serves that too
 * without the parent's stack being shared through a call of Ferry's. */
static pid_t mac_fork(void)
{
    int threads = thread_count();
    pid_t pid = fork();
    if (pid == 0) {
        memset(mac_children, 0, sizeof mac_children);
        forked_from_threads = threads > 1;
    } else {
        ferry_note_child(pid);
    }
    return pid;
}
static pid_t mac_vfork(void) { return mac_fork(); }

const struct ferry_symbol ferry_posix_symbols[] = {
    {"vfork", mac_vfork},
    {"fork", mac_fork},
    {"ptrace", mac_ptrace},
    {"OSMemoryBarrier", mac_OSMemoryBarrier},
    {"OSAtomicAdd32", mac_OSAtomicAdd32},
    {"OSAtomicAdd32Barrier", mac_OSAtomicAdd32},
    {"OSAtomicAdd64", mac_OSAtomicAdd64},
    {"OSAtomicAdd64Barrier", mac_OSAtomicAdd64},
    {"OSAtomicIncrement32", mac_OSAtomicIncrement32},
    {"OSAtomicIncrement32Barrier", mac_OSAtomicIncrement32},
    {"OSAtomicDecrement32", mac_OSAtomicDecrement32},
    {"OSAtomicDecrement32Barrier", mac_OSAtomicDecrement32},
    {"OSAtomicIncrement64", mac_OSAtomicIncrement64},
    {"OSAtomicIncrement64Barrier", mac_OSAtomicIncrement64},
    {"OSAtomicDecrement64", mac_OSAtomicDecrement64},
    {"OSAtomicDecrement64Barrier", mac_OSAtomicDecrement64},
    {"OSAtomicOr32", mac_OSAtomicOr32},
    {"OSAtomicOr32Barrier", mac_OSAtomicOr32},
    {"OSAtomicAnd32", mac_OSAtomicAnd32},
    {"OSAtomicAnd32Barrier", mac_OSAtomicAnd32},
    {"OSAtomicOr32Orig", mac_OSAtomicOr32Orig},
    {"OSAtomicOr32OrigBarrier", mac_OSAtomicOr32Orig},
    {"OSAtomicAnd32Orig", mac_OSAtomicAnd32Orig},
    {"OSAtomicAnd32OrigBarrier", mac_OSAtomicAnd32Orig},
    {"OSAtomicCompareAndSwap32", mac_OSAtomicCompareAndSwap32},
    {"OSAtomicCompareAndSwap32Barrier", mac_OSAtomicCompareAndSwap32},
    {"OSAtomicCompareAndSwap64", mac_OSAtomicCompareAndSwap64},
    {"OSAtomicCompareAndSwap64Barrier", mac_OSAtomicCompareAndSwap64},
    {"OSAtomicCompareAndSwapPtr", mac_OSAtomicCompareAndSwapPtr},
    {"OSAtomicCompareAndSwapPtrBarrier", mac_OSAtomicCompareAndSwapPtr},
    {"OSAtomicTestAndSet", mac_OSAtomicTestAndSet},
    {"OSAtomicTestAndSetBarrier", mac_OSAtomicTestAndSet},
    {"OSAtomicTestAndClear", mac_OSAtomicTestAndClear},
    {"OSAtomicTestAndClearBarrier", mac_OSAtomicTestAndClear},
    {"OSAtomicCompareAndSwapInt", mac_OSAtomicCompareAndSwap32},
    {"OSAtomicCompareAndSwapIntBarrier", mac_OSAtomicCompareAndSwap32},
    {"OSAtomicCompareAndSwapLong", mac_OSAtomicCompareAndSwap64},
    {"OSAtomicCompareAndSwapLongBarrier", mac_OSAtomicCompareAndSwap64},
    {"open", mac_open},
    {"mkdir", mac_mkdir},
    {"rmdir", mac_rmdir},
    {"unlink", mac_unlink},
    {"chdir", mac_chdir},
    {"rename", mac_rename},
    {"remove", mac_remove},
    {"shm_open", mac_shm_open},
    {"qsort_r", mac_qsort_r},
    {"mergesort", mac_mergesort},
    {"heapsort", mac_heapsort},
    {"fls", mac_fls},
    {"flsl", mac_flsl},
    {"flsll", mac_flsl},
    {"malloc_printf", mac_malloc_printf},
    {"shm_unlink", shm_unlink},
    {"openat", mac_openat},
    {"renamex_np", mac_renamex_np},
    {"renameat", mac_renameat},
    {"utimes", mac_utimes},
    {"futimes", mac_futimes},
    {"chflags", mac_chflags},
    {"lchflags", mac_lchflags},
    {"fchflags", mac_fchflags},
    {"lutimes", mac_lutimes},
    {"renameatx_np", mac_renameatx_np},
    {"creat", mac_creat},
    {"chmod", mac_chmod},
    {"chown", mac_chown},
    {"lchown", mac_lchown},
    {"truncate", mac_truncate},
    {"fchown", mac_fchown},
    {"access", mac_access},
    {"unlinkat", mac_unlinkat},
    {"faccessat", mac_faccessat},
    {"fchmodat", mac_fchmodat},
    {"chroot", mac_chroot},
    {"setgroups", mac_setgroups},
    {"sendfile", mac_sendfile},
    {"mkdirat", mac_mkdirat},
    {"fcntl", mac_fcntl},
    {"stat$INODE64", mac_stat64},
    {"lstat$INODE64", mac_lstat64},
    {"fstat$INODE64", mac_fstat64},
    {"fstatat$INODE64", mac_fstatat64},
    {"stat64", mac_stat64},
    {"stat", mac_stat_plain},
    {"lstat", mac_lstat_plain},
    {"fstat", mac_fstat_plain},
    {"opendir", mac_opendir},
    {"fdopendir", mac_fdopendir},
    {"readdir", mac_readdir_old},
    {"rewinddir", mac_rewinddir},
    {"telldir", mac_telldir},
    {"seekdir", mac_seekdir},
    {"lstat64", mac_lstat64},
    {"fstat64", mac_fstat64},
    {"opendir$INODE64", mac_opendir},
    {"fdopendir$INODE64", mac_fdopendir},
    {"readdir$INODE64", mac_readdir},
    {"readdir_r$INODE64", mac_readdir_r},
    {"rewinddir$INODE64", mac_rewinddir},
    {"telldir$INODE64", mac_telldir},
    {"seekdir$INODE64", mac_seekdir},
    {"closedir", mac_closedir},
    {"scandir$INODE64", mac_scandir},
    {"alphasort$INODE64", mac_alphasort},
    {"dirfd", mac_dirfd},
    {"mmap", mac_mmap},
    {"clock_gettime", mac_clock_gettime},
    {"clock_getres", mac_clock_getres},
    {"clock_gettime_nsec_np", mac_clock_gettime_nsec_np},
    {"sigemptyset", mac_sigemptyset},
    {"sigfillset", mac_sigfillset},
    {"sigaddset", mac_sigaddset},
    {"sigdelset", mac_sigdelset},
    {"sigismember", mac_sigismember},
    {"sigprocmask", mac_sigprocmask},
    {"pthread_sigmask", mac_pthread_sigmask},
    {"pthread_kill", mac_pthread_kill},
    {"sigaction", mac_sigaction},
    {"sigaltstack", mac_sigaltstack},
    {"setitimer", mac_setitimer},
    {"getitimer", mac_getitimer},
    {"signal", mac_signal},
    {"kill", mac_kill},
    {"killpg", mac_killpg},
    {"raise", mac_raise},
    {"strsignal", mac_strsignal},
    {"waitpid", mac_waitpid},
    {"wait", mac_wait},
    {"wait3", mac_wait3},
    {"wait4", mac_wait4},
    {"shmctl", mac_shmctl},
    {"semctl", mac_semctl},
    {"waitid", mac_waitid},
    {"sysconf", mac_sysconf},
    {"uname", mac_uname},
    {"getpwuid", mac_getpwuid},
    {"user_from_uid", mac_user_from_uid},
    {"group_from_gid", mac_group_from_gid},
    {"getpwnam", mac_getpwnam},
    {"getpwent", mac_getpwent},
    {"setpwent", mac_setpwent},
    {"endpwent", mac_endpwent},
    {"acl_get_file", mac_acl_get_file},
    {"acl_set_file", mac_acl_set_file},
    {"acl_free", mac_acl_free},
    {"sync", mac_sync},
    {"ioctl", mac_ioctl},
    {"tzname", tzname},
    {"timezone", &timezone},
    {"daylight", &daylight},
    {"getrlimit", mac_getrlimit},
    {"setrlimit", mac_setrlimit},
    {"getrusage", mac_getrusage},
    {"setlocale", mac_setlocale},
    {"realpath", mac_realpath},
    {"getopt", mac_getopt},
    {"getopt_long", mac_getopt_long},
    {"getopt_long_only", mac_getopt_long_only},
    {"optreset", &mac_optreset},
    {NULL, NULL},
};
