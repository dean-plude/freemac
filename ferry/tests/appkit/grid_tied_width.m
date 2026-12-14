// A grid cell's view that has no size of its own takes the width its
// constraints give it: its own, or the width of the view it is tied to.
#import <Cocoa/Cocoa.h>

static NSTextField *field(void)
{
    NSTextField *f = [NSTextField textFieldWithString:@""];
    [f setFrame:NSMakeRect(0, 0, 96, 22)];
    return f;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSTextField *a = field(), *b = field(), *c = field();
        NSGridView *grid = [NSGridView gridViewWithViews:@[
            @[ [NSTextField labelWithString:@"Exclude:"], a ],
            @[ [NSTextField labelWithString:@"Include:"], b ],
            @[ [NSTextField labelWithString:@"Other:"], c ],
        ]];
        [[a widthAnchor] constraintEqualToConstant:300].active = YES;
        [[b widthAnchor] constraintEqualToAnchor:[a widthAnchor]].active = YES;
        NSView *box = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 600, 200)];
        [box addSubview:grid];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 600, 200) styleMask:NSWindowStyleMaskTitled
                                                     backing:NSBackingStoreBuffered defer:NO];
        [w setContentView:box];
        [grid setFrameSize:[grid fittingSize]];
        [box layoutSubtreeIfNeeded];
        printf("a field held at 300 is 300 wide: %d\n", (int)NSWidth([a frame]) == 300);
        printf("a field tied to it is as wide: %d\n", (int)NSWidth([b frame]) == 300);
        printf("the grid is wide enough for them: %d\n", NSWidth([grid frame]) >= 300);
        printf("a field held by nothing keeps its own width: %d\n", (int)NSWidth([c frame]) == 96);
    }
    return 0;
}
