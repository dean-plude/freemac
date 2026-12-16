/* SPDX-License-Identifier: GPL-3.0-or-later
 * A window given the look it already has (freemac 1.439, Ferry 0.255.0:
 * Blender sets its window's appearance and background colour again on every
 * pass of its loop). Nothing changed, so nothing needs drawing again; a new
 * appearance or colour does. And a window brought forward while another runs
 * modal, as Blender's does whenever it becomes the key window, stays under
 * the modal one. */
#import <Cocoa/Cocoa.h>

@interface Plain : NSView
@end
@implementation Plain
- (void)drawRect:(NSRect)r { }
@end

static const char *yn(BOOL b) { return b ? "yes" : "no"; }

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200)
                                                  styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        w.title = @"Main";
        Plain *v = [[Plain alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
        w.contentView = v;
        [w orderFront:nil];

        NSAppearance *dark = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        w.appearance = dark;
        w.backgroundColor = [NSColor colorWithCalibratedRed:0.1 green:0.2 blue:0.3 alpha:1];
        [v setNeedsDisplay:NO];
        printf("to begin with, to draw: %s\n", yn(v.needsDisplay));

        w.appearance = dark;
        printf("the same appearance, to draw: %s\n", yn(v.needsDisplay));
        w.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        printf("one of the same name, to draw: %s\n", yn(v.needsDisplay));
        w.backgroundColor = [NSColor colorWithCalibratedRed:0.1 green:0.2 blue:0.3 alpha:1];
        printf("the same background, to draw: %s\n", yn(v.needsDisplay));
        v.appearance = nil;
        printf("a view's appearance left unset, to draw: %s\n", yn(v.needsDisplay));

        w.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
        printf("a new appearance, to draw: %s, and it is %s\n", yn(v.needsDisplay), [w.appearance.name UTF8String]);
        [v setNeedsDisplay:NO];
        w.backgroundColor = [NSColor whiteColor];
        printf("a new background kept: %s\n", yn([w.backgroundColor isEqual:[NSColor whiteColor]]));

        /* under a modal window */
        NSPanel *p = [[NSPanel alloc] initWithContentRect:NSMakeRect(50, 50, 200, 100)
                                                styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        p.title = @"Alert";
        NSModalSession s = [NSApp beginModalSessionForWindow:p];
        [NSApp runModalSession:s];
        [w orderFrontRegardless];
        [w orderFront:nil];
        NSMutableArray *names = [NSMutableArray array];
        for (NSWindow *x in [NSApp orderedWindows])
            if (x == w || x == p)
                [names addObject:x.title];
        printf("brought forward under a modal window, front to back: %s\n",
               [[names componentsJoinedByString:@", "] UTF8String]);
        [NSApp endModalSession:s];
    }
    return 0;
}
