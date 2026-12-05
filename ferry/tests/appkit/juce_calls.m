/* SPDX-License-Identifier: GPL-3.0-or-later
 * What JUCE (Surge XT 1.3.4) counts on in AppKit and Core Text: window
 * numbers listed front to back, so the window under the pointer is the pop-up
 * menu and not the main window behind it; the will-move notification; and one
 * glyph per character when ligatures are turned off (freemac 1.333). */
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>

static NSWindow *window(NSRect r, NSInteger level)
{
    NSWindow *w = [[NSWindow alloc] initWithContentRect:r styleMask:NSWindowStyleMaskBorderless
                                                backing:NSBackingStoreBuffered defer:NO];
    w.level = level;
    w.releasedWhenClosed = NO;
    return w;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *main = window(NSMakeRect(100, 100, 400, 300), NSNormalWindowLevel);
        NSWindow *other = window(NSMakeRect(150, 150, 100, 100), NSNormalWindowLevel);
        NSWindow *menu = window(NSMakeRect(200, 200, 100, 100), NSPopUpMenuWindowLevel);
        [main makeKeyAndOrderFront:nil];
        [menu orderFront:nil];
        [other orderFront:nil];
        NSArray *numbers = [NSWindow windowNumbersWithOptions:0];
        NSUInteger im = [numbers indexOfObject:@(menu.windowNumber)], io = [numbers indexOfObject:@(other.windowNumber)],
                   ia = [numbers indexOfObject:@(main.windowNumber)];
        printf("front to back: menu %s other %s main\n", im < io ? "before" : "after", io < ia ? "before" : "after");
        printf("under the menu: %s\n", [NSWindow windowNumberAtPoint:NSMakePoint(250, 250) belowWindowWithWindowNumber:0] ==
                                                   menu.windowNumber
                                               ? "menu"
                                               : "something else");
        [main orderFront:nil];
        numbers = [NSWindow windowNumbersWithOptions:0];
        printf("main brought forward: %s\n",
               [numbers indexOfObject:@(main.windowNumber)] < [numbers indexOfObject:@(other.windowNumber)] ? "yes"
                                                                                                            : "no");
        printf("ordered windows start with the menu: %s\n", NSApp.orderedWindows.firstObject == menu ? "yes" : "no");
        printf("will-move name: %s\n", NSWindowWillMoveNotification.UTF8String);

        CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 13, NULL);
        for (NSNumber *lig in @[@0, @1]) {
            NSDictionary *a = @{(id)kCTFontAttributeName : (__bridge id)font, (id)kCTLigatureAttributeName : lig};
            NSString *s = @"office fifty affluent";
            CTLineRef line = CTLineCreateWithAttributedString(
                (__bridge CFAttributedStringRef)[[NSAttributedString alloc] initWithString:s attributes:a]);
            CFIndex glyphs = 0;
            for (id run in (__bridge NSArray *)CTLineGetGlyphRuns(line))
                glyphs += CTRunGetGlyphCount((__bridge CTRunRef)run);
            if (lig.intValue == 0)
                printf("ligatures off: %s glyph per character\n", glyphs == (CFIndex)s.length ? "one" : "not one");
            else
                printf("ligatures on: %s\n", glyphs <= (CFIndex)s.length ? "laid out" : "too many glyphs");
            CFRelease(line);
        }
        CFRelease(font);
    }
    return 0;
}
