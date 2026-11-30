/* SPDX-License-Identifier: GPL-3.0-or-later
 * ditto, the Mac's copying tool, for Mac programs that start it
 * (freemac 1.289). This system has no /usr/bin/ditto, so when a Mac
 * program starts that path, Ferry runs this instead (ferry --ditto ARGS).
 * Written from the ditto(1) man page; our own code.
 *
 *   ditto -x -k ARCHIVE DEST     unpack a zip archive ("-" reads it from
 *                                standard input), as Sparkle unpacks an
 *                                app's update
 *   ditto SRC... DEST            copy files and folders, keeping links and
 *                                modes (a folder's contents go into DEST)
 *
 * A zip a Mac made keeps each file's Unix mode and its symbolic links,
 * which an app's frameworks are full of; both are kept here. Resource
 * forks and extended attributes (the __MACOSX folder a Mac adds) are left
 * out, as this system's files have no place for them. Making an archive
 * (-c) and cpio archives aren't done yet. Entries that would land outside
 * DEST are refused, and links are made last, so no file is written
 * through a link the archive made. Inflating uses this system's zlib. */
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

int ferry_ditto(int argc, char **argv);

/* ---- zlib, loaded when needed ---- */
typedef struct {
    const uint8_t *next_in;
    unsigned avail_in;
    unsigned long total_in;
    uint8_t *next_out;
    unsigned avail_out;
    unsigned long total_out;
    const char *msg;
    void *state, *zalloc, *zfree, *opaque;
    int data_type;
    unsigned long adler, reserved;
} zstream;

static void *z(const char *name)
{
    static void *h;
    if (!h)
        h = dlopen("libz.so.1", RTLD_NOW | RTLD_LOCAL);
    return h ? dlsym(h, name) : NULL;
}

static uint32_t crc(uint32_t c, const uint8_t *p, size_t n)
{
    static unsigned long (*f)(unsigned long, const uint8_t *, unsigned);
    if (!f)
        f = (unsigned long (*)(unsigned long, const uint8_t *, unsigned))z("crc32");
    if (!f)
        return 0;
    while (n) {
        unsigned k = n > (1u << 30) ? (1u << 30) : (unsigned)n;
        c = (uint32_t)f(c, p, k);
        p += k;
        n -= k;
    }
    return c;
}

static uint16_t u16(const uint8_t *p) { return (uint16_t)(p[0] | p[1] << 8); }
static uint32_t u32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
static uint64_t u64(const uint8_t *p) { return u32(p) | (uint64_t)u32(p + 4) << 32; }

static int write_all(int fd, const uint8_t *p, size_t n)
{
    while (n) {
        ssize_t w = write(fd, p, n);
        if (w < 0 && errno == EINTR)
            continue;
        if (w <= 0)
            return -1;
        p += w;
        n -= (size_t)w;
    }
    return 0;
}

/* A name inside DEST: relative, with no ".." part. */
static int safe_name(const char *name)
{
    if (!*name || name[0] == '/')
        return 0;
    const char *p = name;
    while (*p) {
        const char *e = strchr(p, '/');
        size_t len = e ? (size_t)(e - p) : strlen(p);
        if (len == 2 && p[0] == '.' && p[1] == '.')
            return 0;
        if (!e)
            break;
        p = e + 1;
    }
    return 1;
}

static int make_dirs(const char *path, mode_t mode)
{
    char buf[PATH_MAX];
    snprintf(buf, sizeof buf, "%s", path);
    for (char *p = buf + 1; *p; p++)
        if (*p == '/') {
            *p = 0;
            if (mkdir(buf, 0755) < 0 && errno != EEXIST)
                return -1;
            *p = '/';
        }
    if (mkdir(buf, mode) < 0 && errno != EEXIST)
        return -1;
    return 0;
}

static time_t dos_time(uint16_t t, uint16_t d)
{
    struct tm tm;
    memset(&tm, 0, sizeof tm);
    tm.tm_year = ((d >> 9) & 0x7f) + 80;
    tm.tm_mon = ((d >> 5) & 0x0f) - 1;
    tm.tm_mday = d & 0x1f;
    tm.tm_hour = (t >> 11) & 0x1f;
    tm.tm_min = (t >> 5) & 0x3f;
    tm.tm_sec = (t & 0x1f) * 2;
    tm.tm_isdst = -1;
    return mktime(&tm);
}

struct later {
    char *path, *target;   /* a link (target) or a folder's mode */
    mode_t mode;
    time_t when;
};

static int extract_entry(const uint8_t *data, size_t dlen, const char *path, uint16_t method, uint32_t want_crc,
                         uint64_t usize, mode_t mode)
{
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd < 0)
        return -1;
    uint32_t c = 0;
    int ok = 0;
    if (method == 0) {
        ok = dlen == usize && write_all(fd, data, dlen) == 0;
        c = crc(0, data, dlen);
    } else if (method == 8) {
        int (*init)(zstream *, int, const char *, int) = (int (*)(zstream *, int, const char *, int))z("inflateInit2_");
        int (*step)(zstream *, int) = (int (*)(zstream *, int))z("inflate");
        int (*end)(zstream *) = (int (*)(zstream *))z("inflateEnd");
        const char *(*ver)(void) = (const char *(*)(void))z("zlibVersion");
        zstream s;
        memset(&s, 0, sizeof s);
        if (!init || !step || !end || !ver || init(&s, -15, ver(), (int)sizeof s) != 0) {
            fprintf(stderr, "ditto: this system's zlib wasn't found\n");
            close(fd);
            return -1;
        }
        static uint8_t out[1 << 18];
        const uint8_t *in = data;
        size_t left = dlen;
        uint64_t total = 0;
        int r = 0;
        do {
            if (!s.avail_in && left) {
                unsigned k = left > (1u << 30) ? (1u << 30) : (unsigned)left;
                s.next_in = in;
                s.avail_in = k;
                in += k;
                left -= k;
            }
            s.next_out = out;
            s.avail_out = sizeof out;
            r = step(&s, 0);
            size_t got = sizeof out - s.avail_out;
            if (got) {
                c = crc(c, out, got);
                total += got;
                if (write_all(fd, out, got) < 0)
                    r = -99;
            }
        } while (r == 0 && (s.avail_in || left || !s.avail_out));
        end(&s);
        ok = r == 1 && total == usize;
    } else {
        fprintf(stderr, "ditto: %s is packed in a way this ditto can't unpack (method %u)\n", path, method);
    }
    if (close(fd) < 0)
        ok = 0;
    if (ok && c != want_crc) {
        fprintf(stderr, "ditto: %s doesn't match its checksum\n", path);
        ok = 0;
    }
    if (ok)
        chmod(path, mode & 07777);
    return ok ? 0 : -1;
}

static int unzip(const char *archive, const char *dest)
{
    char tmp[64] = "";
    int fd;
    if (!strcmp(archive, "-")) {
        /* a zip is read from its end, so standard input is kept first */
        snprintf(tmp, sizeof tmp, "/tmp/ferry-ditto-XXXXXX");
        fd = mkstemp(tmp);
        if (fd < 0)
            return 1;
        unlink(tmp);
        static uint8_t buf[1 << 16];
        ssize_t n;
        while ((n = read(0, buf, sizeof buf)) != 0) {
            if (n < 0 && errno == EINTR)
                continue;
            if (n < 0 || write_all(fd, buf, (size_t)n) < 0) {
                close(fd);
                return 1;
            }
        }
    } else {
        fd = open(archive, O_RDONLY | O_CLOEXEC);
        if (fd < 0) {
            fprintf(stderr, "ditto: %s: %s\n", archive, strerror(errno));
            return 1;
        }
    }
    struct stat st;
    if (fstat(fd, &st) < 0 || st.st_size < 22) {
        fprintf(stderr, "ditto: %s isn't a zip archive\n", archive);
        close(fd);
        return 1;
    }
    size_t size = (size_t)st.st_size;
    const uint8_t *m = mmap(NULL, size, PROT_READ, MAP_PRIVATE, fd, 0);
    close(fd);
    if (m == MAP_FAILED)
        return 1;

    /* the end of the central directory, and Zip64's when it has one */
    size_t eocd = 0;
    int found = 0;
    for (size_t i = size - 22 + 1; i-- > 0 && size - i <= 22 + 65535;)
        if (u32(m + i) == 0x06054b50) {
            eocd = i;
            found = 1;
            break;
        }
    if (!found) {
        fprintf(stderr, "ditto: %s isn't a zip archive\n", archive);
        munmap((void *)m, size);
        return 1;
    }
    uint64_t count = u16(m + eocd + 10), cdsize = u32(m + eocd + 12), cdoff = u32(m + eocd + 16);
    if (eocd >= 20 && u32(m + eocd - 20) == 0x07064b50) {
        uint64_t z64 = u64(m + eocd - 20 + 8);
        if (z64 + 56 <= size && u32(m + z64) == 0x06064b50) {
            count = u64(m + z64 + 32);
            cdsize = u64(m + z64 + 40);
            cdoff = u64(m + z64 + 48);
        }
    }
    if (cdoff > size || cdsize > size - cdoff) {
        fprintf(stderr, "ditto: %s is damaged\n", archive);
        munmap((void *)m, size);
        return 1;
    }
    if (make_dirs(dest, 0755) < 0) {
        fprintf(stderr, "ditto: %s: %s\n", dest, strerror(errno));
        munmap((void *)m, size);
        return 1;
    }

    struct later *later = calloc(count + 1, sizeof *later);
    size_t nlater = 0;
    int failed = 0;
    const uint8_t *p = m + cdoff, *cend = m + cdoff + cdsize;
    for (uint64_t e = 0; e < count && !failed; e++) {
        if (p + 46 > cend || u32(p) != 0x02014b50) {
            fprintf(stderr, "ditto: %s is damaged\n", archive);
            failed = 1;
            break;
        }
        uint16_t made = u16(p + 4), flags = u16(p + 8), method = u16(p + 10), mt = u16(p + 12), md = u16(p + 14);
        uint32_t want = u32(p + 16);
        uint64_t csize = u32(p + 20), usize = u32(p + 24), off = u32(p + 42);
        uint16_t nlen = u16(p + 28), xlen = u16(p + 30), clen = u16(p + 32);
        uint32_t ext = u32(p + 38);
        const uint8_t *name = p + 46, *x = name + nlen;
        if (x + xlen + clen > cend) {
            failed = 1;
            break;
        }
        for (const uint8_t *q = x; q + 4 <= x + xlen;) {
            uint16_t id = u16(q), len = u16(q + 2);
            const uint8_t *v = q + 4;
            if (id == 0x0001) {
                if (usize == 0xffffffffu && v + 8 <= q + 4 + len)
                    usize = u64(v), v += 8;
                if (csize == 0xffffffffu && v + 8 <= q + 4 + len)
                    csize = u64(v), v += 8;
                if (off == 0xffffffffu && v + 8 <= q + 4 + len)
                    off = u64(v);
            }
            q += 4 + len;
        }
        p = x + xlen + clen;
        char rel[PATH_MAX];
        if (nlen >= sizeof rel) {
            failed = 1;
            break;
        }
        memcpy(rel, name, nlen);
        rel[nlen] = 0;
        if (!strncmp(rel, "__MACOSX/", 9) || !strcmp(rel, "__MACOSX"))
            continue;   /* resource forks and extended attributes */
        if (!safe_name(rel)) {
            fprintf(stderr, "ditto: %s would land outside %s; left out\n", rel, dest);
            continue;
        }
        if (flags & 1) {
            fprintf(stderr, "ditto: %s is encrypted\n", rel);
            failed = 1;
            break;
        }
        int dir = nlen && rel[nlen - 1] == '/';
        mode_t mode = (made >> 8) == 3 && (ext >> 16) ? (mode_t)(ext >> 16)
                                                       : dir ? (S_IFDIR | 0755) : (S_IFREG | 0644);
        if (S_ISDIR(mode))
            dir = 1;
        while (nlen && rel[nlen - 1] == '/')
            rel[--nlen] = 0;
        char path[PATH_MAX];
        snprintf(path, sizeof path, "%s/%s", dest, rel);
        time_t when = dos_time(mt, md);
        if (dir) {
            if (make_dirs(path, 0755) < 0)
                failed = 1;
            later[nlater++] = (struct later){strdup(path), NULL, mode & 07777, when};
            continue;
        }
        if (off + 30 > size || u32(m + off) != 0x04034b50) {
            fprintf(stderr, "ditto: %s is damaged\n", archive);
            failed = 1;
            break;
        }
        uint64_t start = off + 30 + u16(m + off + 26) + u16(m + off + 28);
        if (start > size || csize > size - start) {
            failed = 1;
            break;
        }
        char *slash = strrchr(path, '/');
        *slash = 0;
        make_dirs(path, 0755);
        *slash = '/';
        if (S_ISLNK(mode)) {
            /* the link's target is its content, stored as it is */
            char target[PATH_MAX];
            if (method != 0 || csize >= sizeof target) {
                char t2[PATH_MAX];
                snprintf(t2, sizeof t2, "%s.ferry-link", path);
                if (extract_entry(m + start, csize, t2, method, want, usize, 0600) < 0) {
                    failed = 1;
                    break;
                }
                int tf = open(t2, O_RDONLY | O_CLOEXEC);
                ssize_t n = tf >= 0 ? read(tf, target, sizeof target - 1) : -1;
                if (tf >= 0)
                    close(tf);
                unlink(t2);
                if (n < 0) {
                    failed = 1;
                    break;
                }
                target[n] = 0;
            } else {
                memcpy(target, m + start, csize);
                target[csize] = 0;
            }
            later[nlater++] = (struct later){strdup(path), strdup(target), 0, when};
            continue;
        }
        unlink(path);
        if (extract_entry(m + start, csize, path, method, want, usize, mode) < 0) {
            fprintf(stderr, "ditto: %s couldn't be unpacked\n", rel);
            failed = 1;
            break;
        }
        struct timeval tv[2] = {{when, 0}, {when, 0}};
        utimes(path, tv);
    }
    /* links, then the folders' own modes and times, deepest first */
    for (size_t i = 0; i < nlater; i++)
        if (later[i].target) {
            unlink(later[i].path);
            if (symlink(later[i].target, later[i].path) < 0) {
                fprintf(stderr, "ditto: %s: %s\n", later[i].path, strerror(errno));
                failed = 1;
            }
        }
    for (size_t i = nlater; i-- > 0;)
        if (!later[i].target) {
            struct timeval tv[2] = {{later[i].when, 0}, {later[i].when, 0}};
            chmod(later[i].path, later[i].mode);
            utimes(later[i].path, tv);
        }
    for (size_t i = 0; i < nlater; i++) {
        free(later[i].path);
        free(later[i].target);
    }
    free(later);
    munmap((void *)m, size);
    return failed;
}

/* ditto SRC... DEST with this system's cp, which keeps links, modes and
 * times (-a); a folder's contents are merged into DEST, as ditto does. */
static int copy(int n, char **src, const char *dest)
{
    struct stat st;
    int many = n > 1;
    for (int i = 0; i < n; i++) {
        if (lstat(src[i], &st) < 0) {
            fprintf(stderr, "ditto: %s: %s\n", src[i], strerror(errno));
            return 1;
        }
        char from[PATH_MAX], to[PATH_MAX];
        if (S_ISDIR(st.st_mode)) {
            if (make_dirs(dest, 0755) < 0) {
                fprintf(stderr, "ditto: %s: %s\n", dest, strerror(errno));
                return 1;
            }
            snprintf(from, sizeof from, "%s/.", src[i]);
            snprintf(to, sizeof to, "%s", dest);
        } else {
            struct stat ds;
            snprintf(from, sizeof from, "%s", src[i]);
            if (many || (stat(dest, &ds) == 0 && S_ISDIR(ds.st_mode))) {
                make_dirs(dest, 0755);
                const char *b = strrchr(src[i], '/');
                snprintf(to, sizeof to, "%s/%s", dest, b ? b + 1 : src[i]);
            } else {
                snprintf(to, sizeof to, "%s", dest);
                char parent[PATH_MAX];
                snprintf(parent, sizeof parent, "%s", dest);
                char *s = strrchr(parent, '/');
                if (s && s != parent) {
                    *s = 0;
                    make_dirs(parent, 0755);
                }
            }
        }
        pid_t pid = fork();
        if (pid == 0) {
            execlp("cp", "cp", "-a", "--", from, to, (char *)NULL);
            _exit(127);
        }
        int status = 0;
        while (pid > 0 && waitpid(pid, &status, 0) < 0 && errno == EINTR)
            ;
        if (pid < 0 || !WIFEXITED(status) || WEXITSTATUS(status))
            return 1;
    }
    return 0;
}

int ferry_ditto(int argc, char **argv)
{
    int extract = 0, create = 0, pkzip = 0;
    char *paths[256];
    int n = 0;
    for (int i = 0; i < argc; i++) {
        const char *a = argv[i];
        if (!strcmp(a, "--zlibCompressionLevel") || !strcmp(a, "--arch") || !strcmp(a, "--bom") ||
            !strcmp(a, "--password")) {
            i++;
        } else if (!strcmp(a, "-x")) {
            extract = 1;
        } else if (!strcmp(a, "-c")) {
            create = 1;
        } else if (!strcmp(a, "-k") || !strcmp(a, "--keepParent") || !strcmp(a, "--sequesterRsrc")) {
            pkzip |= a[1] == 'k';
        } else if (a[0] == '-' && a[1]) {
            /* the rest only say how Mac metadata is kept (-V, --norsrc,
             * --noqtn, --noacl, --nocache, --hfsCompression...) */
        } else if (n < 256) {
            paths[n++] = argv[i];
        }
    }
    if (n < 2) {
        fprintf(stderr, "usage: ditto [-x -k] SOURCE... DESTINATION\n");
        return 1;
    }
    if (create) {
        fprintf(stderr, "ditto: making archives (-c) isn't done by Ferry's ditto yet\n");
        return 1;
    }
    if (extract) {
        if (!pkzip) {
            fprintf(stderr, "ditto: cpio archives aren't unpacked by Ferry's ditto yet; -k unpacks a zip\n");
            return 1;
        }
        for (int i = 0; i < n - 1; i++)
            if (unzip(paths[i], paths[n - 1]))
                return 1;
        return 0;
    }
    return copy(n - 1, paths, paths[n - 1]);
}
