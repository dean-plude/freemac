/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Loop (a SwiftUI window manager) asks of AppKit (freemac 1.305): a
 * view drawn inside shapes (Ferry's own, for SwiftUI's clipShape and mask:
 * a ring cut from a square), the live-resize calls a view hears, and the
 * pressure configuration a view keeps. */
#import <Cocoa/Cocoa.h>

@interface Red : NSView
@end
@implementation Red
- (void)drawRect:(NSRect)r
{
    [[NSColor redColor] set];
    NSRectFill([self bounds]);
}
@end

@interface Resizing : NSView
@property int starts, ends;
@end
@implementation Resizing
- (void)viewWillStartLiveResize { self.starts++; [super viewWillStartLiveResize]; }
- (void)viewDidEndLiveResize { self.ends++; [super viewDidEndLiveResize]; }
@end

static const char *at(NSBitmapImageRep *rep, int x, int y)
{
    NSColor *c = [rep colorAtX:x y:y];
    return [c alphaComponent] < 0.5 ? "clear" : [c redComponent] > 0.5 ? "red" : "other";
}

static void show(const char *what, NSView *v)
{
    NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect:[v bounds]];
    [v cacheDisplayInRect:[v bounds] toBitmapImageRep:rep];
    printf("%s: centre %s, ring %s, corner %s, top edge %s\n", what, at(rep, 50, 50), at(rep, 50, 8),
           at(rep, 2, 2), at(rep, 50, 1));
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        Red *v = [[Red alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        show("whole", v);

        /* a ring 20 wide: the outer circle less the inner one */
        NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(0, 0, 100, 100)];
        [ring appendBezierPath:[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(20, 20, 60, 60)]];
        [ring setWindingRule:NSWindingRuleEvenOdd];
        [v _setFerryClipPaths:@[ ring ]];
        show("ring", v);

        /* two shapes: inside both, so only the ring's top half */
        NSBezierPath *top = [NSBezierPath bezierPathWithRect:NSMakeRect(0, 0, 100, 50)];
        [v _setFerryClipPaths:@[ ring, top ]];
        NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect:[v bounds]];
        [v cacheDisplayInRect:[v bounds] toBitmapImageRep:rep];
        printf("ring and top half: top of ring %s, bottom of ring %s\n", at(rep, 50, 8), at(rep, 50, 92));

        [v _setFerryClipPaths:nil];
        printf("cleared: %d\n", [v _ferryClipPaths] == nil);
        show("whole again", v);

        /* live resize reaches the views inside */
        Resizing *outer = [[Resizing alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)];
        Resizing *inner = [[Resizing alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        [outer addSubview:inner];
        [outer viewWillStartLiveResize];
        [outer viewDidEndLiveResize];
        printf("live resize: outer %d/%d, inner %d/%d\n", outer.starts, outer.ends, inner.starts, inner.ends);

        NSPressureConfiguration *p = [[NSPressureConfiguration alloc]
            initWithPressureBehavior:NSPressureBehaviorPrimaryDeepClick];
        [outer setPressureConfiguration:p];
        printf("pressure kept: %d\n", [outer pressureConfiguration] == p);
    }
    return 0;
}
