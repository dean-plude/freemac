/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's AppKit: Wayfire's IPC socket (AWayfire.m), for global hotkeys,
 * other apps' windows (Carbon.m) and the displays (NSScreen), (freemac
 * 1.215, Ferry 0.41.0). */
#ifndef FERRY_APPKIT_WAYFIRE_H
#define FERRY_APPKIT_WAYFIRE_H
#import <Foundation/Foundation.h>

/* The socket's path, or nil when there is no Wayfire to ask. */
NSString *AWayfireSocketPath(void);
BOOL AWayfireAvailable(void);
/* One request and its parsed answer (a dictionary or an array), or nil when
 * Wayfire can't be reached. Any thread. */
id AWayfireCall(NSString *method, NSDictionary *data);
/* The error in an answer ("No such method found!" when the plugin that
 * has the method isn't loaded), or nil when there is none. */
NSString *AWayfireError(id reply);
/* The displays, the main one first: dictionaries with "id", "name",
 * "frame" and "work" (NSValues holding NSRects in Wayfire's layout, whose
 * origin is at the top left and whose y runs down). nil without Wayfire. */
NSArray *AWayfireOutputs(void);
/* The program's own socket for hotkey presses, made the first time and read
 * on the main run loop; handler is called there with each press's tag. */
typedef void (*AWayfireHotkeyHandler)(int64_t tag);
NSString *AWayfireHotkeySocket(AWayfireHotkeyHandler handler);
/* called when a pressed hotkey's Command, Option and Control keys are all
 * let go (Strata's "hotkey-released", freemac 1.299) */
void AWayfireSetHotkeyReleaseHandler(AWayfireHotkeyHandler handler);
/* The same socket, made without a hotkey handler, and the handler for the
 * mouse wheel turns that Strata hands an app's scroll tap there (Strata's
 * "scroll": delta in Wayland's units, down and right positive, and steps in
 * 120ths of a notch; freemac 1.321). */
NSString *AWayfireEventSocket(void);
typedef void (*AWayfireScrollHandler)(BOOL horizontal, double delta, int steps);
void AWayfireSetScrollHandler(AWayfireScrollHandler handler);
/* The keys Strata hands an app's key tap there (freemac 1.325): the key's
 * evdev code, whether it went down, Wayfire's modifier mask and the process
 * whose window had the keyboard. */
typedef void (*AWayfireKeyHandler)(unsigned key, BOOL down, unsigned modifiers, pid_t pid);
void AWayfireSetKeyHandler(AWayfireKeyHandler handler);
/* Watches Wayfire's window events (window-rules/events/watch) on a thread of
 * its own, made the first time: each event bumps a count, which a poller can
 * compare with the count it last saw instead of asking Wayfire again
 * (freemac 1.301). AWayfireWatching() is NO while there is no watch (no
 * Wayfire, a Wayfire that doesn't send events, or the connection lost);
 * then nothing is known, and a poller asks. */
void AWayfireWatchEvents(void);
BOOL AWayfireWatching(void);
unsigned long AWayfireEventCount(void);
#endif
