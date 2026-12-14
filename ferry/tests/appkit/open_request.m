/* SPDX-License-Identifier: GPL-3.0-or-later
 * Files the desktop opens an app with come as a Mac's Finder sends them, in
 * an open request (Ferry's FERRY_OPEN_FILES), not as words on its command
 * line (freemac 1.408). So they reach an app that reads its own command line
 * and tells AppKit to leave it alone, as Electron does: Blockbench didn't
 * open a model double-clicked on the desktop. The request is this process's
 * alone; a program it starts doesn't open the files again. */
#import <Cocoa/Cocoa.h>

@interface Opener : NSObject <NSApplicationDelegate>
@end
@implementation Opener
- (void)application:(NSApplication *)app openFiles:(NSArray<NSString *> *)files
{
    for (NSString *f in files)
        printf("asked to open %s\n", [[f lastPathComponent] UTF8String]);
}
- (void)applicationDidFinishLaunching:(NSNotification *)note
{
    NSArray *args = [[NSProcessInfo processInfo] arguments];
    printf("words on its command line: %lu\n", (unsigned long)[args count] - 1);
    printf("request left for programs it starts: %s\n", getenv("FERRY_OPEN_FILES") ? "yes" : "no");
    fflush(stdout);
    exit(0);
}
@end

int main(int argc, char **argv)
{
    @autoreleasepool {
        /* as Electron does: its own code reads the command line */
        [[NSUserDefaults standardUserDefaults] setObject:@"NO" forKey:@"NSTreatUnknownArgumentsAsOpen"];
        NSApplication *app = [NSApplication sharedApplication];
        Opener *opener = [Opener new];
        app.delegate = opener;
        [app run];
    }
    return 0;
}
