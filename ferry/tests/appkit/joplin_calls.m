/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Joplin, an Electron note-taking app, needs of AppKit (freemac 1.355,
 * Ferry 0.173.0): the application keeps the Windows, Services and Help
 * menus it is given, as it keeps its main menu. Electron builds a new menu
 * bar each time Joplin's menus change, lets go of the old menus, and then
 * asks the application for its Services menu while it looks through the
 * new ones; an application that hadn't kept it gave back a menu that was
 * gone, and Joplin quit while its user typed a note. */
#import <Cocoa/Cocoa.h>

static NSMenu * __weak gone_windows;
static NSMenu * __weak gone_services;
static NSMenu * __weak gone_help;

static void give_menus(void)
{
    @autoreleasepool {
        NSMenu *w = [[NSMenu alloc] initWithTitle:@"Window"];
        NSMenu *s = [[NSMenu alloc] initWithTitle:@"Services"];
        NSMenu *h = [[NSMenu alloc] initWithTitle:@"Help"];
        [NSApp setWindowsMenu:w];
        [NSApp setServicesMenu:s];
        [NSApp setHelpMenu:h];
        gone_windows = w; gone_services = s; gone_help = h;
    }
}

/* whether a menu is still there; a weak read may hand its object to the
 * autorelease pool, so it is read in a pool of its own */
static const char *alive(NSMenu * __weak *menu)
{
    BOOL there;
    @autoreleasepool { there = *menu != nil; }
    return there ? "yes" : "no";
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        give_menus();
        printf("kept after the app let go: Windows %s, Services %s, Help %s\n",
               alive(&gone_windows), alive(&gone_services), alive(&gone_help));
        @autoreleasepool {
            printf("titles: %s, %s, %s\n", [[[NSApp windowsMenu] title] UTF8String],
                   [[[NSApp servicesMenu] title] UTF8String], [[[NSApp helpMenu] title] UTF8String]);
            printf("the same menus: %s\n", [NSApp servicesMenu] == gone_services && [NSApp windowsMenu] == gone_windows &&
                   [NSApp helpMenu] == gone_help ? "yes" : "no");
        }

        /* a new set lets the old one go */
        give_menus();
        @autoreleasepool {
            NSMenu *s2 = [[NSMenu alloc] initWithTitle:@"Services 2"];
            [NSApp setServicesMenu:s2];
        }
        printf("the Services menu it replaced let go: %s\n", strcmp(alive(&gone_services), "no") == 0 ? "yes" : "no");
        @autoreleasepool {
            printf("the newest Services menu: %s\n", [[[NSApp servicesMenu] title] UTF8String]);
        }
        @autoreleasepool {
            [NSApp setServicesMenu:nil];
            [NSApp setWindowsMenu:nil];
            [NSApp setHelpMenu:nil];
        }
        printf("let go when replaced by nothing: Windows %s, Help %s\n",
               strcmp(alive(&gone_windows), "no") == 0 ? "yes" : "no", strcmp(alive(&gone_help), "no") == 0 ? "yes" : "no");
    }
    return 0;
}
