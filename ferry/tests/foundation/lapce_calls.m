/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Lapce, the code editor written in Rust, asks of Core Foundation
 * before its window shows (freemac 1.NEXT, Lapce 0.4.2): its bundle's URL
 * as a file reference URL and back as a path URL (a file that isn't there
 * is an error; Ferry's reference URLs are path URLs, as a program sees
 * nothing else of them), and whether the main run loop is waiting, asked from
 * another thread, as winit does before it wakes the loop. */
#import <Foundation/Foundation.h>
#include <pthread.h>
#include <stdio.h>
#include <unistd.h>

static CFRunLoopRef mainLoop;
static int sawWaiting = -1;

static void *watch(void *arg)
{
    for (int i = 0; i < 200 && sawWaiting < 1; i++) {
        if (CFRunLoopIsWaiting(mainLoop))
            sawWaiting = 1;
        usleep(5000);
    }
    CFRunLoopStop(mainLoop);
    CFRunLoopWakeUp(mainLoop);
    return NULL;
}

int main(void)
{
    @autoreleasepool {
        CFURLRef here = (__bridge CFURLRef)[NSURL fileURLWithPath:@"/tmp"];
        CFErrorRef error = NULL;
        CFURLRef ref = CFURLCreateFileReferenceURL(NULL, here, &error);
        printf("file reference URL: %s, a reference: %s\n", ref ? "made" : "NULL",
               ref && CFURLIsFileReferenceURL(ref) ? "yes" : "no");
        CFURLRef path = ref ? CFURLCreateFilePathURL(NULL, ref, &error) : NULL;
        printf("back as a path URL: %s\n", path ? [[(__bridge NSURL *)path path] UTF8String] : "NULL");
        if (ref)
            CFRelease(ref);
        if (path)
            CFRelease(path);
        CFURLRef gone = (__bridge CFURLRef)[NSURL fileURLWithPath:@"/nonexistent/lapce"];
        ref = CFURLCreateFileReferenceURL(NULL, gone, &error);
        printf("for a missing file: %s, an error: %s\n", ref ? "made" : "NULL", error ? "yes" : "no");
        if (error)
            CFRelease(error);
        CFURLRef web = (__bridge CFURLRef)[NSURL URLWithString:@"https://lapce.dev/"];
        error = NULL;
        printf("for a web URL: %s\n", CFURLCreateFilePathURL(NULL, web, &error) ? "made" : "NULL");
        if (error)
            CFRelease(error);

        mainLoop = CFRunLoopGetMain();
        printf("waiting before it runs: %s\n", CFRunLoopIsWaiting(mainLoop) ? "yes" : "no");
        /* a source to keep the loop running, never signalled */
        CFRunLoopSourceContext ctx = {0};
        CFRunLoopSourceRef src = CFRunLoopSourceCreate(NULL, 0, &ctx);
        CFRunLoopAddSource(mainLoop, src, kCFRunLoopDefaultMode);
        pthread_t t;
        sawWaiting = 0;
        pthread_create(&t, NULL, watch, NULL);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 5, false);
        pthread_join(t, NULL);
        printf("waiting while it slept: %s\n", sawWaiting == 1 ? "yes" : "no");
        printf("waiting after: %s\n", CFRunLoopIsWaiting(mainLoop) ? "yes" : "no");
        CFRunLoopSourceInvalidate(src);
        CFRelease(src);
    }
    return 0;
}
