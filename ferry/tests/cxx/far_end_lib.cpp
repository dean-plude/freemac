/* SPDX-License-Identifier: GPL-3.0-or-later
 * The library of tests/cxx/far_end.cpp: after it is linked, far_end.py adds
 * 0x30000000 to the closing entry of its unwind table. */
extern "C" int quirk_first(int v) { return v + 1; }
extern "C" int quirk_catches(int v)
{
    try {
        if (v > 0)
            throw v * 2;
    } catch (int got) {
        return got;
    }
    return 0;
}
/* the last function of the table: the one whose end the closing entry gives */
extern "C" int quirk_last(int v) { return v * 3; }
