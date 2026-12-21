/* SPDX-License-Identifier: GPL-3.0-or-later
 * A library whose unwind table ends far past its code (freemac 1.444,
 * Ferry 0.259.0, LibreOffice). The last entry of a compact unwind table
 * only says where the last function ends, and a library linked at an
 * address of its own can have that address added into it: LibreOffice's
 * libfbclient gave its last function 800 MB. Ferry described that to the
 * C++ unwinder as it stood, so the function covered the libraries loaded
 * above it, and an exception thrown in those found no handler: LibreOffice
 * ended on the first exception its settings reader throws and catches.
 * libquirk here is such a library (tests/cxx/far_end.py makes it one). The
 * unwinder takes the first description that covers an address, so the
 * library has to be described before the code that throws and sit below it
 * in memory, as libfbclient was: this program opens libouter, which brings
 * libquirk in after itself, and the exceptions are thrown and caught in
 * libouter (tests/cxx/far_end_outer.cpp). */
#include <cstdio>
#include <dlfcn.h>
#include <libgen.h>
#include <string>

int main(int argc, char **argv)
{
    (void)argc;
    std::string dir = dirname(argv[0]);
    void *outer = dlopen((dir + "/far_end_lib/libouter.dylib").c_str(), RTLD_NOW);
    if (!outer) {
        std::printf("libouter didn't open: %s\n", dlerror());
        return 1;
    }
    int (*run)(void) = (int (*)(void))dlsym(outer, "outer_run");
    return run ? run() : 2;
}
