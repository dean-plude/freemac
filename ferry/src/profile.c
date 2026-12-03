/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * FERRY_PROFILE: where a program spends its processor time (freemac
 * 1.293, for making apps faster).
 *
 *   FERRY_PROFILE=START,SECONDS[,FILE]
 *
 * START seconds after the program begins, every thread the program has (the
 * first one, and each one Ferry starts for it) is sampled a thousand times
 * a second of its own processor time, for SECONDS seconds. Then the places
 * the samples fell in, by image and nearest symbol, are written to FILE, or
 * to standard error: once for where the processor was ("self") and once
 * for each function on the way there, by the frame pointers ("total").
 *
 * Each thread has a timer that counts only that thread's processor time
 * (CLOCK_THREAD_CPUTIME_ID), so a thread that waits is never sampled, and
 * the signal never interrupts a wait of the program's own. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <sys/uio.h>
#include <time.h>
#include <unistd.h>
#include <dlfcn.h>
#include <ucontext.h>
#include "ferry.h"

#define DEPTH 24
#define MAX_SAMPLES 200000

struct sample {
    int n;
    uintptr_t pc[DEPTH];
};

static struct sample *samples;
static int nsamples;
static volatile int sampling;
static double start_after = -1, duration;
static char out_path[1024];

static int prof_read(uintptr_t a, void *out, size_t n)
{
    struct iovec l = {out, n}, r = {(void *)a, n};
    return syscall(SYS_process_vm_readv, getpid(), &l, 1, &r, 1, 0) == (long)n ? 0 : -1;
}

static void on_tick(int sig, siginfo_t *si, void *ctx)
{
    (void)sig;
    (void)si;
    if (!sampling)
        return;
    int e = errno;
    int i = __atomic_fetch_add(&nsamples, 1, __ATOMIC_RELAXED);
    if (i >= MAX_SAMPLES) {
        errno = e;
        return;
    }
    ucontext_t *uc = ctx;
    struct sample *s = &samples[i];
    s->pc[0] = (uintptr_t)uc->uc_mcontext.gregs[REG_RIP];
    s->n = 1;
    uintptr_t bp = (uintptr_t)uc->uc_mcontext.gregs[REG_RBP];
    while (s->n < DEPTH && bp) {
        uintptr_t frame[2];
        if (prof_read(bp, frame, sizeof frame) < 0 || frame[1] < 4096)
            break;
        s->pc[s->n++] = frame[1] - 1; /* inside the call, not after it */
        if (frame[0] <= bp)
            break;
        bp = frame[0];
    }
    errno = e;
}

/* Starts this thread's own timer, if profiling is on. */
void ferry_profile_thread(void)
{
    if (start_after < 0)
        return;
    struct sigevent ev = {0};
    ev.sigev_notify = SIGEV_THREAD_ID;
    ev.sigev_signo = SIGPROF;
    ev._sigev_un._tid = (pid_t)syscall(SYS_gettid);
    timer_t t;
    if (timer_create(CLOCK_THREAD_CPUTIME_ID, &ev, &t) < 0)
        return;
    struct itimerspec its = {{0, 1000000}, {0, 1000000}};
    timer_settime(t, 0, &its, NULL);
}

/* A Linux library's or Ferry's own function that dladdr can't name (a
 * static one), by its debugging information, from addr2line when this
 * system has it: one addr2line for each file, asked for each address. */
static struct namer {
    char file[512];
    FILE *to, *from;
} namers[8];

static int host_symbol(const char *file, uintptr_t offset, char *out, size_t size)
{
    struct namer *n = NULL;
    for (int i = 0; i < 8 && !n; i++)
        if (!strcmp(namers[i].file, file))
            n = &namers[i];
    for (int i = 0; i < 8 && !n; i++)
        if (!namers[i].file[0]) {
            n = &namers[i];
            snprintf(n->file, sizeof n->file, "%s", file);
            int in[2], back[2];
            if (pipe(in) < 0 || pipe(back) < 0)
                return 0;
            pid_t pid = fork();
            if (pid == 0) {
                dup2(in[0], 0);
                dup2(back[1], 1);
                int devnull = open("/dev/null", O_WRONLY);
                if (devnull >= 0)
                    dup2(devnull, 2);
                close(in[1]);
                close(back[0]);
                execlp("addr2line", "addr2line", "-f", "-e", file, (char *)NULL);
                _exit(127);
            }
            close(in[0]);
            close(back[1]);
            n->to = fdopen(in[1], "w");
            n->from = fdopen(back[0], "r");
        }
    if (!n || !n->to || !n->from)
        return 0;
    fprintf(n->to, "%#lx\n", (unsigned long)offset);
    fflush(n->to);
    char func[512], line[512];
    if (!fgets(func, sizeof func, n->from) || !fgets(line, sizeof line, n->from)) {
        fclose(n->to);
        n->to = NULL;
        return 0;
    }
    func[strcspn(func, "\n")] = 0;
    if (!*func || !strcmp(func, "??"))
        return 0;
    snprintf(out, size, "%s", func);
    return 1;
}

/* The name of the place an address is in: "image symbol". */
static void where(uintptr_t a, char *out, size_t size)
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
        snprintf(out, size, "%s %s", base ? base + 1 : path, sn ? sn : "?");
        return;
    }
    Dl_info d;
    if (dladdr((void *)a, &d) && d.dli_fname) {
        const char *base = strrchr(d.dli_fname, '/');
        const char *sn = d.dli_sname;
        char found[256];
        if (!sn && host_symbol(d.dli_fname, a - (uintptr_t)d.dli_fbase, found, sizeof found))
            sn = found;
        snprintf(out, size, "%s %s", base ? base + 1 : d.dli_fname, sn ? sn : "?");
    } else
        snprintf(out, size, "? %#lx", (unsigned long)a);
}

struct count {
    char *name;
    int self, total, seen;
};

static int by_self(const void *a, const void *b) { return ((const struct count *)b)->self - ((const struct count *)a)->self; }
static int by_total(const void *a, const void *b) { return ((const struct count *)b)->total - ((const struct count *)a)->total; }

static void report(void)
{
    int n = nsamples < MAX_SAMPLES ? nsamples : MAX_SAMPLES;
    /* addresses to names: many samples share addresses, so names are
     * looked up once for each address */
    struct addr {
        uintptr_t a;
        int name;
    };
    size_t cap = 4096, naddr = 0, ncount = 0, ccap = 1024;
    struct addr *addrs = malloc(cap * sizeof *addrs);
    struct count *counts = calloc(ccap, sizeof *counts);
    char buf[512];
    for (int i = 0; i < n; i++)
        for (int k = 0; k < samples[i].n; k++) {
            uintptr_t a = samples[i].pc[k];
            size_t j;
            for (j = 0; j < naddr && addrs[j].a != a; j++)
                ;
            if (j < naddr)
                continue;
            where(a, buf, sizeof buf);
            size_t c;
            for (c = 0; c < ncount && strcmp(counts[c].name, buf); c++)
                ;
            if (c == ncount) {
                if (ncount == ccap) {
                    counts = realloc(counts, (ccap *= 2) * sizeof *counts);
                    memset(counts + ncount, 0, (ccap - ncount) * sizeof *counts);
                }
                counts[ncount++].name = strdup(buf);
            }
            if (naddr == cap)
                addrs = realloc(addrs, (cap *= 2) * sizeof *addrs);
            addrs[naddr++] = (struct addr){a, (int)c};
        }
    for (int i = 0; i < n; i++)
        for (int k = 0; k < samples[i].n; k++) {
            size_t j;
            for (j = 0; addrs[j].a != samples[i].pc[k]; j++)
                ;
            struct count *c = &counts[addrs[j].name];
            if (k == 0)
                c->self++;
            if (c->seen != i + 1) { /* once for each sample, for recursion */
                c->seen = i + 1;
                c->total++;
            }
        }
    FILE *f = *out_path ? fopen(out_path, "w") : NULL;
    if (!f)
        f = stderr;
    fprintf(f, "ferry profile: %d samples of processor time in %.1f s\n", n, duration);
    qsort(counts, ncount, sizeof *counts, by_self);
    fprintf(f, "self:\n");
    for (size_t c = 0; c < ncount && c < 40 && counts[c].self; c++)
        fprintf(f, "  %6d %5.1f%%  %s\n", counts[c].self, n ? 100.0 * counts[c].self / n : 0, counts[c].name);
    qsort(counts, ncount, sizeof *counts, by_total);
    fprintf(f, "total:\n");
    for (size_t c = 0; c < ncount && c < 60; c++)
        fprintf(f, "  %6d %5.1f%%  %s\n", counts[c].total, n ? 100.0 * counts[c].total / n : 0, counts[c].name);
    if (f != stderr)
        fclose(f);
    else
        fflush(f);
}

static void *profiler(void *p)
{
    (void)p;
    struct timespec ts = {(time_t)start_after, (long)((start_after - (time_t)start_after) * 1e9)};
    nanosleep(&ts, NULL);
    sampling = 1;
    ts = (struct timespec){(time_t)duration, (long)((duration - (time_t)duration) * 1e9)};
    nanosleep(&ts, NULL);
    sampling = 0;
    report();
    return NULL;
}

int ferry_profiling(void) { return start_after >= 0; }

void ferry_profile_init(void)
{
    const char *e = getenv("FERRY_PROFILE");
    if (!e || !*e)
        return;
    char *end;
    double a = strtod(e, &end);
    double d = *end == ',' ? strtod(end + 1, &end) : 10;
    if (*end == ',')
        snprintf(out_path, sizeof out_path, "%s", end + 1);
    if (a < 0 || d <= 0)
        return;
    samples = calloc(MAX_SAMPLES, sizeof *samples);
    if (!samples)
        return;
    start_after = a;
    duration = d;
    struct sigaction sa = {0};
    sa.sa_sigaction = on_tick;
    sa.sa_flags = SA_SIGINFO | SA_RESTART;
    sigemptyset(&sa.sa_mask);
    sigaction(SIGPROF, &sa, NULL);
    pthread_t t;
    pthread_create(&t, NULL, profiler, NULL);
    pthread_detach(t);
    ferry_profile_thread();
}
