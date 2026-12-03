/* SPDX-License-Identifier: GPL-3.0-or-later
 * A Qt WebEngine app (Chromium inside) started either way a Mac starts it:
 * as the app, or by the path of one of its programs, as calibre starts its
 * e-book viewer (freemac 1.311). Either way Ferry turns Chromium's Mac
 * sandbox off for it and has it draw its pages in software. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv)
{
    const char *sandbox = getenv("QTWEBENGINE_DISABLE_SANDBOX");
    const char *flags = getenv("QTWEBENGINE_CHROMIUM_FLAGS");
    printf("%s: sandbox off %s, pages in software %s\n", argc > 1 ? argv[1] : "?",
           sandbox && !strcmp(sandbox, "1") ? "yes" : "no", flags && strstr(flags, "--disable-gpu") ? "yes" : "no");
    return 0;
}
