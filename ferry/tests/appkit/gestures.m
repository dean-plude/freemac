/* Gesture recognizers follow mouse presses (freemac 1.411): click, double
 * click, press and pan recognizers on a view, a delegate that says no, a
 * recognizer that delays the press, one on the view around another, and
 * one an app writes itself. */
#import <Cocoa/Cocoa.h>
#include <stdio.h>

static NSTimeInterval clock_now;

static NSEvent *mouse(NSEventType type, NSWindow *w, NSView *v, NSPoint p, NSInteger clicks)
{
    clock_now += 0.02;
    return [NSEvent mouseEventWithType:type location:[v convertPoint:p toView:nil] modifierFlags:0 timestamp:clock_now
                          windowNumber:[w windowNumber] context:nil eventNumber:0 clickCount:clicks pressure:1];
}
static void turn(NSTimeInterval t) { [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:t]]; }

static const char *state_name(NSGestureRecognizerState s)
{
    switch (s) {
    case NSGestureRecognizerStatePossible: return "possible";
    case NSGestureRecognizerStateBegan: return "began";
    case NSGestureRecognizerStateChanged: return "changed";
    case NSGestureRecognizerStateEnded: return "ended";
    case NSGestureRecognizerStateCancelled: return "cancelled";
    case NSGestureRecognizerStateFailed: return "failed";
    }
    return "?";
}

@interface Pad : NSView
@property NSMutableArray *log;
@end
@implementation Pad
- (BOOL)isFlipped { return YES; }
- (void)mouseDown:(NSEvent *)e { [_log addObject:@"view down"]; }
- (void)mouseDragged:(NSEvent *)e { [_log addObject:@"view drag"]; }
- (void)mouseUp:(NSEvent *)e { [_log addObject:@"view up"]; }
@end

@interface Watcher : NSObject <NSGestureRecognizerDelegate>
@property NSMutableArray *log;
@property BOOL refuse;
@end
@implementation Watcher
- (void)fired:(NSGestureRecognizer *)g
{
    NSString *what = NSStringFromClass([g class]);
    what = [what stringByReplacingOccurrencesOfString:@"GestureRecognizer" withString:@""];
    what = [what stringByReplacingOccurrencesOfString:@"NS" withString:@""];
    NSMutableString *line = [NSMutableString stringWithFormat:@"%@ %s", what, state_name(g.state)];
    if ([g isKindOfClass:[NSPanGestureRecognizer class]]) {
        NSPoint t = [(NSPanGestureRecognizer *)g translationInView:g.view];
        [line appendFormat:@" by %.0f,%.0f", t.x, t.y];
    }
    if ([g isKindOfClass:[NSClickGestureRecognizer class]] && [(NSClickGestureRecognizer *)g numberOfClicksRequired] == 2)
        [line appendString:@" (double)"];
    NSPoint at = [g locationInView:g.view];
    [line appendFormat:@" at %.0f,%.0f", at.x, at.y];
    [_log addObject:line];
}
- (BOOL)gestureRecognizerShouldBegin:(NSGestureRecognizer *)g { return !_refuse; }
@end

/* a recognizer an app writes: two presses with the right button, close together */
@interface TwoRightClicks : NSGestureRecognizer
@end
@implementation TwoRightClicks {
    int _count;
}
- (void)rightMouseUp:(NSEvent *)e
{
    if (++_count == 2)
        self.state = NSGestureRecognizerStateRecognized;
}
- (void)reset
{
    [super reset];
    if (self.state == NSGestureRecognizerStatePossible && _count >= 2)
        _count = 0;
}
@end

static void show(const char *title, NSMutableArray *log)
{
    printf("%s: %s\n", title, [[log componentsJoinedByString:@"; "] UTF8String]);
    [log removeAllObjects];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
        [w setContentView:root];
        Pad *pad = [[Pad alloc] initWithFrame:NSMakeRect(20, 20, 200, 150)];
        NSMutableArray *log = [NSMutableArray array];
        pad.log = log;
        [root addSubview:pad];
        Watcher *watch = [Watcher new];
        watch.log = log;

        NSClickGestureRecognizer *one = [[NSClickGestureRecognizer alloc] initWithTarget:watch action:@selector(fired:)];
        [pad addGestureRecognizer:one];
        printf("recognizers: %lu, view set %d, state %s\n", (unsigned long)pad.gestureRecognizers.count, one.view == pad,
               state_name(one.state));

        [w sendEvent:mouse(NSEventTypeLeftMouseDown, w, pad, NSMakePoint(30, 40), 1)];
        [w sendEvent:mouse(NSEventTypeLeftMouseUp, w, pad, NSMakePoint(31, 40), 1)];
        show("click", log);
        printf("after: %s\n", state_name(one.state));

        /* moved too far: no click */
        [w sendEvent:mouse(NSEventTypeLeftMouseDown, w, pad, NSMakePoint(30, 40), 1)];
        [w sendEvent:mouse(NSEventTypeLeftMouseDragged, w, pad, NSMakePoint(60, 40), 1)];
        [w sendEvent:mouse(NSEventTypeLeftMouseUp, w, pad, NSMakePoint(60, 40), 1)];
        show("click and move", log);

        /* the right button isn't its button */
        [w sendEvent:mouse(NSEventTypeRightMouseDown, w, pad, NSMakePoint(30, 40), 1)];
        [w sendEvent:mouse(NSEventTypeRightMouseUp, w, pad, NSMakePoint(30, 40), 1)];
        show("right click", log);

        /* a double click */
        NSClickGestureRecognizer *two = [[NSClickGestureRecognizer alloc] initWithTarget:watch action:@selector(fired:)];
        two.numberOfClicksRequired = 2;
        [pad addGestureRecognizer:two];
        for (int c = 1; c <= 2; c++) {
            [w sendEvent:mouse(NSEventTypeLeftMouseDown, w, pad, NSMakePoint(50, 60), c)];
            [w sendEvent:mouse(NSEventTypeLeftMouseUp, w, pad, NSMakePoint(50, 60), c)];
        }
        show("double click", log);
        [pad removeGestureRecognizer:two];

        /* the delegate says no */
        watch.refuse = YES;
        one.delegate = watch;
        [w sendEvent:mouse(NSEventTypeLeftMouseDown, w, pad, NSMakePoint(30, 40), 1)];
        [w sendEvent:mouse(NSEventTypeLeftMouseUp, w, pad, NSMakePoint(30, 40), 1)];
        show("refused", log);
        watch.refuse = NO;
        one.delegate = nil;

        /* turned off */
        one.enabled = NO;
        [w sendEvent:mouse(NSEventTypeLeftMouseDown, w, pad, NSMakePoint(30, 40), 1)];
        [w sendEvent:mouse(NSEventTypeLeftMouseUp, w, pad, NSMakePoint(30, 40), 1)];
        show("disabled", log);
        [pad removeGestureRecognizer:one];

        /* a pan: the view has the press until it moves, then the pan has the rest */
        NSPanGestureRecognizer *pan = [[NSPanGestureRecognizer alloc] initWithTarget:watch action:@selector(fired:)];
        [pad addGestureRecognizer:pan];
        [w sendEvent:mouse(NSEventTypeLeftMouseDown, w, pad, NSMakePoint(10, 10), 1)];
        [w sendEvent:mouse(NSEventTypeLeftMouseDragged, w, pad, NSMakePoint(11, 10), 1)];
        [w sendEvent:mouse(NSEventTypeLeftMouseDragged, w, pad, NSMakePoint(20, 15), 1)];
        [w sendEvent:mouse(NSEventTypeLeftMouseDragged, w, pad, NSMakePoint(40, 30), 1)];
        NSPoint v = [pan velocityInView:pad];
        [w sendEvent:mouse(NSEventTypeLeftMouseUp, w, pad, NSMakePoint(40, 30), 1)];
        show("pan", log);
        printf("pan speed: %.0f,%.0f points a second\n", v.x, v.y);
        /* a click doesn't pan */
        [w sendEvent:mouse(NSEventTypeLeftMouseDown, w, pad, NSMakePoint(10, 10), 1)];
        [w sendEvent:mouse(NSEventTypeLeftMouseUp, w, pad, NSMakePoint(10, 10), 1)];
        show("click on the pan", log);
        [pad removeGestureRecognizer:pan];

        /* a press: held long enough, then moved and let go */
        NSPressGestureRecognizer *press = [[NSPressGestureRecognizer alloc] initWithTarget:watch action:@selector(fired:)];
        press.minimumPressDuration = 0.2;
        [pad addGestureRecognizer:press];
        [w sendEvent:mouse(NSEventTypeLeftMouseDown, w, pad, NSMakePoint(70, 70), 1)];
        turn(0.4);
        [w sendEvent:mouse(NSEventTypeLeftMouseDragged, w, pad, NSMakePoint(75, 72), 1)];
        [w sendEvent:mouse(NSEventTypeLeftMouseUp, w, pad, NSMakePoint(75, 72), 1)];
        show("press", log);
        /* let go too soon */
        [w sendEvent:mouse(NSEventTypeLeftMouseDown, w, pad, NSMakePoint(70, 70), 1)];
        turn(0.05);
        [w sendEvent:mouse(NSEventTypeLeftMouseUp, w, pad, NSMakePoint(70, 70), 1)];
        turn(0.3);
        show("short press", log);
        [pad removeGestureRecognizer:press];

        /* delaying the press: the view gets it only once the click fails */
        NSClickGestureRecognizer *late = [[NSClickGestureRecognizer alloc] initWithTarget:watch action:@selector(fired:)];
        late.delaysPrimaryMouseButtonEvents = YES;
        [pad addGestureRecognizer:late];
        [w sendEvent:mouse(NSEventTypeLeftMouseDown, w, pad, NSMakePoint(30, 40), 1)];
        [w sendEvent:mouse(NSEventTypeLeftMouseUp, w, pad, NSMakePoint(30, 40), 1)];
        show("delayed click", log);
        [w sendEvent:mouse(NSEventTypeLeftMouseDown, w, pad, NSMakePoint(30, 40), 1)];
        [w sendEvent:mouse(NSEventTypeLeftMouseDragged, w, pad, NSMakePoint(80, 40), 1)];
        [w sendEvent:mouse(NSEventTypeLeftMouseUp, w, pad, NSMakePoint(80, 40), 1)];
        show("delayed, then moved", log);
        [pad removeGestureRecognizer:late];

        /* on the view around the one pressed */
        NSClickGestureRecognizer *outer = [[NSClickGestureRecognizer alloc] initWithTarget:watch action:@selector(fired:)];
        [root addGestureRecognizer:outer];
        [w sendEvent:mouse(NSEventTypeLeftMouseDown, w, pad, NSMakePoint(30, 40), 1)];
        [w sendEvent:mouse(NSEventTypeLeftMouseUp, w, pad, NSMakePoint(30, 40), 1)];
        show("click on the view around", log);
        [root removeGestureRecognizer:outer];

        /* one an app writes */
        TwoRightClicks *mine = [[TwoRightClicks alloc] initWithTarget:watch action:@selector(fired:)];
        [pad addGestureRecognizer:mine];
        for (int c = 0; c < 2; c++) {
            [w sendEvent:mouse(NSEventTypeRightMouseDown, w, pad, NSMakePoint(30, 40), 1)];
            [w sendEvent:mouse(NSEventTypeRightMouseUp, w, pad, NSMakePoint(30, 40), 1)];
        }
        show("an app's own", log);
        printf("magnification %.1f, rotation %.0f degrees\n", [[NSMagnificationGestureRecognizer new] magnification],
               ({ NSRotationGestureRecognizer *r = [NSRotationGestureRecognizer new]; r.rotation = M_PI / 2; r.rotationInDegrees; }));
    }
    return 0;
}
