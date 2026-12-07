/* SPDX-License-Identifier: GPL-3.0-or-later
 * The toolkit settings a launcher sets and then starts its program with
 * (freemac 1.385): RawTherapee's launcher sets GTK_PATH,
 * GDK_PIXBUF_MODULE_FILE, XDG_DATA_DIRS and the like to its own bundle and
 * runs the real program with execv. That program, another Mac program, must
 * see what the launcher set, or its icons don't load; this system's own
 * programs, which it starts in turn, still keep this system's values, and no
 * name used to carry the values across is left for either to see. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

extern int _NSGetExecutablePath(char *buf, unsigned *size); /* <mach-o/dyld.h> on a Mac */

static const char *show(const char *v) { return v ? v : "(unset)"; }

static int child(const char *how)
{
    printf("%s: GTK_PATH %s\n", how, show(getenv("GTK_PATH")));
    printf("%s: GDK_PIXBUF_MODULE_FILE %s\n", how, show(getenv("GDK_PIXBUF_MODULE_FILE")));
    printf("%s: XDG_DATA_DIRS %s\n", how, show(getenv("XDG_DATA_DIRS")));
    printf("%s: carried name left %s\n", how, getenv("FERRY_MAC_GTK_PATH") ? "yes" : "no");
    printf("%s: other %s\n", how, show(getenv("FERRY_EXEC_ENV_TEST")));
    fflush(stdout);
    system("case \"$GTK_PATH$XDG_DATA_DIRS\" in *App.app*) echo 'this system sees the app values';; "
           "*) echo 'this system keeps its own values';; esac; "
           "echo \"this system sees a carried name: ${FERRY_MAC_GTK_PATH:+yes}${FERRY_MAC_GTK_PATH:-no}\"");
    return 0;
}

int main(int argc, char **argv)
{
    if (argc > 1)
        return child(argv[1]);
    char self[4096];
    unsigned size = sizeof self;
    if (_NSGetExecutablePath(self, &size)) {
        puts("no path");
        return 1;
    }
    setenv("GTK_PATH", "/Applications/App.app/Contents/Resources/lib/gtk-3.0", 1);
    setenv("GDK_PIXBUF_MODULE_FILE", "/tmp/app-loaders.cache", 1);
    setenv("XDG_DATA_DIRS", "/Applications/App.app/Contents/Resources/share", 1);
    setenv("FERRY_EXEC_ENV_TEST", "plain", 1);
    fflush(stdout);
    /* as a launcher does it, by path and by name, in a child so both run */
    const char *ways[] = {"execv", "execvp"};
    for (int i = 0; i < 2; i++) {
        pid_t pid = fork();
        if (pid == 0) {
            char *args[] = {self, (char *)ways[i], NULL};
            if (i == 0)
                execv(self, args);
            else
                execvp(self, args);
            _exit(127);
        }
        int st;
        waitpid(pid, &st, 0);
    }
    return 0;
}
