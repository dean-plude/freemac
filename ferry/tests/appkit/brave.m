/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Brave (Chromium) asks of AppKit as it starts (freemac 1.345): the
 * window frame classes it subclasses for its title bars, macOS 26's glass
 * views it builds its frame's backdrop on, a bitmap's colour space as an
 * object, the Services classes whose methods it swaps for its own, a menu
 * item chosen by its index (Brave matches Cmd-Q itself), and the app's own
 * quitting notice reaching the delegate, which ends Brave's run. */
#import <Cocoa/Cocoa.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdio.h>

@interface Delegate : NSObject <NSApplicationDelegate>
@property int launched, terminating, chosen;
@end
@implementation Delegate
- (void)applicationDidFinishLaunching:(NSNotification *)n { self.launched++; }
- (void)applicationWillTerminate:(NSNotification *)n { self.terminating++; }
- (void)choose:(id)sender { self.chosen++; }
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        Class theme = NSClassFromString(@"NSThemeFrame"), next = NSClassFromString(@"NSNextStepFrame");
        printf("frame classes: %d %d, views %d %d\n", theme != Nil, next != Nil,
               [theme isSubclassOfClass:[NSView class]], [next isSubclassOfClass:[NSView class]]);
        Class mine = objc_allocateClassPair(theme, "BraveFrame", 0);
        objc_registerClassPair(mine);
        NSView *frame = [[mine alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
        printf("a subclass of the frame: %d\n", frame != nil);
        [frame release];

        Class glass = NSClassFromString(@"NSGlassEffectView");
        NSView *g = [[glass alloc] initWithFrame:NSMakeRect(0, 0, 120, 60)];
        NSView *content = [[NSView alloc] initWithFrame:NSZeroRect];
        [(id)g setContentView:content];
        [(id)g setCornerRadius:12];
        printf("glass: %d, content inside %d, filled %d, radius %.0f, opaque %d\n", g != nil,
               [content superview] == g, NSEqualRects([content frame], [g bounds]), [(id)g cornerRadius], [g isOpaque]);
        [(id)g setContentView:nil];
        printf("content taken out: %d\n", [content superview] == nil);
        Class group = NSClassFromString(@"NSGlassEffectContainerView");
        NSView *c = [[group alloc] initWithFrame:NSMakeRect(0, 0, 120, 60)];
        [(id)c setSpacing:8];
        [(id)c setContentView:g];
        printf("glass group: %d, spacing %.0f, glass inside %d\n", c != nil, [(id)c spacing], [g superview] == c);
        [c release];
        [g release];
        [content release];

        NSBitmapImageRep *rgb = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:4 pixelsHigh:4
            bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
            bytesPerRow:0 bitsPerPixel:0];
        NSBitmapImageRep *gray = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:4 pixelsHigh:4
            bitsPerSample:8 samplesPerPixel:1 hasAlpha:NO isPlanar:NO colorSpaceName:NSDeviceWhiteColorSpace
            bytesPerRow:0 bitsPerPixel:0];
        printf("bitmap colour spaces: RGB %d, gray %d\n", [[rgb colorSpace] colorSpaceModel] == NSColorSpaceModelRGB,
               [[gray colorSpace] colorSpaceModel] == NSColorSpaceModelGray);
        [rgb release];
        [gray release];

        Class entry = NSClassFromString(@"_NSServiceEntry"), updater = NSClassFromString(@"_NSServicesMenuUpdater");
        SEL populate = NSSelectorFromString(@"populateMenu:withServiceEntries:forDisplay:");
        printf("services classes: %d %d, the methods %d %d\n", entry != Nil, updater != Nil,
               class_getInstanceMethod(entry, @selector(bundleIdentifier)) != NULL,
               class_getInstanceMethod(updater, populate) != NULL);
        NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Services"];
        id u = [[updater alloc] init];
        ((void (*)(id, SEL, id, id, BOOL))objc_msgSend)(u, populate, menu, @[], YES);
        printf("services menu items: %ld\n", (long)[menu numberOfItems]);
        [u release];
        [menu release];

        Delegate *d = [[Delegate alloc] init];
        [NSApp setDelegate:d];
        NSMenu *app = [[NSMenu alloc] initWithTitle:@"App"];
        [[app addItemWithTitle:@"Quit" action:@selector(choose:) keyEquivalent:@"q"] setTarget:d];
        [app performActionForItemAtIndex:0];
        [app performActionForItemAtIndex:5];
        printf("chosen by index: %d\n", d.chosen);
        [NSApp finishLaunching];
        printf("told of the launch: %d\n", d.launched);
        [[NSNotificationCenter defaultCenter] postNotificationName:NSApplicationWillTerminateNotification object:NSApp];
        printf("told of the app's own quitting notice: %d\n", d.terminating);
        [app release];
    }
    return 0;
}
