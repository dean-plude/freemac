/* SPDX-License-Identifier: GPL-3.0-or-later
 * free() given a block that isn't from malloc but from the program's own
 * static storage (freemac 1.351, Ferry 0.169.0). A Mac's free finds no zone
 * that owns it and leaves it alone; Qt's clean-up at exit deletes every
 * converter it was given, and Flameshot gives it one that is a static
 * object. Ferry's own test. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static char buffer[64] = "in the program's data";
static char zeroed[4096];
struct converter {
    void *vtable;
    int kind;
};
static struct converter converter = {0, 7};
static const char text[] = "a constant string";

/* passed through a volatile, as the pointer reaches free in Qt: the
 * compiler can't see where it came from */
static void let_go(void *p)
{
    void *volatile v = p;
    free(v);
}

int main(void)
{
    let_go(buffer);
    printf("a static buffer freed, still \"%s\"\n", buffer);
    let_go(zeroed + 128);
    printf("inside a zeroed one, still %d\n", zeroed[128]);
    let_go(&converter);
    printf("a static object freed, kind still %d\n", converter.kind);
    let_go((void *)text);
    printf("a constant freed, still \"%s\"\n", text);
    free(NULL);
    char *p = malloc(32);
    strcpy(p, "malloc still works");
    printf("%s\n", p);
    free(p);
    return 0;
}
