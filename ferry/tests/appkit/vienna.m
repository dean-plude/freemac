/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Vienna, the RSS reader, needs from AppKit and Foundation (freemac
 * 1.366, Ferry 0.182.0), with no display: a view controller of a Swift
 * class finds the nib named for the class's own name; a button cell's image
 * that stays bright when it is disabled; a control's updateCell: and
 * selectCell:; a pop-up button whose subclass names its own cell class, and
 * one given a menu of items that has none selected yet; a view held at
 * "superview.top = -1 × view.top"; a bordered, read-only field and a stack
 * view that keep a long text from widening their pane; the symbols of the
 * article list (circlebadge, flag, paperclip); a visual format's single
 * predicate with a relation or a priority and no brackets; keyed archives
 * read back as typed arrays and dictionaries; a predicate's and a sort
 * descriptor's allowEvaluation; a scroll view's find bar; a font descriptor
 * for a text style. Ferry's own test, written from Apple's public
 * documentation. */
#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>

@interface TabButtonCell : NSButtonCell
@end
@implementation TabButtonCell
@end
@interface TabButton : NSButton
@end
@implementation TabButton
+ (Class)cellClass { return [TabButtonCell class]; }
@end

@interface RoundCell : NSPopUpButtonCell
@end
@implementation RoundCell
@end
@interface RoundPopUp : NSPopUpButton
@end
@implementation RoundPopUp
+ (Class)cellClass { return [RoundCell class]; }
@end

static void show(const char *what, NSRect f)
{
    printf("%s: %.0f,%.0f %.0fx%.0f\n", what, f.origin.x, f.origin.y, f.size.width, f.size.height);
}

/* how many of a symbol's pixels are drawn, at its centre and at a corner */
static void ink(NSString *name)
{
    NSImage *img = [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:30 pixelsHigh:30
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
        bytesPerRow:0 bitsPerPixel:0];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    [img drawInRect:NSMakeRect(0, 0, 30, 30) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
    [NSGraphicsContext restoreGraphicsState];
    int drawn = 0;
    for (int y = 0; y < 30; y++)
        for (int x = 0; x < 30; x++)
            if ([[rep colorAtX:x y:y] alphaComponent] > 0.5)
                drawn++;
    BOOL corner = [[rep colorAtX:1 y:1] alphaComponent] > 0.1 || [[rep colorAtX:3 y:3] alphaComponent] > 0.1;
    printf("symbol %s: %s, corner %s\n", [name UTF8String], drawn > 20 ? "drawn" : "empty",
           corner ? "inked" : "clear");
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        /* a Swift class's runtime name is mangled: its nib is named for the class */
        NSString *res = [[NSBundle mainBundle] resourcePath];
        for (NSString *n in @[@"ArticleViewer", @"Pinned"])
            [[NSData data] writeToFile:[res stringByAppendingFormat:@"/%@.nib", n] atomically:NO];
        Class swiftClass = objc_allocateClassPair([NSViewController class], "_TtC6Vienna13ArticleViewer", 0);
        objc_registerClassPair(swiftClass);
        printf("swift nib name: %s\n", [[[[swiftClass alloc] init] nibName] UTF8String]);
        Class nested = objc_allocateClassPair([NSViewController class], "_TtCC6Vienna5Outer6Pinned", 0);
        objc_registerClassPair(nested);
        printf("nested nib name: %s\n", [[[[nested alloc] init] nibName] UTF8String]);
        for (NSString *n in @[@"ArticleViewer", @"Pinned"])
            [[NSFileManager defaultManager] removeItemAtPath:[res stringByAppendingFormat:@"/%@.nib", n] error:NULL];

        NSButtonCell *bc = [[NSButtonCell alloc] initImageCell:nil];
        printf("dims when disabled: %d", [bc imageDimsWhenDisabled]);
        [bc setImageDimsWhenDisabled:NO];
        printf(" then %d\n", [bc imageDimsWhenDisabled]);

        TabButton *check = [[TabButton alloc] initWithFrame:NSMakeRect(0, 0, 80, 20)];
        [check updateCell:[check cell]];
        [check updateCellInside:[check cell]];
        [check selectCell:[check cell]];
        printf("selectCell: cell state %ld\n", (long)[[check cell] state]);

        RoundPopUp *round = [[RoundPopUp alloc] initWithFrame:NSMakeRect(0, 0, 120, 24) pullsDown:NO];
        printf("pop-up cell: %s\n", class_getName([[round cell] class]));
        NSPopUpButton *source = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 120, 24) pullsDown:NO];
        NSMenu *m = [[NSMenu alloc] initWithTitle:@""];
        [m addItemWithTitle:@"URL" action:NULL keyEquivalent:@""];
        [m addItemWithTitle:@"Local file" action:NULL keyEquivalent:@""];
        [source setMenu:m];
        printf("menu set: selected %s at %ld\n", [[[source selectedItem] title] UTF8String],
               (long)[source indexOfSelectedItem]);

        /* the views of an article tab */
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 600, 400)
                                                  styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
        NSView *content = [w contentView];
        NSView *container = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 600, 300)];
        NSView *web = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        [container setTranslatesAutoresizingMaskIntoConstraints:NO];
        [web setTranslatesAutoresizingMaskIntoConstraints:NO];
        [content addSubview:container];
        [container addSubview:web];
        [NSLayoutConstraint activateConstraints:@[
            [container.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
            [container.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
            [container.topAnchor constraintEqualToAnchor:content.topAnchor constant:100],
            [container.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
            [web.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
            [web.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
            [web.bottomAnchor constraintEqualToAnchor:container.bottomAnchor],
            [NSLayoutConstraint constraintWithItem:container attribute:NSLayoutAttributeTop
                                         relatedBy:NSLayoutRelationEqual toItem:web attribute:NSLayoutAttributeTop
                                        multiplier:-1 constant:0],
        ]];

        /* its address bar: a read-only, bordered field with a long link, in a stack */
        NSStackView *bar = [[NSStackView alloc] initWithFrame:NSMakeRect(0, 0, 600, 20)];
        [bar setTranslatesAutoresizingMaskIntoConstraints:NO];
        NSTextField *address = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 715, 20)];
        [address setTranslatesAutoresizingMaskIntoConstraints:NO];
        [address setContentHuggingPriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];
        [address setContentCompressionResistancePriority:700 forOrientation:NSLayoutConstraintOrientationHorizontal];
        [address setEditable:NO];
        NSButton *rss = [NSButton buttonWithTitle:@"RSS" target:nil action:NULL];
        [bar setViews:@[address, rss] inGravity:NSStackViewGravityLeading];
        [container addSubview:bar];
        [NSLayoutConstraint activateConstraints:@[
            [bar.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:5],
            [container.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:5],
            [bar.topAnchor constraintEqualToAnchor:container.topAnchor constant:5],
        ]];
        [content layoutSubtreeIfNeeded];
        show("container", [container frame]);
        show("web view in it", [web frame]);
        show("address bar", [bar frame]);
        [address setStringValue:@"file:///home/reader/.cache/vienna/article/"
                                @"cfecd030c03d06ba89515c86ab8a8ccf0123456789abcdef0123456789abcdef.html"];
        [content setNeedsLayout:YES];
        [content layoutSubtreeIfNeeded];
        printf("address width of its own: %g\n", [address intrinsicContentSize].width);
        show("container with a link", [container frame]);
        show("address bar with a link", [bar frame]);
        NSTextField *label = [NSTextField labelWithString:@"From: Garden Notes"];
        printf("label has a width: %s\n", [label intrinsicContentSize].width > 0 ? "yes" : "no");

        ink(@"circlebadge.fill");
        ink(@"circlebadge");
        ink(@"circlebadge.2.fill");
        ink(@"flag");
        ink(@"flag.fill");
        ink(@"paperclip");

        /* one predicate with no brackets, with a relation or a priority */
        NSView *a = [[NSView alloc] init], *b = [[NSView alloc] init], *holder = [[NSView alloc] init];
        [holder addSubview:a];
        [holder addSubview:b];
        NSDictionary *views = @{@"a" : a, @"b" : b};
        for (NSString *f in @[@"H:|-3@750-[a]-(>=0)-[b]|", @"H:|->=0-[a]-8-[b]-<=20-|", @"V:|[a]", @"H:|-8@500-[a]"]) {
            NSArray *cs = [NSLayoutConstraint constraintsWithVisualFormat:f options:0 metrics:nil views:views];
            printf("%s:", [f UTF8String]);
            for (NSLayoutConstraint *c in cs)
                printf(" %s%g@%g", [c relation] == NSLayoutRelationEqual ? "=" : [c relation] < 0 ? "<=" : ">=",
                       [c constant], [c priority]);
            printf("\n");
        }
        @try {
            NSArray *cs = [NSLayoutConstraint constraintsWithVisualFormat:@"V:|[a]|"
                                                                  options:NSLayoutFormatAlignAllCenterY metrics:nil views:views];
            printf("one view, centre-Y: %lu constraints\n", (unsigned long)[cs count]);
        } @catch (NSException *e) {
            printf("one view, centre-Y: %s\n", [[e reason] UTF8String]);
        }

        NSError *err = nil;
        NSData *arr = [NSKeyedArchiver archivedDataWithRootObject:@[@"one", @"two"] requiringSecureCoding:YES error:&err];
        NSArray *back = [NSKeyedUnarchiver unarchivedArrayOfObjectsOfClass:[NSString class] fromData:arr error:&err];
        printf("array: %s\n", [[back componentsJoinedByString:@","] UTF8String]);
        NSData *dict = [NSKeyedArchiver archivedDataWithRootObject:@{@"width" : @120} requiringSecureCoding:YES error:&err];
        NSDictionary *d = [NSKeyedUnarchiver unarchivedDictionaryWithKeysOfClass:[NSString class]
                                                                  objectsOfClass:[NSNumber class] fromData:dict error:&err];
        printf("dictionary: width %d\n", [d[@"width"] intValue]);

        NSPredicate *p = [NSPredicate predicateWithFormat:@"length > 3"];
        [p allowEvaluation];
        NSSortDescriptor *sd = [NSSortDescriptor sortDescriptorWithKey:@"length" ascending:YES];
        [sd allowEvaluation];
        printf("predicate after allowEvaluation: %d\n", [p evaluateWithObject:@"mulch"]);

        NSScrollView *sv = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)];
        NSView *findBar = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 28)];
        [sv setFindBarView:findBar];
        [sv setFindBarVisible:YES];
        printf("find bar: %s, visible %d\n", [sv findBarView] == findBar ? "kept" : "lost", [sv isFindBarVisible]);

        NSFontDescriptor *fd = [NSFontDescriptor preferredFontDescriptorForTextStyle:NSFontTextStyleBody options:@{}];
        printf("body text style: %s\n", [fd pointSize] > 0 ? "has a size" : "none");
    }
    return 0;
}
