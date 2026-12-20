/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Qt 5's event loop asks of AppKit and the Objective-C runtime
 * (freemac 1.445, Ferry 0.260.0, Krita).
 *
 * A QEventLoop that waits (a QDialog's exec, a menu, a drag) sends
 * [NSApp run] from inside the handler of the event that started it, and
 * takes its return to mean somebody sent stop:. So a run inside a run is
 * a loop of its own that handles events until a stop:. From 1.396 to 1.444
 * Ferry returned from the second run at once; Qt asked again and again
 * without a pause, and Krita's New Image dialog never came up.
 *
 * "Running" is one flag of the application: after the stop: the run
 * around returns too, once the handler it was in is done, and Qt sends
 * run again for a loop of its own that was not meant to end. In 1.445
 * Ferry kept a flag for each run, and the outer run of Kdenlive's render
 * helper, stopped once by QApplication's quit, never returned (freemac
 * 1.446).
 *
 * As a Qt application closes it puts -[NSApplication sendEvent:] back with
 * method_setImplementation, from a copy it made only if it had replaced
 * it; with no copy the implementation it passes is NULL, which changes
 * nothing on a Mac. Ferry stored it, and the next event went to address 0:
 * Krita opens a first, short-lived application to look at OpenGL. */
#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>

static int handled, inner_handled, level, runs;
static BOOL quit;
static NSTimeInterval inner_took;
static BOOL running_after_inner;

static void post(short subtype)
{
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint
                                   modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:subtype
                                           data1:0 data2:0]
             atStart:NO];
}

@interface App : NSApplication
@end
@implementation App
- (void)sendEvent:(NSEvent *)e
{
    if (e.type != NSEventTypeApplicationDefined) {
        [super sendEvent:e];
        return;
    }
    if (e.subtype) {    /* 0 only wakes the loop */
        handled++;
        if (level)
            inner_handled++;
    }
    switch (e.subtype) {
    case 1: {   /* the click that opens a dialog: wait in a loop of our own */
        NSTimeInterval began = [NSDate timeIntervalSinceReferenceDate];
        [NSTimer scheduledTimerWithTimeInterval:0.3 repeats:NO block:^(NSTimer *t) {
            post(2);
        }];
        post(3);
        level++;
        [NSApp run];
        level--;
        inner_took = [NSDate timeIntervalSinceReferenceDate] - began;
        running_after_inner = [NSApp isRunning];
        post(4);
        break;
    }
    case 2:     /* the dialog's button: ends the inner loop */
        [NSApp stop:nil];
        post(0);
        break;
    case 4:     /* and later the app is quit */
        quit = YES;
        [NSApp stop:nil];
        post(0);
        break;
    }
}
@end

@interface Thing : NSObject
- (int)answer;
@end
@implementation Thing
- (int)answer { return 42; }
@end

int main(void)
{
    @autoreleasepool {
        Method m = class_getInstanceMethod([Thing class], @selector(answer));
        IMP was = method_getImplementation(m);
        IMP old = method_setImplementation(m, NULL);
        printf("no implementation set: returns %s, the method still answers %d\n", old ? "the old one" : "nothing",
               method_getImplementation(m) == was ? [[Thing new] answer] : -1);
        printf("no method to copy from: %s\n", method_getImplementation(NULL) ? "something" : "nothing");

        [App sharedApplication];
        post(1);
        while (!quit && runs < 5) {     /* as Qt's event loop does */
            runs++;
            [NSApp run];
        }
        printf("outer runs: %d (the first ended with the inner one)\n", runs);
        printf("events handled: %d, in the inner loop: %d\n", handled, inner_handled);
        printf("the inner run waited for its stop: %s\n", inner_took >= 0.25 ? "yes" : "no");
        printf("the app was still running after the inner run: %s\n", running_after_inner ? "yes" : "no");
        printf("running now: %s\n", [NSApp isRunning] ? "yes" : "no");
    }
    return 0;
}
