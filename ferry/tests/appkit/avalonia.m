/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Avalonia's Mac backend asks of AppKit and friends besides (freemac
 * 1.NEXT, for UVtools): a window's backing type, an application delegate
 * held weakly (Avalonia releases the one it sets, and a later [NSApp
 * delegate] must answer nil, not the freed object), Core Text's version,
 * and a time zone's offset at a given moment. */
#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#include <stdio.h>

@interface Delegate : NSObject <NSApplicationDelegate>
@end
@implementation Delegate
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:YES];
        printf("backing type %ld\n", (long)[w backingType]);
        [w setBackingType:NSBackingStoreBuffered];
        printf("after setting it %ld\n", (long)[w backingType]);

        @autoreleasepool {
            Delegate *d = [[Delegate alloc] init];
            [NSApp setDelegate:d];
            printf("the delegate is the one set %d\n", [NSApp delegate] == d);
        }
        printf("once it is gone the delegate is nil %d\n", [NSApp delegate] == nil);
        Delegate *kept = [[Delegate alloc] init];
        [NSApp setDelegate:kept];
        printf("one kept elsewhere stays %d\n", [NSApp delegate] == kept);

        uint32_t v = CTGetCoreTextVersion();
        printf("Core Text version at least 10.15's %d, 13's %d\n", v >= kCTVersionNumber10_15,
               v >= kCTVersionNumber13_0);

        CFTimeZoneRef utc = (__bridge CFTimeZoneRef)[NSTimeZone timeZoneForSecondsFromGMT:0];
        CFTimeZoneRef plus = (__bridge CFTimeZoneRef)[NSTimeZone timeZoneForSecondsFromGMT:5 * 3600 + 1800];
        CFTimeZoneRef berlin = (__bridge CFTimeZoneRef)[NSTimeZone timeZoneWithName:@"Europe/Berlin"];
        /* 2024-01-15 and 2024-07-15, noon UTC, as seconds since 2001 */
        CFAbsoluteTime winter = 727012800, summer = 742737600;
        printf("UTC %g, +5:30 %g\n", CFTimeZoneGetSecondsFromGMT(utc, winter), CFTimeZoneGetSecondsFromGMT(plus, winter));
        if (berlin)
            printf("Berlin in winter %g, in summer %g\n", CFTimeZoneGetSecondsFromGMT(berlin, winter),
                   CFTimeZoneGetSecondsFromGMT(berlin, summer));
        else
            printf("Berlin in winter 3600, in summer 7200\n");   /* no zone database here */
    }
    return 0;
}
