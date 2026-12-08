/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry test (freemac 1.213, Ferry 0.39.0; runs scripts since freemac 1.326,
 * Ferry 0.144.0): NSAppleScript, which hands its source to Ferry's own
 * AppleScript. A script compiles and runs and answers what it came to, as
 * text; a script that fails answers nil with Apple's error dictionary (the
 * script's own message and number, and where in the source); a script that
 * won't read fails to compile, and an error's values come message first
 * (OpenBoard shows the first). A script that names the controls of an app's
 * menus runs when it doesn't reach them, and fails when it does
 * (freemac 1.393). A script read from a file keeps the file's text, and a
 * file that isn't there gives no script. KeyCastr, Spectacle and Espanso
 * run scripts this way. */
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
        printf("  its first value is the message: %s\n",
               [[[error allValues] firstObject] isEqual:error[NSAppleScriptErrorMessage]] ? "yes" : "no");

        NSString *menus = @"if application \"No Such Keyboard\" is %@running then\n"
                           "tell application \"System Events\"\n"
                           "tell application process \"TextInputMenuAgent\"\n"
                           "tell menu 1 of menu bar item 1 of menu bar 2\n"
                           "set n to count menu items\n"
                           "click menu item (n - 2)\n"
                           "end tell\nend tell\nend tell\nend if\nreturn \"done\"";
        NSAppleScript *skipped = [[NSAppleScript alloc] initWithSource:[NSString stringWithFormat:menus, @""]];
        error = nil;
        result = [skipped executeAndReturnError:&error];
        printf("menus it doesn't reach: %s, error %s\n", [[result stringValue] UTF8String], error ? "yes" : "none");
        NSAppleScript *reached = [[NSAppleScript alloc] initWithSource:[NSString stringWithFormat:menus, @"not "]];
        error = nil;
        result = [reached executeAndReturnError:&error];
        printf("menus it reaches: %s, number %ld, the first value is text %s\n", result ? "a result" : "nil",
               (long)[error[NSAppleScriptErrorNumber] integerValue],
               [[[error allValues] firstObject] isKindOfClass:[NSString class]] ? "yes" : "no");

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
