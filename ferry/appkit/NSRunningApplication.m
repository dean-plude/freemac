/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's AppKit: NSRunningApplication and NSWorkspace's list of running
 * applications, written from Apple's public documentation. The current
 * application is this program, described by its main bundle and NSApp.
 * The others are the Ferry programs running for the same user: each
 * process whose program is Ferry itself, read from /proc. Its command
 * line names the Mac program or .app folder it runs (relative to its
 * working directory), and a program inside an .app's Contents/MacOS, or
 * the .app itself, gives the bundle, whose Info.plist gives the
 * identifier and name. Programs this system runs without Ferry aren't
 * listed. Terminating another program sends it SIGTERM, forcing it
 * SIGKILL; it can't be hidden or activated from here. The frontmost
 * application is this one while it is active. Otherwise, on freemac's
 * desktop, it is the app whose window Wayfire has focused (freemac 1.224,
 * Ferry 0.48.0): the Ferry program of that window's process, or, for a
 * program of this system's, one named by the window's Wayland app id (its
 * bundle identifier) and the app id's last part. Without Wayfire there is
 * none, as before. Built without ARC. */
#import "AInternal.h"
#import "AWayfire.h"
#include <fcntl.h>
#include <signal.h>
#include <sys/socket.h>
#include <sys/un.h>

@interface NSApplication (FerryLaunchState)
- (BOOL)_ferryFinishedLaunching; /* NSApplication.m */
@end

@implementation NSRunningApplication {
    pid_t _pid;
    NSURL *_bundleURL, *_executableURL;
    NSString *_identifier, *_name;
    NSDate *_launched;
    BOOL _current, _front, _native, _dock, _watched;
}

/* The whole of a /proc file, which reports no size of its own. */
static NSData *read_all(const char *path)
{
    int fd = open(path, O_RDONLY);
    if (fd < 0)
        return nil;
    NSMutableData *d = [NSMutableData data];
    char buf[4096];
    for (ssize_t n; (n = read(fd, buf, sizeof buf)) > 0;)
        [d appendBytes:buf length:(NSUInteger)n];
    close(fd);
    return d;
}
static NSData *proc_file(pid_t pid, const char *what)
{
    char path[64];
    snprintf(path, sizeof path, "/proc/%d/%s", (int)pid, what);
    return read_all(path);
}

static NSString *proc_link(pid_t pid, const char *what)
{
    char path[64], target[4096];
    if (pid)
        snprintf(path, sizeof path, "/proc/%d/%s", (int)pid, what);
    else
        snprintf(path, sizeof path, "/proc/self/%s", what);
    ssize_t n = readlink(path, target, sizeof target - 1);
    if (n <= 0)
        return nil;
    target[n] = 0;
    return [NSString stringWithUTF8String:target];
}

/* When a process started, from its start in clock ticks after boot. */
static NSDate *started(pid_t pid)
{
    NSData *stat = proc_file(pid, "stat");
    NSString *s = stat ? [[[NSString alloc] initWithData:stat encoding:NSUTF8StringEncoding] autorelease] : nil;
    NSRange close = [s rangeOfString:@")" options:NSBackwardsSearch];
    if (close.location == NSNotFound)
        return nil;
    NSArray *fields = [[s substringFromIndex:NSMaxRange(close)]
        componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSMutableArray *f = [NSMutableArray array];
    for (NSString *x in fields)
        if ([x length])
            [f addObject:x];
    if ([f count] < 20)
        return nil;
    long long ticks = [f[19] longLongValue];   /* the 22nd field, the state being the 3rd */
    NSString *all = [[[NSString alloc] initWithData:read_all("/proc/stat") ?: [NSData data]
                                           encoding:NSUTF8StringEncoding] autorelease];
    long long boot = 0;
    for (NSString *line in [all componentsSeparatedByString:@"\n"])
        if ([line hasPrefix:@"btime "])
            boot = [[line substringFromIndex:6] longLongValue];
    if (!boot)
        return nil;
    long hz = sysconf(_SC_CLK_TCK);
    if (hz <= 0)
        hz = 100;
    return [NSDate dateWithTimeIntervalSince1970:(double)boot + (double)ticks / hz];
}

static NSString *bundle_name(NSDictionary *info, NSString *fallback)
{
    NSString *n = info[@"CFBundleDisplayName"];
    if (![n isKindOfClass:[NSString class]] || ![n length])
        n = info[@"CFBundleName"];
    return [n isKindOfClass:[NSString class]] && [n length] ? n : fallback;
}

+ (NSRunningApplication *)currentApplication
{
    static NSRunningApplication *me;
    if (!me) {
        me = [[NSRunningApplication alloc] init];
        me->_pid = getpid();
        me->_current = YES;
        NSBundle *b = [NSBundle mainBundle];
        if ([[[b bundlePath] pathExtension] isEqual:@"app"])
            me->_bundleURL = [[b bundleURL] copy];
        NSString *exe = [b executablePath] ?: [[NSProcessInfo processInfo] arguments][0];
        if (exe)
            me->_executableURL = [[NSURL fileURLWithPath:exe] copy];
        me->_identifier = [[b bundleIdentifier] copy];
        me->_name = [bundle_name([b infoDictionary] ?: @{}, [[NSProcessInfo processInfo] processName]) copy];
        me->_launched = [(started(getpid()) ?: [NSDate date]) retain];
    }
    return me;
}

/* Another Ferry program, from its command line; nil for a process that
 * isn't one, or has gone. */
static NSRunningApplication *from_process(pid_t pid, NSString *ferry)
{
    if (pid == getpid())
        return [NSRunningApplication currentApplication];
    NSString *exe = proc_link(pid, "exe");
    if (!exe || !([exe isEqual:ferry] || [[exe lastPathComponent] isEqual:@"ferry"]))
        return nil;
    NSData *line = proc_file(pid, "cmdline");
    NSMutableArray *args = [NSMutableArray array];
    const char *p = [line bytes], *end = p + [line length];
    while (p < end) {
        size_t n = strnlen(p, (size_t)(end - p));
        NSString *a = [[[NSString alloc] initWithBytes:p length:n encoding:NSUTF8StringEncoding] autorelease];
        [args addObject:a ?: @""];
        p += n + 1;
    }
    NSUInteger i = 1;
    for (; i < [args count] && [args[i] hasPrefix:@"-"]; i++)
        if ([args[i] isEqual:@"--"]) {
            i++;
            break;
        }
    if (i >= [args count])
        return nil;
    NSString *program = args[i];
    if (![program isAbsolutePath]) {
        NSString *cwd = proc_link(pid, "cwd");
        if (!cwd)
            return nil;
        program = [cwd stringByAppendingPathComponent:program];
    }
    program = [program stringByStandardizingPath];
    NSString *bundle = nil;
    if ([[program pathExtension] isEqual:@"app"])
        bundle = program;
    else {
        NSArray *parts = [program pathComponents];
        NSUInteger n = [parts count];
        if (n >= 4 && [parts[n - 2] isEqual:@"MacOS"] && [parts[n - 3] isEqual:@"Contents"] &&
            [[parts[n - 4] pathExtension] isEqual:@"app"])
            bundle = [NSString pathWithComponents:[parts subarrayWithRange:NSMakeRange(0, n - 3)]];
    }
    NSRunningApplication *app = [[[NSRunningApplication alloc] init] autorelease];
    app->_pid = pid;
    NSDictionary *info = nil;
    if (bundle) {
        info = [NSDictionary dictionaryWithContentsOfFile:[bundle stringByAppendingPathComponent:@"Contents/Info.plist"]];
        app->_bundleURL = [[NSURL fileURLWithPath:bundle isDirectory:YES] copy];
        NSString *exeName = info[@"CFBundleExecutable"];
        if (bundle == program)
            program = [[bundle stringByAppendingPathComponent:@"Contents/MacOS"]
                stringByAppendingPathComponent:[exeName isKindOfClass:[NSString class]]
                                                   ? exeName
                                                   : [[bundle lastPathComponent] stringByDeletingPathExtension]];
        NSString *ident = info[@"CFBundleIdentifier"];
        if ([ident isKindOfClass:[NSString class]])
            app->_identifier = [ident copy];
    }
    app->_executableURL = [[NSURL fileURLWithPath:program] copy];
    NSString *fallback = bundle ? [[bundle lastPathComponent] stringByDeletingPathExtension] : [program lastPathComponent];
    app->_name = [bundle_name(info ?: @{}, fallback) copy];
    app->_launched = [started(pid) retain];
    return app;
}

static NSArray *native_apps(NSSet *known);
static NSRunningApplication *desktop_dock(void);
static NSArray *all_running(void)
{
    NSString *ferry = proc_link(0, "exe");
    NSMutableArray *out = [NSMutableArray arrayWithObject:[NSRunningApplication currentApplication]];
    NSArray *entries = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:@"/proc" error:NULL];
    NSMutableArray *pids = [NSMutableArray array];
    for (NSString *e in entries) {
        int pid = [e intValue];
        if (pid > 0 && [[NSString stringWithFormat:@"%d", pid] isEqual:e] && pid != getpid())
            [pids addObject:@(pid)];
    }
    [pids sortUsingSelector:@selector(compare:)];
    NSMutableSet *known = [NSMutableSet setWithObject:@(getpid())];
    for (NSNumber *n in pids) {
        NSRunningApplication *a = from_process([n intValue], ferry);
        if (a) {
            [out addObject:a];
            [known addObject:n];
        }
    }
    [out addObjectsFromArray:native_apps(known)];
    NSRunningApplication *dock = desktop_dock();
    if (dock && ![known containsObject:@(dock->_pid)])
        [out addObject:dock];
    return out;
}

/* ---- the desktop as the Dock (freemac 1.274) ----------------------------------------
 *
 * On a Mac the Dock is a running application (com.apple.dock) that also
 * shows Mission Control and the Spaces; window managers such as
 * Hammerspoon find Spaces through it and stop if it isn't running. On
 * freemac the desktop itself, the Wayfire compositor, does that job, so it
 * is listed under that identifier as "Dock", with a small bundle of its own
 * that Ferry writes, holding the wording of its Spaces' buttons. */

static pid_t compositor_pid(void)
{
    NSString *path = AWayfireSocketPath();
    if (![path length])
        return 0;
    struct sockaddr_un addr = {.sun_family = AF_UNIX};
    if ([path lengthOfBytesUsingEncoding:NSUTF8StringEncoding] >= sizeof addr.sun_path)
        return 0;
    strcpy(addr.sun_path, [path fileSystemRepresentation]);
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0)
        return 0;
    pid_t pid = 0;
    if (connect(fd, (struct sockaddr *)&addr, sizeof addr) == 0) {
        socklen_t len = sizeof pid;
        if (getsockopt(fd, 0 /* SOL_LOCAL */, 2 /* LOCAL_PEERPID */, &pid, &len) != 0)
            pid = 0;
    }
    close(fd);
    return pid;
}

static NSURL *dock_bundle(void)
{
    const char *cache = getenv("XDG_CACHE_HOME");
    NSString *base = cache && *cache ? @(cache) : [NSHomeDirectory() stringByAppendingPathComponent:@".cache"];
    NSString *app = [base stringByAppendingPathComponent:@"ferry/Dock.app"];
    NSString *strings = [app stringByAppendingPathComponent:@"Contents/Resources/en.lproj/Accessibility.strings"];
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:strings]) {
        [fm createDirectoryAtPath:[strings stringByDeletingLastPathComponent] withIntermediateDirectories:YES
                       attributes:nil error:NULL];
        [@{
            @"CFBundleIdentifier" : @"com.apple.dock",
            @"CFBundleName" : @"Dock",
            @"CFBundlePackageType" : @"APPL",
        } writeToFile:[app stringByAppendingPathComponent:@"Contents/Info.plist"] atomically:YES];
        /* Ferry's own wording for a Space's button in Mission Control */
        [@{
            @"AXExitToDesktop" : @"Go to %@",
            @"AXExitToFullscreenDesktop" : @"Go to full screen %@",
        } writeToFile:strings atomically:YES];
    }
    return [fm fileExistsAtPath:strings] ? [NSURL fileURLWithPath:app isDirectory:YES] : nil;
}

static NSRunningApplication *desktop_dock(void)
{
    pid_t pid = AWayfireAvailable() ? compositor_pid() : 0;
    NSURL *bundle = pid > 0 ? dock_bundle() : nil;
    if (!bundle)
        return nil;
    NSRunningApplication *app = [[[NSRunningApplication alloc] init] autorelease];
    app->_pid = pid;
    app->_identifier = [@"com.apple.dock" copy];
    app->_name = [@"Dock" copy];
    app->_bundleURL = [bundle retain];
    NSString *exe = proc_link(pid, "exe");
    if (exe)
        app->_executableURL = [[NSURL fileURLWithPath:exe] copy];
    app->_launched = [started(pid) retain];
    app->_dock = YES;
    return app;
}

/* A key of a desktop file's entry (its Name: org.gnome.Nautilus is
 * "Files"; its Icon), by the app id Wayfire reports, from the folders the
 * desktop's launcher reads. */
static NSString *desktop_value(NSString *appID, NSString *key)
{
    if (![appID length] || [appID containsString:@"/"])
        return nil;
    NSString *prefix = [key stringByAppendingString:@"="];
    NSMutableArray *dirs = [NSMutableArray array];
    const char *home = getenv("XDG_DATA_HOME");
    [dirs addObject:home && *home ? @(home) : [NSHomeDirectory() stringByAppendingPathComponent:@".local/share"]];
    const char *data = getenv("XDG_DATA_DIRS");
    [dirs addObjectsFromArray:[(data && *data ? @(data) : @"/usr/local/share:/usr/share") componentsSeparatedByString:@":"]];
    for (NSString *dir in dirs) {
        NSString *file = [NSString stringWithFormat:@"%@/applications/%@.desktop", dir, appID];
        NSString *text = [NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:NULL];
        BOOL entry = NO;
        for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
            if ([line hasPrefix:@"["])
                entry = [line hasPrefix:@"[Desktop Entry]"];
            else if (entry && [line hasPrefix:prefix])
                return [line substringFromIndex:[prefix length]];
        }
    }
    return nil;
}
static NSString *desktop_name(NSString *appID) { return desktop_value(appID, @"Name"); }

/* A program that isn't one of Ferry's but has a window on freemac's
 * desktop (Files, Terminal, a Linux browser), as Wayfire tells of it: it
 * is a running application as on a Mac, named by its desktop file or its
 * app id (freemac 1.274). */
static NSRunningApplication *native_app(pid_t pid, NSDictionary *info)
{
    NSString *appID = [info[@"app-id"] isKindOfClass:[NSString class]] ? info[@"app-id"] : nil;
    if (![appID length] && pid <= 0)
        return nil;
    NSRunningApplication *app = [[[NSRunningApplication alloc] init] autorelease];
    app->_pid = pid > 0 ? pid : -1;
    app->_identifier = [appID copy];
    app->_native = YES;
    NSString *name = desktop_name(appID) ?: [[appID componentsSeparatedByString:@"."] lastObject];
    app->_name = [([name length] ? name : [info[@"title"] description]) copy];
    NSString *exe = pid > 0 ? proc_link(pid, "exe") : nil;
    if (exe)
        app->_executableURL = [[NSURL fileURLWithPath:exe] copy];
    app->_launched = [(pid > 0 ? started(pid) : nil) retain];
    return app;
}

/* A window of an app's own in Wayfire's list: its role (its type before
 * Wayfire 0.9) is toplevel, and it is mapped (said at the top, or in its
 * state from 0.9); freemac 1.299, where Wayfire's newer list hid every
 * Linux app from AltTab. */
static BOOL is_app_window(id v)
{
    if (![v isKindOfClass:[NSDictionary class]])
        return NO;
    id kind = v[@"role"] ?: v[@"type"];
    if (![kind isEqual:@"toplevel"])
        return NO;
    id state = v[@"state"];
    id mapped = v[@"mapped"] ?: ([state isKindOfClass:[NSDictionary class]] ? state[@"mapped"] : nil);
    return ![mapped isKindOfClass:[NSNumber class]] || [mapped boolValue];
}

/* Wayfire's windows' processes, by view id */
static NSDictionary *view_pids(void)
{
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    id pids = AWayfireCall(@"strata/view-pids", nil);
    id views = [pids isKindOfClass:[NSDictionary class]] ? pids[@"views"] : nil;
    for (id v in [views isKindOfClass:[NSArray class]] ? views : @[])
        if ([v isKindOfClass:[NSDictionary class]] && v[@"id"] && [v[@"pid"] intValue] > 0)
            out[@([v[@"id"] longLongValue])] = @([v[@"pid"] intValue]);
    return out;
}

/* A process's windows on the desktop, the one focused last first. */
static NSArray *views_of(pid_t pid)
{
    if (pid <= 0 || !AWayfireAvailable())
        return @[];
    NSDictionary *pids = view_pids();
    id list = AWayfireCall(@"window-rules/list-views", nil);
    NSMutableArray *mine = [NSMutableArray array];
    for (id v in [list isKindOfClass:[NSArray class]] ? list : @[])
        if (is_app_window(v) && [pids[@([v[@"id"] longLongValue])] intValue] == pid)
            [mine addObject:v];
    [mine sortUsingComparator:^NSComparisonResult(id a, id b) {
        double ta = [a[@"last-focus-timestamp"] doubleValue], tb = [b[@"last-focus-timestamp"] doubleValue];
        return ta > tb ? NSOrderedAscending : ta < tb ? NSOrderedDescending : NSOrderedSame;
    }];
    return mine;
}

/* The programs with a window of their own on the desktop that aren't
 * Ferry's, one each, in the order of their first window. */
static NSArray *native_apps(NSSet *known)
{
    if (!AWayfireAvailable())
        return @[];
    id list = AWayfireCall(@"window-rules/list-views", nil);
    NSDictionary *pids = view_pids();
    NSString *ferry = proc_link(0, "exe");
    NSMutableArray *out = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet setWithSet:known];
    for (id v in [list isKindOfClass:[NSArray class]] ? list : @[]) {
        if (!is_app_window(v))
            continue;
        NSNumber *pid = pids[@([v[@"id"] longLongValue])];
        if (!pid || [seen containsObject:pid] || from_process([pid intValue], ferry))
            continue;
        [seen addObject:pid];
        NSRunningApplication *app = native_app([pid intValue], v);
        if (app)
            [out addObject:app];
    }
    return out;
}

/* The app whose window Wayfire has focused, or nil (no Wayfire, or nothing
 * focused). */
static NSRunningApplication *wayfire_frontmost(void)
{
    if (!AWayfireAvailable())
        return nil;
    id reply = AWayfireCall(@"window-rules/get-focused-view", nil);
    NSDictionary *info = [reply isKindOfClass:[NSDictionary class]] ? reply[@"info"] : nil;
    if (![info isKindOfClass:[NSDictionary class]] || !info[@"id"])
        return nil;
    pid_t pid = [view_pids()[@([info[@"id"] longLongValue])] intValue];
    if (pid == getpid())
        return [NSRunningApplication currentApplication];
    NSRunningApplication *app = pid > 0 ? from_process(pid, proc_link(0, "exe")) : nil;
    if (!app)
        app = native_app(pid, info);
    if (app)
        app->_front = YES;
    return app;
}

+ (instancetype)runningApplicationWithProcessIdentifier:(pid_t)pid
{
    if (pid <= 0)
        return nil;
    NSRunningApplication *app = from_process(pid, proc_link(0, "exe"));
    if (app)
        return app;
    for (NSRunningApplication *a in native_apps([NSSet set]))
        if (a->_pid == pid)
            return a;
    NSRunningApplication *dock = desktop_dock();
    return dock && dock->_pid == pid ? dock : nil;
}
+ (NSArray *)runningApplicationsWithBundleIdentifier:(NSString *)identifier
{
    NSMutableArray *out = [NSMutableArray array];
    for (NSRunningApplication *a in all_running())
        if (identifier && [a->_identifier isEqual:identifier])
            [out addObject:a];
    return out;
}
+ (void)terminateAutomaticallyTerminableApplications {}

- (void)dealloc
{
    [_bundleURL release];
    [_executableURL release];
    [_identifier release];
    [_name release];
    [_launched release];
    [super dealloc];
}
- (BOOL)isEqual:(id)other
{
    return [other isKindOfClass:[NSRunningApplication class]] && ((NSRunningApplication *)other)->_pid == _pid;
}
- (NSUInteger)hash { return (NSUInteger)_pid; }
- (NSString *)description
{
    return [NSString stringWithFormat:@"<NSRunningApplication: %p (%@ - %d)>", self, _identifier ?: _name, (int)_pid];
}

- (pid_t)processIdentifier { return _pid; }
- (NSString *)bundleIdentifier { return _identifier; }
- (NSString *)localizedName { return _name; }
- (NSURL *)bundleURL { return _bundleURL; }
- (NSURL *)executableURL { return _executableURL; }
- (NSDate *)launchDate { return _launched; }
- (NSInteger)executableArchitecture { return 0x01000007; /* NSBundleExecutableArchitectureX86_64 */ }
- (NSImage *)icon
{
    if (_native && [_identifier length]) {
        /* a Linux app's own icon, as the dock shows it: its desktop file's,
         * from the icon theme (freemac 1.299: AltTab showed a blank page
         * for each) */
        NSString *name = desktop_value(_identifier, @"Icon") ?: _identifier;
        NSImage *image = [name isAbsolutePath] ? [[[NSImage alloc] initWithContentsOfFile:name] autorelease]
                                               : AThemeIconSized(@[ name, [name lowercaseString] ], 256);
        if (image)
            return image;
    }
    NSString *path = [(_bundleURL ?: _executableURL) path];
    return path ? [[NSWorkspace sharedWorkspace] iconForFile:path] : nil;
}
- (BOOL)isTerminated
{
    if (_current)
        return NO;
    return kill(_pid, 0) != 0 && errno == ESRCH;
}
/* Observing another program's terminated (or isTerminated) key: it is
 * watched, and its observers are told when it ends, as an updater waits
 * for the app it replaces to quit (Sparkle's progress agent; freemac
 * 1.289). */
- (void)addObserver:(NSObject *)observer forKeyPath:(NSString *)keyPath options:(NSKeyValueObservingOptions)options
            context:(void *)context
{
    [super addObserver:observer forKeyPath:keyPath options:options context:context];
    if (_current || !([keyPath isEqualToString:@"terminated"] || [keyPath isEqualToString:@"isTerminated"]))
        return;
    @synchronized(self) {
        if (_watched)
            return;
        _watched = YES;
    }
    dispatch_source_t t = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(t, dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC), 250 * NSEC_PER_MSEC,
                              50 * NSEC_PER_MSEC);
    [self retain];
    dispatch_source_set_event_handler(t, ^{
        if (![self isTerminated])
            return;
        dispatch_source_cancel(t);
        [self willChangeValueForKey:@"terminated"];
        [self willChangeValueForKey:@"isTerminated"];
        [self didChangeValueForKey:@"isTerminated"];
        [self didChangeValueForKey:@"terminated"];
        dispatch_release(t);
        [self release];
    });
    dispatch_resume(t);
}
/* This app has finished launching once its NSApplication has, as on a Mac:
 * GLFW runs the app only when it hasn't, and builds its menu bar as it
 * finishes launching (ImHex, freemac 1.381). Other apps were already
 * running when they were listed. */
- (BOOL)isFinishedLaunching
{
    if (_current && NSApp && [NSApp respondsToSelector:@selector(_ferryFinishedLaunching)])
        return [NSApp _ferryFinishedLaunching];
    return YES;
}
- (BOOL)isHidden { return NO; }
- (BOOL)isActive { return _current ? [NSApp isActive] : _front; }
- (BOOL)ownsMenuBar { return [self isActive]; }
- (NSApplicationActivationPolicy)activationPolicy
{
    if (_current)
        return NSApp ? [NSApp activationPolicy] : NSApplicationActivationPolicyProhibited;
    if (_dock)
        return NSApplicationActivationPolicyAccessory;
    return _bundleURL || _native ? NSApplicationActivationPolicyRegular : NSApplicationActivationPolicyProhibited;
}

/* Another program is hidden by minimizing its windows, and shown again by
 * bringing them back, through Wayfire (freemac 1.274). */
static BOOL minimize_all(pid_t pid, BOOL on)
{
    BOOL any = NO;
    for (NSDictionary *v in views_of(pid))
        if (!AWayfireError(AWayfireCall(@"wm-actions/set-minimized", @{@"view_id" : v[@"id"], @"state" : @(on)})))
            any = YES;
    return any;
}
- (BOOL)hide
{
    if (_dock)
        return NO;
    if (!_current)
        return minimize_all(_pid, YES);
    if (!NSApp)
        return NO;
    [NSApp hide:nil];
    return YES;
}
- (BOOL)unhide
{
    if (!_current)
        return minimize_all(_pid, NO);
    if (!NSApp)
        return NO;
    [NSApp unhide:nil];
    return YES;
}
- (BOOL)activateWithOptions:(NSApplicationActivationOptions)options
{
    /* another program: its window focused last comes forward (freemac 1.274) */
    if (_dock)
        return NO;
    if (!_current) {
        NSArray *views = views_of(_pid);
        if (![views count])
            return NO;
        if ([views[0][@"minimized"] boolValue])
            AWayfireCall(@"wm-actions/set-minimized", @{@"view_id" : views[0][@"id"], @"state" : @NO});
        return AWayfireError(AWayfireCall(@"window-rules/focus-view", @{@"id" : views[0][@"id"]})) == nil;
    }
    if (!NSApp)
        return NO;
    [NSApp activateIgnoringOtherApps:(options & NSApplicationActivateIgnoringOtherApps) != 0];
    return YES;
}
- (BOOL)terminate
{
    if (_current) {
        [NSApp performSelector:@selector(terminate:) withObject:nil afterDelay:0];
        return NSApp != nil;
    }
    /* the desktop standing in for the Dock isn't ended from here */
    if (_dock)
        return NO;
    return kill(_pid, SIGTERM) == 0;
}
- (BOOL)forceTerminate
{
    if (_current || _dock)
        return NO;
    return kill(_pid, SIGKILL) == 0;
}
@end

@implementation NSWorkspace (NSRunningApplications)
- (NSArray *)runningApplications { return all_running(); }
- (NSRunningApplication *)frontmostApplication
{
    if ([NSApp isActive])
        return [NSRunningApplication currentApplication];
    return wayfire_frontmost();
}
- (NSRunningApplication *)menuBarOwningApplication { return [self frontmostApplication]; }
@end
