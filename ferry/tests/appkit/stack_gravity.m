/* A stack of views in gravity areas, as Stats's setup window builds it
 * (freemac 1.409): a holder with no size of its own above a 60-point
 * footer of two buttons. The holder takes the room the footer leaves, a
 * grid view in a row takes the row's width and places its content by its
 * own settings, and a 30-point button with a picture and a long title
 * shows its picture whole. */
#import <Cocoa/Cocoa.h>

static NSString *r(NSRect f) { return [NSString stringWithFormat:@"%g,%g %gx%g", f.origin.x, f.origin.y, f.size.width, f.size.height]; }

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSStackView *stack = [[NSStackView alloc] initWithFrame:NSMakeRect(0, 0, 700, 440)];
        [stack setOrientation:NSUserInterfaceLayoutOrientationVertical];
        [stack setSpacing:0];
        NSView *holder = [[NSView alloc] init];
        [stack addArrangedSubview:holder];
        NSStackView *footer = [[NSStackView alloc] init];
        NSButton *prev = [NSButton buttonWithTitle:@"Previous" target:nil action:nil];
        NSButton *next = [NSButton buttonWithTitle:@"Next" target:nil action:nil];
        [footer addArrangedSubview:prev];
        [footer addArrangedSubview:next];
        [NSLayoutConstraint activateConstraints:@[ [[footer heightAnchor] constraintEqualToConstant:60] ]];
        [stack addArrangedSubview:footer];
        [stack layoutSubtreeIfNeeded];
        printf("holder: %s\n", [r([holder frame]) UTF8String]);
        printf("footer: %s\n", [r([footer frame]) UTF8String]);

        /* a page in the holder: a row with a grid view in it */
        NSStackView *page = [[NSStackView alloc] initWithFrame:NSMakeRect(0, 0, 700, 380)];
        NSGridView *grid = [[NSGridView alloc] init];
        [grid setXPlacement:NSGridCellPlacementCenter];
        NSTextField *title = [NSTextField labelWithString:@"Welcome"];
        [grid addRowWithViews:@[ title ]];
        [page addArrangedSubview:grid];
        [holder addSubview:page];
        [page layoutSubtreeIfNeeded];
        printf("grid as wide as the row: %d\n", NSWidth([grid frame]) == 700);
        NSRect t = [title frame];
        printf("title in the middle: %d\n", fabs(NSMidX(t) - 350) <= 1);

        /* a 30-point picture button with a long title */
        NSImage *red = [NSImage imageWithSize:NSMakeSize(30, 30) flipped:NO drawingHandler:^BOOL(NSRect dst) {
            [[NSColor redColor] set];
            NSRectFill(dst);
            return YES;
        }];
        NSButton *b = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 30, 30)];
        [b setTitle:@"GitHub Sponsors"];
        [b setImage:red];
        [b setBordered:NO];
        [b setImageScaling:NSImageScaleProportionallyDown];
        NSBitmapImageRep *rep = [b bitmapImageRepForCachingDisplayInRect:[b bounds]];
        [b cacheDisplayInRect:[b bounds] toBitmapImageRep:rep];
        NSColor *left = [[rep colorAtX:2 y:15] colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
        NSColor *right = [[rep colorAtX:27 y:15] colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
        printf("picture at the left edge: %d\n", [left redComponent] > 0.9 && [left greenComponent] < 0.1);
        printf("picture at the right edge: %d\n", [right redComponent] > 0.9 && [right greenComponent] < 0.1);
    }
    return 0;
}
