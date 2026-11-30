/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's reader of compiled asset catalogues (appkit/AAssetCar.m) on the
 * catalogue make_car.py writes (freemac 1.285): a picture kept as it is,
 * one whose rows are run-length coded, as Keka's buttons are, and one in
 * two bands of gzip, as Keka's drop picture is. Each is printed as rows of
 * RGBA pixels. */
#include <stdio.h>
#include <stdlib.h>
#include "AAssetCar.h"

int main(int argc, char **argv)
{
    struct acar *car = argc > 1 ? acar_open(argv[1]) : NULL;
    if (!car) {
        printf("can't open the catalogue\n");
        return 1;
    }
    const char *names[] = {"Raw", "Runs", "Banded", "Missing"};
    for (int i = 0; i < 4; i++) {
        struct acar_bitmap b[4];
        int n = acar_image(car, names[i], b, 4);
        printf("%s: %d\n", names[i], n);
        for (int k = 0; k < n; k++) {
            printf("  %dx%d@%d\n", b[k].width, b[k].height, b[k].scale);
            for (int y = 0; y < b[k].height; y++) {
                printf("   ");
                for (int x = 0; x < b[k].width; x++) {
                    const unsigned char *p = b[k].rgba + 4 * (y * b[k].width + x);
                    printf(" %d,%d,%d,%d", p[0], p[1], p[2], p[3]);
                }
                printf("\n");
            }
            free(b[k].rgba);
        }
    }
    acar_close(car);
    return 0;
}
