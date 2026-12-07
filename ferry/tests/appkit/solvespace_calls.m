/* What SolveSpace asks of the system (freemac 1.382): timers that send a
 * stored invocation, a timer made from a fire date and a block, an empty
 * path that takes no extension (its save panel then says "untitled"), and
 * an overlay scroller, which draws no track under its knob. */
#import <Cocoa/Cocoa.h>

@interface Counter : NSObject
@property int count;
- (void)addOne;
@end
@implementation Counter
- (void)addOne { self.count++; }
@end

static void runFor(double seconds)
{
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

/* The alpha of the scroller's top corner, drawn into a bitmap. */
static int cornerAlpha(NSScrollerStyle style)
{
    NSScroller *s = [[NSScroller alloc] initWithFrame:NSMakeRect(0, 0, 15, 200)];
    s.scrollerStyle = style;
    s.knobStyle = NSScrollerKnobStyleLight;
    s.enabled = YES;
    s.knobProportion = 0.2;
    s.doubleValue = 1.0;
    NSBitmapImageRep *rep = [s bitmapImageRepForCachingDisplayInRect:[s bounds]];
    [s cacheDisplayInRect:[s bounds] toBitmapImageRep:rep];
    NSUInteger px[4] = {0};
    [rep getPixel:px atX:7 y:2];
    return (int)px[3];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        Counter *c = [Counter new];
        NSMethodSignature *sig = [c methodSignatureForSelector:@selector(addOne)];
        NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
        inv.target = c;
        inv.selector = @selector(addOne);
        NSTimer *once = [NSTimer scheduledTimerWithTimeInterval:0.01 invocation:inv repeats:NO];
        runFor(0.2);
        printf("invocation timer: fired %d, still valid %s\n", c.count, once.valid ? "yes" : "no");

        Counter *r = [Counter new];
        NSInvocation *again = [NSInvocation invocationWithMethodSignature:sig];
        again.target = r;
        again.selector = @selector(addOne);
        NSTimer *repeating = [NSTimer timerWithTimeInterval:0.02 invocation:again repeats:YES];
        [[NSRunLoop currentRunLoop] addTimer:repeating forMode:NSDefaultRunLoopMode];
        runFor(0.3);
        [repeating invalidate];
        printf("repeating invocation timer: more than once %s, interval %.2f\n", r.count > 1 ? "yes" : "no",
               repeating.timeInterval);

        __block int blockFired = 0;
        NSDate *soon = [NSDate dateWithTimeIntervalSinceNow:0.05];
        NSTimer *dated = [[NSTimer alloc] initWithFireDate:soon interval:0 repeats:NO block:^(NSTimer *t) {
            blockFired++;
        }];
        printf("fire date kept: %s\n", fabs([dated.fireDate timeIntervalSinceDate:soon]) < 0.001 ? "yes" : "no");
        [[NSRunLoop currentRunLoop] addTimer:dated forMode:NSDefaultRunLoopMode];
        runFor(0.2);
        printf("block timer from a date: fired %d\n", blockFired);

        printf("empty path with an extension: %s\n", [@"" stringByAppendingPathExtension:@"slvs"] ? "a name" : "nil");
        printf("a name with an extension: %s\n", [[@"part" stringByAppendingPathExtension:@"slvs"] UTF8String]);
        printf("a resource with no name: %s\n",
               [[NSBundle mainBundle] pathForResource:@"" ofType:@"slvs"] ? "found" : "none");

        printf("overlay scroller's track: %s\n", cornerAlpha(NSScrollerStyleOverlay) == 0 ? "clear" : "drawn");
        printf("legacy scroller's track: %s\n", cornerAlpha(NSScrollerStyleLegacy) == 255 ? "drawn" : "clear");
    }
    return 0;
}
