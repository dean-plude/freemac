/* What Hugin asks of the system (freemac 1.386), through wxWidgets: a
 * pattern pen whose pattern is kept and let go with CFRetain and CFRelease,
 * a Preferences folder in the Library folder Foundation names (wxWidgets
 * keeps its settings file there), and the helper programs beside the app's
 * own, found with CFBundleCopyAuxiliaryExecutableURL, and another app found
 * by its identifier in a folder of apps inside Applications (Hugin's batch
 * stitcher sits beside it so) with LSFindApplicationForInfo. */
#import <Cocoa/Cocoa.h>
#import <CoreServices/CoreServices.h>
#include <sys/stat.h>

static int released;
static void draw(void *info, CGContextRef c) { CGContextFillRect(c, CGRectMake(0, 0, 4, 4)); }
static void release_info(void *info) { released++; }

int main(int argc, char **argv)
{
    @autoreleasepool {
        CGPatternCallbacks cb = {0, draw, release_info};
        CGPatternRef p = CGPatternCreate(NULL, CGRectMake(0, 0, 8, 8), CGAffineTransformIdentity, 8, 8,
                                         kCGPatternTilingConstantSpacing, true, &cb);
        CFRetain(p);
        CFRelease(p);
        printf("a pattern retained and released once: kept %d\n", released == 0);
        CFRelease(p);
        printf("released again: let go %d\n", released == 1);

        NSString *lib = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES)[0];
        NSString *prefs = [lib stringByAppendingPathComponent:@"Preferences"];
        BOOL dir = NO;
        BOOL there = [[NSFileManager defaultManager] fileExistsAtPath:prefs isDirectory:&dir];
        printf("Preferences in the Library folder Foundation names: %s\n", there && dir ? "a folder" : "missing");
        NSString *home = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Preferences"];
        printf("the same folder as ~/Library/Preferences: %d\n",
               [[prefs stringByResolvingSymlinksInPath] isEqualToString:[home stringByResolvingSymlinksInPath]]);
        NSString *file = [prefs stringByAppendingPathComponent:@"hugin_calls test Preferences"];
        printf("a settings file written there: %d\n",
               [@"[General]\n" writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
        [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];

        CFBundleRef main = CFBundleGetMainBundle();
        CFStringRef me = CFStringCreateWithCString(NULL, [[@(argv[0]) lastPathComponent] UTF8String],
                                                   kCFStringEncodingUTF8);
        CFURLRef helper = CFBundleCopyAuxiliaryExecutableURL(main, me);
        printf("a helper beside the program: %s\n",
               helper ? [[(__bridge NSURL *)helper lastPathComponent] isEqualToString:(__bridge NSString *)me]
                        ? "found" : "wrong one" : "missing");
        printf("a helper that isn't there: %s\n",
               CFBundleCopyAuxiliaryExecutableURL(main, CFSTR("no-such-helper")) ? "found" : "NULL");

        NSString *suite = [NSHomeDirectory() stringByAppendingPathComponent:@"Applications/Suite/Stitcher.app/Contents"];
        [[NSFileManager defaultManager] createDirectoryAtPath:suite withIntermediateDirectories:YES attributes:nil
                                                        error:NULL];
        [@{ @"CFBundleIdentifier" : @"org.example.stitcher", @"CFBundleExecutable" : @"Stitcher" }
            writeToFile:[suite stringByAppendingPathComponent:@"Info.plist"] atomically:YES];
        CFURLRef app = NULL;
        OSStatus err = LSFindApplicationForInfo(kLSUnknownCreator, CFSTR("org.example.stitcher"), NULL, NULL, &app);
        printf("an app in a folder of apps, by identifier: %d %s\n", (int)err,
               app ? [[(__bridge NSURL *)app lastPathComponent] UTF8String] : "(none)");
        printf("the same through NSWorkspace: %s\n",
               [[[[NSWorkspace sharedWorkspace] URLForApplicationWithBundleIdentifier:@"org.example.stitcher"]
                   lastPathComponent] UTF8String] ?: "(none)");
    }
    return 0;
}
