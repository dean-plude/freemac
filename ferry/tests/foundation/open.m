/* SPDX-License-Identifier: GPL-3.0-or-later
 * /usr/bin/open as a Mac app runs it (freemac 1.299, Ferry 0.120.0):
 * AltTab starts itself again with "open APP". Ferry stands in for open:
 * an app named with -a, found in ~/Applications, gets the files and the
 * arguments after --args; one found by its identifier with -b; one given
 * by its path; and an app or a file that isn't there is an error.
 * Arguments: the folder to work in, which holds Applications/Hello.app,
 * a program that writes what it was given to got.txt there. */
#import <Foundation/Foundation.h>

static NSString *home;

static int open_(NSArray *args)
{
    NSTask *t = [[NSTask alloc] init];
    t.executableURL = [NSURL fileURLWithPath:@"/usr/bin/open"];
    t.arguments = args;
    NSMutableDictionary *env = [[[NSProcessInfo processInfo] environment] mutableCopy];
    env[@"HOME"] = home;
    t.environment = env;
    t.standardOutput = [NSFileHandle fileHandleWithNullDevice];
    t.standardError = [NSFileHandle fileHandleWithNullDevice];
    NSError *e = nil;
    if (![t launchAndReturnError:&e])
        return -1;
    [t waitUntilExit];
    return t.terminationStatus;
}

static void got(const char *what, int status)
{
    NSString *file = [home stringByAppendingPathComponent:@"got.txt"];
    NSString *s = [NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:NULL];
    printf("%s: exit %d, the app got: %s", what, status, s ? s.UTF8String : "(not started)\n");
    [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        if (argc < 2)
            return 2;
        home = @(argv[1]);
        NSString *app = [home stringByAppendingPathComponent:@"Applications/Hello.app"];
        got("open -W -a Hello --args one two", open_(@[ @"-W", @"-a", @"Hello", @"--args", @"one", @"two" ]));
        got("open -W -a hello.app note.txt", open_(@[ @"-W", @"-a", @"hello.app", @"note.txt" ]));
        got("open -W -b org.freemac.test.hello", open_(@[ @"-W", @"-b", @"org.freemac.test.hello" ]));
        got("open -W -n PATH", open_(@[ @"-W", @"-n", app ]));
        got("open -a Missing", open_(@[ @"-a", @"Missing" ]));
        got("open -b org.example.missing", open_(@[ @"-b", @"org.example.missing" ]));
        got("open /no/such/file", open_(@[ @"/no/such/file" ]));
        got("open with nothing", open_(@[]));
    }
    return 0;
}
