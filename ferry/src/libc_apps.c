/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * libSystem calls that large plugin-based media apps (OBS, VLC) make next
 * (freemac 1.233, Ferry 0.57.0), each written from its Mac man page or
 * Apple's public Mach documentation. Mach semaphores, backtrace and
 * getpwuid_r are in libc_vlc.c.
 *
 * - mach_wait_until(deadline), the deadline in mach_absolute_time's units
 *   (nanoseconds of the monotonic clock here).
 * - posix_spawn(2) and posix_spawnp, with their file actions (open, close,
 *   dup2, inherit, chdir and fchdir) and attributes (flags, signal mask,
 *   default signals, process group), on this system's posix_spawn. As on a
 *   Mac the two types are pointers to storage the init calls allocate.
 *   POSIX_SPAWN_CLOEXEC_DEFAULT closes every descriptor the actions don't
 *   name. A Mac program (a Mach-O file), such as a helper tool in an app's
 *   bundle, is started through Ferry itself, as NSTask starts one.
 * - glob(3), globfree and fnmatch(3) in the Mac's (BSD) layout and flag
 *   numbers; the matching is this system's.
 * - The terminal settings calls, tcgetattr(3), tcsetattr and the rest, with
 *   a Mac's struct termios and BSD's flag, control character and speed
 *   numbers converted to this system's, and posix_openpt for a
 *   pseudo-terminal.
 * - uuid(3): new random UUIDs (version 4, from getrandom), and UUIDs
 *   written as and read from their 36-character form (freemac OBS work).
 *   uuid_generate_time gives a random one too, as a Mac does by default.
 * - execve(2) and the exec family start a Mac program through Ferry too
 *   (freemac 1.263, for Audacity's launcher).
 */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <fnmatch.h>
#include <glob.h>
#include <limits.h>
#include <pthread.h>
#include <pwd.h>
#include <signal.h>
#include <sys/wait.h>
#include <spawn.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <termios.h>
#include <time.h>
#include <sys/ioctl.h>
#include <sys/random.h>
#include <sys/stat.h>
#include <unistd.h>

#include "ferry.h"

/* ---- mach_wait_until ---------------------------------------------------------- */

#define KERN_SUCCESS 0

static int mac_mach_wait_until(uint64_t deadline)
{
    struct timespec d = {(time_t)(deadline / 1000000000u), (long)(deadline % 1000000000u)};
    while (clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &d, NULL) == EINTR)
        ;
    return KERN_SUCCESS;
}

/* ---- posix_spawn ----------------------------------------------------------------- */

#define MAC_POSIX_SPAWN_RESETIDS 0x0001
#define MAC_POSIX_SPAWN_SETPGROUP 0x0002
#define MAC_POSIX_SPAWN_SETSIGDEF 0x0004
#define MAC_POSIX_SPAWN_SETSIGMASK 0x0008
#define MAC_POSIX_SPAWN_SETEXEC 0x0040
#define MAC_POSIX_SPAWN_START_SUSPENDED 0x0080
#define MAC_POSIX_SPAWN_SETSID 0x0400
#define MAC_POSIX_SPAWN_CLOEXEC_DEFAULT 0x4000

enum { A_OPEN, A_CLOSE, A_DUP2, A_INHERIT, A_CHDIR, A_FCHDIR };
struct action {
    int kind, fd, newfd, oflag;
    unsigned mode;
    char *path;
};
struct mac_actions {
    int n, cap;
    struct action *a;
};
struct mac_spawnattr {
    short flags;
    uint32_t sigmask, sigdefault;
    pid_t pgroup;
};

static int spawn_err(int linux_err) { return ferry_errno_to_mac(linux_err); }

static int mac_posix_spawn_file_actions_init(struct mac_actions **fa)
{
    *fa = calloc(1, sizeof **fa);
    return *fa ? 0 : spawn_err(ENOMEM);
}

static int mac_posix_spawn_file_actions_destroy(struct mac_actions **fa)
{
    if (!fa || !*fa)
        return spawn_err(EINVAL);
    for (int i = 0; i < (*fa)->n; i++)
        free((*fa)->a[i].path);
    free((*fa)->a);
    free(*fa);
    *fa = NULL;
    return 0;
}

static int add_action(struct mac_actions **fa, struct action act)
{
    if (!fa || !*fa)
        return spawn_err(EINVAL);
    if (act.fd < 0 || (act.kind == A_DUP2 && act.newfd < 0))
        return spawn_err(EBADF);
    struct mac_actions *m = *fa;
    if (m->n == m->cap) {
        int cap = m->cap ? m->cap * 2 : 8;
        struct action *a = realloc(m->a, cap * sizeof *a);
        if (!a)
            return spawn_err(ENOMEM);
        m->a = a;
        m->cap = cap;
    }
    if (act.path && !(act.path = strdup(act.path)))
        return spawn_err(ENOMEM);
    m->a[m->n++] = act;
    return 0;
}

static int mac_posix_spawn_file_actions_addopen(struct mac_actions **fa, int fd, const char *path, int oflag,
                                                unsigned mode)
{
    return add_action(fa, (struct action){A_OPEN, fd, 0, oflag, mode, (char *)path});
}
static int mac_posix_spawn_file_actions_addclose(struct mac_actions **fa, int fd)
{
    return add_action(fa, (struct action){A_CLOSE, fd, 0, 0, 0, NULL});
}
static int mac_posix_spawn_file_actions_adddup2(struct mac_actions **fa, int fd, int newfd)
{
    return add_action(fa, (struct action){A_DUP2, fd, newfd, 0, 0, NULL});
}
static int mac_posix_spawn_file_actions_addinherit_np(struct mac_actions **fa, int fd)
{
    return add_action(fa, (struct action){A_INHERIT, fd, 0, 0, 0, NULL});
}
static int mac_posix_spawn_file_actions_addchdir_np(struct mac_actions **fa, const char *path)
{
    return add_action(fa, (struct action){A_CHDIR, 0, 0, 0, 0, (char *)path});
}
static int mac_posix_spawn_file_actions_addfchdir_np(struct mac_actions **fa, int fd)
{
    return add_action(fa, (struct action){A_FCHDIR, fd, 0, 0, 0, NULL});
}

static int mac_posix_spawnattr_init(struct mac_spawnattr **attr)
{
    *attr = calloc(1, sizeof **attr);
    return *attr ? 0 : spawn_err(ENOMEM);
}
static int mac_posix_spawnattr_destroy(struct mac_spawnattr **attr)
{
    if (!attr || !*attr)
        return spawn_err(EINVAL);
    free(*attr);
    *attr = NULL;
    return 0;
}
#define ATTR_OR_FAIL(attr) do { if (!(attr) || !*(attr)) return spawn_err(EINVAL); } while (0)
static int mac_posix_spawnattr_setflags(struct mac_spawnattr **attr, short flags)
{
    ATTR_OR_FAIL(attr);
    (*attr)->flags = flags;
    return 0;
}
static int mac_posix_spawnattr_getflags(struct mac_spawnattr *const *attr, short *flags)
{
    ATTR_OR_FAIL(attr);
    *flags = (*attr)->flags;
    return 0;
}
static int mac_posix_spawnattr_setsigmask(struct mac_spawnattr **attr, const uint32_t *set)
{
    ATTR_OR_FAIL(attr);
    (*attr)->sigmask = *set;
    return 0;
}
static int mac_posix_spawnattr_getsigmask(struct mac_spawnattr *const *attr, uint32_t *set)
{
    ATTR_OR_FAIL(attr);
    *set = (*attr)->sigmask;
    return 0;
}
static int mac_posix_spawnattr_setsigdefault(struct mac_spawnattr **attr, const uint32_t *set)
{
    ATTR_OR_FAIL(attr);
    (*attr)->sigdefault = *set;
    return 0;
}
static int mac_posix_spawnattr_getsigdefault(struct mac_spawnattr *const *attr, uint32_t *set)
{
    ATTR_OR_FAIL(attr);
    *set = (*attr)->sigdefault;
    return 0;
}
static int mac_posix_spawnattr_setpgroup(struct mac_spawnattr **attr, pid_t pg)
{
    ATTR_OR_FAIL(attr);
    (*attr)->pgroup = pg;
    return 0;
}
static int mac_posix_spawnattr_getpgroup(struct mac_spawnattr *const *attr, pid_t *pg)
{
    ATTR_OR_FAIL(attr);
    *pg = (*attr)->pgroup;
    return 0;
}
/* which processor type to prefer, and the quality of service: one kind here */
static int mac_posix_spawnattr_setbinpref_np(struct mac_spawnattr **attr, size_t count, int *pref, size_t *done)
{
    ATTR_OR_FAIL(attr);
    if (done)
        *done = count;
    return 0;
}
static int mac_posix_spawnattr_set_qos_class_np(struct mac_spawnattr **attr, unsigned qos)
{
    ATTR_OR_FAIL(attr);
    return 0;
}

static void sigset_from_mac(uint32_t mac, sigset_t *set)
{
    sigemptyset(set);
    for (int i = 1; i < 32; i++)
        if ((mac & (1u << (i - 1))) && ferry_signal_to_linux(i))
            sigaddset(set, ferry_signal_to_linux(i));
}

/* Shells every Mac has that this system may not: macOS has kept zsh at
 * /bin/zsh since 10.15, and Alacritty starts its shell as
 * "/bin/zsh -fc 'exec -a -bash /bin/bash'". When that file isn't here the
 * program is bash, which takes the same -f, -c and exec -a, or sh
 * (freemac 1.272). */
static const char *mac_shell_path(const char *path)
{
    if (!path || access(path, X_OK) == 0)
        return path;
    const char *tool = ferry_mac_tool_path(path);   /* /usr/sbin/chown (fonts.c) */
    if (tool && strcmp(path, "/usr/sbin/lsof"))     /* lsof runs as "ferry --lsof" */
        return tool;
    if (!strcmp(path, "/bin/zsh") || !strcmp(path, "/usr/bin/zsh") || !strcmp(path, "/bin/ksh") ||
        !strcmp(path, "/bin/tcsh") || !strcmp(path, "/bin/csh"))
        return access("/bin/bash", X_OK) == 0 ? "/bin/bash" : "/bin/sh";
    return path;
}

static int is_mach_o(const char *path)
{
    unsigned char m[4];
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0)
        return 0;
    ssize_t n = read(fd, m, 4);
    close(fd);
    if (n != 4)
        return 0;
    uint32_t le = m[0] | m[1] << 8 | m[2] << 16 | (uint32_t)m[3] << 24;
    uint32_t be = (uint32_t)m[0] << 24 | m[1] << 16 | m[2] << 8 | m[3];
    return le == 0xfeedfacfu || be == 0xcafebabeu;
}

/* PATH searched as execvp searches it, for posix_spawnp's Mac programs */
static int search_path(const char *file, char *out, size_t size)
{
    const char *path = getenv("PATH");
    if (!path)
        path = "/usr/bin:/bin";
    while (*path) {
        const char *colon = strchr(path, ':');
        size_t len = colon ? (size_t)(colon - path) : strlen(path);
        snprintf(out, size, "%.*s%s%s", (int)len, path, len ? "/" : "", file);
        if (access(out, X_OK) == 0)
            return 1;
        if (!colon)
            break;
        path = colon + 1;
    }
    return 0;
}

/* A Mac app may start one of its own programs through a tool of the
 * system's that runs another program: Shotcut starts its encoder as
 * "nice -n 3 .../melt ..." (its source, AbstractJob::start). On a Mac the
 * tool starts the Mac program itself; here this system's nice would hand
 * a Mach-O to the kernel, which can't run it. So for nice, nohup and env,
 * as their man pages give their options, a Mach-O they would start gets
 * Ferry in front of it: nice -n 3 FERRY -- .../melt ... (freemac 1.NEXT,
 * Shotcut). The returned argv is the caller's to free, NULL when nothing
 * changed. */
static char wrapper_sep[] = "--";

/* A script that starts "#!/bin/sh": a Mac's /bin/sh is bash in its POSIX
 * mode, which keeps bash's pushd and &>, so where this system's sh is
 * another shell (dash) the script runs with bash, started as sh. The
 * launcher that conda's menuinst writes into an app (Spyder 6.app, freemac
 * 1.372) pushd's into its own folder. Returns the new argv, which runs
 * /bin/bash, or NULL to exec as asked. */
static char **sh_script_argv(const char *path, char *const argv[])
{
    if (!path || !argv || !argv[0] || access("/bin/bash", X_OK) != 0)
        return NULL;
    char sh[PATH_MAX];
    if (realpath("/bin/sh", sh)) {
        const char *b = strrchr(sh, '/');
        if (!strcmp(b ? b + 1 : sh, "bash"))
            return NULL;
    }
    char line[256];
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0)
        return NULL;
    ssize_t n = read(fd, line, sizeof line - 1);
    close(fd);
    if (n < 10)
        return NULL;
    line[n] = 0;
    line[strcspn(line, "\r\n")] = 0;
    char *p = line;
    if (strncmp(p, "#!", 2))
        return NULL;
    p += 2;
    while (*p == ' ' || *p == '\t')
        p++;
    if (strncmp(p, "/bin/sh", 7) || (p[7] && p[7] != ' ' && p[7] != '\t'))
        return NULL;
    p += 7;
    while (*p == ' ' || *p == '\t')
        p++;
    int argc = 0;
    while (argv[argc])
        argc++;
    char **av = calloc((size_t)argc + 4, sizeof *av);
    if (!av)
        return NULL;
    int k = 0;
    av[k++] = "sh";
    if (*p)
        av[k++] = strdup(p);   /* the line's one argument, as the kernel passes it */
    av[k++] = (char *)path;
    for (int i = 1; i < argc; i++)
        av[k++] = argv[i];
    return av;
}

static char **wrapper_argv(const char *path, char *const argv[])
{
    if (!path || !argv || !argv[0])
        return NULL;
    const char *base = strrchr(path, '/');
    base = base ? base + 1 : path;
    int nice = !strcmp(base, "nice"), env = !strcmp(base, "env");
    if (!nice && !env && strcmp(base, "nohup"))
        return NULL;
    int argc = 0;
    while (argv[argc])
        argc++;
    int i = 1;
    for (; i < argc; i++) {
        const char *a = argv[i];
        if (!strcmp(a, "--")) {
            i++;
            break;
        }
        if (env && strchr(a, '=') && a[0] != '-')
            continue;
        if (a[0] != '-' || !a[1])
            break;
        /* an option whose value is the next argument */
        if ((nice && !strcmp(a, "-n")) || (env && (!strcmp(a, "-u") || !strcmp(a, "-C") || !strcmp(a, "-S")
                                                    || !strcmp(a, "-P"))))
            i++;
    }
    if (i >= argc)
        return NULL;
    char found[PATH_MAX];
    const char *prog = argv[i];
    if (!strchr(prog, '/')) {
        if (!search_path(prog, found, sizeof found))
            return NULL;
        prog = found;
    }
    if (!is_mach_o(prog))
        return NULL;
    char self[PATH_MAX];
    ssize_t n = readlink("/proc/self/exe", self, sizeof self - 1);
    if (n <= 0)
        return NULL;
    self[n] = 0;
    char **av = calloc((size_t)argc + 3, sizeof *av);
    char *ferry = strdup(self), *full = strdup(prog);
    if (!av || !ferry || !full) {
        free(av);
        free(ferry);
        free(full);
        return NULL;
    }
    int k = 0;
    for (int j = 0; j < i; j++)
        av[k++] = argv[j];
    av[k++] = ferry;
    av[k++] = wrapper_sep;
    av[k++] = full;
    for (int j = i + 1; j < argc; j++)
        av[k++] = argv[j];
    return av;
}

static void wrapper_argv_free(char **av)
{
    if (!av)
        return;
    int i = 0;
    while (av[i] && av[i] != wrapper_sep)
        i++;
    if (av[i]) {
        free(av[i - 1]);
        free(av[i + 1]);
    }
    free(av);
}

/* A Mac's tar is bsdtar, which takes options GNU tar refuses: TextMate
 * unpacks its bundles with "/usr/bin/tar -jxmkC DEST --strip-components 1
 * --disable-copyfile --exclude ._*" (its source, network/tbz.cc), and GNU
 * tar stops at --disable-copyfile without unpacking anything. Those
 * options only say how Mac metadata (AppleDouble "._" files and extended
 * attributes) is kept, as bsdtar's man page describes them, so when this
 * system's tar is started they are left out (freemac 1.NEXT, TextMate).
 * The returned argv is the caller's to free, NULL when nothing changed. */
static char **mac_tar_argv(const char *path, char *const argv[])
{
    if (!path || !argv || !argv[0])
        return NULL;
    const char *base = strrchr(path, '/');
    base = base ? base + 1 : path;
    if (strcmp(base, "tar") && strcmp(base, "gnutar"))
        return NULL;
    static const char *const mac_only[] = {"--disable-copyfile", "--mac-metadata", "--no-mac-metadata", NULL};
    int argc = 0, drop = 0;
    for (; argv[argc]; argc++)
        for (int k = 0; mac_only[k]; k++)
            drop += !strcmp(argv[argc], mac_only[k]);
    if (!drop)
        return NULL;
    char **av = calloc((size_t)argc + 1, sizeof *av);
    if (!av)
        return NULL;
    int n = 0;
    for (int i = 0; i < argc; i++) {
        int skip = 0;
        for (int k = 0; mac_only[k] && !skip; k++)
            skip = !strcmp(argv[i], mac_only[k]);
        if (!skip)
            av[n++] = argv[i];
    }
    return av;
}

/* Mac tools this system doesn't have, which Ferry stands in for: a Mac
 * program that starts /usr/bin/ditto (Sparkle unpacks an app's update
 * with "ditto -x -k - DEST") gets "ferry --ditto ARGS" (ditto.c,
 * freemac 1.289), and one that starts /usr/bin/open gets "ferry --open
 * ARGS" (open.c, freemac 1.299), and dscacheutil "ferry --dscacheutil
 * ARGS" (dscacheutil.c, freemac 1.317), and launchctl, named with or without
 * its folder, "ferry --launchctl ARGS" (launchctl.c, freemac 1.325), and
 * osascript, also with or without its folder, "ferry --osascript ARGS"
 * (osascript.c, freemac 1.326), and /usr/bin/defaults "ferry --defaults
 * ARGS", which runs Ferry's own defaults command (commands/defaults.m,
 * freemac 1.343), and /usr/bin/profiles and /usr/sbin/system_profiler
 * "ferry --profiles ARGS" and "ferry --system_profiler ARGS" (macadmin.c,
 * freemac 1.380). The returned argv is the caller's to
 * free, with the program to run in self; NULL when the tool is this
 * system's own. */
/* The Mac's own path of each tool Ferry stands in for, as the Mac's which
 * answers it; the same table serves "ferry --which" (main.c). */
const char *const ferry_mac_tools[][2] = {
    {"osascript", "/usr/bin/osascript"},     {"ditto", "/usr/bin/ditto"},
    {"dscacheutil", "/usr/bin/dscacheutil"}, {"launchctl", "/bin/launchctl"},
    {"open", "/usr/bin/open"},               {"defaults", "/usr/bin/defaults"},
    {"profiles", "/usr/bin/profiles"},       {"system_profiler", "/usr/sbin/system_profiler"},
    {NULL, NULL},
};

/* A program that asks which for a Mac tool before it runs it, as the
 * Flutter file picker asks "which osascript" before a save or open dialog
 * (freemac 1.360, AppFlowy), would hear from this system's which that the
 * tool isn't there. When every name asked for is one of Ferry's tools,
 * "ferry --which" answers instead, with the Mac's path, which Ferry runs. */
static int asks_for_mac_tools(char *const argv[])
{
    if (!argv || !argv[0] || !argv[1])
        return 0;
    for (int i = 1; argv[i]; i++) {
        int known = 0;
        for (int t = 0; ferry_mac_tools[t][0] && !known; t++)
            known = !strcmp(argv[i], ferry_mac_tools[t][0]);
        if (!known)
            return 0;
    }
    return 1;
}

static char **mac_tool_argv(const char *path, char *const argv[], char *self, size_t size)
{
    const char *flag = !path ? NULL
                       : (!strcmp(path, "/usr/bin/which") || !strcmp(path, "/bin/which") || !strcmp(path, "which")) &&
                               asks_for_mac_tools(argv)
                           ? "--which"
                       : !strcmp(path, "/usr/bin/ditto") ? "--ditto"
                       : !strcmp(path, "/usr/bin/open")  ? "--open"
                       : !strcmp(path, "/usr/bin/dscacheutil") ? "--dscacheutil"
                       : !strcmp(path, "/usr/bin/profiles") ? "--profiles"
                       : !strcmp(path, "/usr/sbin/system_profiler") ? "--system_profiler"
                       : !strcmp(path, "/bin/launchctl") || !strcmp(path, "launchctl") ? "--launchctl"
                       : !strcmp(path, "/usr/bin/osascript") || !strcmp(path, "osascript") ? "--osascript"
                       : !strcmp(path, "/usr/bin/defaults") ? "--defaults"
                       : !strcmp(path, "/usr/sbin/lsof")     ? "--lsof"
                                                          : NULL;
    /* ditto only where this system has none; open always, since this
     * system's own open (run-mailcap or openvt), where there is one, knows
     * none of the Mac's flags; and defaults always, since GNUstep's, where
     * it is installed, keeps other settings than Ferry's */
    if (!flag || (strcmp(flag, "--open") && strcmp(flag, "--defaults") && strcmp(flag, "--which") &&
                  strcmp(flag, "--lsof") &&
                  access(path, X_OK) == 0))
        return NULL;
    ssize_t n = readlink("/proc/self/exe", self, size - 1);
    if (n <= 0)
        return NULL;
    self[n] = 0;
    int argc = 0;
    while (argv && argv[argc])
        argc++;
    char **av = calloc((size_t)argc + 3, sizeof *av);
    if (!av)
        return NULL;
    av[0] = "ferry";
    av[1] = (char *)flag;
    for (int i = 1; i < argc; i++)
        av[i + 1] = argv[i];
    return av;
}

/* ---- terminfo for this system's programs ------------------------------------------
 * A Mac's terminfo database files its entries under two hex digits, the
 * first letter's code ("78/xterm-kitty"), where this system's ncurses
 * looks under the letter itself ("x/xterm-kitty"); ncurses' own
 * documentation describes both layouts. A terminal app that ships its
 * entry and points TERMINFO at it (kitty does) would leave the shell it
 * starts with an unknown terminal. So when a program of this system is
 * started with such a TERMINFO, it gets a folder in Ferry's cache whose
 * letters lead to the app's hex folders (freemac 1.269). The returned
 * environment is the caller's to free, NULL when nothing changed. */
static char **terminfo_env(char *const envp[])
{
    if (!envp)
        return NULL;
    int at = -1, n = 0;
    for (; envp[n]; n++)
        if (!strncmp(envp[n], "TERMINFO=", 9))
            at = n;
    if (at < 0)
        return NULL;
    const char *dir = envp[at] + 9;
    DIR *d = opendir(dir);
    if (!d)
        return NULL;
    char hex[64][3];
    int nhex = 0, letters = 0;
    struct dirent *e;
    while ((e = readdir(d))) {
        const char *m = e->d_name;
        if (strlen(m) == 1 && m[0] != '.')
            letters = 1;
        else if (strlen(m) == 2 && strchr("0123456789abcdefABCDEF", m[0]) && strchr("0123456789abcdefABCDEF", m[1])
                 && nhex < 64)
            memcpy(hex[nhex++], m, 3);
    }
    closedir(d);
    if (letters || !nhex)
        return NULL;
    const char *cache = getenv("XDG_CACHE_HOME"), *home = getenv("HOME");
    unsigned long h = 5381;
    for (const char *c = dir; *c; c++)
        h = h * 33 + (unsigned char)*c;
    char base[PATH_MAX], target[PATH_MAX], link[PATH_MAX + 8];
    if (cache && *cache)
        snprintf(base, sizeof base, "%s/ferry", cache);
    else if (home && *home) {
        snprintf(base, sizeof base, "%s/.cache", home);
        mkdir(base, 0755);
        snprintf(base, sizeof base, "%s/.cache/ferry", home);
    } else
        return NULL;
    mkdir(base, 0755);
    char compat[PATH_MAX + 32];
    snprintf(compat, sizeof compat, "%s/terminfo-%lx", base, h);
    mkdir(compat, 0755);
    for (int i = 0; i < nhex; i++) {
        unsigned code = (unsigned)strtoul(hex[i], NULL, 16);
        if (code <= 0x20 || code >= 0x7f || code == '/')
            continue;
        snprintf(target, sizeof target, "%s/%s", dir, hex[i]);
        snprintf(link, sizeof link, "%s/%c", compat, (char)code);
        char now[PATH_MAX];
        ssize_t r = readlink(link, now, sizeof now - 1);
        if (r >= 0) {
            now[r] = 0;
            if (!strcmp(now, target))
                continue;
            unlink(link);
        }
        if (symlink(target, link) != 0 && errno != EEXIST)
            return NULL;
    }
    char **env = calloc((size_t)n + 1, sizeof *env);
    char *value = malloc(strlen(compat) + 10);
    if (!env || !value) {
        free(env);
        free(value);
        return NULL;
    }
    sprintf(value, "TERMINFO=%s", compat);
    for (int i = 0; i < n; i++)
        env[i] = i == at ? value : envp[i];
    return env;
}

static void terminfo_env_free(char **env)
{
    if (!env)
        return;
    for (int i = 0; env[i]; i++)
        if (!strncmp(env[i], "TERMINFO=", 9)) {
            free(env[i]);
            break;
        }
    free(env);
}

/* ---- getconf's Mac-only names -----------------------------------------------------
 * A Mac's getconf knows the per-user temporary and cache folders
 * (DARWIN_USER_TEMP_DIR, DARWIN_USER_CACHE_DIR), and apps ask for them
 * through a shell: Pearcleaner runs bash -c "echo $(getconf
 * DARWIN_USER_CACHE_DIR)" to know where apps leave their caches. This
 * system's getconf doesn't, so a shell command that asks for one gets a
 * folder at the front of its PATH where a small getconf answers those
 * names as Ferry's confstr does (libc_audacity.c) and hands every other
 * to the real one; one that runs getconf itself for one runs that script
 * (freemac 1.304). */
static const char getconf_script[] =
    "#!/bin/sh\n"
    "# Written by Ferry: the Mac's per-user folder names, which this system's\n"
    "# getconf doesn't know; every other name goes to the real getconf.\n"
    "slash() { case \"$1\" in */) echo \"$1\" ;; *) echo \"$1/\" ;; esac; }\n"
    "case \"$1\" in\n"
    "DARWIN_USER_DIR|DARWIN_USER_TEMP_DIR) slash \"${TMPDIR:-/tmp}\" ;;\n"
    "DARWIN_USER_CACHE_DIR)\n"
    "    if [ -n \"$XDG_CACHE_HOME\" ]; then slash \"$XDG_CACHE_HOME\"; else slash \"${HOME:-/tmp}/.cache\"; fi ;;\n"
    "*) for g in /usr/bin/getconf /bin/getconf; do [ -x \"$g\" ] && exec \"$g\" \"$@\"; done\n"
    "   echo \"getconf: not found\" >&2; exit 127 ;;\n"
    "esac\n";

/* The folder holding the script, written when missing or changed; NULL
 * when there is nowhere to write it. */
static const char *getconf_dir(void)
{
    static char dir[PATH_MAX];
    const char *cache = getenv("XDG_CACHE_HOME"), *home = getenv("HOME");
    char base[PATH_MAX];
    if (cache && *cache)
        snprintf(base, sizeof base, "%s/ferry", cache);
    else if (home && *home) {
        snprintf(base, sizeof base, "%s/.cache", home);
        mkdir(base, 0755);
        snprintf(base, sizeof base, "%s/.cache/ferry", home);
    } else
        return NULL;
    mkdir(base, 0755);
    snprintf(dir, sizeof dir, "%s/macbin", base);
    mkdir(dir, 0755);
    char file[PATH_MAX + 16];
    snprintf(file, sizeof file, "%s/getconf", dir);
    char now[sizeof getconf_script + 1];
    int fd = open(file, O_RDONLY | O_CLOEXEC);
    ssize_t r = fd >= 0 ? read(fd, now, sizeof now) : -1;
    if (fd >= 0)
        close(fd);
    if (r == (ssize_t)strlen(getconf_script) && !memcmp(now, getconf_script, (size_t)r) && access(file, X_OK) == 0)
        return dir;
    char tmp[PATH_MAX + 32];
    snprintf(tmp, sizeof tmp, "%s.%d", file, (int)getpid());
    fd = open(tmp, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0755);
    if (fd < 0)
        return NULL;
    size_t len = strlen(getconf_script);
    int ok = write(fd, getconf_script, len) == (ssize_t)len;
    close(fd);
    if (!ok || rename(tmp, file) != 0) {
        unlink(tmp);
        return NULL;
    }
    return dir;
}

static int asks_darwin_getconf(char *const argv[])
{
    for (int i = 0; argv && argv[i]; i++)
        if (strstr(argv[i], "getconf") && strstr(argv[i], "DARWIN_USER_"))
            return 1;
    return 0;
}

/* The environment with the script's folder first on PATH, for a command
 * that asks getconf for a Mac-only name; the caller's to free with
 * getconf_env_free, NULL when nothing changed. */
static char **getconf_env(char *const argv[], char *const envp[])
{
    if (!envp || !asks_darwin_getconf(argv))
        return NULL;
    const char *dir = getconf_dir();
    if (!dir)
        return NULL;
    int n = 0, at = -1;
    for (; envp[n]; n++)
        if (!strncmp(envp[n], "PATH=", 5))
            at = n;
    const char *old = at >= 0 ? envp[at] + 5 : "/usr/local/bin:/usr/bin:/bin";
    char **env = calloc((size_t)n + 2, sizeof *env);
    char *value = malloc(strlen(dir) + strlen(old) + 8);
    if (!env || !value) {
        free(env);
        free(value);
        return NULL;
    }
    sprintf(value, "PATH=%s:%s", dir, old);
    for (int i = 0; i < n; i++)
        env[i] = i == at ? value : envp[i];
    if (at < 0)
        env[n] = value;
    return env;
}

static void getconf_env_free(char **env)
{
    if (!env)
        return;
    for (int i = 0; env[i]; i++)
        if (!strncmp(env[i], "PATH=", 5)) {
            free(env[i]);
            break;
        }
    free(env);
}

/* getconf run directly for a Mac-only name: the script in its place, as
 * "/bin/sh SCRIPT NAME..."; the caller's to free, NULL otherwise. */
static char **getconf_argv(const char *path, char *const argv[], char *script, size_t size)
{
    const char *base = path ? strrchr(path, '/') : NULL;
    base = base ? base + 1 : path;
    if (!base || strcmp(base, "getconf") || !argv || !argv[0] || !argv[1] || strncmp(argv[1], "DARWIN_USER_", 12))
        return NULL;
    const char *dir = getconf_dir();
    if (!dir)
        return NULL;
    snprintf(script, size, "%s/getconf", dir);
    int argc = 0;
    while (argv[argc])
        argc++;
    char **av = calloc((size_t)argc + 2, sizeof *av);
    if (!av)
        return NULL;
    av[0] = "/bin/sh";
    av[1] = script;
    for (int i = 1; i < argc; i++)
        av[i + 1] = argv[i];
    return av;
}

static int mac_execve(const char *path, char *const argv[], char *const envp[]);

/* POSIX_SPAWN_SETEXEC, an Apple extension: posix_spawn replaces this
 * process as execve does, after the file actions and attributes take effect
 * here; it returns only when that fails, with the error. Python.org's
 * framework launchers start the app's Python so (Thonny, freemac 1.NEXT). */
static int spawn_exec(const char *path, struct mac_actions *const *mfa, const struct mac_spawnattr *ma,
                      char *const argv[], char *const envp[])
{
    int kept[1024], nkept = 0;
    for (int i = 0; mfa && *mfa && i < (*mfa)->n; i++) {
        const struct action *a = &(*mfa)->a[i];
        int r = 0;
        switch (a->kind) {
        case A_OPEN: {
            int fd = open(a->path, ferry_open_flags_to_linux(a->oflag), a->mode);
            if (fd < 0)
                return spawn_err(errno);
            if (fd != a->fd) {
                r = dup2(fd, a->fd);
                close(fd);
            }
            break;
        }
        case A_CLOSE: r = close(a->fd); break;
        case A_DUP2: r = dup2(a->fd, a->newfd); break;
        case A_CHDIR: r = chdir(a->path); break;
        case A_FCHDIR: r = fchdir(a->fd); break;
        case A_INHERIT: break;
        }
        if (r < 0)
            return spawn_err(errno);
        int target = a->kind == A_DUP2 ? a->newfd : a->kind == A_OPEN || a->kind == A_INHERIT ? a->fd : -1;
        if (target >= 0 && nkept < 1024)
            kept[nkept++] = target;
    }
    if (ma->flags & MAC_POSIX_SPAWN_CLOEXEC_DEFAULT) {
        DIR *d = opendir("/proc/self/fd");
        int own = d ? dirfd(d) : -1;
        struct dirent *e;
        while (d && (e = readdir(d))) {
            if (e->d_name[0] == '.')
                continue;
            int fd = atoi(e->d_name), keep = fd == own;
            for (int k = 0; k < nkept && !keep; k++)
                keep = kept[k] == fd;
            if (!keep)
                fcntl(fd, F_SETFD, fcntl(fd, F_GETFD) | FD_CLOEXEC);
        }
        if (d)
            closedir(d);
    }
    if ((ma->flags & MAC_POSIX_SPAWN_RESETIDS) && (setegid(getgid()) < 0 || seteuid(getuid()) < 0))
        return spawn_err(errno);
    if ((ma->flags & MAC_POSIX_SPAWN_SETPGROUP) && setpgid(0, ma->pgroup) < 0)
        return spawn_err(errno);
    if ((ma->flags & MAC_POSIX_SPAWN_SETSID) && setsid() < 0)
        return spawn_err(errno);
    if (ma->flags & MAC_POSIX_SPAWN_SETSIGDEF) {
        sigset_t def;
        sigset_from_mac(ma->sigdefault, &def);
        for (int sig = 1; sig < NSIG; sig++)
            if (sigismember(&def, sig) == 1)
                signal(sig, SIG_DFL);
    }
    if (ma->flags & MAC_POSIX_SPAWN_SETSIGMASK) {
        sigset_t mask;
        sigset_from_mac(ma->sigmask, &mask);
        sigprocmask(SIG_SETMASK, &mask, NULL);
    }
    mac_execve(path, argv, envp);
    return spawn_err(errno);
}

/* system()'s own shell is waited for by system(), so it is not one of the
 * program's children to reap when SIGCHLD is ignored: noted, it could be
 * reaped first and system() would see no status (freemac 1.399). */
static __thread int spawn_for_system;

static int spawn(pid_t *pid, const char *file, int search, struct mac_actions *const *mfa,
                 struct mac_spawnattr *const *mattr, char *const argv[], char *const envp[])
{
    struct mac_spawnattr none = {0};
    const struct mac_spawnattr *ma = mattr && *mattr ? *mattr : &none;
    if (ma->flags & MAC_POSIX_SPAWN_START_SUSPENDED)
        return spawn_err(ENOTSUP);
    char found[PATH_MAX];
    const char *path = file;
    if (search && !strchr(file, '/') && search_path(file, found, sizeof found))
        path = found;
    if (ma->flags & MAC_POSIX_SPAWN_SETEXEC)
        return spawn_exec(path, mfa, ma, argv, envp);
    path = mac_shell_path(path);

    /* a Mac program runs through Ferry: ferry -- PROGRAM ARGS... */
    char self[PATH_MAX];
    char **mac_argv = NULL;
    const char *exe = path;
    if (strchr(path, '/') && is_mach_o(path)) {
        ssize_t n = readlink("/proc/self/exe", self, sizeof self - 1);
        if (n <= 0)
            return spawn_err(ENOEXEC);
        self[n] = 0;
        int argc = 0;
        while (argv && argv[argc])
            argc++;
        mac_argv = calloc(argc + 4, sizeof *mac_argv);
        if (!mac_argv)
            return spawn_err(ENOMEM);
        mac_argv[0] = "ferry";
        mac_argv[1] = "--";
        mac_argv[2] = (char *)path;
        for (int i = 1; i < argc; i++)
            mac_argv[i + 2] = argv[i];
        exe = self;
        search = 0;
    } else if ((mac_argv = mac_tool_argv(path, argv, self, sizeof self))) {
        exe = self;
        search = 0;
    }

    posix_spawn_file_actions_t fa;
    posix_spawnattr_t attr;
    posix_spawn_file_actions_init(&fa);
    posix_spawnattr_init(&attr);
    int rc = 0;
    int kept[1024], nkept = 0;
    for (int i = 0; mfa && *mfa && i < (*mfa)->n && rc == 0; i++) {
        const struct action *a = &(*mfa)->a[i];
        switch (a->kind) {
        case A_OPEN:
            rc = posix_spawn_file_actions_addopen(&fa, a->fd, a->path, ferry_open_flags_to_linux(a->oflag), a->mode);
            break;
        case A_CLOSE: rc = posix_spawn_file_actions_addclose(&fa, a->fd); break;
        case A_DUP2: rc = posix_spawn_file_actions_adddup2(&fa, a->fd, a->newfd); break;
        case A_CHDIR: rc = posix_spawn_file_actions_addchdir_np(&fa, a->path); break;
        case A_FCHDIR: rc = posix_spawn_file_actions_addfchdir_np(&fa, a->fd); break;
        case A_INHERIT: break;
        }
        int target = a->kind == A_DUP2 ? a->newfd : a->kind == A_OPEN || a->kind == A_INHERIT ? a->fd : -1;
        if (target >= 0 && nkept < 1024)
            kept[nkept++] = target;
    }
    if (rc == 0 && (ma->flags & MAC_POSIX_SPAWN_CLOEXEC_DEFAULT)) {
        /* every descriptor open now that no action names, closed last */
        DIR *d = opendir("/proc/self/fd");
        int own = d ? dirfd(d) : -1;
        struct dirent *e;
        while (d && (e = readdir(d)) && rc == 0) {
            if (e->d_name[0] == '.')
                continue;
            int fd = atoi(e->d_name), keep = fd == own;
            for (int k = 0; k < nkept && !keep; k++)
                keep = kept[k] == fd;
            if (!keep)
                rc = posix_spawn_file_actions_addclose(&fa, fd);
        }
        if (d)
            closedir(d);
    }
    short flags = 0;
    if (ma->flags & MAC_POSIX_SPAWN_RESETIDS)
        flags |= POSIX_SPAWN_RESETIDS;
    if (ma->flags & MAC_POSIX_SPAWN_SETPGROUP) {
        flags |= POSIX_SPAWN_SETPGROUP;
        posix_spawnattr_setpgroup(&attr, ma->pgroup);
    }
    if (ma->flags & MAC_POSIX_SPAWN_SETSIGDEF) {
        sigset_t s;
        sigset_from_mac(ma->sigdefault, &s);
        flags |= POSIX_SPAWN_SETSIGDEF;
        posix_spawnattr_setsigdefault(&attr, &s);
    }
    if (ma->flags & MAC_POSIX_SPAWN_SETSIGMASK) {
        sigset_t s;
        sigset_from_mac(ma->sigmask, &s);
        flags |= POSIX_SPAWN_SETSIGMASK;
        posix_spawnattr_setsigmask(&attr, &s);
    }
    if (ma->flags & MAC_POSIX_SPAWN_SETSID)
        flags |= POSIX_SPAWN_SETSID;
    posix_spawnattr_setflags(&attr, flags);
    if (rc == 0) {
        char script[PATH_MAX + 16];
        char **gc = mac_argv ? NULL : getconf_argv(path, argv, script, sizeof script);
        char **wrapped = mac_argv || gc ? NULL : wrapper_argv(path, argv);
        char **tar = mac_argv || gc || wrapped ? NULL : mac_tar_argv(path, argv);
        char **shs = mac_argv || gc || wrapped || tar || !strchr(path, '/') ? NULL : sh_script_argv(path, argv);
        char *const *av = mac_argv ? mac_argv : gc ? gc : wrapped ? wrapped : tar ? tar : shs ? shs : argv;
        fflush(NULL); /* what the program printed but hasn't written yet isn't the child's */
        char **cenv = ferry_child_env(envp); /* this system's toolkit variables */
        char *const *penv = cenv ? cenv : envp;
        char **fixed = mac_argv ? NULL : terminfo_env(penv);
        char **gcenv = mac_argv ? NULL : getconf_env(argv, fixed ? fixed : penv);
        char *const *ev = gcenv ? gcenv : fixed ? fixed : penv;
        const char *run = gc ? "/bin/sh" : shs ? "/bin/bash" : exe;
        rc = search && !gc && !shs ? posix_spawnp(pid, run, &fa, &attr, av, ev) : posix_spawn(pid, run, &fa, &attr, av, ev);
        if (rc == 0 && pid && !spawn_for_system)
            ferry_note_child(*pid);
        getconf_env_free(gcenv);
        terminfo_env_free(fixed);
        free(cenv);
        wrapper_argv_free(wrapped);
        free(gc);
        free(tar);
        free(shs);
    }
    posix_spawn_file_actions_destroy(&fa);
    posix_spawnattr_destroy(&attr);
    free(mac_argv);
    return rc ? spawn_err(rc) : 0;
}

static int mac_posix_spawn(pid_t *pid, const char *path, struct mac_actions *const *fa,
                           struct mac_spawnattr *const *attr, char *const argv[], char *const envp[])
{
    return spawn(pid, path, 0, fa, attr, argv, envp);
}

static int mac_posix_spawnp(pid_t *pid, const char *file, struct mac_actions *const *fa,
                            struct mac_spawnattr *const *attr, char *const argv[], char *const envp[])
{
    return spawn(pid, file, 1, fa, attr, argv, envp);
}

/* system(3): the shell runs with the program's own list, as on a Mac, so a
 * script it starts sees what the program set and starts Mac programs
 * through Ferry (Synfig, freemac 1.395, Ferry 0.211.0: its launcher runs its
 * script with system, and the script sets GTK's variables for the program
 * it starts). The caller ignores interrupt and quit while it waits. */
static int mac_system(const char *cmd)
{
    if (!cmd)
        return 1;
    char *argv[] = {"sh", "-c", (char *)cmd, NULL};
    struct sigaction ign = {.sa_handler = SIG_IGN}, old_int, old_quit;
    sigemptyset(&ign.sa_mask);
    sigaction(SIGINT, &ign, &old_int);
    sigaction(SIGQUIT, &ign, &old_quit);
    pid_t pid = -1;
    int status = -1;
    spawn_for_system = 1;
    int spawned = spawn(&pid, "/bin/sh", 0, NULL, NULL, argv, *ferry_program_environ());
    spawn_for_system = 0;
    if (spawned == 0) {
        while (waitpid(pid, &status, 0) < 0)
            if (errno != EINTR) {
                status = -1;
                break;
            }
    } else {
        status = 127 << 8;
    }
    int e = errno;
    sigaction(SIGINT, &old_int, NULL);
    sigaction(SIGQUIT, &old_quit, NULL);
    errno = e;
    return status;
}

/* ---- exec ------------------------------------------------------------------------ */

/* execve(2) and the rest of the exec family: a Mac program becomes Ferry
 * running it (ferry -- PROGRAM ARGS...), as posix_spawn starts one, so an
 * app whose bundle executable is a small launcher that execs the real
 * program (Audacity's Wrapper) carries on. Anything else is this system's
 * exec. */
static int login_exec(char *const argv[], char *const envp[]);

static int execve_with(const char *path, char *const argv[], char *const envp[]);

/* the programs a program becomes get this system's toolkit variables */
static int mac_execve(const char *path, char *const argv[], char *const envp[])
{
    char **cenv = ferry_child_env(envp);
    int rc = execve_with(path, argv, cenv ? cenv : envp);
    int e = errno;
    free(cenv);
    errno = e;
    return rc;
}

static int execve_with(const char *path, char *const argv[], char *const envp[])
{
    if (path && !strcmp(path, "/usr/bin/login") && argv && argv[0])
        return login_exec(argv, envp);
    path = mac_shell_path(path);
    if (path && strchr(path, '/') && is_mach_o(path)) {
        char self[PATH_MAX];
        ssize_t n = readlink("/proc/self/exe", self, sizeof self - 1);
        if (n <= 0) {
            errno = ENOEXEC;
            return -1;
        }
        self[n] = 0;
        int argc = 0;
        while (argv && argv[argc])
            argc++;
        char **av = calloc(argc + 4, sizeof *av);
        if (!av) {
            errno = ENOMEM;
            return -1;
        }
        av[0] = "ferry";
        av[1] = "--";
        av[2] = (char *)path;
        for (int i = 1; i < argc; i++)
            av[i + 2] = argv[i];
        fflush(NULL);
        execve(self, av, envp);
        int e = errno;
        free(av);
        errno = e;
        return -1;
    }
    fflush(NULL);
    char self[PATH_MAX];
    char **tool = mac_tool_argv(path, argv, self, sizeof self);
    if (tool) {
        execve(self, tool, envp);
        int e = errno;
        free(tool);
        errno = e;
        return -1;
    }
    char **fixed = terminfo_env(envp);
    char **gcenv = getconf_env(argv, fixed ? fixed : envp);
    char script[PATH_MAX + 16];
    char **gc = getconf_argv(path, argv, script, sizeof script);
    char **wrapped = gc ? NULL : wrapper_argv(path, argv);
    char **tar = gc || wrapped ? NULL : mac_tar_argv(path, argv);
    char **shs = gc || wrapped || tar ? NULL : sh_script_argv(path, argv);
    int rc = execve(gc ? "/bin/sh" : shs ? "/bin/bash" : path, gc ? gc : wrapped ? wrapped : tar ? tar : shs ? shs : argv,
                    gcenv ? gcenv : fixed ? fixed : envp);
    int e = errno;
    getconf_env_free(gcenv);
    terminfo_env_free(fixed);
    wrapper_argv_free(wrapped);
    free(gc);
    free(tar);
    free(shs);
    errno = e;
    return rc;
}

/* /usr/bin/login, which this system's login can't stand in for (it asks
 * for a password on a terminal): a Mac terminal app starts its shell as
 * "login -f -l -p USER PROGRAM ARGS..." (kitty does). Done as the login(1)
 * Mac man page describes it, for the user already running and no one else:
 * -f skips the password, -p keeps the environment (else only TERM is kept),
 * -l asks for the program not to be started as a login shell, -q and
 * -h HOST change nothing here. HOME, SHELL, USER and LOGNAME are set to the
 * user's; with no -l the home directory becomes the current one and the
 * shell's name starts with "-". With no program it is the user's shell. */
static int login_exec(char *const argv[], char *const envp[])
{
    int keep_env = 0, not_login = 0, i = 1;
    for (; argv[i] && argv[i][0] == '-' && argv[i][1]; i++) {
        if (!strcmp(argv[i], "--")) {
            i++;
            break;
        }
        for (const char *o = argv[i] + 1; *o; o++) {
            if (*o == 'p')
                keep_env = 1;
            else if (*o == 'l')
                not_login = 1;
            else if (*o == 'h' && argv[i + 1]) {
                i++;
                break;
            } else if (*o != 'f' && *o != 'q') {
                errno = EINVAL;
                return -1;
            }
        }
    }
    struct passwd *pw = getpwuid(getuid());
    if (!pw || (argv[i] && strcmp(argv[i], pw->pw_name))) {
        errno = EPERM;
        return -1;
    }
    const char *shell = pw->pw_shell && *pw->pw_shell ? pw->pw_shell : "/bin/sh";
    char *const *prog = argv[i] ? argv + i + 1 : argv + i;
    size_t n = 0;
    while (keep_env && envp && envp[n])
        n++;
    char **env = calloc(n + 8, sizeof *env);
    if (!env) {
        errno = ENOMEM;
        return -1;
    }
    size_t e = 0;
    static const char *const set[] = {"HOME=", "SHELL=", "USER=", "LOGNAME="};
    for (size_t k = 0; k < n; k++) {
        int skip = 0;
        for (size_t s = 0; s < 4; s++)
            skip |= !strncmp(envp[k], set[s], strlen(set[s]));
        if (!skip)
            env[e++] = envp[k];
    }
    if (!keep_env)
        for (size_t k = 0; envp && envp[k]; k++)
            if (!strncmp(envp[k], "TERM=", 5))
                env[e++] = envp[k];
    char home[PATH_MAX + 8], sh[PATH_MAX + 8], user[300], logname[300];
    snprintf(home, sizeof home, "HOME=%s", pw->pw_dir);
    snprintf(sh, sizeof sh, "SHELL=%s", shell);
    snprintf(user, sizeof user, "USER=%s", pw->pw_name);
    snprintf(logname, sizeof logname, "LOGNAME=%s", pw->pw_name);
    env[e++] = home;
    env[e++] = sh;
    env[e++] = user;
    env[e++] = logname;
    if (!not_login && pw->pw_dir)
        if (chdir(pw->pw_dir) != 0) { /* stays where it is, as login does */ }
    int rc;
    if (*prog) {
        rc = mac_execve(prog[0], prog, env);
    } else {
        const char *base = strrchr(shell, '/') ? strrchr(shell, '/') + 1 : shell;
        char name[PATH_MAX];
        snprintf(name, sizeof name, "%s%s", not_login ? "" : "-", base);
        char *av[] = {name, NULL};
        rc = mac_execve(shell, av, env);
    }
    int err = errno;
    free(env);
    errno = err;
    return rc;
}

static int mac_execv(const char *path, char *const argv[])
{
    /* a Mac program's own list, with the variables it set for its toolkit */
    return mac_execve(path, argv, *ferry_program_environ());
}

static int mac_execvpe(const char *file, char *const argv[], char *const envp[])
{
    char found[PATH_MAX];
    if (file && !strchr(file, '/') && *file) {
        if (!search_path(file, found, sizeof found)) {
            errno = ENOENT;
            return -1;
        }
        file = found;
    }
    return mac_execve(file, argv, envp);
}

static int mac_execvp(const char *file, char *const argv[])
{
    /* a Mac program's own list, with the variables it set for its toolkit */
    return mac_execvpe(file, argv, *ferry_program_environ());
}

/* execl, execlp and execle: their arguments, gathered into a list */
#define GATHER(first, ap, out, max)                          \
    do {                                                     \
        int n_ = 0;                                          \
        (out)[n_++] = (char *)(first);                       \
        while (n_ < (max) - 1 && ((out)[n_] = va_arg(ap, char *))) \
            n_++;                                            \
        (out)[n_] = NULL;                                    \
    } while (0)

static int mac_execl(const char *path, const char *arg, ...)
{
    char *av[256];
    va_list ap;
    va_start(ap, arg);
    if (arg)
        GATHER(arg, ap, av, 256);
    else
        av[0] = NULL;
    va_end(ap);
    return mac_execv(path, av);
}

static int mac_execlp(const char *file, const char *arg, ...)
{
    char *av[256];
    va_list ap;
    va_start(ap, arg);
    if (arg)
        GATHER(arg, ap, av, 256);
    else
        av[0] = NULL;
    va_end(ap);
    return mac_execvp(file, av);
}

static int mac_execle(const char *path, const char *arg, ...)
{
    char *av[256];
    va_list ap;
    va_start(ap, arg);
    char **envp;
    if (arg) {
        GATHER(arg, ap, av, 256);
        envp = va_arg(ap, char **);
    } else {
        av[0] = NULL;
        envp = va_arg(ap, char **);
    }
    va_end(ap);
    return mac_execve(path, av, envp);
}

/* ---- glob and fnmatch -------------------------------------------------------------- */

struct mac_glob {
    size_t gl_pathc;
    int gl_matchc;
    size_t gl_offs;
    int gl_flags;
    char **gl_pathv;
    int (*gl_errfunc)(const char *, int);
    void (*gl_closedir)(void *);
    void *(*gl_readdir)(void *);
    void *(*gl_opendir)(const char *);
    int (*gl_lstat)(const char *, void *);
    int (*gl_stat)(const char *, void *);
};

#define MAC_GLOB_APPEND 0x0001
#define MAC_GLOB_DOOFFS 0x0002
#define MAC_GLOB_ERR 0x0004
#define MAC_GLOB_MARK 0x0008
#define MAC_GLOB_NOCHECK 0x0010
#define MAC_GLOB_NOSORT 0x0020
#define MAC_GLOB_BRACE 0x0080
#define MAC_GLOB_MAGCHAR 0x0100
#define MAC_GLOB_NOMAGIC 0x0200
#define MAC_GLOB_TILDE 0x0800
#define MAC_GLOB_NOESCAPE 0x2000

static __thread int (*glob_errfunc)(const char *, int);
static int glob_err_trampoline(const char *path, int err) { return glob_errfunc(path, ferry_errno_to_mac(err)); }

static int mac_glob(const char *pattern, int flags, int (*errfunc)(const char *, int), struct mac_glob *g)
{
    static const struct { int mac, lnx; } bits[] = {
        {MAC_GLOB_ERR, GLOB_ERR},       {MAC_GLOB_MARK, GLOB_MARK},       {MAC_GLOB_NOCHECK, GLOB_NOCHECK},
        {MAC_GLOB_NOSORT, GLOB_NOSORT}, {MAC_GLOB_BRACE, GLOB_BRACE},     {MAC_GLOB_NOMAGIC, GLOB_NOMAGIC},
        {MAC_GLOB_TILDE, GLOB_TILDE},   {MAC_GLOB_NOESCAPE, GLOB_NOESCAPE},
    };
    int lf = 0;
    for (size_t i = 0; i < sizeof bits / sizeof *bits; i++)
        if (flags & bits[i].mac)
            lf |= bits[i].lnx;
    glob_errfunc = errfunc;
    glob_t lg;
    memset(&lg, 0, sizeof lg);
    int rc = glob(pattern, lf, errfunc ? glob_err_trampoline : NULL, &lg);
    size_t offs = flags & MAC_GLOB_DOOFFS ? g->gl_offs : 0;
    size_t old = flags & MAC_GLOB_APPEND && g->gl_pathv ? g->gl_pathc : 0;
    if (!(flags & MAC_GLOB_APPEND) || !g->gl_pathv) {
        g->gl_pathv = NULL;
        g->gl_pathc = 0;
    }
    size_t add = rc == 0 ? lg.gl_pathc : 0;
    char **v = realloc(g->gl_pathv, (offs + old + add + 1) * sizeof *v);
    if (!v) {
        globfree(&lg);
        return -1; /* GLOB_NOSPACE */
    }
    if (!old)
        for (size_t i = 0; i < offs; i++)
            v[i] = NULL;
    for (size_t i = 0; i < add; i++)
        v[offs + old + i] = strdup(lg.gl_pathv[i]);
    v[offs + old + add] = NULL;
    g->gl_pathv = v;
    g->gl_pathc = old + add;
    g->gl_matchc = (int)add;
    g->gl_flags = (flags & ~MAC_GLOB_MAGCHAR) | (lg.gl_flags & GLOB_MAGCHAR ? MAC_GLOB_MAGCHAR : 0);
    globfree(&lg);
    switch (rc) {
    case 0: return 0;
    case GLOB_NOSPACE: return -1;
    case GLOB_ABORTED: return -2;
    case GLOB_NOMATCH: return -3;
    default: return -4; /* GLOB_NOSYS */
    }
}

static void mac_globfree(struct mac_glob *g)
{
    if (!g->gl_pathv)
        return;
    size_t offs = g->gl_flags & MAC_GLOB_DOOFFS ? g->gl_offs : 0;
    for (size_t i = 0; i < g->gl_pathc; i++)
        free(g->gl_pathv[offs + i]);
    free(g->gl_pathv);
    g->gl_pathv = NULL;
    g->gl_pathc = 0;
}

static int mac_fnmatch(const char *pattern, const char *string, int flags)
{
    int lf = (flags & 0x01 ? FNM_NOESCAPE : 0) | (flags & 0x02 ? FNM_PATHNAME : 0) | (flags & 0x04 ? FNM_PERIOD : 0) |
             (flags & 0x08 ? FNM_LEADING_DIR : 0) | (flags & 0x10 ? FNM_CASEFOLD : 0);
    return fnmatch(pattern, string, lf) == 0 ? 0 : 1; /* FNM_NOMATCH */
}

/* ---- termios ------------------------------------------------------------------------- */

/* A Mac's struct termios: four unsigned long flag words, 20 control
 * characters in BSD's order, and the speeds as baud rates. */
#define MAC_NCCS 20
struct mac_termios {
    unsigned long c_iflag, c_oflag, c_cflag, c_lflag;
    unsigned char c_cc[MAC_NCCS];
    unsigned long c_ispeed, c_ospeed;
};

struct flag_pair { unsigned long mac; tcflag_t lnx; };
static const struct flag_pair iflags[] = {
    {0x1, IGNBRK}, {0x2, BRKINT}, {0x4, IGNPAR}, {0x8, PARMRK}, {0x10, INPCK}, {0x20, ISTRIP}, {0x40, INLCR},
    {0x80, IGNCR}, {0x100, ICRNL}, {0x200, IXON}, {0x400, IXOFF}, {0x800, IXANY}, {0x2000, IMAXBEL},
    {0x4000, IUTF8},
};
static const struct flag_pair oflags[] = {
    {0x1, OPOST}, {0x2, ONLCR}, {0x4, XTABS}, {0x10, OCRNL}, {0x20, ONOCR}, {0x40, ONLRET},
};
static const struct flag_pair cflags[] = {
    {0x400, CSTOPB}, {0x800, CREAD}, {0x1000, PARENB}, {0x2000, PARODD}, {0x4000, HUPCL}, {0x8000, CLOCAL},
    {0x30000, CRTSCTS},
};
static const struct flag_pair lflags[] = {
    {0x1, ECHOKE}, {0x2, ECHOE}, {0x4, ECHOK}, {0x8, ECHO}, {0x10, ECHONL}, {0x20, ECHOPRT}, {0x40, ECHOCTL},
    {0x80, ISIG}, {0x100, ICANON}, {0x400, IEXTEN}, {0x800, EXTPROC}, {0x400000, TOSTOP},
    {0x800000, FLUSHO}, {0x20000000, PENDIN}, {0x80000000ul, NOFLSH},
};
/* the Mac's index of each of this system's control characters */
static const struct { int mac, lnx; } ccs[] = {
    {0, VEOF}, {1, VEOL}, {2, VEOL2}, {3, VERASE}, {4, VWERASE}, {5, VKILL}, {6, VREPRINT}, {8, VINTR},
    {9, VQUIT}, {10, VSUSP}, {12, VSTART}, {13, VSTOP}, {14, VLNEXT}, {15, VDISCARD}, {16, VMIN}, {17, VTIME},
};
static const struct { unsigned long baud; speed_t code; } speeds[] = {
    {0, B0}, {50, B50}, {75, B75}, {110, B110}, {134, B134}, {150, B150}, {200, B200}, {300, B300},
    {600, B600}, {1200, B1200}, {1800, B1800}, {2400, B2400}, {4800, B4800}, {9600, B9600},
    {19200, B19200}, {38400, B38400}, {57600, B57600}, {115200, B115200}, {230400, B230400},
};
#define COUNT(a) (sizeof (a) / sizeof *(a))

static tcflag_t flags_to_linux(unsigned long mac, const struct flag_pair *t, size_t n)
{
    tcflag_t out = 0;
    for (size_t i = 0; i < n; i++)
        if ((mac & t[i].mac) == t[i].mac)
            out |= t[i].lnx;
    return out;
}
static unsigned long flags_to_mac(tcflag_t lnx, const struct flag_pair *t, size_t n)
{
    unsigned long out = 0;
    for (size_t i = 0; i < n; i++)
        if ((lnx & t[i].lnx) == t[i].lnx)
            out |= t[i].mac;
    return out;
}
static unsigned long speed_to_mac(speed_t code)
{
    for (size_t i = 0; i < COUNT(speeds); i++)
        if (speeds[i].code == code)
            return speeds[i].baud;
    return 9600;
}
static speed_t speed_to_linux(unsigned long baud)
{
    for (size_t i = 0; i < COUNT(speeds); i++)
        if (speeds[i].baud == baud)
            return speeds[i].code;
    return (speed_t)-1;
}

static void termios_to_mac(const struct termios *l, struct mac_termios *m)
{
    memset(m, 0, sizeof *m);
    m->c_iflag = flags_to_mac(l->c_iflag, iflags, COUNT(iflags));
    m->c_oflag = flags_to_mac(l->c_oflag, oflags, COUNT(oflags));
    m->c_cflag = flags_to_mac(l->c_cflag, cflags, COUNT(cflags)) | ((l->c_cflag & CSIZE) / CS6 * 0x100);
    m->c_lflag = flags_to_mac(l->c_lflag, lflags, COUNT(lflags));
    for (size_t i = 0; i < MAC_NCCS; i++)
        m->c_cc[i] = 0xff; /* _POSIX_VDISABLE: what this system doesn't have */
    for (size_t i = 0; i < COUNT(ccs); i++)
        m->c_cc[ccs[i].mac] = l->c_cc[ccs[i].lnx];
    m->c_ispeed = speed_to_mac(cfgetispeed(l));
    m->c_ospeed = speed_to_mac(cfgetospeed(l));
}

static int termios_to_linux(const struct mac_termios *m, struct termios *l)
{
    memset(l, 0, sizeof *l);
    l->c_iflag = flags_to_linux(m->c_iflag, iflags, COUNT(iflags));
    l->c_oflag = flags_to_linux(m->c_oflag, oflags, COUNT(oflags));
    l->c_cflag = flags_to_linux(m->c_cflag, cflags, COUNT(cflags)) | ((m->c_cflag & 0x300) / 0x100 * CS6);
    l->c_lflag = flags_to_linux(m->c_lflag, lflags, COUNT(lflags));
    for (size_t i = 0; i < COUNT(ccs); i++)
        l->c_cc[ccs[i].lnx] = m->c_cc[ccs[i].mac];
    speed_t in = speed_to_linux(m->c_ispeed), out = speed_to_linux(m->c_ospeed);
    if (in == (speed_t)-1 || out == (speed_t)-1)
        return -1;
    cfsetispeed(l, in);
    cfsetospeed(l, out);
    return 0;
}

static int mac_tcgetattr(int fd, struct mac_termios *m)
{
    struct termios l;
    if (tcgetattr(fd, &l) < 0)
        return -1;
    termios_to_mac(&l, m);
    return 0;
}

static int mac_tcsetattr(int fd, int action, const struct mac_termios *m)
{
    struct termios l, now;
    /* TCSASOFT: leave the hardware settings (c_cflag and the speeds) alone */
    int soft = action & 0x10;
    action &= ~0x10;
    if (action < 0 || action > 2 || termios_to_linux(m, &l) < 0) {
        errno = EINVAL;
        return -1;
    }
    if (soft && tcgetattr(fd, &now) == 0) {
        l.c_cflag = now.c_cflag;
        cfsetispeed(&l, cfgetispeed(&now));
        cfsetospeed(&l, cfgetospeed(&now));
    }
    /* this system's own control characters that a Mac's struct can't hold */
    if (tcgetattr(fd, &now) == 0) {
        l.c_line = now.c_line;
        l.c_cc[VSWTC] = now.c_cc[VSWTC];
    }
    return tcsetattr(fd, action == 0 ? TCSANOW : action == 1 ? TCSADRAIN : TCSAFLUSH, &l);
}

/* the same settings cfmakeraw(3) gives on a Mac */
static void mac_cfmakeraw(struct mac_termios *m)
{
    m->c_iflag &= ~(0x1ul | 0x2 | 0x8 | 0x20 | 0x40 | 0x80 | 0x100 | 0x200 | 0x2000);
    m->c_iflag |= 0x4; /* IGNPAR */
    m->c_oflag &= ~0x1ul;
    m->c_lflag &= ~(0x8ul | 0x10 | 0x100 | 0x80 | 0x400 | 0x20 | 0x40 | 0x1 | 0x2 | 0x4);
    m->c_cflag &= ~(0x300ul | 0x1000);
    m->c_cflag |= 0x300 | 0x800; /* CS8, CREAD */
    m->c_cc[16] = 1; /* VMIN */
    m->c_cc[17] = 0; /* VTIME */
}

static unsigned long mac_cfgetispeed(const struct mac_termios *m) { return m->c_ispeed; }
static unsigned long mac_cfgetospeed(const struct mac_termios *m) { return m->c_ospeed; }
static int set_speed(unsigned long *field, unsigned long baud)
{
    if (speed_to_linux(baud) == (speed_t)-1) {
        errno = EINVAL;
        return -1;
    }
    *field = baud;
    return 0;
}
static int mac_cfsetispeed(struct mac_termios *m, unsigned long baud) { return set_speed(&m->c_ispeed, baud); }
static int mac_cfsetospeed(struct mac_termios *m, unsigned long baud) { return set_speed(&m->c_ospeed, baud); }
static int mac_cfsetspeed(struct mac_termios *m, unsigned long baud)
{
    return set_speed(&m->c_ispeed, baud) < 0 ? -1 : set_speed(&m->c_ospeed, baud);
}

/* a Mac numbers the queues and flow actions from 1, this system from 0 */
static int mac_tcflush(int fd, int which)
{
    if (which < 1 || which > 3) {
        errno = EINVAL;
        return -1;
    }
    return tcflush(fd, which == 1 ? TCIFLUSH : which == 2 ? TCOFLUSH : TCIOFLUSH);
}
static int mac_tcflow(int fd, int action)
{
    static const int to[] = {0, TCOOFF, TCOON, TCIOFF, TCION};
    if (action < 1 || action > 4) {
        errno = EINVAL;
        return -1;
    }
    return tcflow(fd, to[action]);
}

/* a pseudo-terminal's controlling side, opened with the Mac's O_ flags */
static int mac_posix_openpt(int flags) { return posix_openpt(ferry_open_flags_to_linux(flags)); }

/* A pseudo-terminal pair, as openpty(3) gives it on a Mac: the controlling
 * side, the terminal side opened as the program's, its name, and the
 * settings and size to start with. Terminal apps (kitty) make their shell's
 * terminal this way (freemac 1.268). The name buffer must be big enough for
 * any terminal's name, as on a Mac. */
static int mac_openpty(int *amaster, int *aslave, char *name, const struct mac_termios *tio, const struct winsize *ws)
{
    int m = posix_openpt(O_RDWR | O_NOCTTY | O_CLOEXEC);
    if (m < 0)
        return -1;
    char *path;
    int s = -1;
    if (grantpt(m) < 0 || unlockpt(m) < 0 || !(path = ptsname(m)) || (s = open(path, O_RDWR | O_NOCTTY)) < 0)
        goto fail;
    if (tio) {
        struct termios l;
        if (tcgetattr(s, &l) < 0)
            goto fail;
        if (termios_to_linux(tio, &l) < 0) {
            errno = EINVAL;
            goto fail;
        }
        if (tcsetattr(s, TCSAFLUSH, &l) < 0)
            goto fail;
    }
    /* struct winsize is the same four shorts on both */
    if (ws && ioctl(s, TIOCSWINSZ, ws) < 0)
        goto fail;
    if (name)
        strcpy(name, path);
    /* the descriptors a caller gets from openpty stay open across exec */
    fcntl(m, F_SETFD, 0);
    *amaster = m;
    *aslave = s;
    return 0;
fail:;
    int e = errno;
    close(m);
    if (s >= 0)
        close(s);
    errno = e;
    return -1;
}

/* login_tty(3): make fd the calling process's controlling terminal and its
 * standard input, output and error, in a new session. */
static int mac_login_tty(int fd)
{
    setsid();
    if (ioctl(fd, TIOCSCTTY, 0) < 0)
        return -1;
    dup2(fd, 0);
    dup2(fd, 1);
    dup2(fd, 2);
    if (fd > 2)
        close(fd);
    return 0;
}

/* ---- uuid(3) ---------------------------------------------------------------- */
static void mac_uuid_clear(unsigned char *uu) { memset(uu, 0, 16); }
static int mac_uuid_compare(const unsigned char *a, const unsigned char *b) { return memcmp(a, b, 16); }
static void mac_uuid_copy(unsigned char *dst, const unsigned char *src) { memmove(dst, src, 16); }
static int mac_uuid_is_null(const unsigned char *uu)
{
    for (int i = 0; i < 16; i++)
        if (uu[i])
            return 0;
    return 1;
}
static void mac_uuid_generate_random(unsigned char *out)
{
    size_t got = 0;
    while (got < 16) {
        ssize_t n = getrandom(out + got, 16 - got, 0);
        if (n > 0)
            got += (size_t)n;
        else if (errno != EINTR)
            break;
    }
    if (got < 16) { /* no random source: still a distinct value */
        struct timespec ts;
        clock_gettime(CLOCK_REALTIME, &ts);
        uint64_t x = ((uint64_t)ts.tv_sec * 1000000000u + (uint64_t)ts.tv_nsec) ^ ((uint64_t)getpid() << 32);
        for (size_t i = got; i < 16; i++) {
            x = x * 6364136223846793005u + 1442695040888963407u;
            out[i] = (unsigned char)(x >> 56);
        }
    }
    out[6] = (unsigned char)((out[6] & 0x0f) | 0x40); /* version 4 */
    out[8] = (unsigned char)((out[8] & 0x3f) | 0x80); /* RFC 4122 variant */
}
static void unparse(const unsigned char *uu, char *out, const char *digits)
{
    char *p = out;
    for (int i = 0; i < 16; i++) {
        if (i == 4 || i == 6 || i == 8 || i == 10)
            *p++ = '-';
        *p++ = digits[uu[i] >> 4];
        *p++ = digits[uu[i] & 15];
    }
    *p = 0;
}
/* uuid_unparse writes capitals on a Mac */
static void mac_uuid_unparse_upper(const unsigned char *uu, char *out) { unparse(uu, out, "0123456789ABCDEF"); }
static void mac_uuid_unparse_lower(const unsigned char *uu, char *out) { unparse(uu, out, "0123456789abcdef"); }
static int hex_digit(char c)
{
    return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
}
/* 0 when the text is a UUID in its 36-character form, -1 otherwise */
static int mac_uuid_parse(const char *in, unsigned char *uu)
{
    unsigned char b[16];
    if (!in || strlen(in) < 36)
        return -1;
    for (int i = 0, k = 0; i < 36;) {
        if (i == 8 || i == 13 || i == 18 || i == 23) {
            if (in[i++] != '-')
                return -1;
            continue;
        }
        int hi = hex_digit(in[i]), lo = hex_digit(in[i + 1]);
        if (hi < 0 || lo < 0)
            return -1;
        b[k++] = (unsigned char)(hi << 4 | lo);
        i += 2;
    }
    if (in[36] && in[36] != ' ' && in[36] != '\n')
        return -1;
    memcpy(uu, b, 16);
    return 0;
}

/* IINA (freemac 1.262): what its bundled libraries (glib, libarchive,
 * gnutls) ask of a Mac's C library. issetugid(2): Ferry never runs a
 * program set-user-ID. pthread_atfork(3) is this system's: fork in Ferry is
 * this system's fork, so its handlers run as they would on a Mac.
 * __mb_cur_max is the variable an older SDK's MB_CUR_MAX reads: the most
 * bytes one character takes in the program's encoding, UTF-8, which a Mac
 * gives as 6. */
static int mac_issetugid(void) { return 0; }
static int mac_pthread_atfork(void (*prepare)(void), void (*parent)(void), void (*child)(void))
{
    return pthread_atfork(prepare, parent, child);
}
static int mac_mb_cur_max_variable = 6;


/* ---- older and lower-level calls (freemac 1.361, Natron) -------------------------
 * Natron's Python, its OpenMP runtime and its own code call these. */

#define MAC_AT_FDCWD (-2)
#define MAC_AT_SYMLINK_NOFOLLOW 0x20
#define MAC_AT_SYMLINK_FOLLOW 0x40

static int at_dir(int fd) { return fd == MAC_AT_FDCWD ? AT_FDCWD : fd; }

/* A Mac has no /proc. Portable code that asks /proc/self/exe for its own
 * program first and falls back to the Mac's call when that fails would get
 * Ferry here, and look for its helper apps beside Ferry (ONLYOFFICE did):
 * the link to this process's program is the Mac program's path, as
 * _NSGetExecutablePath gives it (freemac 1.380). */
static int own_exe_link(int fd, const char *path)
{
    if (!path)
        return 0;
    if (fd != MAC_AT_FDCWD && path[0] != '/')
        return 0;
    if (!strcmp(path, "/proc/self/exe") || !strcmp(path, "/proc/thread-self/exe"))
        return 1;
    char mine[64];
    snprintf(mine, sizeof mine, "/proc/%d/exe", (int)getpid());
    return !strcmp(path, mine);
}

static ssize_t own_exe(char *buf, size_t size)
{
    const char *p = ferry_program_path();
    size_t n = strlen(p);
    if (n > size)
        n = size; /* readlink cuts it short, with no zero byte */
    memcpy(buf, p, n);
    return (ssize_t)n;
}

/* Ferry's own frameworks still need Ferry itself, to run it again or to
 * name it in a login item's or a script's command: they ask here, and the
 * Mac program's readlink of /proc/self/exe gives the app (freemac 1.380). */
ssize_t ferry_self_exe(char *buf, size_t size)
{
    return readlink("/proc/self/exe", buf, size);
}

static ssize_t mac_readlinkat(int fd, const char *path, char *buf, size_t size)
{
    if (own_exe_link(fd, path) && ferry_program_path()[0])
        return own_exe(buf, size);
    return readlinkat(at_dir(fd), path, buf, size);
}

static ssize_t mac_readlink(const char *path, char *buf, size_t size)
{
    return mac_readlinkat(MAC_AT_FDCWD, path, buf, size);
}

static int mac_symlinkat(const char *target, int fd, const char *path) { return symlinkat(target, at_dir(fd), path); }

static int mac_linkat(int fd1, const char *from, int fd2, const char *to, int flags)
{
    return linkat(at_dir(fd1), from, at_dir(fd2), to, (flags & MAC_AT_SYMLINK_FOLLOW) ? AT_SYMLINK_FOLLOW : 0);
}

static int mac_fchownat(int fd, const char *path, uid_t owner, gid_t group, int flags)
{
    return fchownat(at_dir(fd), path, owner, group, (flags & MAC_AT_SYMLINK_NOFOLLOW) ? AT_SYMLINK_NOFOLLOW : 0);
}

static pid_t mac_getpgid(pid_t pid) { return getpgid(pid); }
/* A Mac's setpgrp takes the BSD form's two arguments and does what setpgid does. */
static int mac_setpgrp(pid_t pid, pid_t pgrp) { return setpgid(pid, pgrp); }
static int mac_setreuid(uid_t r, uid_t e) { return setreuid(r, e); }
static int mac_setregid(gid_t r, gid_t e) { return setregid(r, e); }
/* F_ULOCK 0, F_LOCK 1, F_TLOCK 2 and F_TEST 3 on both systems */
static int mac_lockf(int fd, int cmd, off_t len) { return lockf(fd, cmd, len); }

static char *mac_ctermid_r(char *buf)
{
    if (buf)
        strcpy(buf, "/dev/tty");
    return buf;
}

/* CLOCK_REALTIME is 0 on both systems; the others can't be set */
static int mac_clock_settime(int clock, const struct timespec *ts)
{
    if (clock != 0) {
        errno = EINVAL;
        return -1;
    }
    return clock_settime(CLOCK_REALTIME, ts);
}

/* syscall(): only the Mac call numbers that portable code reaches for;
 * thread_selfid (372) answers the kernel's id of this thread, as
 * pthread_threadid_np does. */
static long mac_syscall(long number, ...)
{
    if (number == 372)
        return (long)gettid();
    errno = ENOSYS;
    return -1;
}

/* The compiler's helpers for a number raised to a whole power and for
 * 128-bit division with its remainder. */
static double mac_powidf2(double a, int b)
{
    int neg = b < 0;
    unsigned n = neg ? -(unsigned)b : (unsigned)b;
    double r = 1;
    for (; n; n >>= 1, a *= a)
        if (n & 1)
            r *= a;
    return neg ? 1 / r : r;
}

static float mac_powisf2(float a, int b) { return (float)mac_powidf2(a, b); }

static unsigned __int128 mac_udivmodti4(unsigned __int128 a, unsigned __int128 b, unsigned __int128 *rem)
{
    if (rem)
        *rem = a % b;
    return a / b;
}

/* fmtcheck, from the BSD C library: a format string that came from
 * outside (a translation, a file) is used only when it takes the same
 * arguments as the one the program meant; otherwise the program's own is
 * used. libmagic checks its descriptions this way (ImHex, freemac 1.381).
 * Our own code, from the BSD manual page. */
enum { FMT_END, FMT_INT, FMT_LONG, FMT_LLONG, FMT_SIZE, FMT_DOUBLE, FMT_LDOUBLE, FMT_STRING, FMT_WSTRING,
       FMT_WINT, FMT_POINTER, FMT_COUNT, FMT_BAD };

/* The next argument a format takes: each '*' of a width or precision takes
 * an int before the conversion's own argument. */
struct fmt_walk {
    const char *s;
    int stars, pending;
};

static int fmt_conversion(struct fmt_walk *w)
{
    const char *s = w->s;
    for (;;) {
        s = strchr(s, '%');
        if (!s) {
            w->s = NULL;
            return FMT_END;
        }
        s++;
        if (*s != '%')
            break;
        s++;
    }
    size_t digits = strspn(s, "0123456789");
    if (digits && s[digits] == '$')
        return FMT_BAD; /* numbered arguments aren't checked */
    s += strspn(s, "#0- +'");
    if (*s == '*')
        w->stars++, s++;
    s += strspn(s, "0123456789");
    if (*s == '.') {
        s++;
        if (*s == '*')
            w->stars++, s++;
        s += strspn(s, "0123456789");
    }
    int len = 0; /* 1 long, 2 long long, 3 size, 4 long double */
    if (s[0] == 'h')
        s += s[1] == 'h' ? 2 : 1;
    else if (s[0] == 'l' && s[1] == 'l')
        len = 2, s += 2;
    else if (s[0] == 'l')
        len = 1, s++;
    else if (s[0] == 'q' || s[0] == 'j')
        len = 2, s++;
    else if (s[0] == 'z' || s[0] == 't')
        len = 3, s++;
    else if (s[0] == 'L')
        len = 4, s++;
    char c = *s;
    w->s = c ? s + 1 : s;
    switch (c) {
    case 'd': case 'i': case 'o': case 'u': case 'x': case 'X':
        return len == 1 ? FMT_LONG : len == 2 ? FMT_LLONG : len == 3 ? FMT_SIZE : len == 4 ? FMT_BAD : FMT_INT;
    case 'c':
        return len == 1 ? FMT_WINT : len ? FMT_BAD : FMT_INT;
    case 'C':
        return FMT_WINT;
    case 'e': case 'E': case 'f': case 'F': case 'g': case 'G': case 'a': case 'A':
        return len == 4 ? FMT_LDOUBLE : len <= 1 ? FMT_DOUBLE : FMT_BAD;
    case 's':
        return len == 1 ? FMT_WSTRING : len ? FMT_BAD : FMT_STRING;
    case 'S':
        return FMT_WSTRING;
    case 'p':
        return FMT_POINTER;
    case 'n':
        return FMT_COUNT;
    default:
        return FMT_BAD;
    }
}

static int fmt_next(struct fmt_walk *w)
{
    if (w->stars) {
        w->stars--;
        return FMT_INT;
    }
    if (w->pending) {
        int t = w->pending;
        w->pending = 0;
        return t;
    }
    if (!w->s)
        return FMT_END;
    int t = fmt_conversion(w);
    if (w->stars) {
        w->pending = t;
        w->stars--;
        return FMT_INT;
    }
    return t;
}

static const char *mac_fmtcheck(const char *suspect, const char *wanted)
{
    if (!suspect)
        return wanted;
    struct fmt_walk a = {suspect, 0, 0}, b = {wanted, 0, 0};
    for (;;) {
        int ta = fmt_next(&a), tb = fmt_next(&b);
        if (ta == FMT_END)
            return suspect; /* it may take fewer arguments than the program passes */
        if (ta == FMT_BAD || ta != tb)
            return wanted;
    }
}

const struct ferry_symbol ferry_libc_apps_symbols[] = {
    {"fmtcheck", mac_fmtcheck},
    {"uuid_clear", mac_uuid_clear},
    {"uuid_compare", mac_uuid_compare},
    {"uuid_copy", mac_uuid_copy},
    {"uuid_is_null", mac_uuid_is_null},
    {"uuid_generate", mac_uuid_generate_random},
    {"uuid_generate_random", mac_uuid_generate_random},
    {"uuid_generate_time", mac_uuid_generate_random},
    {"uuid_parse", mac_uuid_parse},
    {"uuid_unparse", mac_uuid_unparse_upper},
    {"uuid_unparse_upper", mac_uuid_unparse_upper},
    {"uuid_unparse_lower", mac_uuid_unparse_lower},
    {"posix_openpt", mac_posix_openpt},
    {"openpty", mac_openpty},
    {"login_tty", mac_login_tty},
    /* the same on both systems */
    {"grantpt", grantpt},
    {"unlockpt", unlockpt},
    {"ptsname", ptsname},
    {"tcgetattr", mac_tcgetattr},
    {"tcsetattr", mac_tcsetattr},
    {"cfmakeraw", mac_cfmakeraw},
    {"cfgetispeed", mac_cfgetispeed},
    {"cfgetospeed", mac_cfgetospeed},
    {"cfsetispeed", mac_cfsetispeed},
    {"cfsetospeed", mac_cfsetospeed},
    {"cfsetspeed", mac_cfsetspeed},
    {"tcflush", mac_tcflush},
    {"tcflow", mac_tcflow},
    /* the same on both systems */
    {"tcdrain", tcdrain},
    {"tcsendbreak", tcsendbreak},
    {"tcgetpgrp", tcgetpgrp},
    {"tcsetpgrp", tcsetpgrp},
    {"tcgetsid", tcgetsid},
    {"mach_wait_until", mac_mach_wait_until},
    {"posix_spawn", mac_posix_spawn},
    {"system", mac_system},
    {"execve", mac_execve},
    {"execv", mac_execv},
    {"execvp", mac_execvp},
    {"execl", mac_execl},
    {"execlp", mac_execlp},
    {"execle", mac_execle},
    {"posix_spawnp", mac_posix_spawnp},
    {"posix_spawn_file_actions_init", mac_posix_spawn_file_actions_init},
    {"posix_spawn_file_actions_destroy", mac_posix_spawn_file_actions_destroy},
    {"posix_spawn_file_actions_addopen", mac_posix_spawn_file_actions_addopen},
    {"posix_spawn_file_actions_addclose", mac_posix_spawn_file_actions_addclose},
    {"posix_spawn_file_actions_adddup2", mac_posix_spawn_file_actions_adddup2},
    {"posix_spawn_file_actions_addinherit_np", mac_posix_spawn_file_actions_addinherit_np},
    {"posix_spawn_file_actions_addchdir_np", mac_posix_spawn_file_actions_addchdir_np},
    {"posix_spawn_file_actions_addfchdir_np", mac_posix_spawn_file_actions_addfchdir_np},
    {"posix_spawnattr_init", mac_posix_spawnattr_init},
    {"posix_spawnattr_destroy", mac_posix_spawnattr_destroy},
    {"posix_spawnattr_setflags", mac_posix_spawnattr_setflags},
    {"posix_spawnattr_getflags", mac_posix_spawnattr_getflags},
    {"posix_spawnattr_setsigmask", mac_posix_spawnattr_setsigmask},
    {"posix_spawnattr_getsigmask", mac_posix_spawnattr_getsigmask},
    {"posix_spawnattr_setsigdefault", mac_posix_spawnattr_setsigdefault},
    {"posix_spawnattr_getsigdefault", mac_posix_spawnattr_getsigdefault},
    {"posix_spawnattr_setpgroup", mac_posix_spawnattr_setpgroup},
    {"posix_spawnattr_getpgroup", mac_posix_spawnattr_getpgroup},
    {"posix_spawnattr_setbinpref_np", mac_posix_spawnattr_setbinpref_np},
    {"posix_spawnattr_set_qos_class_np", mac_posix_spawnattr_set_qos_class_np},
    {"glob", mac_glob},
    {"globfree", mac_globfree},
    {"fnmatch", mac_fnmatch},
    {"issetugid", mac_issetugid},
    {"pthread_atfork", mac_pthread_atfork},
    {"readlinkat", mac_readlinkat},
    {"readlink", mac_readlink},
    {"symlinkat", mac_symlinkat},
    {"linkat", mac_linkat},
    {"fchownat", mac_fchownat},
    {"getpgid", mac_getpgid},
    {"setpgrp", mac_setpgrp},
    {"setreuid", mac_setreuid},
    {"setregid", mac_setregid},
    {"lockf", mac_lockf},
    {"ctermid_r", mac_ctermid_r},
    {"clock_settime", mac_clock_settime},
    {"syscall", mac_syscall},
    {"__powidf2", mac_powidf2},
    {"__powisf2", mac_powisf2},
    {"__udivmodti4", mac_udivmodti4},
    {"__mb_cur_max", &mac_mb_cur_max_variable},
    {NULL, NULL},
};
