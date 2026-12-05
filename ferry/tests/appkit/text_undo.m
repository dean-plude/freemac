/* SPDX-License-Identifier: GPL-3.0-or-later
 * Undo in a text view (freemac 1.348, Ferry 0.166.0), with no display.
 * A text view that allows undo gives its changes to its window's undo
 * manager, which is the document's: a run of typing, and deleting back
 * over it, is one Typing step; moving the insertion point starts a new
 * one; Cut is its own step; redo puts a change back; text set by the
 * program isn't undoable; a text view that doesn't allow undo gives
 * nothing; a delegate can name another undo manager. The document counts
 * each step as an edit, and undoing them all leaves it unedited (MacDown
 * lost what was typed when it quit, as its document never knew it was
 * edited). Ferry's own test, written from Apple's public documentation. */
#import <Cocoa/Cocoa.h>

static void turn(void)
{
    /* the run loop turns, closing the undo group of the event */
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
}
static void type(NSTextView *tv, NSString *s)
{
    for (NSUInteger i = 0; i < s.length; i++) {
        [tv insertText:[s substringWithRange:NSMakeRange(i, 1)]];
        turn();
    }
}

@interface Note : NSDocument
@end
@implementation Note
+ (BOOL)autosavesInPlace { return YES; }
- (NSData *)dataOfType:(NSString *)type error:(NSError **)e { return [NSData data]; }
@end

@interface Other : NSObject <NSTextViewDelegate>
@property(strong) NSUndoManager *undo;
@end
@implementation Other
- (NSUndoManager *)undoManagerForTextView:(NSTextView *)tv { return self.undo; }
@end

static void show(const char *what, NSTextView *tv, NSDocument *doc)
{
    NSUndoManager *u = [[tv window] undoManager];
    NSRange r = [tv selectedRange];
    printf("%-28s \"%s\" selection %lu,%lu  undo %d \"%s\"  redo %d  edited %d\n", what, tv.string.UTF8String,
           (unsigned long)r.location, (unsigned long)r.length, u.canUndo, u.undoActionName.UTF8String, u.canRedo,
           doc.isDocumentEdited);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        Note *doc = [[Note alloc] init];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:YES];
        NSWindowController *wc = [[NSWindowController alloc] initWithWindow:w];
        [doc addWindowController:wc];
        NSTextView *tv = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
        tv.allowsUndo = YES;
        w.contentView = tv;
        printf("the window's undo manager is the document's: %d\n", w.undoManager == doc.undoManager);

        tv.string = @"set by the program";
        turn();
        show("text set by the program:", tv, doc);
        tv.string = @"";

        type(tv, @"Hello");
        show("typed Hello:", tv, doc);
        [tv deleteBackward:nil];
        turn();
        [tv deleteBackward:nil];
        turn();
        show("two deleted back:", tv, doc);
        [doc.undoManager undo];
        show("undo:", tv, doc);
        [doc.undoManager redo];
        show("redo:", tv, doc);

        [tv setSelectedRange:NSMakeRange(0, 0)];
        type(tv, @"Oh ");
        show("typed at the start:", tv, doc);
        [tv setSelectedRange:NSMakeRange(tv.string.length, 0)];
        [tv deleteBackward:nil];
        turn();
        show("deleted at the end:", tv, doc);
        [doc.undoManager undo];
        show("undo:", tv, doc);
        [doc.undoManager undo];
        show("undo:", tv, doc);

        [tv setSelectedRange:NSMakeRange(0, 3)];
        [tv cut:nil];
        turn();
        show("cut:", tv, doc);
        [doc.undoManager undo];
        show("undo:", tv, doc);
        [doc.undoManager undo];
        show("undo all:", tv, doc);
        printf("nothing left to undo: %d\n", !doc.undoManager.canUndo);

        /* a text view that doesn't allow undo */
        tv.allowsUndo = NO;
        [tv setSelectedRange:NSMakeRange(0, 0)];
        type(tv, @"no");
        show("undo not allowed:", tv, doc);
        tv.string = @"";
        tv.allowsUndo = YES;

        /* a delegate's undo manager */
        Other *other = [[Other alloc] init];
        other.undo = [[NSUndoManager alloc] init];
        tv.delegate = other;
        type(tv, @"ab");
        printf("the delegate's undo manager: can undo %d \"%s\"; the document's: can undo %d\n",
               other.undo.canUndo, other.undo.undoActionName.UTF8String, doc.undoManager.canUndo);
        [other.undo undo];
        printf("undone there: \"%s\"\n", tv.string.UTF8String);
    }
    return 0;
}
