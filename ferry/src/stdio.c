/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * stdio. A Mac program's FILE is a 152-byte structure whose first fields its
 * headers may read directly (the buffer pointer and counts, the flags). Ferry
 * hands the program such a structure for every stream and keeps this
 * system's own FILE in its _cookie field. Every stdio call goes through here.
 *
 * Reading: the read count stays at zero, so inline getc always falls back to
 * __srget. Writing: as on a Mac, the first character a stream is given
 * through __swbuf makes it a buffer, and inline putc and libraries that write
 * into that buffer themselves (the fmt library does, freemac 1.328,
 * UltiMaker Cura's CuraEngine) add to it. Its bytes go on to this system's
 * FILE at a newline, when it fills, before any other stdio call on the
 * stream, before printf and puts, and at exit.
 */
#define _GNU_SOURCE
#include <limits.h>
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <unistd.h>
#include <wchar.h>
#include <pthread.h>

#include "ferry.h"

struct mac_sbuf { unsigned char *base; int size; };

struct mac_FILE {
    unsigned char *p;      /* 0 */
    int r, w;              /* 8, 12 */
    short flags, file;     /* 16, 18 */
    struct mac_sbuf bf;    /* 24 */
    int lbfsize;           /* 40 */
    FILE *cookie;          /* 48: this system's FILE */
    void *close, *read, *seek, *write; /* 56..80 */
    struct mac_sbuf ub;    /* 88 */
    void *extra;           /* 104 */
    int ur;                /* 112 */
    unsigned char ubuf[3], nbuf[1];
    struct mac_sbuf lb;    /* 120 */
    int blksize;           /* 136 */
    int64_t offset;        /* 144 */
};
_Static_assert(sizeof(struct mac_FILE) == 152, "Mac FILE is 152 bytes");
_Static_assert(__builtin_offsetof(struct mac_FILE, cookie) == 48, "cookie offset");

#define MAC_SLBF 0x0001
#define MAC_SNBF 0x0002
#define MAC_SRD  0x0004
#define MAC_SWR  0x0008
#define MAC_SRW  0x0010
#define MAC_SEOF 0x0020
#define MAC_SERR 0x0040

#define MAC_BUFSIZ 4096

static struct mac_FILE mac_stdin_file, mac_stdout_file, mac_stderr_file;
static struct mac_FILE *mac_stdinp = &mac_stdin_file;
static struct mac_FILE *mac_stdoutp = &mac_stdout_file;
static struct mac_FILE *mac_stderrp = &mac_stderr_file;

static void drain_all(void);
struct mac_FILE;
static int mac_fgetc(struct mac_FILE *f);
static int mac_vfscanf(struct mac_FILE *f, const char *fmt, va_list ap);

__attribute__((constructor)) static void setup_std(void)
{
    mac_stdin_file = (struct mac_FILE){.flags = MAC_SRD, .file = 0, .cookie = stdin};
    mac_stdout_file = (struct mac_FILE){.flags = MAC_SWR, .file = 1, .cookie = stdout};
    mac_stderr_file = (struct mac_FILE){.flags = MAC_SWR | MAC_SNBF, .file = 2, .cookie = stderr};
    atexit(drain_all);
}

/* Streams that have a buffer, so their bytes can be written out at exit. */
static struct mac_FILE **buffered;
static size_t nbuffered, capbuffered;
static pthread_mutex_t buffered_lock = PTHREAD_MUTEX_INITIALIZER;

/* Writes out what the program put in the stream's buffer, and empties it.
 * A line-buffered stream (every buffered one here) keeps its write count at
 * zero, so inline putc stores into the buffer until a newline (the Mac's
 * __sputc). */
static void drain(struct mac_FILE *f)
{
    if (f->bf.base && f->p && f->p > f->bf.base && f->p <= f->bf.base + f->bf.size && f->cookie) {
        fwrite(f->bf.base, 1, (size_t)(f->p - f->bf.base), f->cookie);
    }
    if (f->bf.base)
        f->p = f->bf.base;
    f->w = 0;
}

static FILE *real(struct mac_FILE *f)
{
    if (!f) {
        fputs("ferry: the program used a missing (NULL) file\n", stderr);
        abort();
    }
    drain(f);
    /* reading stdin writes out what the program put in stdout's buffer
     * first, as a Mac's stdio does for its line-buffered streams (a prompt
     * shows before the program waits for its answer) */
    if (f == &mac_stdin_file)
        drain(&mac_stdout_file);
    f->r = 0;
    return f->cookie;
}

static void forget_buffer(struct mac_FILE *f)
{
    if (!f->bf.base)
        return;
    pthread_mutex_lock(&buffered_lock);
    for (size_t i = 0; i < nbuffered; i++)
        if (buffered[i] == f) {
            buffered[i] = buffered[--nbuffered];
            break;
        }
    pthread_mutex_unlock(&buffered_lock);
    free(f->bf.base);
    f->bf.base = NULL;
    f->bf.size = 0;
    f->p = NULL;
    f->w = 0;
    f->lbfsize = 0;
    f->flags &= ~MAC_SLBF;
}

static void drain_all(void)
{
    pthread_mutex_lock(&buffered_lock);
    for (size_t i = 0; i < nbuffered; i++)
        drain(buffered[i]);
    pthread_mutex_unlock(&buffered_lock);
}

/* For the twin libraries' calls that take a FILE (host.c): this system's
 * FILE behind the program's (freemac 1.226, Ferry 0.50.0). */
void *ferry_host_file(void *mac_file)
{
    return mac_file ? real(mac_file) : NULL;
}

static void sync_flags(struct mac_FILE *f)
{
    f->flags &= ~(MAC_SEOF | MAC_SERR);
    if (feof(f->cookie))
        f->flags |= MAC_SEOF;
    if (ferror(f->cookie))
        f->flags |= MAC_SERR;
}

static struct mac_FILE *wrap(FILE *fp)
{
    if (!fp)
        return NULL;
    struct mac_FILE *f = calloc(1, sizeof *f);
    if (!f) {
        fclose(fp);
        errno = ENOMEM;
        return NULL;
    }
    f->cookie = fp;
    f->file = fileno(fp);
    f->flags = MAC_SRW;
    return f;
}

static int is_std(struct mac_FILE *f)
{
    return f == &mac_stdin_file || f == &mac_stdout_file || f == &mac_stderr_file;
}

/* ---- opening and closing ------------------------------------------------- */

const char *ferry_case_path(int dirfd, const char *path, int creating, char *buf, size_t size);
static struct mac_FILE *mac_fopen(const char *path, const char *mode)
{
    if (ferry_is_virtual(path)) {
        /* the Mac's version file, which Ferry makes (sysversion.c) */
        int writes = mode && (strchr(mode, 'w') || strchr(mode, 'a') || strchr(mode, '+'));
        int fd = ferry_virtual_open(path, writes ? O_RDWR : O_RDONLY);
        FILE *f = fd < 0 ? NULL : fdopen(fd, "r");
        if (fd >= 0 && !f)
            close(fd);
        return wrap(f);
    }
    char font[PATH_MAX];
    const char *p = ferry_font_path(path, font, sizeof font);
    FILE *f = fopen(p, mode);
    if (!f && errno == ENOENT) {
        /* as a Mac's disk finds it, ignoring the case of letters (casefold.c) */
        char folded[PATH_MAX];
        int creating = mode && (strchr(mode, 'w') || strchr(mode, 'a'));
        const char *q = ferry_case_path(AT_FDCWD, p, creating, folded, sizeof folded);
        if (q)
            f = fopen(q, mode);
    }
    return wrap(f);
}
static struct mac_FILE *mac_fdopen(int fd, const char *mode) { return wrap(fdopen(fd, mode)); }
static struct mac_FILE *mac_tmpfile(void) { return wrap(tmpfile()); }
static struct mac_FILE *mac_popen(const char *cmd, const char *mode) { return wrap(popen(cmd, mode)); }
static struct mac_FILE *mac_fmemopen(void *buf, size_t size, const char *mode) { return wrap(fmemopen(buf, size, mode)); }
static struct mac_FILE *mac_open_memstream(char **ptr, size_t *size) { return wrap(open_memstream(ptr, size)); }

/* funopen (freemac 1.401): a stream that calls the program's own functions
 * with its cookie. This system's fopencookie does the same with other
 * argument types, so each call goes through a small record that holds the
 * program's functions. A Mac's fpos_t is a 64-bit offset. */
struct funopen_record {
    void *cookie;
    int (*read)(void *, char *, int);
    int (*write)(void *, const char *, int);
    int64_t (*seek)(void *, int64_t, int);
    int (*close)(void *);
};

static ssize_t funopen_read(void *c, char *buf, size_t size)
{
    struct funopen_record *r = c;
    int n = r->read(r->cookie, buf, size > INT_MAX ? INT_MAX : (int)size);
    return n < 0 ? -1 : n;
}

static ssize_t funopen_write(void *c, const char *buf, size_t size)
{
    struct funopen_record *r = c;
    int n = r->write(r->cookie, buf, size > INT_MAX ? INT_MAX : (int)size);
    /* this system's stdio takes 0 for an error from a cookie's write */
    return n < 0 ? 0 : n;
}

static int funopen_seek(void *c, off64_t *offset, int whence)
{
    struct funopen_record *r = c;
    if (!r->seek) {
        errno = ESPIPE;
        return -1;
    }
    int64_t at = r->seek(r->cookie, (int64_t)*offset, whence);
    if (at < 0)
        return -1;
    *offset = at;
    return 0;
}

static int funopen_close(void *c)
{
    struct funopen_record *r = c;
    int result = r->close ? r->close(r->cookie) : 0;
    free(r);
    return result;
}

static struct mac_FILE *mac_funopen(const void *cookie, int (*readfn)(void *, char *, int),
                                    int (*writefn)(void *, const char *, int),
                                    int64_t (*seekfn)(void *, int64_t, int), int (*closefn)(void *))
{
    if (!readfn && !writefn) {
        errno = EINVAL;
        return NULL;
    }
    struct funopen_record *r = malloc(sizeof *r);
    if (!r) {
        errno = ENOMEM;
        return NULL;
    }
    *r = (struct funopen_record){(void *)cookie, readfn, writefn, seekfn, closefn};
    cookie_io_functions_t io = {
        .read = readfn ? funopen_read : NULL,
        .write = writefn ? funopen_write : NULL,
        .seek = funopen_seek,
        .close = funopen_close,
    };
    FILE *fp = fopencookie(r, readfn && writefn ? "r+" : readfn ? "r" : "w", io);
    if (!fp) {
        free(r);
        return NULL;
    }
    struct mac_FILE *f = wrap(fp);
    if (f) {
        f->file = -1;
        f->flags = readfn && writefn ? MAC_SRW : readfn ? MAC_SRD : MAC_SWR;
    }
    return f;
}

static struct mac_FILE *mac_freopen(const char *path, const char *mode, struct mac_FILE *f)
{
    /* stdin, stdout and stderr are this system's own, which Ferry writes its
     * messages to as well: the new file takes over their descriptor, and if
     * it can't be opened they stay as they were (rather than closed). */
    if (path && is_std(f) && f->cookie) {
        FILE *fresh = fopen(path, mode);
        if (!fresh)
            return NULL;
        FILE *fp = real(f);
        fflush(fp);
        int rc = dup2(fileno(fresh), fileno(fp));
        fclose(fresh);
        if (rc < 0)
            return NULL;
        clearerr(fp);
        f->flags &= ~(MAC_SEOF | MAC_SERR);
        return f;
    }
    FILE *fp = freopen(path, mode, real(f));
    if (!fp)
        return NULL;
    f->cookie = fp;
    f->file = fileno(fp);
    f->flags &= ~(MAC_SEOF | MAC_SERR);
    return f;
}

static int mac_fclose(struct mac_FILE *f)
{
    int rc = fclose(real(f));
    forget_buffer(f);
    free(f->lb.base);
    f->lb.base = NULL;
    if (!is_std(f))
        free(f);
    else
        f->cookie = NULL;
    return rc;
}

static int mac_pclose(struct mac_FILE *f)
{
    int rc = pclose(real(f));
    forget_buffer(f);
    if (!is_std(f))
        free(f);
    return rc;
}

/* ---- writing --------------------------------------------------------------- */

static int mac_vfprintf(struct mac_FILE *f, const char *fmt, va_list ap)
{
    int rc = vfprintf(real(f), fmt, ap);
    sync_flags(f);
    return rc;
}

static int mac_fprintf(struct mac_FILE *f, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int rc = mac_vfprintf(f, fmt, ap);
    va_end(ap);
    return rc;
}

/* Wide output (freemac 1.263, for Audacity): written as the multibyte
 * text of the current locale, so a stream the program also writes bytes to
 * keeps working (this system's FILE would refuse wide output on a stream
 * already used for bytes). */
static int put_wide(struct mac_FILE *f, const wchar_t *w)
{
    size_t n = wcstombs(NULL, w, 0);
    if (n == (size_t)-1) {
        errno = EILSEQ;
        return -1;
    }
    char *mb = malloc(n + 1);
    if (!mb) {
        errno = ENOMEM;
        return -1;
    }
    wcstombs(mb, w, n + 1);
    int rc = fputs(mb, real(f));
    sync_flags(f);
    free(mb);
    return rc < 0 ? -1 : (int)wcslen(w);
}

static int mac_vfwprintf(struct mac_FILE *f, const wchar_t *fmt, va_list ap)
{
    size_t cap = 256;
    for (;;) {
        wchar_t *buf = malloc(cap * sizeof *buf);
        if (!buf) {
            errno = ENOMEM;
            return -1;
        }
        va_list aq;
        va_copy(aq, ap);
        int n = vswprintf(buf, cap, fmt, aq);
        va_end(aq);
        if (n >= 0) {
            int rc = put_wide(f, buf);
            free(buf);
            return rc < 0 ? -1 : n;
        }
        free(buf);
        if (cap >= (1u << 24))
            return -1;
        cap *= 4;
    }
}

static int mac_fwprintf(struct mac_FILE *f, const wchar_t *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int rc = mac_vfwprintf(f, fmt, ap);
    va_end(ap);
    return rc;
}

static int mac_wprintf(const wchar_t *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int rc = mac_vfwprintf(mac_stdoutp, fmt, ap);
    va_end(ap);
    return rc;
}

static int mac_vwprintf(const wchar_t *fmt, va_list ap) { return mac_vfwprintf(mac_stdoutp, fmt, ap); }

static int mac_fputws(const wchar_t *w, struct mac_FILE *f) { return put_wide(f, w) < 0 ? -1 : 0; }

static wint_t mac_fputwc(wchar_t c, struct mac_FILE *f)
{
    wchar_t w[2] = {c, 0};
    return put_wide(f, w) < 0 ? WEOF : (wint_t)c;
}

static int mac_fputc(int c, struct mac_FILE *f) { int rc = fputc(c, real(f)); sync_flags(f); return rc; }
static int mac_fputs(const char *s, struct mac_FILE *f) { int rc = fputs(s, real(f)); sync_flags(f); return rc; }

static size_t mac_fwrite(const void *p, size_t size, size_t n, struct mac_FILE *f)
{
    size_t rc = fwrite(p, size, n, real(f));
    sync_flags(f);
    return rc;
}

/* What inline putc calls when the stream's buffer can't take the character
 * (the Mac's __swbuf): it gives the stream a buffer the first time, as a
 * Mac's stdio does, and keeps the character in it, so a library that puts
 * one character to make the buffer and then writes into it finds one there.
 * An unbuffered stream (stderr) writes the character at once. */
static int mac_swbuf(int c, struct mac_FILE *f)
{
    if (!f) {
        fputs("ferry: the program used a missing (NULL) file\n", stderr);
        abort();
    }
    if (f->flags & MAC_SNBF)
        return mac_fputc(c, f);
    if (!f->bf.base) {
        unsigned char *b = malloc(MAC_BUFSIZ);
        if (!b)
            return mac_fputc(c, f);
        pthread_mutex_lock(&buffered_lock);
        if (nbuffered == capbuffered) {
            size_t cap = capbuffered ? capbuffered * 2 : 16;
            struct mac_FILE **n = realloc(buffered, cap * sizeof *n);
            if (!n) {
                pthread_mutex_unlock(&buffered_lock);
                free(b);
                return mac_fputc(c, f);
            }
            buffered = n;
            capbuffered = cap;
        }
        buffered[nbuffered++] = f;
        pthread_mutex_unlock(&buffered_lock);
        f->bf.base = b;
        f->bf.size = MAC_BUFSIZ;
        f->p = b;
        f->flags |= MAC_SLBF;
        f->lbfsize = -MAC_BUFSIZ;
    } else if (!f->p || f->p < f->bf.base || f->p >= f->bf.base + f->bf.size) {
        drain(f);
    }
    *f->p++ = (unsigned char)c;
    f->w = -(int)(f->p - f->bf.base); /* line-buffered: minus what it holds */
    if (c == '\n' || f->p == f->bf.base + f->bf.size) {
        drain(f);
        if (ferror(f->cookie)) {
            sync_flags(f);
            return EOF;
        }
    }
    return (unsigned char)c;
}

static int mac_fflush(struct mac_FILE *f)
{
    if (!f) {
        drain_all();
        return fflush(NULL);
    }
    return fflush(real(f));
}

/* printf and puts write to this system's stdout: the program's own stdout
 * buffer goes first, so what it wrote stays in order. */
static int mac_vprintf(const char *fmt, va_list ap) { return vfprintf(real(mac_stdoutp), fmt, ap); }
static int mac_printf(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int rc = mac_vprintf(fmt, ap);
    va_end(ap);
    return rc;
}
static int mac_puts(const char *str)
{
    FILE *out = real(mac_stdoutp);
    return fputs(str, out) < 0 || fputc('\n', out) < 0 ? EOF : 1;
}
static int mac_putchar(int c) { return mac_swbuf(c, mac_stdoutp); }
static int mac_getchar(void) { return mac_fgetc(mac_stdinp); }
static int mac_vscanf(const char *fmt, va_list ap) { return mac_vfscanf(mac_stdinp, fmt, ap); }
static int mac_scanf(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int rc = mac_vscanf(fmt, ap);
    va_end(ap);
    return rc;
}

/* ---- reading --------------------------------------------------------------- */

static int mac_fgetc(struct mac_FILE *f) { int c = fgetc(real(f)); sync_flags(f); return c; }
static int mac_srget(struct mac_FILE *f) { return mac_fgetc(f); }
static int mac_ungetc(int c, struct mac_FILE *f) { int rc = ungetc(c, real(f)); sync_flags(f); return rc; }

static char *mac_fgets(char *buf, int n, struct mac_FILE *f)
{
    char *rc = fgets(buf, n, real(f));
    sync_flags(f);
    return rc;
}

static size_t mac_fread(void *p, size_t size, size_t n, struct mac_FILE *f)
{
    size_t rc = fread(p, size, n, real(f));
    sync_flags(f);
    return rc;
}

static ssize_t mac_getdelim(char **line, size_t *cap, int delim, struct mac_FILE *f)
{
    ssize_t rc = getdelim(line, cap, delim, real(f));
    sync_flags(f);
    return rc;
}

static ssize_t mac_getline(char **line, size_t *cap, struct mac_FILE *f) { return mac_getdelim(line, cap, '\n', f); }

static int mac_vfscanf(struct mac_FILE *f, const char *fmt, va_list ap)
{
    int rc = vfscanf(real(f), fmt, ap);
    sync_flags(f);
    return rc;
}

static int mac_fscanf(struct mac_FILE *f, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int rc = mac_vfscanf(f, fmt, ap);
    va_end(ap);
    return rc;
}

/* fgetln returns a line that stays valid until the next read; keep one buffer per FILE. */
static char *mac_fgetln(struct mac_FILE *f, size_t *len)
{
    char **line = (char **)&f->lb.base;
    size_t cap = (size_t)f->lb.size;
    ssize_t n = getline(line, &cap, real(f));
    f->lb.size = (int)cap;
    sync_flags(f);
    if (n < 0)
        return NULL;
    *len = (size_t)n;
    return *line;
}

/* ---- position and state ----------------------------------------------------- */

static int mac_fseek(struct mac_FILE *f, long off, int whence) { int rc = fseek(real(f), off, whence); sync_flags(f); return rc; }
static int mac_fseeko(struct mac_FILE *f, off_t off, int whence) { int rc = fseeko(real(f), off, whence); sync_flags(f); return rc; }
static long mac_ftell(struct mac_FILE *f) { return ftell(real(f)); }
static off_t mac_ftello(struct mac_FILE *f) { return ftello(real(f)); }
static void mac_rewind(struct mac_FILE *f) { rewind(real(f)); sync_flags(f); }
static int mac_fgetpos(struct mac_FILE *f, int64_t *pos) { off_t o = ftello(real(f)); if (o < 0) return -1; *pos = o; return 0; }
static int mac_fsetpos(struct mac_FILE *f, const int64_t *pos) { return mac_fseeko(f, *pos, SEEK_SET); }
static int mac_feof(struct mac_FILE *f) { return feof(real(f)); }
static int mac_ferror(struct mac_FILE *f) { return ferror(real(f)); }
static void mac_clearerr(struct mac_FILE *f) { clearerr(real(f)); sync_flags(f); }
static int mac_fileno(struct mac_FILE *f) { return fileno(real(f)); }
static void mac_flockfile(struct mac_FILE *f) { flockfile(real(f)); }
static void mac_funlockfile(struct mac_FILE *f) { funlockfile(real(f)); }
static int mac_ftrylockfile(struct mac_FILE *f) { return ftrylockfile(real(f)); }

/* The buffering modes have the same numbers on both systems. */
static int mac_setvbuf(struct mac_FILE *f, char *buf, int mode, size_t size)
{
    FILE *fp = real(f);
    if (mode == _IONBF) {
        forget_buffer(f);
        f->flags |= MAC_SNBF;
    } else {
        f->flags &= ~MAC_SNBF;
    }
    return setvbuf(fp, buf, mode, size);
}
static void mac_setbuf(struct mac_FILE *f, char *buf) { mac_setvbuf(f, buf, buf ? _IOFBF : _IONBF, BUFSIZ); }
static void mac_setbuffer(struct mac_FILE *f, char *buf, int size) { mac_setvbuf(f, buf, buf ? _IOFBF : _IONBF, (size_t)size); }
static int mac_setlinebuf(struct mac_FILE *f) { setlinebuf(real(f)); return 0; }

const struct ferry_symbol ferry_stdio_symbols[] = {
    {"__stdinp", &mac_stdinp},
    {"__stdoutp", &mac_stdoutp},
    {"__stderrp", &mac_stderrp},
    {"fopen", mac_fopen},
    {"fdopen", mac_fdopen},
    {"freopen", mac_freopen},
    {"tmpfile", mac_tmpfile},
    {"popen", mac_popen},
    {"fmemopen", mac_fmemopen},
    {"open_memstream", mac_open_memstream},
    {"funopen", mac_funopen},
    {"fclose", mac_fclose},
    {"pclose", mac_pclose},
    {"fprintf", mac_fprintf},
    {"vfprintf", mac_vfprintf},
    {"fputc", mac_swbuf},
    {"putc", mac_swbuf},
    {"putc_unlocked", mac_swbuf},
    {"fputs", mac_fputs},
    {"fwprintf", mac_fwprintf},
    {"vfwprintf", mac_vfwprintf},
    {"wprintf", mac_wprintf},
    {"vwprintf", mac_vwprintf},
    {"fputws", mac_fputws},
    {"fputwc", mac_fputwc},
    {"putwc", mac_fputwc},
    {"fwrite", mac_fwrite},
    {"__swbuf", mac_swbuf},
    {"fflush", mac_fflush},
    {"printf", mac_printf},
    {"vprintf", mac_vprintf},
    {"puts", mac_puts},
    {"putchar", mac_putchar},
    {"putchar_unlocked", mac_putchar},
    {"getchar", mac_getchar},
    {"getchar_unlocked", mac_getchar},
    {"scanf", mac_scanf},
    {"vscanf", mac_vscanf},
    {"fgetc", mac_fgetc},
    {"getc", mac_fgetc},
    {"getc_unlocked", mac_fgetc},
    {"__srget", mac_srget},
    {"ungetc", mac_ungetc},
    {"fgets", mac_fgets},
    {"fread", mac_fread},
    {"getline", mac_getline},
    {"getdelim", mac_getdelim},
    {"fgetln", mac_fgetln},
    {"fscanf", mac_fscanf},
    {"vfscanf", mac_vfscanf},
    {"fseek", mac_fseek},
    {"fseeko", mac_fseeko},
    {"ftell", mac_ftell},
    {"ftello", mac_ftello},
    {"rewind", mac_rewind},
    {"fgetpos", mac_fgetpos},
    {"fsetpos", mac_fsetpos},
    {"feof", mac_feof},
    {"ferror", mac_ferror},
    {"clearerr", mac_clearerr},
    {"fileno", mac_fileno},
    {"flockfile", mac_flockfile},
    {"funlockfile", mac_funlockfile},
    {"ftrylockfile", mac_ftrylockfile},
    {"setvbuf", mac_setvbuf},
    {"setbuf", mac_setbuf},
    {"setbuffer", mac_setbuffer},
    {"setlinebuf", mac_setlinebuf},
    {NULL, NULL},
};
