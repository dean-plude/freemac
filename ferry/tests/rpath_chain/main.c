/* SPDX-License-Identifier: GPL-3.0-or-later
 * dyld's search for an @rpath library: the run paths of the library that
 * needs it, then of each library up the chain that caused it to load, then
 * of the program. The leaf here is found only through the top library's
 * run path, as Flameshot's libbrotlicommon is found through QtGui's
 * (freemac 1.351, Ferry 0.169.0). Ferry's own test. */
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

int top_value(void);

int main(void)
{
    printf("top_value %d\n", top_value());
    Dl_info info;
    void *leaf = dlsym(RTLD_DEFAULT, "leaf_value");
    printf("the leaf is loaded: %s, from Frameworks: %s\n", leaf ? "yes" : "no",
           leaf && dladdr(leaf, &info) && strstr(info.dli_fname, "/Frameworks/libleaf.dylib") ? "yes" : "no");
    return 0;
}
