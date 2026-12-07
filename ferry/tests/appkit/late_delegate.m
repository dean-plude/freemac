/* SPDX-License-Identifier: GPL-3.0-or-later
 * An app with its own event loop that calls finishLaunching before it sets
 * its delegate, as SDL does (freemac 1.390, Lite XL): the files named on
 * the command line wait for the delegate and reach it as soon as it is
 * set, before the app's own loop asks for its first event. Run with this
 * file's own path as its one argument. */
#import <Cocoa/Cocoa.h>

static BOOL looping;

@interface Late : NSObject <NSApplicationDelegate>
@end
@implementation Late
- (void)application:(NSApplication *)app openURLs:(NSArray<NSURL *> *)urls
{
    for (NSURL *u in urls)
        printf("opened %s %s its loop\n", [[u lastPathComponent] UTF8String], looping ? "in" : "before");
}
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        printf("launched, no delegate yet\n");
        Late *late = [Late new];
        [NSApp setDelegate:late];
        printf("delegate set\n");
        looping = YES;
        NSDate *until = [NSDate dateWithTimeIntervalSinceNow:0.3];
        while ([until timeIntervalSinceNow] > 0) {
            NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:until inMode:NSDefaultRunLoopMode
                                              dequeue:YES];
            if (e)
                [NSApp sendEvent:e];
        }
        printf("loop done\n");
    }
    return 0;
}
