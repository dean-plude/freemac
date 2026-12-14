/* A wrapping label in a stack of views one above the other, with no width
 * to wrap at, is as wide as its text up to the stack's width and wraps
 * there: GitUp's commit message wrapped after two words, at the width its
 * frame had when it loaded (freemac 1.404). */
#import <Cocoa/Cocoa.h>

static NSTextField *wrapping(NSString *s)
{
    NSTextField *f = [NSTextField wrappingLabelWithString:s];
    [f setFrame:NSMakeRect(0, 0, 61, 27)];
    return f;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 300)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:YES];
        NSTextField *top = [NSTextField labelWithString:@"58ff7f71af5f77a2113048271aac6a0dc466e9b7"];
        NSTextField *msg = wrapping(@"Note when to mulch");
        NSTextField *longer = wrapping(@"Leaves make good mulch for the beds over winter, and the beans "
                                       @"want theirs before the first frost comes in");
        NSStackView *stack = [NSStackView stackViewWithViews:@[ top, msg, longer ]];
        [stack setOrientation:NSUserInterfaceLayoutOrientationVertical];
        [stack setAlignment:NSLayoutAttributeLeading];
        [stack setFrame:NSMakeRect(14, 14, 245, 200)];
        [[w contentView] addSubview:stack];
        [stack layoutSubtreeIfNeeded];
        NSFont *f = [msg font];
        CGFloat line = ceil([f ascender] - [f descender]);
        printf("short message on one line: %d\n", NSHeight([msg frame]) <= line + 1);
        printf("short message as wide as its text: %d\n", NSWidth([msg frame]) > 61 && NSWidth([msg frame]) < 245);
        printf("long message no wider than the stack: %d\n", NSWidth([longer frame]) <= 245);
        printf("long message wraps onto more lines: %d\n", NSHeight([longer frame]) > 2 * line);
        printf("long message wider than its nib frame: %d\n", NSWidth([longer frame]) > 200);
    }
    return 0;
}
