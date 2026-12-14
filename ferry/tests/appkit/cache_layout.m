/* SPDX-License-Identifier: GPL-3.0-or-later
 * A view drawn into a picture with cacheDisplayInRect:toBitmapImageRep: is
 * laid out first, as a window's views are before they draw (freemac
 * 1.407). NetNewsWire makes its article header icon so: a view outside any
 * window that places its image view in layout, asked for a picture straight
 * away. Before, the image view was still at its zero frame and the picture
 * came out empty. */
#import <Cocoa/Cocoa.h>

@interface IconBox : NSView
@property (strong) NSImageView *imageView;
@property int layouts;
@end

@implementation IconBox
- (instancetype)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    _imageView = [[NSImageView alloc] initWithFrame:NSZeroRect];
    _imageView.imageScaling = NSImageScaleProportionallyUpOrDown;
    [self addSubview:_imageView];
    return self;
}
- (void)setImage:(NSImage *)image
{
    _imageView.image = image;
    self.needsLayout = YES;
}
- (void)layout
{
    self.layouts++;
    _imageView.frame = NSInsetRect(self.bounds, 8, 8);
}
- (void)drawRect:(NSRect)dirty
{
    [[NSColor colorWithCalibratedRed:0 green:0 blue:1 alpha:1] set];
    NSRectFill(dirty);
}
@end

static NSString *colour_at(NSBitmapImageRep *rep, int x, int y)
{
    NSColor *c = [[rep colorAtX:x y:y] colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]];
    if (!c)
        return @"none";
    if (c.alphaComponent < 0.5)
        return @"clear";
    if (c.redComponent > 0.7 && c.greenComponent < 0.3 && c.blueComponent < 0.3)
        return @"red";
    if (c.blueComponent > 0.7 && c.redComponent < 0.3 && c.greenComponent < 0.3)
        return @"blue";
    return [NSString stringWithFormat:@"%.2f %.2f %.2f", c.redComponent, c.greenComponent, c.blueComponent];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSImage *red = [NSImage imageWithSize:NSMakeSize(16, 16) flipped:NO drawingHandler:^BOOL(NSRect r) {
          [[NSColor colorWithCalibratedRed:1 green:0 blue:0 alpha:1] set];
          NSRectFill(r);
          return YES;
        }];
        IconBox *box = [[IconBox alloc] initWithFrame:NSMakeRect(0, 0, 48, 48)];
        [box setImage:red];
        printf("in a window: %s, needs layout: %d\n", box.window ? "yes" : "no", box.needsLayout);
        NSBitmapImageRep *rep = [box bitmapImageRepForCachingDisplayInRect:box.bounds];
        [box cacheDisplayInRect:box.bounds toBitmapImageRep:rep];
        printf("laid out %d time(s), image view at %s\n", box.layouts, [NSStringFromRect(box.imageView.frame) UTF8String]);
        printf("picture %ldx%ld: middle %s, corner %s\n", (long)rep.pixelsWide, (long)rep.pixelsHigh,
               [colour_at(rep, 24, 24) UTF8String], [colour_at(rep, 2, 2) UTF8String]);
        printf("needs layout after: %d\n", box.needsLayout);
        /* nothing marked: no second layout */
        NSBitmapImageRep *again = [box bitmapImageRepForCachingDisplayInRect:box.bounds];
        [box cacheDisplayInRect:box.bounds toBitmapImageRep:again];
        printf("drawn again, laid out %d time(s): middle %s\n", box.layouts, [colour_at(again, 24, 24) UTF8String]);
    }
    return 0;
}
