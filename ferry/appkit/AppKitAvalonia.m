/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Avalonia's Mac backend (libAvaloniaNative) calls in AppKit besides
 * (freemac 1.NEXT, for UVtools). Written from Apple's public documentation. */
#import "AInternal.h"
#import <objc/runtime.h>

static char backing_type_key;

/* NSWindow.backingType: the backing store kind a window was made with or
 * given since. Only buffered windows remain on macOS (retained and
 * nonretained have been treated as buffered since 10.14), so it is kept
 * and reported, and the window draws the same either way. */
@implementation NSWindow (FerryBackingType)
- (NSBackingStoreType)backingType
{
    NSNumber *n = objc_getAssociatedObject(self, &backing_type_key);
    return n ? (NSBackingStoreType)[n unsignedIntegerValue] : NSBackingStoreBuffered;
}
- (void)setBackingType:(NSBackingStoreType)type
{
    objc_setAssociatedObject(self, &backing_type_key, @(type), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end
