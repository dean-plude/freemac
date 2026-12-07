/* SPDX-License-Identifier: GPL-3.0-or-later
 * Stands in for JOGL's libnativewindow_awt: unpacked to a folder of its own,
 * with no run paths, it links @rpath/libawt_sib.dylib (freemac 1.378, Ferry
 * 0.194.0). Ferry's own test. */
int awt_value(void);
int plugin_value(void) { return awt_value() + 100; }
