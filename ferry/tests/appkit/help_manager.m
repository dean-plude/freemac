/* Ferry test: NSHelpManager (freemac 1.401). Context help is kept for the
 * objects it is set for; with no help viewer, books aren't registered. */
#import <Cocoa/Cocoa.h>
#include <stdio.h>

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSHelpManager *hm = [NSHelpManager sharedHelpManager];
        printf("one shared: %s\n", hm == [NSHelpManager sharedHelpManager] ? "yes" : "no");
        NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        printf("no help at first: %s\n", [hm contextHelpForObject:v] ? "no" : "yes");
        [hm setContextHelp:[[[NSAttributedString alloc] initWithString:@"Drag to resize"] autorelease] forObject:v];
        printf("help kept: %s\n", [[[hm contextHelpForObject:v] string] UTF8String]);
        printf("shown: %s\n", [hm showContextHelpForObject:v locationHint:NSZeroPoint] ? "yes" : "no");
        [hm removeContextHelpForObject:v];
        printf("help removed: %s\n", [hm contextHelpForObject:v] ? "no" : "yes");
        [v release];

        __block int on = 0, off = 0;
        id a = [[NSNotificationCenter defaultCenter] addObserverForName:NSContextHelpModeDidActivateNotification
                                                                 object:nil queue:nil
                                                             usingBlock:^(NSNotification *n) { on++; }];
        id b = [[NSNotificationCenter defaultCenter] addObserverForName:NSContextHelpModeDidDeactivateNotification
                                                                 object:nil queue:nil
                                                             usingBlock:^(NSNotification *n) { off++; }];
        [NSApp activateContextHelpMode:nil];
        printf("context help mode: %s, told %d\n", [NSHelpManager isContextHelpModeActive] ? "on" : "off", on);
        [NSHelpManager setContextHelpModeActive:NO];
        printf("context help mode: %s, told %d\n", [NSHelpManager isContextHelpModeActive] ? "on" : "off", off);
        [[NSNotificationCenter defaultCenter] removeObserver:a];
        [[NSNotificationCenter defaultCenter] removeObserver:b];

        printf("books registered: %s\n", [hm registerBooksInBundle:[NSBundle mainBundle]] ? "yes" : "no");
        printf("the app answers showHelp: %s\n", [NSApp respondsToSelector:@selector(showHelp:)] ? "yes" : "no");
    }
    return 0;
}
