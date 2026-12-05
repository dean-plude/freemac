/* The Mac's defaults command as Mac programs run it (freemac 1.343): this
 * system has none, so a program that starts /usr/bin/defaults gets
 * Ferry's own. Gramps reads the user's locale and languages with it as it
 * starts; a setting written with it reaches NSUserDefaults, and one an app
 * saved reads back with it. Run with LANG=fr_FR.UTF-8 and a home of its
 * own. */
#import <Foundation/Foundation.h>
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>

static NSString *task(NSArray *args, int *status)
{
    NSTask *t = [[NSTask alloc] init];
    [t setLaunchPath:@"/usr/bin/defaults"];
    [t setArguments:args];
    NSPipe *out = [NSPipe pipe];
    [t setStandardOutput:out];
    [t setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    [t launch];
    NSData *data = [[out fileHandleForReading] readDataToEndOfFile];
    [t waitUntilExit];
    *status = [t terminationStatus];
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

/* as Python's subprocess starts it: fork, then execv */
static NSString *forked(char *const argv[])
{
    int fds[2];
    pipe(fds);
    fflush(stdout);
    pid_t pid = fork();
    if (pid == 0) {
        dup2(fds[1], 1);
        close(fds[0]);
        execv("/usr/bin/defaults", argv);
        _exit(127);
    }
    close(fds[1]);
    NSData *data = [[[NSFileHandle alloc] initWithFileDescriptor:fds[0] closeOnDealloc:YES] readDataToEndOfFile];
    int st;
    waitpid(pid, &st, 0);
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

static void show(const char *what, NSString *s)
{
    printf("%s: [%s]\n", what, [[s stringByReplacingOccurrencesOfString:@"\n" withString:@"|"] UTF8String]);
}

int main(void)
{
    @autoreleasepool {
        int status;
        show("locale", task(@[ @"read", @"-g", @"AppleLocale" ], &status));
        show("languages", task(@[ @"read", @"-g", @"AppleLanguages" ], &status));
        char *argv[] = {"defaults", "read", "-g", "AppleLocale", NULL};
        show("locale, forked", forked(argv));
        NSString *out = task(@[ @"read", @"-g", @"AppleCollationOrder" ], &status);
        printf("a missing key: status %d, %lu bytes out\n", status, (unsigned long)[out length]);

        /* written with the command, seen by the app */
        task(@[ @"write", @"-g", @"AppleMeasurementUnits", @"Centimeters" ], &status);
        printf("global written: %d, the app sees %s\n", status,
               [[[NSUserDefaults standardUserDefaults] stringForKey:@"AppleMeasurementUnits"] UTF8String]);
        NSString *me = [[NSProcessInfo processInfo] processName];
        task(@[ @"write", me, @"Count", @"-int", @"7" ], &status);
        NSUserDefaults *mine = [[NSUserDefaults alloc] initWithSuiteName:me];
        printf("the app's own written: %d, it reads %ld\n", status, (long)[mine integerForKey:@"Count"]);

        /* saved by the app, read with the command */
        NSUserDefaults *other = [[NSUserDefaults alloc] initWithSuiteName:@"org.example.saved"];
        [other setObject:@[ @"one", @"two words" ] forKey:@"Recent"];
        [other setBool:YES forKey:@"Shown"];
        [other synchronize];
        show("read back", task(@[ @"read", @"org.example.saved" ], &status));
        show("its type", task(@[ @"read-type", @"org.example.saved", @"Shown" ], &status));
        task(@[ @"delete", @"org.example.saved", @"Shown" ], &status);
        show("after a delete", task(@[ @"read", @"org.example.saved", @"Shown" ], &status));
        printf("its status: %d\n", status);
        show("domains", task(@[ @"domains" ], &status));
    }
    return 0;
}
