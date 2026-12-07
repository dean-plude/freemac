/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Sloth (freemac 1.379), which lists the files each process has open,
 * asks of the system: lsof at the Mac's /usr/sbin/lsof, listing processes
 * and not their threads, with each file's device in the Mac's form, which
 * matches stat's st_dev and getfsstat's volume ids; the process's own name,
 * as ps and lsof show it; user and group names from their numbers; and a
 * file's kind through the metadata calls, which AppKit knows the kinds
 * for. No display is needed. */
#import <Cocoa/Cocoa.h>
#import <CoreServices/CoreServices.h>
#include <grp.h>
#include <pthread.h>
#include <pwd.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>

static void *nap(void *arg)
{
    (void)arg;
    sleep(5);
    return NULL;
}

static NSString *run_lsof(NSArray *args)
{
    NSTask *t = [NSTask new];
    t.launchPath = @"/usr/sbin/lsof";
    t.arguments = args;
    NSPipe *p = [NSPipe pipe];
    t.standardOutput = p;
    t.standardError = [NSFileHandle fileHandleWithNullDevice];
    [t launch];
    NSData *d = [p.fileHandleForReading readDataToEndOfFile];
    [t waitUntilExit];
    return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        (void)argc;
        /* the process's name: the program's own */
        char comm[32] = "";
        FILE *f = fopen("/proc/self/comm", "r");
        if (f) {
            fgets(comm, sizeof comm, f);
            fclose(f);
        }
        comm[strcspn(comm, "\n")] = 0;
        const char *base = strrchr(argv[0], '/') ? strrchr(argv[0], '/') + 1 : argv[0];
        printf("process named after the program: %s\n", strncmp(comm, base, 15) == 0 ? "yes" : comm);

        /* the root volume's id is the device number stat gives its files */
        struct stat st;
        stat("/", &st);
        int n = getfsstat(NULL, 0, MNT_NOWAIT);
        struct statfs *fs = calloc((size_t)n, sizeof *fs);
        n = getfsstat(fs, n * (int)sizeof *fs, MNT_NOWAIT);
        int root = -1;
        for (int i = 0; i < n; i++)
            if (!strcmp(fs[i].f_mntonname, "/"))
                root = i;
        printf("root volume found: %s\n", root >= 0 ? "yes" : "no");
        printf("its id is st_dev: %s\n", root >= 0 && fs[root].f_fsid.val[0] == (int32_t)st.st_dev ? "yes" : "no");
        printf("device numbers are positive: %s\n", (int32_t)st.st_dev >= 0 ? "yes" : "no");
        free(fs);

        /* user and group names */
        printf("user 0: %s, group 0: %s\n", user_from_uid(0, 0), group_from_gid(0, 0));
        printf("no such user, as a number: %s\n", user_from_uid(54321, 0));
        printf("no such user, asked for nothing: %s\n", user_from_uid(54321, 1) ? "a name" : "NULL");

        /* lsof where a Mac keeps it */
        printf("/usr/sbin/lsof there: %s\n", access("/usr/sbin/lsof", X_OK) == 0 ? "yes" : "no");
        pthread_t th;
        pthread_create(&th, NULL, nap, NULL);
        NSString *pid = [NSString stringWithFormat:@"%d", getpid()];
        NSString *out = run_lsof(@[ @"-F", @"pcfD", @"-p", pid ]);
        NSUInteger procs = 0, matching = 0;
        NSString *want = [NSString stringWithFormat:@"D0x%x", (unsigned)st.st_dev];
        for (NSString *line in [out componentsSeparatedByString:@"\n"]) {
            if ([line hasPrefix:@"p"])
                procs++;
            if ([line isEqualToString:want])
                matching++;
        }
        printf("lsof lists this process once, threads and all: %s\n", procs == 1 ? "yes" : "no");
        printf("its files' device is st_dev: %s\n", matching > 0 ? "yes" : "no");

        /* a file's kind */
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"sloth-note.txt"];
        [@"hello" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        MDItemRef item = MDItemCreateWithURL(NULL, (__bridge CFURLRef)[NSURL fileURLWithPath:path]);
        NSString *kind = CFBridgingRelease(MDItemCopyAttribute(item, kMDItemContentType));
        printf("content type: %s\n", kind.UTF8String);
        NSDictionary *attrs =
            CFBridgingRelease(MDItemCopyAttributes(item, (__bridge CFArrayRef) @[ (__bridge NSString *)kMDItemContentType ]));
        printf("attributes: %s\n", [attrs[(__bridge NSString *)kMDItemContentType] UTF8String]);
        CFRelease(item);
        unlink(path.fileSystemRepresentation);
    }
    return 0;
}
