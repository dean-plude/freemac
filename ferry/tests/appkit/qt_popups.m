/* SPDX-License-Identifier: GPL-3.0-or-later
 * What OBS's Qt asks of a Mac for its lists and pop-up menus (freemac
 * 1.246, Ferry 0.69.0), with no display: a pop-up button cell's
 * performClickWithFrame:inView: tracks its menu until it closes before
 * it returns, the choice made or not, as on a Mac; a window that can't
 * become key (a pop-up menu) is never made key; and a number read as a
 * pointer gives its value, as OBS reads a screen's number. A resizable
 * window taller than the screen is made to fit it (1.247). */
#import <Cocoa/Cocoa.h>

@interface NSWindow (FerryPeek)
- (NSView *)_overlayView;
@end
@interface NSView (FerryMenuView)   /* Ferry's in-window menu */
- (void)highlightItemAtIndex:(NSInteger)index;
- (void)chooseHighlightedItem;
- (void)dismiss;
@end

@interface Keyless : NSPanel
@end
@implementation Keyless
- (BOOL)canBecomeKeyWindow { return NO; }
@end

@interface Picker : NSObject
@property (strong) NSWindow *window;
@property NSInteger pick;   /* the item to choose, or -1 to close the menu */
@property BOOL sawOpen;
@property int fired;
@end
@implementation Picker
- (void)act:(NSTimer *)t
{
    self.fired++;
    NSView *open = [self.window _overlayView];
    self.sawOpen = [open isKindOfClass:NSClassFromString(@"AMenuView")];
    if (self.pick >= 0) {
        [open highlightItemAtIndex:self.pick];
        [open chooseHighlightedItem];
    } else
        [open dismiss];
}
@end

int main(void)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200)
                                                  styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered
                                                      defer:NO];
        [w makeKeyAndOrderFront:nil];
        NSView *content = w.contentView;

        Picker *picker = [Picker new];
        picker.window = w;
        for (NSInteger pick = 1; pick >= -1; pick -= 2) {
            NSPopUpButtonCell *cell = [[NSPopUpButtonCell alloc] initTextCell:@"" pullsDown:NO];
            [cell addItemsWithTitles:@[ @"Display 1", @"Display 2", @"Display 3" ]];
            cell.menu.autoenablesItems = NO;   /* as Qt's menus */
            [cell selectItemAtIndex:0];
            picker.pick = pick;
            picker.fired = 0;
            NSTimer *t = [NSTimer timerWithTimeInterval:0.05 target:picker selector:@selector(act:) userInfo:nil
                                                repeats:NO];
            [[NSRunLoop currentRunLoop] addTimer:t forMode:NSEventTrackingRunLoopMode];
            [cell performClickWithFrame:NSMakeRect(20, 20, 160, 24) inView:content];
            printf("cell click (%s): returned after the menu %s, open meanwhile %d, closed now %d, selected %s\n",
                   pick >= 0 ? "choose" : "close", picker.fired == 1 ? "closed" : "was still open", picker.sawOpen,
                   [w _overlayView] == nil, cell.titleOfSelectedItem.UTF8String);
        }

        Keyless *menu = [[Keyless alloc] initWithContentRect:NSMakeRect(20, 20, 120, 80)
                                                   styleMask:NSWindowStyleMaskBorderless
                                                     backing:NSBackingStoreBuffered defer:NO];
        menu.level = NSPopUpMenuWindowLevel;
        [menu orderFront:nil];
        [menu makeKeyWindow];
        printf("keyless window: shown %d, key %d, the window still key %d\n", menu.isVisible, menu.isKeyWindow,
               w.isKeyWindow);

        /* a resizable window taller than the screen is made to fit it, as
         * OBS's first window is; one that can't be resized only comes down */
        NSRect vis = [[NSScreen mainScreen] visibleFrame];
        NSWindow *tall = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, -60, 800, vis.size.height + 60)
                                                     styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                       backing:NSBackingStoreBuffered defer:NO];
        [tall orderFront:nil];
        NSWindow *fixed = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 300)
                                                      styleMask:NSWindowStyleMaskTitled
                                                        backing:NSBackingStoreBuffered defer:NO];
        [fixed setFrame:NSMakeRect(0, NSMaxY(vis) - 200, 400, 300) display:NO];
        [fixed orderFront:nil];
        printf("tall window: fits %d, top at the screen's %d; fixed window: same height %d, top at the screen's %d\n",
               NSHeight(tall.frame) <= NSHeight(vis) && NSMinY(tall.frame) >= NSMinY(vis),
               NSMaxY(tall.frame) == NSMaxY(vis), NSHeight(fixed.frame) == 300,
               NSMaxY(fixed.frame) == NSMaxY(vis));

        /* one that runs off the right and bottom when first shown comes
         * back inside, as Qt grows Tiled's window from the top-left corner
         * of a smaller window it centred; its top stays where it was */
        NSWindow *wide = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 300)
                                                     styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                       backing:NSBackingStoreBuffered defer:NO];
        CGFloat wideTop = NSMaxY(vis) - 100;
        [wide setFrame:NSMakeRect(NSMaxX(vis) - 300, wideTop - 500, 600, 500) display:NO];
        [wide orderFront:nil];
        NSRect wf = wide.frame;
        printf("window off the right and bottom: inside %d, same size %d, top kept %d\n",
               NSMinX(wf) >= NSMinX(vis) && NSMaxX(wf) <= NSMaxX(vis) && NSMinY(wf) >= NSMinY(vis),
               NSWidth(wf) == 600 && NSHeight(wf) == 500,
               NSMaxY(wf) == wideTop || NSMinY(wf) == NSMinY(vis));

        /* Qt's showMaximized() zooms a window before it is shown, as
         * LibreCAD does on its first start: it comes up filling the screen,
         * and a second zoom puts it back */
        NSWindow *big = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 640, 480)
                                                    styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                      backing:NSBackingStoreBuffered defer:NO];
        NSRect before = big.frame;
        [big zoom:nil];
        [big orderFront:nil];
        BOOL filled = NSEqualRects(NSIntegralRect(big.frame), NSIntegralRect(vis));
        BOOL zoomed = big.isZoomed;
        [big zoom:nil];
        printf("zoom before shown: fills the screen %d, zoomed %d; zoom again: back %d, zoomed %d\n", filled,
               zoomed, NSEqualRects(big.frame, before), big.isZoomed);
        [big orderOut:nil];

        NSNumber *screenNumber = @(1);
        printf("number as pointer: %lu, zero %p\n", (unsigned long)(uintptr_t)screenNumber.pointerValue,
               @(0).pointerValue);
    }
    return 0;
}
