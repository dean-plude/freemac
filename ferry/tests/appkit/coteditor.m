/* SPDX-License-Identifier: GPL-3.0-or-later
 * What CotEditor's document window needs (freemac 1.288), with no display:
 * a text view made on a container that already has its layout manager and
 * storage edits that storage, and follows the container when it is given
 * another layout manager; a delegate's shouldChangeTextInRanges: is asked
 * before typing, and its no keeps the text; the user-change ranges; undo
 * coalescing broken as a save does; a window's tab and tab group; a
 * document's work continued on the main thread; and a window whose frame
 * came from its saved name keeping that frame when a toolbar is put on it
 * before it shows, its content giving the toolbar room. */
#import <Cocoa/Cocoa.h>

@interface Guard : NSObject <NSTextViewDelegate>
@property BOOL refuse;
@property int asked;
@end
@implementation Guard
- (BOOL)textView:(NSTextView *)tv shouldChangeTextInRanges:(NSArray *)ranges
    replacementStrings:(NSArray *)strings
{
    self.asked++;
    return !self.refuse;
}
@end

@interface Doc : NSDocument
@end
@implementation Doc
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        /* CotEditor's text view: storage, manager and container made first */
        NSTextStorage *storage = [[NSTextStorage alloc] initWithString:@"abc"];
        NSLayoutManager *lm = [[NSLayoutManager alloc] init];
        [storage addLayoutManager:lm];
        NSTextContainer *tc = [[NSTextContainer alloc] initWithSize:NSMakeSize(300, 1e7)];
        [lm addTextContainer:tc];
        NSTextView *tv = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200) textContainer:tc];
        printf("the view's storage is the container's: %s\n", [tv textStorage] == storage ? "yes" : "no");
        printf("its manager too: %s, text '%s'\n", [tv layoutManager] == lm ? "yes" : "no",
               [[tv string] UTF8String]);
        [tv setSelectedRange:NSMakeRange(3, 0)];
        [tv insertText:@"d" replacementRange:NSMakeRange(NSNotFound, 0)];
        printf("typed into: storage '%s'\n", [[storage string] UTF8String]);

        NSLayoutManager *lm2 = [[NSLayoutManager alloc] init];
        [tc replaceLayoutManager:lm2];
        printf("manager replaced: view follows %s, old manager has %lu containers, storage keeps %lu managers\n",
               [tv layoutManager] == lm2 ? "yes" : "no", (unsigned long)[[lm textContainers] count],
               (unsigned long)[[storage layoutManagers] count]);
        printf("still the same storage: %s, text '%s'\n", [tv textStorage] == storage ? "yes" : "no",
               [[tv string] UTF8String]);

        NSTextStorage *other = [[NSTextStorage alloc] initWithString:@"other"];
        [lm2 replaceTextStorage:other];
        printf("storage replaced: the view shows '%s'\n", [[tv string] UTF8String]);

        /* the delegate asked with the plural method */
        Guard *g = [[Guard alloc] init];
        [tv setDelegate:g];
        [tv setSelectedRange:NSMakeRange(5, 0)];
        [tv insertText:@"!" replacementRange:NSMakeRange(NSNotFound, 0)];
        g.refuse = YES;
        [tv insertText:@"?" replacementRange:NSMakeRange(NSNotFound, 0)];
        printf("asked %d times, text '%s'\n", g.asked, [[tv string] UTF8String]);
        BOOL ok = [tv shouldChangeTextInRanges:@[ [NSValue valueWithRange:NSMakeRange(0, 1)] ]
                            replacementStrings:@[ @"x" ]];
        printf("shouldChangeTextInRanges: %s\n", ok ? "yes" : "no");
        [tv setSelectedRange:NSMakeRange(1, 2)];
        NSRange r = [tv rangeForUserTextChange];
        printf("range for a user change: %lu+%lu, %lu ranges\n", (unsigned long)r.location, (unsigned long)r.length,
               (unsigned long)[[tv rangesForUserTextChange] count]);
        [tv setEditable:NO];
        printf("not editable: range %s, ranges %s\n",
               [tv rangeForUserTextChange].location == NSNotFound ? "none" : "some",
               [tv rangesForUserTextChange] ? "some" : "none");
        [tv breakUndoCoalescing];
        printf("undo coalescing broken; coalescing: %s\n", [tv isCoalescingUndo] ? "yes" : "no");

        /* a window's tab: a group of one */
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 300)
                                                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
        [[w tab] setTitle:@"Untitled"];
        [[w tab] setToolTip:@"a new document"];
        printf("tab '%s' (%s); group of %lu, selected is the window: %s, tab bar shown: %s\n",
               [[[w tab] title] UTF8String], [[[w tab] toolTip] UTF8String],
               (unsigned long)[[[w tabGroup] windows] count], [[w tabGroup] selectedWindow] == w ? "yes" : "no",
               [[w tabGroup] isTabBarVisible] ? "yes" : "no");
        printf("same tab each time: %s\n", [w tab] == [w tab] ? "yes" : "no");

        /* a document finishing its save on the main thread */
        Doc *d = [[Doc alloc] init];
        __block int ran = 0;
        [d continueAsynchronousWorkOnMainThreadUsingBlock:^{ ran++; }];
        [d performActivityWithSynchronousWaiting:YES usingBlock:^(void (^done)(void)) { ran++; done(); }];
        [d performSynchronousFileAccessUsingBlock:^{ ran++; }];
        printf("document blocks run: %d of 3\n", ran);

        /* a saved frame kept when a toolbar comes before the window shows */
        [[NSUserDefaults standardUserDefaults] setObject:@"100 100 500 400 0 0 1440 900 "
                                                  forKey:@"NSWindow Frame CotTest"];
        NSWindow *sw = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
        [sw setFrameUsingName:@"CotTest"];
        NSSize before = [sw frame].size;
        NSToolbar *bar = [[NSToolbar alloc] initWithIdentifier:@"cot"];
        [sw setToolbar:bar];
        NSSize after = [sw frame].size;
        NSSize content = [[sw contentView] frame].size;
        printf("saved frame %gx%g, with its toolbar %gx%g; content shorter than the frame: %s\n", before.width,
               before.height, after.width, after.height, content.height < after.height ? "yes" : "no");
    }
    return 0;
}
