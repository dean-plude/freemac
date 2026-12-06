/* SPDX-License-Identifier: GPL-3.0-or-later
 * C library calls that GitUp 1.4's Mac build makes (freemac 1.365):
 * regcomp_l, the regular-expression compiler that takes a locale, and
 * small blocks from malloc that read as zero, as the Mac's do (GitUp's
 * graph builder reads a pointer from a new block before it writes one).
 * The Mac SDK's xlocale header isn't in Ferry's, so regcomp_l is declared
 * here as the Mac's manual page gives it. */
#include <regex.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int regcomp_l(regex_t *preg, const char *pattern, int cflags, void *locale);

int main(void)
{
    regex_t re;
    int rc = regcomp_l(&re, "^refs/heads/(.+)$", REG_EXTENDED, NULL);
    printf("regcomp_l: %d\n", rc);
    regmatch_t m[2];
    const char *ref = "refs/heads/beans";
    if (!rc && !regexec(&re, ref, 2, m, 0))
        printf("  matched the branch: %.*s\n", (int)(m[1].rm_eo - m[1].rm_so), ref + m[1].rm_so);
    regfree(&re);

    /* fill blocks, free them, then take new blocks of the same sizes */
    int zero = 1;
    for (size_t size = 8; size <= 1024; size *= 2) {
        for (int i = 0; i < 16; i++) {
            char *p = malloc(size);
            memset(p, 0xa5, size);
            free(p);
        }
        unsigned char *q = malloc(size);
        for (size_t i = 0; i < size; i++)
            if (q[i])
                zero = 0;
        free(q);
    }
    printf("small blocks read as zero: %d\n", zero);
    return 0;
}
