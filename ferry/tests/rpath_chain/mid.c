/* SPDX-License-Identifier: GPL-3.0-or-later
 * The middle of the chain: it needs @rpath/libleaf.dylib, but its own run
 * path leads nowhere, as Flameshot's libbrotlidec needs libbrotlicommon with
 * no run path of its own (freemac 1.351, Ferry 0.169.0). */
int leaf_value(void);
int mid_value(void) { return leaf_value() + 1; }
