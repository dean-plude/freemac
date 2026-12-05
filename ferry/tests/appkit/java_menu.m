/* SPDX-License-Identifier: GPL-3.0-or-later
 * The application menu a Java app gets (freemac 1.347, Ferry 0.165.0).
 * Java's AWT loads its default menu from the system's Java framework,
 * which isn't here, so it asks for a nib with no path; its NSApplication
 * subclass answers -usingDefaultNib. Ferry gives it the usual application
 * menu then: About first, Settings with tag 42, Services, the hide items
 * and Quit on Cmd-Q, which AWT and Processing count on. Any other app
 * asking for a nib with no path still gets nothing. */
#import <Cocoa/Cocoa.h>

@interface JavaLikeApplication : NSApplication
- (BOOL)usingDefaultNib;
@end
@implementation JavaLikeApplication
- (BOOL)usingDefaultNib { return YES; }
@end

static void check(const char *what, BOOL ok) { printf("%s: %s\n", what, ok ? "yes" : "no"); }

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSDictionary *owner = @{ @"NSOwner" : NSApp };
        check("a plain app gets no menu from no nib",
              ![NSBundle loadNibFile:nil externalNameTable:owner withZone:nil] && ![NSApp mainMenu]);
        object_setClass(NSApp, [JavaLikeApplication class]);
        check("a Java app gets one", [NSBundle loadNibFile:nil externalNameTable:owner withZone:nil]);
        NSMenu *app = [[[NSApp mainMenu] itemAtIndex:0] submenu];
        check("its first item is About", [[[app itemAtIndex:0] title] hasPrefix:@"About "] &&
                                             [[app itemAtIndex:0] action] == @selector(orderFrontStandardAboutPanel:));
        check("Settings has tag 42", [[app itemWithTag:42] title] != nil &&
                                         [[[app itemWithTag:42] keyEquivalent] isEqualToString:@","]);
        check("Services is the app's services menu", [app itemWithTitle:@"Services"].submenu == [NSApp servicesMenu]);
        NSMenuItem *quit = [app itemAtIndex:[app numberOfItems] - 1];
        check("Quit is last, on Cmd-Q", [[quit title] hasPrefix:@"Quit "] && [quit action] == @selector(terminate:) &&
                                            [[quit keyEquivalent] isEqualToString:@"q"]);
        NSEvent *cmdq = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                                    modifierFlags:NSEventModifierFlagCommand timestamp:0 windowNumber:0
                                          context:nil characters:@"q" charactersIgnoringModifiers:@"q"
                                        isARepeat:NO keyCode:12];
        NSMenuItem *hit = nil;
        for (NSMenuItem *it in [app itemArray])
            if ([[it keyEquivalent] isEqualToString:[cmdq charactersIgnoringModifiers]] &&
                ([it keyEquivalentModifierMask] & NSEventModifierFlagDeviceIndependentFlagsMask) ==
                    ([cmdq modifierFlags] & NSEventModifierFlagDeviceIndependentFlagsMask))
                hit = it;
        check("Cmd-Q matches Quit", hit == quit);
        check("a second ask leaves the menu as it is",
              ![NSBundle loadNibFile:nil externalNameTable:owner withZone:nil] &&
                  [[NSApp mainMenu] itemAtIndex:0].submenu == app);
    }
    return 0;
}
