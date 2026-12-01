// AltTab's switcher (freemac 1.299): what its look rests on.
//  - An image with cap insets (a small rounded box) stretches only its
//    middle when drawn larger: the corners keep their size, the edges
//    stretch one way. A 20x20 picture, red corners 5 wide, blue edges and a
//    green middle, is drawn into 100x40.
//  - An overlay scroller shows only when there is something to scroll, as
//    on a Mac: a scroll view whose document fits keeps its whole width.
//  - A window whose background is wholly clear shows nothing where it
//    draws nothing, even when it says it is opaque.
#import <Cocoa/Cocoa.h>

static const char *colour(NSBitmapImageRep *rep, int x, int y)
{
    NSColor *c = [[rep colorAtX:x y:y] colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    if (c.alphaComponent < 0.1)
        return "clear";
    if (c.redComponent > 0.7 && c.greenComponent < 0.3 && c.blueComponent < 0.3)
        return "red";
    if (c.blueComponent > 0.7 && c.redComponent < 0.3 && c.greenComponent < 0.3)
        return "blue";
    if (c.greenComponent > 0.7 && c.redComponent < 0.3 && c.blueComponent < 0.3)
        return "green";
    return "other";
}

static NSBitmapImageRep *canvas(int w, int h)
{
    return [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h bitsPerSample:8
                                              samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                                               colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSImage *box = [NSImage imageWithSize:NSMakeSize(20, 20) flipped:NO drawingHandler:^BOOL(NSRect r) {
            [[NSColor redColor] setFill];
            NSRectFill(r);
            [[NSColor blueColor] setFill];
            NSRectFill(NSMakeRect(5, 0, 10, 20));
            NSRectFill(NSMakeRect(0, 5, 20, 10));
            [[NSColor greenColor] setFill];
            NSRectFill(NSMakeRect(5, 5, 10, 10));
            return YES;
        }];
        box.capInsets = NSEdgeInsetsMake(5, 5, 5, 5);
        box.resizingMode = NSImageResizingModeStretch;
        NSBitmapImageRep *rep = canvas(100, 40);
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
        [box drawInRect:NSMakeRect(0, 0, 100, 40)];
        [NSGraphicsContext restoreGraphicsState];
        // colorAtX:y: counts y from the top
        printf("corners: %s %s %s %s\n", colour(rep, 2, 2), colour(rep, 97, 2), colour(rep, 2, 37),
               colour(rep, 97, 37));
        printf("top edge beside the corner: %s, side edge below it: %s\n", colour(rep, 12, 2), colour(rep, 2, 12));
        printf("middle: %s %s\n", colour(rep, 50, 20), colour(rep, 12, 12));

        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
        scroll.hasVerticalScroller = YES;
        scroll.documentView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 50)];
        printf("legacy scroller, document fits: content %g wide\n", scroll.contentSize.width);
        scroll.scrollerStyle = NSScrollerStyleOverlay;
        printf("overlay scroller, document fits: content %g wide\n", scroll.contentSize.width);
        [scroll.documentView setFrameSize:NSMakeSize(200, 500)];
        [scroll tile];
        printf("overlay scroller, document taller: scroller shown %s\n",
               scroll.verticalScroller && !scroll.verticalScroller.isHidden ? "yes" : "no");

        NSWindow *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 40, 40)
                                                     styleMask:NSWindowStyleMaskBorderless |
                                                               NSWindowStyleMaskNonactivatingPanel
                                                       backing:NSBackingStoreBuffered
                                                         defer:NO];
        panel.backgroundColor = [NSColor clearColor];
        NSView *dot = [[NSView alloc] initWithFrame:NSMakeRect(10, 10, 20, 20)];
        dot.wantsLayer = YES;
        dot.layer.backgroundColor = [[NSColor greenColor] CGColor];
        [panel.contentView addSubview:dot];
        NSView *content = panel.contentView;
        NSBitmapImageRep *shot = [content bitmapImageRepForCachingDisplayInRect:content.bounds];
        [content cacheDisplayInRect:content.bounds toBitmapImageRep:shot];
        printf("clear panel, opaque %d: corner %s\n", panel.isOpaque, colour(shot, 2, 2));
    }
    printf("exit=0\n");
    return 0;
}
