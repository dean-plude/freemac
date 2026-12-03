/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * Quartz Display Services (CGDirectDisplay.h), from AppKit's screens
 * (freemac 1.233, Ferry 0.57.0). */
#import "AInternal.h"
#include <math.h>

static NSArray<NSScreen *> *screens(void)
{
    NSArray *s = [NSScreen screens];
    return [s count] ? s : nil;
}
static CGDirectDisplayID number_of(NSScreen *s)
{
    return (CGDirectDisplayID)[[s deviceDescription][@"NSScreenNumber"] unsignedIntValue];
}
static NSScreen *screen_numbered(CGDirectDisplayID d)
{
    for (NSScreen *s in screens())
        if (number_of(s) == d)
            return s;
    return nil;
}

CGDirectDisplayID CGMainDisplayID(void)
{
    NSScreen *s = [screens() firstObject];
    return s ? number_of(s) : 1;
}
CGError CGGetOnlineDisplayList(uint32_t max, CGDirectDisplayID *displays, uint32_t *count)
{
    NSArray *all = screens();
    uint32_t n = 0;
    if (!all) {
        /* no display server: the one display a Mac always has */
        if (displays && max > 0)
            displays[n] = 1;
        n = 1;
    } else
        for (NSScreen *s in all) {
            if (displays && n >= max)
                break;
            if (displays)
                displays[n] = number_of(s);
            n++;
        }
    if (count)
        *count = displays ? MIN(n, max) : n;
    return kCGErrorSuccess;
}
CGError CGGetActiveDisplayList(uint32_t max, CGDirectDisplayID *displays, uint32_t *count)
{
    return CGGetOnlineDisplayList(max, displays, count);
}
/* the global display space: the main display's top left corner is 0,0 and y
 * runs down */
CGRect CGDisplayBounds(CGDirectDisplayID d)
{
    NSScreen *s = screen_numbered(d);
    NSScreen *main = [screens() firstObject];
    if (!s)
        return d == CGMainDisplayID() ? CGRectMake(0, 0, 1280, 800) : CGRectZero;
    NSRect f = [s frame];
    CGFloat top = NSMaxY([main frame]);
    return CGRectMake(f.origin.x, top - NSMaxY(f), f.size.width, f.size.height);
}
CGError CGGetDisplaysWithPoint(CGPoint p, uint32_t max, CGDirectDisplayID *displays, uint32_t *count)
{
    uint32_t all_n = 0;
    CGDirectDisplayID all[16];
    CGGetOnlineDisplayList(16, all, &all_n);
    uint32_t n = 0;
    for (uint32_t i = 0; i < all_n; i++)
        if (CGRectContainsPoint(CGDisplayBounds(all[i]), p)) {
            if (displays && n < max)
                displays[n] = all[i];
            n++;
        }
    if (count)
        *count = displays ? MIN(n, max) : n;
    return kCGErrorSuccess;
}
size_t CGDisplayPixelsWide(CGDirectDisplayID d)
{
    NSScreen *s = screen_numbered(d);
    return (size_t)(CGDisplayBounds(d).size.width * (s ? [s backingScaleFactor] : 1));
}
size_t CGDisplayPixelsHigh(CGDirectDisplayID d)
{
    NSScreen *s = screen_numbered(d);
    return (size_t)(CGDisplayBounds(d).size.height * (s ? [s backingScaleFactor] : 1));
}
boolean_t CGDisplayIsMain(CGDirectDisplayID d) { return d == CGMainDisplayID(); }
boolean_t CGDisplayIsActive(CGDirectDisplayID d) { return screen_numbered(d) != nil || d == CGMainDisplayID(); }
boolean_t CGDisplayIsOnline(CGDirectDisplayID d) { return CGDisplayIsActive(d); }
boolean_t CGDisplayIsBuiltin(CGDirectDisplayID d) { return CGDisplayIsMain(d); }
boolean_t CGDisplayUsesOpenGLAcceleration(CGDirectDisplayID d) { return CGDisplayIsActive(d); }
/* Grayscale and inverted colours are accessibility display settings that
 * Ferry's displays never turn on. */
boolean_t CGDisplayUsesForceToGray(void) { return 0; }
boolean_t CGDisplayUsesInvertedPolarity(void) { return 0; }

/* ---- fades: a borderless window over every screen, its alpha the blend ----------------- */

static CGDisplayFadeReservationToken reserved;
static NSDate *reserved_until;
static NSMutableArray<NSWindow *> *fade_windows;
static BOOL fading;

CGError CGAcquireDisplayFadeReservation(CGDisplayReservationInterval seconds, CGDisplayFadeReservationToken *token)
{
    if (!token || seconds <= 0 || seconds > kCGMaxDisplayReservationInterval)
        return kCGErrorIllegalArgument;
    if (reserved && [reserved_until timeIntervalSinceNow] > 0)
        return kCGErrorNoneAvailable;
    static uint32_t next = 1;
    reserved = next++;
    [reserved_until release];
    reserved_until = [[NSDate dateWithTimeIntervalSinceNow:seconds] retain];
    *token = reserved;
    return kCGErrorSuccess;
}
static void set_fade(CGFloat blend, NSColor *color)
{
    if (!fade_windows)
        fade_windows = [[NSMutableArray alloc] init];
    if (blend <= 0) {
        for (NSWindow *w in fade_windows)
            [w orderOut:nil];
        [fade_windows removeAllObjects];
        return;
    }
    if (![fade_windows count])
        for (NSScreen *s in screens()) {
            NSWindow *w = [[[NSWindow alloc] initWithContentRect:[s frame] styleMask:NSWindowStyleMaskBorderless
                                                         backing:NSBackingStoreBuffered defer:NO] autorelease];
            [w setReleasedWhenClosed:NO];
            [w setOpaque:NO];
            [w setIgnoresMouseEvents:YES];
            [w setLevel:NSScreenSaverWindowLevel];
            [fade_windows addObject:w];
        }
    for (NSWindow *w in fade_windows) {
        [w setBackgroundColor:color];
        [w setAlphaValue:blend];
        [w orderFrontRegardless];
    }
}
CGError CGDisplayFade(CGDisplayFadeReservationToken token, CGDisplayFadeInterval duration, CGDisplayBlendFraction start,
                      CGDisplayBlendFraction end, float r, float g, float b, boolean_t synchronous)
{
    if (!token || token != reserved)
        return kCGErrorIllegalArgument;
    NSColor *color = [NSColor colorWithSRGBRed:r green:g blue:b alpha:1];
    if (!screens() || duration <= 0) {
        set_fade(end, color);
        return kCGErrorSuccess;
    }
    /* in steps of a sixtieth of a second; an asynchronous fade runs on the main run loop */
    int steps = MAX(1, (int)(duration * 60));
    fading = YES;
    if (synchronous || ![NSThread isMainThread]) {
        for (int i = 1; i <= steps; i++) {
            CGFloat f = start + (end - start) * i / steps;
            dispatch_sync(dispatch_get_main_queue(), ^{ set_fade(f, color); });
            usleep((useconds_t)(duration * 1e6 / steps));
        }
        fading = NO;
    } else {
        __block int i = 0;
        [NSTimer scheduledTimerWithTimeInterval:duration / steps repeats:YES block:^(NSTimer *t) {
            i++;
            set_fade(start + (end - start) * i / steps, color);
            if (i >= steps) {
                fading = NO;
                [t invalidate];
            }
        }];
    }
    return kCGErrorSuccess;
}
CGError CGReleaseDisplayFadeReservation(CGDisplayFadeReservationToken token)
{
    if (!token || token != reserved)
        return kCGErrorIllegalArgument;
    reserved = 0;
    return kCGErrorSuccess;
}
boolean_t CGDisplayFadeOperationInProgress(void) { return fading; }

/* The Metal device that drives a display, retained, as the reference says
 * (freemac Godot work): Ferry's one software device, from the program's own
 * Metal framework, or nil when the program doesn't have Metal loaded. */
#include <dlfcn.h>
id<MTLDevice> CGDirectDisplayCopyCurrentMetalDevice(CGDirectDisplayID display)
{
    id (*create)(void) = (id (*)(void))dlsym(RTLD_DEFAULT, "MTLCreateSystemDefaultDevice");
    return create ? create() : nil;
}

/* The window server connection of a program's own windows: a private
 * call (Godot sets window properties through it), so there is one
 * connection, numbered 1, and nothing is sent on it. */
int CGSMainConnectionID(void) { return 1; }
/* Whether the system's own hot keys (switching apps, Spaces) work: UTM
 * turns them off while a VM has the keyboard and back on after. Ferry's
 * desktop keeps its keys, so this only remembers the mode (freemac 1.310). */
static int hot_key_mode;
int CGSGetGlobalHotKeyOperatingMode(int connection, int *mode)
{
    if (mode) *mode = hot_key_mode;
    return 0;
}
int CGSSetGlobalHotKeyOperatingMode(int connection, int mode)
{
    hot_key_mode = mode;
    return 0;
}
/* Spaces, also private calls: kitty asks which Space its windows are on, to
 * find its own window on the Space being shown. Ferry's desktop has one
 * Space, numbered 1, which every window is on and which is always the
 * active one (freemac 1.268). */
uint64_t CGSGetActiveSpace(int connection) { return 1; }
CFArrayRef CGSCopySpacesForWindows(int connection, int mask, CFArrayRef windows)
{
    if (!windows || !CFArrayGetCount(windows))
        return CFArrayCreate(NULL, NULL, 0, &kCFTypeArrayCallBacks);
    long long one = 1;
    CFNumberRef space = CFNumberCreate(NULL, kCFNumberLongLongType, &one);
    CFArrayRef r = CFArrayCreate(NULL, (const void **)&space, 1, &kCFTypeArrayCallBacks);
    CFRelease(space);
    return r;
}
/* The window lists Ice asks the window server for (freemac 1.286), private
 * calls answered from the public window list: every window, the ones on
 * screen, and the windows of a process's menu bar items. A target
 * connection of 0 means every program's windows and 1, this program's own
 * connection, its windows alone. Ferry's menu bar items aren't windows, so
 * that list is empty. */
#include <unistd.h>
static int cgs_windows(int target, BOOL onscreen, int max, uint32_t *list, int *count)
{
    CFArrayRef ids = CGWindowListCreate(onscreen ? kCGWindowListOptionOnScreenOnly : kCGWindowListOptionAll, kCGNullWindowID);
    NSArray *info = target == 1 ? [(NSArray *)CGWindowListCreateDescriptionFromArray(ids) autorelease] : nil;
    int n = 0;
    for (CFIndex i = 0; ids && i < CFArrayGetCount(ids); i++) {
        if (info) {
            BOOL mine = NO;
            for (NSDictionary *w in info)
                if ([w[(NSString *)kCGWindowNumber] unsignedIntValue] == (uint32_t)(uintptr_t)CFArrayGetValueAtIndex(ids, i))
                    mine = [w[(NSString *)kCGWindowOwnerPID] intValue] == getpid();
            if (!mine)
                continue;
        }
        if (list && n < max)
            list[n] = (uint32_t)(uintptr_t)CFArrayGetValueAtIndex(ids, i);
        n++;
    }
    if (ids)
        CFRelease(ids);
    if (count)
        *count = list && n > max ? max : n;
    return 0;
}
int CGSGetWindowCount(int connection, int target, int *count) { return cgs_windows(target, NO, 0, NULL, count); }
int CGSGetWindowList(int connection, int target, int max, uint32_t *list, int *count)
{
    return cgs_windows(target, NO, max, list, count);
}
int CGSGetOnScreenWindowCount(int connection, int target, int *count) { return cgs_windows(target, YES, 0, NULL, count); }
int CGSGetOnScreenWindowList(int connection, int target, int max, uint32_t *list, int *count)
{
    return cgs_windows(target, YES, max, list, count);
}
int CGSGetProcessMenuBarWindowList(int connection, int target, int max, uint32_t *list, int *count)
{
    if (count)
        *count = 0;
    return 0;
}
/* A window's frame on screen, top-left origin, as the window list gives it. */
int CGSGetScreenRectForWindow(int connection, uint32_t window, CGRect *rect)
{
    CFArrayRef one = CFArrayCreate(NULL, (const void **)&(uintptr_t){window}, 1, NULL);
    NSArray *info = [(NSArray *)CGWindowListCreateDescriptionFromArray(one) autorelease];
    CFRelease(one);
    if (![info count])
        return kCGErrorIllegalArgument;
    if (rect && !CGRectMakeWithDictionaryRepresentation((CFDictionaryRef)info[0][(NSString *)kCGWindowBounds], rect))
        return kCGErrorFailure;
    return 0;
}
/* A property of a connection, such as Ice's request to keep getting
 * events while it is in the background: taken, as nothing here needs it. */
int CGSSetConnectionProperty(int connection, int target, CFStringRef key, CFTypeRef value) { return 0; }
/* Ferry's one Space is a user's desktop, type 0. */
int CGSSpaceGetType(int connection, uint64_t space) { return 0; }

/* A blur of what shows through a window's transparent background (Zed asks
 * for one under its translucent themes). Ferry's windows draw no blur yet,
 * so the request is accepted and the background stays as the app drew it
 * (freemac 1.268). */
int CGSSetWindowBackgroundBlurRadius(int connection, long window, int radius)
{
    (void)connection, (void)window, (void)radius;
    return 0;
}

/* The same Space calls under their newer names (SkyLight's SLS prefix), and
 * the ones Hammerspoon's Spaces module and window filters use: each display
 * has the one Space, numbered 1, of type 0 (a user's desktop), and every
 * window is on it. Moving a window to a Space it is already on does
 * nothing (freemac 1.274). */
int SLSMainConnectionID(void) { return CGSMainConnectionID(); }
uint64_t SLSGetActiveSpace(int connection) { return CGSGetActiveSpace(connection); }
CFArrayRef SLSCopySpacesForWindows(int connection, int mask, CFArrayRef windows)
{
    return CGSCopySpacesForWindows(connection, mask, windows);
}
int SLSSpaceGetType(int connection, uint64_t space) { return 0; }
CFArrayRef SLSCopyManagedDisplaySpaces(int connection)
{
    NSDictionary *space = @{@"ManagedSpaceID" : @1, @"id64" : @1, @"type" : @0, @"uuid" : @""};
    uint32_t count = 0;
    CGDirectDisplayID ids[16];
    if (CGGetActiveDisplayList(16, ids, &count) != kCGErrorSuccess || !count) {
        ids[0] = CGMainDisplayID();
        count = 1;
    }
    NSMutableArray *out = [NSMutableArray array];
    for (uint32_t i = 0; i < count; i++) {
        NSString *ident = @"Main";
        if (i) {
            CFUUIDRef u = CGDisplayCreateUUIDFromDisplayID(ids[i]);
            if (u) {
                ident = [(NSString *)CFUUIDCreateString(NULL, u) autorelease];
                CFRelease(u);
            }
        }
        [out addObject:@{
            @"Display Identifier" : ident,
            @"Current Space" : space,
            @"Spaces" : @[ space ],
        }];
    }
    return (CFArrayRef)[out copy];
}
/* The windows on the given Spaces: every window, as there is one Space. */
CFArrayRef SLSCopyWindowsWithOptionsAndTags(int connection, int owner, CFArrayRef spaces, int options,
                                            uint64_t *setTags, uint64_t *clearTags)
{
    NSMutableArray *out = [NSMutableArray array];
    NSArray *info = [(NSArray *)CGWindowListCopyWindowInfo(kCGWindowListOptionAll, kCGNullWindowID) autorelease];
    for (NSDictionary *w in info)
        if (w[(NSString *)kCGWindowNumber])
            [out addObject:w[(NSString *)kCGWindowNumber]];
    return (CFArrayRef)[out copy];
}
void SLSMoveWindowsToManagedSpace(int connection, CFArrayRef windows, uint64_t space) {}
int SLSSetWindowListWorkspace(int connection, const uint32_t *windows, int count, int workspace) { return 0; }
int SLSSpaceSetCompatID(int connection, uint64_t space, int compat) { return 0; }

/* ---- the login session (freemac 1.271, Stats) ------------------------------------------- *
 * The user's session at the screen: their name and user ID, that it is on
 * the console, and that the login is finished. A screen locker's state
 * isn't read here, so the session is never reported locked. */
CFDictionaryRef CGSessionCopyCurrentDictionary(void)
{
    NSString *name = NSUserName() ?: @"";
    NSDictionary *d = @{
        @"kCGSSessionUserNameKey" : name,
        @"kCGSSessionUserIDKey" : @((unsigned)getuid()),
        @"kCGSSessionOnConsoleKey" : @YES,
        @"kCGSessionLoginDoneKey" : @YES,
        @"kCGSSessionLoginwindowSafeLogin" : @NO,
    };
    return (CFDictionaryRef)[d copy];
}

/* ---- gamma and transfer tables (freemac 1.274) -------------------------------------------
 * Written from Apple's public documentation of CGDisplayGamma. Each display keeps a table of
 * 256 samples a channel, the identity until a program sets one; setting it by table, byte
 * table or formula is read back as set, and CGDisplayRestoreColorSyncSettings puts every
 * display back to the identity. The tables are kept, not sent to the compositor, so the
 * screen's colours don't change (Hammerspoon's screen module reads and writes them). */
#define GAMMA_SAMPLES 256
typedef struct {
    CGDirectDisplayID display;
    uint32_t count;
    CGGammaValue t[3][GAMMA_SAMPLES];
} gamma_table;
static gamma_table *gammas;
static size_t gamma_count;
static pthread_mutex_t gamma_lock = PTHREAD_MUTEX_INITIALIZER;

static void gamma_identity(gamma_table *g)
{
    g->count = GAMMA_SAMPLES;
    for (int c = 0; c < 3; c++)
        for (int i = 0; i < GAMMA_SAMPLES; i++)
            g->t[c][i] = (CGGammaValue)i / (GAMMA_SAMPLES - 1);
}
/* called with gamma_lock held; NULL for a display that isn't there */
static gamma_table *gamma_for(CGDirectDisplayID d)
{
    for (size_t i = 0; i < gamma_count; i++)
        if (gammas[i].display == d)
            return &gammas[i];
    if (!CGDisplayIsActive(d))
        return NULL;
    gamma_table *n = realloc(gammas, (gamma_count + 1) * sizeof *gammas);
    if (!n)
        return NULL;
    gammas = n;
    gamma_table *g = &gammas[gamma_count++];
    g->display = d;
    gamma_identity(g);
    return g;
}

uint32_t CGDisplayGammaTableCapacity(CGDirectDisplayID d) { return CGDisplayIsActive(d) ? GAMMA_SAMPLES : 0; }

CGError CGSetDisplayTransferByTable(CGDirectDisplayID d, uint32_t size, const CGGammaValue *r, const CGGammaValue *g,
                                    const CGGammaValue *b)
{
    if (size > GAMMA_SAMPLES || (size && (!r || !g || !b)))
        return kCGErrorIllegalArgument;
    pthread_mutex_lock(&gamma_lock);
    gamma_table *t = gamma_for(d);
    if (t) {
        if (!size)
            gamma_identity(t);
        else {
            t->count = size;
            const CGGammaValue *in[3] = {r, g, b};
            for (int c = 0; c < 3; c++)
                for (uint32_t i = 0; i < size; i++)
                    t->t[c][i] = in[c][i] < 0 ? 0 : in[c][i] > 1 ? 1 : in[c][i];
        }
    }
    pthread_mutex_unlock(&gamma_lock);
    return t ? kCGErrorSuccess : kCGErrorIllegalArgument;
}
CGError CGSetDisplayTransferByByteTable(CGDirectDisplayID d, uint32_t size, const uint8_t *r, const uint8_t *g,
                                        const uint8_t *b)
{
    if (size > GAMMA_SAMPLES || (size && (!r || !g || !b)))
        return kCGErrorIllegalArgument;
    CGGammaValue f[3][GAMMA_SAMPLES];
    const uint8_t *in[3] = {r, g, b};
    for (int c = 0; c < 3; c++)
        for (uint32_t i = 0; i < size; i++)
            f[c][i] = in[c][i] / 255.0f;
    return CGSetDisplayTransferByTable(d, size, f[0], f[1], f[2]);
}
CGError CGGetDisplayTransferByTable(CGDirectDisplayID d, uint32_t capacity, CGGammaValue *r, CGGammaValue *g,
                                    CGGammaValue *b, uint32_t *count)
{
    pthread_mutex_lock(&gamma_lock);
    gamma_table *t = gamma_for(d);
    uint32_t n = 0;
    if (t) {
        n = MIN(capacity, t->count);
        CGGammaValue *out[3] = {r, g, b};
        for (int c = 0; c < 3; c++)
            if (out[c])
                memcpy(out[c], t->t[c], n * sizeof(CGGammaValue));
    }
    pthread_mutex_unlock(&gamma_lock);
    if (count)
        *count = n;
    return t ? kCGErrorSuccess : kCGErrorIllegalArgument;
}
/* the documented formula: value = min + (max - min) * pow(i, gamma) */
CGError CGSetDisplayTransferByFormula(CGDirectDisplayID d, CGGammaValue rmin, CGGammaValue rmax, CGGammaValue rg,
                                      CGGammaValue gmin, CGGammaValue gmax, CGGammaValue gg, CGGammaValue bmin,
                                      CGGammaValue bmax, CGGammaValue bg)
{
    CGGammaValue f[3][GAMMA_SAMPLES];
    CGGammaValue p[3][3] = {{rmin, rmax, rg}, {gmin, gmax, gg}, {bmin, bmax, bg}};
    for (int c = 0; c < 3; c++) {
        if (p[c][2] <= 0)
            return kCGErrorIllegalArgument;
        for (int i = 0; i < GAMMA_SAMPLES; i++)
            f[c][i] = p[c][0] + (p[c][1] - p[c][0]) * powf((float)i / (GAMMA_SAMPLES - 1), p[c][2]);
    }
    return CGSetDisplayTransferByTable(d, GAMMA_SAMPLES, f[0], f[1], f[2]);
}
/* the formula of a table: its ends and the gamma that best fits its middle */
CGError CGGetDisplayTransferByFormula(CGDirectDisplayID d, CGGammaValue *rmin, CGGammaValue *rmax, CGGammaValue *rg,
                                      CGGammaValue *gmin, CGGammaValue *gmax, CGGammaValue *gg, CGGammaValue *bmin,
                                      CGGammaValue *bmax, CGGammaValue *bg)
{
    CGGammaValue t[3][GAMMA_SAMPLES];
    uint32_t n = 0;
    CGError e = CGGetDisplayTransferByTable(d, GAMMA_SAMPLES, t[0], t[1], t[2], &n);
    if (e || n < 2)
        return e ? e : kCGErrorFailure;
    CGGammaValue *out[3][3] = {{rmin, rmax, rg}, {gmin, gmax, gg}, {bmin, bmax, bg}};
    for (int c = 0; c < 3; c++) {
        float lo = t[c][0], hi = t[c][n - 1], mid = t[c][(n - 1) / 2], x = (float)((n - 1) / 2) / (n - 1);
        float gamma = 1;
        if (hi > lo && mid > lo && mid < hi)
            gamma = logf((mid - lo) / (hi - lo)) / logf(x);
        if (out[c][0]) *out[c][0] = lo;
        if (out[c][1]) *out[c][1] = hi;
        if (out[c][2]) *out[c][2] = gamma;
    }
    return kCGErrorSuccess;
}
void CGDisplayRestoreColorSyncSettings(void)
{
    pthread_mutex_lock(&gamma_lock);
    for (size_t i = 0; i < gamma_count; i++)
        gamma_identity(&gammas[i]);
    pthread_mutex_unlock(&gamma_lock);
}
/* Grayscale and inverted colours stay off: asking for them changes nothing
 * (CGDisplayUsesForceToGray and CGDisplayUsesInvertedPolarity say so) */
void CGDisplayForceToGray(boolean_t on) {}
void CGDisplaySetInvertedPolarity(boolean_t on) {}

/* ---- display configuration ---------------------------------------------------------------
 * Wayfire arranges its outputs from its own settings, so a configuration is begun and
 * cancelled as on a Mac, but completing one that moves, mirrors or changes the mode of a
 * display is refused (kCGErrorIllegalArgument, Apple's answer for a change that can't be
 * made); one that asks for nothing completes. */
struct _CGDisplayConfigRef { int changes; };
CGError CGBeginDisplayConfiguration(CGDisplayConfigRef *config)
{
    if (!config)
        return kCGErrorIllegalArgument;
    *config = calloc(1, sizeof **config);
    return *config ? kCGErrorSuccess : kCGErrorFailure;
}
static CGError config_change(CGDisplayConfigRef c, CGDirectDisplayID d)
{
    if (!c || !CGDisplayIsActive(d))
        return kCGErrorIllegalArgument;
    c->changes++;
    return kCGErrorSuccess;
}
CGError CGConfigureDisplayOrigin(CGDisplayConfigRef c, CGDirectDisplayID d, int32_t x, int32_t y)
{
    CGRect b = CGDisplayBounds(d);
    if (c && CGDisplayIsActive(d) && b.origin.x == x && b.origin.y == y)
        return kCGErrorSuccess; /* where it already is */
    return config_change(c, d);
}
CGError CGConfigureDisplayMirrorOfDisplay(CGDisplayConfigRef c, CGDirectDisplayID d, CGDirectDisplayID master)
{
    if (c && CGDisplayIsActive(d) && master == kCGNullDirectDisplay)
        return kCGErrorSuccess; /* no mirroring, as now */
    return config_change(c, d);
}
CGError CGConfigureDisplayWithDisplayMode(CGDisplayConfigRef c, CGDirectDisplayID d, CGDisplayModeRef mode,
                                          CFDictionaryRef options)
{
    return config_change(c, d);
}
CGError CGConfigureDisplayStereoOperation(CGDisplayConfigRef c, CGDirectDisplayID d, boolean_t stereo,
                                          boolean_t forceBlueLine)
{
    if (c && CGDisplayIsActive(d) && !stereo)
        return kCGErrorSuccess;
    return config_change(c, d);
}
CGError CGCancelDisplayConfiguration(CGDisplayConfigRef c)
{
    if (!c)
        return kCGErrorIllegalArgument;
    free(c);
    return kCGErrorSuccess;
}
CGError CGCompleteDisplayConfiguration(CGDisplayConfigRef c, CGConfigureOption option)
{
    if (!c)
        return kCGErrorIllegalArgument;
    int changes = c->changes;
    free(c);
    return changes ? kCGErrorIllegalArgument : kCGErrorSuccess;
}
void CGRestorePermanentDisplayConfiguration(void) {}
io_service_t CGDisplayIOServicePort(CGDirectDisplayID d) { return 0; }

/* ---- Core Graphics' private display-mode calls --------------------------------------------
 * Not public API: Hammerspoon's screen module (its own open source, extensions/screen)
 * declares them and the record they fill, and lists a display's modes with them. Each
 * display has its one mode, numbered 0, filled in from CGDisplayCopyDisplayMode: its size in
 * points, 32 bits a pixel, its refresh rate and the backing scale as the density. Choosing a
 * mode other than 0 changes nothing. Only the bytes the caller says it has are written. */
typedef struct {
    uint32_t modeNumber, flags, width, height, depth;
    uint8_t unknown[170];
    uint16_t freq;
    uint8_t more_unknown[16];
    float density;
} ferry_cgs_display_mode;

void CGSGetNumberOfDisplayModes(CGDirectDisplayID d, int *n)
{
    if (n)
        *n = CGDisplayIsActive(d) ? 1 : 0;
}
void CGSGetCurrentDisplayMode(CGDirectDisplayID d, int *mode)
{
    if (mode)
        *mode = 0;
}
void CGSGetDisplayModeDescriptionOfLength(CGDirectDisplayID d, int idx, void *out, int length)
{
    if (!out || length <= 0)
        return;
    ferry_cgs_display_mode m;
    memset(&m, 0, sizeof m);
    CGDisplayModeRef mode = idx == 0 ? CGDisplayCopyDisplayMode(d) : NULL;
    if (mode) {
        m.width = (uint32_t)CGDisplayModeGetWidth(mode);
        m.height = (uint32_t)CGDisplayModeGetHeight(mode);
        m.depth = 32;
        m.freq = (uint16_t)(CGDisplayModeGetRefreshRate(mode) + 0.5);
        m.density = m.width ? (float)CGDisplayModeGetPixelWidth(mode) / m.width : 1;
        CGDisplayModeRelease(mode);
    }
    memcpy(out, &m, MIN((size_t)length, sizeof m));
}
void CGSConfigureDisplayMode(CGDisplayConfigRef c, CGDirectDisplayID d, int mode) {}
/* debugging switches of the window server (flashing redrawn areas and such): none */
int CGSSetDebugOptions(uint32_t options) { return 0; }

/* ---- brightness ---------------------------------------------------------------------------
 * DisplayServices' and CoreDisplay's private brightness calls, which Hammerspoon declares
 * (weakly) and calls: read from the computer's backlight in /sys/class/backlight, 0 to 1, and
 * set there when this user may write it. A display with no backlight (a desktop monitor)
 * answers an error, and CoreDisplay's call 1, full brightness. */
#include <dirent.h>
static BOOL backlight_paths(char *cur, char *max, size_t len)
{
    DIR *dir = opendir("/sys/class/backlight");
    if (!dir)
        return NO;
    struct dirent *e;
    BOOL found = NO;
    while (!found && (e = readdir(dir))) {
        if (e->d_name[0] == '.')
            continue;
        snprintf(cur, len, "/sys/class/backlight/%s/brightness", e->d_name);
        snprintf(max, len, "/sys/class/backlight/%s/max_brightness", e->d_name);
        found = access(max, R_OK) == 0;
    }
    closedir(dir);
    return found;
}
static long read_long(const char *path)
{
    FILE *f = fopen(path, "r");
    long v = -1;
    if (f) {
        if (fscanf(f, "%ld", &v) != 1)
            v = -1;
        fclose(f);
    }
    return v;
}
int DisplayServicesGetBrightness(CGDirectDisplayID d, float *brightness)
{
    char cur[512], max[512];
    if (!brightness || !CGDisplayIsMain(d) || !backlight_paths(cur, max, sizeof cur))
        return kCGErrorFailure;
    long c = read_long(cur), m = read_long(max);
    if (c < 0 || m <= 0)
        return kCGErrorFailure;
    *brightness = (float)c / m;
    return kCGErrorSuccess;
}
int DisplayServicesSetBrightness(CGDirectDisplayID d, float brightness)
{
    char cur[512], max[512];
    if (!CGDisplayIsMain(d) || !backlight_paths(cur, max, sizeof cur))
        return kCGErrorFailure;
    long m = read_long(max);
    FILE *f = m > 0 ? fopen(cur, "w") : NULL;
    if (!f)
        return kCGErrorFailure;
    brightness = brightness < 0 ? 0 : brightness > 1 ? 1 : brightness;
    fprintf(f, "%ld\n", (long)(brightness * m + 0.5));
    return fclose(f) == 0 ? kCGErrorSuccess : kCGErrorFailure;
}
double CoreDisplay_Display_GetUserBrightness(CGDirectDisplayID d)
{
    float b;
    return DisplayServicesGetBrightness(d, &b) == kCGErrorSuccess ? b : 1.0;
}
void CoreDisplay_Display_SetUserBrightness(CGDirectDisplayID d, double brightness)
{
    DisplayServicesSetBrightness(d, (float)brightness);
}
