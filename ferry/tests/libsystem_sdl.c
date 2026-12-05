/* What DOSBox Staging, an SDL 2 app, needed (freemac 1.341): the compiler's
 * complex multiplication and division helpers, and a Library/Preferences
 * folder in the home folder, as every Mac has, for its own settings. */
#include <complex.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static volatile double da = 1, db = 2, dc = 3, dd = 4;
static volatile float fa = 1, fb = 2, fc = 3, fd = 4;
static volatile long double la = 1, lb = 2, lc = 3, ld = 4;

int main(void)
{
    /* (1+2i)/(3+4i) = 0.44+0.08i; (1+2i)(3+4i) = -5+10i */
    double complex x = (da + db * I) / (dc + dd * I), y = (da + db * I) * (dc + dd * I);
    printf("double: divided %.2f%+.2fi, multiplied %.0f%+.0fi\n", creal(x), cimag(x), creal(y), cimag(y));
    float complex fx = (fa + fb * I) / (fc + fd * I), fy = (fa + fb * I) * (fc + fd * I);
    printf("float: divided %.2f%+.2fi, multiplied %.0f%+.0fi\n", crealf(fx), cimagf(fx), crealf(fy), cimagf(fy));
    long double complex lx = (la + lb * I) / (lc + ld * I), ly = (la + lb * I) * (lc + ld * I);
    printf("long double: divided %.2Lf%+.2Lfi, multiplied %.0Lf%+.0Lfi\n", creall(lx), cimagl(lx), creall(ly),
           cimagl(ly));

    const char *home = getenv("HOME");
    char path[1024];
    snprintf(path, sizeof path, "%s/Library/Preferences", home ? home : "");
    struct stat s;
    int dir = stat(path, &s) == 0 && S_ISDIR(s.st_mode);
    snprintf(path, sizeof path, "%s/Library/Preferences/SDLTest", home ? home : "");
    int made = mkdir(path, 0755) == 0 || errno == EEXIST;
    rmdir(path);
    printf("~/Library/Preferences: a folder %d, a folder made in it %d\n", dir, made);
    return 0;
}
