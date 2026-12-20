/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 *   ferry [-v] PROGRAM [ARGUMENTS...]
 *   ferry [-v] APP.app [ARGUMENTS...]
 *   ferry [-v] INSTALLER.pkg | DISK-IMAGE.dmg
 *
 * Runs a program built for an Intel Mac, the program inside an app bundle,
 * or Ferry's own Installer for a Mac installer package or disk image.
 */
#include <ctype.h>
#include <dirent.h>
#include <limits.h>
#include <pwd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "ferry.h"

#define FERRY_VERSION "0.260.0"

static void usage(FILE *out)
{
    fputs("Usage: ferry [-v] PROGRAM [ARGUMENTS...]\n"
          "       ferry [-v] APP.app [ARGUMENTS...]\n"
          "       ferry [-v] INSTALLER.pkg | DISK-IMAGE.dmg\n"
          "Runs a program built for an Intel Mac, or the app in a .app folder; opens a\n"
          "Mac installer package or disk image in Ferry's Installer.\n\n"
          "  -v, --verbose   say what Ferry loads and connects\n"
          "  -h, --help      show this help\n"
          "      --version   show Ferry's version\n"
          "      --list-symbols[=libSystem|libobjc|libFerryHost]\n"
          "                  list the calls Ferry provides (used to build its SDK)\n", out);
}

static int is_file(const char *path)
{
    struct stat st;
    return stat(path, &st) == 0 && S_ISREG(st.st_mode);
}
static int is_dir(const char *path)
{
    struct stat st;
    return stat(path, &st) == 0 && S_ISDIR(st.st_mode);
}

/* An app bundle's Info.plist, whole, as text to be freed; NULL without one.
 * It was read into 64 KB once: LibreOffice's is 74 KB, a list of every kind
 * of document it opens, with CFBundleExecutable after them, so Ferry ran
 * the first program in the bundle instead, a small tool that printed how
 * to use it (freemac 1.444). No more than 16 MB is read. */
static char *bundle_info_text(const char *app)
{
    char path[PATH_MAX];
    snprintf(path, sizeof path, "%s/Contents/Info.plist", app);
    FILE *f = fopen(path, "rb");
    if (!f)
        return NULL;
    size_t cap = 1 << 16, n = 0;
    char *text = malloc(cap);
    for (size_t got; text && (got = fread(text + n, 1, cap - 1 - n, f)) > 0;) {
        n += got;
        if (n == cap - 1) {
            if (cap >= (size_t)1 << 24)
                break;
            char *more = realloc(text, cap *= 2);
            if (!more)
                break;
            text = more;
        }
    }
    fclose(f);
    if (text)
        text[n] = 0;
    return text;
}

/* The program an app bundle runs: CFBundleExecutable in an XML Info.plist,
 * else the one named after the bundle, else the only file in Contents/MacOS. */
static int bundle_program(const char *app, char *out, size_t size)
{
    char path[PATH_MAX], want[256] = "";
    char *text = bundle_info_text(app);
    if (text) {
        char *key = strstr(text, "<key>CFBundleExecutable</key>");
        char *open = key ? strstr(key, "<string>") : NULL;
        char *close = open ? strstr(open, "</string>") : NULL;
        if (close && close - open - 8 < 256) {
            snprintf(want, sizeof want, "%.*s", (int)(close - open - 8), open + 8);
            snprintf(out, size, "%s/Contents/MacOS/%s", app, want);
        }
        free(text);
        if (*want && is_file(out))
            return 1;
    }
    const char *base = strrchr(app, '/') ? strrchr(app, '/') + 1 : app;
    size_t len = strlen(base);
    if (len > 4 && !strcmp(base + len - 4, ".app")) {
        snprintf(out, size, "%s/Contents/MacOS/%.*s", app, (int)(len - 4), base);
        if (is_file(out))
            return 1;
    }
    snprintf(path, sizeof path, "%s/Contents/MacOS", app);
    /* A Mac's disk ignores case, so CFBundleExecutable "LMMS" runs the file
     * lmms, not the bundle's other program (freemac 1.308). Then the first
     * program in the folder. */
    int found = 0;
    for (int pass = *want ? 0 : 1; pass < 2 && !found; pass++) {
        DIR *d = opendir(path);
        for (struct dirent *e; d && (e = readdir(d));) {
            if (e->d_name[0] == '.' || (pass == 0 && strcasecmp(e->d_name, want)))
                continue;
            snprintf(out, size, "%s/%s", path, e->d_name);
            if (is_file(out) && access(out, X_OK) == 0) {
                found = 1;
                break;
            }
        }
        if (d)
            closedir(d);
    }
    return found;
}

/* XML's five entities, in place */
static void xml_unescape(char *s)
{
    static const struct { const char *from; char to; } e[] = {
        {"&amp;", '&'}, {"&lt;", '<'}, {"&gt;", '>'}, {"&quot;", '"'}, {"&apos;", '\''},
    };
    char *w = s;
    for (const char *r = s; *r;) {
        size_t k = 0;
        while (k < sizeof e / sizeof e[0] && strncmp(r, e[k].from, strlen(e[k].from)))
            k++;
        if (k < sizeof e / sizeof e[0]) {
            *w++ = e[k].to;
            r += strlen(e[k].from);
        } else {
            *w++ = *r++;
        }
    }
    *w = 0;
}

/* A Mac's Launch Services starts an app with the variables its Info.plist
 * lists under LSEnvironment. Espanso's program tells from one of them
 * (MAC_LAUNCH_CONTEXT) that it was started as an app and not from a
 * terminal, and printed its help otherwise (freemac 1.324). A variable
 * already set is kept, so that it can still be set by hand. */
static void bundle_environment(const char *app)
{
    char *text = bundle_info_text(app);
    if (!text)
        return;
    char *at = strstr(text, "<key>LSEnvironment</key>");
    at = at ? strchr(at + 24, '<') : NULL;
    char *end = at && !strncmp(at, "<dict>", 6) ? strstr(at, "</dict>") : NULL;
    if (!end) {
        free(text);
        return;
    }
    *end = 0;
    for (char *k = strstr(at, "<key>"); k; k = strstr(k, "<key>")) {
        char *kend = strstr(k, "</key>");
        char *v = kend ? strchr(kend + 6, '<') : NULL;
        char *value, *next, nothing[1] = "";
        if (v && !strncmp(v, "<string/>", 9)) {
            value = nothing;
            next = v + 9;
        } else if (v && !strncmp(v, "<string>", 8) && (next = strstr(v, "</string>"))) {
            *next = 0;
            value = v + 8;
            next += 9;
        } else {
            break;
        }
        *kend = 0;
        char *name = k + 5;
        xml_unescape(name);
        xml_unescape(value);
        if (*name && !strchr(name, '='))
            setenv(name, value, 0);
        k = next;
    }
    free(text);
}

static int has_suffix(const char *s, const char *suffix)
{
    size_t a = strlen(s), b = strlen(suffix);
    while (a > 0 && s[a - 1] == '/')
        a--;
    if (a < b)
        return 0;
    for (size_t i = 0; i < b; i++)
        if (tolower((unsigned char)s[a - b + i]) != suffix[i])
            return 0;
    return 1;
}

/* A flat installer package is a xar archive; a disk image ends in a "koly" trailer. */
static int is_installable(const char *path)
{
    if (has_suffix(path, ".pkg") || has_suffix(path, ".mpkg") || has_suffix(path, ".dmg"))
        return 1;
    FILE *f = fopen(path, "rb");
    if (!f)
        return 0;
    char magic[4] = {0};
    int xar = fread(magic, 1, 4, f) == 4 && !memcmp(magic, "xar!", 4);
    int koly = 0;
    if (!xar && fseek(f, -512, SEEK_END) == 0)
        koly = fread(magic, 1, 4, f) == 4 && !memcmp(magic, "koly", 4);
    fclose(f);
    return xar || koly;
}

/* Ferry's Installer, next to this program (installer/) or installed. */
static int find_installer(char *out, size_t size)
{
    const char *env = getenv("FERRY_INSTALLER");
    if (env && *env) {
        snprintf(out, size, "%s", env);
        return is_file(out);
    }
    char self[PATH_MAX];
    ssize_t n = readlink("/proc/self/exe", self, sizeof self - 64);
    if (n > 0) {
        self[n] = 0;
        char *slash = strrchr(self, '/');
        if (slash) {
            *slash = 0;
            snprintf(out, size, "%s/installer/Installer.app/Contents/MacOS/Installer", self);
            if (is_file(out))
                return 1;
        }
    }
    snprintf(out, size, "/usr/lib/ferry/Installer.app/Contents/MacOS/Installer");
    return is_file(out);
}

/* One of the Mac's commands that Ferry builds as a Mac program
 * (commands/): beside ferry when it runs from where it was built, or
 * where it is installed. */
static int find_command(const char *name, char *out, size_t size)
{
    char self[PATH_MAX];
    ssize_t n = readlink("/proc/self/exe", self, sizeof self - 64);
    if (n > 0) {
        self[n] = 0;
        char *slash = strrchr(self, '/');
        if (slash) {
            *slash = 0;
            snprintf(out, size, "%s/commands/build/%s", self, name);
            if (is_file(out))
                return 1;
        }
    }
    snprintf(out, size, "/usr/lib/ferry/commands/%s", name);
    return is_file(out);
}

/* A Chromium browser (Chrome, Brave, Edge, Vivaldi and the like): its
 * framework in Contents/Frameworks keeps its helper apps in Helpers, the one
 * for pages named "... Helper (Renderer).app". Like an Electron app it asks
 * for the Mac app sandbox and draws its pages on the graphics card, so it is
 * started the same way (freemac 1.345, Brave). */
static int helpers_have_renderer(const char *helpers)
{
    DIR *d = opendir(helpers);
    if (!d)
        return 0;
    int found = 0;
    struct dirent *e;
    while (!found && (e = readdir(d)))
        /* (has_suffix ignores case) "Brave Browser Helper (Renderer).app",
         * or a CEF app's "editors_helper (Renderer).app" (freemac 1.380) */
        found = has_suffix(e->d_name, "helper (renderer).app");
    closedir(d);
    return found;
}

static int chromium_bundle(const char *bundle)
{
    char frameworks[PATH_MAX];
    snprintf(frameworks, sizeof frameworks, "%s/Contents/Frameworks", bundle);
    /* A Chromium Embedded Framework app (ONLYOFFICE) keeps its helper apps
     * beside its frameworks, not inside one (freemac 1.380). */
    if (helpers_have_renderer(frameworks))
        return 1;
    DIR *d = opendir(frameworks);
    if (!d)
        return 0;
    int found = 0;
    struct dirent *e;
    while (!found && (e = readdir(d))) {
        if (!has_suffix(e->d_name, ".framework"))
            continue;
        char path[PATH_MAX + 512];
        snprintf(path, sizeof path, "%s/%s/Helpers", frameworks, e->d_name);
        found = helpers_have_renderer(path);
        if (!found) {
            snprintf(path, sizeof path, "%s/%s/Versions/Current/Helpers", frameworks, e->d_name);
            found = helpers_have_renderer(path);
        }
        if (!found) { /* a version folder with no Current link */
            char versions[PATH_MAX + 512];
            snprintf(versions, sizeof versions, "%s/%s/Versions", frameworks, e->d_name);
            DIR *v = opendir(versions);
            struct dirent *ve;
            while (v && !found && (ve = readdir(v))) {
                if (ve->d_name[0] == '.')
                    continue;
                snprintf(path, sizeof path, "%s/%s/Helpers", versions, ve->d_name);
                found = helpers_have_renderer(path);
            }
            if (v)
                closedir(v);
        }
    }
    closedir(d);
    return found;
}

/* A Qt app with a web view (Qt WebEngine, Chromium inside, as in Anki): its
 * helpers ask for the Mac app sandbox too, which Qt WebEngine's own switch
 * turns off; its pages are drawn in software, as an Electron app's are; and
 * Qt shows them through Metal, its first choice on a Mac, so Ferry's Metal is
 * on for it (freemac 1.NEXT). The helpers inherit all three.
 * FERRY_ELECTRON_GPU=1 keeps the graphics card for the pages, FERRY_METAL=0
 * keeps Metal off. */
/* Qt WebEngine's framework, as its path in Contents/Frameworks is given;
 * or, in a bundle laid out flat as cx_Freeze lays out OpenShot's, its
 * helper next to the program in Contents/MacOS (freemac 1.336) */
static int qt_webengine_bundle(const char *framework)
{
    if (is_dir(framework))
        return 1;
    char helper[PATH_MAX + 64];
    const char *cut = strstr(framework, "/Contents/Frameworks/");
    if (!cut)
        return 0;
    snprintf(helper, sizeof helper, "%.*s/Contents/MacOS/QtWebEngineProcess", (int)(cut - framework), framework);
    return is_file(helper);
}

static void qt_webengine_env(void)
{
    setenv("QTWEBENGINE_DISABLE_SANDBOX", "1", 0);
    setenv("FERRY_METAL", "1", 0);
    const char *keep = getenv("FERRY_ELECTRON_GPU");
    const char *flags = getenv("QTWEBENGINE_CHROMIUM_FLAGS");
    if (!(keep && *keep && strcmp(keep, "0")) && !(flags && strstr(flags, "--disable-gpu"))) {
        static char both[4096];
        snprintf(both, sizeof both, "%s%s--disable-gpu", flags ? flags : "", flags && *flags ? " " : "");
        setenv("QTWEBENGINE_CHROMIUM_FLAGS", both, 1);
    }
    if (ferry_verbose)
        fprintf(stderr, "ferry: a Qt WebEngine app; it runs without the Mac app sandbox and draws its pages in software\n");
}

/* A Mac's launchd gives every program USER and LOGNAME, the name of the
 * person signed in. Some environments here start programs without them,
 * and a Mac program can't cope with an empty name: UltiMaker Cura's
 * CuraEngine hides the user's name in the paths it logs by replacing every
 * place an empty name matches, and its memory ran away (freemac 1.328). */
static void login_env(void)
{
    const char *user = getenv("USER"), *logname = getenv("LOGNAME");
    if (user && *user && logname && *logname)
        return;
    struct passwd *pw = getpwuid(getuid());
    const char *name = pw && pw->pw_name && *pw->pw_name ? pw->pw_name
                       : user && *user                    ? user
                       : logname && *logname              ? logname
                                                          : NULL;
    if (!name)
        return;
    if (!(user && *user))
        setenv("USER", name, 1);
    if (!(logname && *logname))
        setenv("LOGNAME", name, 1);
}

/* A program started by its own path inside an app (calibre's ebook-viewer,
 * as calibre's Terminal tools and its own windows start it): the app it
 * belongs to, Contents/MacOS's grandparent, if it is in one (freemac 1.311). */
static int enclosing_app(const char *program, char *out, size_t size)
{
    char full[PATH_MAX];
    if (!realpath(program, full))
        return 0;
    char *macos = strstr(full, ".app/Contents/MacOS/");
    if (!macos || strchr(macos + strlen(".app/Contents/MacOS/"), '/'))
        return 0;
    macos[4] = 0;
    snprintf(out, size, "%s", full);
    return 1;
}

/* Whether this system runs Mac programs itself (freemac registers Ferry with
 * the kernel's binfmt_misc), so a shell script that starts one works. */
static int binfmt_runs_mac_programs(void)
{
    DIR *d = opendir("/proc/sys/fs/binfmt_misc");
    if (!d)
        return 0;
    struct dirent *e;
    int found = 0;
    while (!found && (e = readdir(d))) {
        if (e->d_name[0] == '.' || !strcmp(e->d_name, "status") || !strcmp(e->d_name, "register"))
            continue;
        char path[PATH_MAX], text[1024];
        snprintf(path, sizeof path, "/proc/sys/fs/binfmt_misc/%s", e->d_name);
        FILE *f = fopen(path, "r");
        if (!f)
            continue;
        size_t n = fread(text, 1, sizeof text - 1, f);
        fclose(f);
        text[n] = 0;
        found = !strncmp(text, "enabled", 7) && strstr(text, "ferry") && strstr(text, "cffaedfe");
    }
    closedir(d);
    return found;
}

/* An app whose program is a script, as OpenShot's is (a shell script that
 * sets up its libraries and then starts the real program): it runs with this
 * system's interpreter, a Mac's /bin/sh being bash (OpenShot finds its own
 * folder with BASH_SOURCE). Where the kernel doesn't hand Mac programs to
 * Ferry, the script's exec of one is sent through Ferry by a shell function
 * (freemac 1.336). Returns only if the script can't be run. */
static int run_bundle_script(const char *script, int argc, char **argv)
{
    char line[PATH_MAX];
    FILE *f = fopen(script, "r");
    if (!f)
        return 0;
    if (!fgets(line, sizeof line, f) || strncmp(line, "#!", 2)) {
        fclose(f);
        return 0;
    }
    fclose(f);
    line[strcspn(line, "\r\n")] = 0;
    char *p = line + 2;
    while (*p == ' ' || *p == '\t')
        p++;
    char *interp = p;
    while (*p && *p != ' ' && *p != '\t')
        p++;
    char *arg = NULL;
    if (*p) {
        *p++ = 0;
        while (*p == ' ' || *p == '\t')
            p++;
        if (*p)
            arg = p;
    }
    const char *run = interp;
    int bash = 0;
    if (!strcmp(interp, "/bin/sh") || !strcmp(interp, "/bin/bash") || !strcmp(interp, "/bin/zsh") ||
        !strcmp(interp, "/bin/ksh") ||
        (!strcmp(interp, "/usr/bin/env") && arg && (!strcmp(arg, "sh") || !strcmp(arg, "bash") || !strcmp(arg, "zsh")))) {
        int zsh = !strcmp(interp, "/bin/zsh") || (arg && !strcmp(arg, "zsh"));
        if (zsh && access("/bin/zsh", X_OK) == 0) {
            run = "/bin/zsh";
        } else if (access("/bin/bash", X_OK) == 0) {
            run = "/bin/bash";
            bash = 1;
        } else {
            run = "/bin/sh";
        }
        arg = NULL;
    }
    if (bash && !binfmt_runs_mac_programs()) {
        char self[PATH_MAX];
        ssize_t n = readlink("/proc/self/exe", self, sizeof self - 1);
        if (n > 0 && !strchr((self[n] = 0, self), '\'')) {
            static char body[PATH_MAX + 512];
            snprintf(body, sizeof body,
                     "() { if [ $# -gt 0 ] && [ \"${1#-}\" = \"$1\" ] && [ -f \"$1\" ]; then local m; "
                     "LC_ALL=C read -r -N 4 m < \"$1\" 2>/dev/null; case \"$m\" in $'\\xcf\\xfa\\xed\\xfe'|"
                     "$'\\xca\\xfe\\xba\\xbe') builtin exec '%s' -- \"$@\";; esac; fi; builtin exec \"$@\"; }",
                     self);
            setenv("BASH_FUNC_exec%%", body, 1);
        }
    }
    /* files the desktop opened the app with go to a script as words, since
     * no AppKit takes the open request (FERRY_OPEN_FILES, one a line) */
    char *opens = getenv("FERRY_OPEN_FILES") ? strdup(getenv("FERRY_OPEN_FILES")) : NULL;
    int nopens = 0;
    for (char *c = opens; c && *c; c++)
        nopens += *c == '\n';
    unsetenv("FERRY_OPEN_FILES");
    unsetenv("FERRY_OPEN_FILES_PID");
    char **args = calloc((size_t)argc + (size_t)nopens + 4, sizeof *args);
    if (!args)
        return 126;
    int k = 0;
    args[k++] = (char *)run;
    if (arg)
        args[k++] = arg;
    args[k++] = (char *)script;
    for (int j = 1; j < argc; j++)
        args[k++] = argv[j];
    for (char *c = opens, *next; c && *c; c = next) {
        next = strchr(c, '\n');
        if (next)
            *next++ = 0;
        else
            next = c + strlen(c);
        if (*c)
            args[k++] = c;
    }
    if (ferry_verbose)
        fprintf(stderr, "ferry: the app's program is a script; running it with %s\n", run);
    execv(run, args);
    fprintf(stderr, "ferry: can't run %s with %s\n", script, run);
    return 126;
}

int main(int argc, char **argv, char **envp)
{
    int i = 1;
    for (; i < argc && argv[i][0] == '-'; i++) {
        if (!strcmp(argv[i], "-v") || !strcmp(argv[i], "--verbose")) {
            ferry_verbose = 1;
        } else if (!strcmp(argv[i], "-h") || !strcmp(argv[i], "--help")) {
            usage(stdout);
            return 0;
        } else if (!strcmp(argv[i], "--list-symbols") || !strcmp(argv[i], "--list-symbols=libSystem")) {
            /* Everything Ferry provides, spelled as in Mach-O; the SDK's
             * description of libSystem is generated from this. */
            const struct ferry_symbol *tables[] = {ferry_core_symbols, ferry_stdio_symbols, ferry_posix_symbols,
                                                   ferry_pthread_symbols, ferry_blocks_symbols,
                                                   ferry_dispatch_symbols, ferry_dispatch_io_symbols, ferry_commoncrypto_symbols,
                                                   ferry_sysversion_symbols, ferry_sysctl_symbols,
                                                   ferry_attrlist_symbols, ferry_dyld_symbols, ferry_wchar_symbols,
                                                   ferry_tlv_symbols, ferry_socket_symbols, ferry_kqueue_symbols,
                                                   ferry_libc_more_symbols, ferry_oslog_symbols,
                                                   ferry_swift_symbols, ferry_copyfile_symbols, ferry_libc_vlc_symbols, ferry_compression_symbols,
                                                    ferry_libc_apps_symbols, ferry_libc_audacity_symbols,
                                                    ferry_libc_blender_symbols, ferry_mach_symbols,
                                                    ferry_notify_symbols, ferry_libc_electron_symbols,
                                                    ferry_libc_firefox_symbols,
                                                    ferry_xpc_symbols};
            for (size_t t = 0; t < sizeof tables / sizeof tables[0]; t++)
                for (const struct ferry_symbol *s = tables[t]; s->name; s++)
                    printf("_%s\n", s->name);
            for (const char *const *p = ferry_passthrough; *p; p++)
                printf("_%s\n", *p);
            return 0;
        } else if (!strcmp(argv[i], "--list-symbols=libobjc")) {
            for (const struct ferry_symbol *s = ferry_objc_symbols; s->name; s++)
                printf("_%s\n", s->name);
            return 0;
        } else if (!strcmp(argv[i], "--list-symbols=libFerryHost")) {
            for (const char *const *p = ferry_host_names; *p; p++)
                printf("_%s\n", *p);
            return 0;
        } else if (!strcmp(argv[i], "--open")) {
            /* the Mac's open, which this system lacks (open.c) */
            return ferry_open(argc - i - 1, argv + i + 1);
        } else if (!strcmp(argv[i], "--dscacheutil")) {
            /* the Mac's dscacheutil, which this system lacks (dscacheutil.c) */
            return ferry_dscacheutil(argc - i - 1, argv + i + 1);
        } else if (!strcmp(argv[i], "--profiles")) {
            /* the Mac's profiles, which this system lacks (macadmin.c) */
            return ferry_profiles(argc - i - 1, argv + i + 1);
        } else if (!strcmp(argv[i], "--system_profiler")) {
            /* the Mac's system_profiler, which this system lacks (macadmin.c) */
            return ferry_system_profiler(argc - i - 1, argv + i + 1);
        } else if (!strcmp(argv[i], "--lsof")) {
            /* the Mac's /usr/sbin/lsof, with processes only and the
             * Mac's device numbers (lsof.c) */
            return ferry_lsof(argc - i - 1, argv + i + 1);
        } else if (!strcmp(argv[i], "--launchctl")) {
            /* the Mac's launchctl, which this system lacks (launchctl.c) */
            return ferry_launchctl(argc - i - 1, argv + i + 1);
        } else if (!strcmp(argv[i], "--which")) {
            /* which, asked by a Mac program for Ferry's own tools: the
             * Mac's path of each, which a Mac program that starts it gets
             * Ferry's tool from (libc_apps.c) */
            for (int a = i + 1; a < argc; a++) {
                for (int t = 0; ferry_mac_tools[t][0]; t++)
                    if (!strcmp(argv[a], ferry_mac_tools[t][0]))
                        puts(ferry_mac_tools[t][1]);
            }
            return 0;
        } else if (!strcmp(argv[i], "--osascript")) {
            /* the Mac's osascript, which this system lacks (osascript.c) */
            return ferry_osascript(argc - i - 1, argv + i + 1);
        } else if (!strcmp(argv[i], "--defaults")) {
            /* the Mac's defaults, which this system lacks: a Mac program of
             * Ferry's own (commands/defaults.m), run as any other is */
            char program[PATH_MAX];
            if (!find_command("defaults", program, sizeof program)) {
                fprintf(stderr, "ferry: Ferry's defaults command isn't here\n");
                return 127;
            }
            argv[i] = program;
            return ferry_run(program, argc - i, argv + i, envp);
        } else if (!strcmp(argv[i], "--uname")) {
            /* the Mac's uname, for an installer package's scripts (sysversion.c) */
            return ferry_uname_command(argc - i - 1, argv + i + 1);
        } else if (!strcmp(argv[i], "--sw_vers")) {
            /* the Mac's sw_vers, likewise */
            return ferry_sw_vers_command(argc - i - 1, argv + i + 1);
        } else if (!strcmp(argv[i], "--ditto")) {
            /* the Mac's ditto, which this system lacks (ditto.c) */
            return ferry_ditto(argc - i - 1, argv + i + 1);
        } else if (!strcmp(argv[i], "--version")) {
            puts("ferry " FERRY_VERSION);
            return 0;
        } else if (!strcmp(argv[i], "--")) {
            i++;
            break;
        } else {
            usage(stderr);
            return 2;
        }
    }
    if (i >= argc) {
        usage(stderr);
        return 2;
    }
    if (getenv("FERRY_VERBOSE"))
        ferry_verbose = 1;
    /* Files the desktop asks the app to open as it starts come in
     * FERRY_OPEN_FILES, not on its command line, as a Mac's Finder sends
     * them in an open request (AppKit's NSApplication opens them). They are
     * this process's: marked with its number, so a program it starts, which
     * inherits its environment, doesn't open them again (freemac 1.408). */
    if (getenv("FERRY_OPEN_FILES") && !getenv("FERRY_OPEN_FILES_PID")) {
        char pid[24];
        snprintf(pid, sizeof pid, "%d", (int)getpid());
        setenv("FERRY_OPEN_FILES_PID", pid, 1);
    }
    ferry_take_mac_env();
    /* Every Intel Mac had at least a Core 2 processor, and Mac programs are
     * built to use its instructions (SSSE3). Some older PCs, and virtual
     * machines set to a plain processor, lack them; such a program stops
     * with "Illegal instruction" the first time it uses one, so say why
     * before it does. */
    __builtin_cpu_init();
    if (!__builtin_cpu_supports("ssse3"))
        fprintf(stderr, "ferry: this processor lacks SSSE3, which every Intel Mac had; a Mac program may stop "
                        "with \"Illegal instruction\" (in a virtual machine, give it the host's processor)\n");
    static char program[PATH_MAX];
    /* An app started by its program's path, as the desktop and the Dock
     * start one (Contents/MacOS/<its program>), is set up as the app it is,
     * as when it's started by the app's own path. Electron's sandbox and
     * graphics switches come with that, and without them Blockbench, opened
     * from the desktop, stopped at once (freemac 1.408). Only the program of
     * an app that isn't inside another: an Electron app's helper apps, and
     * another program in Contents/MacOS (calibre's), are left as they were. */
    static char whole_app[PATH_MAX];
    if (!is_dir(argv[i]) && enclosing_app(argv[i], whole_app, sizeof whole_app)) {
        char main_program[PATH_MAX], a[PATH_MAX], b[PATH_MAX];
        const char *inner = strstr(whole_app, ".app/");
        if (!inner && bundle_program(whole_app, main_program, sizeof main_program) && realpath(main_program, a) &&
            realpath(argv[i], b) && !strcmp(a, b))
            argv[i] = whole_app;
    }
    if (is_dir(argv[i]) && !has_suffix(argv[i], ".pkg") && !has_suffix(argv[i], ".mpkg")) {
        if (!bundle_program(argv[i], program, sizeof program)) {
            fprintf(stderr, "ferry: %s isn't an app: it has no program in Contents/MacOS\n", argv[i]);
            return 126;
        }
        /* An Electron app (Chromium inside) asks the Mac app sandbox to
         * confine its helper processes, and stops if it can't. Ferry has no
         * such sandbox, so the app is told plainly, with Chromium's own
         * switch for running without it, which it passes on to its helpers
         * (freemac 1.265). */
        /* A Mac starts an app (Launch Services, open(1), the Dock) by its
         * full path, so the program sees itself in argv[0] that way, and
         * some find their own files by it after changing directory, as
         * Double Commander does (freemac 1.NEXT). */
        bundle_environment(argv[i]);
        char full[PATH_MAX];
        if (program[0] != '/' && realpath(program, full))
            snprintf(program, sizeof program, "%s", full);
        char electron[PATH_MAX];
        snprintf(electron, sizeof electron, "%s/Contents/Frameworks/Electron Framework.framework", argv[i]);
        char webengine[PATH_MAX];
        snprintf(webengine, sizeof webengine, "%s/Contents/Frameworks/QtWebEngineCore.framework", argv[i]);
        char gecko[PATH_MAX];
        snprintf(gecko, sizeof gecko, "%s/Contents/MacOS/XUL", argv[i]);
        int chromium = is_dir(electron) || chromium_bundle(argv[i]);
        argv[i] = program;
        /* A Gecko app (Firefox, Thunderbird): its content, graphics, media
         * and network helpers each ask for the Mac app sandbox and stop if
         * they can't have it. Gecko's own switches run them without one, so
         * that it knows (about:support shows it), and its crash reporter is
         * left off: it checks in with a helper process of its own over a
         * channel Ferry doesn't carry yet (freemac 1.273). The helpers
         * inherit them. */
        if (access(gecko, F_OK) == 0) {
            static const char *const off[] = {
                "MOZ_DISABLE_CONTENT_SANDBOX", "MOZ_DISABLE_GPU_SANDBOX",     "MOZ_DISABLE_RDD_SANDBOX",
                "MOZ_DISABLE_SOCKET_PROCESS_SANDBOX", "MOZ_DISABLE_GMP_SANDBOX", "MOZ_DISABLE_UTILITY_SANDBOX",
                "MOZ_CRASHREPORTER_DISABLE",
            };
            for (size_t k = 0; k < sizeof off / sizeof off[0]; k++)
                setenv(off[k], "1", 0);
            if (ferry_verbose)
                fprintf(stderr, "ferry: a Gecko app; Ferry has no Mac app sandbox, so its helpers run without one\n");
        }
        if (chromium) {
            int sandbox = 0, gpu = 0, swiftshader = 0;
            for (int k = i + 1; k < argc; k++) {
                sandbox |= !strcmp(argv[k], "--no-sandbox");
                gpu |= !strcmp(argv[k], "--disable-gpu");
                swiftshader |= !strcmp(argv[k], "--enable-unsafe-swiftshader");
            }
            /* Chromium composites a page on the graphics card into shared
             * surfaces that Ferry's OpenGL can't fill in yet, so the window
             * would stay empty; drawn in software instead, it shows (WebGL
             * too, in software; see below). FERRY_ELECTRON_GPU=1 keeps the
             * card (freemac 1.266). */
            const char *keep = getenv("FERRY_ELECTRON_GPU");
            if (keep && *keep && strcmp(keep, "0"))
                gpu = 1;
            const char *add[3];
            int n = 0;
            if (!sandbox)
                add[n++] = "--no-sandbox";
            if (!gpu)
                add[n++] = "--disable-gpu";
            /* Without the card, newer Chromium (Electron 35 and on) no
             * longer falls back to drawing WebGL in software by itself: it
             * wants this switch, named "unsafe" because SwiftShader isn't
             * hardened against hostile web pages. An Electron app shows its
             * own pages, so it gets it and its 3D views work again
             * (Blockbench's model view, freemac 1.387); a browser built on
             * Chromium does not */
            if (!gpu && !swiftshader && is_dir(electron))
                add[n++] = "--enable-unsafe-swiftshader";
            if (n) {
                /* after the app's own arguments (before a "--" that ends
                 * them): an app's parser takes a word after --disable-gpu
                 * for its value, and LosslessCut, given a file to open, took
                 * the file for that (freemac 1.324) */
                int at = argc;
                for (int k = i + 1; k < argc; k++)
                    if (!strcmp(argv[k], "--")) {
                        at = k;
                        break;
                    }
                char **args = calloc((size_t)(argc + n + 1), sizeof *args);
                memcpy(args, argv, (size_t)at * sizeof *args);
                memcpy(args + at, add, (size_t)n * sizeof *args);
                memcpy(args + at + n, argv + at, (size_t)(argc - at) * sizeof *args);
                argv = args;
                argc += n;
                if (ferry_verbose)
                    fprintf(stderr, "ferry: a Chromium app; Ferry has no Mac app sandbox, so it runs without one%s\n",
                            gpu ? "" : ", and draws it in software");
            }
        }
        if (qt_webengine_bundle(webengine))
            qt_webengine_env();
        /* a bundle whose program is a shell script (OpenShot's launch-mac),
         * run with the environment above, which its programs inherit */
        int script_rc = run_bundle_script(program, argc - i, argv + i);
        if (script_rc)
            return script_rc;
    } else if (is_installable(argv[i])) {
        if (!find_installer(program, sizeof program)) {
            fprintf(stderr, "ferry: %s is a Mac installer or disk image, but Ferry's Installer isn't here\n", argv[i]);
            return 126;
        }
        /* the package, then any of the Installer's own options */
        char *file = argv[i];
        char **args = calloc((size_t)(argc - i + 2), sizeof *args);
        args[0] = program;
        args[1] = file;
        for (int k = i + 1; k < argc; k++)
            args[k - i + 1] = argv[k];
        exit(ferry_run(program, argc - i + 1, args, envp));
    } else {
        char app[PATH_MAX], webengine[PATH_MAX + 64];
        if (enclosing_app(argv[i], app, sizeof app)) {
            snprintf(webengine, sizeof webengine, "%s/Contents/Frameworks/QtWebEngineCore.framework", app);
            if (qt_webengine_bundle(webengine))
                qt_webengine_env();
        }
    }
    login_env();
    /* The program sees itself as argv[0], as it would on a Mac. */
    ferry_library_init();
    ferry_commpage_init();
    ferry_thread_tsd_init();
    ferry_crash_report_init();
    ferry_profile_init();
    /* the environment as Ferry left it (the variables set above included):
     * a program that reads main's envp, as Go's runtime does, sees them too */
    extern char **environ;
    (void)envp;
    exit(ferry_run(argv[i], argc - i, argv + i, environ));
}
