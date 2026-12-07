/* SPDX-License-Identifier: GPL-3.0-or-later
 * Showing a window leaves the program's locale as the program set it.
 * Ferry draws windows with GTK, whose start-up would set every category
 * from LANG: a Mac program that kept the "C" locale, or set its own, had
 * it changed under it (numbers written with a comma in German), and where
 * LANG named a locale the computer lacks, GTK warned that the "Locale is
 * not supported by C library" (freemac 1.376, Meld). */
#import <Cocoa/Cocoa.h>
#include <locale.h>
#include <stdlib.h>

int main(void)
{
    @autoreleasepool {
        setenv("LANG", "C.UTF-8", 1);
        unsetenv("LC_ALL");
        setlocale(LC_ALL, "C");
        setlocale(LC_TIME, "C.UTF-8");
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
        [w orderFront:nil];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
        printf("on screen: %s\n", [w isVisible] ? "yes" : "no");
        printf("locale: %s\n", setlocale(LC_ALL, NULL));
        printf("a number: %.1f\n", 1.5);
        [w close];
    }
    return 0;
}
