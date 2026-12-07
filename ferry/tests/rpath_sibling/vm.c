/* SPDX-License-Identifier: GPL-3.0-or-later
 * Stands in for a Java runtime's libjvm: loaded through @rpath from lib/server
 * (freemac 1.378, Ferry 0.194.0). Ferry's own test. */
int vm_value(void) { return 7; }
