/* SPDX-License-Identifier: GPL-3.0-or-later
 * The toolkit settings a launcher sets and then starts its program with
 * (freemac 1.385): RawTherapee's launcher sets GTK_PATH,
 * GDK_PIXBUF_MODULE_FILE, XDG_DATA_DIRS and the like to its own bundle and
 * runs the real program with execv. That program, another Mac program, must
 * see what the launcher set, or its icons don't load; this system's own
 * programs, which it starts in turn, still keep this system's values. A Mac
 * program a shell starts gets the launcher's values back, unless the shell
 * set its own, which then win (Synfig Studio's launcher runs a script with
 * system(3) that sets GTK's variables for the real program, freemac 1.395);
 * the Mac program sees no name used to carry the values across. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

extern int _NSGetExecutablePath(char *buf, unsigned *size); /* <mach-o/dyld.h> on a Mac */

static const char *show(const char *v) { return v ? v : "(unset)"; }

static char self[4096];

static int child(const char *how)
{
    printf("%s: GTK_PATH %s\n", how, show(getenv("GTK_PATH")));
    printf("%s: GDK_PIXBUF_MODULE_FILE %s\n", how, show(getenv("GDK_PIXBUF_MODULE_FILE")));
    printf("%s: XDG_DATA_DIRS %s\n", how, show(getenv("XDG_DATA_DIRS")));
    printf("%s: FONTCONFIG_PATH %s\n", how, show(getenv("FONTCONFIG_PATH")));
    printf("%s: carried name left %s\n", how, getenv("FERRY_MAC_GTK_PATH") ? "yes" : "no");
    printf("%s: other %s\n", how, show(getenv("FERRY_EXEC_ENV_TEST")));
    fflush(stdout);
    system("case \"$GTK_PATH$XDG_DATA_DIRS$FONTCONFIG_PATH\" in *App.app*) echo 'this system sees the app values';; "
           "*) echo 'this system keeps its own values';; esac; "
           "echo \"this system carries the app values on: ${FERRY_MAC_GTK_PATH:+yes}\"");
    return 0;
}

/* a Mac program a shell starts: the shell's own value, where it set one */
static void shell_starts(const char *how, const char *script)
{
    char cmd[8192];
    /* by Ferry's path, as the binfmt_misc entry freemac registers would */
    const char *ferry = getenv("FERRY_TEST_FERRY");
    snprintf(cmd, sizeof cmd, "%s'%s' '%s' %s", script, ferry ? ferry : "ferry", self, how);
    fflush(stdout);
    system(cmd);
}

int main(int argc, char **argv)
{
    if (argc > 1 && !strncmp(argv[1], "shell", 5)) {
        printf("%s: GTK_PATH %s\n", argv[1], show(getenv("GTK_PATH")));
        printf("%s: XDG_DATA_DIRS %s\n", argv[1], show(getenv("XDG_DATA_DIRS")));
        printf("%s: carried name left %s\n", argv[1], getenv("FERRY_MAC_GTK_PATH") ? "yes" : "no");
        return 0;
    }
    if (argc > 1)
        return child(argv[1]);
    unsigned size = sizeof self;
    if (_NSGetExecutablePath(self, &size)) {
        puts("no path");
        return 1;
    }
    setenv("GTK_PATH", "/Applications/App.app/Contents/Resources/lib/gtk-3.0", 1);
    setenv("GDK_PIXBUF_MODULE_FILE", "/tmp/app-loaders.cache", 1);
    setenv("XDG_DATA_DIRS", "/Applications/App.app/Contents/Resources/share", 1);
    /* its fonts' settings too, which must not reach the fonts Ferry draws
     * this system's menus with (Synfig Studio, freemac 1.395) */
    setenv("FONTCONFIG_PATH", "/Applications/App.app/Contents/Resources/etc/fonts", 1);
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
    shell_starts("shell-plain", "");
    shell_starts("shell-sets", "GTK_PATH=/Applications/App.app/Contents/Resources/lib/gtk-2 exec ");
    return 0;
}
