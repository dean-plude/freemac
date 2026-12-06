/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Notesnook, an Electron note-taking app, needs of AppKit (freemac
 * 1.357, Ferry 0.175.0): a menu item keeps a subtitle, the second line
 * macOS 14.4 added under an item's title. Electron sets it for each context
 * menu item that has a sublabel, and Notesnook quit the moment a note was
 * right-clicked because menu items didn't know the call. And a look for an
 * event that waits for nothing, made inside a run of the loop as a menu's
 * is, enters and leaves the loop for its observers: Chromium's work ran in
 * the menu's loop with no run it had seen entered, and it stopped. */
#import <Cocoa/Cocoa.h>

/* newer than this SDK's headers, as Electron is built against a newer one */
@interface NSMenuItem (Subtitle)
@property (copy) NSString *subtitle;
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Note"];
        NSMenuItem *pin = [menu addItemWithTitle:@"Pin" action:NULL keyEquivalent:@""];
        NSMenuItem *copy = [menu addItemWithTitle:@"Copy link" action:NULL keyEquivalent:@""];
        printf("answers subtitle: %s\n", [pin respondsToSelector:@selector(setSubtitle:)] ? "yes" : "no");
        printf("none until set: %s\n", [pin subtitle] == nil ? "yes" : "no");

        NSMutableString *s = [NSMutableString stringWithString:@"Keep at the top"];
        [pin setSubtitle:s];
        [s appendString:@" changed"];
        printf("kept: %s\n", [[pin subtitle] UTF8String]);
        printf("its own copy: %s\n", [[pin subtitle] isEqualToString:@"Keep at the top"] ? "yes" : "no");
        printf("the other item has none: %s\n", [copy subtitle] == nil ? "yes" : "no");
        printf("title unchanged: %s\n", [[pin title] UTF8String]);

        [pin setSubtitle:nil];
        printf("cleared: %s\n", [pin subtitle] == nil ? "yes" : "no");

        CFRunLoopRef rl = CFRunLoopGetMain();
        __block int depth = 0, deepest = 0, entries = 0, exits = 0;
        CFRunLoopObserverRef o = CFRunLoopObserverCreateWithHandler(NULL, kCFRunLoopEntry | kCFRunLoopExit, true, 0,
            ^(CFRunLoopObserverRef ob, CFRunLoopActivity a) {
                (void)ob;
                if (a == kCFRunLoopEntry) {
                    entries++;
                    if (++depth > deepest)
                        deepest = depth;
                } else {
                    exits++;
                    depth--;
                }
            });
        CFRunLoopAddObserver(rl, o, kCFRunLoopCommonModes);
        __block BOOL looked = NO;
        CFRunLoopTimerRef t = CFRunLoopTimerCreateWithHandler(NULL, CFAbsoluteTimeGetCurrent() + 0.01, 0, 0, 0,
            ^(CFRunLoopTimerRef tm) {
                (void)tm;
                [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:[NSDate distantPast]
                                      inMode:NSDefaultRunLoopMode dequeue:YES];
                looked = YES;
                CFRunLoopStop(rl);
            });
        CFRunLoopAddTimer(rl, t, kCFRunLoopCommonModes);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 2, false);
        printf("a look inside a run entered the loop again: %s\n", looked && deepest == 2 ? "yes" : "no");
        printf("every entry left: %s\n", entries == exits && depth == 0 ? "yes" : "no");
        CFRunLoopRemoveObserver(rl, o, kCFRunLoopCommonModes);
        CFRelease(o);
        CFRelease(t);
    }
    return 0;
}
