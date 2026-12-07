/* SPDX-License-Identifier: GPL-3.0-or-later
 * Stands in for a Java runtime's libjawt: it sits in lib/, one folder above
 * the libjvm stand-in, and nothing has loaded it yet (freemac 1.378, Ferry
 * 0.194.0). Ferry's own test. */
int awt_value(void) { return 35; }
