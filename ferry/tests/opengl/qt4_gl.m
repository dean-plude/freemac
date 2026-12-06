/* SPDX-License-Identifier: GPL-3.0-or-later
 * OpenGL as Qt 4 sets it up (freemac 1.361, Ferry 0.177.0: Natron): a
 * pixel format asking for a 32-bit depth buffer gets the closest there is,
 * unless the minimum policy says it must have at least that; and OpenGL's
 * calls found through the OpenGL framework's bundle, by name. */
#import <Foundation/Foundation.h>
#include <OpenGL/OpenGL.h>
#include <stdio.h>

static GLint choose(int depth, int minimum)
{
    CGLPixelFormatAttribute attrs[] = {kCGLPFADoubleBuffer, kCGLPFAColorSize, (CGLPixelFormatAttribute)32,
                                       kCGLPFADepthSize, (CGLPixelFormatAttribute)depth,
                                       minimum ? kCGLPFAMinimumPolicy : (CGLPixelFormatAttribute)0,
                                       (CGLPixelFormatAttribute)0};
    CGLPixelFormatObj pix = NULL;
    GLint n = 0, got = -1;
    CGLChoosePixelFormat(attrs, &pix, &n);
    if (!pix)
        return -1;
    CGLDescribePixelFormat(pix, 0, kCGLPFADepthSize, &got);
    CGLReleasePixelFormat(pix);
    return got;
}

int main(void)
{
    @autoreleasepool {
        GLint d24 = choose(24, 0), d32 = choose(32, 0), d32min = choose(32, 1), d64 = choose(64, 0);
        printf("depth 24: %s\n", d24 >= 24 ? "found" : "none");
        printf("depth 32, closest: %s, as deep as depth 24's %d\n", d32 > 0 ? "found" : "none", d32 >= d24);
        printf("depth 32 at the least: none or at least 32 %d\n", d32min < 0 || d32min >= 32);
        printf("depth 64, closest: %s\n", d64 > 0 ? "found" : "none");

        CFURLRef url = CFURLCreateWithFileSystemPath(NULL, CFSTR("/System/Library/Frameworks/OpenGL.framework"),
                                                     kCFURLPOSIXPathStyle, true);
        CFBundleRef gl = CFBundleCreate(NULL, url);
        printf("OpenGL bundle: %s, loads %d\n", gl ? "made" : "none", gl && CFBundleLoadExecutable(gl));
        printf("glGetString %d, glUseProgram %d, glCreateShader %d, glNoSuchCall %d\n",
               CFBundleGetFunctionPointerForName(gl, CFSTR("glGetString")) != NULL,
               CFBundleGetFunctionPointerForName(gl, CFSTR("glUseProgram")) != NULL,
               CFBundleGetFunctionPointerForName(gl, CFSTR("glCreateShader")) != NULL,
               CFBundleGetFunctionPointerForName(gl, CFSTR("glNoSuchCall")) != NULL);
        if (gl)
            CFRelease(gl);
        CFRelease(url);
    }
    return 0;
}
