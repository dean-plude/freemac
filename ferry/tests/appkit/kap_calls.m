/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Kap, an Electron 13 screen recorder, needs of AppKit (freemac 1.291,
 * Ferry 0.114.0): a click on a menu bar item whose button has a view over
 * it reaches that view's mouseDown: and mouseUp:, as Electron's tray icon
 * expects, and the button's own action isn't sent; a right click reaches
 * its rightMouseDown: and rightMouseUp:; a window's autodisplay; the Touch
 * Bar's scrubber colour; a colour space's ICC profile by its older name;
 * and a window that isn't opaque keeps its clear background clear. */
#import <Cocoa/Cocoa.h>

@interface TrayView : NSView
@property (strong) NSMutableArray *seen;
@end
@implementation TrayView
- (void)note:(NSString *)what event:(NSEvent *)e
{
    [self.seen addObject:[NSString stringWithFormat:@"%@%@", what,
                                   [NSApp currentEvent] == e ? @" (the current event)" : @""]];
}
- (void)mouseDown:(NSEvent *)e { [self note:@"mouseDown" event:e]; }
- (void)mouseUp:(NSEvent *)e { [self note:@"mouseUp" event:e]; }
- (void)rightMouseDown:(NSEvent *)e { [self note:@"rightMouseDown" event:e]; }
- (void)rightMouseUp:(NSEvent *)e { [self note:@"rightMouseUp" event:e]; }
@end

@interface Target : NSObject
@property int actions;
@end
@implementation Target
- (void)clicked:(id)sender { self.actions++; }
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSStatusItem *item = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
        Target *t = [Target new];
        item.button.target = t;
        item.button.action = @selector(clicked:);
        item.button.title = @"Kap";
        TrayView *v = [[TrayView alloc] initWithFrame:item.button.bounds];
        v.seen = [NSMutableArray array];
        [item.button addSubview:v];

        [item performSelector:@selector(_activate)];
        printf("a click: %s; the button's action sent %d time(s)\n",
               [[v.seen componentsJoinedByString:@", "] UTF8String], t.actions);
        [v.seen removeAllObjects];
        [item performSelector:@selector(_contextClick)];
        printf("a right click: %s\n", [[v.seen componentsJoinedByString:@", "] UTF8String]);

        [v removeFromSuperview];
        [item performSelector:@selector(_activate)];
        printf("with the view gone, the button's action sent %d time(s)\n", t.actions);

        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 40, 30)
                                                  styleMask:NSWindowStyleMaskBorderless
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
        w.autodisplay = NO;
        printf("autodisplay: %d\n", w.isAutodisplay);

        NSColor *c = [[NSColor scrubberTexturedBackgroundColor] colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
        printf("scrubber background: %s, alpha %g\n", c ? "a colour" : "none", c.alphaComponent);

        CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CFDataRef icc = CGColorSpaceCopyICCProfile(cs);
        CFDataRef icc2 = CGColorSpaceCopyICCData(cs);
        printf("ICC profile by the older name: %s\n",
               icc && icc2 && CFEqual(icc, icc2) ? "the same as CopyICCData" : "different");
        if (icc)
            CFRelease(icc);
        if (icc2)
            CFRelease(icc2);
        CGColorSpaceRelease(cs);

        NSWindow *clear = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 8, 8)
                                                      styleMask:NSWindowStyleMaskBorderless
                                                        backing:NSBackingStoreBuffered
                                                          defer:NO];
        clear.opaque = NO;
        clear.backgroundColor = [NSColor clearColor];
        NSBitmapImageRep *rep = [clear.contentView bitmapImageRepForCachingDisplayInRect:NSMakeRect(0, 0, 8, 8)];
        [clear.contentView cacheDisplayInRect:NSMakeRect(0, 0, 8, 8) toBitmapImageRep:rep];
        printf("a clear window that isn't opaque: alpha %g\n", [[rep colorAtX:4 y:4] alphaComponent]);
    }
    return 0;
}
