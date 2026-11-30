/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * What Ice, the menu bar organizer, calls besides the rest of AppKit
 * (freemac 1.286): see AppKitIce.h. Written from Apple's public
 * documentation; no Apple code was read. */
#import "AInternal.h"
#import <objc/runtime.h>

static char tooltips_key;

@implementation NSWindow (FerryIce)

- (BOOL)allowsToolTipsWhenApplicationIsInactive
{
    NSNumber *n = objc_getAssociatedObject(self, &tooltips_key);
    return n ? [n boolValue] : YES;
}

- (void)setAllowsToolTipsWhenApplicationIsInactive:(BOOL)allows
{
    objc_setAssociatedObject(self, &tooltips_key, @(allows), OBJC_ASSOCIATION_RETAIN);
}

@end
