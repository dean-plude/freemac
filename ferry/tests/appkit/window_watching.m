/* SPDX-License-Identifier: GPL-3.0-or-later
 * What a window manager such as Hammerspoon needs beyond moving windows
 * (freemac 1.274), against the stand-in Wayfire (tests/tools/
 * fake_wayfire.py): other programs' windows listed as running apps, with
 * the desktop as the Dock; an AXObserver told of an app's windows being
 * minimized and moved; hiding an app through its AXHidden; several
 * attributes in one call; bringing another app forward by its process
 * number; and the Spaces calls. */
#import <Cocoa/Cocoa.h>
#include <ApplicationServices/ApplicationServices.h>
#include <Carbon/Carbon.h>
#include "wayfire_fake.h"

CFArrayRef SLSCopyManagedDisplaySpaces(int connection);
int SLSMainConnectionID(void);
uint64_t SLSGetActiveSpace(int connection);

static NSMutableArray *heard;

static void observed(AXObserverRef observer, AXUIElementRef element, CFStringRef notification, void *refcon)
{
    uint32_t window = 0;
    _AXUIElementGetWindow(element, &window);
    [heard addObject:[NSString stringWithFormat:@"%@ (%s)", (__bridge NSString *)notification,
                                                window ? "a window" : "the app"]];
}

static void spin(double seconds)
{
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        heard = [NSMutableArray array];
        NSDictionary *opts = @{(__bridge id)kAXTrustedCheckOptionPrompt : @YES};
        AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)opts);
        /* Wait for the answer with usleep, not spin(): with no timer or
         * source on it yet, the run loop returns at once, as a Mac's does,
         * so spin() didn't wait at all and the test only passed where
         * something else happened to keep the main run loop busy. */
        for (int i = 0; i < 100 && !AXIsProcessTrusted(); i++)
            usleep(50000);
        printf("trusted %d\n", AXIsProcessTrusted());

        /* the running apps */
        NSMutableArray *names = [NSMutableArray array];
        NSRunningApplication *dock = nil;
        for (NSRunningApplication *a in [[NSWorkspace sharedWorkspace] runningApplications]) {
            if (a.processIdentifier == getpid())
                continue;
            [names addObject:[NSString stringWithFormat:@"%@ (%ld)", a.localizedName, (long)a.activationPolicy]];
            if ([a.bundleIdentifier isEqual:@"com.apple.dock"])
                dock = a;
        }
        printf("running: %s\n", [[names componentsJoinedByString:@", "] UTF8String]);
        NSString *strings = [dock.bundleURL.path stringByAppendingPathComponent:@"Contents/Resources/en.lproj/Accessibility.strings"];
        NSDictionary *words = [NSDictionary dictionaryWithContentsOfFile:strings];
        printf("the Dock: %s, its Spaces' button \"%s\", ended %d, hidden %d\n", [dock.bundleIdentifier UTF8String],
               [words[@"AXExitToDesktop"] UTF8String], [dock terminate], [dock hide]);
        NSRunningApplication *editor = [NSRunningApplication runningApplicationWithProcessIdentifier:4242];
        printf("pid 4242: %s\n", [editor.localizedName UTF8String]);

        /* watching the editor's windows */
        AXObserverRef obs = NULL;
        printf("observer: %d\n", AXObserverCreate(4242, observed, &obs));
        CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(obs), kCFRunLoopDefaultMode);
        AXUIElementRef app = AXUIElementCreateApplication(4242);
        printf("add: %d %d %d, again %d\n", AXObserverAddNotification(obs, app, kAXWindowMiniaturizedNotification, NULL),
               AXObserverAddNotification(obs, app, kAXWindowMovedNotification, NULL),
               AXObserverAddNotification(obs, app, kAXFocusedWindowChangedNotification, NULL),
               AXObserverAddNotification(obs, app, kAXWindowMovedNotification, NULL));

        /* several attributes at once */
        CFArrayRef windows = NULL;
        AXUIElementCopyAttributeValue(app, kAXWindowsAttribute, (CFTypeRef *)&windows);
        AXUIElementRef first = (AXUIElementRef)CFArrayGetValueAtIndex(windows, 0);
        CFArrayRef values = NULL;
        NSArray *asked = @[ @"AXTitle", @"AXNoSuchThing" ];
        AXError multi = AXUIElementCopyMultipleAttributeValues(first, (__bridge CFArrayRef)asked, 0, &values);
        AXError inner = 0;
        AXValueGetValue((AXValueRef)CFArrayGetValueAtIndex(values, 1), kAXValueTypeAXError, &inner);
        printf("multiple: %d, \"%s\" and error %d\n", multi, [(__bridge NSString *)CFArrayGetValueAtIndex(values, 0) UTF8String],
               inner);
        CFArrayRef pnames = NULL;
        printf("parameterized: %d %ld\n", AXUIElementCopyParameterizedAttributeNames(first, &pnames),
               (long)CFArrayGetCount(pnames));

        /* moving one window, then hiding the app */
        CGPoint p = {300, 200};
        AXValueRef pos = AXValueCreate(kAXValueTypeCGPoint, &p);
        AXUIElementSetAttributeValue(first, kAXPositionAttribute, pos);
        CFRelease(pos);
        spin(0.7);
        Boolean settable = false;
        AXUIElementIsAttributeSettable(app, kAXHiddenAttribute, &settable);
        printf("hide: settable %d, %d\n", settable, AXUIElementSetAttributeValue(app, kAXHiddenAttribute, kCFBooleanTrue));
        spin(0.7);
        CFTypeRef hidden = NULL;
        AXUIElementCopyAttributeValue(app, kAXHiddenAttribute, &hidden);
        printf("hidden now %d\n", hidden == kCFBooleanTrue);
        [heard sortUsingSelector:@selector(compare:)];
        printf("heard: %s\n", [[heard componentsJoinedByString:@", "] UTF8String]);
        printf("remove: %d, again %d\n", AXObserverRemoveNotification(obs, app, kAXWindowMovedNotification),
               AXObserverRemoveNotification(obs, app, kAXWindowMovedNotification));
        AXUIElementSetAttributeValue(app, kAXHiddenAttribute, kCFBooleanFalse);

        /* the browser forward by its process number */
        ProcessSerialNumber psn;
        OSStatus got = GetProcessForPID(5151, &psn);
        pid_t back = 0;
        GetProcessPID(&psn, &back);
        printf("process 5151: %d, back %d, to the front %d\n", (int)got, (int)back, SetFrontProcess(&psn));
        id focused = fake_call(@"window-rules/get-focused-view", nil);
        printf("focused view %lld\n", [focused[@"info"][@"id"] longLongValue]);

        /* Spaces */
        NSArray *spaces = CFBridgingRelease(SLSCopyManagedDisplaySpaces(SLSMainConnectionID()));
        printf("spaces: %lu displays, the first \"%s\" on space %llu, active %llu\n", (unsigned long)[spaces count],
               [spaces[0][@"Display Identifier"] UTF8String],
               [spaces[0][@"Current Space"][@"ManagedSpaceID"] unsignedLongLongValue],
               (unsigned long long)SLSGetActiveSpace(SLSMainConnectionID()));
        printf("observer type %d\n", CFGetTypeID(obs) == AXObserverGetTypeID());
        CFRelease(obs);
        CFRelease(app);
        CFRelease(windows);
        CFRelease(values);
        CFRelease(pnames);
        if (hidden)
            CFRelease(hidden);
    }
    return 0;
}
