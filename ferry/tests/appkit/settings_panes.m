/* SPDX-License-Identifier: GPL-3.0-or-later
 * A settings window's panes, laid out by Auto Layout as MacDown's are
 * (freemac 1.348, Ferry 0.166.0), with no display:
 *  - a checkbox is lined up by the 14 points in the middle of its 18-point
 *    frame (12 for a small one), so checkboxes 6 apart by their
 *    constraints are 20 apart by their frames, as a nib draws them;
 *  - a pop-up's intrinsic size is its frame, and its bezel, 20 of a
 *    regular one's 25 points, is what is lined up;
 *  - a label held both by its middle and by its baseline keeps its height
 *    (MacDown's Editor settings grew without end);
 *  - a titled box from a nib whose constraints to its content view measure
 *    from the top of the box has that view reach up over the title; one
 *    whose constraints measure from under the title keeps it there;
 *  - setting a window's content view tells the view controllers of the
 *    views going and coming that they disappear and appear (the panes
 *    fill their lists in viewWillAppear). */
#import <Cocoa/Cocoa.h>

@interface Flipped : NSView
@end
@implementation Flipped
- (BOOL)isFlipped { return YES; }
@end

/* a nib's box and its content view, archived the way a compiled nib has them */
@interface Check : NSView
@end
@implementation Check
- (NSEdgeInsets)alignmentRectInsets { return NSEdgeInsetsMake(2, 0, 2, 0); }
- (NSSize)intrinsicContentSize { return NSMakeSize(100, 18); }
- (void)encodeWithCoder:(NSCoder *)c
{
    [super encodeWithCoder:c];
    [c encodeBool:YES forKey:@"NSDoNotTranslateAutoresizingMask"];
}
@end

@interface Content : NSView
@property(strong) NSArray *nibConstraints;
@end
@implementation Content
- (void)encodeWithCoder:(NSCoder *)c
{
    [super encodeWithCoder:c];
    [c encodeObject:self.nibConstraints forKey:@"NSViewConstraints"];
}
@end

@interface Box : NSView
@property(strong) Content *content;
@end
@implementation Box
- (void)encodeWithCoder:(NSCoder *)c
{
    [super encodeWithCoder:c];
    [c encodeObject:self.content forKey:@"NSContentView"];
    [c encodeObject:[[NSCell alloc] initTextCell:@"Behavior"] forKey:@"NSTitleCell"];
    [c encodeBool:YES forKey:@"NSDoNotTranslateAutoresizingMask"];
}
@end

static void box_from_nib(const char *what, CGFloat constant)
{
    /* a 54-point box, its content view 36 tall under a 15-point title, its
     * checkbox 8 below the content view's top (10 to its middle 14) */
    Box *box = [[Box alloc] initWithFrame:NSMakeRect(0, 0, 181, 54)];
    Content *content = [[Content alloc] initWithFrame:NSMakeRect(3, 3, 175, 36)];
    content.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    Check *check = [[Check alloc] initWithFrame:NSMakeRect(16, 10, 100, 18)];
    check.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:check];
    [box addSubview:content];
    box.content = content;
    content.nibConstraints = @[
        [NSLayoutConstraint constraintWithItem:check attribute:NSLayoutAttributeTop relatedBy:NSLayoutRelationEqual
                                        toItem:content attribute:NSLayoutAttributeTop multiplier:1 constant:constant],
        [NSLayoutConstraint constraintWithItem:check attribute:NSLayoutAttributeLeading relatedBy:NSLayoutRelationEqual
                                        toItem:content attribute:NSLayoutAttributeLeading multiplier:1 constant:16],
    ];
    NSKeyedArchiver *a = [[NSKeyedArchiver alloc] initRequiringSecureCoding:NO];
    [a setClassName:@"NSBox" forClass:[Box class]];
    [a setClassName:@"NSView" forClass:[Content class]];
    [a encodeObject:box forKey:NSKeyedArchiveRootObjectKey];
    [a finishEncoding];
    NSKeyedUnarchiver *u = [[NSKeyedUnarchiver alloc] initForReadingFromData:a.encodedData error:NULL];
    u.requiresSecureCoding = NO;
    NSBox *got = [u decodeObjectForKey:NSKeyedArchiveRootObjectKey];
    Flipped *pane = [[Flipped alloc] initWithFrame:NSMakeRect(0, 0, 221, 94)];
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 221, 94) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:YES];
    w.contentView = pane;
    [pane addSubview:got];
    [NSLayoutConstraint activateConstraints:@[
        [got.topAnchor constraintEqualToAnchor:pane.topAnchor constant:20],
        [got.leadingAnchor constraintEqualToAnchor:pane.leadingAnchor constant:20],
        [got.widthAnchor constraintEqualToConstant:181], [got.heightAnchor constraintEqualToConstant:54],
    ]];
    [w layoutIfNeeded];
    NSView *inside = [got contentView];
    NSView *mark = [[inside subviews] firstObject];
    NSRect c = [inside frame], m = [pane convertRect:[mark frame] fromView:inside];
    printf("%s: %s box, content view %.0f,%.0f %.0fx%.0f, checkbox %.0f below the box's top\n", what,
           [got isKindOfClass:[NSBox class]] ? "a" : "no", c.origin.x, c.origin.y, c.size.width, c.size.height,
           NSMinY(m) - 20);
}

/* a clip view as a compiled nib keeps it: whether it draws its background
 * only in its flags */
@interface Clip : NSView
@property int flags;
@end
@implementation Clip
- (void)encodeWithCoder:(NSCoder *)c
{
    [super encodeWithCoder:c];
    [c encodeInt:self.flags forKey:@"NScvFlags"];
}
@end
static NSClipView *clip_from_nib(int flags)
{
    Clip *clip = [[Clip alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    clip.flags = flags;
    NSKeyedArchiver *a = [[NSKeyedArchiver alloc] initRequiringSecureCoding:NO];
    [a setClassName:@"NSClipView" forClass:[Clip class]];
    [a encodeObject:clip forKey:NSKeyedArchiveRootObjectKey];
    [a finishEncoding];
    NSKeyedUnarchiver *u = [[NSKeyedUnarchiver alloc] initForReadingFromData:a.encodedData error:NULL];
    u.requiresSecureCoding = NO;
    return [u decodeObjectForKey:NSKeyedArchiveRootObjectKey];
}

@interface Pane : NSViewController
@end
@implementation Pane
- (void)loadView { self.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)]; }
- (void)viewWillAppear { printf("  %s will appear\n", self.title.UTF8String); }
- (void)viewDidAppear { printf("  %s did appear\n", self.title.UTF8String); }
- (void)viewWillDisappear { printf("  %s will disappear\n", self.title.UTF8String); }
- (void)viewDidDisappear { printf("  %s did disappear\n", self.title.UTF8String); }
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        Flipped *pane = [[Flipped alloc] initWithFrame:NSMakeRect(0, 0, 300, 300)];

        /* three checkboxes 6 apart, a small one, a pop-up under them */
        NSButton *one = [NSButton checkboxWithTitle:@"Table" target:nil action:nil];
        NSButton *two = [NSButton checkboxWithTitle:@"Fenced code block" target:nil action:nil];
        NSButton *three = [NSButton checkboxWithTitle:@"Footnote" target:nil action:nil];
        NSButton *small = [NSButton checkboxWithTitle:@"Show line numbers" target:nil action:nil];
        small.controlSize = NSControlSizeSmall;
        NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        [popup addItemsWithTitles:@[ @"None", @"Line numbers" ]];
        NSTextField *label = [NSTextField labelWithString:@"Accessory:"];
        for (NSView *v in @[ one, two, three, small, popup, label ]) {
            v.translatesAutoresizingMaskIntoConstraints = NO;
            [pane addSubview:v];
        }
        [NSLayoutConstraint activateConstraints:@[
            [one.topAnchor constraintEqualToAnchor:pane.topAnchor constant:25],
            [two.topAnchor constraintEqualToAnchor:one.bottomAnchor constant:6],
            [three.topAnchor constraintEqualToAnchor:two.bottomAnchor constant:6],
            [small.topAnchor constraintEqualToAnchor:three.bottomAnchor constant:11],
            [popup.topAnchor constraintEqualToAnchor:small.bottomAnchor constant:8],
            [label.centerYAnchor constraintEqualToAnchor:popup.centerYAnchor],
            [label.leadingAnchor constraintEqualToAnchor:pane.leadingAnchor constant:20],
            [popup.leadingAnchor constraintEqualToAnchor:label.trailingAnchor constant:8],
        ]];
        for (NSView *v in @[ one, two, three, small ])
            [v.leadingAnchor constraintEqualToAnchor:pane.leadingAnchor constant:20].active = YES;
        [pane layoutSubtreeIfNeeded];
        NSEdgeInsets e = [one alignmentRectInsets], s = [small alignmentRectInsets], p = [popup alignmentRectInsets];
        printf("checkbox insets: top %.0f bottom %.0f; small: top %.0f bottom %.0f; pop-up: %.0f %.0f %.0f %.0f\n",
               e.top, e.bottom, s.top, s.bottom, p.top, p.left, p.bottom, p.right);
        for (NSView *v in @[ one, two, three, small, popup ]) {
            NSRect f = v.frame;
            printf("%s: frame y %.0f height %.0f\n", [[(id)v title] UTF8String], f.origin.y, f.size.height);
        }
        printf("checkbox frames 20 apart: %d\n", NSMinY(two.frame) - NSMinY(one.frame) == 20 &&
                                                     NSMinY(three.frame) - NSMinY(two.frame) == 20);
        /* the bezel: 2 in from the top of the frame, 3 from the bottom */
        printf("label's middle on the bezel's: %d\n",
               fabs(NSMidY(label.frame) - (NSMinY(popup.frame) + 2 + (NSHeight(popup.frame) - 5) / 2)) < 0.5);

        /* a label held by its middle to a pop-up and by its baseline to a
         * checkbox beside it: laid out again and again, it stays as tall */
        Flipped *row = [[Flipped alloc] initWithFrame:NSMakeRect(0, 0, 300, 60)];
        NSTextField *name = [NSTextField labelWithString:@"Base font:"];
        NSButton *mark = [NSButton checkboxWithTitle:@"Limit" target:nil action:nil];
        NSPopUpButton *menu = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        [menu addItemWithTitle:@"Menlo"];
        for (NSView *v in @[ name, mark, menu ]) {
            v.translatesAutoresizingMaskIntoConstraints = NO;
            [row addSubview:v];
        }
        [NSLayoutConstraint activateConstraints:@[
            [menu.topAnchor constraintEqualToAnchor:row.topAnchor constant:18],
            [menu.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:100],
            [name.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:20],
            [mark.leadingAnchor constraintEqualToAnchor:menu.trailingAnchor constant:8],
            [name.centerYAnchor constraintEqualToAnchor:menu.centerYAnchor],
            [mark.firstBaselineAnchor constraintEqualToAnchor:name.firstBaselineAnchor],
        ]];
        CGFloat first = 0;
        for (int k = 0; k < 5; k++) {
            row.needsLayout = YES;
            [row layoutSubtreeIfNeeded];
            if (k == 0)
                first = name.frame.size.height;
        }
        printf("label held by middle and baseline: height %.0f, the same after five layouts: %d\n", first,
               name.frame.size.height == first);

        box_from_nib("constraints from the box's top (25)", 25);
        box_from_nib("constraints from under the title (10)", 10);

        /* MacDown's editor: a clip view that doesn't draw its background,
         * over a dark layer */
        NSClipView *bare = clip_from_nib(2), *filled = clip_from_nib(6);
        printf("clip view from a nib, flags 2: a clip view %d, draws its background %d; flags 6: %d\n",
               [bare isKindOfClass:[NSClipView class]], bare.drawsBackground, filled.drawsBackground);

        /* a settings window that swaps its panes */
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 200, 100)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:YES];
        Pane *general = [[Pane alloc] init], *editor = [[Pane alloc] init];
        general.title = @"General";
        editor.title = @"Editor";
        printf("General's view, before the window shows:\n");
        w.contentView = general.view;
        printf("the window shows:\n");
        [w orderFront:nil];
        printf("Editor's view in its place:\n");
        w.contentView = editor.view;
        printf("the same view again:\n");
        w.contentView = editor.view;
        printf("the window goes:\n");
        [w orderOut:nil];
    }
    return 0;
}
