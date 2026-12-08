/* Ferry test: NSTextInsertionIndicator, the text cursor as a view of its own
 * (freemac 1.401). Text views written for macOS 14 and later make one. */
#import <Cocoa/Cocoa.h>
#include <stdio.h>

/* how much of the view's middle pixel is its colour: 0 when nothing is drawn */
static int middle(NSView *host, NSView *v)
{
    NSRect r = [v frame];
    NSBitmapImageRep *rep = [host bitmapImageRepForCachingDisplayInRect:[host bounds]];
    [host cacheDisplayInRect:[host bounds] toBitmapImageRep:rep];
    /* the bitmap's rows run from the top */
    NSColor *c = [[rep colorAtX:(NSInteger)NSMidX(r) y:(NSInteger)([host bounds].size.height - NSMidY(r))]
        colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    return [c blueComponent] > 0.8 && [c redComponent] < 0.5 ? 1 : 0;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        NSView *host = [w contentView];
        NSTextInsertionIndicator *ind = [[NSTextInsertionIndicator alloc] initWithFrame:NSMakeRect(50, 20, 4, 40)];
        printf("a view: %s\n", [ind isKindOfClass:[NSView class]] ? "yes" : "no");
        printf("mode at first: %ld (automatic)\n", (long)[ind displayMode]);
        printf("options at first: %ld\n", (long)[ind automaticModeOptions]);
        printf("colour at first is the insertion point colour: %s\n",
               [[ind color] isEqual:[NSColor textInsertionPointColor]] ? "yes" : "no");
        [host addSubview:ind];

        [ind setDisplayMode:NSTextInsertionIndicatorDisplayModeVisible];
        printf("visible: drawn %d\n", middle(host, ind));
        [ind setDisplayMode:NSTextInsertionIndicatorDisplayModeHidden];
        printf("hidden: drawn %d\n", middle(host, ind));
        [ind setDisplayMode:NSTextInsertionIndicatorDisplayModeAutomatic];
        printf("automatic in a window that isn't key: drawn %d\n", middle(host, ind));

        [ind setDisplayMode:NSTextInsertionIndicatorDisplayModeVisible];
        [ind setColor:[NSColor redColor]];
        printf("red: drawn as blue %d\n", middle(host, ind));
        [ind setColor:nil];
        printf("colour reset: %s\n", [[ind color] isEqual:[NSColor textInsertionPointColor]] ? "yes" : "no");

        __block int called = 0;
        [ind setEffectsViewInserter:^(NSView *v) { called++; }];
        printf("inserter kept: %s, called %d\n", [ind effectsViewInserter] ? "yes" : "no", called);
        printf("clicks pass through: %s\n", [ind hitTest:NSMakePoint(52, 40)] == nil ? "yes" : "no");
        [ind release];
        [w release];
    }
    return 0;
}
