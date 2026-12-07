/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * What a Mac program asks about the system: sysctl, sysctlbyname and
 * sysctlnametomib for the names apps read, proc_pidpath, proc_name,
 * proc_listpids, proc_listallpids and proc_pidinfo, and
 * the Mach calls for memory figures (host_statistics64, host_info,
 * host_page_size, task_info). Written from Apple's public documentation
 * (the sysctl(3) and sysctl(8) man pages, the Mach and libproc reference
 * pages), not from Apple's code.
 *
 * The version names answer from the numbers in ferry.h (sysversion.c), as
 * uname and NSProcessInfo do; the machine names answer from this machine:
 * its processors, memory, caches and boot time, read from Linux. hw.model
 * is the Intel Mac model Ferry presents (ferry.h).
 *
 * The calling rules are the documented ones: a NULL buffer asks for the
 * size; a buffer too small gets what fits and ENOMEM; an unknown name is
 * ENOENT; nothing can be set (EPERM). A number the Mac keeps in 64 bits may
 * also be read into exactly 4 bytes when its value fits, as programs do
 * with hw.pagesize and the cache sizes.
 */
#define _GNU_SOURCE
#include <cpuid.h>
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <limits.h>
#include <pthread.h>
#include <linux/futex.h>
#include <sys/syscall.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>

#include "ferry.h"

extern char **environ;

/* ---- the values ---------------------------------------------------------------- */

enum { T_NODE, T_STRING, T_INT, T_QUAD, T_OPAQUE };

struct value {
    int type;
    size_t size;
    union {
        char s[2048];
        int32_t i;
        int64_t q;
        unsigned char raw[2048];
    } u;
};

static int set_string(struct value *v, const char *s)
{
    v->type = T_STRING;
    snprintf(v->u.s, sizeof v->u.s, "%s", s);
    v->size = strlen(v->u.s) + 1;
    return 0;
}

static int set_int(struct value *v, long i)
{
    v->type = T_INT;
    v->u.i = (int32_t)i;
    v->size = 4;
    return 0;
}

static int set_quad(struct value *v, int64_t q)
{
    v->type = T_QUAD;
    v->u.q = q;
    v->size = 8;
    return 0;
}

static int read_text(const char *path, char *buf, size_t size)
{
    FILE *f = fopen(path, "re");
    if (!f)
        return -1;
    size_t n = fread(buf, 1, size - 1, f);
    fclose(f);
    buf[n] = 0;
    return (int)n;
}

/* ---- processors ------------------------------------------------------------- */

static long logical_online(void) { return sysconf(_SC_NPROCESSORS_ONLN); }
static long logical_configured(void) { return sysconf(_SC_NPROCESSORS_CONF); }

/* Physical cores: the distinct (package, core) pairs of the online
 * processors. */
static long physical_cores(void)
{
    static long cached;
    if (cached)
        return cached;
    long n = 0, max = logical_configured();
    int seen[1024][2];
    for (long cpu = 0; cpu < max && cpu < 4096; cpu++) {
        char path[128], text[32];
        snprintf(path, sizeof path, "/sys/devices/system/cpu/cpu%ld/topology/core_id", cpu);
        if (read_text(path, text, sizeof text) <= 0)
            continue;
        int core = atoi(text), package = 0;
        snprintf(path, sizeof path, "/sys/devices/system/cpu/cpu%ld/topology/physical_package_id", cpu);
        if (read_text(path, text, sizeof text) > 0)
            package = atoi(text);
        int known = 0;
        for (long k = 0; k < n && !known; k++)
            known = seen[k][0] == package && seen[k][1] == core;
        if (!known && n < 1024) {
            seen[n][0] = package;
            seen[n][1] = core;
            n++;
        }
    }
    cached = n > 0 ? n : logical_online();
    return cached;
}

/* The processor's own name for itself (CPUID's brand string), without the
 * spaces some processors pad it with. */
static void brand_string(char *out, size_t size)
{
    unsigned regs[12] = {0}, max = __get_cpuid_max(0x80000000, NULL);
    if (max < 0x80000004) {
        snprintf(out, size, "Unknown x86-64 processor");
        return;
    }
    for (unsigned i = 0; i < 3; i++)
        __get_cpuid(0x80000002 + i, &regs[i * 4], &regs[i * 4 + 1], &regs[i * 4 + 2], &regs[i * 4 + 3]);
    char text[49];
    memcpy(text, regs, 48);
    text[48] = 0;
    char *s = text;
    while (*s == ' ')
        s++;
    size_t n = strlen(s);
    while (n && s[n - 1] == ' ')
        s[--n] = 0;
    snprintf(out, size, "%s", s);
}

static void vendor_string(char *out, size_t size)
{
    unsigned a, b, c, d;
    char text[13] = "";
    if (__get_cpuid(0, &a, &b, &c, &d)) {
        memcpy(text, &b, 4);
        memcpy(text + 4, &d, 4);
        memcpy(text + 8, &c, 4);
        text[12] = 0;
    }
    snprintf(out, size, "%s", text);
}

/* hw.optional: the instruction set extensions the processor has and the
 * system lets programs use (AVX needs the system to save its registers). */
enum { F_MMX, F_SSE, F_SSE2, F_SSE3, F_SSSE3, F_SSE41, F_SSE42, F_AES, F_AVX, F_AVX2, F_FMA, F_F16C, F_BMI1,
       F_BMI2, F_RDRAND, F_AVX512F, F_AVX512CD, F_AVX512DQ, F_AVX512BW, F_AVX512VL };

static int has_feature(int which)
{
    unsigned a = 0, b = 0, c = 0, d = 0, b7 = 0, c7 = 0, d7 = 0;
    __get_cpuid(1, &a, &b, &c, &d);
    if (__get_cpuid_max(0, NULL) >= 7)
        __cpuid_count(7, 0, a, b7, c7, d7);
    unsigned long long xcr0 = 0;
    if (c & (1u << 27)) { /* OSXSAVE */
        unsigned lo, hi;
        __asm__ volatile("xgetbv" : "=a"(lo), "=d"(hi) : "c"(0));
        xcr0 = (unsigned long long)hi << 32 | lo;
    }
    int avx_os = (xcr0 & 6) == 6, avx512_os = (xcr0 & 0xe6) == 0xe6;
    switch (which) {
    case F_MMX: return (d >> 23) & 1;
    case F_SSE: return (d >> 25) & 1;
    case F_SSE2: return (d >> 26) & 1;
    case F_SSE3: return c & 1;
    case F_SSSE3: return (c >> 9) & 1;
    case F_SSE41: return (c >> 19) & 1;
    case F_SSE42: return (c >> 20) & 1;
    case F_AES: return (c >> 25) & 1;
    case F_AVX: return avx_os && ((c >> 28) & 1);
    case F_FMA: return avx_os && ((c >> 12) & 1);
    case F_F16C: return avx_os && ((c >> 29) & 1);
    case F_RDRAND: return (c >> 30) & 1;
    case F_AVX2: return avx_os && ((b7 >> 5) & 1);
    case F_BMI1: return (b7 >> 3) & 1;
    case F_BMI2: return (b7 >> 8) & 1;
    case F_AVX512F: return avx512_os && ((b7 >> 16) & 1);
    case F_AVX512DQ: return avx512_os && ((b7 >> 17) & 1);
    case F_AVX512CD: return avx512_os && ((b7 >> 28) & 1);
    case F_AVX512BW: return avx512_os && ((b7 >> 30) & 1);
    case F_AVX512VL: return avx512_os && ((b7 >> 31) & 1);
    }
    return 0;
}

/* ---- memory and time ----------------------------------------------------------- */

static int64_t memory_size(void) { return (int64_t)sysconf(_SC_PHYS_PAGES) * sysconf(_SC_PAGESIZE); }

static long cache_size(int name, long fallback)
{
    long v = sysconf(name);
    return v > 0 ? v : fallback;
}

/* When the machine started, in seconds since 1970: Linux's "btime". */
static time_t boot_time(void)
{
    static time_t cached;
    if (cached)
        return cached;
    char text[8192];
    if (read_text("/proc/stat", text, sizeof text) > 0) {
        char *p = strstr(text, "\nbtime ");
        if (p)
            cached = (time_t)strtoll(p + 7, NULL, 10);
    }
    if (!cached) {
        struct timespec now, up;
        clock_gettime(CLOCK_REALTIME, &now);
        clock_gettime(CLOCK_BOOTTIME, &up);
        cached = now.tv_sec - up.tv_sec;
    }
    return cached;
}

struct mac_timeval { int64_t tv_sec; int32_t tv_usec; int32_t pad_; };

/* ---- one process (KERN_PROC_PID): struct kinfo_proc ------------------------------
 * The layout of the 64-bit struct kinfo_proc (struct extern_proc then
 * struct eproc, 648 bytes), with the documented fields programs read:
 * p_pid, p_flag (P_TRACED: a debugger is attached), p_stat, p_comm, the
 * start time, e_ppid, e_pgid, the terminal and the user and group ids. */

struct mac_extern_proc {
    union {
        struct { uint64_t forw, back; } st1;
        struct mac_timeval starttime;
    } p_un;
    uint64_t p_vmspace, p_sigacts;
    int32_t p_flag;
    char p_stat;
    int32_t p_pid, p_oppid, p_dupfd;
    uint64_t user_stack, exit_thread;
    int32_t p_debugger, sigwait;
    uint32_t p_estcpu;
    int32_t p_cpticks;
    uint32_t p_pctcpu;
    uint64_t p_wchan, p_wmesg;
    uint32_t p_swtime, p_slptime;
    struct mac_timeval p_realtimer[2], p_rtime;
    uint64_t p_uticks, p_sticks, p_iticks;
    int32_t p_traceflag;
    uint64_t p_tracep;
    int32_t p_siglist;
    uint64_t p_textvp;
    int32_t p_holdcnt;
    uint32_t p_sigmask, p_sigignore, p_sigcatch;
    uint8_t p_priority, p_usrpri;
    char p_nice;
    char p_comm[17];
    uint64_t p_pgrp, p_addr;
    uint16_t p_xstat, p_acflag;
    uint64_t p_ru;
};

struct mac_eproc {
    uint64_t e_paddr, e_sess;
    struct {
        char pc_lock[72];
        uint64_t pc_ucred;
        uint32_t p_ruid, p_svuid, p_rgid, p_svgid;
        int32_t p_refcnt;
    } e_pcred;
    struct {
        int32_t cr_ref;
        uint32_t cr_uid;
        int16_t cr_ngroups;
        uint32_t cr_groups[16];
    } e_ucred;
    struct {
        int32_t dummy;
        uint64_t dummy2;
        int32_t dummy3[5];
        uint64_t dummy4[3];
    } e_vm;
    int32_t e_ppid, e_pgid;
    int16_t e_jobc;
    int32_t e_tdev, e_tpgid;
    uint64_t e_tsess;
    char e_wmesg[8];
    int32_t e_xsize;
    int16_t e_xrssize, e_xccount, e_xswrss;
    int32_t e_flag;
    char e_login[12];
    int32_t e_spare[4];
};

struct mac_kinfo_proc {
    struct mac_extern_proc kp_proc;
    struct mac_eproc kp_eproc;
};

_Static_assert(sizeof(struct mac_extern_proc) == 296, "extern_proc");
_Static_assert(sizeof(struct mac_eproc) == 352, "eproc");
_Static_assert(sizeof(struct mac_kinfo_proc) == 648, "kinfo_proc");
_Static_assert(__builtin_offsetof(struct mac_extern_proc, p_flag) == 32, "p_flag");
_Static_assert(__builtin_offsetof(struct mac_extern_proc, p_pid) == 40, "p_pid");
_Static_assert(__builtin_offsetof(struct mac_extern_proc, p_comm) == 243, "p_comm");
_Static_assert(__builtin_offsetof(struct mac_eproc, e_ucred) == 120, "e_ucred");
_Static_assert(__builtin_offsetof(struct mac_eproc, e_ppid) == 264, "e_ppid");

#define MAC_P_LP64 0x4
#define MAC_P_TRACED 0x800
#define MAC_SRUN 2
#define MAC_SSLEEP 3
#define MAC_SSTOP 4
#define MAC_SZOMB 5
#define MAC_EPROC_CTTY 0x1
#define MAC_EPROC_SLEADER 0x2

/* Fills in a process from /proc; 0 if there is no such process. */
static int process_info(pid_t pid, struct mac_kinfo_proc *k)
{
    char path[64], stat[1024], status[4096];
    memset(k, 0, sizeof *k);
    snprintf(path, sizeof path, "/proc/%d/stat", (int)pid);
    if (read_text(path, stat, sizeof stat) <= 0)
        return 0;
    snprintf(path, sizeof path, "/proc/%d/status", (int)pid);
    if (read_text(path, status, sizeof status) <= 0)
        status[0] = 0;
    /* "pid (name) state ppid pgrp session tty_nr tpgid flags ...": the name
     * may hold spaces and parentheses, so the fields start after the last ')' */
    char *open = strchr(stat, '('), *close = strrchr(stat, ')');
    if (!open || !close || close < open)
        return 0;
    char comm[64];
    snprintf(comm, sizeof comm, "%.*s", (int)(close - open - 1), open + 1);
    char state = 0;
    long fields[64] = {0};
    int nf = 0;
    char *p = close + 1;
    while (*p == ' ')
        p++;
    state = *p++;
    while (*p && nf < 64) {
        while (*p == ' ')
            p++;
        if (!*p)
            break;
        fields[nf++] = strtol(p, &p, 10);
    }
    /* after the state: ppid pgrp session tty_nr tpgid flags minflt cminflt
     * majflt cmajflt utime stime cutime cstime priority nice threads
     * itrealvalue starttime */
    long ppid = fields[0], pgrp = fields[1], session = fields[2], tty = fields[3], tpgid = fields[4];
    long nice = fields[15];
    unsigned long long start_ticks = (unsigned long long)fields[18];
    unsigned ruid = 0, euid = 0, suid = 0, rgid = 0, egid = 0, sgid = 0;
    long tracer = 0;
    char *u = strstr(status, "\nUid:"), *g = strstr(status, "\nGid:"), *t = strstr(status, "\nTracerPid:");
    if (u)
        sscanf(u + 5, "%u %u %u", &ruid, &euid, &suid);
    if (g)
        sscanf(g + 5, "%u %u %u", &rgid, &egid, &sgid);
    if (t)
        tracer = strtol(t + 11, NULL, 10);

    struct mac_extern_proc *kp = &k->kp_proc;
    struct mac_eproc *ep = &k->kp_eproc;
    long hz = sysconf(_SC_CLK_TCK);
    if (hz <= 0)
        hz = 100;
    kp->p_un.starttime.tv_sec = boot_time() + (int64_t)(start_ticks / (unsigned long long)hz);
    kp->p_un.starttime.tv_usec = (int32_t)((start_ticks % (unsigned long long)hz) * 1000000ull / (unsigned long long)hz);
    kp->p_flag = MAC_P_LP64 | (tracer ? MAC_P_TRACED : 0);
    kp->p_stat = state == 'R' ? MAC_SRUN : state == 'T' || state == 't' ? MAC_SSTOP
                 : state == 'Z' || state == 'X' ? MAC_SZOMB : MAC_SSLEEP;
    if (pid == getpid())
        kp->p_stat = MAC_SRUN;
    kp->p_pid = pid;
    kp->p_nice = (char)nice;
    /* This process's name is the Mac program's, not Ferry's. */
    const char *name = comm;
    if (pid == getpid() && ferry_program_path()[0]) {
        const char *slash = strrchr(ferry_program_path(), '/');
        name = slash ? slash + 1 : ferry_program_path();
    }
    snprintf(kp->p_comm, sizeof kp->p_comm, "%s", name);
    ep->e_pcred.p_ruid = ruid;
    ep->e_pcred.p_svuid = suid;
    ep->e_pcred.p_rgid = rgid;
    ep->e_pcred.p_svgid = sgid;
    ep->e_ucred.cr_ref = 1;
    ep->e_ucred.cr_uid = euid;
    ep->e_ucred.cr_ngroups = 1;
    ep->e_ucred.cr_groups[0] = egid;
    if (pid == getpid()) {
        gid_t groups[16];
        int n = getgroups(16, groups);
        for (int i = 0; i < n && i < 15; i++)
            ep->e_ucred.cr_groups[1 + i] = groups[i];
        if (n > 0)
            ep->e_ucred.cr_ngroups = (int16_t)(1 + (n < 15 ? n : 15));
    }
    ep->e_ppid = (int32_t)ppid;
    ep->e_pgid = (int32_t)pgrp;
    ep->e_tpgid = (int32_t)tpgid;
    if (tty) {
        unsigned major = ((unsigned)tty >> 8) & 0xfff, minor = ((unsigned)tty & 0xff) | (((unsigned)tty >> 12) & 0xfff00);
        ep->e_tdev = (int32_t)(major << 24 | (minor & 0xffffff));
        ep->e_flag |= MAC_EPROC_CTTY;
    } else
        ep->e_tdev = -1; /* NODEV */
    if (session == pid)
        ep->e_flag |= MAC_EPROC_SLEADER;
    return 1;
}

/* KERN_PROCARGS2 for this process: argc, the program's path, then its
 * arguments and environment, each ending in a zero byte. */
static size_t process_arguments(unsigned char *out, size_t size)
{
    int argc;
    char **argv;
    ferry_program_args(&argc, &argv);
    size_t n = 0;
#define PUT(src, len)                                  \
    do {                                               \
        size_t l_ = (len);                             \
        if (n + l_ > size)                             \
            return 0;                                  \
        memcpy(out + n, (src), l_);                    \
        n += l_;                                       \
    } while (0)
    int32_t count = argc;
    PUT(&count, 4);
    PUT(ferry_program_path(), strlen(ferry_program_path()) + 1);
    static const char zeros[8];
    PUT(zeros, (8 - n % 8) % 8);
    for (int i = 0; i < argc; i++)
        PUT(argv[i], strlen(argv[i]) + 1);
    for (char **e = environ; e && *e; e++)
        PUT(*e, strlen(*e) + 1);
#undef PUT
    return n;
}

/* ---- the names -------------------------------------------------------------------- */

#define CTL_SYSCTL 0
#define CTL_KERN 1
#define CTL_VM 2
#define CTL_HW 6
#define CTL_MACHDEP 7
#define CTL_USER 8
#define KERN_PROC 14
#define KERN_PROC_PID 1
#define KERN_PROCARGS2 49
#define AUTO 100 /* names with no fixed number get one from here up */

/* user.cs_path: the PATH that finds every standard program, a Mac's
 * _PATH_STDPATH (confstr's _CS_PATH answers the same); TextMate gives it
 * to the programs it starts, tar among them (freemac 1.NEXT) */
static int get_cs_path(struct value *v) { return set_string(v, "/usr/bin:/bin:/usr/sbin:/sbin"); }
static int get_ostype(struct value *v) { return set_string(v, "Darwin"); }
static int get_osrelease(struct value *v) { return set_string(v, FERRY_DARWIN_RELEASE); }
static int get_osversion(struct value *v) { return set_string(v, FERRY_MACOS_BUILD); }
static int get_osproductversion(struct value *v) { return set_string(v, FERRY_MACOS_VERSION); }
static int get_version(struct value *v) { return set_string(v, ferry_kernel_version()); }
static int get_argmax(struct value *v) { return set_int(v, sysconf(_SC_ARG_MAX)); }
static int get_maxfilesperproc(struct value *v)
{
    struct rlimit r;
    return set_int(v, getrlimit(RLIMIT_NOFILE, &r) == 0 && r.rlim_max < INT32_MAX ? (long)r.rlim_max : 10240);
}
static int get_hostname(struct value *v)
{
    char name[256] = "";
    gethostname(name, sizeof name - 1);
    return set_string(v, name);
}
static int get_boottime(struct value *v)
{
    struct mac_timeval tv = {boot_time(), 0, 0};
    v->type = T_OPAQUE;
    memcpy(v->u.raw, &tv, sizeof tv);
    v->size = sizeof tv;
    return 0;
}
static int get_machine(struct value *v) { return set_string(v, "x86_64"); }
static int get_model(struct value *v) { return set_string(v, FERRY_MAC_MODEL); }
static int get_ncpu(struct value *v) { return set_int(v, logical_configured()); }
static int get_activecpu(struct value *v) { return set_int(v, logical_online()); }
static int get_physicalcpu(struct value *v) { return set_int(v, physical_cores()); }
static int get_byteorder(struct value *v) { return set_int(v, 1234); }
static int get_memsize(struct value *v) { return set_quad(v, memory_size()); }
/* how much of memory is free to use, as a percentage (freemac 1.NEXT: .NET's
 * GC reads it to judge memory load) */
static int get_memorystatus_level(struct value *v)
{
    long total = sysconf(_SC_PHYS_PAGES), avail = sysconf(_SC_AVPHYS_PAGES);
    FILE *f = fopen("/proc/meminfo", "r");
    if (f) {
        char line[128];
        long kb;
        while (fgets(line, sizeof line, f))
            if (sscanf(line, "MemAvailable: %ld kB", &kb) == 1) {
                avail = (long)((int64_t)kb * 1024 / sysconf(_SC_PAGESIZE));
                break;
            }
        fclose(f);
    }
    long level = total > 0 ? (long)((int64_t)avail * 100 / total) : 50;
    return set_int(v, level < 0 ? 0 : level > 100 ? 100 : level);
}
/* the swap space in use, as struct xsw_usage: total, available and used bytes,
 * the page size and whether it is encrypted (freemac 1.353: Godot apps such as
 * Pixelorama read it for their memory figures, and print an error without it) */
static int get_swapusage(struct value *v)
{
    struct {
        uint64_t total, avail, used;
        uint32_t pagesize;
        int32_t encrypted;
    } x = {0, 0, 0, (uint32_t)sysconf(_SC_PAGESIZE), 0};
    FILE *f = fopen("/proc/meminfo", "r");
    if (f) {
        char line[128];
        unsigned long long kb;
        while (fgets(line, sizeof line, f)) {
            if (sscanf(line, "SwapTotal: %llu kB", &kb) == 1)
                x.total = kb * 1024;
            else if (sscanf(line, "SwapFree: %llu kB", &kb) == 1)
                x.avail = kb * 1024;
        }
        fclose(f);
    }
    if (x.avail > x.total)
        x.avail = x.total;
    x.used = x.total - x.avail;
    v->type = T_OPAQUE;
    memcpy(v->u.raw, &x, sizeof x);
    v->size = sizeof x;
    return 0;
}
static int get_pagesize(struct value *v) { return set_quad(v, sysconf(_SC_PAGESIZE)); }
static int get_cacheline(struct value *v) { return set_quad(v, cache_size(_SC_LEVEL1_DCACHE_LINESIZE, 64)); }
static int get_l1i(struct value *v) { return set_quad(v, cache_size(_SC_LEVEL1_ICACHE_SIZE, 32768)); }
static int get_l1d(struct value *v) { return set_quad(v, cache_size(_SC_LEVEL1_DCACHE_SIZE, 32768)); }
static int get_l2(struct value *v) { return set_quad(v, cache_size(_SC_LEVEL2_CACHE_SIZE, 262144)); }
static int get_l3(struct value *v)
{
    long l3 = sysconf(_SC_LEVEL3_CACHE_SIZE);
    return l3 > 0 ? set_quad(v, l3) : ENOENT;
}
static int get_cpufrequency(struct value *v)
{
    char text[64];
    if (read_text("/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq", text, sizeof text) <= 0)
        return ENOENT;
    return set_quad(v, strtoll(text, NULL, 10) * 1000); /* kHz */
}
static int get_one(struct value *v) { return set_int(v, 1); }

/* Whether the computer is a virtual machine: 1 when the processor says it
 * runs under a hypervisor (CPUID leaf 1, ECX bit 31), as macOS answers in a
 * VM. Chromium checks it on start and stops if the name is missing
 * (VSCodium, freemac 1.322). */
static int get_hv_vmm_present(struct value *v)
{
    unsigned a = 0, b = 0, c = 0, d = 0;
    __get_cpuid(1, &a, &b, &c, &d);
    return set_int(v, (c >> 31) & 1);
}
static int get_zero(struct value *v) { return set_int(v, 0); }
static int get_brand(struct value *v)
{
    char s[64];
    brand_string(s, sizeof s);
    return set_string(v, s);
}
static int get_vendor(struct value *v)
{
    char s[16];
    vendor_string(s, sizeof s);
    return set_string(v, s);
}

/* machdep.cpu.features and its kin: the processor's CPUID feature bits as the
 * Mac spells them, upper-case names with spaces between (freemac 1.NEXT:
 * Flutter's Dart VM reads them when it starts, and stops if they're missing). */
struct cpu_bit { unsigned bit; const char *name; };

static void bits_to_names(unsigned reg, const struct cpu_bit *bits, char *out, size_t size, size_t *used)
{
    for (; bits->name; bits++) {
        if (!(reg & (1u << bits->bit)))
            continue;
        int n = snprintf(out + *used, size - *used, "%s%s", *used ? " " : "", bits->name);
        if (n > 0 && (size_t)n < size - *used)
            *used += n;
    }
}

static const struct cpu_bit leaf1_edx[] = {
    {0, "FPU"}, {1, "VME"}, {2, "DE"}, {3, "PSE"}, {4, "TSC"}, {5, "MSR"}, {6, "PAE"}, {7, "MCE"},
    {8, "CX8"}, {9, "APIC"}, {11, "SEP"}, {12, "MTRR"}, {13, "PGE"}, {14, "MCA"}, {15, "CMOV"},
    {16, "PAT"}, {17, "PSE36"}, {19, "CLFSH"}, {21, "DS"}, {22, "ACPI"}, {23, "MMX"}, {24, "FXSR"},
    {25, "SSE"}, {26, "SSE2"}, {27, "SS"}, {28, "HTT"}, {29, "TM"}, {31, "PBE"}, {0, NULL}};
static const struct cpu_bit leaf1_ecx[] = {
    {0, "SSE3"}, {1, "PCLMULQDQ"}, {2, "DTES64"}, {3, "MON"}, {4, "DSCPL"}, {5, "VMX"}, {6, "SMX"},
    {7, "EST"}, {8, "TM2"}, {9, "SSSE3"}, {12, "FMA"}, {13, "CX16"}, {14, "TPR"}, {15, "PDCM"},
    {19, "SSE4.1"}, {20, "SSE4.2"}, {21, "x2APIC"}, {22, "MOVBE"}, {23, "POPCNT"}, {25, "AES"},
    {17, "PCID"}, {26, "XSAVE"}, {27, "OSXSAVE"}, {28, "AVX1.0"}, {29, "F16C"}, {30, "RDRAND"},
    {31, "VMM"}, {0, NULL}};
static const struct cpu_bit ext_edx[] = {
    {11, "SYSCALL"}, {20, "XD"}, {26, "1GBPAGE"}, {27, "RDTSCP"}, {29, "EM64T"}, {0, NULL}};
static const struct cpu_bit ext_ecx[] = {{0, "LAHF"}, {5, "LZCNT"}, {8, "PREFETCHW"}, {0, NULL}};
static const struct cpu_bit leaf7_ebx[] = {
    {0, "RDWRFSGS"}, {1, "TSC_THREAD_OFFSET"}, {3, "BMI1"}, {4, "HLE"}, {5, "AVX2"}, {7, "SMEP"},
    {8, "BMI2"}, {9, "ERMS"}, {10, "INVPCID"}, {11, "RTM"}, {14, "MPX"}, {16, "AVX512F"},
    {17, "AVX512DQ"}, {18, "RDSEED"}, {19, "ADX"}, {20, "SMAP"}, {21, "AVX512IFMA"},
    {23, "CLFSOPT"}, {24, "CLWB"}, {28, "AVX512CD"}, {29, "SHA"}, {30, "AVX512BW"},
    {31, "AVX512VL"}, {0, NULL}};
static const struct cpu_bit leaf7_ecx[] = {
    {1, "AVX512VBMI"}, {2, "UMIP"}, {4, "PKU"}, {5, "OSPKE"}, {6, "AVX512VBMI2"}, {8, "GFNI"},
    {9, "VAES"}, {10, "VPCLMULQDQ"}, {11, "AVX512VNNI"}, {12, "AVX512BITALG"},
    {14, "AVX512VPOPCNTDQ"}, {22, "RDPID"}, {0, NULL}};

static int get_cpu_features(struct value *v)
{
    unsigned a = 0, b = 0, c = 0, d = 0;
    char s[1024] = "";
    size_t used = 0;
    __get_cpuid(1, &a, &b, &c, &d);
    bits_to_names(d, leaf1_edx, s, sizeof s, &used);
    bits_to_names(c, leaf1_ecx, s, sizeof s, &used);
    return set_string(v, s);
}
static int get_cpu_extfeatures(struct value *v)
{
    unsigned a = 0, b = 0, c = 0, d = 0;
    char s[512] = "";
    size_t used = 0;
    if (__get_cpuid(0x80000001, &a, &b, &c, &d)) {
        bits_to_names(d, ext_edx, s, sizeof s, &used);
        bits_to_names(c, ext_ecx, s, sizeof s, &used);
    }
    return set_string(v, s);
}
static int get_cpu_leaf7_features(struct value *v)
{
    unsigned a = 0, b = 0, c = 0, d = 0;
    char s[1024] = "";
    size_t used = 0;
    if (__get_cpuid_max(0, NULL) >= 7) {
        __cpuid_count(7, 0, a, b, c, d);
        bits_to_names(b, leaf7_ebx, s, sizeof s, &used);
        bits_to_names(c, leaf7_ecx, s, sizeof s, &used);
    }
    return set_string(v, s);
}
/* family, model and stepping, with the extended parts folded in as CPUID's
 * documentation says */
static void cpu_signature(int *family, int *model, int *stepping)
{
    unsigned a = 0, b, c, d;
    __get_cpuid(1, &a, &b, &c, &d);
    int fam = (a >> 8) & 0xf, mod = (a >> 4) & 0xf;
    if (fam == 0xf)
        fam += (a >> 20) & 0xff;
    if (fam == 0x6 || fam >= 0xf)
        mod += ((a >> 16) & 0xf) << 4;
    *family = fam;
    *model = mod;
    *stepping = a & 0xf;
}
static int get_cpu_family(struct value *v) { int f, m, s; cpu_signature(&f, &m, &s); return set_int(v, f); }
static int get_cpu_model(struct value *v) { int f, m, s; cpu_signature(&f, &m, &s); return set_int(v, m); }
static int get_cpu_stepping(struct value *v) { int f, m, s; cpu_signature(&f, &m, &s); return set_int(v, s); }

#define FEATURE(name, flag)                                         \
    static int get_##name(struct value *v) { return set_int(v, has_feature(flag)); }
FEATURE(mmx, F_MMX)
FEATURE(sse, F_SSE)
FEATURE(sse2, F_SSE2)
FEATURE(sse3, F_SSE3)
FEATURE(ssse3, F_SSSE3)
FEATURE(sse4_1, F_SSE41)
FEATURE(sse4_2, F_SSE42)
FEATURE(aes, F_AES)
FEATURE(avx1_0, F_AVX)
FEATURE(avx2_0, F_AVX2)
FEATURE(fma, F_FMA)
FEATURE(f16c, F_F16C)
FEATURE(bmi1, F_BMI1)
FEATURE(bmi2, F_BMI2)
FEATURE(rdrand, F_RDRAND)
FEATURE(avx512f, F_AVX512F)
FEATURE(avx512cd, F_AVX512CD)
FEATURE(avx512dq, F_AVX512DQ)
FEATURE(avx512bw, F_AVX512BW)
FEATURE(avx512vl, F_AVX512VL)

struct entry {
    const char *name;
    int mib[3];
    int depth;
    int (*get)(struct value *);      /* NULL: a node, which holds others */
};

/* The numbered names have the numbers in the Mac's sysctl.h (CTL_KERN,
 * KERN_OSTYPE...); the others are given numbers from AUTO up, as a Mac
 * gives them numbers of its own when it starts. */
static const struct entry entries[] = {
    {"sysctl", {CTL_SYSCTL}, 1, NULL},
    {"sysctl.proc_translated", {CTL_SYSCTL, AUTO}, 2, get_zero},
    {"kern", {CTL_KERN}, 1, NULL},
    {"kern.ostype", {CTL_KERN, 1}, 2, get_ostype},
    {"kern.osrelease", {CTL_KERN, 2}, 2, get_osrelease},
    {"kern.version", {CTL_KERN, 4}, 2, get_version},
    {"kern.argmax", {CTL_KERN, 8}, 2, get_argmax},
    {"kern.hostname", {CTL_KERN, 10}, 2, get_hostname},
    {"kern.proc", {CTL_KERN, KERN_PROC}, 2, NULL},
    {"kern.proc.pid", {CTL_KERN, KERN_PROC, KERN_PROC_PID}, 3, NULL},
    {"kern.boottime", {CTL_KERN, 21}, 2, get_boottime},
    {"kern.maxfilesperproc", {CTL_KERN, 29}, 2, get_maxfilesperproc},
    {"kern.procargs2", {CTL_KERN, KERN_PROCARGS2}, 2, NULL},
    {"kern.osversion", {CTL_KERN, 65}, 2, get_osversion},
    {"kern.osproductversion", {CTL_KERN, AUTO}, 2, get_osproductversion},
    {"kern.memorystatus_level", {CTL_KERN, AUTO + 1}, 2, get_memorystatus_level},
    {"kern.hv_vmm_present", {CTL_KERN, AUTO + 2}, 2, get_hv_vmm_present},
    {"hw", {CTL_HW}, 1, NULL},
    {"hw.machine", {CTL_HW, 1}, 2, get_machine},
    {"hw.model", {CTL_HW, 2}, 2, get_model},
    {"hw.ncpu", {CTL_HW, 3}, 2, get_ncpu},
    {"hw.byteorder", {CTL_HW, 4}, 2, get_byteorder},
    {"hw.pagesize", {CTL_HW, 7}, 2, get_pagesize},
    {"hw.cachelinesize", {CTL_HW, 16}, 2, get_cacheline},
    {"hw.l1icachesize", {CTL_HW, 17}, 2, get_l1i},
    {"hw.l1dcachesize", {CTL_HW, 18}, 2, get_l1d},
    {"hw.l2cachesize", {CTL_HW, 20}, 2, get_l2},
    {"hw.l3cachesize", {CTL_HW, 22}, 2, get_l3},
    {"hw.memsize", {CTL_HW, 24}, 2, get_memsize},
    {"hw.activecpu", {CTL_HW, 25}, 2, get_activecpu},
    {"hw.physicalcpu", {CTL_HW, AUTO}, 2, get_physicalcpu},
    {"hw.physicalcpu_max", {CTL_HW, AUTO + 1}, 2, get_physicalcpu},
    {"hw.logicalcpu", {CTL_HW, AUTO + 2}, 2, get_activecpu},
    {"hw.logicalcpu_max", {CTL_HW, AUTO + 3}, 2, get_ncpu},
    {"hw.cpufrequency", {CTL_HW, AUTO + 4}, 2, get_cpufrequency},
    {"hw.cpufrequency_max", {CTL_HW, AUTO + 5}, 2, get_cpufrequency},
    {"hw.cpu64bit_capable", {CTL_HW, AUTO + 6}, 2, get_one},
    {"hw.optional", {CTL_HW, AUTO + 7}, 2, NULL},
    {"hw.optional.floatingpoint", {CTL_HW, AUTO + 7, 1}, 3, get_one},
    {"hw.optional.x86_64", {CTL_HW, AUTO + 7, 2}, 3, get_one},
    {"hw.optional.mmx", {CTL_HW, AUTO + 7, 3}, 3, get_mmx},
    {"hw.optional.sse", {CTL_HW, AUTO + 7, 4}, 3, get_sse},
    {"hw.optional.sse2", {CTL_HW, AUTO + 7, 5}, 3, get_sse2},
    {"hw.optional.sse3", {CTL_HW, AUTO + 7, 6}, 3, get_sse3},
    {"hw.optional.supplementalsse3", {CTL_HW, AUTO + 7, 7}, 3, get_ssse3},
    {"hw.optional.sse4_1", {CTL_HW, AUTO + 7, 8}, 3, get_sse4_1},
    {"hw.optional.sse4_2", {CTL_HW, AUTO + 7, 9}, 3, get_sse4_2},
    {"hw.optional.aes", {CTL_HW, AUTO + 7, 10}, 3, get_aes},
    {"hw.optional.avx1_0", {CTL_HW, AUTO + 7, 11}, 3, get_avx1_0},
    {"hw.optional.avx2_0", {CTL_HW, AUTO + 7, 12}, 3, get_avx2_0},
    {"hw.optional.fma", {CTL_HW, AUTO + 7, 13}, 3, get_fma},
    {"hw.optional.f16c", {CTL_HW, AUTO + 7, 14}, 3, get_f16c},
    {"hw.optional.bmi1", {CTL_HW, AUTO + 7, 15}, 3, get_bmi1},
    {"hw.optional.bmi2", {CTL_HW, AUTO + 7, 16}, 3, get_bmi2},
    {"hw.optional.rdrand", {CTL_HW, AUTO + 7, 17}, 3, get_rdrand},
    {"hw.optional.avx512f", {CTL_HW, AUTO + 7, 18}, 3, get_avx512f},
    {"hw.optional.avx512cd", {CTL_HW, AUTO + 7, 19}, 3, get_avx512cd},
    {"hw.optional.avx512dq", {CTL_HW, AUTO + 7, 20}, 3, get_avx512dq},
    {"hw.optional.avx512bw", {CTL_HW, AUTO + 7, 21}, 3, get_avx512bw},
    {"hw.optional.avx512vl", {CTL_HW, AUTO + 7, 22}, 3, get_avx512vl},
    {"vm", {CTL_VM}, 1, NULL},
    {"vm.swapusage", {CTL_VM, 5}, 2, get_swapusage},
    {"user", {CTL_USER}, 1, NULL},
    {"user.cs_path", {CTL_USER, 1}, 2, get_cs_path},
    {"machdep", {CTL_MACHDEP}, 1, NULL},
    {"machdep.cpu", {CTL_MACHDEP, AUTO}, 2, NULL},
    {"machdep.cpu.brand_string", {CTL_MACHDEP, AUTO, 1}, 3, get_brand},
    {"machdep.cpu.vendor", {CTL_MACHDEP, AUTO, 2}, 3, get_vendor},
    {"machdep.cpu.core_count", {CTL_MACHDEP, AUTO, 3}, 3, get_physicalcpu},
    {"machdep.cpu.thread_count", {CTL_MACHDEP, AUTO, 4}, 3, get_ncpu},
    {"machdep.cpu.features", {CTL_MACHDEP, AUTO, 5}, 3, get_cpu_features},
    {"machdep.cpu.extfeatures", {CTL_MACHDEP, AUTO, 6}, 3, get_cpu_extfeatures},
    {"machdep.cpu.leaf7_features", {CTL_MACHDEP, AUTO, 7}, 3, get_cpu_leaf7_features},
    {"machdep.cpu.family", {CTL_MACHDEP, AUTO, 8}, 3, get_cpu_family},
    {"machdep.cpu.model", {CTL_MACHDEP, AUTO, 9}, 3, get_cpu_model},
    {"machdep.cpu.stepping", {CTL_MACHDEP, AUTO, 10}, 3, get_cpu_stepping},
    {NULL, {0}, 0, NULL},
};

static const struct entry *by_mib(const int *mib, unsigned len)
{
    for (const struct entry *e = entries; e->name; e++) {
        if ((unsigned)e->depth != len)
            continue;
        int same = 1;
        for (int i = 0; i < e->depth && same; i++)
            same = e->mib[i] == mib[i];
        if (same)
            return e;
    }
    return NULL;
}

static const struct entry *by_name(const char *name)
{
    if (!name)
        return NULL;
    for (const struct entry *e = entries; e->name; e++)
        if (!strcmp(e->name, name))
            return e;
    return NULL;
}

/* Copies a value out by the documented rules; 0 or an errno. */
static int copy_out(const void *data, size_t size, void *old, size_t *oldlen)
{
    if (!oldlen)
        return 0;
    if (!old) {
        *oldlen = size;
        return 0;
    }
    if (*oldlen < size) {
        memcpy(old, data, *oldlen);
        return ENOMEM;
    }
    memcpy(old, data, size);
    *oldlen = size;
    return 0;
}

static int read_value(const struct entry *e, void *old, size_t *oldlen)
{
    struct value v;
    memset(&v, 0, sizeof v);
    int rc = e->get(&v);
    if (rc)
        return rc;
    /* a 64-bit number read into exactly 4 bytes, when it fits */
    if (v.type == T_QUAD && old && oldlen && *oldlen == 4 && v.u.q >= INT32_MIN && v.u.q <= UINT32_MAX) {
        uint32_t small = (uint32_t)v.u.q;
        memcpy(old, &small, 4);
        return 0;
    }
    return copy_out(v.u.raw, v.size, old, oldlen);
}

/* sysctl {0, 3}: a name's numbers, the way sysctlnametomib asks for them. */
static int name_to_oid(const void *new, size_t newlen, void *old, size_t *oldlen)
{
    char name[256];
    if (!new || newlen == 0 || newlen >= sizeof name)
        return ENOENT;
    memcpy(name, new, newlen);
    name[newlen] = 0;
    const struct entry *e = by_name(name);
    if (!e)
        return ENOENT;
    return copy_out(e->mib, (size_t)e->depth * sizeof(int), old, oldlen);
}

static int do_sysctl(const int *mib, unsigned len, void *old, size_t *oldlen, const void *new, size_t newlen)
{
    if (!mib || len < 2 || len > 12)
        return EINVAL;
    if (mib[0] == CTL_SYSCTL && mib[1] == 3)
        return name_to_oid(new, newlen, old, oldlen);
    if (mib[0] == CTL_KERN && mib[1] == KERN_PROC) {
        /* only KERN_PROC_PID; listing processes (KERN_PROC_ALL, by user...) isn't served */
        if (len != 4 || mib[2] != KERN_PROC_PID)
            return len >= 3 && mib[2] != KERN_PROC_PID && mib[2] >= 0 && mib[2] <= 7 ? ENOTSUP : EINVAL;
        if (new)
            return EPERM;
        struct mac_kinfo_proc k;
        if (!process_info(mib[3], &k)) {
            if (oldlen)
                *oldlen = 0; /* no such process: nothing, and no error */
            return 0;
        }
        return copy_out(&k, sizeof k, old, oldlen);
    }
    if (mib[0] == CTL_KERN && mib[1] == KERN_PROCARGS2) {
        if (len != 3)
            return EINVAL;
        if (mib[2] != getpid())
            return EINVAL; /* only this process's own */
        static unsigned char args[1 << 18];
        size_t n = process_arguments(args, sizeof args);
        return n ? copy_out(args, n, old, oldlen) : ENOMEM;
    }
    if (mib[0] == 4 && mib[1] == 17) {
        /* CTL_NET, PF_ROUTE: {.., 0, family, what, index}. The interface
         * list (NET_RT_IFLIST) is served; the second form (NET_RT_IFLIST2,
         * with multicast memberships) answers with nothing; the routing
         * table itself (NET_RT_DUMP, NET_RT_FLAGS) isn't served. */
        if (len != 6 || mib[2] != 0)
            return EINVAL;
        if (new)
            return EPERM;
        if (mib[4] == 6) {
            if (oldlen)
                *oldlen = 0;
            return 0;
        }
        if (mib[4] != 3)
            return ENOTSUP;
        unsigned char *buf;
        size_t n;
        if (ferry_route_iflist(mib[3], mib[5], &buf, &n) < 0)
            return errno ? errno : ENOMEM;
        int rc = copy_out(buf, n, old, oldlen);
        free(buf);
        return rc;
    }
    const struct entry *e = by_mib(mib, len);
    if (!e)
        return ENOENT;
    if (!e->get)
        return EISDIR;
    if (new)
        return EPERM;
    return read_value(e, old, oldlen);
}

static int mac_sysctl(int *mib, unsigned len, void *old, size_t *oldlen, void *new, size_t newlen)
{
    int rc = do_sysctl(mib, len, old, oldlen, new, newlen);
    if (rc) {
        errno = rc;
        return -1;
    }
    return 0;
}

static int mac_sysctlbyname(const char *name, void *old, size_t *oldlen, void *new, size_t newlen)
{
    const struct entry *e = by_name(name);
    if (!e) {
        if (getenv("FERRY_VERBOSE"))
            fprintf(stderr, "ferry: sysctlbyname(\"%s\"): no such name here\n", name ? name : "");
        errno = ENOENT;
        return -1;
    }
    return mac_sysctl((int *)e->mib, (unsigned)e->depth, old, oldlen, new, newlen);
}

static int mac_sysctlnametomib(const char *name, int *mib, size_t *count)
{
    const struct entry *e = by_name(name);
    if (!e) {
        errno = ENOENT;
        return -1;
    }
    if (!count) {
        errno = EINVAL;
        return -1;
    }
    /* with no array, the count asked for is only how long the name's numbers
     * are, as the {0, 3} lookup answers a NULL buffer (freemac 1.NEXT: .NET's
     * GC asks for kern.memorystatus_level's length this way) */
    if (mib && *count < (size_t)e->depth) {
        errno = ENOMEM;
        return -1;
    }
    if (mib)
        memcpy(mib, e->mib, (size_t)e->depth * sizeof(int));
    *count = (size_t)e->depth;
    return 0;
}

/* ---- libproc ---------------------------------------------------------------------- */

#define PROC_PIDPATHINFO_SIZE 1024 /* MAXPATHLEN */

/* The program a process runs, with links resolved. This one's is the Mac
 * program, not Ferry. */
static int mac_proc_pidpath(int pid, void *buffer, uint32_t size)
{
    char path[PATH_MAX];
    if (!buffer || size < PROC_PIDPATHINFO_SIZE) {
        errno = EINVAL;
        return 0;
    }
    if (pid == getpid() && ferry_program_path()[0]) {
        if (!realpath(ferry_program_path(), path))
            snprintf(path, sizeof path, "%s", ferry_program_path());
    } else {
        char link[64];
        snprintf(link, sizeof link, "/proc/%d/exe", pid);
        ssize_t n = readlink(link, path, sizeof path - 1);
        if (n < 0) {
            if (errno == ENOENT)
                errno = ESRCH;
            return 0;
        }
        path[n] = 0;
    }
    size_t len = strlen(path);
    if (len >= size) {
        errno = ENOMEM;
        return 0;
    }
    memcpy(buffer, path, len + 1);
    return (int)len;
}

/* The file mapped at an address of a process's memory, from its maps
 * (ImHex names the regions of a process it shows, freemac 1.381). */
static int mac_proc_regionfilename(int pid, uint64_t address, void *buffer, uint32_t size)
{
    char maps[64], line[PATH_MAX + 128];
    if (!buffer || !size) {
        errno = EINVAL;
        return 0;
    }
    snprintf(maps, sizeof maps, "/proc/%d/maps", pid);
    FILE *f = fopen(maps, "re");
    if (!f) {
        errno = errno == ENOENT ? ESRCH : errno;
        return 0;
    }
    int len = 0;
    while (fgets(line, sizeof line, f)) {
        unsigned long long lo, hi;
        int at = 0;
        if (sscanf(line, "%llx-%llx %*s %*s %*s %*s %n", &lo, &hi, &at) < 2 || !at)
            continue;
        if (address < lo || address >= hi)
            continue;
        char *path = line + at;
        path[strcspn(path, "\n")] = 0;
        if (path[0] == '/') {
            size_t n = strlen(path);
            if (n >= size)
                n = size - 1;
            memcpy(buffer, path, n);
            ((char *)buffer)[n] = 0;
            len = (int)n;
        }
        break;
    }
    fclose(f);
    return len;
}

/* A process's name, as Activity Monitor shows it. */
static int mac_proc_name(int pid, void *buffer, uint32_t size)
{
    char name[64];
    if (!buffer || !size) {
        errno = EINVAL;
        return 0;
    }
    if (pid == getpid() && ferry_program_path()[0]) {
        const char *slash = strrchr(ferry_program_path(), '/');
        snprintf(name, sizeof name, "%.32s", slash ? slash + 1 : ferry_program_path());
    } else {
        char path[64];
        snprintf(path, sizeof path, "/proc/%d/comm", pid);
        if (read_text(path, name, sizeof name) <= 0) {
            errno = ESRCH;
            return 0;
        }
        name[strcspn(name, "\n")] = 0;
    }
    snprintf(buffer, size, "%s", name);
    return (int)strlen(buffer);
}

/* What Linux's /proc says about one process: its parent, group, terminal,
 * state, threads, times, sizes and owners (freemac 1.268). */
struct proc_facts {
    int pid, ppid, pgid, tty, tpgid, nice, threads;
    char state, comm[64];
    uint64_t utime_ns, stime_ns, start_s, start_us, vsize, rss, minflt, majflt;
    unsigned uid, euid, suid, gid, egid, sgid;
};

static int proc_facts(int pid, struct proc_facts *f)
{
    char path[64], text[1024];
    memset(f, 0, sizeof *f);
    snprintf(path, sizeof path, "/proc/%d/stat", pid);
    if (read_text(path, text, sizeof text) <= 0)
        return -1;
    char *open = strchr(text, '('), *close = strrchr(text, ')');
    if (!open || !close)
        return -1;
    snprintf(f->comm, sizeof f->comm, "%.*s", (int)(close - open - 1), open + 1);
    unsigned long long utime = 0, stime = 0, start = 0, vsize = 0, minflt = 0, majflt = 0;
    long rss = 0, nice = 0, threads = 0;
    if (sscanf(close + 2, "%c %d %d %*d %d %d %*u %llu %*u %llu %*u %llu %llu %*d %*d %*d %ld %ld %*d %llu %llu %ld",
               &f->state, &f->ppid, &f->pgid, &f->tty, &f->tpgid, &minflt, &majflt, &utime, &stime, &nice, &threads,
               &start, &vsize, &rss) < 14)
        return -1;
    long hz = sysconf(_SC_CLK_TCK);
    if (hz <= 0)
        hz = 100;
    f->pid = pid;
    f->nice = (int)nice;
    f->threads = (int)threads;
    f->minflt = minflt;
    f->majflt = majflt;
    f->utime_ns = utime * (1000000000ull / (uint64_t)hz);
    f->stime_ns = stime * (1000000000ull / (uint64_t)hz);
    f->vsize = vsize;
    f->rss = (uint64_t)rss * (uint64_t)sysconf(_SC_PAGESIZE);
    /* the start is counted in clock ticks since boot */
    double up = 0;
    char ut[64];
    if (read_text("/proc/uptime", ut, sizeof ut) > 0)
        up = strtod(ut, NULL);
    double started = (double)time(NULL) - up + (double)start / (double)hz;
    f->start_s = (uint64_t)started;
    f->start_us = (uint64_t)((started - (double)f->start_s) * 1e6);
    snprintf(path, sizeof path, "/proc/%d/status", pid);
    char status[4096];
    if (read_text(path, status, sizeof status) > 0) {
        char *u = strstr(status, "\nUid:"), *g = strstr(status, "\nGid:");
        if (u)
            sscanf(u + 5, "%u %u %u", &f->uid, &f->euid, &f->suid);
        if (g)
            sscanf(g + 5, "%u %u %u", &f->gid, &f->egid, &f->sgid);
    }
    return 0;
}

#define MAC_PROC_ALL_PIDS 1
#define MAC_PROC_PGRP_ONLY 2
#define MAC_PROC_TTY_ONLY 3
#define MAC_PROC_UID_ONLY 4
#define MAC_PROC_RUID_ONLY 5
#define MAC_PROC_PPID_ONLY 6

/* The processes of one kind, as process ids: the room needed in bytes when
 * buffer is NULL, else the bytes filled (libproc). */
static int mac_proc_listpids(uint32_t type, uint32_t typeinfo, void *buffer, int size)
{
    DIR *d = opendir("/proc");
    if (!d) {
        errno = ENOENT;
        return -1;
    }
    int n = 0, cap = buffer && size > 0 ? size / (int)sizeof(int) : 0;
    for (struct dirent *e; (e = readdir(d));) {
        if (!isdigit((unsigned char)e->d_name[0]))
            continue;
        int pid = atoi(e->d_name);
        if (type != MAC_PROC_ALL_PIDS) {
            struct proc_facts f;
            if (proc_facts(pid, &f) < 0)
                continue;
            unsigned have = type == MAC_PROC_PGRP_ONLY ? (unsigned)f.pgid
                          : type == MAC_PROC_TTY_ONLY  ? (unsigned)f.tty
                          : type == MAC_PROC_UID_ONLY  ? f.euid
                          : type == MAC_PROC_RUID_ONLY ? f.uid
                          : type == MAC_PROC_PPID_ONLY ? (unsigned)f.ppid
                                                       : ~typeinfo;
            if (have != typeinfo)
                continue;
        }
        if (buffer) {
            if (n >= cap)
                break;
            ((int *)buffer)[n] = pid;
        }
        n++;
    }
    closedir(d);
    /* with no buffer, room for a few more that may start meanwhile */
    return buffer ? n * (int)sizeof(int) : (n + 20) * (int)sizeof(int);
}

static int mac_proc_listallpids(void *buffer, int size)
{
    int bytes = mac_proc_listpids(MAC_PROC_ALL_PIDS, 0, buffer, size);
    return bytes < 0 ? -1 : bytes / (int)sizeof(int);
}

/* The structures of <sys/proc_info.h>, as published there. */
struct mac_proc_bsdinfo {
    uint32_t pbi_flags, pbi_status, pbi_xstatus, pbi_pid, pbi_ppid;
    uint32_t pbi_uid, pbi_gid, pbi_ruid, pbi_rgid, pbi_svuid, pbi_svgid, rfu_1;
    char pbi_comm[16], pbi_name[32];
    uint32_t pbi_nfiles, pbi_pgid, pbi_pjobc, e_tdev, e_tpgid;
    int32_t pbi_nice;
    uint64_t pbi_start_tvsec, pbi_start_tvusec;
};
struct mac_proc_taskinfo {
    uint64_t pti_virtual_size, pti_resident_size, pti_total_user, pti_total_system, pti_threads_user, pti_threads_system;
    int32_t pti_policy, pti_faults, pti_pageins, pti_cow_faults, pti_messages_sent, pti_messages_received;
    int32_t pti_syscalls_mach, pti_syscalls_unix, pti_csw, pti_threadnum, pti_numrunning, pti_priority;
};
struct mac_proc_bsdshortinfo {
    uint32_t pbsi_pid, pbsi_ppid, pbsi_pgid, pbsi_status;
    char pbsi_comm[16];
    uint32_t pbsi_flags, pbsi_uid, pbsi_gid, pbsi_ruid, pbsi_rgid, pbsi_svuid, pbsi_svgid, pbsi_rfu;
};
struct mac_vnode_info_path {
    char vip_vi[152]; /* struct vnode_info: left zero */
    char vip_path[1024];
};
_Static_assert(sizeof(struct mac_proc_bsdinfo) == 136, "proc_bsdinfo");
_Static_assert(sizeof(struct mac_proc_taskinfo) == 96, "proc_taskinfo");
_Static_assert(sizeof(struct mac_proc_bsdshortinfo) == 64, "proc_bsdshortinfo");
_Static_assert(sizeof(struct mac_vnode_info_path) == 1176, "vnode_info_path");

#define MAC_PROC_PIDTASKALLINFO 2
#define MAC_PROC_PIDTBSDINFO 3
#define MAC_PROC_PIDTASKINFO 4
#define MAC_PROC_PIDVNODEPATHINFO 9
#define MAC_PROC_PIDT_SHORTBSDINFO 13

static uint32_t mac_status(char state)
{
    switch (state) {
    case 'R':
        return 2; /* SRUN */
    case 'T':
    case 't':
        return 4; /* SSTOP */
    case 'Z':
    case 'X':
        return 5; /* SZOMB */
    default:
        return 3; /* SSLEEP */
    }
}

static void fill_bsdinfo(const struct proc_facts *f, struct mac_proc_bsdinfo *b)
{
    memset(b, 0, sizeof *b);
    b->pbi_status = mac_status(f->state);
    b->pbi_pid = (uint32_t)f->pid;
    b->pbi_ppid = (uint32_t)f->ppid;
    b->pbi_uid = f->euid;
    b->pbi_gid = f->egid;
    b->pbi_ruid = f->uid;
    b->pbi_rgid = f->gid;
    b->pbi_svuid = f->suid;
    b->pbi_svgid = f->sgid;
    const char *name = f->comm;
    if (f->pid == getpid() && ferry_program_path()[0]) {
        const char *slash = strrchr(ferry_program_path(), '/');
        name = slash ? slash + 1 : ferry_program_path();
    }
    snprintf(b->pbi_comm, sizeof b->pbi_comm, "%s", name);
    snprintf(b->pbi_name, sizeof b->pbi_name, "%s", name);
    b->pbi_pgid = (uint32_t)f->pgid;
    b->e_tdev = (uint32_t)f->tty;
    b->e_tpgid = (uint32_t)f->tpgid;
    b->pbi_nice = f->nice;
    b->pbi_start_tvsec = f->start_s;
    b->pbi_start_tvusec = f->start_us;
    char path[64];
    snprintf(path, sizeof path, "/proc/%d/fd", f->pid);
    DIR *d = opendir(path);
    for (struct dirent *e; d && (e = readdir(d));)
        b->pbi_nfiles += e->d_name[0] != '.';
    if (d)
        closedir(d);
}

static void fill_taskinfo(const struct proc_facts *f, struct mac_proc_taskinfo *t)
{
    memset(t, 0, sizeof *t);
    t->pti_virtual_size = f->vsize;
    t->pti_resident_size = f->rss;
    t->pti_total_user = f->utime_ns;
    t->pti_total_system = f->stime_ns;
    t->pti_faults = (int32_t)(f->minflt + f->majflt);
    t->pti_pageins = (int32_t)f->majflt;
    t->pti_threadnum = f->threads;
    t->pti_numrunning = f->state == 'R';
    t->pti_priority = 31 - f->nice;
}

/* What libproc's proc_pidinfo reports about a process, for the flavours
 * process lists ask for: the bytes filled, or 0 with errno set. */
static int mac_proc_pidinfo(int pid, int flavor, uint64_t arg, void *buffer, int size)
{
    (void)arg;
    struct proc_facts f;
    int need = flavor == MAC_PROC_PIDTASKALLINFO    ? (int)(sizeof(struct mac_proc_bsdinfo) + sizeof(struct mac_proc_taskinfo))
             : flavor == MAC_PROC_PIDTBSDINFO       ? (int)sizeof(struct mac_proc_bsdinfo)
             : flavor == MAC_PROC_PIDTASKINFO       ? (int)sizeof(struct mac_proc_taskinfo)
             : flavor == MAC_PROC_PIDVNODEPATHINFO  ? (int)(2 * sizeof(struct mac_vnode_info_path))
             : flavor == MAC_PROC_PIDT_SHORTBSDINFO ? (int)sizeof(struct mac_proc_bsdshortinfo)
                                                    : 0;
    if (!need) {
        errno = ENOTSUP;
        return 0;
    }
    if (!buffer || size < need) {
        errno = ENOMEM;
        return 0;
    }
    if (proc_facts(pid, &f) < 0) {
        errno = ESRCH;
        return 0;
    }
    char *out = buffer;
    switch (flavor) {
    case MAC_PROC_PIDTASKALLINFO:
        fill_bsdinfo(&f, (struct mac_proc_bsdinfo *)out);
        fill_taskinfo(&f, (struct mac_proc_taskinfo *)(out + sizeof(struct mac_proc_bsdinfo)));
        break;
    case MAC_PROC_PIDTBSDINFO:
        fill_bsdinfo(&f, (struct mac_proc_bsdinfo *)out);
        break;
    case MAC_PROC_PIDTASKINFO:
        fill_taskinfo(&f, (struct mac_proc_taskinfo *)out);
        break;
    case MAC_PROC_PIDT_SHORTBSDINFO: {
        struct mac_proc_bsdinfo b;
        fill_bsdinfo(&f, &b);
        struct mac_proc_bsdshortinfo *s = (struct mac_proc_bsdshortinfo *)out;
        memset(s, 0, sizeof *s);
        s->pbsi_pid = b.pbi_pid;
        s->pbsi_ppid = b.pbi_ppid;
        s->pbsi_pgid = b.pbi_pgid;
        s->pbsi_status = b.pbi_status;
        memcpy(s->pbsi_comm, b.pbi_comm, sizeof s->pbsi_comm);
        s->pbsi_uid = b.pbi_uid;
        s->pbsi_gid = b.pbi_gid;
        s->pbsi_ruid = b.pbi_ruid;
        s->pbsi_rgid = b.pbi_rgid;
        s->pbsi_svuid = b.pbi_svuid;
        s->pbsi_svgid = b.pbi_svgid;
        break;
    }
    case MAC_PROC_PIDVNODEPATHINFO: {
        struct mac_vnode_info_path *v = (struct mac_vnode_info_path *)out;
        memset(v, 0, 2 * sizeof *v);
        char link[64];
        snprintf(link, sizeof link, "/proc/%d/cwd", pid);
        ssize_t n = readlink(link, v[0].vip_path, sizeof v[0].vip_path - 1);
        if (n > 0)
            v[0].vip_path[n] = 0;
        strcpy(v[1].vip_path, "/");
        break;
    }
    }
    return need;
}

/* ---- Mach: memory and processor figures ------------------------------------------------
 * Programs ask for the memory figures through the host port and their own
 * task port. Ferry hands out fixed numbers for those ports; only the
 * calls below accept them. Linux's /proc/meminfo answers: free, active and
 * inactive pages as Linux counts them, wired as the kernel's own memory
 * and memory that can't be paged out, file-backed and anonymous pages as
 * external and internal. */

typedef uint32_t mac_port_t;
#define MAC_HOST_PORT 0x203u
#define MAC_TASK_PORT 0x103u
#define KERN_SUCCESS 0
#define KERN_INVALID_ARGUMENT 4
#define KERN_FAILURE 5
#define HOST_BASIC_INFO 1
#define HOST_VM_INFO 2
#define HOST_CPU_LOAD_INFO 3
#define HOST_VM_INFO64 4
#define MACH_TASK_BASIC_INFO 20

static mac_port_t mach_task_self_ = MAC_TASK_PORT;
/* an Intel Mac's page size, which programs read as vm_page_size */
static uintptr_t mac_vm_page_size = 4096, mac_vm_page_mask = 4095;
static int mac_vm_page_shift = 12;

static mac_port_t mac_mach_host_self(void) { return MAC_HOST_PORT; }
static mac_port_t mac_mach_task_self(void) { return MAC_TASK_PORT; }

static int mac_host_page_size(mac_port_t host, uintptr_t *size)
{
    if (host != MAC_HOST_PORT || !size)
        return KERN_INVALID_ARGUMENT;
    *size = (uintptr_t)sysconf(_SC_PAGESIZE);
    return KERN_SUCCESS;
}

struct meminfo { unsigned long long total, free, active, inactive, active_file, inactive_file, active_anon,
                 inactive_anon, unevictable, kernel_stack, page_tables, sunreclaim; };

static void read_meminfo(struct meminfo *m)
{
    memset(m, 0, sizeof *m);
    char text[8192];
    if (read_text("/proc/meminfo", text, sizeof text) <= 0)
        return;
    static const struct { const char *key; size_t off; } keys[] = {
        {"MemTotal:", offsetof(struct meminfo, total)},
        {"MemFree:", offsetof(struct meminfo, free)},
        {"Active:", offsetof(struct meminfo, active)},
        {"Inactive:", offsetof(struct meminfo, inactive)},
        {"Active(file):", offsetof(struct meminfo, active_file)},
        {"Inactive(file):", offsetof(struct meminfo, inactive_file)},
        {"Active(anon):", offsetof(struct meminfo, active_anon)},
        {"Inactive(anon):", offsetof(struct meminfo, inactive_anon)},
        {"Unevictable:", offsetof(struct meminfo, unevictable)},
        {"KernelStack:", offsetof(struct meminfo, kernel_stack)},
        {"PageTables:", offsetof(struct meminfo, page_tables)},
        {"SUnreclaim:", offsetof(struct meminfo, sunreclaim)},
    };
    for (char *line = text; line && *line;) {
        for (size_t k = 0; k < sizeof keys / sizeof keys[0]; k++)
            if (!strncmp(line, keys[k].key, strlen(keys[k].key)))
                *(unsigned long long *)((char *)m + keys[k].off) = strtoull(line + strlen(keys[k].key), NULL, 10);
        line = strchr(line, '\n');
        if (line)
            line++;
    }
}

static unsigned long long vmstat(const char *key)
{
    char text[16384];
    if (read_text("/proc/vmstat", text, sizeof text) <= 0)
        return 0;
    size_t n = strlen(key);
    for (char *line = text; line && *line;) {
        if (!strncmp(line, key, n) && line[n] == ' ')
            return strtoull(line + n + 1, NULL, 10);
        line = strchr(line, '\n');
        if (line)
            line++;
    }
    return 0;
}

struct mac_vm_statistics64 {
    uint32_t free_count, active_count, inactive_count, wire_count;
    uint64_t zero_fill_count, reactivations, pageins, pageouts, faults, cow_faults, lookups, hits, purges;
    uint32_t purgeable_count, speculative_count;
    uint64_t decompressions, compressions, swapins, swapouts;
    uint32_t compressor_page_count, throttled_count, external_page_count, internal_page_count;
    uint64_t total_uncompressed_pages_in_compressor;
} __attribute__((aligned(8)));
_Static_assert(sizeof(struct mac_vm_statistics64) == 152, "vm_statistics64");

struct mac_vm_statistics {
    uint32_t free_count, active_count, inactive_count, wire_count, zero_fill_count, reactivations, pageins,
        pageouts, faults, cow_faults, lookups, hits, purgeable_count, purges, speculative_count;
};

struct mac_host_basic_info {
    int32_t max_cpus, avail_cpus;
    uint32_t memory_size;
    int32_t cpu_type, cpu_subtype, cpu_threadtype;
    int32_t physical_cpu, physical_cpu_max, logical_cpu, logical_cpu_max;
    uint64_t max_mem;
} __attribute__((packed, aligned(4)));
_Static_assert(sizeof(struct mac_host_basic_info) == 48, "host_basic_info");

static void vm_figures(struct mac_vm_statistics64 *s)
{
    struct meminfo m;
    read_meminfo(&m);
    unsigned long long kb_per_page = (unsigned long long)sysconf(_SC_PAGESIZE) / 1024;
    if (!kb_per_page)
        kb_per_page = 4;
    memset(s, 0, sizeof *s);
    s->free_count = (uint32_t)(m.free / kb_per_page);
    s->active_count = (uint32_t)(m.active / kb_per_page);
    s->inactive_count = (uint32_t)(m.inactive / kb_per_page);
    s->wire_count = (uint32_t)((m.unevictable + m.kernel_stack + m.page_tables + m.sunreclaim) / kb_per_page);
    s->external_page_count = (uint32_t)((m.active_file + m.inactive_file) / kb_per_page);
    s->internal_page_count = (uint32_t)((m.active_anon + m.inactive_anon) / kb_per_page);
    s->faults = vmstat("pgfault");
    s->pageins = vmstat("pgmajfault");
    s->pageouts = vmstat("pswpout");
    s->swapins = vmstat("pswpin");
    s->swapouts = vmstat("pswpout");
}

static int mac_host_statistics64(mac_port_t host, int flavor, int32_t *info, uint32_t *count)
{
    if (host != MAC_HOST_PORT || !info || !count)
        return KERN_INVALID_ARGUMENT;
    if (flavor == HOST_VM_INFO64) {
        uint32_t need = sizeof(struct mac_vm_statistics64) / 4;
        if (*count < need)
            return KERN_FAILURE;
        struct mac_vm_statistics64 s;
        vm_figures(&s);
        memcpy(info, &s, sizeof s);
        *count = need;
        return KERN_SUCCESS;
    }
    return KERN_INVALID_ARGUMENT;
}

static int mac_host_statistics(mac_port_t host, int flavor, int32_t *info, uint32_t *count)
{
    if (host != MAC_HOST_PORT || !info || !count)
        return KERN_INVALID_ARGUMENT;
    if (flavor == HOST_VM_INFO) {
        uint32_t need = sizeof(struct mac_vm_statistics) / 4;
        if (*count < need)
            return KERN_FAILURE;
        struct mac_vm_statistics64 s;
        vm_figures(&s);
        struct mac_vm_statistics o = {s.free_count, s.active_count, s.inactive_count, s.wire_count,
                                      (uint32_t)s.zero_fill_count, (uint32_t)s.reactivations, (uint32_t)s.pageins,
                                      (uint32_t)s.pageouts, (uint32_t)s.faults, (uint32_t)s.cow_faults,
                                      (uint32_t)s.lookups, (uint32_t)s.hits, s.purgeable_count, (uint32_t)s.purges,
                                      s.speculative_count};
        memcpy(info, &o, sizeof o);
        *count = need;
        return KERN_SUCCESS;
    }
    if (flavor == HOST_CPU_LOAD_INFO) {
        /* user, system, idle and nice ticks of all processors together */
        if (*count < 4)
            return KERN_FAILURE;
        char text[512];
        unsigned long long user = 0, nice = 0, sys = 0, idle = 0;
        if (read_text("/proc/stat", text, sizeof text) > 0)
            sscanf(text, "cpu %llu %llu %llu %llu", &user, &nice, &sys, &idle);
        uint32_t ticks[4] = {(uint32_t)user, (uint32_t)sys, (uint32_t)idle, (uint32_t)nice};
        memcpy(info, ticks, sizeof ticks);
        *count = 4;
        return KERN_SUCCESS;
    }
    if (flavor == HOST_VM_INFO64)
        return mac_host_statistics64(host, flavor, info, count);
    return KERN_INVALID_ARGUMENT;
}

static int mac_host_info(mac_port_t host, int flavor, int32_t *info, uint32_t *count)
{
    if (host != MAC_HOST_PORT || !info || !count || flavor != HOST_BASIC_INFO)
        return KERN_INVALID_ARGUMENT;
    uint32_t need = sizeof(struct mac_host_basic_info) / 4;
    if (*count < need)
        return KERN_FAILURE;
    int64_t mem = memory_size();
    struct mac_host_basic_info b = {
        (int32_t)logical_configured(), (int32_t)logical_online(), (uint32_t)(mem > UINT32_MAX ? 0x80000000u : mem),
        0x01000007 /* CPU_TYPE_X86_64 */, 8 /* CPU_SUBTYPE_X86_64_H */, 0, (int32_t)physical_cores(),
        (int32_t)physical_cores(), (int32_t)logical_online(), (int32_t)logical_configured(), (uint64_t)mem};
    memcpy(info, &b, sizeof b);
    *count = need;
    return KERN_SUCCESS;
}

/* MACH_TASK_BASIC_INFO for the program's own task: its size, how much is
 * in memory (now and at most), and the processor time it has used. */
struct mac_task_basic_info {
    uint64_t virtual_size, resident_size, resident_size_max;
    int32_t user_seconds, user_microseconds, system_seconds, system_microseconds;
    int32_t policy, suspend_count;
} __attribute__((packed, aligned(4)));
_Static_assert(sizeof(struct mac_task_basic_info) == 48, "mach_task_basic_info");

/* TASK_BASIC_INFO_64: the same figures in the older order, its processor
 * time only that of threads that have ended; TASK_THREAD_TIMES_INFO: that
 * of the running threads. A Mac program adds the two to get the total. */
#define MAC_TASK_THREAD_TIMES_INFO 3
#define MAC_TASK_BASIC_INFO_64 5
struct mac_task_basic_info_64 {
    int32_t suspend_count;
    uint64_t virtual_size, resident_size;
    int32_t user_seconds, user_microseconds, system_seconds, system_microseconds;
    int32_t policy;
} __attribute__((packed, aligned(4)));
_Static_assert(sizeof(struct mac_task_basic_info_64) == 40, "task_basic_info_64");

/* The processor time of the threads running now, from each one's
 * /proc/self/task/N/stat, in microseconds. */
static void running_threads_time(long long *user_us, long long *system_us)
{
    *user_us = *system_us = 0;
    long tick = sysconf(_SC_CLK_TCK);
    if (tick <= 0)
        tick = 100;
    DIR *d = opendir("/proc/self/task");
    for (struct dirent *e; d && (e = readdir(d));) {
        if (e->d_name[0] == '.')
            continue;
        char path[64], text[1024];
        snprintf(path, sizeof path, "/proc/self/task/%.20s/stat", e->d_name);
        if (read_text(path, text, sizeof text) <= 0)
            continue;
        char *p = strrchr(text, ')'); /* the name may hold spaces */
        unsigned long long ut = 0, st = 0;
        /* after the name: state, then fields 4 to 13, then utime and stime */
        if (p && sscanf(p + 1, " %*c %*d %*d %*d %*d %*d %*u %*u %*u %*u %*u %llu %llu", &ut, &st) == 2) {
            *user_us += (long long)(ut * 1000000ull / (unsigned long long)tick);
            *system_us += (long long)(st * 1000000ull / (unsigned long long)tick);
        }
    }
    if (d)
        closedir(d);
}

/* What TASK_DYLD_INFO points at (freemac 1.NEXT, JabRef): dyld's public
 * record of the process's images, in its version 2 layout from the
 * <mach-o/dyld_images.h> documentation. Ferry keeps no list here, so the
 * count is 0; what programs ask of it is whether libSystem has started,
 * as WebKit does before it trusts its threads, and it has. */
static struct {
    uint32_t version, info_array_count;
    const void *info_array, *notification;
    uint8_t process_detached_from_shared_region, libsystem_initialized;
    const void *dyld_image_load_address;
} all_image_infos = {2, 0, NULL, NULL, 0, 1, NULL};
#define MAC_TASK_DYLD_INFO 17

static int mac_task_info(mac_port_t task, int flavor, int32_t *info, uint32_t *count)
{
    if (task != MAC_TASK_PORT || !info || !count)
        return KERN_INVALID_ARGUMENT;
    if (flavor == MAC_TASK_DYLD_INFO) {
        if (*count < 5)
            return KERN_FAILURE;
        uint64_t addr = (uint64_t)(uintptr_t)&all_image_infos, size = sizeof all_image_infos;
        int32_t format = 1; /* TASK_DYLD_ALL_IMAGE_INFO_64 */
        memcpy(info, &addr, 8);
        memcpy(info + 2, &size, 8);
        memcpy(info + 4, &format, 4);
        *count = 5;
        return KERN_SUCCESS;
    }
    if (flavor == MAC_TASK_THREAD_TIMES_INFO || flavor == MAC_TASK_BASIC_INFO_64) {
        long long ru = 0, rs = 0, lu, ls;
        struct rusage r;
        if (getrusage(RUSAGE_SELF, &r) == 0) {
            ru = (long long)r.ru_utime.tv_sec * 1000000 + r.ru_utime.tv_usec;
            rs = (long long)r.ru_stime.tv_sec * 1000000 + r.ru_stime.tv_usec;
        }
        running_threads_time(&lu, &ls);
        if (lu > ru)
            lu = ru;
        if (ls > rs)
            ls = rs;
        if (flavor == MAC_TASK_THREAD_TIMES_INFO) {
            if (*count < 4)
                return KERN_FAILURE;
            int32_t t[4] = {(int32_t)(lu / 1000000), (int32_t)(lu % 1000000), (int32_t)(ls / 1000000),
                            (int32_t)(ls % 1000000)};
            memcpy(info, t, sizeof t);
            *count = 4;
            return KERN_SUCCESS;
        }
        uint32_t need = sizeof(struct mac_task_basic_info_64) / 4;
        if (*count < need)
            return KERN_FAILURE;
        struct mac_task_basic_info_64 b;
        memset(&b, 0, sizeof b);
        char text[256];
        unsigned long long pages = 0, resident = 0;
        if (read_text("/proc/self/statm", text, sizeof text) > 0)
            sscanf(text, "%llu %llu", &pages, &resident);
        long page = sysconf(_SC_PAGESIZE);
        b.virtual_size = pages * (unsigned long long)page;
        b.resident_size = resident * (unsigned long long)page;
        long long du = ru - lu, ds = rs - ls; /* the threads that have ended */
        b.user_seconds = (int32_t)(du / 1000000);
        b.user_microseconds = (int32_t)(du % 1000000);
        b.system_seconds = (int32_t)(ds / 1000000);
        b.system_microseconds = (int32_t)(ds % 1000000);
        memcpy(info, &b, sizeof b);
        *count = need;
        return KERN_SUCCESS;
    }
    if (flavor != MACH_TASK_BASIC_INFO)
        return KERN_INVALID_ARGUMENT;
    uint32_t need = sizeof(struct mac_task_basic_info) / 4;
    if (*count < need)
        return KERN_FAILURE;
    struct mac_task_basic_info t;
    memset(&t, 0, sizeof t);
    char text[256];
    unsigned long long pages = 0, resident = 0;
    if (read_text("/proc/self/statm", text, sizeof text) > 0)
        sscanf(text, "%llu %llu", &pages, &resident);
    long page = sysconf(_SC_PAGESIZE);
    t.virtual_size = pages * (unsigned long long)page;
    t.resident_size = resident * (unsigned long long)page;
    struct rusage r;
    if (getrusage(RUSAGE_SELF, &r) == 0) {
        t.resident_size_max = (uint64_t)r.ru_maxrss * 1024;
        t.user_seconds = (int32_t)r.ru_utime.tv_sec;
        t.user_microseconds = (int32_t)r.ru_utime.tv_usec;
        t.system_seconds = (int32_t)r.ru_stime.tv_sec;
        t.system_microseconds = (int32_t)r.ru_stime.tv_usec;
    }
    if (t.resident_size_max < t.resident_size)
        t.resident_size_max = t.resident_size;
    memcpy(info, &t, sizeof t);
    *count = need;
    return KERN_SUCCESS;
}


/* ---- the task's own memory: vm_allocate, vm_deallocate, vm_remap ----------------- */
#define MAC_KERN_NO_SPACE 3
#define MAC_KERN_INVALID_ARGUMENT 4
#define MAC_VM_PROT_READ 1
#define MAC_VM_PROT_WRITE 2
#define MAC_VM_PROT_EXECUTE 4
#define MAC_VM_FLAGS_ANYWHERE 1
#define MAC_VM_FLAGS_OVERWRITE 0x4000

/* Pages come when first touched, as on a Mac, so a large reservation isn't
 * refused for want of memory to back it all at once: GHC's runtime, which
 * pandoc is built with, reserves a terabyte for its heap (freemac 1.354). */
static int mac_vm_allocate(mac_port_t task, uintptr_t *addr, uintptr_t size, int flags)
{
    if (task != MAC_TASK_PORT || !addr)
        return MAC_KERN_INVALID_ARGUMENT;
    void *want = (flags & MAC_VM_FLAGS_ANYWHERE) ? NULL : (void *)*addr;
    void *p = mmap(want, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE | (want ? MAP_FIXED_NOREPLACE : 0),
                   -1, 0);
    if (p == MAP_FAILED)
        return MAC_KERN_NO_SPACE;
    *addr = (uintptr_t)p;
    return 0;
}

static int mac_vm_deallocate(mac_port_t task, uintptr_t addr, uintptr_t size)
{
    if (task != MAC_TASK_PORT)
        return MAC_KERN_INVALID_ARGUMENT;
    if (size) {
        uintptr_t a = addr & ~(uintptr_t)(getpagesize() - 1);
        size_t len = size + (addr & (uintptr_t)(getpagesize() - 1));
        ferry_mach_unmapped(a, len);
        munmap((void *)a, len);
    }
    return 0;
}

/* Copies size bytes, whole pages, from src to dst in this task: a Mac's
 * allocators (Firefox's mozjemalloc) grow a large block with it. */
static int mac_vm_copy(mac_port_t task, uintptr_t src, uintptr_t size, uintptr_t dst)
{
    if (task != MAC_TASK_PORT)
        return MAC_KERN_INVALID_ARGUMENT;
    memmove((void *)dst, (const void *)src, size);
    return 0;
}

/* ---- vm_remap: a copy, or a second view of the same pages ----------------------
 * With copy set, the new pages hold what the old ones held. Without it the
 * new pages are the old ones, seen at a second address: .NET's runtime
 * writes the code it compiles through one view and runs it from the other.
 * Linux can only show the same pages twice when they belong to a file, so
 * the first time a range is asked for this way, Ferry moves its pages into
 * a memory file of their own (same contents, same protection, same
 * address) and maps that file again. Ranges already moved are found by
 * their file in /proc/self/maps. */
static pthread_mutex_t alias_lock = PTHREAD_MUTEX_INITIALIZER;
static struct alias_file {
    unsigned long inode;
    int fd;
} *alias_files;
static size_t alias_count, alias_cap;

struct map_seg {
    uintptr_t lo, hi, off;
    int prot;
    unsigned long inode;
    int ours;
};

/* The mappings overlapping [start, end), clipped to it, in order. */
static size_t segments(uintptr_t start, uintptr_t end, struct map_seg *out, size_t max)
{
    FILE *f = fopen("/proc/self/maps", "re");
    if (!f)
        return 0;
    char line[600];
    size_t n = 0;
    while (n < max && fgets(line, sizeof line, f)) {
        unsigned long long lo, hi, off;
        unsigned long inode;
        char perms[8];
        int path = 0;
        if (sscanf(line, "%llx-%llx %7s %llx %*s %lu %n", &lo, &hi, perms, &off, &inode, &path) < 5)
            continue;
        if (hi <= start || lo >= end)
            continue;
        struct map_seg *g = &out[n++];
        g->lo = lo < start ? start : lo;
        g->hi = hi > end ? end : hi;
        g->off = off + (g->lo - lo);
        g->prot = (perms[0] == 'r' ? PROT_READ : 0) | (perms[1] == 'w' ? PROT_WRITE : 0) |
                  (perms[2] == 'x' ? PROT_EXEC : 0);
        g->inode = inode;
        g->ours = path && strncmp(line + path, "/memfd:ferry-alias", 18) == 0;
    }
    fclose(f);
    return n;
}

static int alias_fd(unsigned long inode)
{
    for (size_t i = 0; i < alias_count; i++)
        if (alias_files[i].inode == inode)
            return alias_files[i].fd;
    return -1;
}

/* Moves [lo, hi) into a memory file of its own, keeping what it holds. */
static int alias_move(uintptr_t lo, uintptr_t hi, int prot)
{
    size_t len = hi - lo;
    int fd = memfd_create("ferry-alias", MFD_CLOEXEC);
    if (fd < 0)
        return -1;
    if (ftruncate(fd, (off_t)len) != 0) {
        close(fd);
        return -1;
    }
    /* Pages that can't be read (reserved, not yet in use) hold nothing yet. */
    if (prot & PROT_READ) {
        void *tmp = mmap(NULL, len, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
        if (tmp == MAP_FAILED) {
            close(fd);
            return -1;
        }
        memcpy(tmp, (void *)lo, len);
        munmap(tmp, len);
    }
    if (mmap((void *)lo, len, prot, MAP_SHARED | MAP_FIXED, fd, 0) == MAP_FAILED) {
        close(fd);
        return -1;
    }
    struct stat st;
    if (fstat(fd, &st) != 0)
        return -1;
    if (alias_count == alias_cap) {
        size_t cap = alias_cap ? alias_cap * 2 : 16;
        struct alias_file *a = realloc(alias_files, cap * sizeof *a);
        if (!a)
            return -1;
        alias_files = a;
        alias_cap = cap;
    }
    alias_files[alias_count].inode = (unsigned long)st.st_ino;
    alias_files[alias_count++].fd = fd;
    return 0;
}

static int remap_shared(uintptr_t *addr, uintptr_t start, uintptr_t len, int anywhere, int *cur)
{
    enum { MAX_SEGS = 64 };
    struct map_seg seg[MAX_SEGS];
    uintptr_t end = start + len;
    pthread_mutex_lock(&alias_lock);
    size_t n = segments(start, end, seg, MAX_SEGS);
    for (size_t i = 0; i < n; i++)
        if (!seg[i].ours || alias_fd(seg[i].inode) < 0) {
            if (alias_move(seg[i].lo, seg[i].hi, seg[i].prot) != 0) {
                pthread_mutex_unlock(&alias_lock);
                return MAC_KERN_NO_SPACE;
            }
        }
    n = segments(start, end, seg, MAX_SEGS);
    uintptr_t covered = start;
    for (size_t i = 0; i < n; i++) {
        if (seg[i].lo != covered || !seg[i].ours || alias_fd(seg[i].inode) < 0) {
            pthread_mutex_unlock(&alias_lock);
            return MAC_KERN_INVALID_ARGUMENT; /* a hole, or more than one mapping kind */
        }
        covered = seg[i].hi;
    }
    if (covered != end) {
        pthread_mutex_unlock(&alias_lock);
        return MAC_KERN_INVALID_ARGUMENT;
    }
    void *view = mmap(anywhere ? NULL : (void *)*addr, len, PROT_NONE,
                      MAP_PRIVATE | MAP_ANONYMOUS | (anywhere ? 0 : MAP_FIXED), -1, 0);
    if (view == MAP_FAILED) {
        pthread_mutex_unlock(&alias_lock);
        return MAC_KERN_NO_SPACE;
    }
    int prot = PROT_READ | PROT_WRITE | PROT_EXEC;
    for (size_t i = 0; i < n; i++) {
        void *at = (char *)view + (seg[i].lo - start);
        if (mmap(at, seg[i].hi - seg[i].lo, seg[i].prot, MAP_SHARED | MAP_FIXED, alias_fd(seg[i].inode),
                 (off_t)seg[i].off) == MAP_FAILED) {
            munmap(view, len);
            pthread_mutex_unlock(&alias_lock);
            return MAC_KERN_NO_SPACE;
        }
        prot &= seg[i].prot;
    }
    pthread_mutex_unlock(&alias_lock);
    *addr = (uintptr_t)view;
    if (cur)
        *cur = (prot & PROT_READ ? MAC_VM_PROT_READ : 0) | (prot & PROT_WRITE ? MAC_VM_PROT_WRITE : 0) |
               (prot & PROT_EXEC ? MAC_VM_PROT_EXECUTE : 0);
    return 0;
}

static int mac_vm_remap(mac_port_t task, uintptr_t *addr, uintptr_t size, uintptr_t mask, int flags,
                        mac_port_t src_task, uintptr_t src, unsigned int copy, int *cur, int *max,
                        unsigned int inherit)
{
    (void)mask;
    (void)inherit;
    if (task != MAC_TASK_PORT || src_task != MAC_TASK_PORT || !addr)
        return MAC_KERN_INVALID_ARGUMENT;
    uintptr_t page = (uintptr_t)getpagesize();
    uintptr_t start = src & ~(page - 1), len = ((src + size + page - 1) & ~(page - 1)) - start;
    if (max)
        *max = MAC_VM_PROT_READ | MAC_VM_PROT_WRITE | MAC_VM_PROT_EXECUTE;
    if (!copy) {
        uintptr_t at = *addr & ~(page - 1);
        int r = remap_shared(&at, start, len, flags & MAC_VM_FLAGS_ANYWHERE, cur);
        if (r == 0)
            *addr = at + (src - start);
        return r;
    }
    /* A copy can be written, as Ferry's always could (Qt writes to copies
     * of its resources), and runs if the pages it was made from ran: Dart
     * copies its callback stubs over pages it reserved, at their address,
     * and runs them there (freemac 1.360, AppFlowy). */
    enum { MAX_SEGS = 64 };
    struct map_seg seg[MAX_SEGS];
    size_t n = segments(start, start + len, seg, MAX_SEGS);
    int prot = n ? PROT_READ | PROT_WRITE | PROT_EXEC : PROT_READ | PROT_WRITE;
    for (size_t i = 0; i < n; i++)
        prot &= seg[i].prot;
    if (!(prot & PROT_READ))
        return MAC_KERN_INVALID_ARGUMENT;
    prot |= PROT_WRITE;
    int anywhere = flags & MAC_VM_FLAGS_ANYWHERE;
    uintptr_t at = *addr & ~(page - 1);
    void *p = mmap(anywhere ? NULL : (void *)at, len, PROT_READ | PROT_WRITE,
                   MAP_PRIVATE | MAP_ANONYMOUS |
                       (anywhere ? 0 : (flags & MAC_VM_FLAGS_OVERWRITE) ? MAP_FIXED : MAP_FIXED_NOREPLACE),
                   -1, 0);
    if (p == MAP_FAILED || (!anywhere && (uintptr_t)p != at)) {
        if (p != MAP_FAILED)
            munmap(p, len);
        return MAC_KERN_NO_SPACE;
    }
    memcpy(p, (void *)start, len);
    if (prot != (PROT_READ | PROT_WRITE))
        mprotect(p, len, prot);
    *addr = (uintptr_t)p + (src - start);
    if (cur)
        *cur = (prot & PROT_READ ? MAC_VM_PROT_READ : 0) | (prot & PROT_WRITE ? MAC_VM_PROT_WRITE : 0) |
               (prot & PROT_EXEC ? MAC_VM_PROT_EXECUTE : 0);
    return 0;
}

/* ---- vm_region_64 and mach_vm_region (freemac 1.264) ----------------------------
 * The region at or after an address, from this system's /proc/self/maps,
 * with the basic information Apple's developer documentation of
 * vm_region_basic_info_64 describes: Chromium
 * (in every Electron app) asks this of its own stacks and heap. Other
 * flavors are refused. */
#define MAC_KERN_INVALID_ADDRESS 1
#define MAC_VM_REGION_BASIC_INFO_64 9
#define MAC_VM_REGION_BASIC_INFO 10

#pragma pack(push, 4)
struct mac_vm_region_basic_info_64 {
    int protection, max_protection;
    unsigned inheritance;
    unsigned shared, reserved;
    uint64_t offset;
    int behavior;
    unsigned short user_wired_count;
};
#pragma pack(pop)
_Static_assert(sizeof(struct mac_vm_region_basic_info_64) == 36, "vm_region_basic_info_64");

static int region_find(uint64_t *address, uint64_t *size, struct mac_vm_region_basic_info_64 *info)
{
    FILE *f = fopen("/proc/self/maps", "re");
    if (!f)
        return MAC_KERN_INVALID_ADDRESS;
    char line[512];
    int found = 0;
    while (fgets(line, sizeof line, f)) {
        unsigned long long lo, hi, off;
        char perms[8];
        if (sscanf(line, "%llx-%llx %7s %llx", &lo, &hi, perms, &off) != 4)
            continue;
        if (hi <= *address)
            continue;
        memset(info, 0, sizeof *info);
        info->protection = (perms[0] == 'r' ? MAC_VM_PROT_READ : 0) | (perms[1] == 'w' ? MAC_VM_PROT_WRITE : 0) |
                           (perms[2] == 'x' ? MAC_VM_PROT_EXECUTE : 0);
        info->max_protection = MAC_VM_PROT_READ | MAC_VM_PROT_WRITE | MAC_VM_PROT_EXECUTE;
        info->inheritance = 1; /* VM_INHERIT_COPY */
        info->shared = perms[3] == 's';
        info->offset = off;
        *address = lo;
        *size = hi - lo;
        found = 1;
        break;
    }
    fclose(f);
    return found ? 0 : MAC_KERN_INVALID_ADDRESS;
}

static int region_common(mac_port_t task, uint64_t *address, uint64_t *size, int flavor, void *info,
                         unsigned *count, mac_port_t *object)
{
    if (task != MAC_TASK_PORT || !address || !size || !info || !count)
        return MAC_KERN_INVALID_ARGUMENT;
    /* the older flavor's offset is 32 bits: 8 words where the 64-bit one has 9 */
    unsigned words = flavor == MAC_VM_REGION_BASIC_INFO_64 ? 9 : flavor == MAC_VM_REGION_BASIC_INFO ? 8 : 0;
    if (!words || *count < words)
        return MAC_KERN_INVALID_ARGUMENT;
    struct mac_vm_region_basic_info_64 b;
    int r = region_find(address, size, &b);
    if (r)
        return r;
    if (words == 9)
        memcpy(info, &b, sizeof b);
    else {
        uint32_t w[8] = {(uint32_t)b.protection, (uint32_t)b.max_protection, b.inheritance, b.shared,
                         b.reserved, (uint32_t)b.offset, (uint32_t)b.behavior, b.user_wired_count};
        memcpy(info, w, sizeof w);
    }
    *count = words;
    if (object)
        *object = 0;
    return 0;
}

static int mac_vm_region_64(mac_port_t task, uintptr_t *address, uintptr_t *size, int flavor, void *info,
                            unsigned *count, mac_port_t *object)
{
    if (!address || !size)
        return MAC_KERN_INVALID_ARGUMENT;
    uint64_t a = *address, n = 0;
    int r = region_common(task, &a, &n, flavor, info, count, object);
    if (!r) {
        *address = (uintptr_t)a;
        *size = (uintptr_t)n;
    }
    return r;
}

static int mac_mach_vm_region(mac_port_t task, uint64_t *address, uint64_t *size, int flavor, void *info,
                              unsigned *count, mac_port_t *object)
{
    return region_common(task, address, size, flavor, info, count, object);
}

/* ---- waiting on an address: __ulock_wait, __ulock_wait2, __ulock_wake ---------- */
/* The Darwin kernel's address waits, as its published sys/ulock.h (part of
 * the open-source xnu) describes them: Qt's QMutex and QSemaphore wait this
 * way on a Mac. A wait sleeps while the 32- or 64-bit word at addr still
 * holds value; a wake rouses one waiter, or all with ULF_WAKE_ALL. Here
 * each is a Linux futex on the word (for a 64-bit word, on its low half,
 * after checking the whole word, which callers loop around anyway). With
 * ULF_NO_ERRNO an error comes back as minus a Mac errno, otherwise as -1
 * with errno set. Only waits within one process are served. */
#define MAC_UL_COMPARE_AND_WAIT 1
#define MAC_UL_UNFAIR_LOCK 2
#define MAC_UL_COMPARE_AND_WAIT_SHARED 3
#define MAC_UL_COMPARE_AND_WAIT64 5
#define MAC_UL_COMPARE_AND_WAIT64_SHARED 6
#define MAC_ULF_WAKE_ALL 0x100
#define MAC_ULF_NO_ERRNO 0x01000000

static int ulock_fail(uint32_t op, int err)
{
    if (op & MAC_ULF_NO_ERRNO)
        return -ferry_errno_to_mac(err);
    errno = err;
    return -1;
}

static int ulock_is_64(uint32_t op)
{
    uint32_t kind = op & 0xff;
    return kind == MAC_UL_COMPARE_AND_WAIT64 || kind == MAC_UL_COMPARE_AND_WAIT64_SHARED;
}

static int mac_ulock_wait2(uint32_t op, void *addr, uint64_t value, uint64_t timeout_ns, uint64_t value2)
{
    (void)value2;
    uint32_t kind = op & 0xff;
    if (!addr || ((uintptr_t)addr & 3) || kind == 0 || kind > MAC_UL_COMPARE_AND_WAIT64_SHARED)
        return ulock_fail(op, EINVAL);
    uint32_t low = (uint32_t)value;
    if (ulock_is_64(op)) {
        if (__atomic_load_n((uint64_t *)addr, __ATOMIC_SEQ_CST) != value)
            return 0;
    } else if (__atomic_load_n((uint32_t *)addr, __ATOMIC_SEQ_CST) != low)
        return 0;
    struct timespec ts, *tp = NULL;
    if (timeout_ns) {
        ts.tv_sec = (time_t)(timeout_ns / 1000000000u);
        ts.tv_nsec = (long)(timeout_ns % 1000000000u);
        tp = &ts;
    }
    long r = syscall(SYS_futex, (uint32_t *)addr, FUTEX_WAIT_PRIVATE, low, tp, NULL, 0);
    if (r == 0 || errno == EAGAIN)
        return 0;
    return ulock_fail(op, errno);
}

static int mac_ulock_wait(uint32_t op, void *addr, uint64_t value, uint32_t timeout_us)
{
    return mac_ulock_wait2(op, addr, value, (uint64_t)timeout_us * 1000u, 0);
}

static int mac_ulock_wake(uint32_t op, void *addr, uint64_t wake_value)
{
    (void)wake_value;
    if (!addr || ((uintptr_t)addr & 3))
        return ulock_fail(op, EINVAL);
    int n = (op & MAC_ULF_WAKE_ALL) ? INT_MAX : 1;
    long r = syscall(SYS_futex, (uint32_t *)addr, FUTEX_WAKE_PRIVATE, n, NULL, NULL, 0);
    if (r < 0)
        return ulock_fail(op, errno);
    /* no one was waiting: the kernel's answer is ENOENT */
    return r == 0 ? ulock_fail(op, ENOENT) : 0;
}

/* The public form of the same waits, os_sync_wait_on_address and its wakes
 * (macOS 14.4's os/os_sync_wait_on_address.h): libc++'s std::atomic wait
 * and notify use them in apps built with a recent Xcode, as TeXstudio 4.9
 * is (freemac 1.378). The word is 4 or 8 bytes; a wait whose word no longer
 * holds value returns at once, a deadline is in mach_absolute_time units
 * (nanoseconds here) and a timeout in nanoseconds, and a wake with no one
 * waiting fails with ENOENT. Waits shared between processes are served
 * within this one. */
#define MAC_OS_CLOCK_MACH_ABSOLUTE_TIME 32

static int os_sync_check(void *addr, size_t size)
{
    if (!addr || (size != 4 && size != 8) || ((uintptr_t)addr & (size - 1))) {
        errno = EINVAL;
        return -1;
    }
    return 0;
}

static int os_sync_wait(void *addr, uint64_t value, size_t size, uint64_t timeout_ns, int timed)
{
    if (os_sync_check(addr, size) < 0)
        return -1;
    uint32_t low = (uint32_t)value;
    if (size == 8 ? __atomic_load_n((uint64_t *)addr, __ATOMIC_SEQ_CST) != value
                  : __atomic_load_n((uint32_t *)addr, __ATOMIC_SEQ_CST) != low)
        return 0;
    struct timespec ts, *tp = NULL;
    if (timed) {
        if (!timeout_ns) {
            errno = ETIMEDOUT;
            return -1;
        }
        ts.tv_sec = (time_t)(timeout_ns / 1000000000u);
        ts.tv_nsec = (long)(timeout_ns % 1000000000u);
        tp = &ts;
    }
    long r = syscall(SYS_futex, (uint32_t *)addr, FUTEX_WAIT_PRIVATE, low, tp, NULL, 0);
    if (r == 0 || errno == EAGAIN)
        return 0;
    return -1; /* ETIMEDOUT, EINTR or EFAULT, as the Mac gives them */
}

static int mac_os_sync_wait_on_address(void *addr, uint64_t value, size_t size, uint32_t flags)
{
    (void)flags;
    return os_sync_wait(addr, value, size, 0, 0);
}

static int mac_os_sync_wait_on_address_with_timeout(void *addr, uint64_t value, size_t size, uint32_t flags,
                                                    uint32_t clock, uint64_t timeout_ns)
{
    (void)flags;
    if (clock != MAC_OS_CLOCK_MACH_ABSOLUTE_TIME) {
        errno = EINVAL;
        return -1;
    }
    return os_sync_wait(addr, value, size, timeout_ns, 1);
}

static int mac_os_sync_wait_on_address_with_deadline(void *addr, uint64_t value, size_t size, uint32_t flags,
                                                     uint32_t clock, uint64_t deadline)
{
    (void)flags;
    if (clock != MAC_OS_CLOCK_MACH_ABSOLUTE_TIME) {
        errno = EINVAL;
        return -1;
    }
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    uint64_t t = (uint64_t)now.tv_sec * 1000000000ull + (uint64_t)now.tv_nsec;
    return os_sync_wait(addr, value, size, deadline > t ? deadline - t : 0, 1);
}

static int os_sync_wake(void *addr, size_t size, int n)
{
    if (os_sync_check(addr, size) < 0)
        return -1;
    long r = syscall(SYS_futex, (uint32_t *)addr, FUTEX_WAKE_PRIVATE, n, NULL, NULL, 0);
    if (r < 0)
        return -1;
    if (r == 0) {
        errno = ENOENT;
        return -1;
    }
    return 0;
}

static int mac_os_sync_wake_by_address_any(void *addr, size_t size, uint32_t flags)
{
    (void)flags;
    return os_sync_wake(addr, size, 1);
}

static int mac_os_sync_wake_by_address_all(void *addr, size_t size, uint32_t flags)
{
    (void)flags;
    return os_sync_wake(addr, size, INT_MAX);
}

/* System Integrity Protection's settings: none are on under Ferry. */
static int mac_csr_get_active_config(uint32_t *config)
{
    if (config)
        *config = 0;
    return 0;
}

static int mac_csr_check(uint32_t mask)
{
    (void)mask;
    return 0;
}

/* ---- the commpage --------------------------------------------------------------- */
/* An Intel Mac maps a read-only page at 0x7fffffe00000 into every program,
 * laid out as xnu's published osfmk/i386/cpu_capabilities.h describes.
 * Programs read the processor's features from it directly: Qt reads the
 * 64-bit capability word at +0x10 to see whether AVX-512 is usable. Ferry
 * maps the same page, with its signature, version, capabilities, processor
 * count and cache line size filled in from this machine. If something
 * already sits at that address the page is left out. */
#define COMMPAGE_ADDR 0x00007fffffe00000ull
#define CAP_MMX 0x1ull
#define CAP_SSE 0x2ull
#define CAP_SSE2 0x4ull
#define CAP_SSE3 0x8ull
#define CAP_CACHE64 0x20ull
#define CAP_FAST_TLS 0x80ull
#define CAP_SSSE3 0x100ull
#define CAP_64BIT 0x200ull
#define CAP_SSE4_1 0x400ull
#define CAP_SSE4_2 0x800ull
#define CAP_AES 0x1000ull
#define CAP_AVX1 0x01000000ull
#define CAP_RDRAND 0x02000000ull
#define CAP_F16C 0x04000000ull
#define CAP_ENFSTRG 0x08000000ull
#define CAP_FMA 0x10000000ull
#define CAP_AVX2 0x20000000ull
#define CAP_BMI1 0x40000000ull
#define CAP_BMI2 0x80000000ull
#define CAP_RTM 0x100000000ull
#define CAP_HLE 0x200000000ull
#define CAP_ADX 0x400000000ull
#define CAP_RDSEED 0x800000000ull
#define CAP_AVX512F 0x4000000000ull

static uint64_t commpage_capabilities(long ncpus)
{
    unsigned a, b, c, d;
    uint64_t caps = CAP_64BIT | CAP_CACHE64 | CAP_FAST_TLS;
    if (__get_cpuid(1, &a, &b, &c, &d)) {
        if (d & (1u << 23)) caps |= CAP_MMX;
        if (d & (1u << 25)) caps |= CAP_SSE;
        if (d & (1u << 26)) caps |= CAP_SSE2;
        if (c & (1u << 0)) caps |= CAP_SSE3;
        if (c & (1u << 9)) caps |= CAP_SSSE3;
        if (c & (1u << 19)) caps |= CAP_SSE4_1;
        if (c & (1u << 20)) caps |= CAP_SSE4_2;
        if (c & (1u << 25)) caps |= CAP_AES;
        if (c & (1u << 12)) caps |= CAP_FMA;
        if (c & (1u << 29)) caps |= CAP_F16C;
        if (c & (1u << 30)) caps |= CAP_RDRAND;
        /* AVX counts only when the system saves its registers (OSXSAVE and XCR0) */
        if ((c & (1u << 27)) && (c & (1u << 28))) {
            unsigned lo, hi;
            __asm__("xgetbv" : "=a"(lo), "=d"(hi) : "c"(0));
            if ((lo & 6) == 6) {
                caps |= CAP_AVX1;
                if (__get_cpuid_count(7, 0, &a, &b, &c, &d)) {
                    if (b & (1u << 5)) caps |= CAP_AVX2;
                    if ((b & (1u << 16)) && (lo & 0xe0) == 0xe0) caps |= CAP_AVX512F;
                }
            }
        }
        if (__get_cpuid_count(7, 0, &a, &b, &c, &d)) {
            if (b & (1u << 3)) caps |= CAP_BMI1;
            if (b & (1u << 4)) caps |= CAP_HLE;
            if (b & (1u << 8)) caps |= CAP_BMI2;
            if (b & (1u << 9)) caps |= CAP_ENFSTRG;
            if (b & (1u << 11)) caps |= CAP_RTM;
            if (b & (1u << 18)) caps |= CAP_RDSEED;
            if (b & (1u << 19)) caps |= CAP_ADX;
        }
    }
    caps |= (uint64_t)((ncpus > 255 ? 255 : ncpus) & 0xff) << 16;
    return caps;
}

void ferry_commpage_init(void)
{
    void *p = mmap((void *)COMMPAGE_ADDR, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE,
                   -1, 0);
    if (p == MAP_FAILED)
        return;
    if (p != (void *)COMMPAGE_ADDR) {
        munmap(p, 4096);
        return;
    }
    unsigned char *page = p;
    long ncpus = logical_configured();
    uint64_t caps = commpage_capabilities(ncpus);
    memcpy(page, "commpage 64-bit", 16);          /* +0x000 signature */
    memcpy(page + 0x010, &caps, 8);               /* +0x010 capabilities, 64 bits */
    uint16_t version = 14;
    memcpy(page + 0x01e, &version, 2);            /* +0x01e version */
    uint32_t caps32 = (uint32_t)caps;
    memcpy(page + 0x020, &caps32, 4);             /* +0x020 capabilities, 32 bits */
    page[0x022] = (unsigned char)(ncpus > 255 ? 255 : ncpus); /* +0x022 processors */
    uint16_t line = 64;
    memcpy(page + 0x026, &line, 2);               /* +0x026 cache line size */
    mprotect(p, 4096, PROT_READ);
}

const struct ferry_symbol ferry_sysctl_symbols[] = {
    {"__ulock_wait", mac_ulock_wait},
    {"os_sync_wait_on_address", mac_os_sync_wait_on_address},
    {"os_sync_wait_on_address_with_timeout", mac_os_sync_wait_on_address_with_timeout},
    {"os_sync_wait_on_address_with_deadline", mac_os_sync_wait_on_address_with_deadline},
    {"os_sync_wake_by_address_any", mac_os_sync_wake_by_address_any},
    {"os_sync_wake_by_address_all", mac_os_sync_wake_by_address_all},
    {"__ulock_wait2", mac_ulock_wait2},
    {"__ulock_wake", mac_ulock_wake},
    {"csr_get_active_config", mac_csr_get_active_config},
    {"csr_check", mac_csr_check},
    {"vm_allocate", mac_vm_allocate},
    {"vm_deallocate", mac_vm_deallocate},
    {"vm_remap", mac_vm_remap},
    {"vm_copy", mac_vm_copy},
    {"mach_vm_copy", mac_vm_copy},
    {"mach_vm_remap", mac_vm_remap},
    {"vm_region_64", mac_vm_region_64},
    {"vm_region", mac_vm_region_64},
    {"mach_vm_region", mac_mach_vm_region},
    {"sysctl", mac_sysctl},
    {"sysctlbyname", mac_sysctlbyname},
    {"sysctlnametomib", mac_sysctlnametomib},
    {"proc_pidpath", mac_proc_pidpath},
    {"proc_regionfilename", mac_proc_regionfilename},
    {"proc_name", mac_proc_name},
    {"proc_listpids", mac_proc_listpids},
    {"proc_listallpids", mac_proc_listallpids},
    {"proc_pidinfo", mac_proc_pidinfo},
    {"mach_host_self", mac_mach_host_self},
    {"mach_task_self", mac_mach_task_self},
    {"mach_task_self_", &mach_task_self_},
    {"vm_page_size", &mac_vm_page_size},
    {"vm_page_mask", &mac_vm_page_mask},
    {"vm_page_shift", &mac_vm_page_shift},
    {"host_page_size", mac_host_page_size},
    {"host_statistics", mac_host_statistics},
    {"host_statistics64", mac_host_statistics64},
    {"host_info", mac_host_info},
    {"task_info", mac_task_info},
    {NULL, NULL},
};
