/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * Force Touch pressure configurations (freemac 1.305): see AppKitLoop.h.
 * Written from Apple's public documentation; no Apple code was read. */
#import "AInternal.h"
#import <objc/runtime.h>

@implementation NSPressureConfiguration {
    NSPressureBehavior _behavior;
}
- (instancetype)init { return [self initWithPressureBehavior:NSPressureBehaviorPrimaryDefault]; }
- (instancetype)initWithPressureBehavior:(NSPressureBehavior)pressureBehavior
{
    if ((self = [super init])) _behavior = pressureBehavior;
    return self;
}
- (NSPressureBehavior)pressureBehavior { return _behavior; }
/* Makes it the one in effect for the press under way; with no Force Touch
 * trackpad, there is nothing to change. */
- (void)set {}
@end

static char pressure_key;

@implementation NSView (FerryPressure)
- (NSPressureConfiguration *)pressureConfiguration { return objc_getAssociatedObject(self, &pressure_key); }
- (void)setPressureConfiguration:(NSPressureConfiguration *)configuration
{
    objc_setAssociatedObject(self, &pressure_key, configuration, OBJC_ASSOCIATION_RETAIN);
}
@end

@implementation NSView (FerryLiveResize)
/* As on a Mac, a view passes the news on to the views inside it. */
- (void)viewWillStartLiveResize
{
    for (NSView *v in [self subviews]) [v viewWillStartLiveResize];
}
- (void)viewDidEndLiveResize
{
    for (NSView *v in [self subviews]) [v viewDidEndLiveResize];
}
@end
