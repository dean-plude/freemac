/* SPDX-License-Identifier: GPL-3.0-or-later
 * lsof, for Mac programs that start /usr/sbin/lsof (freemac 1.379, Sloth).
 * A Mac keeps lsof there; this system keeps it in /usr/bin, where it has
 * it at all, and its answers differ from a Mac's in two ways a program
 * notices, so Ferry runs this instead (ferry --lsof ARGS), which runs this
 * system's lsof and passes its answer on with them put right:
 *
 *   - this system's lsof lists each thread of a process as a process of
 *     its own, under the same number; a Mac's lists processes only. Unless
 *     the program asks itself (-K), threads are left out (-Ki).
 *   - a file's device, in the -F field "D", is this system's device
 *     number; a Mac program matches it to the volume's id from getfsstat
 *     and to stat's st_dev, which Ferry gives in the Mac's form (major in
 *     the top byte, minor below; ferry.h), so the field is given in
 *     that form.
 *   - files this system's lsof may not look at, which it lists under a
 *     name ending "(readlink: Permission denied)", a Mac's lsof leaves out,
 *     and a process with none left with them; so is this command's own
 *     process, which a Mac wouldn't have.
 *
 * Written from the lsof(8) man page; our own code. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysmacros.h>
#include <sys/wait.h>
#include <unistd.h>

#include "ferry.h"

int ferry_lsof(int argc, char **argv);

static const char *system_lsof(void)
{
    static const char *const places[] = {"/usr/bin/lsof", "/usr/sbin/lsof", "/bin/lsof", "/sbin/lsof", NULL};
    for (int i = 0; places[i]; i++)
        if (access(places[i], X_OK) == 0)
            return places[i];
    return NULL;
}

/* One field of -F output, without its end: a device field put in the
 * Mac's form, anything else as it is. */
static void put_field(const char *f, size_t n, FILE *out)
{
    if (n > 3 && f[0] == 'D' && f[1] == '0' && (f[2] == 'x' || f[2] == 'X')) {
        char num[32];
        size_t len = n - 3 < sizeof num - 1 ? n - 3 : sizeof num - 1;
        memcpy(num, f + 3, len);
        num[len] = 0;
        char *end;
        unsigned long long dev = strtoull(num, &end, 16);
        if (end != num && !*end) {
            unsigned mac = (unsigned)ferry_mac_dev((dev_t)dev);
            fprintf(out, "D0x%x", mac);
            return;
        }
    }
    fwrite(f, 1, n, out);
}

/* What is held back: one process's own fields, and the file it is on. */
struct held {
    char *head, *file;
    size_t head_len, file_len;
    int head_out;     /* the process's fields went out with a file of it */
    int files;        /* it has files at all */
    int skip_process; /* this command's own */
    int skip_file;    /* one lsof couldn't look at */
};

static void add(char **buf, size_t *len, const char *f, size_t n, int end)
{
    char *more = realloc(*buf, *len + n + 1);
    if (!more)
        return;
    *buf = more;
    memcpy(*buf + *len, f, n);
    (*buf)[*len + n] = (char)end;
    *len += n + 1;
}

/* Puts out a held run of fields, each with the end it came with. */
static void put_run(const char *buf, size_t len)
{
    size_t at = 0;
    while (at < len) {
        size_t n = 0;
        while (at + n < len && buf[at + n] != '\n' && buf[at + n] != 0)
            n++;
        put_field(buf + at, n, stdout);
        if (at + n < len)
            putchar(buf[at + n]);
        at += n + 1;
    }
}

static void end_file(struct held *h)
{
    if (h->file_len && !h->skip_file && !h->skip_process) {
        if (!h->head_out) {
            put_run(h->head, h->head_len);
            h->head_out = 1;
        }
        put_run(h->file, h->file_len);
    }
    h->file_len = 0;
    h->skip_file = 0;
}

static void end_process(struct held *h)
{
    end_file(h);
    /* a process lsof listed with no files is passed on as it came */
    if (!h->files && !h->head_out && !h->skip_process && h->head_len)
        put_run(h->head, h->head_len);
    h->head_len = 0;
    h->head_out = h->files = h->skip_process = 0;
}

static void take_field(struct held *h, const char *f, size_t n, int end)
{
    if (n && f[0] == 'p') {
        end_process(h);
        char pid[24];
        snprintf(pid, sizeof pid, "p%d", (int)getpid());
        h->skip_process = n == strlen(pid) && !memcmp(f, pid, n);
    } else if (n && f[0] == 'f') {
        end_file(h);
        h->files = 1;
    }
    if (h->files) {
        static const char denied[] = "Permission denied)";
        size_t dn = sizeof denied - 1;
        if (n > dn && f[0] == 'n' && !memcmp(f + n - dn, denied, dn))
            h->skip_file = 1;
        add(&h->file, &h->file_len, f, n, end);
    } else
        add(&h->head, &h->head_len, f, n, end);
}

int ferry_lsof(int argc, char **argv)
{
    const char *lsof = system_lsof();
    if (!lsof) {
        fprintf(stderr, "lsof: not installed on this system\n");
        return 1;
    }
    int threads_asked = 0, fields = 0;
    for (int i = 0; i < argc; i++) {
        if (!strncmp(argv[i], "-K", 2))
            threads_asked = 1;
        if (!strncmp(argv[i], "-F", 2))
            fields = 1;
    }
    char **av = calloc((size_t)argc + 3, sizeof *av);
    if (!av)
        return 1;
    int n = 0;
    av[n++] = (char *)lsof;
    if (!threads_asked)
        av[n++] = "-Ki";
    for (int i = 0; i < argc; i++)
        av[n++] = argv[i];
    av[n] = NULL;
    if (!fields) {
        execv(lsof, av);
        perror("lsof");
        return 1;
    }

    int p[2];
    if (pipe(p))
        return 1;
    pid_t pid = fork();
    if (pid < 0)
        return 1;
    if (pid == 0) {
        dup2(p[1], 1);
        close(p[0]);
        close(p[1]);
        execv(lsof, av);
        _exit(127);
    }
    close(p[1]);
    FILE *in = fdopen(p[0], "r");
    if (!in)
        return 1;
    /* fields end at a newline, or with -F0 at a NUL */
    struct held h = {0};
    size_t cap = 4096, len = 0;
    char *f = malloc(cap);
    int c;
    while (f && (c = getc(in)) != EOF) {
        if (c == '\n' || c == 0) {
            take_field(&h, f, len, c);
            len = 0;
            continue;
        }
        if (len + 1 >= cap) {
            char *more = realloc(f, cap * 2);
            if (!more)
                break;
            f = more;
            cap *= 2;
        }
        f[len++] = (char)c;
    }
    if (f && len)
        take_field(&h, f, len, '\n');
    end_process(&h);
    free(f);
    free(h.head);
    free(h.file);
    fclose(in);
    fflush(stdout);
    int status = 0;
    waitpid(pid, &status, 0);
    return WIFEXITED(status) ? WEXITSTATUS(status) : 1;
}
