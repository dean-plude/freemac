/* SPDX-License-Identifier: GPL-3.0-or-later
 * The top of the chain: its run path names the folder that holds the leaf,
 * as QtGui's names the app's Frameworks folder (freemac 1.351, Ferry
 * 0.169.0). */
int mid_value(void);
int top_value(void) { return mid_value() * 10; }
