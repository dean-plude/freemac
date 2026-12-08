/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * NSHelpManager and the Help menu's Help item (freemac 1.401). A Mac shows
 * an app's help book in its help viewer. There is no help viewer here, so
 * asking for help shows what a Mac shows for an app with no help book: a
 * message that help isn't available for it. Apps that only register their
 * books, or set context help on their views, carry on as usual; the help
 * set for an object is kept and can be read back.
 */
#import "AInternal.h"

NSNotificationName const NSContextHelpModeDidActivateNotification = @"NSContextHelpModeDidActivateNotification";
NSNotificationName const NSContextHelpModeDidDeactivateNotification = @"NSContextHelpModeDidDeactivateNotification";

static BOOL context_mode;

static NSString *app_name(void)
{
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    return info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"] ?: [[NSProcessInfo processInfo] processName];
}

static void say_no_help(void)
{
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:[NSString stringWithFormat:@"Help isn’t available for %@.", app_name()]];
    [alert addButtonWithTitle:@"OK"];
    [alert runModal];
    [alert release];
}

@implementation NSHelpManager {
    NSMapTable *_help;   /* object -> its context help, the objects held weakly */
}

+ (NSHelpManager *)sharedHelpManager
{
    static NSHelpManager *shared;
    if (!shared)
        shared = [[NSHelpManager alloc] init];
    return shared;
}

+ (BOOL)isContextHelpModeActive { return context_mode; }
+ (void)setContextHelpModeActive:(BOOL)active
{
    if (active == context_mode)
        return;
    context_mode = active;
    [[NSNotificationCenter defaultCenter]
        postNotificationName:active ? NSContextHelpModeDidActivateNotification : NSContextHelpModeDidDeactivateNotification
                      object:NSApp];
}

- (instancetype)init
{
    if ((self = [super init]))
        _help = [[NSMapTable weakToStrongObjectsMapTable] retain];
    return self;
}

- (void)dealloc
{
    [_help release];
    [super dealloc];
}

- (void)setContextHelp:(NSAttributedString *)attrString forObject:(id)object
{
    if (!object)
        return;
    if (attrString)
        [_help setObject:[[attrString copy] autorelease] forKey:object];
    else
        [_help removeObjectForKey:object];
}

- (void)removeContextHelpForObject:(id)object
{
    if (object)
        [_help removeObjectForKey:object];
}

- (NSAttributedString *)contextHelpForObject:(id)object { return object ? [_help objectForKey:object] : nil; }

/* no help window to show it in here */
- (BOOL)showContextHelpForObject:(id)object locationHint:(NSPoint)pt { return NO; }

- (void)openHelpAnchor:(NSHelpAnchorName)anchor inBook:(NSHelpBookName)book { say_no_help(); }
- (void)findString:(NSString *)query inBook:(NSHelpBookName)book { say_no_help(); }
- (BOOL)registerBooksInBundle:(NSBundle *)bundle { return NO; }
@end

@implementation NSApplication (FerryHelp)
- (void)showHelp:(id)sender { say_no_help(); }
- (void)activateContextHelpMode:(id)sender { [NSHelpManager setContextHelpModeActive:YES]; }
@end
