/* SPDX-License-Identifier: GPL-3.0-or-later
 * NetFS (freemac 1.400, Ferry 0.216.0): mounting a network share the
 * desktop's way, with GIO's "gio mount", and giving back the folder the
 * share appears at. What each call does is in sdk/include/NetFS/NetFS.h. */
#import "FInternal.h"
#include <NetFS/NetFS.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <spawn.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

const CFStringRef kNetFSUseGuestKey = CFSTR("Guest");
const CFStringRef kNetFSAllowLoopbackKey = CFSTR("AllowLoopback");
const CFStringRef kNetFSNoUserPreferencesKey = CFSTR("NoUserPreferences");
const CFStringRef kNetFSForceNewSessionKey = CFSTR("ForceNewSession");
const CFStringRef kNetFSUseAuthenticationInfoKey = CFSTR("UseAuthenticationInfo");
const CFStringRef kNetFSAuthenticationInfoKey = CFSTR("AuthenticationInfo");
const CFStringRef kNAUIOptionKey = CFSTR("UIOption");
const CFStringRef kNAUIOptionNoUI = CFSTR("NoUI");
const CFStringRef kNAUIOptionAllowUI = CFSTR("AllowUI");
const CFStringRef kNAUIOptionForceUI = CFSTR("ForceUI");
const CFStringRef kNetFSMountFlagsKey = CFSTR("MountFlags");
const CFStringRef kNetFSAllowSubMountsKey = CFSTR("AllowSubMounts");
const CFStringRef kNetFSSoftMountKey = CFSTR("SoftMount");
const CFStringRef kNetFSMountAtMountDirKey = CFSTR("MountAtMountDir");
const CFStringRef kNetFSMountedWithAuthenticationInfoKey = CFSTR("MountedWithAuthenticationInfo");

char *NetFSCFStringtoCString(CFStringRef string)
{
    if (!string)
        return NULL;
    return strdup([(NSString *)string UTF8String] ?: "");
}

/* the gio program: $FERRY_NETFS_GIO, else gio on the PATH */
static NSString *gio_program(void)
{
    const char *forced = getenv("FERRY_NETFS_GIO");
    if (forced && *forced)
        return @(forced);
    const char *path = getenv("PATH");
    for (NSString *dir in [@(path && *path ? path : "/usr/local/bin:/usr/bin:/bin") componentsSeparatedByString:@":"]) {
        NSString *p = [dir stringByAppendingPathComponent:@"gio"];
        if ([dir length] && access([p fileSystemRepresentation], X_OK) == 0)
            return p;
    }
    return nil;
}

/* Runs PROGRAM ARGS with INPUT on its standard input; its standard output
 * in *OUT (and its errors after it), and its exit status. */
static int run(NSString *program, NSArray *args, NSString *input, NSString **out)
{
    int in[2], o[2];
    if (pipe(in) < 0)
        return -1;
    if (pipe(o) < 0) {
        close(in[0]);
        close(in[1]);
        return -1;
    }
    NSUInteger n = [args count];
    char **argv = calloc(n + 2, sizeof *argv);
    argv[0] = (char *)[program fileSystemRepresentation];
    for (NSUInteger i = 0; i < n; i++)
        argv[i + 1] = (char *)[[args objectAtIndex:i] UTF8String];
    posix_spawn_file_actions_t fa;
    posix_spawn_file_actions_init(&fa);
    posix_spawn_file_actions_adddup2(&fa, in[0], 0);
    posix_spawn_file_actions_adddup2(&fa, o[1], 1);
    posix_spawn_file_actions_adddup2(&fa, o[1], 2);
    posix_spawn_file_actions_addclose(&fa, in[1]);
    posix_spawn_file_actions_addclose(&fa, o[0]);
    pid_t pid = 0;
    int rc = posix_spawn(&pid, argv[0], &fa, NULL, argv, environ);
    posix_spawn_file_actions_destroy(&fa);
    free(argv);
    close(in[0]);
    close(o[1]);
    if (rc != 0) {
        close(in[1]);
        close(o[0]);
        return -1;
    }
    signal(SIGPIPE, SIG_IGN);
    const char *text = [input UTF8String] ?: "";
    size_t len = strlen(text), off = 0;
    while (off < len) {
        ssize_t w = write(in[1], text + off, len - off);
        if (w <= 0)
            break;
        off += (size_t)w;
    }
    close(in[1]);
    NSMutableData *data = [NSMutableData data];
    char buf[4096];
    ssize_t r;
    while ((r = read(o[0], buf, sizeof buf)) != 0) {
        if (r < 0) {
            if (errno == EINTR)
                continue;
            break;
        }
        [data appendBytes:buf length:(NSUInteger)r];
    }
    close(o[0]);
    int status = 0;
    while (waitpid(pid, &status, 0) < 0)
        if (errno != EINTR)
            return -1;
    if (out)
        *out = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease] ?: @"";
    return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

/* the folder GIO shows URI at, from "gio info"'s "local path:" line */
static NSString *local_path(NSString *gio, NSString *uri)
{
    NSString *out = nil;
    if (run(gio, @[ @"info", uri ], nil, &out) != 0)
        return nil;
    for (NSString *line in [out componentsSeparatedByString:@"\n"]) {
        NSString *t = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if ([t hasPrefix:@"local path:"])
            return [[t substringFromIndex:11] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    }
    return nil;
}

static BOOL on(CFDictionaryRef d, CFStringRef key)
{
    id v = d ? [(NSDictionary *)d objectForKey:(NSString *)key] : nil;
    return [v respondsToSelector:@selector(boolValue)] && [v boolValue];
}

/* the share's URI with the user name put in, as gio wants it */
static NSString *share_uri(NSURL *u, NSString *user)
{
    NSString *s = [u absoluteString];
    if (![user length] || [u user])
        return s;
    NSURLComponents *c = [NSURLComponents componentsWithURL:u resolvingAgainstBaseURL:NO];
    [c setUser:user];
    return [[c URL] absoluteString] ?: s;
}

static int mount_now(NSURL *u, NSString *user, NSString *password, CFDictionaryRef open, NSArray **points)
{
    *points = nil;
    if (!u)
        return EINVAL;
    NSString *scheme = [[u scheme] lowercaseString];
    if ([u isFileURL]) {
        BOOL dir = NO;
        if (![[NSFileManager defaultManager] fileExistsAtPath:[u path] isDirectory:&dir] || !dir)
            return ENOENT;
        *points = @[ [u path] ];
        return 0;
    }
    static NSSet *schemes;
    if (!schemes)
        schemes = [[NSSet alloc] initWithObjects:@"smb", @"cifs", @"nfs", @"ftp", @"sftp", @"dav", @"davs", @"webdav",
                                                 @"webdavs", nil];
    if (![schemes containsObject:scheme])
        return ENOTSUP;   /* afp, which Linux doesn't speak, among them */
    NSString *gio = gio_program();
    if (!gio)
        return ENOTSUP;
    NSString *uri = [u absoluteString];
    if ([scheme isEqualToString:@"cifs"])
        uri = [@"smb" stringByAppendingString:[uri substringFromIndex:4]];
    else if ([scheme hasPrefix:@"webdav"])
        uri = [@"dav" stringByAppendingString:[uri substringFromIndex:6]];
    BOOL guest = on(open, kNetFSUseGuestKey) || ![password length];
    NSString *already = local_path(gio, uri);
    if (already) {
        *points = @[ already ];
        return 0;
    }
    /* gio asks, on its input, for what it needs: a user, a domain, a
     * password, or whether to go in anonymously; the answers go in that order */
    NSString *answers = guest ? @"\n\n\n" : [NSString stringWithFormat:@"%@\n\n%@\n", user ?: @"", password];
    NSURL *as = [NSURL URLWithString:uri] ?: u;
    NSArray *args = guest ? @[ @"mount", @"--anonymous", share_uri(as, user) ] : @[ @"mount", share_uri(as, user) ];
    NSString *out = nil;
    int rc = run(gio, args, answers, &out);
    if (rc != 0) {
        NSString *low = [out lowercaseString];
        if ([low rangeOfString:@"password"].location != NSNotFound ||
            [low rangeOfString:@"permission denied"].location != NSNotFound ||
            [low rangeOfString:@"logon"].location != NSNotFound || [low rangeOfString:@"login"].location != NSNotFound)
            return EAUTH;
        if ([low rangeOfString:@"not supported"].location != NSNotFound)
            return ENOTSUP;
        return ENETUNREACH;
    }
    NSString *path = local_path(gio, uri);
    if (!path)
        return ENOTSUP;   /* mounted, but with no folder to show it at (no GVfs FUSE) */
    *points = @[ path ];
    return 0;
}

int NetFSMountURLSync(CFURLRef url, CFURLRef mountpath, CFStringRef user, CFStringRef passwd,
                      CFMutableDictionaryRef open_options, CFMutableDictionaryRef mount_options,
                      CFArrayRef *mountpoints)
{
    @autoreleasepool {
        NSArray *points = nil;
        int rc = mount_now((NSURL *)url, (NSString *)user, (NSString *)passwd, open_options, &points);
        if (mountpoints)
            *mountpoints = rc == 0 && points ? (CFArrayRef)[points copy] : NULL;
        return rc;
    }
}

/* ---- the same, on another thread ---- */

@interface FerryNetFSRequest : NSObject {
@public
    BOOL cancelled, reported;
}
@end
@implementation FerryNetFSRequest
@end

static NSMutableSet *pending_requests(void)
{
    static NSMutableSet *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ set = [[NSMutableSet alloc] init]; });
    return set;
}

int NetFSMountURLAsync(CFURLRef url, CFURLRef mountpath, CFStringRef user, CFStringRef passwd,
                       CFMutableDictionaryRef open_options, CFMutableDictionaryRef mount_options,
                       AsyncRequestID *requestID, dispatch_queue_t dispatchq, NetFSMountURLBlock mount_report)
{
    if (!url)
        return EINVAL;
    FerryNetFSRequest *req = [[FerryNetFSRequest alloc] init];
    @synchronized(pending_requests()) {
        [pending_requests() addObject:req];
    }
    if (requestID)
        *requestID = req;
    NSURL *u = [(NSURL *)url copy];
    NSString *name = [(NSString *)user copy], *word = [(NSString *)passwd copy];
    NSDictionary *open = [(NSDictionary *)open_options copy];
    dispatch_queue_t q = dispatchq ?: dispatch_get_main_queue();
    dispatch_retain(q);
    NetFSMountURLBlock report = [mount_report copy];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
      NSArray *points = nil;
      int rc;
      @autoreleasepool {
          rc = mount_now(u, name, word, (CFDictionaryRef)open, &points);
          [points retain];
      }
      dispatch_async(q, ^{
        BOOL was_cancelled;
        @synchronized(pending_requests()) {
            was_cancelled = req->cancelled;
            req->reported = YES;
            [pending_requests() removeObject:req];
        }
        if (report)
            report(was_cancelled ? ECANCELED : rc, req, was_cancelled || rc ? NULL : (CFArrayRef)points);
        [points release];
        [report release];
        [req release];
        [u release];
        [name release];
        [word release];
        [open release];
        dispatch_release(q);
      });
    });
    return 0;
}

int NetFSMountURLCancel(AsyncRequestID requestID)
{
    @synchronized(pending_requests()) {
        FerryNetFSRequest *req = (FerryNetFSRequest *)requestID;
        if (!req || ![pending_requests() containsObject:req])
            return EINVAL;
        req->cancelled = YES;
    }
    return 0;
}

/* GVfs's folders are named for their share: smb-share:server=HOST,share=NAME
 * and the like; anything else wasn't mounted here */
CFURLRef NetFSCopyURLForRemountingVolume(CFURLRef localPathURL)
{
    @autoreleasepool {
        NSString *path = [(NSURL *)localPathURL path];
        NSString *name = [path lastPathComponent];
        if (![[[path stringByDeletingLastPathComponent] lastPathComponent] isEqualToString:@"gvfs"])
            return NULL;
        NSRange colon = [name rangeOfString:@":"];
        if (colon.location == NSNotFound)
            return NULL;
        NSString *kind = [name substringToIndex:colon.location];
        NSMutableDictionary *fields = [NSMutableDictionary dictionary];
        for (NSString *pair in [[name substringFromIndex:NSMaxRange(colon)] componentsSeparatedByString:@","]) {
            NSRange eq = [pair rangeOfString:@"="];
            if (eq.location != NSNotFound)
                [fields setObject:[pair substringFromIndex:NSMaxRange(eq)] forKey:[pair substringToIndex:eq.location]];
        }
        NSString *host = [fields objectForKey:@"host"] ?: [fields objectForKey:@"server"];
        if (!host)
            return NULL;
        NSString *scheme = [kind hasPrefix:@"smb"] ? @"smb" : kind;
        NSMutableString *s = [NSMutableString stringWithFormat:@"%@://", scheme];
        if ([fields objectForKey:@"user"])
            [s appendFormat:@"%@@", [fields objectForKey:@"user"]];
        [s appendString:host];
        if ([fields objectForKey:@"port"])
            [s appendFormat:@":%@", [fields objectForKey:@"port"]];
        if ([fields objectForKey:@"share"])
            [s appendFormat:@"/%@", [fields objectForKey:@"share"]];
        NSURL *u = [NSURL URLWithString:s];
        return u ? (CFURLRef)[u retain] : NULL;
    }
}
