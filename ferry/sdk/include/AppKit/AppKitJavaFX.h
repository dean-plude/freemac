/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry SDK)
 * What JavaFX's Glass toolkit calls in AppKit besides, for JabRef
 * (freemac 1.NEXT), written from Apple's public documentation; not Apple's
 * header. Implemented in appkit/AppKitJavaFX.m. Imported by AppKit.h. */
#ifndef _FERRY_APPKIT_JAVAFX_H_
#define _FERRY_APPKIT_JAVAFX_H_

@interface NSWindow (FerryJavaFX)
@property BOOL allowsConcurrentViewDrawing;
@end

@interface NSView (FerryJavaFX)
- (void)allocateGState;
- (void)releaseGState;
@end

#endif
