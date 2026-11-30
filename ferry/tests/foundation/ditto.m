/* SPDX-License-Identifier: GPL-3.0-or-later
 * /usr/bin/ditto as an updater runs it (freemac 1.289, Ferry 0.112.0):
 * Sparkle unpacks a downloaded zip with "ditto -x -k - DEST", the zip on
 * standard input. Ferry stands in for ditto: a program kept executable, a
 * file stored and one deflated, a symbolic link, an empty folder, and the
 * Mac's own __MACOSX folder left out; an entry whose name climbs out of
 * the destination is left out and the rest unpacked; copying a folder with
 * "ditto SRC DEST"; and making an archive (-c), which isn't offered, fails.
 * Arguments: the good zip, the bad zip, and a folder to work in. */
#import <Foundation/Foundation.h>
#include <sys/stat.h>

static int ditto(NSArray *args, NSString *input)
{
    NSTask *t = [[NSTask alloc] init];
    t.executableURL = [NSURL fileURLWithPath:@"/usr/bin/ditto"];
    t.arguments = args;
    t.standardOutput = [NSFileHandle fileHandleWithNullDevice];
    t.standardError = [NSFileHandle fileHandleWithNullDevice];
    if (input)
        t.standardInput = [NSFileHandle fileHandleForReadingAtPath:input];
    NSError *e = nil;
    if (![t launchAndReturnError:&e])
        return -1;
    [t waitUntilExit];
    return t.terminationStatus;
}

static void show(NSString *dir)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *all = [[fm subpathsOfDirectoryAtPath:dir error:NULL] sortedArrayUsingSelector:@selector(compare:)];
    for (NSString *rel in all) {
        NSString *p = [dir stringByAppendingPathComponent:rel];
        struct stat st;
        lstat(p.fileSystemRepresentation, &st);
        if (S_ISLNK(st.st_mode))
            printf("  %s -> %s\n", rel.UTF8String, [fm destinationOfSymbolicLinkAtPath:p error:NULL].UTF8String);
        else if (S_ISDIR(st.st_mode))
            printf("  %s/\n", rel.UTF8String);
        else
            printf("  %s (%lld bytes%s)\n", rel.UTF8String, (long long)st.st_size,
                   (st.st_mode & 0111) ? ", executable" : "");
    }
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        if (argc < 4)
            return 2;
        NSString *good = @(argv[1]), *bad = @(argv[2]), *work = @(argv[3]);
        NSString *out = [work stringByAppendingPathComponent:@"out"];
        int status = ditto(@[ @"-x", @"-k", @"-", out ], good);
        printf("unpacked from standard input: exit %d\n", status);
        show(out);

        NSString *bout = [work stringByAppendingPathComponent:@"bad"];
        status = ditto(@[ @"-x", @"-k", bad, bout ], nil);
        printf("a name climbing out: exit %d, written outside: %s\n", status,
               [[NSFileManager defaultManager] fileExistsAtPath:[work stringByAppendingPathComponent:@"evil"]]
                   ? "yes"
                   : "no");
        show(bout);

        NSString *copy = [work stringByAppendingPathComponent:@"copy"];
        status = ditto(@[ out, copy ], nil);
        printf("copied a folder: exit %d\n", status);
        show(copy);

        status = ditto(@[ @"-c", @"-k", out, [work stringByAppendingPathComponent:@"new.zip"] ], nil);
        printf("making an archive: exit %s\n", status ? "non-zero" : "0");
    }
    return 0;
}
