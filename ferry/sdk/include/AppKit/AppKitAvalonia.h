/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry SDK)
 * What Avalonia's Mac backend (libAvaloniaNative) calls in AppKit besides
 * (freemac 1.NEXT, for UVtools), written from Apple's public documentation;
 * not Apple's header. Implemented in appkit/AppKitAvalonia.m. Imported by
 * AppKit.h. */
#ifndef _FERRY_APPKIT_AVALONIA_H_
#define _FERRY_APPKIT_AVALONIA_H_

@interface NSWindow (FerryBackingType)
/* the kind of backing store the window was made with; every kind draws
 * buffered on Ferry */
@property NSBackingStoreType backingType;
@end

#endif
