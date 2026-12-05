/* SPDX-License-Identifier: GPL-3.0-or-later
 * The bottom of the chain: found only through the run path of the library
 * that loaded the one that needs it (freemac 1.351, Ferry 0.169.0). */
int leaf_value(void) { return 42; }
