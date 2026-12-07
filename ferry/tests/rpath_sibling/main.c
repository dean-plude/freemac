/* SPDX-License-Identifier: GPL-3.0-or-later
 * An @rpath library that no run path reaches, found beside a library that was
 * itself loaded through @rpath, or one folder above it. OpenRocket's 3D view
 * unpacks JOGL's libnativewindow_awt to /tmp; it links @rpath/libjawt.dylib
 * with no run paths of its own, and dyld finds the one in the Java runtime's
 * lib folder, above lib/server/libjvm.dylib (freemac 1.378, Ferry 0.194.0).
 * Ferry's own test. */
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

int vm_value(void);

int main(int argc, char **argv)
{
    printf("vm_value %d\n", vm_value());
    if (argc < 2) return 2;
    void *h = dlopen(argv[1], RTLD_NOW | RTLD_GLOBAL);
    printf("plug-in opened: %s\n", h ? "yes" : "no");
    if (!h) { printf("%s\n", dlerror()); return 1; }
    int (*plugin_value)(void) = (int (*)(void))dlsym(h, "plugin_value");
    printf("plugin_value %d\n", plugin_value ? plugin_value() : -1);
    Dl_info info;
    void *awt = dlsym(RTLD_DEFAULT, "awt_value");
    printf("found in the runtime's lib folder: %s\n",
           awt && dladdr(awt, &info) && strstr(info.dli_fname, "/jre/lib/libawt_sib.dylib") ? "yes" : "no");
    return 0;
}
