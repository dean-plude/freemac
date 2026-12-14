/* SPDX-License-Identifier: GPL-3.0-or-later
 * A wrapping label that a Mac shows on one line stays on one line when
 * Ferry's wider font makes it a few points too long for its frame, as
 * Transmission's "Download to:" and "Group:" (freemac 1.402). A label far
 * too long, or one with room for two lines, wraps as before. */
#import <Cocoa/Cocoa.h>

static NSTextField *label(NSString *text, NSRect frame)
{
    NSTextField *f = [[[NSTextField alloc] initWithFrame:frame] autorelease];
    [f setStringValue:text];
    [f setEditable:NO];
    [f setSelectable:NO];
    [f setBezeled:NO];
    [f setBordered:NO];
    [f setDrawsBackground:NO];
    [f setFont:[NSFont systemFontOfSize:13]];
    [[f cell] setWraps:YES];
    [[f cell] setLineBreakMode:NSLineBreakByWordWrapping];
    return f;
}

/* the rows and columns that have ink, as drawn into a picture of the label */
static void ink(NSTextField *f, int *lastRow, int *lastCol)
{
    NSView *holder = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 80)] autorelease];
    [holder addSubview:f];
    NSBitmapImageRep *rep = [f bitmapImageRepForCachingDisplayInRect:[f bounds]];
    [f cacheDisplayInRect:[f bounds] toBitmapImageRep:rep];
    *lastRow = *lastCol = -1;
    for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
        for (NSInteger x = 0; x < [rep pixelsWide]; x++)
            if ([[rep colorAtX:x y:y] alphaComponent] > 0.3) {
                if (y > *lastRow) *lastRow = (int)y;
                if (x > *lastCol) *lastCol = (int)x;
            }
    [f removeFromSuperview];
}

static void show(const char *what, NSTextField *f)
{
    NSSize s = [f intrinsicContentSize];
    int row, col;
    ink(f, &row, &col);
    printf("%s: %.0fx%.0f, height %.0f; ink to row %s, inside its width %d\n", what, [f frame].size.width,
           [f frame].size.height, s.height, row < 0 ? "none" : row < 17 ? "of one line" : "of two lines",
           col >= 0 && col < (int)[f frame].size.width);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        CGFloat one = [@"Download to:" sizeWithAttributes:@{NSFontAttributeName : [NSFont systemFontOfSize:13]}].width;
        printf("a little too long for 80 points: %d\n", one > 80 && one <= 89);
        show("Download to: in its nib's frame", label(@"Download to:", NSMakeRect(0, 0, 84, 20)));
        show("Group: in its nib's frame", label(@"Group:", NSMakeRect(0, 0, 46, 16)));
        show("far too narrow", label(@"Download to:", NSMakeRect(0, 0, 60, 20)));
        show("room for two lines", label(@"Download to:", NSMakeRect(0, 0, 84, 40)));
        show("fits as it is", label(@"Size:", NSMakeRect(0, 0, 84, 20)));
        NSTextField *e = label(@"Download to:", NSMakeRect(0, 0, 84, 20));
        [e setEditable:YES];
        printf("editable: height %.0f\n", [e intrinsicContentSize].height);
    }
    return 0;
}
