/* SPDX-License-Identifier: GPL-3.0-or-later
 * What NetNewsWire asks of Foundation and AppKit besides (freemac 1.278):
 * NSSet's block methods; a window's identifier; a responder's restorable
 * state, which Ferry doesn't keep; NSUserActivity's persistent identifier
 * and the deletion of saved activities; an app group's container; a
 * separator box's thin intrinsic size, so that a line under a header stays
 * a line; and a wrapping label's fitting size held to its maximum number of
 * lines, by which NetNewsWire sizes its article rows. */
#import <Cocoa/Cocoa.h>
#include <stdio.h>

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSSet *s = [NSSet setWithObjects:@1, @2, @3, @4, nil];
        __block NSInteger sum = 0;
        [s enumerateObjectsUsingBlock:^(NSNumber *n, BOOL *stop) { sum += [n integerValue]; }];
        NSSet *even = [s objectsPassingTest:^BOOL(NSNumber *n, BOOL *stop) { return [n integerValue] % 2 == 0; }];
        __block int seen = 0;
        [s enumerateObjectsWithOptions:0 usingBlock:^(id o, BOOL *stop) { if (++seen == 2) *stop = YES; }];
        printf("set: sum %ld, even %lu (%s), stopped after %d\n", (long)sum, (unsigned long)[even count],
               [even isKindOfClass:[NSMutableSet class]] ? "mutable" : "a set", seen);

        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200)
                                                  styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
        [w setIdentifier:@"MainWindow"];
        printf("window identifier: %s\n", [[w identifier] UTF8String]);

        NSWindowController *wc = [[NSWindowController alloc] initWithWindow:w];
        [wc invalidateRestorableState];
        NSKeyedArchiver *coder = [[NSKeyedArchiver alloc] initRequiringSecureCoding:NO];
        [wc encodeRestorableStateWithCoder:coder];
        [coder finishEncoding];
        printf("restorable state: key paths %lu\n", (unsigned long)[[NSWindowController restorableStateKeyPaths] count]);

        NSUserActivity *a = [[NSUserActivity alloc] initWithActivityType:@"com.example.read"];
        [a setPersistentIdentifier:@"article-1"];
        [a setEligibleForPrediction:YES];
        printf("activity: %s, prediction %d\n", [[a persistentIdentifier] UTF8String], [a isEligibleForPrediction]);
        __block BOOL deleted = NO;
        [NSUserActivity deleteSavedUserActivitiesWithPersistentIdentifiers:@[ @"article-1" ]
                                                         completionHandler:^{ deleted = YES; }];
        for (int i = 0; i < 50 && !deleted; i++)
            [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
        printf("saved activities deleted: %d\n", deleted);

        NSURL *group = [[NSFileManager defaultManager] containerURLForSecurityApplicationGroupIdentifier:@"group.com.example"];
        printf("group container: %s\n", group ? "yes" : "none");

        NSBox *line = [[NSBox alloc] initWithFrame:NSMakeRect(0, 0, 300, 5)];
        [line setBoxType:NSBoxSeparator];
        NSBox *upright = [[NSBox alloc] initWithFrame:NSMakeRect(0, 0, 5, 300)];
        [upright setBoxType:NSBoxSeparator];
        NSSize ls = [line intrinsicContentSize], us = [upright intrinsicContentSize];
        printf("separators: across %g x %g, upright %g x %g\n", ls.width, ls.height, us.width, us.height);

        NSTextField *label = [NSTextField wrappingLabelWithString:@""];
        [label setFont:[NSFont systemFontOfSize:13]];
        [label setMaximumNumberOfLines:3];
        [label setStringValue:@"But I must explain to you how all this mistaken idea of denouncing pleasure and "
                               "praising pain was born, and I will give you a complete account of the system."];
        [label setPreferredMaxLayoutWidth:76];
        CGFloat three = [label fittingSize].height;
        [label setMaximumNumberOfLines:0];
        CGFloat all = [label fittingSize].height;
        [label setStringValue:@"A\nB\nC"];
        [label setMaximumNumberOfLines:3];
        CGFloat lines = [label fittingSize].height;
        printf("label: three lines as tall as three short ones %d, all lines taller %d\n", three == lines, all > three * 3);
    }
    return 0;
}
