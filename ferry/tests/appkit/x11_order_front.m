/* SPDX-License-Identifier: GPL-3.0-or-later
 * -orderFront: brings a window forward without making it key, as on a Mac
 * (freemac 1.347, Ferry 0.165.0). Java brings a dialog's owner forward when
 * the dialog becomes main, and the dialog forward when its owner becomes
 * key; when bringing a window forward focused it, the two took the keys
 * from each other without end, and Processing's "save changes?" box was
 * never drawn. Here the second window plays the dialog and the first its
 * owner. run.sh keeps the pointer on the desktop. */
#import <Cocoa/Cocoa.h>

static int owner_became_key, dialog_became_key;
static NSWindow *owner, *dialog;

@interface Watcher : NSObject <NSWindowDelegate>
@end
@implementation Watcher
- (void)windowDidBecomeKey:(NSNotification *)n
{
    if ([n object] == owner) {
        owner_became_key++;
        [dialog orderWindow:NSWindowAbove relativeTo:[owner windowNumber]];
    } else {
        dialog_became_key++;
    }
}
- (void)windowDidBecomeMain:(NSNotification *)n
{
    if ([n object] == dialog)
        [owner orderFront:nil];
}
@end

static void spin(double seconds)
{
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static NSWindow *window(NSString *title, CGFloat x)
{
    NSRect screen = [[NSScreen mainScreen] frame];
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(x, NSMaxY(screen) - 400, 300, 200)
                                              styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
    w.title = title;
    w.releasedWhenClosed = NO;
    return w;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp activateIgnoringOtherApps:YES];
        owner = window(@"Owner", 100);
        dialog = window(@"Dialog", 500);
        [owner makeKeyAndOrderFront:nil];
        spin(1);
        [dialog makeKeyAndOrderFront:nil];
        spin(1);
        printf("dialog shown: dialog key %d, owner key %d\n", dialog.isKeyWindow, owner.isKeyWindow);
        [owner orderFront:nil];
        spin(1);
        printf("owner brought forward: dialog key %d, owner key %d, owner shown %d\n", dialog.isKeyWindow,
               owner.isKeyWindow, owner.isVisible);
        Watcher *watcher = [[Watcher alloc] init];
        owner.delegate = watcher;
        dialog.delegate = watcher;
        owner_became_key = dialog_became_key = 0;
        [dialog orderOut:nil];
        [owner makeKeyAndOrderFront:nil];
        spin(0.5);
        [dialog makeKeyAndOrderFront:nil];
        spin(2);
        printf("as Java orders them: dialog key %d, owner key %d, owner became key %s\n", dialog.isKeyWindow,
               owner.isKeyWindow, owner_became_key <= 1 ? "at most once" : "again and again");
        [owner makeKeyAndOrderFront:nil];
        spin(1);
        printf("owner made key: owner key %d, dialog key %d\n", owner.isKeyWindow, dialog.isKeyWindow);
    }
    return 0;
}
