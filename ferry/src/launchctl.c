/* SPDX-License-Identifier: GPL-3.0-or-later
 * launchctl, the Mac's tool for launchd's jobs, for Mac programs that start
 * it (freemac 1.325). This system has no launchd, so when a Mac program
 * starts launchctl, Ferry runs this instead (ferry --launchctl ARGS). Apps
 * that run in the background put a property list in ~/Library/LaunchAgents
 * and load it: Espanso registers its text-expansion service that way.
 * Written from the launchctl(1) and launchd.plist(5) man pages; our own
 * code.
 *
 * A user agent is a job of the person's session. Here a loaded job is run
 * by a small keeper process of Ferry's, which starts the job's program
 * (through Ferry when it is a Mac program), with the job's variables,
 * folder and output files, and starts it again as KeepAlive asks. What is
 * loaded is noted in $XDG_RUNTIME_DIR/ferry-launchd (else
 * ~/.cache/ferry/launchd), one file per label, and forgotten at logout as
 * launchd forgets. A Mac loads the agents in ~/Library/LaunchAgents again
 * at each login: here each one loaded gets an autostart entry,
 * $XDG_CONFIG_HOME/autostart/ferry-launchd-LABEL.desktop, which loads it
 * at login, until it is unloaded with -w or its property list goes.
 *
 *   load [-w] [-F] PLIST...    unload [-w] PLIST...
 *   start LABEL   stop LABEL   remove LABEL   list [LABEL]
 *   bootstrap gui/UID PLIST... bootout gui/UID[/LABEL] [PLIST...]
 *   kickstart [-k] gui/UID/LABEL   enable|disable gui/UID/LABEL
 *   print gui/UID/LABEL   getenv NAME   setenv NAME VALUE   unsetenv NAME
 *
 * Property lists are read in XML, as apps write agents.
 */
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

int ferry_launchctl(int argc, char **argv);

/* ---- a small XML property-list reader ------------------------------------------ */

enum kind { K_NONE, K_DICT, K_ARRAY, K_STRING, K_TRUE, K_FALSE, K_NUMBER };

struct node {
    enum kind kind;
    char *key;   /* in a dict */
    char *text;  /* a string's or a number's text */
    struct node *child, *next;
};

static void unescape(char *s)
{
    static const struct { const char *from; char to; } e[] = {
        {"&amp;", '&'}, {"&lt;", '<'}, {"&gt;", '>'}, {"&quot;", '"'}, {"&apos;", '\''},
    };
    char *w = s;
    for (const char *r = s; *r;) {
        size_t k = 0;
        while (k < 5 && strncmp(r, e[k].from, strlen(e[k].from)))
            k++;
        if (k < 5) {
            *w++ = e[k].to;
            r += strlen(e[k].from);
        } else {
            *w++ = *r++;
        }
    }
    *w = 0;
}

/* skips spaces, comments and <?xml?>/<!DOCTYPE> */
static const char *skip(const char *p)
{
    for (;;) {
        while (*p && isspace((unsigned char)*p))
            p++;
        if (!strncmp(p, "<!--", 4)) {
            const char *e = strstr(p, "-->");
            p = e ? e + 3 : p + strlen(p);
        } else if (!strncmp(p, "<?", 2) || !strncmp(p, "<!", 2)) {
            const char *e = strchr(p, '>');
            p = e ? e + 1 : p + strlen(p);
        } else {
            return p;
        }
    }
}

/* the text up to </TAG>, unescaped */
static char *text_until(const char **pp, const char *tag)
{
    char close[32];
    snprintf(close, sizeof close, "</%s>", tag);
    const char *e = strstr(*pp, close);
    if (!e)
        return NULL;
    char *t = strndup(*pp, (size_t)(e - *pp));
    if (t)
        unescape(t);
    *pp = e + strlen(close);
    return t;
}

static struct node *parse(const char **pp, int depth)
{
    const char *p = skip(*pp);
    if (*p != '<' || depth > 32)
        return NULL;
    struct node *n = calloc(1, sizeof *n);
    if (!n)
        return NULL;
    char tag[32];
    size_t len = 0;
    p++;
    while (*p && *p != '>' && *p != '/' && !isspace((unsigned char)*p) && len < sizeof tag - 1)
        tag[len++] = *p++;
    tag[len] = 0;
    while (*p && *p != '>' && *p != '/')
        p++;
    int empty = *p == '/';
    p = strchr(p, '>');
    if (!p) {
        free(n);
        return NULL;
    }
    p++;
    if (!strcmp(tag, "plist")) {
        free(n);
        struct node *top = parse(&p, depth + 1);
        *pp = p;
        return top;
    }
    if (!strcmp(tag, "true") || !strcmp(tag, "false")) {
        n->kind = tag[0] == 't' ? K_TRUE : K_FALSE;
        if (!empty) {
            char *t = text_until(&p, tag);
            free(t);
        }
    } else if (!strcmp(tag, "string") || !strcmp(tag, "integer") || !strcmp(tag, "real")
               || !strcmp(tag, "date") || !strcmp(tag, "data")) {
        n->kind = tag[0] == 'i' || tag[0] == 'r' ? K_NUMBER : K_STRING;
        n->text = empty ? strdup("") : text_until(&p, tag);
    } else if (!strcmp(tag, "dict") || !strcmp(tag, "array")) {
        n->kind = tag[0] == 'd' ? K_DICT : K_ARRAY;
        struct node **tail = &n->child;
        while (!empty) {
            p = skip(p);
            if (!strncmp(p, "</", 2)) {
                p = strchr(p, '>');
                p = p ? p + 1 : p;
                break;
            }
            char *key = NULL;
            if (n->kind == K_DICT) {
                if (strncmp(p, "<key>", 5))
                    break;
                p += 5;
                key = text_until(&p, "key");
                if (!key)
                    break;
            }
            struct node *c = parse(&p, depth + 1);
            if (!c) {
                free(key);
                break;
            }
            c->key = key;
            *tail = c;
            tail = &c->next;
        }
    }
    *pp = p ? p : "";
    return n;
}

static void release(struct node *n)
{
    while (n) {
        struct node *next = n->next;
        release(n->child);
        free(n->key);
        free(n->text);
        free(n);
        n = next;
    }
}

static struct node *get(struct node *dict, const char *key)
{
    for (struct node *c = dict ? dict->child : NULL; c; c = c->next)
        if (c->key && !strcmp(c->key, key))
            return c;
    return NULL;
}

static const char *string_of(struct node *dict, const char *key)
{
    struct node *n = get(dict, key);
    return n && n->kind == K_STRING ? n->text : NULL;
}

static int bool_of(struct node *dict, const char *key, int otherwise)
{
    struct node *n = get(dict, key);
    return !n ? otherwise : n->kind == K_TRUE ? 1 : n->kind == K_FALSE ? 0 : otherwise;
}

static struct node *read_plist(const char *path)
{
    FILE *f = fopen(path, "rb");
    if (!f)
        return NULL;
    static char text[1 << 20];
    size_t n = fread(text, 1, sizeof text - 1, f);
    fclose(f);
    text[n] = 0;
    if (!strncmp(text, "bplist", 6))
        return NULL;
    const char *p = text;
    struct node *top = parse(&p, 0);
    if (top && top->kind != K_DICT) {
        release(top);
        return NULL;
    }
    return top;
}

/* ---- where things are kept ---------------------------------------------------------- */

static int safe_label(const char *label)
{
    if (!label || !*label || strlen(label) > 200 || label[0] == '.')
        return 0;
    for (const char *c = label; *c; c++)
        if (!isalnum((unsigned char)*c) && !strchr(".-_", *c))
            return 0;
    return 1;
}

static void mkdirs(const char *path)
{
    char p[PATH_MAX];
    snprintf(p, sizeof p, "%s", path);
    for (char *s = p + 1; *s; s++)
        if (*s == '/') {
            *s = 0;
            mkdir(p, 0700);
            *s = '/';
        }
    mkdir(p, 0700);
}

static const char *state_dir(void)
{
    static char dir[PATH_MAX];
    const char *run = getenv("FERRY_LAUNCHD_DIR");
    if (run && *run)
        snprintf(dir, sizeof dir, "%s", run);
    else if ((run = getenv("XDG_RUNTIME_DIR")) && *run)
        snprintf(dir, sizeof dir, "%s/ferry-launchd", run);
    else
        snprintf(dir, sizeof dir, "%s/.cache/ferry/launchd", getenv("HOME") ? getenv("HOME") : "/tmp");
    mkdirs(dir);
    return dir;
}

static void config_path(char *out, size_t size, const char *what, const char *label)
{
    const char *cfg = getenv("XDG_CONFIG_HOME");
    char base[PATH_MAX];
    if (cfg && *cfg)
        snprintf(base, sizeof base, "%s", cfg);
    else
        snprintf(base, sizeof base, "%s/.config", getenv("HOME") ? getenv("HOME") : "/tmp");
    if (!strcmp(what, "autostart"))
        snprintf(out, size, "%s/autostart/ferry-launchd-%s.desktop", base, label);
    else
        snprintf(out, size, "%s/ferry/launchd-disabled/%s", base, label);
}

static int disabled_override(const char *label)
{
    char p[PATH_MAX];
    config_path(p, sizeof p, "disabled", label);
    return access(p, F_OK) == 0;
}

static void set_disabled(const char *label, int disabled)
{
    char p[PATH_MAX];
    config_path(p, sizeof p, "disabled", label);
    if (!disabled) {
        unlink(p);
        return;
    }
    char dir[PATH_MAX];
    snprintf(dir, sizeof dir, "%s", p);
    *strrchr(dir, '/') = 0;
    mkdirs(dir);
    int fd = open(p, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
    if (fd >= 0)
        close(fd);
}

/* a loaded job: its property list and its keeper's process */
struct loaded {
    char plist[PATH_MAX];
    pid_t keeper;
    pid_t pid;  /* the program's, while it runs */
    int status; /* how it last ended */
};

static int read_loaded(const char *label, struct loaded *l)
{
    char p[PATH_MAX];
    snprintf(p, sizeof p, "%s/%s", state_dir(), label);
    FILE *f = fopen(p, "r");
    if (!f)
        return 0;
    memset(l, 0, sizeof *l);
    char line[PATH_MAX + 16];
    while (fgets(line, sizeof line, f)) {
        line[strcspn(line, "\n")] = 0;
        if (!strncmp(line, "plist=", 6))
            snprintf(l->plist, sizeof l->plist, "%s", line + 6);
        else if (!strncmp(line, "keeper=", 7))
            l->keeper = (pid_t)atol(line + 7);
        else if (!strncmp(line, "pid=", 4))
            l->pid = (pid_t)atol(line + 4);
        else if (!strncmp(line, "status=", 7))
            l->status = atoi(line + 7);
    }
    fclose(f);
    if (l->keeper > 0 && kill(l->keeper, 0) != 0 && errno == ESRCH)
        l->keeper = 0;
    if (l->pid > 0 && (!l->keeper || (kill(l->pid, 0) != 0 && errno == ESRCH)))
        l->pid = 0;
    return 1;
}

static void write_loaded(const char *label, const struct loaded *l)
{
    char p[PATH_MAX], tmp[PATH_MAX + 8];
    snprintf(p, sizeof p, "%s/%s", state_dir(), label);
    snprintf(tmp, sizeof tmp, "%s/.%s.%d", state_dir(), label, (int)getpid());
    FILE *f = fopen(tmp, "w");
    if (!f)
        return;
    fprintf(f, "plist=%s\nkeeper=%d\npid=%d\nstatus=%d\n", l->plist, (int)l->keeper, (int)l->pid, l->status);
    fclose(f);
    rename(tmp, p);
}

static void forget_loaded(const char *label)
{
    char p[PATH_MAX];
    snprintf(p, sizeof p, "%s/%s", state_dir(), label);
    unlink(p);
}

static void self_path(char *out, size_t size)
{
    ssize_t n = readlink("/proc/self/exe", out, size - 1);
    if (n <= 0)
        snprintf(out, size, "ferry");
    else
        out[n] = 0;
}

/* the desktop's autostart entry that loads the agent again at login */
static void write_autostart(const char *label, const char *plist)
{
    char p[PATH_MAX], self[PATH_MAX];
    config_path(p, sizeof p, "autostart", label);
    self_path(self, sizeof self);
    char dir[PATH_MAX];
    snprintf(dir, sizeof dir, "%s", p);
    *strrchr(dir, '/') = 0;
    mkdirs(dir);
    FILE *f = fopen(p, "w");
    if (!f)
        return;
    /* Exec's arguments in double quotes, with ", `, $ and \ escaped, and \
     * doubled once more for the entry's own escaping */
    fprintf(f, "[Desktop Entry]\nType=Application\nName=%s\n"
               "Comment=A Mac app's background service, run by Ferry at login\nExec=", label);
    const char *args[] = {self, "--launchctl", "load", plist};
    for (int i = 0; i < 4; i++) {
        fputs(i ? " \"" : "\"", f);
        for (const char *c = args[i]; *c; c++) {
            if (*c == '\\')
                fputs("\\\\\\\\", f);
            else if (strchr("\"`$", *c))
                fprintf(f, "\\\\%c", *c);
            else
                fputc(*c, f);
        }
        fputc('"', f);
    }
    fprintf(f, "\nNoDisplay=true\nX-GNOME-Autostart-enabled=true\nX-Ferry-Launch-Agent=%s\n", label);
    fclose(f);
}

static void remove_autostart(const char *label)
{
    char p[PATH_MAX];
    config_path(p, sizeof p, "autostart", label);
    unlink(p);
}

/* ---- running a job ------------------------------------------------------------------ */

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
    uint32_t le = (uint32_t)m[0] | m[1] << 8 | m[2] << 16 | (uint32_t)m[3] << 24;
    uint32_t be = (uint32_t)m[0] << 24 | m[1] << 16 | m[2] << 8 | m[3];
    return le == 0xfeedfacfu || be == 0xcafebabeu;
}

/* the program's arguments: ProgramArguments, with Program as the program
 * when given; NULL when the job has neither */
static char **job_argv(struct node *job)
{
    struct node *args = get(job, "ProgramArguments");
    const char *program = string_of(job, "Program");
    int n = 0;
    for (struct node *c = args && args->kind == K_ARRAY ? args->child : NULL; c; c = c->next)
        n++;
    if (!n && !program)
        return NULL;
    char **av = calloc((size_t)n + 2, sizeof *av);
    if (!av)
        return NULL;
    int i = 0;
    for (struct node *c = n ? args->child : NULL; c; c = c->next)
        av[i++] = c->kind == K_STRING || c->kind == K_NUMBER ? c->text : "";
    if (!n)
        av[i++] = (char *)program;
    av[i] = NULL;
    return av;
}

static void run_program(struct node *job, char **av)
{
    const char *program = string_of(job, "Program");
    if (!program)
        program = av[0];
    struct node *env = get(job, "EnvironmentVariables");
    for (struct node *c = env && env->kind == K_DICT ? env->child : NULL; c; c = c->next)
        if (c->key && c->kind == K_STRING && *c->key && !strchr(c->key, '='))
            setenv(c->key, c->text, 1);
    const char *dir = string_of(job, "WorkingDirectory");
    if (chdir(dir ? dir : "/") != 0 && chdir("/") != 0)
        _exit(1);
    const char *in = string_of(job, "StandardInPath"), *out = string_of(job, "StandardOutPath"),
               *err = string_of(job, "StandardErrorPath");
    int fd = open(in ? in : "/dev/null", O_RDONLY);
    if (fd >= 0 && fd != 0) {
        dup2(fd, 0);
        close(fd);
    }
    fd = open(out ? out : "/dev/null", O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd >= 0 && fd != 1) {
        dup2(fd, 1);
        close(fd);
    }
    fd = open(err ? err : "/dev/null", O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd >= 0 && fd != 2) {
        dup2(fd, 2);
        close(fd);
    }
    char found[PATH_MAX];
    if (!strchr(program, '/')) {
        const char *path = getenv("PATH");
        for (path = path ? path : "/usr/bin:/bin"; *path;) {
            const char *colon = strchr(path, ':');
            size_t len = colon ? (size_t)(colon - path) : strlen(path);
            snprintf(found, sizeof found, "%.*s/%s", (int)len, path, program);
            if (access(found, X_OK) == 0) {
                program = found;
                break;
            }
            if (!colon)
                break;
            path = colon + 1;
        }
    }
    if (is_mach_o(program)) {
        int argc = 0;
        while (av[argc])
            argc++;
        char **fav = calloc((size_t)argc + 3, sizeof *fav);
        char self[PATH_MAX];
        self_path(self, sizeof self);
        fav[0] = "ferry";
        fav[1] = "--";
        fav[2] = (char *)program;
        for (int i = 1; i < argc; i++)
            fav[i + 2] = av[i];
        execv(self, fav);
    } else {
        execv(program, av);
    }
    fprintf(stderr, "launchctl: %s: %s\n", program, strerror(errno));
    _exit(127);
}

static volatile sig_atomic_t stopping;

static void on_term(int sig)
{
    (void)sig;
    stopping = 1;
}

/* The keeper: runs the job, again as KeepAlive says, until it is stopped.
 * It never returns. */
static void keeper(const char *label, const char *plist, struct node *job, char **av)
{
    struct node *keep = get(job, "KeepAlive");
    int always = keep && keep->kind == K_TRUE;
    int on_success = -1, on_crash = 0, other = 0;
    if (keep && keep->kind == K_DICT)
        for (struct node *c = keep->child; c; c = c->next) {
            if (!strcmp(c->key, "SuccessfulExit"))
                on_success = c->kind == K_TRUE;
            else if (!strcmp(c->key, "Crashed"))
                on_crash = c->kind == K_TRUE;
            else
                other = 1;
        }
    struct node *t = get(job, "ThrottleInterval");
    int throttle = t && t->kind == K_NUMBER ? atoi(t->text) : 10;
    if (throttle < 1)
        throttle = 1;
    signal(SIGTERM, on_term);
    signal(SIGINT, on_term);
    signal(SIGHUP, SIG_IGN);
    struct loaded l = {0};
    snprintf(l.plist, sizeof l.plist, "%s", plist);
    l.keeper = getpid();
    for (;;) {
        time_t began = time(NULL);
        pid_t pid = fork();
        if (pid == 0) {
            signal(SIGTERM, SIG_DFL);
            signal(SIGINT, SIG_DFL);
            setpgid(0, 0); /* so that stopping the job stops what it started */
            run_program(job, av);
        }
        if (pid > 0)
            setpgid(pid, pid);
        l.pid = pid > 0 ? pid : 0;
        write_loaded(label, &l);
        int status = 0;
        while (pid > 0 && waitpid(pid, &status, 0) < 0 && errno == EINTR)
            if (stopping)
                kill(-pid, SIGTERM);
        l.pid = 0;
        l.status = WIFEXITED(status) ? WEXITSTATUS(status) : WIFSIGNALED(status) ? -WTERMSIG(status) : 0;
        if (stopping) {
            write_loaded(label, &l);
            break;
        }
        int ok = WIFEXITED(status) && WEXITSTATUS(status) == 0;
        int crashed = WIFSIGNALED(status);
        int again = always || other || (on_success == 1 && ok) || (on_success == 0 && !ok && !crashed)
                    || (on_crash && crashed);
        /* the job's property list taken away or the job unloaded: no more */
        struct loaded now;
        if (!again || access(plist, F_OK) != 0 || !read_loaded(label, &now) || now.keeper != getpid()) {
            if (read_loaded(label, &now) && now.keeper == getpid()) {
                l.keeper = 0;
                write_loaded(label, &l);
            }
            break;
        }
        write_loaded(label, &l);
        int wait = throttle - (int)(time(NULL) - began);
        while (wait-- > 0 && !stopping)
            sleep(1);
        if (stopping)
            break;
    }
    _exit(0);
}

/* starts the job's keeper, detached from the program that asked */
static int start_job(const char *label, const char *plist, struct node *job)
{
    char **av = job_argv(job);
    if (!av) {
        fprintf(stderr, "%s: the job has no Program or ProgramArguments\n", plist);
        return 1;
    }
    pid_t pid = fork();
    if (pid < 0) {
        free(av);
        return 1;
    }
    if (pid == 0) {
        setsid();
        if (fork() != 0)
            _exit(0);
        for (int fd = 3; fd < 1024; fd++)
            close(fd);
        keeper(label, plist, job, av);
    }
    int status;
    waitpid(pid, &status, 0);
    free(av);
    /* until the keeper has noted itself */
    for (int i = 0; i < 100; i++) {
        struct loaded l;
        if (read_loaded(label, &l) && l.keeper)
            break;
        usleep(10000);
    }
    return 0;
}

static void stop_job(const char *label)
{
    struct loaded l;
    if (!read_loaded(label, &l) || !l.keeper)
        return;
    kill(l.keeper, SIGTERM);
    if (l.pid > 0)
        kill(-l.pid, SIGTERM);
    for (int i = 0; i < 300 && kill(l.keeper, 0) == 0; i++)
        usleep(10000);
    if (kill(l.keeper, 0) == 0) {
        if (l.pid > 0)
            kill(-l.pid, SIGKILL);
        kill(l.keeper, SIGKILL);
    }
}

/* ---- the commands ------------------------------------------------------------------- */

static int load(const char *plist, int write_enable, int force)
{
    char full[PATH_MAX];
    if (!realpath(plist, full)) {
        fprintf(stderr, "%s: No such file or directory\n", plist);
        return 1;
    }
    struct node *job = read_plist(full);
    const char *label = job ? string_of(job, "Label") : NULL;
    if (!job || !safe_label(label)) {
        fprintf(stderr, "%s: Invalid property list\n", plist);
        release(job);
        return 1;
    }
    if (write_enable)
        set_disabled(label, 0);
    if (!force && (disabled_override(label) || bool_of(job, "Disabled", 0))) {
        fprintf(stderr, "%s: service is disabled\n", plist);
        release(job);
        return 0;
    }
    struct loaded l;
    if (read_loaded(label, &l) && (l.keeper || strcmp(l.plist, full))) {
        if (l.keeper) {
            fprintf(stderr, "%s: service already loaded\n", plist);
            release(job);
            return 0;
        }
    }
    int rc = 0;
    memset(&l, 0, sizeof l);
    snprintf(l.plist, sizeof l.plist, "%s", full);
    write_loaded(label, &l);
    if (bool_of(job, "RunAtLoad", 0) || get(job, "KeepAlive"))
        rc = start_job(label, full, job);
    write_autostart(label, full);
    release(job);
    return rc;
}

static int unload(const char *plist, int write_disable)
{
    char full[PATH_MAX];
    if (!realpath(plist, full))
        snprintf(full, sizeof full, "%s", plist);
    struct node *job = read_plist(full);
    const char *label = job ? string_of(job, "Label") : NULL;
    if (!job || !safe_label(label)) {
        fprintf(stderr, "%s: Invalid property list\n", plist);
        release(job);
        return 1;
    }
    if (write_disable) {
        set_disabled(label, 1);
        remove_autostart(label);
    }
    struct loaded l;
    if (!read_loaded(label, &l)) {
        fprintf(stderr, "%s: Could not find specified service\n", plist);
        release(job);
        return 0;
    }
    stop_job(label);
    forget_loaded(label);
    release(job);
    return 0;
}

static struct node *loaded_job(const char *label, struct loaded *l)
{
    if (!safe_label(label) || !read_loaded(label, l))
        return NULL;
    return read_plist(l->plist);
}

static int start(const char *label)
{
    struct loaded l;
    struct node *job = loaded_job(label, &l);
    if (!job) {
        fprintf(stderr, "Could not find service \"%s\" in domain for user gui\n", label ? label : "");
        return 3;
    }
    int rc = l.keeper ? 0 : start_job(label, l.plist, job);
    release(job);
    return rc;
}

static int stop(const char *label)
{
    struct loaded l;
    if (!safe_label(label) || !read_loaded(label, &l)) {
        fprintf(stderr, "Could not find service \"%s\" in domain for user gui\n", label ? label : "");
        return 3;
    }
    stop_job(label);
    return 0;
}

static int list(const char *label)
{
    if (label) {
        struct loaded l;
        struct node *job = loaded_job(label, &l);
        if (!job) {
            fprintf(stderr, "Could not find service \"%s\" in domain for port\n", label);
            return 113;
        }
        printf("{\n\t\"LimitLoadToSessionType\" = \"Aqua\";\n\t\"Label\" = \"%s\";\n", label);
        printf("\t\"OnDemand\" = %s;\n", get(job, "KeepAlive") ? "false" : "true");
        printf("\t\"LastExitStatus\" = %d;\n", l.status);
        if (l.pid > 0)
            printf("\t\"PID\" = %d;\n", (int)l.pid);
        char **av = job_argv(job);
        if (av) {
            printf("\t\"Program\" = \"%s\";\n\t\"ProgramArguments\" = (\n", string_of(job, "Program") ? string_of(job, "Program") : av[0]);
            for (int i = 0; av[i]; i++)
                printf("\t\t\"%s\";\n", av[i]);
            printf("\t);\n");
            free(av);
        }
        printf("};\n");
        release(job);
        return 0;
    }
    printf("PID\tStatus\tLabel\n");
    DIR *d = opendir(state_dir());
    struct dirent *e;
    while (d && (e = readdir(d))) {
        struct loaded l;
        if (!safe_label(e->d_name))
            continue; /* "." and "..", and files half written (".LABEL.PID") */
        if (!read_loaded(e->d_name, &l))
            continue;
        if (l.pid > 0)
            printf("%d\t%d\t%s\n", (int)l.pid, l.status, e->d_name);
        else
            printf("-\t%d\t%s\n", l.status, e->d_name);
    }
    if (d)
        closedir(d);
    return 0;
}

/* "gui/501/LABEL", "user/501/LABEL": the label; NULL for the domain alone */
static const char *service_label(const char *target)
{
    if (strncmp(target, "gui/", 4) && strncmp(target, "user/", 5) && strncmp(target, "system/", 7))
        return target;
    const char *slash = strchr(target, '/');
    slash = slash ? strchr(slash + 1, '/') : NULL;
    return slash && slash[1] ? slash + 1 : NULL;
}

static int print_service(const char *target)
{
    const char *label = service_label(target);
    struct loaded l;
    struct node *job = label ? loaded_job(label, &l) : NULL;
    if (!job) {
        fprintf(stderr, "Could not find service \"%s\" in domain for user gui\n", label ? label : target);
        return 113;
    }
    printf("%s = {\n\tpath = %s\n\tstate = %s\n", target, l.plist, l.pid > 0 ? "running" : "not running");
    if (l.pid > 0)
        printf("\tpid = %d\n", (int)l.pid);
    printf("\tlast exit code = %d\n}\n", l.status);
    release(job);
    return 0;
}

int ferry_launchctl(int argc, char **argv)
{
    if (argc < 1) {
        fprintf(stderr, "usage: launchctl <subcommand> ... | help [subcommand]\n");
        return 0;
    }
    const char *cmd = argv[0];
    int w = 0, force = 0, k = 0, i = 1, rc = 0;
    for (; i < argc && argv[i][0] == '-' && argv[i][1]; i++) {
        for (const char *c = argv[i] + 1; *c; c++) {
            w |= *c == 'w';
            force |= *c == 'F';
            k |= *c == 'k';
        }
    }
    if (!strcmp(cmd, "load") || !strcmp(cmd, "unload")) {
        if (i >= argc) {
            fprintf(stderr, "Usage: launchctl %s [-w] <%s>\n", cmd, "path");
            return 64;
        }
        for (; i < argc; i++)
            rc |= cmd[0] == 'l' ? load(argv[i], w, force) : unload(argv[i], w);
        return rc;
    }
    if (!strcmp(cmd, "bootstrap") || !strcmp(cmd, "bootout")) {
        if (i >= argc)
            return 64;
        const char *label = service_label(argv[i]);
        if (cmd[4] == 's') {
            for (i++; i < argc; i++)
                rc |= load(argv[i], 0, 0);
            return rc ? 5 : 0;
        }
        if (label) {
            struct loaded l;
            if (!safe_label(label) || !read_loaded(label, &l)) {
                fprintf(stderr, "Boot-out failed: 3: No such process\n");
                return 3;
            }
            stop_job(label);
            forget_loaded(label);
            return 0;
        }
        for (i++; i < argc; i++)
            rc |= unload(argv[i], 0);
        return rc ? 5 : 0;
    }
    if (!strcmp(cmd, "start"))
        return i < argc ? start(argv[i]) : 64;
    if (!strcmp(cmd, "stop"))
        return i < argc ? stop(argv[i]) : 64;
    if (!strcmp(cmd, "remove")) {
        if (i >= argc)
            return 64;
        struct loaded l;
        if (!safe_label(argv[i]) || !read_loaded(argv[i], &l))
            return 3;
        stop_job(argv[i]);
        forget_loaded(argv[i]);
        return 0;
    }
    if (!strcmp(cmd, "kickstart")) {
        const char *label = i < argc ? service_label(argv[i]) : NULL;
        if (!label)
            return 64;
        if (k)
            stop(label);
        return start(label);
    }
    if (!strcmp(cmd, "enable") || !strcmp(cmd, "disable")) {
        const char *label = i < argc ? service_label(argv[i]) : NULL;
        if (!safe_label(label))
            return 64;
        set_disabled(label, cmd[0] == 'd');
        return 0;
    }
    if (!strcmp(cmd, "list"))
        return list(i < argc ? argv[i] : NULL);
    if (!strcmp(cmd, "print"))
        return i < argc ? print_service(argv[i]) : 64;
    if (!strcmp(cmd, "getenv")) {
        const char *v = i < argc ? getenv(argv[i]) : NULL;
        if (v)
            printf("%s\n", v);
        return 0;
    }
    if (!strcmp(cmd, "setenv") || !strcmp(cmd, "unsetenv"))
        return 0; /* a session's own variables: nothing launchd would pass on here */
    if (!strcmp(cmd, "version")) {
        printf("launchctl (Ferry, freemac)\n");
        return 0;
    }
    fprintf(stderr, "Unrecognized subcommand: %s\n", cmd);
    return 64;
}
