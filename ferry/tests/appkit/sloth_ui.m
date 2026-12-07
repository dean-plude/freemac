/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Sloth's windows ask of AppKit (freemac 1.379): whether a panel
 * shown as a sheet keeps the app from quitting, which a window says YES to
 * until told otherwise; and the named images it draws in its list and
 * toolbar: a document's and an app's generic icons, the bookmarks and
 * smart-badge templates, and the follow-link arrow. */
#import <Cocoa/Cocoa.h>

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 40, 40)
                                                    styleMask:NSWindowStyleMaskTitled
                                                      backing:NSBackingStoreBuffered
                                                        defer:YES];
        printf("keeps the app from quitting at first: %s\n", panel.preventsApplicationTerminationWhenModal ? "yes" : "no");
        panel.preventsApplicationTerminationWhenModal = NO;
        printf("after it is told not to: %s\n", panel.preventsApplicationTerminationWhenModal ? "yes" : "no");

        for (NSString *n in @[ @"NSGenericDocument", @"NSDefaultApplicationIcon", NSImageNameBookmarksTemplate,
                               NSImageNameSmartBadgeTemplate, NSImageNameFollowLinkFreestandingTemplate ]) {
            NSImage *im = [NSImage imageNamed:n];
            printf("%s: %s\n", n.UTF8String, im && im.size.width > 0 ? "an image" : "none");
        }
        printf("NSWorkspaceDidRenameVolumeNotification: %s\n", NSWorkspaceDidRenameVolumeNotification.UTF8String);
    }
    return 0;
}
