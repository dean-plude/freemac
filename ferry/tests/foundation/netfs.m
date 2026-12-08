/* SPDX-License-Identifier: GPL-3.0-or-later
 * NetFS (freemac 1.400): a folder on this computer "mounts" at itself; an
 * SMB share is mounted by gio (here the stand-in fake_gio.sh), as a guest
 * or with a name and password, and comes back as its GVfs folder, once
 * mounted found again without mounting twice; an unreachable host, a wrong
 * password, AFP and a scheme nobody mounts each give their error; the
 * asynchronous call reports on the queue it was given, and a cancelled one
 * reports ECANCELED; a GVfs folder gives back the share it came from. */
#import <Foundation/Foundation.h>
#include <NetFS/NetFS.h>
#include <errno.h>

static const char *dir;

static void sync_mount(const char *what, NSString *url, NSString *user, NSString *pass, NSDictionary *open)
{
    CFArrayRef points = NULL;
    NSMutableDictionary *o = open ? [[open mutableCopy] autorelease] : nil;
    int rc = NetFSMountURLSync((CFURLRef)[NSURL URLWithString:url], NULL, (CFStringRef)user, (CFStringRef)pass,
                               (CFMutableDictionaryRef)o, NULL, &points);
    NSString *first = points && CFArrayGetCount(points) ? (NSString *)CFArrayGetValueAtIndex(points, 0) : nil;
    if ([first hasPrefix:@(dir)])
        first = [@"<dir>" stringByAppendingString:[first substringFromIndex:strlen(dir)]];
    printf("%s: %d%s%s\n", what, rc, first ? ", at " : "", first ? [first UTF8String] : "");
    if (points)
        CFRelease(points);
}

int main(void)
{
    @autoreleasepool {
        dir = getenv("FERRY_FAKE_GIO_DIR");
        NSString *tmp = NSTemporaryDirectory();
        CFArrayRef points = NULL;
        int rc = NetFSMountURLSync((CFURLRef)[NSURL fileURLWithPath:tmp], NULL, NULL, NULL, NULL, NULL, &points);
        printf("a folder here: %d, mounts at itself %d\n", rc,
               points && [(NSString *)CFArrayGetValueAtIndex(points, 0) isEqualToString:[[NSURL fileURLWithPath:tmp] path]]);
        if (points)
            CFRelease(points);
        rc = NetFSMountURLSync((CFURLRef)[NSURL fileURLWithPath:@"/no/such/folder"], NULL, NULL, NULL, NULL, NULL, &points);
        printf("a folder that isn't there: %d (ENOENT %d)\n", rc, ENOENT);

        sync_mount("smb share as a guest", @"smb://nas/music", nil, nil, @{(id)kNetFSUseGuestKey : @YES});
        sync_mount("the same share again", @"smb://nas/music", nil, nil, nil);
        sync_mount("smb share with a name and password", @"smb://nas/photos", @"sam", @"secret", nil);
        sync_mount("a wrong password", @"smb://nas/private", @"sam", @"wrong", nil);
        printf("  (EAUTH %d)\n", EAUTH);
        sync_mount("a host that can't be reached", @"smb://badhost/share", nil, nil, nil);
        printf("  (ENETUNREACH %d)\n", ENETUNREACH);
        sync_mount("cifs, which is smb", @"cifs://nas/backup", nil, nil, nil);
        sync_mount("afp", @"afp://oldmac/share", nil, nil, nil);
        sync_mount("a web page", @"https://example.com/", nil, nil, nil);
        printf("  (ENOTSUP %d)\n", ENOTSUP);
        NSString *log = [NSString stringWithContentsOfFile:[@(dir) stringByAppendingPathComponent:@"log"]
                                                  encoding:NSUTF8StringEncoding error:NULL];
        printf("gio was asked:\n%s", [log UTF8String]);

        /* asynchronous */
        dispatch_queue_t q = dispatch_queue_create("netfs.test", NULL);
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        __block int status = -1, onq = 0;
        __block NSString *at = nil;
        __block AsyncRequestID req = NULL;
        rc = NetFSMountURLAsync((CFURLRef)[NSURL URLWithString:@"smb://nas/videos"], NULL, NULL, NULL, NULL, NULL, &req,
                                q, ^(int st, AsyncRequestID r, CFArrayRef mp) {
                                  status = st;
                                  onq = r == req;
                                  at = mp ? [[(NSString *)CFArrayGetValueAtIndex(mp, 0) lastPathComponent] retain] : nil;
                                  dispatch_semaphore_signal(done);
                                });
        dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC));
        printf("mounted later: started %d, reported %d for its request %d, at %s\n", rc, status, onq, [at UTF8String]);
        dispatch_suspend(q);   /* the report waits until the cancel is in */
        rc = NetFSMountURLAsync((CFURLRef)[NSURL URLWithString:@"smb://nas/games"], NULL, NULL, NULL, NULL, NULL, &req, q,
                                ^(int st, AsyncRequestID r, CFArrayRef mp) {
                                  status = st;
                                  onq = mp == NULL;
                                  dispatch_semaphore_signal(done);
                                });
        printf("cancelled: %d", NetFSMountURLCancel(req));
        dispatch_resume(q);
        dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC));
        printf(", reported %d (ECANCELED %d) with no mount points %d\n", status, ECANCELED, onq);
        printf("cancelling it again: %d\n", NetFSMountURLCancel(req));

        NSURL *g = [NSURL fileURLWithPath:@"/run/user/1000/gvfs/smb-share:server=nas,share=music,user=sam"];
        CFURLRef back = NetFSCopyURLForRemountingVolume((CFURLRef)g);
        printf("share of a GVfs folder: %s\n", back ? [[(NSURL *)back absoluteString] UTF8String] : "none");
        if (back)
            CFRelease(back);
        printf("share of the home folder: %s\n",
               NetFSCopyURLForRemountingVolume((CFURLRef)[NSURL fileURLWithPath:NSHomeDirectory()]) ? "some" : "none");
        char *c = NetFSCFStringtoCString(CFSTR("Música"));
        printf("C string: %s\n", c);
        free(c);
    }
    return 0;
}
