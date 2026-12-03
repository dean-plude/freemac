/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * Force Touch pressure, which Loop's official download sets up (freemac
 * 1.305). There is no Force Touch trackpad here: a configuration is kept and
 * a press is a plain click. Written from Apple's public documentation. */

typedef NS_ENUM(NSInteger, NSPressureBehavior) {
    NSPressureBehaviorUnknown = -1,
    NSPressureBehaviorPrimaryDefault = 0,
    NSPressureBehaviorPrimaryClick = 1,
    NSPressureBehaviorPrimaryGeneric = 2,
    NSPressureBehaviorPrimaryAccelerator = 3,
    NSPressureBehaviorPrimaryDeepClick = 5,
    NSPressureBehaviorPrimaryDeepDrag = 6,
};

@interface NSPressureConfiguration : NSObject
- (instancetype)initWithPressureBehavior:(NSPressureBehavior)pressureBehavior;
@property (readonly) NSPressureBehavior pressureBehavior;
- (void)set;
@end

@interface NSView (FerryPressure)
@property (strong) NSPressureConfiguration *pressureConfiguration;
@end

/* A view hears when its window's live resize starts and ends; a subclass
 * that overrides these calls super (freemac 1.305, Loop). */
@interface NSView (FerryLiveResize)
- (void)viewWillStartLiveResize;
- (void)viewDidEndLiveResize;
@end

/* Ferry's own: the shapes a view draws inside (inside all of them), in
 * its coordinates measured down from its top-left corner, as SwiftUI's
 * clipShape and mask cut what they hold (freemac 1.305, Loop). Nil draws
 * the whole view. */
@interface NSView (FerryClip)
@property (nullable, copy, setter=_setFerryClipPaths:) NSArray<NSBezierPath *> *_ferryClipPaths;
@end
