/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's AppKit: a window's tab and the group of tabs it is in (freemac
 * 1.288, CotEditor), written from Apple's public documentation. Ferry's
 * windows don't gather into tabs, so every window is a group of one: its
 * tab keeps the title, tooltip and accessory an app gives it, and its group
 * holds just that window, with no tab bar showing. Built without ARC. */
#import "AInternal.h"
#import <objc/runtime.h>

@implementation NSWindowTab
@synthesize title = _title, attributedTitle = _attributedTitle, toolTip = _toolTip, accessoryView = _accessoryView;
- (void)dealloc
{
    [_title release];
    [_attributedTitle release];
    [_toolTip release];
    [_accessoryView release];
    [super dealloc];
}
@end

@implementation NSWindowTabGroup {
    NSWindow *_window; /* not retained: the window keeps its group */
    NSString *_identifier;
    BOOL _overview;
}
- (BOOL)isOverviewVisible { return _overview; }
- (void)setOverviewVisible:(BOOL)f { _overview = f; }
- (instancetype)_initWithWindow:(NSWindow *)w
{
    if ((self = [super init])) {
        _window = w;
        _identifier = [[w tabbingIdentifier] copy];
    }
    return self;
}
- (void)dealloc
{
    [_identifier release];
    [super dealloc];
}
- (NSString *)identifier { return _identifier; }
- (NSArray *)windows { return _window ? @[ _window ] : @[]; }
- (NSWindow *)selectedWindow { return _window; }
- (void)setSelectedWindow:(NSWindow *)w {}
- (BOOL)isTabBarVisible { return NO; }
- (void)addWindow:(NSWindow *)w {}
- (void)insertWindow:(NSWindow *)w atIndex:(NSInteger)i {}
- (void)removeWindow:(NSWindow *)w {}
@end

static char kTab, kTabGroup;

@implementation NSWindow (FerryTabs)
- (NSWindowTab *)tab
{
    NSWindowTab *t = objc_getAssociatedObject(self, &kTab);
    if (!t) {
        t = [[[NSWindowTab alloc] init] autorelease];
        objc_setAssociatedObject(self, &kTab, t, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return t;
}
- (NSWindowTabGroup *)tabGroup
{
    NSWindowTabGroup *g = objc_getAssociatedObject(self, &kTabGroup);
    if (!g) {
        g = [[[NSWindowTabGroup alloc] _initWithWindow:self] autorelease];
        objc_setAssociatedObject(self, &kTabGroup, g, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return g;
}
- (NSArray *)tabbedWindows { return nil; }
- (void)transferWindowSharingToWindow:(NSWindow *)w {}
- (BOOL)hasActiveWindowSharingSession { return NO; }
- (void)toggleTabBar:(id)sender {}
- (void)toggleTabOverview:(id)sender {}
@end
