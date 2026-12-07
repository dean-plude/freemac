/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's Foundation: NSProcessInfo, NSBundle, NSUserDefaults and
 * NSFileManager. These map a Mac app's view of the system onto freemac:
 * bundles are read from the .app folder the program sits in, preferences
 * are kept as XML property lists under ~/.config/ferry/preferences, and the
 * Mac's standard folders become their usual Linux places. */
#import "FInternal.h"
#include <copyfile.h>
#include <dirent.h>
#include <errno.h>
#include <limits.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <objc/runtime.h>

int *_NSGetArgc(void);
char ***_NSGetArgv(void);
char ***_NSGetEnviron(void);
int _NSGetExecutablePath(char *buf, uint32_t *size);
NSString *FUserFolder(NSSearchPathDirectory dir);

NSString *const NSFileSize = @"NSFileSize";
NSString *const NSFileType = @"NSFileType";
NSString *const NSFileModificationDate = @"NSFileModificationDate";
NSString *const NSFilePosixPermissions = @"NSFilePosixPermissions";
NSString *const NSFileTypeDirectory = @"NSFileTypeDirectory";
NSString *const NSFileTypeRegular = @"NSFileTypeRegular";
NSString *const NSFileTypeSymbolicLink = @"NSFileTypeSymbolicLink";
/* a file's classic type and creator codes: kept in the attributes asked for
 * and given, though no Linux file system holds them (Skim, freemac 1.NEXT) */
NSString *const NSFileHFSCreatorCode = @"NSFileHFSCreatorCode";
NSString *const NSFileHFSTypeCode = @"NSFileHFSTypeCode";
/* Foundation's version as a number, newer than every 10.x one apps compare it with */
double NSFoundationVersionNumber = 2048.0;

/* ---- NSProcessInfo --------------------------------------------------------------------- */

const char *ferry_macos_version(const char **build); /* src/sysversion.c */

/* "14.7" as numbers, and the build ("23H124"). */
static NSOperatingSystemVersion FSystemVersion(const char **build)
{
    NSOperatingSystemVersion v = {0, 0, 0};
    const char *s = ferry_macos_version(build);
    char *end;
    v.majorVersion = strtol(s, &end, 10);
    if (*end == '.')
        v.minorVersion = strtol(end + 1, &end, 10);
    if (*end == '.')
        v.patchVersion = strtol(end + 1, &end, 10);
    return v;
}

@implementation NSProcessInfo {
    NSString *_name;
}
+ (NSProcessInfo *)processInfo
{
    static NSProcessInfo *shared;
    static dispatch_once_t shared_once;
    dispatch_once(&shared_once, ^{
      shared = [[NSProcessInfo alloc] init];
    });
    return shared;
}
- (NSArray *)arguments
{
    int argc = *_NSGetArgc();
    char **argv = *_NSGetArgv();
    NSMutableArray *a = [NSMutableArray array];
    /* an argument the program has since taken out (Firefox's helpers clear
     * the ones they read) is left out: a Mac's list was copied at start */
    for (int i = 0; i < argc && argv; i++)
        if (argv[i])
            [a addObject:[NSString stringWithUTF8String:argv[i]]];
    return a;
}
- (NSDictionary *)environment
{
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (char **e = *_NSGetEnviron(); e && *e; e++) {
        const char *eq = strchr(*e, '=');
        if (eq)
            [d setObject:[NSString stringWithUTF8String:eq + 1] forKey:FStringFromUTF8(*e, eq - *e)];
    }
    return d;
}
- (NSString *)processName
{
    if (!_name) {
        char **argv = *_NSGetArgv();
        _name = [[[NSString stringWithUTF8String:argv && argv[0] ? argv[0] : "program"] lastPathComponent] copy];
    }
    return _name;
}
- (void)setProcessName:(NSString *)name
{
    id wasName = _name;
    _name = [name copy];
    [wasName release];
}
- (int)processIdentifier { return getpid(); }
- (NSString *)hostName
{
    char buf[256] = "localhost";
    gethostname(buf, sizeof buf - 1);
    return [NSString stringWithUTF8String:buf];
}
- (NSString *)globallyUniqueString
{
    unsigned char b[16];
    arc4random_buf(b, sizeof b);
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    return [NSString stringWithFormat:@"%02X%02X%02X%02X-%02X%02X-%02X%02X-%02X%02X-%02X%02X%02X%02X%02X%02X", b[0],
                                      b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13],
                                      b[14], b[15]];
}
/* The processor and memory figures are sysctl's (src/sysctl.c), so the two
 * always agree, as on a Mac. */
static uint64_t FSysctlNumber(const char *name)
{
    uint64_t v = 0;
    size_t len = sizeof v;
    if (sysctlbyname(name, &v, &len, NULL, 0) != 0)
        return 0;
    return len == sizeof(uint32_t) ? (uint32_t)v : v;
}
- (NSUInteger)processorCount { return (NSUInteger)FSysctlNumber("hw.ncpu"); }
- (NSUInteger)activeProcessorCount { return (NSUInteger)FSysctlNumber("hw.activecpu"); }
- (unsigned long long)physicalMemory { return FSysctlNumber("hw.memsize"); }
- (NSTimeInterval)systemUptime
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec / 1e9;
}
/* The version comes from Ferry itself (src/sysversion.c), which answers
 * uname and serves the Mac's version file from the same numbers. */
- (NSOperatingSystemVersion)operatingSystemVersion { return FSystemVersion(NULL); }
- (BOOL)isOperatingSystemAtLeastVersion:(NSOperatingSystemVersion)v
{
    NSOperatingSystemVersion me = FSystemVersion(NULL);
    if (me.majorVersion != v.majorVersion)
        return me.majorVersion > v.majorVersion;
    if (me.minorVersion != v.minorVersion)
        return me.minorVersion > v.minorVersion;
    return me.patchVersion >= v.patchVersion;
}
- (NSString *)operatingSystemVersionString
{
    const char *build;
    NSOperatingSystemVersion v = FSystemVersion(&build);
    if (v.patchVersion)
        return [NSString stringWithFormat:@"Version %ld.%ld.%ld (Build %s)", (long)v.majorVersion,
                                          (long)v.minorVersion, (long)v.patchVersion, build];
    return [NSString stringWithFormat:@"Version %ld.%ld (Build %s)", (long)v.majorVersion, (long)v.minorVersion,
                                      build];
}
@end

/* ---- Gestalt ------------------------------------------------------------------------------
 * The one Carbon (CoreServices) call that is still about the system's
 * version, served from here, next to NSProcessInfo, so that it answers the
 * same; the loader serves CoreServices from Foundation's file, and Carbon's
 * link stub lists it too. Written from Apple's documentation of the
 * selectors. */

/* The selectors come from CoreServices.h, which Foundation.h includes. */
F_EXPORT OSErr Gestalt(OSType selector, SInt32 *response)
{
    NSOperatingSystemVersion v = FSystemVersion(NULL);
    int32_t value;
    switch (selector) {
    case gestaltSystemVersionMajor: value = (int32_t)v.majorVersion; break;
    case gestaltSystemVersionMinor: value = (int32_t)v.minorVersion; break;
    case gestaltSystemVersionBugFix: value = (int32_t)v.patchVersion; break;
    case gestaltSystemVersion: {
        /* binary-coded decimal, 0xMMmb, with a minor or bug fix number above
         * 9 shown as 9, as documented */
        int major = (int)(v.majorVersion % 100), minor = v.minorVersion > 9 ? 9 : (int)v.minorVersion,
            fix = v.patchVersion > 9 ? 9 : (int)v.patchVersion;
        value = (major / 10) << 12 | (major % 10) << 8 | minor << 4 | fix;
        break;
    }
    default: return gestaltUndefSelectorErr;
    }
    if (response)
        *response = value;
    return 0;
}

/* ---- Multiprocessing Services ---------------------------------------------------------------
 * The two counts of processors that Carbon-era code asks for (Qt 4's
 * QThread::idealThreadCount, Natron): how many there are, and how many the
 * system will run threads on. Both are the online processors here. */
F_EXPORT unsigned long MPProcessors(void)
{
    long n = sysconf(_SC_NPROCESSORS_ONLN);
    return n > 0 ? (unsigned long)n : 1;
}

F_EXPORT unsigned long MPProcessorsScheduled(void) { return MPProcessors(); }

/* ---- NSBundle ---------------------------------------------------------------------------- */

static NSArray *preferred_languages(void)
{
    NSMutableArray *langs = [NSMutableArray array];
    const char *vars[] = {"LC_ALL", "LC_MESSAGES", "LANG"};
    for (int i = 0; i < 3; i++) {
        const char *v = getenv(vars[i]);
        if (v && *v && strcmp(v, "C") && strcmp(v, "POSIX")) {
            NSString *s = [NSString stringWithUTF8String:v];
            s = [[s componentsSeparatedByString:@"."] objectAtIndex:0];
            [langs addObject:s];
            NSString *base = [[s componentsSeparatedByString:@"_"] objectAtIndex:0];
            if (![base isEqualToString:s])
                [langs addObject:base];
            break;
        }
    }
    [langs addObjectsFromArray:[NSArray arrayWithObjects:@"en", @"English", @"Base", nil]];
    return langs;
}

void *ferry_dl_first_class(void *handle); /* src/dyld.c */

/* A file's path with links resolved, to tell whether two paths are one file. */
static NSString *FResolvedPath(NSString *path)
{
    char real[4096];
    if (!path || !realpath([path fileSystemRepresentation], real))
        return path;
    return [NSString stringWithUTF8String:real];
}

/* Bundles are made once for each folder and kept, as on a Mac, so the same
 * path always gives the same bundle and what it has loaded. */
static NSMutableDictionary *bundles_by_path;

@implementation NSBundle {
    NSString *_path, *_resources, *_executable, *_plugins;
    NSDictionary *_info;
    NSMutableDictionary *_tables;
    void *_handle;
    BOOL _main;
}
+ (NSBundle *)mainBundle
{
    static NSBundle *main;
    static dispatch_once_t main_once;
    dispatch_once(&main_once, ^{
        char buf[4096];
        uint32_t size = sizeof buf;
        NSString *exe = nil;
        if (_NSGetExecutablePath(buf, &size) == 0) {
            char real[4096];
            exe = [NSString stringWithUTF8String:realpath(buf, real) ? real : buf];
        }
        NSString *dir = [exe stringByDeletingLastPathComponent];
        NSString *path = dir;
        if ([[dir lastPathComponent] isEqualToString:@"MacOS"] &&
            [[[dir stringByDeletingLastPathComponent] lastPathComponent] isEqualToString:@"Contents"])
            path = [[dir stringByDeletingLastPathComponent] stringByDeletingLastPathComponent];
        main = [[NSBundle alloc] initWithPath:path];
        if (main && !main->_executable)
            main->_executable = [exe copy];
        if (main)
            main->_main = YES;
    });
    return main;
}
+ (NSBundle *)bundleWithPath:(NSString *)path { return [[[self alloc] initWithPath:path] autorelease]; }
+ (NSBundle *)bundleWithURL:(NSURL *)url { return [[[self alloc] initWithURL:url] autorelease]; }
/* The bundle whose program defines the class: the image the class came
 * from, when that image is a bundle's program and the bundle has an
 * Info.plist. Classes of the program itself, and of libraries and of Ferry's
 * own frameworks (which have no Info.plist), give the main bundle. */
/* The bundle whose program is this image: its nearest folder with an
 * extension, when that folder is a bundle with an Info.plist naming the
 * image as its program; nil for any other image. */
static NSBundle *bundle_of_image(const char *image)
{
    NSString *exe = FResolvedPath([NSString stringWithUTF8String:image]);
    for (NSString *dir = [exe stringByDeletingLastPathComponent]; [dir length] > 1;
         dir = [dir stringByDeletingLastPathComponent]) {
        if (![[dir pathExtension] length])
            continue;
        NSBundle *b = [NSBundle bundleWithPath:dir];
        if (b && b->_info && [exe isEqualToString:FResolvedPath(b->_executable)])
            return b;
        break;
    }
    return nil;
}
+ (NSBundle *)bundleForClass:(Class)cls
{
    NSBundle *main = [self mainBundle];
    /* an object passed in place of its class means its class's bundle
     * (freemac 1.NEXT, for TextMate) */
    if (cls && !object_isClass((id)cls))
        cls = object_getClass((id)cls);
    const char *image = cls ? class_getImageName(cls) : NULL;
    if (!image)
        return main;
    NSString *exe = FResolvedPath([NSString stringWithUTF8String:image]);
    if ([exe isEqualToString:FResolvedPath([main executablePath])])
        return main;
    return bundle_of_image(image) ?: main;
}
/* The bundles of the loaded images: the frameworks' and the loaded
 * bundles' (freemac 1.224). */
static NSArray *loaded_bundles(BOOL frameworks)
{
    NSMutableArray *out = [NSMutableArray array];
    uint32_t n = _dyld_image_count();
    for (uint32_t i = 0; i < n; i++) {
        const char *image = _dyld_get_image_name(i);
        NSBundle *b = image ? bundle_of_image(image) : nil;
        if (b && b != [NSBundle mainBundle] && ![out containsObject:b] &&
            [[[b bundlePath] pathExtension] isEqualToString:@"framework"] == frameworks)
            [out addObject:b];
    }
    return out;
}
/* Frameworks a Mac has as their own, whose calls Ferry keeps inside another
 * of its frameworks: HIToolbox (Carbon's keyboard layouts and the rest) is
 * in AppKit. GLFW, in kitty, opens com.apple.HIToolbox for its keyboard
 * calls. Such a bundle answers with the host's library. CoreServices and
 * LaunchServices answer too: Eclipse's SWT finds UCKeyTranslate through
 * com.apple.CoreServices, and CFBundleGetFunctionPointerForName looks past
 * the host for a call a Mac's umbrella framework would carry (freemac
 * 1.NEXT, DBeaver's shortcut keys). */
/* freemac 1.NEXT: a synthesized framework bundle's info dictionary. Apps read
   a system framework's version from it: wry (Tauri's web view) asks WebKit
   for its CFBundleVersion and, with none, says no web view is installed. So
   each carries the system's version, and WebKit a WebKit-style build number
   of the kind macOS 14 ships. */
static NSDictionary *framework_info(NSString *identifier, NSString *executable, NSString *name)
{
    NSString *version = [NSString stringWithUTF8String:ferry_macos_version(NULL)];
    if ([identifier isEqualToString:@"com.apple.WebKit"])
        version = @"19618.3.11";
    return [@{
        @"CFBundleIdentifier" : identifier,
        @"CFBundleExecutable" : executable,
        @"CFBundleName" : name,
        @"CFBundlePackageType" : @"FMWK",
        @"CFBundleVersion" : version,
        @"CFBundleShortVersionString" : version
    } retain];
}

static NSBundle *hosted_framework_bundle(NSString *identifier, NSString *name)
{
    static NSString *const hosted[][2] = {{@"HIToolbox", @"AppKit"},          {@"Carbon", @"AppKit"},
                                          {@"CoreServices", @"Foundation"},   {@"LaunchServices", @"Foundation"},
                                          {@"CarbonCore", @"Foundation"},     {@"CoreFoundation", @"Foundation"},
                                          {@"ApplicationServices", @"CoreGraphics"}};
    NSString *host = nil;
    for (size_t i = 0; i < sizeof hosted / sizeof hosted[0]; i++)
        if ([name caseInsensitiveCompare:hosted[i][0]] == NSOrderedSame) {
            name = hosted[i][0];
            host = hosted[i][1];
        }
    if (!host)
        return nil;
    static NSMutableDictionary *made;
    @synchronized([NSBundle class]) {
        NSBundle *known = [made objectForKey:name];
        if (known)
            return known;
    }
    uint32_t n = _dyld_image_count();
    for (uint32_t i = 0; i < n; i++) {
        const char *image = _dyld_get_image_name(i);
        if (!image)
            continue;
        NSString *exe = [NSString stringWithUTF8String:image];
        NSString *dir = [exe stringByDeletingLastPathComponent];
        if (![[dir pathExtension] isEqualToString:@"framework"] || ![[exe lastPathComponent] isEqualToString:host])
            continue;
        NSBundle *b = [NSBundle alloc];
        b->_path = [[[dir stringByDeletingLastPathComponent]
            stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"framework"]] copy];
        b->_executable = [exe copy];
        b->_resources = [b->_path copy];
        b->_plugins = [[b->_path stringByAppendingPathComponent:@"PlugIns"] copy];
        b->_info = framework_info(identifier, host, name);
        @synchronized([NSBundle class]) {
            if (!made)
                made = [[NSMutableDictionary alloc] init];
            NSBundle *known = [made objectForKey:name];
            if (known) {
                [b release];
                return known;
            }
            [made setObject:b forKey:name];
            /* and by its folder, so a bundle made again from that folder
             * (CFBundleCreate, as PyObjC does on the bundle it found by
             * identifier) is this one and finds its calls, not an empty
             * folder holding only its list of calls (freemac 1.371, Spyder) */
            NSString *key = [b->_path stringByStandardizingPath];
            if (!bundles_by_path)
                bundles_by_path = [[NSMutableDictionary alloc] init];
            if (![bundles_by_path objectForKey:key])
                [bundles_by_path setObject:b forKey:key];
            [b release];
        }
        return b;
    }
    return nil;
}

/* A Mac system framework by its path, /System/Library/Frameworks/Name.framework,
 * which isn't on disk here: a bundle whose program is the framework Ferry
 * serves for it, loaded by that Mac path as dyld would (freemac 1.353:
 * Godot opens OpenGL by its bundle's path, so Pixelorama found no OpenGL). */
static NSBundle *mac_framework_at(NSString *path)
{
    path = [path stringByStandardizingPath];
    if (![[path stringByDeletingLastPathComponent] isEqualToString:@"/System/Library/Frameworks"] ||
        ![[path pathExtension] isEqualToString:@"framework"])
        return nil;
    NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];
    NSString *exe = [path stringByAppendingPathComponent:name];
    if (![name length] || !dlopen_preflight([exe fileSystemRepresentation]))
        return nil;
    @synchronized([NSBundle class]) {
        NSBundle *known = [bundles_by_path objectForKey:path];
        if (known)
            return known;
        NSBundle *b = [NSBundle alloc];
        b->_path = [path copy];
        b->_executable = [exe copy];
        b->_resources = [[path stringByAppendingPathComponent:@"Resources"] copy];
        b->_plugins = [[path stringByAppendingPathComponent:@"PlugIns"] copy];
        b->_info = framework_info([@"com.apple." stringByAppendingString:name], name, name);
        if (!bundles_by_path)
            bundles_by_path = [[NSMutableDictionary alloc] init];
        [bundles_by_path setObject:b forKey:path];
        [b release];
        return b;
    }
}

/* A system framework the app hasn't loaded yet, found among Ferry's own
 * frameworks (the folder Foundation itself was loaded from) by its name in
 * any case, as a Mac finds one in /System/Library/Frameworks by its
 * identifier before it is loaded: Godot looks up com.apple.opengl and loads
 * it only when it draws with OpenGL (freemac 1.353, Pixelorama). */
static NSBundle *unloaded_framework_bundle(NSString *identifier, NSString *name)
{
    Dl_info info;
    if (!dladdr((const void *)&unloaded_framework_bundle, &info) || !info.dli_fname)
        return nil;
    NSString *frameworks = [[[NSString stringWithUTF8String:info.dli_fname] stringByDeletingLastPathComponent]
        stringByDeletingLastPathComponent];
    for (NSString *entry in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:frameworks error:NULL]) {
        NSString *base = [entry stringByDeletingPathExtension];
        if (![[entry pathExtension] isEqualToString:@"framework"] || [base caseInsensitiveCompare:name] != NSOrderedSame)
            continue;
        NSString *dir = [frameworks stringByAppendingPathComponent:entry];
        NSString *exe = [dir stringByAppendingPathComponent:base];
        if (![[NSFileManager defaultManager] isExecutableFileAtPath:exe])
            return nil;
        NSBundle *b = [NSBundle bundleWithPath:dir];
        if (!b)
            return nil;
        @synchronized([NSBundle class]) {
            if (!b->_executable)
                b->_executable = [exe copy];
            if (!b->_info)
                b->_info = framework_info(identifier, base, base);
        }
        return b;
    }
    return nil;
}

/* A system framework by its Mac identifier (com.apple.opengl,
 * com.apple.audio.CoreAudio...), whose last part names the framework:
 * Ferry's own frameworks carry no Info.plist, so the loaded one of that
 * name answers for it, as an mpv player finds OpenGL's functions through
 * CFBundleGetBundleWithIdentifier (freemac 1.262, IINA). */
static NSBundle *system_framework_bundle(NSString *identifier)
{
    if (![identifier hasPrefix:@"com.apple."])
        return nil;
    NSString *name = [[identifier componentsSeparatedByString:@"."] lastObject];
    if (![name length])
        return nil;
    uint32_t n = _dyld_image_count();
    for (uint32_t i = 0; i < n; i++) {
        const char *image = _dyld_get_image_name(i);
        if (!image)
            continue;
        NSString *exe = [NSString stringWithUTF8String:image];
        NSString *dir = [exe stringByDeletingLastPathComponent];
        NSString *base = [[dir lastPathComponent] stringByDeletingPathExtension];
        if (![[dir pathExtension] isEqualToString:@"framework"] ||
            [base caseInsensitiveCompare:name] != NSOrderedSame ||
            [[exe lastPathComponent] caseInsensitiveCompare:name] != NSOrderedSame)
            continue;
        NSBundle *b = [NSBundle bundleWithPath:dir];
        if (!b)
            return nil;
        @synchronized([NSBundle class]) {
            if (!b->_executable)
                b->_executable = [exe copy];
            if (!b->_info)
                b->_info = framework_info(identifier, [exe lastPathComponent], base);
        }
        return b;
    }
    NSBundle *hosted = hosted_framework_bundle(identifier, name);
    return hosted ? hosted : unloaded_framework_bundle(identifier, name);
}
+ (NSArray *)allFrameworks { return loaded_bundles(YES); }
+ (NSArray *)allBundles { return [@[[self mainBundle]] arrayByAddingObjectsFromArray:loaded_bundles(NO)]; }
/* A bundle made already, or the bundle of a loaded framework or bundle, as
 * a Mac knows those by their identifiers. */
+ (NSBundle *)bundleWithIdentifier:(NSString *)identifier
{
    if (!identifier)
        return nil;
    if ([identifier isEqualToString:[[self mainBundle] bundleIdentifier]])
        return [self mainBundle];
    @synchronized([NSBundle class]) {
        for (NSBundle *b in [bundles_by_path allValues])
            if ([identifier isEqualToString:[b bundleIdentifier]])
                return b;
    }
    for (NSBundle *b in [loaded_bundles(YES) arrayByAddingObjectsFromArray:loaded_bundles(NO)])
        if ([identifier isEqualToString:[b bundleIdentifier]])
            return b;
    return system_framework_bundle(identifier);
}
- (instancetype)initWithURL:(NSURL *)url
{
    return [self initWithPath:[url isFileURL] ? [url path] : nil];
}
/* The three layouts: an app or plug-in (Contents/Info.plist, its program in
 * Contents/MacOS), a framework (Resources/Info.plist, its program at the
 * top) and a flat folder (Info.plist and the program at the top). */
- (instancetype)initWithPath:(NSString *)path
{
    BOOL dir = NO;
    NSFileManager *fm = [NSFileManager defaultManager];
    if (path && ![fm fileExistsAtPath:path] && [path hasPrefix:@"/System/Library/Frameworks/"]) {
        NSBundle *b = mac_framework_at(path);
        [self release];
        return [b retain];
    }
    if (!path || ![fm fileExistsAtPath:path isDirectory:&dir] || !dir) {
        [self release];
        return nil;
    }
    if (![path isAbsolutePath])
        path = [[fm currentDirectoryPath] stringByAppendingPathComponent:path];
    path = [path stringByStandardizingPath];
    @synchronized([NSBundle class]) {
        NSBundle *known = [bundles_by_path objectForKey:path];
        if (known) {
            [self release];
            return [known retain];
        }
        _path = [path copy];
        NSString *contents = [_path stringByAppendingPathComponent:@"Contents"];
        NSString *frameworkInfo = [[_path stringByAppendingPathComponent:@"Resources"]
            stringByAppendingPathComponent:@"Info.plist"];
        BOOL app = [fm fileExistsAtPath:[contents stringByAppendingPathComponent:@"Info.plist"]];
        BOOL framework = !app && [fm fileExistsAtPath:frameworkInfo];
        NSString *infoPath = app ? [contents stringByAppendingPathComponent:@"Info.plist"]
                             : framework ? frameworkInfo
                                         : [_path stringByAppendingPathComponent:@"Info.plist"];
        _resources = [(app ? [contents stringByAppendingPathComponent:@"Resources"]
                       : framework ? [_path stringByAppendingPathComponent:@"Resources"]
                                   : _path) copy];
        _plugins = [[(app ? contents : _path) stringByAppendingPathComponent:@"PlugIns"] copy];
        /* Like CFBundle, read Info.plist with mutable containers: Quicksilver edits the
           dictionaries inside a plug-in's info in place (freemac 1.NEXT). */
        NSData *infoData = [NSData dataWithContentsOfFile:infoPath];
        id info = infoData ? FParsePlist(infoData, NSPropertyListMutableContainers, NULL) : nil;
        _info = [info isKindOfClass:[NSDictionary class]] ? [info retain] : nil;
        NSString *exeName = [_info objectForKey:@"CFBundleExecutable"];
        NSString *exeDir = app ? [contents stringByAppendingPathComponent:@"MacOS"] : _path;
        if (exeName)
            _executable = [[exeDir stringByAppendingPathComponent:exeName] copy];
        else if (_info) {
            /* with no CFBundleExecutable, the bundle's own name, when that file is there */
            NSString *guess = [exeDir stringByAppendingPathComponent:[[_path lastPathComponent]
                                                                         stringByDeletingPathExtension]];
            if ([fm fileExistsAtPath:guess])
                _executable = [guess copy];
        }
        _tables = [[NSMutableDictionary alloc] init];
        if (!bundles_by_path)
            bundles_by_path = [[NSMutableDictionary alloc] init];
        [bundles_by_path setObject:self forKey:_path];
    }
    return self;
}
- (void)dealloc
{
    [_path release];
    [_resources release];
    [_executable release];
    [_plugins release];
    [_info release];
    [_tables release];
    [super dealloc];
}
- (NSString *)builtInPlugInsPath { return _plugins; }
- (NSURL *)builtInPlugInsURL { return _plugins ? [NSURL fileURLWithPath:_plugins isDirectory:YES] : nil; }
- (NSURL *)executableURL { return _executable ? [NSURL fileURLWithPath:_executable] : nil; }
/* the folders beside PlugIns, and another program beside the bundle's own (freemac 1.224) */
- (NSString *)ferryFolder:(NSString *)name
{
    return [[_plugins stringByDeletingLastPathComponent] stringByAppendingPathComponent:name];
}
- (NSString *)privateFrameworksPath { return [self ferryFolder:@"Frameworks"]; }
- (NSURL *)privateFrameworksURL { return [NSURL fileURLWithPath:[self privateFrameworksPath] isDirectory:YES]; }
- (NSString *)sharedFrameworksPath { return [self ferryFolder:@"SharedFrameworks"]; }
- (NSURL *)sharedFrameworksURL { return [NSURL fileURLWithPath:[self sharedFrameworksPath] isDirectory:YES]; }
- (NSString *)sharedSupportPath { return [self ferryFolder:@"SharedSupport"]; }
- (NSURL *)sharedSupportURL { return [NSURL fileURLWithPath:[self sharedSupportPath] isDirectory:YES]; }
- (NSString *)pathForAuxiliaryExecutable:(NSString *)name
{
    NSString *dir = _executable ? [_executable stringByDeletingLastPathComponent] : [self ferryFolder:@"MacOS"];
    NSString *path = [dir stringByAppendingPathComponent:name];
    return [[NSFileManager defaultManager] fileExistsAtPath:path] ? path : nil;
}
- (NSURL *)URLForAuxiliaryExecutable:(NSString *)name
{
    NSString *path = [self pathForAuxiliaryExecutable:name];
    return path ? [NSURL fileURLWithPath:path] : nil;
}
/* Loading a bundle's program is dlopen's (src/dyld.c): its classes join
 * the runtime and its initializers run. A program, once loaded, stays. */
- (BOOL)loadAndReturnError:(NSError **)error
{
    @synchronized(self) {
        if (_main || _handle)
            return YES;
        /* a Mac system framework's program isn't on disk at its Mac path, but
         * dlopen serves it there (Qt 4 finds OpenGL's calls through its bundle:
         * Natron, freemac 1.361) */
        if (!_executable || (![[NSFileManager defaultManager] fileExistsAtPath:_executable] &&
                             !dlopen_preflight([_executable fileSystemRepresentation]))) {
            if (error)
                *error = [NSError errorWithDomain:NSCocoaErrorDomain code:4 /* NSFileNoSuchFileError */
                                         userInfo:[NSDictionary dictionaryWithObject:@"The bundle's program couldn't be found."
                                                                              forKey:NSLocalizedDescriptionKey]];
            return NO;
        }
        _handle = dlopen([_executable fileSystemRepresentation], RTLD_LAZY | RTLD_GLOBAL);
        if (!_handle) {
            const char *why = dlerror();
            if (error)
                *error = [NSError errorWithDomain:NSCocoaErrorDomain code:3587 /* NSExecutableLoadError */
                                         userInfo:[NSDictionary dictionaryWithObjectsAndKeys:
                                                                    [NSString stringWithUTF8String:why ?: "dlopen failed"],
                                                                    NSLocalizedDescriptionKey, _executable,
                                                                    NSFilePathErrorKey, nil]];
            return NO;
        }
    }
    return YES;
}
- (BOOL)load { return [self loadAndReturnError:NULL]; }
- (BOOL)isLoaded { return _main || _handle; }
- (BOOL)unload { return NO; }
- (BOOL)preflightAndReturnError:(NSError **)error
{
    if (_main || _handle)
        return YES;
    if (_executable && dlopen_preflight([_executable fileSystemRepresentation]))
        return YES;
    if (error)
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:3584 /* NSExecutableNotLoadableError */
                                 userInfo:nil];
    return NO;
}
/* Ferry's own: the dlopen handle of the bundle's program, loading it first. */
- (void *)_ferryHandle
{
    if (_main)
        return dlopen(NULL, RTLD_LAZY);
    return [self load] ? _handle : NULL;
}
/* NSPrincipalClass from Info.plist, or else, for a plug-in, the first class
 * its program defines. The app's own bundle without the key has none:
 * Lazarus apps (PeaZip) ask for it and fall back to their NSApplication
 * subclass when it's Nil, and the first class there is an ordinary helper
 * (freemac 1.384). */
- (Class)principalClass
{
    if (![self load])
        return Nil;
    NSString *name = [_info objectForKey:@"NSPrincipalClass"];
    if ([name isKindOfClass:[NSString class]]) {
        Class cls = NSClassFromString(name);
        if (cls)
            return cls;
    }
    if (_main)
        return Nil;
    return (Class)ferry_dl_first_class([self _ferryHandle]);
}
- (Class)classNamed:(NSString *)name
{
    if (![self load])
        return Nil;
    Class cls = NSClassFromString(name);
    return cls && [NSBundle bundleForClass:cls] == self ? cls : Nil;
}
- (NSString *)bundlePath { return _path; }
- (NSString *)resourcePath { return _resources; }
- (NSString *)executablePath { return _executable; }
/* The CPU types its Mach-O executable holds (fat or thin), as NSNumbers (freemac 1.NEXT).
   Quicksilver checks each plug-in with this before loading it. */
- (NSArray *)executableArchitectures
{
    NSMutableArray *r = [NSMutableArray array];
    int fd = _executable ? open([_executable fileSystemRepresentation], O_RDONLY) : -1;
    if (fd < 0)
        return nil;
    unsigned char h[8];
    if (read(fd, h, 8) == 8) {
        uint32_t be = (uint32_t)h[0] << 24 | h[1] << 16 | h[2] << 8 | h[3];
        uint32_t le = (uint32_t)h[3] << 24 | h[2] << 16 | h[1] << 8 | h[0];
        uint32_t n = (uint32_t)h[4] << 24 | h[5] << 16 | h[6] << 8 | h[7];
        if ((be == 0xcafebabe || be == 0xcafebabf) && n && n < 32) {
            size_t each = be == 0xcafebabf ? 32 : 20;
            for (uint32_t i = 0; i < n; i++) {
                unsigned char a[4];
                if (pread(fd, a, 4, 8 + i * each) != 4)
                    break;
                [r addObject:@((uint32_t)a[0] << 24 | a[1] << 16 | a[2] << 8 | a[3])];
            }
        } else if (le == 0xfeedface || le == 0xfeedfacf) {
            [r addObject:@((uint32_t)h[7] << 24 | h[6] << 16 | h[5] << 8 | h[4])];
        }
    }
    close(fd);
    return [r count] ? r : nil;
}
- (NSURL *)bundleURL { return [NSURL fileURLWithPath:_path isDirectory:YES]; }
/* No App Store here: the receipt path an app would check, which never exists. */
- (NSURL *)appStoreReceiptURL { return [NSURL fileURLWithPath:[_path stringByAppendingPathComponent:@"Contents/_MASReceipt/receipt"] isDirectory:NO]; }
- (NSURL *)resourceURL { return [NSURL fileURLWithPath:_resources isDirectory:YES]; }
- (NSString *)bundleIdentifier { return [_info objectForKey:@"CFBundleIdentifier"]; }
- (NSDictionary *)infoDictionary { return _info ?: [NSDictionary dictionary]; }
/* The Info.plist with the InfoPlist.strings of the language in use laid over
 * it: the app's name and copyright line as the user's language words them
 * (freemac 1.380, for ONLYOFFICE). */
- (NSDictionary *)localizedInfoDictionary
{
    NSString *p = [self pathForResource:@"InfoPlist" ofType:@"strings"];
    NSData *d = p ? [NSData dataWithContentsOfFile:p] : nil;
    NSDictionary *strings = d ? FParsePlist(d, NSPropertyListImmutable, NULL) : nil;
    if (![strings isKindOfClass:[NSDictionary class]] || ![strings count])
        return [self infoDictionary];
    NSMutableDictionary *m = [[self infoDictionary] mutableCopy];
    [m addEntriesFromDictionary:strings];
    return [m copy];
}
- (id)objectForInfoDictionaryKey:(NSString *)key { return [_info objectForKey:key]; }
- (NSString *)description
{
    return [NSString stringWithFormat:@"NSBundle <%@> (%@)", _path, [self isLoaded] ? @"loaded" : @"not yet loaded"];
}
- (NSString *)pathForResource:(NSString *)name ofType:(NSString *)ext inDirectory:(NSString *)subpath
{
    NSString *file = name;
    /* a type written with its dot (".handlebars", as MacDown asks) is the
     * same type, as on a Mac (freemac 1.225) */
    if ([ext hasPrefix:@"."])
        ext = [ext substringFromIndex:1];
    if ([ext length])
        file = [name length] ? [name stringByAppendingPathExtension:ext] : [@"." stringByAppendingString:ext];
    NSString *base = subpath ? [_resources stringByAppendingPathComponent:subpath] : _resources;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *p = [base stringByAppendingPathComponent:file];
    if ([fm fileExistsAtPath:p])
        return p;
    for (NSString *lang in preferred_languages()) {
        p = [[base stringByAppendingPathComponent:[lang stringByAppendingPathExtension:@"lproj"]]
            stringByAppendingPathComponent:file];
        if ([fm fileExistsAtPath:p])
            return p;
    }
    return nil;
}
- (NSString *)pathForResource:(NSString *)name ofType:(NSString *)ext
{
    return [self pathForResource:name ofType:ext inDirectory:nil];
}
- (NSArray *)pathsForResourcesOfType:(NSString *)ext inDirectory:(NSString *)subpath
{
    if ([ext hasPrefix:@"."])
        ext = [ext substringFromIndex:1];
    NSString *base = subpath ? [_resources stringByAppendingPathComponent:subpath] : _resources;
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:base error:NULL])
        if (![ext length] || [[f pathExtension] isEqualToString:ext])
            [out addObject:[base stringByAppendingPathComponent:f]];
    return out;
}
- (NSURL *)URLForResource:(NSString *)name withExtension:(NSString *)ext
{
    NSString *p = [self pathForResource:name ofType:ext];
    return p ? [NSURL fileURLWithPath:p] : nil;
}
- (NSString *)localizedStringForKey:(NSString *)key value:(NSString *)value table:(NSString *)tableName
{
    if (!tableName)
        tableName = @"Localizable";
    NSDictionary *table = [_tables objectForKey:tableName];
    if (!table) {
        NSString *p = [self pathForResource:tableName ofType:@"strings"];
        NSData *d = p ? [NSData dataWithContentsOfFile:p] : nil;
        table = d ? FParsePlist(d, NSPropertyListImmutable, NULL) : nil;
        if (![table isKindOfClass:[NSDictionary class]])
            table = [NSDictionary dictionary];
        [_tables setObject:table forKey:tableName];
    }
    /* A key with plural forms in the .stringsdict table of the same name
     * comes first, as on a Mac (freemac 1.305). */
    NSString *dictKey = [tableName stringByAppendingString:@".stringsdict"];
    NSDictionary *plurals = [_tables objectForKey:dictKey];
    if (!plurals) {
        NSString *p = [self pathForResource:tableName ofType:@"stringsdict"];
        NSData *d = p ? [NSData dataWithContentsOfFile:p] : nil;
        NSDictionary *read = d ? FParsePlist(d, NSPropertyListImmutable, NULL) : nil;
        NSMutableDictionary *m = [NSMutableDictionary dictionary];
        if ([read isKindOfClass:[NSDictionary class]]) {
            NSString *lang = FPluralLanguage(p, [preferred_languages() objectAtIndex:0]);
            for (NSString *k in read) {
                NSDictionary *rule = [read objectForKey:k];
                NSString *text = [rule isKindOfClass:[NSDictionary class]]
                    ? [rule objectForKey:@"NSStringLocalizedFormatKey"] : nil;
                if ([text isKindOfClass:[NSString class]])
                    [m setObject:FPluralFormatNew(text, rule, lang) forKey:k];
            }
        }
        plurals = m;
        [_tables setObject:plurals forKey:dictKey];
    }
    NSString *s = key ? [plurals objectForKey:key] : nil;
    if (!s && key)
        s = [table objectForKey:key];
    if (s)
        return s;
    return [value length] ? value : key;
}
@end

/* ---- NSUserDefaults --------------------------------------------------------------------- */

NSNotificationName const NSUserDefaultsDidChangeNotification = @"NSUserDefaultsDidChangeNotification";
NSString *const NSGlobalDomain = @"NSGlobalDomain";
NSString *const NSArgumentDomain = @"NSArgumentDomain";
NSString *const NSRegistrationDomain = @"NSRegistrationDomain";
static NSUserDefaults *standard_defaults;

@implementation NSUserDefaults {
    NSString *_domain, *_file;
    NSMutableDictionary *_values, *_registered;
    NSDictionary *_arguments;
    NSMutableDictionary *_volatile; /* the volatile domains a program set, by name */
}
+ (NSUserDefaults *)standardUserDefaults
{
    return FSharedObject(&standard_defaults, ^id {
      return [[NSUserDefaults alloc] initWithSuiteName:nil];
    });
}
+ (void)resetStandardUserDefaults
{
    [(id)__atomic_exchange_n((void **)&standard_defaults, NULL, __ATOMIC_ACQ_REL) release];
}
- (instancetype)init { return [self initWithSuiteName:nil]; }
- (instancetype)initWithSuiteName:(NSString *)name
{
    _domain = [(name ?: [[NSBundle mainBundle] bundleIdentifier] ?: [[NSProcessInfo processInfo] processName]) copy];
    NSString *dir = [[FConfigHome() stringByAppendingPathComponent:@"ferry"] stringByAppendingPathComponent:@"preferences"];
    _file = [[dir stringByAppendingPathComponent:[_domain stringByAppendingPathExtension:@"plist"]] copy];
    NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:_file];
    _values = saved ? [saved mutableCopy] : [[NSMutableDictionary alloc] init];
    _registered = [[NSMutableDictionary alloc] init];
    /* "-Key value" on the command line overrides a default, as on a Mac. */
    NSMutableDictionary *args = [NSMutableDictionary dictionary];
    NSArray *argv = [[NSProcessInfo processInfo] arguments];
    for (NSUInteger i = 1; i + 1 < [argv count]; i++) {
        NSString *a = [argv objectAtIndex:i];
        if ([a length] > 1 && [a hasPrefix:@"-"] && ![a hasPrefix:@"--"]) {
            NSString *v = [argv objectAtIndex:++i];
            id parsed = FParsePlist([v dataUsingEncoding:NSUTF8StringEncoding], NSPropertyListImmutable, NULL);
            [args setObject:parsed && ![parsed isKindOfClass:[NSString class]] ? parsed : v
                     forKey:[a substringFromIndex:1]];
        }
    }
    _arguments = [args copy];
    return self;
}
- (void)dealloc
{
    [_domain release];
    [_file release];
    [_values release];
    [_registered release];
    [_arguments release];
    [_volatile release];
    [super dealloc];
}
/* Key-value coding on the defaults reads and writes the defaults themselves. */
- (id)valueForKey:(NSString *)key { return [self objectForKey:key]; }
- (void)setValue:(id)value forKey:(NSString *)key
{
    if (value)
        [self setObject:value forKey:key];
    else
        [self removeObjectForKey:key];
}
static char suites_key;
/* The suites added, each read from its file when asked, as another program
 * may write it (freemac 1.224). */
- (void)addSuiteNamed:(NSString *)name
{
    if (![name length] || [name isEqualToString:_domain])
        return;
    @synchronized(self) {
        NSMutableArray *suites = objc_getAssociatedObject(self, &suites_key);
        if (!suites) {
            suites = [NSMutableArray array];
            objc_setAssociatedObject(self, &suites_key, suites, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (![suites containsObject:name])
            [suites addObject:name];
    }
}
- (void)removeSuiteNamed:(NSString *)name
{
    @synchronized(self) {
        [objc_getAssociatedObject(self, &suites_key) removeObject:name];
    }
}
static id suite_value(NSUserDefaults *d, NSString *file, NSString *key)
{
    NSArray *suites;
    @synchronized(d) {
        suites = [[objc_getAssociatedObject(d, &suites_key) copy] autorelease];
    }
    NSString *dir = [file stringByDeletingLastPathComponent];
    for (NSString *s in suites) {
        NSString *path = [dir stringByAppendingPathComponent:[s stringByAppendingPathExtension:@"plist"]];
        id v = [[NSDictionary dictionaryWithContentsOfFile:path] objectForKey:key];
        if (v)
            return v;
    }
    return nil;
}
/* The global domain: what the system says to every program, after the
 * program's own defaults and before the registered ones, as on a Mac.
 * AppKit keeps AppleInterfaceStyle there (freemac 1.245, Ferry 0.68.0). */
static NSMutableDictionary *global_values;
+ (void)_ferrySetGlobalValue:(id)value forKey:(NSString *)key
{
    @synchronized([NSUserDefaults class]) {
        if (!global_values)
            global_values = [[NSMutableDictionary alloc] init];
        if (value)
            [global_values setObject:value forKey:key];
        else
            [global_values removeObjectForKey:key];
    }
}
/* The locale this system's environment names, as a Mac's identifier
 * ("en_US"); a Mac always has one, so C and POSIX give en_US. */
static NSString *environment_locale(void)
{
    const char *vars[] = {"LC_ALL", "LC_MESSAGES", "LANG"};
    for (int i = 0; i < 3; i++) {
        const char *v = getenv(vars[i]);
        if (v && *v && strcmp(v, "C") && strcmp(v, "POSIX") && strncmp(v, "C.", 2)) {
            NSString *s = [[NSString stringWithUTF8String:v] componentsSeparatedByString:@"."][0];
            s = [s componentsSeparatedByString:@"@"][0];
            if ([s length])
                return s;
        }
    }
    return @"en_US";
}
/* The user's languages and locale, which a Mac always keeps there: Gaphor
 * reads the first of AppleLanguages as it starts (freemac 1.330, Ferry
 * 0.148.0), and Gramps asks the defaults command for AppleLocale
 * (freemac 1.343). */
static id system_value(NSString *key)
{
    if ([key isEqualToString:@"AppleLanguages"])
        return [NSLocale preferredLanguages];
    if ([key isEqualToString:@"AppleLocale"])
        return environment_locale();
    return nil;
}
/* What the defaults command wrote to the global domain ("defaults write
 * -g KEY VALUE"), kept in .GlobalPreferences.plist beside each program's
 * own settings as a Mac keeps it in its Preferences folder, and read again
 * when the file changes (freemac 1.343). */
static NSDictionary *saved_global_domain(void)
{
    static NSDictionary *saved;
    static struct timespec seen;
    static BOOL looked;
    NSString *path = [[[FConfigHome() stringByAppendingPathComponent:@"ferry"] stringByAppendingPathComponent:@"preferences"]
        stringByAppendingPathComponent:@".GlobalPreferences.plist"];
    struct stat st;
    BOOL exists = stat([path fileSystemRepresentation], &st) == 0;
    @synchronized([NSUserDefaults class]) {
        if (looked && (exists ? (st.st_mtimespec.tv_sec == seen.tv_sec && st.st_mtimespec.tv_nsec == seen.tv_nsec) : !saved))
            return [[saved retain] autorelease];
    }
    NSDictionary *read = exists ? [NSDictionary dictionaryWithContentsOfFile:path] : nil;
    @synchronized([NSUserDefaults class]) {
        [saved release];
        saved = [read copy];
        seen = exists ? st.st_mtimespec : (struct timespec){0, 0};
        looked = YES;
        return [[saved retain] autorelease];
    }
}
static id global_value(NSString *key)
{
    id v;
    @synchronized([NSUserDefaults class]) {
        v = [[[global_values objectForKey:key] retain] autorelease];
    }
    return v ?: [saved_global_domain() objectForKey:key] ?: system_value(key);
}
static NSDictionary *global_domain(void)
{
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *key in @[ @"AppleLanguages", @"AppleLocale" ])
        [d setObject:system_value(key) forKey:key];
    NSDictionary *saved = saved_global_domain();
    if (saved)
        [d addEntriesFromDictionary:saved];
    @synchronized([NSUserDefaults class]) {
        if (global_values)
            [d addEntriesFromDictionary:global_values];
    }
    return d;
}
- (id)objectForKey:(NSString *)key
{
    return [_arguments objectForKey:key] ?: [_values objectForKey:key] ?: suite_value(self, _file, key)
                                                                           ?: global_value(key)
                                                                           ?: [_registered objectForKey:key];
}
- (BOOL)save
{
    NSString *dir = [_file stringByDeletingLastPathComponent];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSData *d = FWriteXMLPlist(_values);
    return d && [d writeToFile:_file atomically:YES];
}
- (void)setObject:(id)value forKey:(NSString *)key
{
    if (!value) {
        [self removeObjectForKey:key];
        return;
    }
    if (![NSPropertyListSerialization propertyList:value isValidForFormat:NSPropertyListXMLFormat_v1_0])
        FRaise(NSInvalidArgumentException, @"Attempt to insert non-property list object %@ for key %@", value, key);
    id copy = [value copy];
    [self willChangeValueForKey:key];
    [_values setObject:copy forKey:key];
    [copy release];
    [self save];
    [self didChangeValueForKey:key];
    [[NSNotificationCenter defaultCenter] postNotificationName:NSUserDefaultsDidChangeNotification object:self];
}
- (void)removeObjectForKey:(NSString *)key
{
    [self willChangeValueForKey:key];
    [_values removeObjectForKey:key];
    [self save];
    [self didChangeValueForKey:key];
    [[NSNotificationCenter defaultCenter] postNotificationName:NSUserDefaultsDidChangeNotification object:self];
}
/* A default's observers hear of its changes from setObject:forKey: and
 * removeObjectForKey:, which announce them themselves. */
+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key { return NO; }
- (NSString *)stringForKey:(NSString *)key
{
    id v = [self objectForKey:key];
    if ([v isKindOfClass:[NSString class]])
        return v;
    if ([v isKindOfClass:[NSNumber class]])
        return [v stringValue];
    return nil;
}
- (NSArray *)arrayForKey:(NSString *)key
{
    id v = [self objectForKey:key];
    return [v isKindOfClass:[NSArray class]] ? v : nil;
}
- (NSDictionary *)dictionaryForKey:(NSString *)key
{
    id v = [self objectForKey:key];
    return [v isKindOfClass:[NSDictionary class]] ? v : nil;
}
- (NSData *)dataForKey:(NSString *)key
{
    id v = [self objectForKey:key];
    return [v isKindOfClass:[NSData class]] ? v : nil;
}
- (NSArray *)stringArrayForKey:(NSString *)key
{
    NSArray *a = [self arrayForKey:key];
    for (id o in a)
        if (![o isKindOfClass:[NSString class]])
            return nil;
    return a;
}
- (NSInteger)integerForKey:(NSString *)key
{
    id v = [self objectForKey:key];
    return [v respondsToSelector:@selector(integerValue)] ? [v integerValue] : 0;
}
- (float)floatForKey:(NSString *)key { return (float)[self doubleForKey:key]; }
- (double)doubleForKey:(NSString *)key
{
    id v = [self objectForKey:key];
    return [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : 0;
}
- (BOOL)boolForKey:(NSString *)key
{
    id v = [self objectForKey:key];
    if ([v isKindOfClass:[NSString class]])
        return [v caseInsensitiveCompare:@"YES"] == NSOrderedSame || [v caseInsensitiveCompare:@"true"] == NSOrderedSame ||
               [v integerValue] != 0;
    return [v respondsToSelector:@selector(boolValue)] ? [v boolValue] : NO;
}
- (NSURL *)URLForKey:(NSString *)key
{
    id v = [self objectForKey:key];
    if ([v isKindOfClass:[NSString class]])
        return [v hasPrefix:@"/"] ? [NSURL fileURLWithPath:v] : [NSURL URLWithString:v];
    return nil;
}
- (void)setInteger:(NSInteger)value forKey:(NSString *)key { [self setObject:[NSNumber numberWithInteger:value] forKey:key]; }
- (void)setFloat:(float)value forKey:(NSString *)key { [self setObject:[NSNumber numberWithFloat:value] forKey:key]; }
- (void)setDouble:(double)value forKey:(NSString *)key { [self setObject:[NSNumber numberWithDouble:value] forKey:key]; }
- (void)setBool:(BOOL)value forKey:(NSString *)key { [self setObject:[NSNumber numberWithBool:value] forKey:key]; }
- (void)setURL:(NSURL *)url forKey:(NSString *)key
{
    [self setObject:[url isFileURL] ? [url path] : [url absoluteString] forKey:key];
}
/* Registering defaults changes what a key reads where nothing set it in a
 * domain above, and those watching the key hear of it, as on a Mac: the
 * shortcut recorders in Rectangle's settings, made before its shortcuts
 * are registered, show them once they are (freemac 1.320). */
- (void)registerDefaults:(NSDictionary *)defaults
{
    NSMutableArray *changed = [NSMutableArray array];
    for (id key in defaults) {
        if (![key isKindOfClass:[NSString class]])
            continue;
        id now = [self objectForKey:key], before = [_registered objectForKey:key];
        id after = [defaults objectForKey:key];
        if (now == before && !(now == after || [now isEqual:after]))
            [changed addObject:key];
    }
    for (NSString *key in changed)
        [self willChangeValueForKey:key];
    [_registered addEntriesFromDictionary:defaults];
    for (NSString *key in changed)
        [self didChangeValueForKey:key];
    if ([changed count])
        [[NSNotificationCenter defaultCenter] postNotificationName:NSUserDefaultsDidChangeNotification object:self];
}
- (NSDictionary *)dictionaryRepresentation
{
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:_registered];
    [d addEntriesFromDictionary:global_domain()];
    [d addEntriesFromDictionary:_values];
    [d addEntriesFromDictionary:_arguments];
    return d;
}
- (NSDictionary *)persistentDomainForName:(NSString *)name
{
    if ([name isEqualToString:NSGlobalDomain])
        return global_domain();
    return [name isEqualToString:_domain] ? [NSDictionary dictionaryWithDictionary:_values] : nil;
}
- (void)removePersistentDomainForName:(NSString *)name
{
    if ([name isEqualToString:_domain]) {
        [_values removeAllObjects];
        [self save];
    }
}
/* Replaces the program's own settings with a whole dictionary (Stats
 * uses it to import a settings file); another program's domain is left
 * alone, since Ferry keeps no settings for it here. */
- (void)setPersistentDomain:(NSDictionary *)domain forName:(NSString *)name
{
    if (![name isEqualToString:_domain] || ![domain isKindOfClass:[NSDictionary class]])
        return;
    [_values removeAllObjects];
    [_values addEntriesFromDictionary:domain];
    [self save];
}
- (BOOL)synchronize { return YES; }
- (NSString *)_ferryDomain { return _domain; }

/* The volatile domains (freemac 1.221, Ferry 0.45.0): the registration
 * domain is what registerDefaults: was given, the argument domain what the
 * command line set, and others are the program's own. Values in a domain
 * of the program's own aren't looked up by objectForKey:. */
- (NSDictionary *)volatileDomainForName:(NSString *)domainName
{
    if ([domainName isEqualToString:NSRegistrationDomain])
        return [NSDictionary dictionaryWithDictionary:_registered];
    if ([domainName isEqualToString:NSArgumentDomain])
        return _arguments;
    NSDictionary *d = [_volatile objectForKey:domainName];
    return d ?: [NSDictionary dictionary];
}
- (void)setVolatileDomain:(NSDictionary *)domain forName:(NSString *)domainName
{
    if ([domainName isEqualToString:NSRegistrationDomain]) {
        [_registered setDictionary:domain ?: [NSDictionary dictionary]];
        return;
    }
    if ([_volatile objectForKey:domainName])
        FRaise(NSInvalidArgumentException, @"*** -[NSUserDefaults setVolatileDomain:forName:]: a volatile domain "
                                            @"named %@ already exists", domainName);
    if (!_volatile)
        _volatile = [[NSMutableDictionary alloc] init];
    [_volatile setObject:[NSDictionary dictionaryWithDictionary:domain] forKey:domainName];
}
- (void)removeVolatileDomainForName:(NSString *)domainName
{
    if ([domainName isEqualToString:NSRegistrationDomain])
        [_registered removeAllObjects];
    else
        [_volatile removeObjectForKey:domainName];
}
- (NSArray *)volatileDomainNames
{
    NSMutableArray *names = [NSMutableArray arrayWithObjects:NSRegistrationDomain, NSArgumentDomain, nil];
    [names addObjectsFromArray:[_volatile allKeys]];
    return names;
}
@end

/* ---- NSFileManager ------------------------------------------------------------------------ */

NSDictionary *FFileAttributes(NSString *path, NSError **error);

/* Set while a file manager copies, moves or removes, so that its delegate
 * is asked about the item it was given and not about each file inside. */
static __thread int file_operation_depth;

static BOOL delegate_allows(NSFileManager *fm, SEL pathSel, SEL urlSel, NSString *a, NSString *b)
{
    id d = [fm delegate];
    if (!d || file_operation_depth)
        return YES;
    if ([d respondsToSelector:pathSel])
        return b ? ((BOOL(*)(id, SEL, id, id, id))objc_msgSend)(d, pathSel, fm, a, b)
                 : ((BOOL(*)(id, SEL, id, id))objc_msgSend)(d, pathSel, fm, a);
    if ([d respondsToSelector:urlSel])
        return b ? ((BOOL(*)(id, SEL, id, id, id))objc_msgSend)(d, urlSel, fm, [NSURL fileURLWithPath:a],
                                                                  [NSURL fileURLWithPath:b])
                 : ((BOOL(*)(id, SEL, id, id))objc_msgSend)(d, urlSel, fm, [NSURL fileURLWithPath:a]);
    return YES;
}


/* NSItemReplacementDirectory: a new, empty folder on the same disk as the
 * file at url, for writing a new version of it there and then swapping
 * it in by renaming, as Apple's NSFileManager reference describes it (a
 * rename can't cross disks). It is in the temporary folder when that is
 * on the same disk, else a hidden folder beside the file; the app removes
 * it when done (freemac 1.NEXT, TextMate saves this way). */
static NSURL *replacement_directory(NSURL *url, NSError **error)
{
    NSString *path = [url isFileURL] ? [[url path] stringByStandardizingPath] : nil;
    struct stat target, tmp;
    NSString *dir = nil;
    if (path) {
        dir = stat([path fileSystemRepresentation], &target) == 0 && S_ISDIR(target.st_mode)
                  ? path
                  : [path stringByDeletingLastPathComponent];
        if (stat([dir fileSystemRepresentation], &target) != 0)
            dir = nil;
    }
    if (!dir) {
        if (error)
            *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileNoSuchFileError
                                     userInfo:url ? @{NSURLErrorKey : url} : nil];
        return nil;
    }
    NSString *app = [[NSProcessInfo processInfo] processName] ?: @"Ferry";
    NSString *name = [NSString stringWithFormat:@"(A Document Being Saved By %@)", app];
    NSString *base = NSTemporaryDirectory();
    if (stat([base fileSystemRepresentation], &tmp) != 0 || tmp.st_dev != target.st_dev || access([base fileSystemRepresentation], W_OK) != 0)
        base = dir, name = [@"." stringByAppendingString:name];
    char templ[PATH_MAX];
    snprintf(templ, sizeof templ, "%s/%s.XXXXXX", [base fileSystemRepresentation], [name fileSystemRepresentation]);
    if (!mkdtemp(templ)) {
        if (error)
            *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:@{NSURLErrorKey : url}];
        return nil;
    }
    return [NSURL fileURLWithPath:[NSString stringWithUTF8String:templ] isDirectory:YES];
}

@implementation NSFileManager {
    id _delegate;
}
- (id)delegate { return _delegate; }
- (void)setDelegate:(id)delegate { _delegate = delegate; }
+ (NSFileManager *)defaultManager
{
    static NSFileManager *shared;
    static dispatch_once_t shared_once;
    dispatch_once(&shared_once, ^{
      shared = [[NSFileManager alloc] init];
    });
    return shared;
}
- (NSString *)currentDirectoryPath
{
    char buf[4096];
    return getcwd(buf, sizeof buf) ? [NSString stringWithUTF8String:buf] : nil;
}
- (BOOL)changeCurrentDirectoryPath:(NSString *)path { return chdir([path fileSystemRepresentation]) == 0; }
- (NSURL *)homeDirectoryForCurrentUser { return [NSURL fileURLWithPath:FHome() isDirectory:YES]; }
- (NSURL *)temporaryDirectory { return [NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]; }
- (BOOL)fileExistsAtPath:(NSString *)path { return [self fileExistsAtPath:path isDirectory:NULL]; }
- (BOOL)fileExistsAtPath:(NSString *)path isDirectory:(BOOL *)isDirectory
{
    struct stat st;
    if (!path || stat([path fileSystemRepresentation], &st) != 0)
        return NO;
    if (isDirectory)
        *isDirectory = S_ISDIR(st.st_mode);
    return YES;
}
- (BOOL)isReadableFileAtPath:(NSString *)path { return access([path fileSystemRepresentation], R_OK) == 0; }
- (BOOL)isWritableFileAtPath:(NSString *)path { return access([path fileSystemRepresentation], W_OK) == 0; }
- (BOOL)isExecutableFileAtPath:(NSString *)path { return access([path fileSystemRepresentation], X_OK) == 0; }
- (BOOL)isDeletableFileAtPath:(NSString *)path
{
    return access([[path stringByDeletingLastPathComponent] fileSystemRepresentation], W_OK) == 0;
}
- (BOOL)createDirectoryAtPath:(NSString *)path withIntermediateDirectories:(BOOL)create attributes:(NSDictionary *)attributes
                        error:(NSError **)error
{
    BOOL dir = NO;
    if (create && [self fileExistsAtPath:path isDirectory:&dir] && dir)
        return YES;
    if (create) {
        NSString *parent = [path stringByDeletingLastPathComponent];
        if ([parent length] && ![parent isEqualToString:path] && ![self fileExistsAtPath:parent] &&
            ![self createDirectoryAtPath:parent withIntermediateDirectories:YES attributes:attributes error:error])
            return NO;
    }
    mode_t mode = 0777;
    if ([attributes objectForKey:NSFilePosixPermissions])
        mode = (mode_t)[[attributes objectForKey:NSFilePosixPermissions] unsignedIntValue];
    if (mkdir([path fileSystemRepresentation], mode) != 0) {
        if (create && errno == EEXIST && [self fileExistsAtPath:path isDirectory:&dir] && dir)
            return YES;
        FSetError(error, FPosixError(errno, path));
        return NO;
    }
    return YES;
}
- (BOOL)createDirectoryAtURL:(NSURL *)url withIntermediateDirectories:(BOOL)create attributes:(NSDictionary *)attributes
                       error:(NSError **)error
{
    return [self createDirectoryAtPath:[url path] withIntermediateDirectories:create attributes:attributes error:error];
}
- (BOOL)createFileAtPath:(NSString *)path contents:(NSData *)data attributes:(NSDictionary *)attr
{
    return [data ?: [NSData data] writeToFile:path atomically:YES];
}
- (NSData *)contentsAtPath:(NSString *)path { return [NSData dataWithContentsOfFile:path]; }
- (BOOL)contentsEqualAtPath:(NSString *)a andPath:(NSString *)b
{
    NSData *x = [NSData dataWithContentsOfFile:a], *y = [NSData dataWithContentsOfFile:b];
    return x && y && [x isEqualToData:y];
}
- (NSArray *)contentsOfDirectoryAtPath:(NSString *)path error:(NSError **)error
{
    DIR *d = opendir([path fileSystemRepresentation]);
    if (!d) {
        FSetError(error, FPosixError(errno, path));
        return nil;
    }
    NSMutableArray *names = [NSMutableArray array];
    struct dirent *e;
    while ((e = readdir(d))) {
        if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, ".."))
            continue;
        [names addObject:[NSString stringWithUTF8String:e->d_name]];
    }
    closedir(d);
    [names sortUsingSelector:@selector(compare:)];
    return names;
}
- (NSArray *)contentsOfDirectoryAtURL:(NSURL *)url includingPropertiesForKeys:(NSArray *)keys options:(NSUInteger)mask
                                error:(NSError **)error
{
    NSArray *names = [self contentsOfDirectoryAtPath:[url path] error:error];
    if (!names)
        return nil;
    NSMutableArray *urls = [NSMutableArray array];
    for (NSString *n in names) {
        if ((mask & 4) && [n hasPrefix:@"."]) /* NSDirectoryEnumerationSkipsHiddenFiles */
            continue;
        [urls addObject:[url URLByAppendingPathComponent:n]];
    }
    return urls;
}
- (void)collect:(NSString *)base prefix:(NSString *)prefix into:(NSMutableArray *)out
{
    for (NSString *n in [self contentsOfDirectoryAtPath:base error:NULL]) {
        NSString *rel = prefix ? [prefix stringByAppendingPathComponent:n] : n;
        [out addObject:rel];
        struct stat st;
        NSString *full = [base stringByAppendingPathComponent:n];
        if (lstat([full fileSystemRepresentation], &st) == 0 && S_ISDIR(st.st_mode))
            [self collect:full prefix:rel into:out];
    }
}
- (NSArray *)subpathsOfDirectoryAtPath:(NSString *)path error:(NSError **)error
{
    BOOL dir = NO;
    if (![self fileExistsAtPath:path isDirectory:&dir] || !dir) {
        FSetError(error, FPosixError(dir ? ENOTDIR : ENOENT, path));
        return nil;
    }
    NSMutableArray *out = [NSMutableArray array];
    [self collect:path prefix:nil into:out];
    return out;
}
- (NSArray *)subpathsAtPath:(NSString *)path { return [self subpathsOfDirectoryAtPath:path error:NULL]; }
- (BOOL)removeItemAtPath:(NSString *)path error:(NSError **)error
{
    if (!delegate_allows(self, @selector(fileManager:shouldRemoveItemAtPath:),
                         @selector(fileManager:shouldRemoveItemAtURL:), path, nil))
        return YES;
    file_operation_depth++;
    BOOL ok = [self _ferryRemoveItemAtPath:path error:error];
    file_operation_depth--;
    return ok;
}
- (BOOL)_ferryRemoveItemAtPath:(NSString *)path error:(NSError **)error
{
    struct stat st;
    const char *fs = [path fileSystemRepresentation];
    if (lstat(fs, &st) != 0) {
        FSetError(error, FPosixError(errno, path));
        return NO;
    }
    if (S_ISDIR(st.st_mode)) {
        for (NSString *n in [self contentsOfDirectoryAtPath:path error:NULL])
            if (![self removeItemAtPath:[path stringByAppendingPathComponent:n] error:error])
                return NO;
        if (rmdir(fs) != 0) {
            FSetError(error, FPosixError(errno, path));
            return NO;
        }
        return YES;
    }
    if (unlink(fs) != 0) {
        FSetError(error, FPosixError(errno, path));
        return NO;
    }
    return YES;
}
- (BOOL)removeItemAtURL:(NSURL *)url error:(NSError **)error { return [self removeItemAtPath:[url path] error:error]; }
- (BOOL)copyItemAtPath:(NSString *)src toPath:(NSString *)dst error:(NSError **)error
{
    if (!delegate_allows(self, @selector(fileManager:shouldCopyItemAtPath:toPath:),
                         @selector(fileManager:shouldCopyItemAtURL:toURL:), src, dst))
        return YES;
    file_operation_depth++;
    BOOL ok = [self _ferryCopyItemAtPath:src toPath:dst error:error];
    file_operation_depth--;
    return ok;
}
- (BOOL)_ferryCopyItemAtPath:(NSString *)src toPath:(NSString *)dst error:(NSError **)error
{
    struct stat st;
    if (lstat([src fileSystemRepresentation], &st) != 0) {
        FSetError(error, FPosixError(errno, src));
        return NO;
    }
    if (lstat([dst fileSystemRepresentation], &(struct stat){0}) == 0) {
        FSetError(error, FPosixError(EEXIST, dst));
        return NO;
    }
    if (S_ISLNK(st.st_mode)) {
        char target[4096];
        ssize_t n = readlink([src fileSystemRepresentation], target, sizeof target - 1);
        if (n < 0 || (target[n] = 0, symlink(target, [dst fileSystemRepresentation])) != 0) {
            FSetError(error, FPosixError(errno, dst));
            return NO;
        }
        return YES;
    }
    if (S_ISDIR(st.st_mode)) {
        if (mkdir([dst fileSystemRepresentation], st.st_mode & 07777) != 0) {
            FSetError(error, FPosixError(errno, dst));
            return NO;
        }
        for (NSString *n in [self contentsOfDirectoryAtPath:src error:NULL])
            if (![self copyItemAtPath:[src stringByAppendingPathComponent:n]
                               toPath:[dst stringByAppendingPathComponent:n]
                                error:error])
                return NO;
        /* the folder's times and extended attributes, once what it holds is in */
        copyfile([src fileSystemRepresentation], [dst fileSystemRepresentation], NULL,
                 COPYFILE_STAT | COPYFILE_XATTR);
        return YES;
    }
    /* A file's data streamed (cloned where the file system can), with its
     * mode, times and extended attributes, as a Mac's copy keeps them: UTM
     * tells a copy is up to date by its modification date (freemac 1.310),
     * and a big file isn't read into memory whole. */
    if (copyfile([src fileSystemRepresentation], [dst fileSystemRepresentation], NULL,
                 COPYFILE_DATA | COPYFILE_STAT | COPYFILE_XATTR | COPYFILE_EXCL) != 0) {
        int e = errno;
        FSetError(error, FPosixError(e, access([src fileSystemRepresentation], R_OK) == 0 ? dst : src));
        return NO;
    }
    return YES;
}
- (BOOL)moveItemAtPath:(NSString *)src toPath:(NSString *)dst error:(NSError **)error
{
    if (!delegate_allows(self, @selector(fileManager:shouldMoveItemAtPath:toPath:),
                         @selector(fileManager:shouldMoveItemAtURL:toURL:), src, dst))
        return YES;
    file_operation_depth++;
    BOOL ok = [self _ferryMoveItemAtPath:src toPath:dst error:error];
    file_operation_depth--;
    return ok;
}
- (BOOL)_ferryMoveItemAtPath:(NSString *)src toPath:(NSString *)dst error:(NSError **)error
{
    if (lstat([dst fileSystemRepresentation], &(struct stat){0}) == 0) {
        FSetError(error, FPosixError(EEXIST, dst));
        return NO;
    }
    if (rename([src fileSystemRepresentation], [dst fileSystemRepresentation]) == 0)
        return YES;
    if (errno != EXDEV) {
        FSetError(error, FPosixError(errno, src));
        return NO;
    }
    return [self copyItemAtPath:src toPath:dst error:error] && [self removeItemAtPath:src error:error];
}
- (BOOL)copyItemAtURL:(NSURL *)src toURL:(NSURL *)dst error:(NSError **)error
{
    return [self copyItemAtPath:[src path] toPath:[dst path] error:error];
}
- (BOOL)moveItemAtURL:(NSURL *)src toURL:(NSURL *)dst error:(NSError **)error
{
    return [self moveItemAtPath:[src path] toPath:[dst path] error:error];
}
- (BOOL)createSymbolicLinkAtPath:(NSString *)path withDestinationPath:(NSString *)dest error:(NSError **)error
{
    if (symlink([dest fileSystemRepresentation], [path fileSystemRepresentation]) != 0) {
        FSetError(error, FPosixError(errno, path));
        return NO;
    }
    return YES;
}
- (NSString *)destinationOfSymbolicLinkAtPath:(NSString *)path error:(NSError **)error
{
    char buf[4096];
    ssize_t n = readlink([path fileSystemRepresentation], buf, sizeof buf - 1);
    if (n < 0) {
        FSetError(error, FPosixError(errno, path));
        return nil;
    }
    return FStringFromUTF8(buf, n);
}
- (NSDictionary *)attributesOfItemAtPath:(NSString *)path error:(NSError **)error
{
    return FFileAttributes(path, error); /* NSFileAccess.m */
}
/* An app group's shared folder: on a Mac in ~/Library/Group Containers,
 * here beside the apps' own folders, made when first asked for (freemac
 * 1.278, NetNewsWire). */
- (NSURL *)containerURLForSecurityApplicationGroupIdentifier:(NSString *)groupIdentifier
{
    if (![groupIdentifier isKindOfClass:[NSString class]] || ![groupIdentifier length] ||
        [groupIdentifier rangeOfString:@"/"].location != NSNotFound || [groupIdentifier hasPrefix:@"."])
        return nil;
    NSString *dir = [[FUserFolder(NSApplicationSupportDirectory) stringByAppendingPathComponent:@"Group Containers"]
        stringByAppendingPathComponent:groupIdentifier];
    [self createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    return [NSURL fileURLWithPath:dir isDirectory:YES];
}
- (NSArray *)URLsForDirectory:(NSSearchPathDirectory)directory inDomains:(NSSearchPathDomainMask)mask
{
    NSMutableArray *a = [NSMutableArray array];
    for (NSString *p in NSSearchPathForDirectoriesInDomains(directory, mask, YES))
        [a addObject:[NSURL fileURLWithPath:p isDirectory:YES]];
    return a;
}
- (NSURL *)URLForDirectory:(NSSearchPathDirectory)directory inDomain:(NSSearchPathDomainMask)domain
         appropriateForURL:(NSURL *)url create:(BOOL)create error:(NSError **)error
{
    if (directory == NSItemReplacementDirectory)
        return replacement_directory(url, error);
    NSURL *u = [[self URLsForDirectory:directory inDomains:domain] firstObject];
    if (u && create && ![self createDirectoryAtURL:u withIntermediateDirectories:YES attributes:nil error:error])
        return nil;
    return u;
}
- (NSString *)stringWithFileSystemRepresentation:(const char *)s length:(NSUInteger)len
{
    return FStringFromUTF8(s, len);
}
- (const char *)fileSystemRepresentationWithPath:(NSString *)path { return [path fileSystemRepresentation]; }
@end
