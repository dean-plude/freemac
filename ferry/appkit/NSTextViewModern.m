/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's AppKit: the newer parts of a text view an editor sets up
 * (freemac 1.288, CotEditor), written from Apple's public documentation.
 * Writing Tools, inline predictions and math completion are kept as set,
 * with none offered; the layout orientation is kept, the text always
 * running across; several selected ranges are taken as their first; marked
 * text from an input method goes straight in; completion lists the words
 * of the text that start like the word being typed. A text view here is
 * laid out by TextKit 1, so it has no TextKit 2 layout manager. Built
 * without ARC. */
#import "AInternal.h"
#import <objc/runtime.h>

static char kFlags;

@implementation NSTextView (FerryModern)

- (NSMutableDictionary *)_ferryModernFlags
{
    NSMutableDictionary *d = objc_getAssociatedObject(self, &kFlags);
    if (!d) {
        d = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(self, &kFlags, d, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return d;
}
- (NSInteger)_ferryFlag:(NSString *)k { return [[self _ferryModernFlags][k] integerValue]; }
- (void)_ferrySetFlag:(NSString *)k to:(NSInteger)v { [self _ferryModernFlags][k] = @(v); }

/* ---- Writing Tools, predictions (macOS 14, 15): kept, none offered */
- (NSUInteger)allowedWritingToolsResultOptions { return (NSUInteger)[self _ferryFlag:@"wtResults"]; }
- (void)setAllowedWritingToolsResultOptions:(NSUInteger)o { [self _ferrySetFlag:@"wtResults" to:(NSInteger)o]; }
- (NSInteger)writingToolsBehavior { return [self _ferryFlag:@"wtBehavior"]; }
- (void)setWritingToolsBehavior:(NSInteger)b { [self _ferrySetFlag:@"wtBehavior" to:b]; }
- (BOOL)isWritingToolsActive { return NO; }
- (NSInteger)inlinePredictionType { return [self _ferryFlag:@"inline"]; }
- (void)setInlinePredictionType:(NSInteger)t { [self _ferrySetFlag:@"inline" to:t]; }
- (NSInteger)mathExpressionCompletionType { return [self _ferryFlag:@"math"]; }
- (void)setMathExpressionCompletionType:(NSInteger)t { [self _ferrySetFlag:@"math" to:t]; }
- (BOOL)supportsAdaptiveImageGlyph { return NO; }
- (void)setSupportsAdaptiveImageGlyph:(BOOL)f {}
- (BOOL)isAutomaticTextCompletionEnabled { return [self _ferryFlag:@"autoComplete"] != 0; }
- (void)setAutomaticTextCompletionEnabled:(BOOL)f { [self _ferrySetFlag:@"autoComplete" to:f]; }

/* ---- layout orientation: kept, Ferry lays text out across */
- (NSInteger)layoutOrientation { return [self _ferryFlag:@"orientation"]; }
- (void)setLayoutOrientation:(NSInteger)o
{
    [self _ferrySetFlag:@"orientation" to:o];
    [self setNeedsDisplay:YES];
}
- (void)changeLayoutOrientation:(id)sender
{
    NSInteger tag = [sender respondsToSelector:@selector(tag)] ? [sender tag] : 0;
    [self setLayoutOrientation:tag];
}

/* TextKit 2: a text view laid out by TextKit 1 has none */
- (id)textLayoutManager { return nil; }
- (id)textContentStorage { return nil; }

/* ---- several ranges at once: the first is the selection */
- (void)setSelectedRanges:(NSArray *)ranges affinity:(NSInteger)affinity stillSelecting:(BOOL)still
{
    if (![ranges count])
        return;
    [self setSelectedRange:[[ranges firstObject] rangeValue] affinity:affinity stillSelecting:still];
}
- (void)setNeedsDisplayInRect:(NSRect)rect avoidAdditionalLayout:(BOOL)flag { [self setNeedsDisplayInRect:rect]; }

/* ---- marked text: an input method's text goes in as it is */
- (void)setMarkedText:(id)string selectedRange:(NSRange)selected replacementRange:(NSRange)replacement
{
    [self insertText:string replacementRange:replacement];
}
- (NSArray *)validAttributesForMarkedText
{
    return @[ NSFontAttributeName, NSUnderlineStyleAttributeName, NSForegroundColorAttributeName,
              NSBackgroundColorAttributeName ];
}

/* ---- completion: the words of the text that start like this one */
- (NSRange)rangeForUserCompletion
{
    NSRange sel = [self selectedRange];
    NSString *s = [self string];
    if (sel.location == NSNotFound || sel.location > [s length])
        return NSMakeRange(NSNotFound, 0);
    NSCharacterSet *word = [NSCharacterSet alphanumericCharacterSet];
    NSUInteger start = sel.location;
    while (start > 0 && ([word characterIsMember:[s characterAtIndex:start - 1]] ||
                         [s characterAtIndex:start - 1] == '_'))
        start--;
    if (start == sel.location)
        return NSMakeRange(NSNotFound, 0);
    return NSMakeRange(start, sel.location - start);
}
- (NSArray *)completionsForPartialWordRange:(NSRange)range indexOfSelectedItem:(NSInteger *)index
{
    NSString *s = [self string];
    if (NSMaxRange(range) > [s length] || !range.length)
        return @[];
    NSString *part = [s substringWithRange:range];
    NSMutableOrderedSet *found = [NSMutableOrderedSet orderedSet];
    [s enumerateSubstringsInRange:NSMakeRange(0, [s length])
                          options:NSStringEnumerationByWords
                       usingBlock:^(NSString *w, NSRange r, NSRange e, BOOL *stop) {
        if ([w length] > [part length] && [w hasPrefix:part])
            [found addObject:w];
    }];
    if (index)
        *index = 0;
    return [found array];
}
- (void)insertCompletion:(NSString *)word forPartialWordRange:(NSRange)range
                movement:(NSInteger)movement isFinal:(BOOL)final
{
    if (!word || NSMaxRange(range) > [[self string] length])
        return;
    [self insertText:word replacementRange:range];
    if (!final)
        [self setSelectedRange:NSMakeRange(range.location + range.length,
                                           [word length] > range.length ? [word length] - range.length : 0)];
}
- (void)complete:(id)sender
{
    NSRange r = [self rangeForUserCompletion];
    if (r.location == NSNotFound)
        return;
    NSInteger i = 0;
    NSArray *words = [self completionsForPartialWordRange:r indexOfSelectedItem:&i];
    if ([words count])
        [self insertCompletion:words[(NSUInteger)MAX(i, 0) % [words count]] forPartialWordRange:r
                      movement:0 isFinal:YES];
}

/* ---- undo coalescing: typing isn't grouped into undo steps here, so
 * there is nothing to break (an editor calls this as it saves) */
- (void)breakUndoCoalescing {}
- (BOOL)isCoalescingUndo { return NO; }

/* ---- the find bar's incremental search: kept */
- (BOOL)isIncrementalSearchingEnabled { return [self _ferryFlag:@"incremental"] != 0; }
- (void)setIncrementalSearchingEnabled:(BOOL)f { [self _ferrySetFlag:@"incremental" to:f]; }
@end
