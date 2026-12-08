/* Ferry test: NSMenuItemBadge, a count or text at a menu item's right
 * (freemac 1.401). */
#import <Cocoa/Cocoa.h>
#include <stdio.h>

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        printf("updates: %s\n", [[[NSMenuItemBadge updatesWithCount:3] stringValue] UTF8String]);
        printf("one update: %s\n", [[[NSMenuItemBadge updatesWithCount:1] stringValue] UTF8String]);
        printf("new items: %s\n", [[[NSMenuItemBadge newItemsWithCount:5] stringValue] UTF8String]);
        printf("alerts: %s\n", [[[NSMenuItemBadge alertsWithCount:2] stringValue] UTF8String]);
        NSMenuItemBadge *plain = [[[NSMenuItemBadge alloc] initWithCount:7] autorelease];
        printf("a count: %s, count %ld, type %ld\n", [[plain stringValue] UTF8String], (long)[plain itemCount],
               (long)[plain type]);
        NSMenuItemBadge *text = [[[NSMenuItemBadge alloc] initWithString:@"Beta"] autorelease];
        printf("a text: %s, type %ld\n", [[text stringValue] UTF8String], (long)[text type]);
        printf("equal badges: %s\n",
               [[NSMenuItemBadge alertsWithCount:2] isEqual:[NSMenuItemBadge alertsWithCount:2]] ? "yes" : "no");

        NSMenu *menu = [[[NSMenu alloc] initWithTitle:@"App"] autorelease];
        NSMenuItem *item = [menu addItemWithTitle:@"Software Update" action:NULL keyEquivalent:@""];
        printf("no badge at first: %s\n", [item badge] ? "no" : "yes");
        CGFloat before = [menu size].width;
        [item setBadge:[NSMenuItemBadge updatesWithCount:4]];
        printf("badge set: %s\n", [[[item badge] stringValue] UTF8String]);
        printf("the menu is wider for it: %s\n", [menu size].width > before ? "yes" : "no");
        [item setBadge:nil];
        printf("badge taken off: %s, width back: %s\n", [item badge] ? "no" : "yes",
               [menu size].width == before ? "yes" : "no");
    }
    return 0;
}
