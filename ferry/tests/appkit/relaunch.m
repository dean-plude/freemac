/* SPDX-License-Identifier: GPL-3.0-or-later
 * Starting another Mac app and seeing it end (freemac 1.289), as Sparkle's
 * progress agent does: it waits, by key-value observing, for the app it is
 * updating to quit, then opens the updated app's folder to start it again.
 * Opening a Mac app's folder starts that app under Ferry, launching it by
 * its path does too, and an observer of isTerminated hears when it ends.
 * The same program is the app started: in a bundle named Child, it writes
 * a line to the file in FERRY_TEST_MARK and ends. */
#import <Cocoa/Cocoa.h>

@interface Watcher : NSObject
@property int changes;
@end
@implementation Watcher
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change
                       context:(void *)context
{
    if ([object isTerminated])
        self.changes++;
}
@end

static NSString *mark;

static BOOL wait_for_lines(NSUInteger n)
{
    for (int i = 0; i < 300; i++) {
        NSString *s = [NSString stringWithContentsOfFile:mark encoding:NSUTF8StringEncoding error:NULL];
        if ([[s componentsSeparatedByString:@"\n"] count] > n)
            return YES;
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    }
    return NO;
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        mark = [[[NSProcessInfo processInfo] environment] objectForKey:@"FERRY_TEST_MARK"];
        NSString *me = [[[NSBundle mainBundle] bundlePath] lastPathComponent];
        if ([me isEqualToString:@"Child.app"]) {
            FILE *f = fopen(mark.fileSystemRepresentation, "a");
            fprintf(f, "started\n");
            fclose(f);
            if (argc > 1 && !strcmp(argv[1], "--linger"))
                sleep(1);
            return 0;
        }
        NSString *child = [[[[NSBundle mainBundle] bundlePath] stringByDeletingLastPathComponent]
            stringByAppendingPathComponent:@"Child.app"];
        NSWorkspace *ws = [NSWorkspace sharedWorkspace];

        BOOL ok = [ws openURL:[NSURL fileURLWithPath:child isDirectory:YES]];
        printf("opened the app's folder: %s, it started: %s\n", ok ? "yes" : "no", wait_for_lines(1) ? "yes" : "no");

        ok = [ws launchApplication:child];
        printf("launched it by its path: %s, it started: %s\n", ok ? "yes" : "no", wait_for_lines(2) ? "yes" : "no");
        printf("a folder that isn't an app: %s\n",
               [ws launchApplication:[[NSBundle mainBundle] resourcePath] ?: @"/nonexistent.app"] ? "launched" : "no");

        NSError *e = nil;
        NSRunningApplication *app = [ws launchApplicationAtURL:[NSURL fileURLWithPath:child]
                                                       options:NSWorkspaceLaunchNewInstance
                                                 configuration:@{NSWorkspaceLaunchConfigurationArguments : @[ @"--linger" ]}
                                                         error:&e];
        Watcher *w = [Watcher new];
        [app addObserver:w forKeyPath:@"isTerminated" options:0 context:NULL];
        printf("running app: %s, ended yet: %s\n", app ? "yes" : "no", [app isTerminated] ? "yes" : "no");
        for (int i = 0; i < 300 && !w.changes; i++)
            [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
        printf("its observer heard it end: %s\n", w.changes ? "yes" : "no");
        [app removeObserver:w forKeyPath:@"isTerminated"];
    }
    return 0;
}
