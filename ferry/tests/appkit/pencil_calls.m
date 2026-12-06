/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Pencil2D, a Qt 5 animation app, needs besides (freemac 1.374,
 * Ferry 0.190.0): while a stroke is drawn it turns off the merging of
 * mouse moves with Carbon's SetMouseCoalescingEnabled, so that each point
 * of the stroke reaches it, and turns it back on afterwards. The call has
 * to report the old setting and remember the new one. */
#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        printf("merging starts on: %s\n", IsMouseCoalescingEnabled() ? "yes" : "no");
        Boolean was = false;
        OSStatus err = SetMouseCoalescingEnabled(false, &was);
        printf("turning it off: status %d, it was %s, now %s\n", (int)err, was ? "on" : "off",
               IsMouseCoalescingEnabled() ? "on" : "off");
        err = SetMouseCoalescingEnabled(true, &was);
        printf("turning it back on: status %d, it was %s, now %s\n", (int)err, was ? "on" : "off",
               IsMouseCoalescingEnabled() ? "on" : "off");
        err = SetMouseCoalescingEnabled(true, NULL);
        printf("without asking for the old setting: status %d\n", (int)err);
    }
    return 0;
}
