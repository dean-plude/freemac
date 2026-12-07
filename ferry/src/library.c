/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * A Mac user's Library folder (freemac 1.NEXT, for TextMate).
 *
 * Ferry gives a Mac program this system's folders where it asks the
 * system for its own (NSSearchPathForDirectoriesInDomains): ~/.local/share
 * for Application Support, ~/.cache for Caches, ~/.config/ferry/preferences
 * for Preferences (freemac 1.341, for SDL). Many programs don't ask:
 * they put "Library/Application Support" after the home folder themselves.
 * TextMate unpacks its bundles into the passwd entry's home there and then
 * looks for them where NSSearchPath points; Go's os.UserConfigDir and
 * Rust's dirs crate give $HOME/Library/Application Support on a Mac. The
 * two would be different folders here, and the program would not find
 * what it wrote.
 *
 * So, when the home folder has no ~/Library/Application Support,
 * ~/Library/Caches or ~/Library/Preferences yet, each is made a link to the
 * folder Ferry gives for it, and both ways lead to the same files. A real
 * folder already there is left as it is. Library is new to this home folder
 * then, so it is listed in the home folder's .hidden file, which this
 * system's file managers read, as a Mac's Finder hides it.
 *
 * The Library that NSSearchPathForDirectoriesInDomains gives, ~/.local/share,
 * gets a Preferences link too (freemac 1.386). wxWidgets keeps an app's
 * settings file in that Library's Preferences folder, which every Mac has,
 * and Hugin said at every start that it couldn't open its settings.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "ferry.h"

/* the folder an XDG variable names, else HOME/fallback, made when missing */
static int xdg(const char *var, const char *home, const char *fallback, char *out, size_t n)
{
    const char *x = getenv(var);
    if (x && x[0] == '/')
        snprintf(out, n, "%s", x);
    else if (snprintf(out, n, "%s/%s", home, fallback) >= (int)n)
        return 0;
    char buf[PATH_MAX];
    snprintf(buf, sizeof buf, "%s", out);
    for (char *c = buf + 1; *c; c++)
        if (*c == '/') {
            *c = 0;
            mkdir(buf, 0700);
            *c = '/';
        }
    mkdir(buf, 0700);
    struct stat s;
    return stat(out, &s) == 0 && S_ISDIR(s.st_mode);
}

/* "Library" on a line of HOME/.hidden, added when it isn't there */
static void hide_library(const char *home)
{
    char path[PATH_MAX], line[PATH_MAX];
    snprintf(path, sizeof path, "%s/.hidden", home);
    FILE *f = fopen(path, "r");
    int last_newline = 1;
    if (f) {
        while (fgets(line, sizeof line, f)) {
            size_t len = strlen(line);
            last_newline = len && line[len - 1] == '\n';
            if (last_newline)
                line[len - 1] = 0;
            if (!strcmp(line, "Library")) {
                fclose(f);
                return;
            }
        }
        fclose(f);
    }
    if ((f = fopen(path, "a"))) {
        fprintf(f, "%sLibrary\n", last_newline ? "" : "\n");
        fclose(f);
    }
}

void ferry_library_init(void)
{
    const char *home = getenv("HOME");
    struct stat s;
    if (!home || home[0] != '/' || !strcmp(home, "/") || stat(home, &s) != 0 || !S_ISDIR(s.st_mode) ||
        access(home, W_OK) != 0)
        return;
    static const struct {
        const char *name, *var, *fallback, *sub;
    } folders[] = {
        {"Application Support", "XDG_DATA_HOME", ".local/share", NULL},
        {"Caches", "XDG_CACHE_HOME", ".cache", NULL},
        /* where NSUserDefaults keeps each app's property list, as on a
         * Mac; apps that keep their own settings files there, as DOSBox
         * Staging does, expect it to exist (freemac 1.341) */
        {"Preferences", "XDG_CONFIG_HOME", ".config", "ferry/preferences"},
    };
    char lib[PATH_MAX];
    if (snprintf(lib, sizeof lib, "%s/Library", home) >= (int)sizeof lib)
        return;
    int made_library = 0;
    for (size_t i = 0; i < sizeof folders / sizeof *folders; i++) {
        char link[PATH_MAX], target[PATH_MAX];
        if (snprintf(link, sizeof link, "%s/%s", lib, folders[i].name) >= (int)sizeof link)
            continue;
        if (lstat(link, &s) == 0)
            continue; /* a real folder, or a link someone made */
        if (!xdg(folders[i].var, home, folders[i].fallback, target, sizeof target))
            continue;
        if (folders[i].sub) {
            /* a folder inside the XDG one, made when missing */
            size_t len = strlen(target);
            if (snprintf(target + len, sizeof target - len, "/%s", folders[i].sub) >= (int)(sizeof target - len))
                continue;
            for (char *c = target + len + 1; *c; c++)
                if (*c == '/') {
                    *c = 0;
                    mkdir(target, 0700);
                    *c = '/';
                }
            mkdir(target, 0700);
            if (stat(target, &s) != 0 || !S_ISDIR(s.st_mode))
                continue;
        }
        if (lstat(lib, &s) != 0) {
            if (mkdir(lib, 0700) != 0)
                return;
            made_library = 1;
        } else if (!S_ISDIR(s.st_mode)) {
            return;
        }
        if (symlink(target, link) != 0 && errno != EEXIST && ferry_verbose)
            fprintf(stderr, "ferry: couldn't link %s to %s: %s\n", link, target, strerror(errno));
    }
    if (made_library)
        hide_library(home);
    /* Preferences in the Library Ferry gives, linked to the same folder */
    char data[PATH_MAX], prefs[PATH_MAX], link[PATH_MAX];
    if (!xdg("XDG_DATA_HOME", home, ".local/share", data, sizeof data) ||
        snprintf(link, sizeof link, "%s/Preferences", data) >= (int)sizeof link || lstat(link, &s) == 0 ||
        snprintf(prefs, sizeof prefs, "%s/Preferences", lib) >= (int)sizeof prefs || stat(prefs, &s) != 0 ||
        !S_ISDIR(s.st_mode) || !realpath(prefs, data))
        return;
    if (symlink(data, link) != 0 && errno != EEXIST && ferry_verbose)
        fprintf(stderr, "ferry: couldn't link %s to %s: %s\n", link, data, strerror(errno));
}
