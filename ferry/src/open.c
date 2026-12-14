/* SPDX-License-Identifier: GPL-3.0-or-later
 * open, the Mac's tool for opening files, addresses and apps, for Mac
 * programs that start it (freemac 1.299). This system has no
 * /usr/bin/open, so when a Mac program starts that path, Ferry runs this
 * instead (ferry --open ARGS). AltTab starts it to start itself again;
 * other apps open a web address or a folder with it.
 * Written from the open(1) man page; our own code.
 *
 *   open FILE|URL...          open each with this system's own choice of
 *                             program ("gio open", or "xdg-open")
 *   open APP.app              start a Mac app, through Ferry
 *   open -a APP [FILE...]     start APP (a path, or a name looked up in
 *                             ~/Applications and /Applications), handing
 *                             it the files
 *   open -b BUNDLE-ID ...     the same, the app found by its identifier
 *                             (read from an XML Info.plist)
 *   open -R FILE              show the folder that holds FILE
 *   open -t|-e FILE           open FILE as text
 *   open ... --args ARGS      give ARGS to the app
 *   -W waits for the apps it started to end; -n, -g, -j, -F, -h and
 *   -u are taken and need nothing more here.
 */
#include <dirent.h>
#include <errno.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

int ferry_open(int argc, char **argv);

static int is_dir(const char *p)
{
    struct stat st;
    return stat(p, &st) == 0 && S_ISDIR(st.st_mode);
}

static int ends_with_app(const char *p)
{
    size_t n = strlen(p);
    while (n > 1 && p[n - 1] == '/')
        n--;
    return n > 4 && !strncasecmp(p + n - 4, ".app", 4);
}

static int is_app(const char *p) { return ends_with_app(p) && is_dir(p); }

static int has_scheme(const char *s)
{
    const char *c = s;
    while ((*c >= 'a' && *c <= 'z') || (*c >= 'A' && *c <= 'Z') || (*c >= '0' && *c <= '9') || *c == '+' ||
           *c == '-' || *c == '.')
        c++;
    return c > s && *c == ':' && c[1] == '/';
}

/* The folders apps are kept in, the person's own first. */
static int app_folders(char dirs[][PATH_MAX], int max)
{
    int n = 0;
    const char *home = getenv("HOME");
    if (home && *home && n < max)
        snprintf(dirs[n++], PATH_MAX, "%s/Applications", home);
    if (n < max)
        snprintf(dirs[n++], PATH_MAX, "/Applications");
    return n;
}

/* An app named NAME ("Safari" or "Safari.app"), or NAME itself when it is
 * a path to one. */
static int find_app_named(const char *name, char *out, size_t size)
{
    if (strchr(name, '/')) {
        if (!is_app(name))
            return 0;
        snprintf(out, size, "%s", name);
        return 1;
    }
    char dirs[4][PATH_MAX];
    int n = app_folders(dirs, 4);
    for (int i = 0; i < n; i++) {
        snprintf(out, size, ends_with_app(name) ? "%s/%s" : "%s/%s.app", dirs[i], name);
        if (is_dir(out))
            return 1;
        DIR *d = opendir(dirs[i]);    /* names match without regard to case, as on a Mac */
        for (struct dirent *e; d && (e = readdir(d));) {
            size_t len = strlen(e->d_name), want = strlen(name);
            int same = ends_with_app(name) ? !strcasecmp(e->d_name, name)
                                           : len == want + 4 && !strncasecmp(e->d_name, name, want) &&
                                                 !strcasecmp(e->d_name + want, ".app");
            if (same) {
                snprintf(out, size, "%s/%s", dirs[i], e->d_name);
                closedir(d);
                return 1;
            }
        }
        if (d)
            closedir(d);
    }
    return 0;
}

static int bundle_id_is(const char *app, const char *id)
{
    char path[PATH_MAX];
    snprintf(path, sizeof path, "%s/Contents/Info.plist", app);
    FILE *f = fopen(path, "rb");
    if (!f)
        return 0;
    static char text[1 << 16];
    size_t n = fread(text, 1, sizeof text - 1, f);
    fclose(f);
    text[n] = 0;
    char *key = strstr(text, "<key>CFBundleIdentifier</key>");
    char *open = key ? strstr(key, "<string>") : NULL;
    char *close = open ? strstr(open, "</string>") : NULL;
    return close && (size_t)(close - open - 8) == strlen(id) && !strncasecmp(open + 8, id, strlen(id));
}

static int find_app_with_id(const char *id, char *out, size_t size)
{
    char dirs[4][PATH_MAX];
    int n = app_folders(dirs, 4);
    for (int i = 0; i < n; i++) {
        DIR *d = opendir(dirs[i]);
        for (struct dirent *e; d && (e = readdir(d));) {
            if (!ends_with_app(e->d_name))
                continue;
            snprintf(out, size, "%s/%s", dirs[i], e->d_name);
            if (bundle_id_is(out, id)) {
                closedir(d);
                return 1;
            }
        }
        if (d)
            closedir(d);
    }
    return 0;
}

/* Starts argv; its pid, or -1. The child leaves this one's session, so
 * that it outlives the program that asked for it, as an app started by
 * open does on a Mac. */
static pid_t start(char **av, int self)
{
    pid_t pid = fork();
    if (pid == 0) {
        setsid();
        if (self)
            execv("/proc/self/exe", av);
        else
            execvp(av[0], av);
        _exit(127);
    }
    return pid;
}

/* A Mac app, through Ferry, with the files and arguments it is given. */
static pid_t start_app(const char *app, char **files, int nfiles, char **args, int nargs)
{
    char **av = calloc((size_t)(nfiles + nargs) + 4, sizeof *av);
    if (!av)
        return -1;
    int a = 0;
    av[a++] = "ferry";
    av[a++] = (char *)app;
    /* Files go in an open request, as a Mac's open sends them, not on the
     * app's command line, which an Electron app doesn't read for files:
     * FERRY_OPEN_FILES, one absolute path a line (freemac 1.408). Anything
     * else named (a URL) stays a word. */
    size_t room = 1;
    for (int i = 0; i < nfiles; i++)
        room += PATH_MAX + 1;
    char *opens = nfiles ? calloc(1, room) : NULL;
    for (int i = 0; i < nfiles; i++) {
        char full[PATH_MAX];
        if (opens && !has_scheme(files[i]) && realpath(files[i], full) && !strchr(full, '\n')) {
            if (*opens)
                strcat(opens, "\n");
            strcat(opens, full);
        } else {
            av[a++] = files[i];
        }
    }
    for (int i = 0; i < nargs; i++)
        av[a++] = args[i];
    if (opens && *opens) {
        setenv("FERRY_OPEN_FILES", opens, 1);
        unsetenv("FERRY_OPEN_FILES_PID");
    }
    pid_t pid = start(av, 1);
    unsetenv("FERRY_OPEN_FILES");
    free(opens);
    free(av);
    return pid;
}

/* Starts a program of this system; -1 when it isn't there. */
static pid_t start_found(char **av)
{
    pid_t pid = start(av, 0);
    int status;
    usleep(100000);
    if (pid > 0 && waitpid(pid, &status, WNOHANG) == pid && WIFEXITED(status) && WEXITSTATUS(status) == 127)
        return -1;
    return pid;
}

/* A file or an address, with this system's own choice of program. */
static pid_t start_default(const char *what, int as_text)
{
    char *text[] = {"gnome-text-editor", (char *)what, NULL};
    char *gio[] = {"gio", "open", (char *)what, NULL};
    char *xdg[] = {"xdg-open", (char *)what, NULL};
    pid_t pid = as_text ? start_found(text) : -1;
    if (pid <= 0)
        pid = start_found(gio);
    if (pid <= 0)
        pid = start_found(xdg);
    return pid;
}

static void usage(void)
{
    fprintf(stderr, "Usage: open [-a APP | -b BUNDLE-ID] [-R] [-t] [-W] [-n] [-g] FILE|URL... [--args ARGS...]\n");
}

int ferry_open(int argc, char **argv)
{
    const char *app_name = NULL, *bundle_id = NULL;
    int reveal = 0, as_text = 0, wait = 0;
    char **targets = calloc((size_t)argc + 1, sizeof *targets);
    char **args = NULL;
    int ntargets = 0, nargs = 0;
    if (!targets)
        return 1;
    for (int i = 0; i < argc; i++) {
        const char *s = argv[i];
        if (!strcmp(s, "--args")) {
            args = argv + i + 1;
            nargs = argc - i - 1;
            break;
        } else if (!strcmp(s, "-a") && i + 1 < argc) {
            app_name = argv[++i];
        } else if (!strcmp(s, "-b") && i + 1 < argc) {
            bundle_id = argv[++i];
        } else if (!strcmp(s, "-R") || !strcmp(s, "--reveal")) {
            reveal = 1;
        } else if (!strcmp(s, "-t") || !strcmp(s, "-e")) {
            as_text = 1;
        } else if (!strcmp(s, "-W") || !strcmp(s, "--wait-apps")) {
            wait = 1;
        } else if (!strcmp(s, "--env") || !strcmp(s, "--stdin") || !strcmp(s, "--stdout") ||
                   !strcmp(s, "--stderr") || !strcmp(s, "-s") || !strcmp(s, "-u")) {
            if (i + 1 < argc && strcmp(s, "-u"))
                i++;    /* taken with its value; nothing more to do here */
            else if (!strcmp(s, "-u") && i + 1 < argc)
                targets[ntargets++] = argv[++i];
        } else if (s[0] == '-' && s[1] && s[1] != '-' && strspn(s + 1, "nfgjhFWRte") == strlen(s + 1)) {
            for (const char *c = s + 1; *c; c++) {
                if (*c == 'W')
                    wait = 1;
                else if (*c == 'R')
                    reveal = 1;
                else if (*c == 't' || *c == 'e')
                    as_text = 1;
            }
        } else if (s[0] == '-' && s[1]) {
            fprintf(stderr, "open: unknown option %s\n", s);
            usage();
            free(targets);
            return 1;
        } else {
            targets[ntargets++] = argv[i];
        }
    }

    char app[PATH_MAX];
    int have_app = 0;
    if (app_name) {
        have_app = find_app_named(app_name, app, sizeof app);
        if (!have_app) {
            fprintf(stderr, "Unable to find application named '%s'\n", app_name);
            free(targets);
            return 1;
        }
    } else if (bundle_id) {
        have_app = find_app_with_id(bundle_id, app, sizeof app);
        if (!have_app) {
            fprintf(stderr, "Unable to find application with identifier '%s'\n", bundle_id);
            free(targets);
            return 1;
        }
    }
    if (!have_app && !ntargets) {
        usage();
        free(targets);
        return 1;
    }

    pid_t pids[64];
    int npids = 0, rc = 0;
    if (have_app) {
        pid_t pid = start_app(app, targets, ntargets, args, nargs);
        if (pid > 0 && npids < 64)
            pids[npids++] = pid;
        rc = pid > 0 ? 0 : 1;
    } else {
        for (int i = 0; i < ntargets; i++) {
            const char *t = targets[i];
            if (!has_scheme(t) && access(t, F_OK) != 0) {
                fprintf(stderr, "The file %s does not exist.\n", t);
                rc = 1;
                continue;
            }
            pid_t pid;
            if (reveal && !has_scheme(t)) {
                char dir[PATH_MAX];
                snprintf(dir, sizeof dir, "%s", t);
                char *slash = strrchr(dir, '/');
                if (slash && slash != dir)
                    *slash = 0;
                else
                    snprintf(dir, sizeof dir, slash ? "/" : ".");
                pid = start_default(dir, 0);
            } else if (is_app(t)) {
                pid = start_app(t, NULL, 0, args, nargs);
            } else {
                pid = start_default(t, as_text);
            }
            if (pid <= 0)
                rc = 1;
            else if (npids < 64)
                pids[npids++] = pid;
        }
    }
    if (wait)
        for (int i = 0; i < npids; i++) {
            int status;
            while (waitpid(pids[i], &status, 0) < 0 && errno == EINTR)
                ;
        }
    free(targets);
    return rc;
}

/* The app NAME (a name or a path) or, without one, the app whose bundle
 * identifier is ID, for osascript's "application" (osascript.c). */
int ferry_find_app(const char *name, const char *id, char *out, size_t size)
{
    return name ? find_app_named(name, out, size) : id ? find_app_with_id(id, out, size) : 0;
}
