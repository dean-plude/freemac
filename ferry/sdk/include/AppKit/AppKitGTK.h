/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry SDK)
 * What GTK 4's macOS backend calls in AppKit besides, for Pinta
 * (freemac 1.276), written from Apple's public documentation; not Apple's
 * header. Implemented in appkit/AppKitGTK.m. Imported by AppKit.h. */
#ifndef _FERRY_APPKIT_GTK_H_
#define _FERRY_APPKIT_GTK_H_

@interface NSWindow (FerryGTK)
@property BOOL preservesContentDuringLiveResize;
@end

@interface NSView (FerryGTK)
@property BOOL preservesContentDuringLiveResize;
@end

@interface NSApplication (FerryGTK)
- (void)preventWindowOrdering;
@end

@interface NSColor (FerryGTK)
+ (NSColor *)colorFromPasteboard:(NSPasteboard *)pasteBoard;
- (void)writeToPasteboard:(NSPasteboard *)pasteBoard;
@end

#endif
