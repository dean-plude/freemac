/* SPDX-License-Identifier: GPL-3.0-or-later
 * The app open.m starts: writes its arguments to $HOME/got.txt. */
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv)
{
    char path[4096];
    snprintf(path, sizeof path, "%s/got.txt", getenv("HOME"));
    FILE *f = fopen(path, "w");
    if (!f)
        return 1;
    fprintf(f, "[");
    for (int i = 1; i < argc; i++)
        fprintf(f, "%s%s", i > 1 ? " " : "", argv[i]);
    fprintf(f, "]\n");
    fclose(f);
    return 0;
}
