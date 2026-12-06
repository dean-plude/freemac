/* SPDX-License-Identifier: GPL-3.0-or-later
 * The environment a Mac program sets for its own toolkit (freemac 1.330):
 * Gaphor sets GTK_PATH, GDK_PIXBUF_MODULE_FILE and the like to its own Mac
 * modules, and its Save panel, this system's GTK, must not load them. The
 * program still reads back what it set, and unsets and replaces it as
 * setenv, unsetenv and putenv say; other variables are the process's own.
 * The data directories are kept apart too (freemac 1.350): Rnote names only
 * its own bundle's, and this system's GTK, left without its MIME database
 * and icons, stopped in the Save panel.
 * The list of variables (_NSGetEnviron) agrees with getenv (freemac 1.357):
 * Node.js asks for every name on it when it starts a worker, and Bruno's
 * worker started with no environment when a listed name had no value. A
 * program it starts with that list still gets this system's data dirs. */
#include <errno.h>
#include <spawn.h>
#include <sys/wait.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern char ***_NSGetEnviron(void); /* <crt_externs.h> on a Mac */

static const char *show(const char *v) { return v ? v : "(unset)"; }

/* every name on the list has the value getenv gives, and the toolkit
 * variables the program set are on it */
static void check_list(const char *when)
{
    int listed = 0, agree = 1, data = 0;
    for (char **e = *_NSGetEnviron(); e && *e; e++) {
        const char *eq = strchr(*e, '=');
        if (!eq)
            continue;
        char name[256];
        size_t n = (size_t)(eq - *e) < sizeof name - 1 ? (size_t)(eq - *e) : sizeof name - 1;
        memcpy(name, *e, n);
        name[n] = 0;
        const char *v = getenv(name);
        if (!v || strcmp(v, eq + 1))
            agree = 0;
        if (!strcmp(name, "XDG_DATA_DIRS"))
            data = strstr(eq + 1, "App.app") != NULL;
        listed++;
    }
    printf("%s: list agrees with getenv %d, has entries %d, app data dirs listed %d\n", when, agree, listed > 0,
           data);
}

int main(void)
{
    check_list("at start");
    printf("set: %d\n", setenv("GTK_PATH", "/Applications/App.app/Contents/Resources/lib/gtk-4.0", 1));
    printf("read back: %s\n", show(getenv("GTK_PATH")));
    printf("no overwrite: %d\n", setenv("GTK_PATH", "/elsewhere", 0));
    printf("kept: %s\n", show(getenv("GTK_PATH")));
    printf("overwrite: %d\n", setenv("GTK_PATH", "/elsewhere", 1));
    printf("now: %s\n", show(getenv("GTK_PATH")));
    printf("unset: %d\n", unsetenv("GTK_PATH"));
    printf("after unset: %s\n", show(getenv("GTK_PATH")));
    check_list("after unset");
    static char put[] = "GDK_PIXBUF_MODULE_FILE=/Applications/App.app/loaders.cache";
    printf("putenv: %d\n", putenv(put));
    printf("after putenv: %s\n", show(getenv("GDK_PIXBUF_MODULE_FILE")));
    errno = 0;
    printf("bad name: %d %s\n", setenv("GTK=PATH", "x", 1), errno == EINVAL ? "EINVAL" : "?");
    errno = 0;
    printf("empty name: %d %s\n", setenv("", "x", 1), errno == EINVAL ? "EINVAL" : "?");
    printf("data dirs: %d\n", setenv("XDG_DATA_DIRS", "/Applications/App.app/Contents/Resources/share", 1));
    printf("data dirs read back: %s\n", show(getenv("XDG_DATA_DIRS")));
    check_list("after data dirs");
    fflush(stdout);
    system("case \"$XDG_DATA_DIRS\" in *App.app*) echo 'this system sees the app data dirs';; "
           "*) echo 'this system keeps its own data dirs';; esac");
    /* started with the list itself, as Node.js and Electron start helpers */
    char *argv[] = {"/bin/sh", "-c",
                    "case \"$XDG_DATA_DIRS\" in *App.app*) echo 'spawned with the list: app data dirs';; "
                    "*) echo 'spawned with the list: its own data dirs';; esac",
                    NULL};
    pid_t pid;
    if (posix_spawn(&pid, "/bin/sh", NULL, NULL, argv, *_NSGetEnviron()) == 0)
        waitpid(pid, NULL, 0);
    /* other variables are the process's own, seen by the programs it starts */
    printf("other: %d\n", setenv("FERRY_TOOLKIT_ENV_TEST", "plain", 1));
    printf("other read back: %s\n", show(getenv("FERRY_TOOLKIT_ENV_TEST")));
    fflush(stdout);
    system("echo \"child sees other: ${FERRY_TOOLKIT_ENV_TEST:-(unset)}\"");
    return 0;
}
