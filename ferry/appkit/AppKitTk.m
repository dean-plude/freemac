/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * AppKit calls that Tk's Aqua port makes, as Thonny and other Python
 * programs built on Tkinter do, and Ferry had no answer for
 * (freemac 1.NEXT). Written from Apple's public documentation; no Apple
 * code was read. */
#import "AInternal.h"
#import <objc/runtime.h>

static char kMinFullScreen, kMaxFullScreen, kSelectedAttributes;

@implementation NSWindow (FerryTk)
/* a Ferry window resizes in one step, so never in a live resize (Tk asks) */
- (BOOL)inLiveResize { return NO; }
/* The sizes a window may take in full screen. Ferry's full screen fills the
 * screen, so they are only remembered for the program to read back. */
- (NSSize)minFullScreenContentSize
{
    NSValue *v = objc_getAssociatedObject(self, &kMinFullScreen);
    return v ? [v sizeValue] : NSZeroSize;
}
- (void)setMinFullScreenContentSize:(NSSize)size
{
    objc_setAssociatedObject(self, &kMinFullScreen, [NSValue valueWithSize:size], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSSize)maxFullScreenContentSize
{
    NSValue *v = objc_getAssociatedObject(self, &kMaxFullScreen);
    return v ? [v sizeValue] : NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
}
- (void)setMaxFullScreenContentSize:(NSSize)size
{
    objc_setAssociatedObject(self, &kMaxFullScreen, [NSValue valueWithSize:size], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

/* The Window menu's tab actions. Ferry's windows don't gather into tabs, so
 * each window is already its own; there is nothing to merge, move or step
 * through. */
- (void)mergeAllWindows:(id)sender
{
}
- (void)moveTabToNewWindow:(id)sender
{
}
- (void)selectNextTab:(id)sender
{
}
- (void)selectPreviousTab:(id)sender
{
}
@end

@implementation NSFontManager (FerryTk)
/* Text attributes as the font panel's other controls would change them:
 * Ferry's font panel changes only the font, so they come back unchanged. */
- (NSDictionary *)convertAttributes:(NSDictionary *)attributes
{
    return attributes ?: @{};
}
/* the attributes of the selection, which the font panel would show */
- (void)setSelectedAttributes:(NSDictionary *)attributes isMultiple:(BOOL)multiple
{
    objc_setAssociatedObject(self, &kSelectedAttributes, attributes, OBJC_ASSOCIATION_COPY_NONATOMIC);
}
@end

/* Tk tells the application outright which window is key and main when it
 * destroys or hides one, through names a Mac's NSApplication answers to
 * though no header lists them; nil means none. */
@implementation NSApplication (FerryTk)
- (void)_setKeyWindow:(NSWindow *)window
{
    if (window)
        [window makeKeyWindow];
    else
        [[self keyWindow] resignKeyWindow];
}
- (void)_setMainWindow:(NSWindow *)window
{
    if (window)
        [window makeMainWindow];
    else
        [[self mainWindow] resignMainWindow];
}
/* how a modal window looks while it runs: Ferry draws it one way */
- (void)_setUseModalAppearance:(BOOL)flag
{
}
/* an event in a modal session goes where any other event goes */
- (void)_modalSession:(NSModalSession)session sendEvent:(NSEvent *)event
{
    [self sendEvent:event];
}
@end
