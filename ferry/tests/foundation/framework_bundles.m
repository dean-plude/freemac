/* A Mac system framework found as a bundle before the app has loaded it:
 * by its path in /System/Library/Frameworks, which Godot opens OpenGL by
 * (freemac 1.353, Pixelorama), and by its identifier, in any case; either
 * bundle's program loads and has the framework's calls. */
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
    }
    return 0;
}
