// A button whose title has a line break is as wide as its widest line and
// as tall as its lines; a pop-up button keeps to its height in a window
// that is taller than its controls need, and the window fits them instead.
#import <Cocoa/Cocoa.h>

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSButton *one = [NSButton checkboxWithTitle:@"Skip one-byte matches between different bytes" target:nil action:NULL];
        NSButton *two = [NSButton checkboxWithTitle:@"Skip one-byte matches between\ndifferent bytes" target:nil action:NULL];
        NSSize a = [one intrinsicContentSize], b = [two intrinsicContentSize];
        printf("two lines are narrower than one: %d\n", b.width < a.width - 40);
        printf("two lines are taller than one: %d\n", b.height > a.height + 8);

        NSPopUpButton *pop = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 120, 25) pullsDown:NO];
        [pop addItemsWithTitles:@[ @"Do Nothing", @"Scroll" ]];
        printf("a pop-up keeps to its height: %d\n",
               [pop contentHuggingPriorityForOrientation:NSLayoutConstraintOrientationVertical] > NSLayoutPriorityWindowSizeStayPut);
        printf("but not to its width: %d\n",
               [pop contentHuggingPriorityForOrientation:NSLayoutConstraintOrientationHorizontal] == NSLayoutPriorityDefaultLow);
        [pop setContentHuggingPriority:200 forOrientation:NSLayoutConstraintOrientationVertical];
        printf("what it is told wins: %d\n", [pop contentHuggingPriorityForOrientation:NSLayoutConstraintOrientationVertical] == 200);

        NSPopUpButton *p2 = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 120, 25) pullsDown:NO];
        [p2 addItemsWithTitles:@[ @"Do Nothing" ]];
        [p2 setTranslatesAutoresizingMaskIntoConstraints:NO];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 300) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        NSView *box = [w contentView];
        [box addSubview:p2];
        [[p2 leadingAnchor] constraintEqualToAnchor:[box leadingAnchor] constant:20].active = YES;
        [[p2 topAnchor] constraintEqualToAnchor:[box topAnchor] constant:20].active = YES;
        [[box bottomAnchor] constraintEqualToAnchor:[p2 bottomAnchor] constant:20].active = YES;
        [box layoutSubtreeIfNeeded];
        printf("the pop-up isn't stretched: %d\n", NSHeight([p2 frame]) < 40);
        printf("the window fits it: %d\n", NSHeight([box frame]) < 100);
    }
    return 0;
}
