/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Firefox's official Mac build calls in AppKit besides (freemac
 * 1.273). Written from Apple's public documentation and from Firefox's own
 * open-source code (widget/cocoa), which shows how it uses each call; no
 * Apple code was read. Built without ARC. */
#import "AInternal.h"

/* ---- context menu plug-ins ---------------------------------------------------------------- *
 * NSMenu's allowsContextMenuPlugIns says whether the system may add its
 * Services and plug-in items to a context menu. This system adds none, so
 * the setting is only kept. */

static char plugins_key;

@implementation NSMenu (FerryFirefox)
- (BOOL)allowsContextMenuPlugIns
{
    NSNumber *n = objc_getAssociatedObject(self, &plugins_key);
    return n ? [n boolValue] : YES;
}
- (void)setAllowsContextMenuPlugIns:(BOOL)allows
{
    objc_setAssociatedObject(self, &plugins_key, @(allows), OBJC_ASSOCIATION_RETAIN);
}
@end

/* ---- a menu item's badge (macOS 14) ---------------------------------------------------------- *
 * NSMenuItem's badge, a count or a short word drawn at the item's trailing
 * edge, is kept; this system's menus don't draw it yet. */

static char badge_key;
static char identifier_key;

@implementation NSMenuItem (FerryFirefox)
- (id)badge { return objc_getAssociatedObject(self, &badge_key); }
- (void)setBadge:(id)badge { objc_setAssociatedObject(self, &badge_key, badge, OBJC_ASSOCIATION_RETAIN); }
/* NSUserInterfaceItemIdentification: a name for the item that the app picks */
- (NSString *)identifier { return objc_getAssociatedObject(self, &identifier_key); }
- (void)setIdentifier:(NSString *)identifier
{
    objc_setAssociatedObject(self, &identifier_key, identifier, OBJC_ASSOCIATION_COPY);
}
@end

/* ---- whether a modal session is running ---------------------------------------------------- *
 * Firefox's widget code (nsAppShell) asks NSApplication whether the app is
 * in a modal session (for the app, or any) before it runs its own event
 * loop. */

@implementation NSApplication (FerryFirefox)
- (BOOL)_isRunningAppModal { return [self modalWindow] != nil; }
- (BOOL)_isRunningModal { return [self modalWindow] != nil; }
@end

/* ---- the window server connection --------------------------------------------------------- *
 * Firefox's content helpers close their connection to the window server
 * before they shut their sandbox, through a private call that Firefox
 * declares in its own source. Ferry keeps one connection per process and
 * nothing is lost by keeping it, so the call is accepted (kCGErrorSuccess). */
int32_t CGSShutdownServerConnections(void) { return 0; }

/* ---- a responder's user activity (Handoff) ------------------------------------------------- *
 * Firefox gives its windows an NSUserActivity for the page shown, so that
 * Handoff can carry it to another device. This system has no Handoff, so
 * the activity is kept, and never asked to update its state. */

static char activity_key;

@implementation NSResponder (FerryFirefox)
- (id)userActivity { return objc_getAssociatedObject(self, &activity_key); }
- (void)setUserActivity:(id)activity
{
    objc_setAssociatedObject(self, &activity_key, activity, OBJC_ASSOCIATION_RETAIN);
}
- (void)updateUserActivityState:(id)activity {}
@end

/* A document has one too (freemac 1.288, CotEditor), kept the same way. */
@implementation NSDocument (FerryUserActivity)
- (id)userActivity { return objc_getAssociatedObject(self, &activity_key); }
- (void)setUserActivity:(id)activity
{
    objc_setAssociatedObject(self, &activity_key, activity, OBJC_ASSOCIATION_RETAIN);
}
- (void)updateUserActivityState:(id)activity {}
@end
