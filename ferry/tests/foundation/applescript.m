/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry test (freemac 1.213, Ferry 0.39.0; runs scripts since freemac 1.326,
 * Ferry 0.144.0): NSAppleScript, which hands its source to Ferry's own
 * AppleScript. A script compiles and runs and answers what it came to, as
 * text; a script that fails answers nil with Apple's error dictionary (the
 * script's own message and number, and where in the source); a script that
 * won't read fails to compile. A script read from a file keeps the file's
 * text, and a file that isn't there gives no script. KeyCastr, Spectacle
 * and Espanso run scripts this way. */
#import <Foundation/Foundation.h>
#include <unistd.h>

static void show(const char *what, NSDictionary *e)
{
    NSRange r = [e[NSAppleScriptErrorRange] rangeValue];
    printf("%s: number %ld, message \"%s\", a brief message %s, app name ours %s, range %lu,%lu\n", what,
           (long)[e[NSAppleScriptErrorNumber] integerValue], [e[NSAppleScriptErrorMessage] UTF8String],
           [e[NSAppleScriptErrorBriefMessage] length] ? "yes" : "no",
           [e[NSAppleScriptErrorAppName] isEqual:[[NSProcessInfo processInfo] processName]] ? "yes" : "no",
           (unsigned long)r.location, (unsigned long)r.length);
}

int main(void)
{
    @autoreleasepool {
        NSString *source = @"set n to 2 + 3\nreturn \"hello \" & n";
        NSAppleScript *script = [[NSAppleScript alloc] initWithSource:source];
        printf("made: %s, source kept %s, compiled %s\n", script ? "yes" : "no",
               [[script source] isEqual:source] ? "yes" : "no", [script isCompiled] ? "yes" : "no");
        NSDictionary *error = nil;
        BOOL compiled = [script compileAndReturnError:&error];
        printf("compile: %s, error %s, compiled now %s\n", compiled ? "yes" : "no", error ? "yes" : "none",
               [script isCompiled] ? "yes" : "no");
        NSAppleEventDescriptor *result = [script executeAndReturnError:&error];
        printf("execute: %s, error %s\n", [[result stringValue] UTF8String], error ? "yes" : "none");
        printf("execute with no place for the error: %s\n", [script executeAndReturnError:NULL] ? "a result" : "nil");
        NSAppleScript *copy = [script copy];
        printf("a copy keeps the source: %s\n", [[copy source] isEqual:source] ? "yes" : "no");

        NSAppleScript *nothing = [[NSAppleScript alloc] initWithSource:@"set x to 1\nset y to x"];
        result = [nothing executeAndReturnError:&error];
        printf("a script that comes to a number: %s\n", [[result stringValue] UTF8String]);
        nothing = [[NSAppleScript alloc] initWithSource:@"log \"quietly\""];
        result = [nothing executeAndReturnError:&error];
        printf("a script that comes to nothing: %s, text %s\n", result ? "a result" : "nil",
               [result stringValue] ? "yes" : "none");

        NSAppleScript *failing = [[NSAppleScript alloc] initWithSource:@"set a to 1\nerror \"Not today.\" number 42"];
        error = nil;
        printf("a failing script compiles: %s\n", [failing compileAndReturnError:&error] ? "yes" : "no");
        printf("and runs: %s\n", [failing executeAndReturnError:&error] ? "a result" : "nil");
        show("  its error", error);

        NSAppleScript *broken = [[NSAppleScript alloc] initWithSource:@"if true then\nbeep"];
        error = nil;
        printf("a script that won't read compiles: %s\n", [broken compileAndReturnError:&error] ? "yes" : "no");
        show("  its error", error);

        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
                                                     [NSString stringWithFormat:@"ferry-script-%d.applescript", getpid()]];
        [@"return \"from a file\"" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        NSDictionary *readError = nil;
        NSAppleScript *fromFile = [[NSAppleScript alloc] initWithContentsOfURL:[NSURL fileURLWithPath:path]
                                                                         error:&readError];
        printf("from a file: source %s, error %s\n", [[fromFile source] UTF8String], readError ? "yes" : "none");
        error = nil;
        printf("run from a file: %s\n", [[[fromFile executeAndReturnError:&error] stringValue] UTF8String]);
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
        readError = nil;
        NSAppleScript *missing = [[NSAppleScript alloc] initWithContentsOfURL:[NSURL fileURLWithPath:@"/nonexistent/x.scpt"]
                                                                        error:&readError];
        printf("from a missing file: %s, error number %ld\n", missing ? "a script" : "nil",
               (long)[readError[NSAppleScriptErrorNumber] integerValue]);

        /* osascript started as a task, as Swift and Objective-C apps do */
        NSTask *task = [[NSTask alloc] init];
        [task setLaunchPath:@"/usr/bin/osascript"];
        [task setArguments:@[ @"-e", @"return \"a task\"" ]];
        NSPipe *pipe = [NSPipe pipe];
        [task setStandardOutput:pipe];
        [task launch];
        NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
        [task waitUntilExit];
        printf("osascript as a task: %d %s", [task terminationStatus],
               [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] UTF8String]);
    }
    return 0;
}
