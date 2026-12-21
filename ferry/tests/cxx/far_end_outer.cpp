/* SPDX-License-Identifier: GPL-3.0-or-later
 * The library tests/cxx/far_end.cpp opens: it throws and catches, above
 * libquirk in memory and described to the unwinder after it. */
#include <cstdio>
#include <stdexcept>
#include <string>

extern "C" int quirk_first(int), quirk_catches(int), quirk_last(int);

struct Missing : std::runtime_error {
    using std::runtime_error::runtime_error;
};

__attribute__((noinline)) static void reader(const std::string &name)
{
    if (name.empty())
        throw Missing("no such element");
    std::printf("read %s\n", name.c_str());
}
__attribute__((noinline)) static int layer(const std::string &name)
{
    std::string kept = "layer " + name;   /* something to destroy on the way */
    reader(name);
    return (int)kept.size();
}

extern "C" int outer_run()
{
    std::printf("the library: %d %d %d\n", quirk_first(1), quirk_catches(4), quirk_last(5));
    try {
        throw 42;
    } catch (int v) {
        std::printf("caught %d\n", v);
    }
    try {
        layer("settings");
        layer("");
        std::printf("not reached\n");
    } catch (const Missing &e) {
        std::printf("caught Missing: %s\n", e.what());
    }
    /* and through the library's own frames */
    std::printf("the library catches its own: %d\n", quirk_catches(21));
    return 0;
}
