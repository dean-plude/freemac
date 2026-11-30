/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * What Ice, the menu bar organizer, calls besides the rest of AppKit
 * (freemac 1.286), with the names and types Apple's documentation gives
 * them. */
#ifndef FERRY_APPKIT_ICE_H
#define FERRY_APPKIT_ICE_H

@interface NSWindow (FerryIce)
/* whether the window's views show their tool tips while another app is
 * in front; Ferry shows a window's tool tips while the pointer is over it */
@property BOOL allowsToolTipsWhenApplicationIsInactive;
@end

#endif
