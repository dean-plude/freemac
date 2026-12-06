/* A Mac system framework found as a bundle before the app has loaded it:
 * by its path in /System/Library/Frameworks, which Godot opens OpenGL by
 * (freemac 1.353, Pixelorama), and by its identifier, in any case; either
 * bundle's program loads and has the framework's calls. A framework that
 * Ferry keeps inside another (CoreServices, in Foundation) found by its
 * identifier, then made again from its folder, as PyObjC does, is the same
 * bundle and has its calls (freemac 1.371, Spyder). */
#import <Foundation/Foundation.h>
#include <dlfcn.h>

static void show(const char *how, NSBundle *b)
{
    void *h = b ? dlopen([[b executablePath] UTF8String], RTLD_NOW) : NULL;
    printf("%s: found %s, named %s, loads %s, CGLEnable %s\n", how, b ? "yes" : "no",
           [[[b bundlePath] lastPathComponent] UTF8String] ?: "-", h ? "yes" : "no",
           h && dlsym(h, "CGLEnable") ? "yes" : "no");
}

int main(void)
{
    @autoreleasepool {
        NSBundle *byPath = [NSBundle bundleWithPath:@"/System/Library/Frameworks/OpenGL.framework"];
        show("by path", byPath);
        printf("the same bundle again: %s\n",
               [NSBundle bundleWithPath:@"/System/Library/Frameworks/OpenGL.framework"] == byPath ? "yes" : "no");
        show("by identifier", [NSBundle bundleWithIdentifier:@"com.apple.opengl"]);
        CFBundleRef cf = CFBundleGetBundleWithIdentifier(CFSTR("com.apple.opengl"));
        printf("Core Foundation finds its calls: %s\n",
               cf && CFBundleGetFunctionPointerForName(cf, CFSTR("CGLGetCurrentContext")) ? "yes" : "no");
        printf("a framework there isn't: %s, by identifier: %s\n",
               [NSBundle bundleWithPath:@"/System/Library/Frameworks/NoSuchKit.framework"] ? "found" : "none",
               [NSBundle bundleWithIdentifier:@"com.apple.NoSuchKit"] ? "found" : "none");
        NSBundle *services = [NSBundle bundleWithIdentifier:@"com.apple.CoreServices"];
        printf("CoreServices by identifier: %s, by its folder the same: %s\n", services ? "found" : "none",
               services && [NSBundle bundleWithPath:[services bundlePath]] == services ? "yes" : "no");
        CFBundleRef made = services ? CFBundleCreate(NULL, (__bridge CFURLRef)[services bundleURL]) : NULL;
        printf("made again from its folder, it has SearchKit: %s\n",
               made && CFBundleGetFunctionPointerForName(made, CFSTR("SKIndexCreateWithMutableData")) ? "yes" : "no");
        if (made)
            CFRelease(made);
    }
    return 0;
}
