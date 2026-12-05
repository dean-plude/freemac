/* SPDX-License-Identifier: GPL-3.0-or-later
 * The environment a Mac program sets for its own toolkit (freemac 1.330):
 * Gaphor sets GTK_PATH, GDK_PIXBUF_MODULE_FILE and the like to its own Mac
 * modules, and its Save panel, this system's GTK, must not load them. The
 * program still reads back what it set, and unsets and replaces it as
 * setenv, unsetenv and putenv say; other variables are the process's own. */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const char *show(const char *v) { return v ? v : "(unset)"; }

int main(void)
{
    printf("set: %d\n", setenv("GTK_PATH", "/Applications/App.app/Contents/Resources/lib/gtk-4.0", 1));
    printf("read back: %s\n", show(getenv("GTK_PATH")));
    printf("no overwrite: %d\n", setenv("GTK_PATH", "/elsewhere", 0));
    printf("kept: %s\n", show(getenv("GTK_PATH")));
    printf("overwrite: %d\n", setenv("GTK_PATH", "/elsewhere", 1));
    printf("now: %s\n", show(getenv("GTK_PATH")));
    printf("unset: %d\n", unsetenv("GTK_PATH"));
    printf("after unset: %s\n", show(getenv("GTK_PATH")));
    static char put[] = "GDK_PIXBUF_MODULE_FILE=/Applications/App.app/loaders.cache";
    printf("putenv: %d\n", putenv(put));
    printf("after putenv: %s\n", show(getenv("GDK_PIXBUF_MODULE_FILE")));
    errno = 0;
    printf("bad name: %d %s\n", setenv("GTK=PATH", "x", 1), errno == EINVAL ? "EINVAL" : "?");
    errno = 0;
    printf("empty name: %d %s\n", setenv("", "x", 1), errno == EINVAL ? "EINVAL" : "?");
    /* other variables are the process's own, seen by the programs it starts */
    printf("other: %d\n", setenv("FERRY_TOOLKIT_ENV_TEST", "plain", 1));
    printf("other read back: %s\n", show(getenv("FERRY_TOOLKIT_ENV_TEST")));
    fflush(stdout);
    system("echo \"child sees other: ${FERRY_TOOLKIT_ENV_TEST:-(unset)}\"");
    return 0;
}
