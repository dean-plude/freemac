/* SPDX-License-Identifier: GPL-3.0-or-later
 * A text field with room for more than one line shows its text from the
 * top, as it is typed in and when it isn't, whether it wraps or keeps to
 * one line (freemac 1.407). NetNewsWire's New Feed sheet has a tall
 * address field in one-line mode; Ferry put the address in the field's
 * middle while it was typed and at its top after. A field one line tall
 * keeps its line in its middle. */
#import <Cocoa/Cocoa.h>

/* the first and last rows, from the top, that have dark text in them */
static void ink_rows(NSView *v, int *first, int *last)
{
    NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
    [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
    *first = *last = -1;
    for (int y = 0; y < rep.pixelsHigh; y++)
        for (int x = 8; x < rep.pixelsWide - 8; x++) {
            NSColor *c = [[rep colorAtX:x y:y] colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]];
            if (c.alphaComponent > 0.5 && c.redComponent < 0.35 && c.greenComponent < 0.35 && c.blueComponent < 0.35) {
                if (*first < 0)
                    *first = y;
                *last = y;
                break;
            }
        }
}

static void report(NSString *what, NSTextField *f)
{
    int first, last;
    ink_rows(f, &first, &last);
    CGFloat h = f.bounds.size.height;
    if (first < 0) {
        printf("%s: no text drawn\n", [what UTF8String]);
        return;
    }
    CGFloat middle = (first + last) / 2.0;
    const char *where = first < h / 3 && middle < h / 3 ? "at the top"
                        : fabs(middle - h / 2) <= 3 ? "in the middle" : "elsewhere";
    printf("%s: text %s\n", [what UTF8String], where);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 540, 200)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
        NSView *content = w.contentView;
        NSTextField *tall = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 100, 240, 70)];
        tall.bezeled = YES;
        tall.editable = YES;
        tall.cell.wraps = YES;
        tall.cell.scrollable = NO;
        tall.maximumNumberOfLines = 0;
        tall.stringValue = @"http://127.0.0.1/feed.xml";
        [content addSubview:tall];
        NSTextField *one = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 40, 240, 22)];
        one.bezeled = YES;
        one.editable = YES;
        one.stringValue = @"Wide field";
        [content addSubview:one];
        /* NetNewsWire's address box: tall, wrapping, in one-line mode */
        NSTextField *tallOneLine = [[NSTextField alloc] initWithFrame:NSMakeRect(270, 100, 240, 73)];
        tallOneLine.bezeled = YES;
        tallOneLine.editable = YES;
        tallOneLine.cell.wraps = YES;
        tallOneLine.usesSingleLineMode = YES;
        tallOneLine.stringValue = @"http://127.0.0.1/feed.xml";
        [content addSubview:tallOneLine];
        NSTextField *wrapsOneLine = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 10, 240, 22)];
        wrapsOneLine.bezeled = YES;
        wrapsOneLine.editable = YES;
        wrapsOneLine.cell.wraps = YES;
        wrapsOneLine.maximumNumberOfLines = 0;
        wrapsOneLine.stringValue = @"Wraps, one line tall";
        [content addSubview:wrapsOneLine];
        [w orderFront:nil];

        report(@"tall wrapping field", tall);
        [w makeFirstResponder:tall];
        report(@"tall wrapping field, typing in it", tall);
        [w makeFirstResponder:one];
        report(@"tall wrapping field, after", tall);
        report(@"one-line field, typing in it", one);
        [w makeFirstResponder:nil];
        report(@"one-line field", one);
        [w makeFirstResponder:wrapsOneLine];
        report(@"wrapping field one line tall, typing in it", wrapsOneLine);
        report(@"tall one-line-mode field", tallOneLine);
        [w makeFirstResponder:tallOneLine];
        report(@"tall one-line-mode field, typing in it", tallOneLine);
    }
    return 0;
}
