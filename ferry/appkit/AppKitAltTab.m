/* SPDX-License-Identifier: GPL-3.0-or-later
 * The window server's private calls that AltTab's official download
 * (11.7.1) makes to find every window and bring one forward (freemac
 * 1.299). They are SkyLight's, under its CGS and SLS names. Written from
 * what AltTab's own open-source code and other open-source window managers
 * (yabai) show of how each is called; no Apple code was read. Built
 * without ARC.
 *
 * Windows are the public window list's (CGServices.m): an app's own
 * windows, and other apps' from freemac's Wayfire once the user has let the
 * app control other windows. Ferry's desktop has one Space (CGDisplay.m),
 * so every window is on it. Bringing a window forward focuses it in
 * Wayfire, as the Accessibility API's raise does. Pictures of other apps'
 * windows aren't taken (a Mac asks for screen recording first, and
 * freemac's say for that covers the app's own windows), so AltTab shows
 * their apps' icons instead. */
#import "AInternal.h"
#import "AWayfire.h"
#include <Carbon/Carbon.h>
#include <unistd.h>

/* ---- windows from the public list ------------------------------------------------ */

static NSArray *window_infos(void)
{
    return [(NSArray *)CGWindowListCopyWindowInfo(kCGWindowListOptionAll, kCGNullWindowID) autorelease];
}

static NSDictionary *window_info(uint32_t number)
{
    for (NSDictionary *w in window_infos())
        if ([w[(NSString *)kCGWindowNumber] unsignedIntValue] == number)
            return w;
    return nil;
}

/* The menu bar's display: the main one (CGDisplay.m names it "Main"). */
CFStringRef CGSCopyActiveMenuBarDisplayIdentifier(int connection)
{
    (void)connection;
    return (CFStringRef)[@"Main" copy];
}

CFArrayRef SLSCopyManagedDisplaySpaces(int connection);
CFArrayRef CGSCopyManagedDisplaySpaces(int connection) { return SLSCopyManagedDisplaySpaces(connection); }

CFArrayRef SLSCopyWindowsWithOptionsAndTags(int connection, int owner, CFArrayRef spaces, int options,
                                            uint64_t *setTags, uint64_t *clearTags);
CFArrayRef CGSCopyWindowsWithOptionsAndTags(int connection, int owner, CFArrayRef spaces, int options,
                                            uint64_t *setTags, uint64_t *clearTags)
{
    return SLSCopyWindowsWithOptionsAndTags(connection, owner, spaces, options, setTags, clearTags);
}

/* The Space being shown on a display: the one Space. */
uint64_t CGSManagedDisplayGetCurrentSpace(int connection, CFStringRef display)
{
    (void)connection, (void)display;
    return 1;
}

/* A window's property; its title, kCGSWindowTitle, is the one asked for. */
int CGSCopyWindowProperty(int connection, uint32_t window, CFStringRef key, CFTypeRef *value)
{
    (void)connection;
    if (!value)
        return kCGErrorIllegalArgument;
    *value = NULL;
    NSDictionary *w = window_info(window);
    if (!w)
        return kCGErrorIllegalArgument;
    if ([(NSString *)key isEqual:@"kCGSWindowTitle"]) {
        NSString *title = w[(NSString *)kCGWindowName] ?: @"";
        *value = [title copy];
        return 0;
    }
    return kCGErrorIllegalArgument;
}

int CGSGetWindowLevel(int connection, uint32_t window, int *level)
{
    (void)connection;
    NSDictionary *w = window_info(window);
    if (!w)
        return kCGErrorIllegalArgument;
    if (level)
        *level = [w[(NSString *)kCGWindowLayer] intValue];
    return 0;
}

/* Pictures of windows, one for each window asked for that the app may
 * picture: its own windows. The others are left out of the list. */
CFArrayRef CGSHWCaptureWindowList(int connection, uint32_t *windows, int count, uint32_t options)
{
    (void)connection, (void)options;
    NSMutableArray *out = [NSMutableArray array];
    pid_t me = getpid();
    for (int i = 0; windows && i < count; i++) {
        NSDictionary *w = window_info(windows[i]);
        if (!w || [w[(NSString *)kCGWindowOwnerPID] intValue] != me)
            continue;
        CGImageRef image = CGWindowListCreateImage(CGRectNull, kCGWindowListOptionIncludingWindow, windows[i],
                                                   kCGWindowImageBoundsIgnoreFraming);
        if (image) {
            [out addObject:(id)image];
            CGImageRelease(image);
        }
    }
    return (CFArrayRef)[out copy];
}

/* The system's own shortcuts (Command-Tab among them), which AltTab turns
 * off while it uses the keys. freemac's Command-Tab is its own and stays. */
int CGSSetSymbolicHotKeyEnabled(int hotKey, bool enabled)
{
    (void)hotKey, (void)enabled;
    return 0;
}

/* ---- notifications from the window server ------------------------------------------ *
 * Ferry's window server sends none (windows coming and going reach an app
 * through the Accessibility API's observers); asking for them is taken. */

int SLSRegisterConnectionNotifyProc(int connection, void *callback, uint32_t event, void *context)
{
    (void)connection, (void)callback, (void)event, (void)context;
    return 0;
}
int SLSRequestNotificationsForWindows(int connection, const uint32_t *windows, int count)
{
    (void)connection, (void)windows, (void)count;
    return 0;
}

/* ---- window queries ---------------------------------------------------------------- *
 * SLSWindowQueryWindows asks about the windows given (all, when none are),
 * SLSWindowQueryResultCopyWindows gives an iterator over the answer, and
 * each SLSWindowIterator call reads the window it stands on, after a first
 * SLSWindowIteratorAdvance. */

@interface AWindowIterator : NSObject {
@public
    NSArray *windows;
    NSInteger at;
}
@end
@implementation AWindowIterator
- (void)dealloc
{
    [windows release];
    [super dealloc];
}
@end

static AWindowIterator *iterator_over(NSArray *numbers)
{
    NSMutableArray *chosen = [NSMutableArray array];
    for (NSDictionary *w in window_infos())
        if (!numbers || [numbers containsObject:w[(NSString *)kCGWindowNumber]])
            [chosen addObject:w];
    AWindowIterator *it = [[AWindowIterator alloc] init];
    it->windows = [chosen copy];
    it->at = -1;
    return it;
}

CFTypeRef SLSWindowQueryWindows(int connection, CFArrayRef windows, uint32_t options)
{
    (void)connection, (void)options;
    NSArray *numbers = windows && CFArrayGetCount(windows) ? (NSArray *)windows : nil;
    return (CFTypeRef)iterator_over(numbers);
}
CFTypeRef SLSWindowQueryResultCopyWindows(CFTypeRef query)
{
    AWindowIterator *q = (AWindowIterator *)query;
    if (![q isKindOfClass:[AWindowIterator class]])
        return NULL;
    AWindowIterator *it = [[AWindowIterator alloc] init];
    it->windows = [q->windows retain];
    it->at = -1;
    return (CFTypeRef)it;
}

static NSDictionary *current(CFTypeRef iterator)
{
    AWindowIterator *it = (AWindowIterator *)iterator;
    if (![it isKindOfClass:[AWindowIterator class]] || it->at < 0 || it->at >= (NSInteger)[it->windows count])
        return nil;
    return it->windows[it->at];
}

int SLSWindowIteratorGetCount(CFTypeRef iterator)
{
    AWindowIterator *it = (AWindowIterator *)iterator;
    return [it isKindOfClass:[AWindowIterator class]] ? (int)[it->windows count] : 0;
}
bool SLSWindowIteratorAdvance(CFTypeRef iterator)
{
    AWindowIterator *it = (AWindowIterator *)iterator;
    if (![it isKindOfClass:[AWindowIterator class]] || it->at + 1 >= (NSInteger)[it->windows count])
        return false;
    it->at++;
    return true;
}
uint32_t SLSWindowIteratorGetWindowID(CFTypeRef iterator)
{
    return [current(iterator)[(NSString *)kCGWindowNumber] unsignedIntValue];
}
uint32_t SLSWindowIteratorGetParentID(CFTypeRef iterator) { return 0; }
int SLSWindowIteratorGetPID(CFTypeRef iterator) { return [current(iterator)[(NSString *)kCGWindowOwnerPID] intValue]; }
int SLSWindowIteratorGetLevel(CFTypeRef iterator) { return [current(iterator)[(NSString *)kCGWindowLayer] intValue]; }
float SLSWindowIteratorGetAlpha(CFTypeRef iterator)
{
    NSNumber *a = current(iterator)[(NSString *)kCGWindowAlpha];
    return a ? [a floatValue] : 1;
}
CFStringRef SLSWindowIteratorCopyTitle(CFTypeRef iterator)
{
    NSString *t = current(iterator)[(NSString *)kCGWindowName];
    return (CFStringRef)[(t ?: @"") copy];
}
/* A window's tags and attributes: an ordinary document window on screen,
 * as window managers read them (tag 0x1 shown, attribute 0x2 normal). */
uint64_t SLSWindowIteratorGetTags(CFTypeRef iterator)
{
    NSDictionary *w = current(iterator);
    if (!w)
        return 0;
    return [w[(NSString *)kCGWindowIsOnscreen] boolValue] ? 0x1 : 0x2;
}
uint64_t SLSWindowIteratorGetAttributes(CFTypeRef iterator) { return current(iterator) ? 0x2 : 0; }
/* Every window is on a user's desktop Space. */
int SLSWindowIteratorGetSpaceTypeMask(CFTypeRef iterator) { return current(iterator) ? 1 : 0; }
/* Looked up by name at run time, and needed: AltTab stops without it. */
CGRect SLSWindowIteratorGetBounds(CFTypeRef iterator)
{
    CGRect r = CGRectZero;
    id bounds = current(iterator)[(NSString *)kCGWindowBounds];
    if ([bounds isKindOfClass:[NSDictionary class]])
        CGRectMakeWithDictionaryRepresentation((CFDictionaryRef)bounds, &r);
    return r;
}

/* ---- bringing a window forward ----------------------------------------------------- */

static pid_t pid_of(const ProcessSerialNumber *psn)
{
    pid_t pid = 0;
    return psn && GetProcessPID(psn, &pid) == noErr ? pid : 0;
}

/* The window, by its number: another app's is focused in Wayfire; one of
 * the app's own is made key and brought forward. */
static int bring_forward(pid_t pid, uint32_t window)
{
    if (pid == getpid()) {
        for (NSWindow *w in AAllWindows())
            if ((uint32_t)[w windowNumber] == window) {
                [NSApp activateIgnoringOtherApps:YES];
                [w makeKeyAndOrderFront:nil];
                return 0;
            }
        if (!window) {
            [NSApp activateIgnoringOtherApps:YES];
            return 0;
        }
        return kCGErrorIllegalArgument;
    }
    if (!window) {
        NSRunningApplication *app = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
        return [app activateWithOptions:0] ? 0 : kCGErrorIllegalArgument;
    }
    if (!(window & 0x40000000) || !AXIsProcessTrusted())
        return kCGErrorIllegalArgument;
    id reply = AWayfireCall(@"window-rules/focus-view", @{@"id" : @(window & 0x3fffffff)});
    return reply && !AWayfireError(reply) ? 0 : kCGErrorFailure;
}

int _SLPSSetFrontProcessWithOptions(const ProcessSerialNumber *psn, uint32_t window, uint32_t mode)
{
    (void)mode;
    pid_t pid = pid_of(psn);
    return pid ? bring_forward(pid, window) : kCGErrorIllegalArgument;
}

/* An event record sent to a process: window managers send a pair (kind 1,
 * then 2, at byte 8) that makes a window key, with the window's number at
 * byte 0x3c. The first brings that window forward; the second, and any
 * other record, is taken. */
int SLPSPostEventRecordTo(const ProcessSerialNumber *psn, const uint8_t *bytes)
{
    pid_t pid = pid_of(psn);
    if (!pid || !bytes)
        return kCGErrorIllegalArgument;
    if (bytes[0x08] != 0x01 || bytes[0x3a] != 0x10)
        return 0;
    uint32_t window;
    memcpy(&window, bytes + 0x3c, sizeof window);
    return bring_forward(pid, window);
}

/* The front process on a Space: there is one Space, so this brings the
 * process forward. */
int SLSSpaceSetFrontPSN(int connection, uint64_t space, const ProcessSerialNumber *psn)
{
    (void)connection, (void)space;
    pid_t pid = pid_of(psn);
    return pid ? bring_forward(pid, 0) : kCGErrorIllegalArgument;
}

/* An Accessibility element from a remote token, which AltTab makes up to
 * find windows on other Spaces: there are no other Spaces, so no element. */
AXUIElementRef _AXUIElementCreateWithRemoteToken(CFDataRef token)
{
    (void)token;
    return NULL;
}
