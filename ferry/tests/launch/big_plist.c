/* SPDX-License-Identifier: GPL-3.0-or-later */
/* An app whose Info.plist is bigger than 64 KB (freemac 1.444, Ferry
 * 0.259.0): LibreOffice's is 74 KB, every kind of document it opens listed
 * before CFBundleExecutable. Ferry read the first 64 KB only, found no
 * program named there and ran another one in the bundle, a small tool that
 * printed how to use it. run.sh writes the plist: 90 KB of document types,
 * then the program's name and a variable under LSEnvironment. The bundle
 * has this program under two names, and says which was run. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv)
{
    (void)argc;
    const char *name = strrchr(argv[0], '/') ? strrchr(argv[0], '/') + 1 : argv[0];
    const char *v = getenv("FERRY_TEST_BIG_PLIST");
    printf("the program run: %s\n", name);
    printf("FERRY_TEST_BIG_PLIST: %s\n", v ? v : "(not set)");
    return 0;
}
