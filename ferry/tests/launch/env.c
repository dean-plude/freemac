/* SPDX-License-Identifier: GPL-3.0-or-later */
/* What an app finds in its environment when Ferry starts it as Launch
 * Services would: the variables its Info.plist lists under LSEnvironment
 * (freemac 1.324). Original freemac code. */
#include <stdio.h>
#include <stdlib.h>

static void show(const char *name)
{
    const char *v = getenv(name);
    printf("%s: %s\n", name, v ? v : "(not set)");
}

int main(void)
{
    show("MAC_LAUNCH_CONTEXT");
    show("FERRY_TEST_ESCAPED");
    show("FERRY_TEST_KEPT");
    show("FERRY_TEST_EMPTY");
    show("FERRY_TEST_OUTSIDE");
    return 0;
}
