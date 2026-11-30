/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * What CotEditor, the text editor, calls besides the rest of AppKit
 * (freemac 1.288), with the names and types Apple's documentation gives
 * them. */
#ifndef FERRY_APPKIT_COTEDITOR_H
#define FERRY_APPKIT_COTEDITOR_H

@interface NSTextView (FerryCotEditor)
- (BOOL)shouldChangeTextInRanges:(NSArray<NSValue *> *)affectedRanges
              replacementStrings:(NSArray<NSString *> *)replacementStrings;
@property (readonly) NSRange rangeForUserTextChange;
@property (readonly, copy) NSArray<NSValue *> *rangesForUserTextChange;
@property (readonly) NSRange rangeForUserCharacterAttributeChange;
@property (readonly, copy) NSArray<NSValue *> *rangesForUserCharacterAttributeChange;
@property (readonly) NSRange rangeForUserParagraphAttributeChange;
@property (readonly, copy) NSArray<NSValue *> *rangesForUserParagraphAttributeChange;
- (void)breakUndoCoalescing;
@property (readonly, getter=isCoalescingUndo) BOOL coalescingUndo;
@end

/* a window's tab, and the windows tabbed together with it; Ferry's
 * windows don't gather into tabs, so each is a group of one */
@interface NSWindowTab : NSObject
@property (copy) NSString *title;
@property (copy) NSAttributedString *attributedTitle;
@property (copy) NSString *toolTip;
@property (strong) NSView *accessoryView;
@end
@interface NSWindowTabGroup : NSObject
@property (readonly, copy) NSString *identifier;
@property (readonly, copy) NSArray<NSWindow *> *windows;
@property (getter=isOverviewVisible) BOOL overviewVisible;
@property (readonly, getter=isTabBarVisible) BOOL tabBarVisible;
@property (assign) NSWindow *selectedWindow;
- (void)addWindow:(NSWindow *)window;
- (void)insertWindow:(NSWindow *)window atIndex:(NSInteger)index;
- (void)removeWindow:(NSWindow *)window;
@end
@interface NSWindow (FerryCotEditor)
@property (readonly, strong) NSWindowTab *tab;
@property (readonly, assign) NSWindowTabGroup *tabGroup;
@property (readonly, copy) NSArray<NSWindow *> *tabbedWindows;
- (void)toggleTabBar:(id)sender;
- (void)toggleTabOverview:(id)sender;
@end

@interface NSDocument (FerryCotEditor)
- (void)continueAsynchronousWorkOnMainThreadUsingBlock:(void (^)(void))block;
- (void)performActivityWithSynchronousWaiting:(BOOL)waitSynchronously
                                   usingBlock:(void (^)(void (^activityCompletionHandler)(void)))block;
- (void)continueActivityUsingBlock:(void (^)(void))block;
- (void)performSynchronousFileAccessUsingBlock:(void (^)(void))block;
- (void)performAsynchronousFileAccessUsingBlock:(void (^)(void (^fileAccessCompletionHandler)(void)))block;
@end

#endif
