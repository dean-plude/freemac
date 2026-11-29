/* SPDX-License-Identifier: GPL-3.0-or-later
 * What a Tauri app's web view (wry) asks of WebKit before it shows a page
 * (freemac 1.NEXT), with no display, so no page is shown: WebKit's bundle
 * version, which wry reads to see that a web view is installed; the
 * program's own URL schemes on the configuration; the preferences it sets
 * by key; and a web view made with all of it, which stays empty. */
#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>

@interface Handler : NSObject <WKURLSchemeHandler>
@end
@implementation Handler
- (void)webView:(WKWebView *)webView startURLSchemeTask:(id<WKURLSchemeTask>)task {}
- (void)webView:(WKWebView *)webView stopURLSchemeTask:(id<WKURLSchemeTask>)task {}
@end

static const char *raises(void (^block)(void))
{
    @try {
        block();
    } @catch (NSException *e) {
        return [[e name] UTF8String];
    }
    return "nothing";
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSBundle *webkit = [NSBundle bundleWithIdentifier:@"com.apple.WebKit"];
        NSString *version = [webkit objectForInfoDictionaryKey:@"CFBundleVersion"];
        printf("WebKit's bundle: found %d, a version %d, short version %d, a framework %d\n", webkit != nil,
               [version length] > 0, [[webkit objectForInfoDictionaryKey:@"CFBundleShortVersionString"] length] > 0,
               [[webkit objectForInfoDictionaryKey:@"CFBundlePackageType"] isEqualToString:@"FMWK"]);
        NSBundle *foundation = [NSBundle bundleWithIdentifier:@"com.apple.Foundation"];
        printf("Foundation's bundle has a version: %d\n",
               [[foundation objectForInfoDictionaryKey:@"CFBundleVersion"] length] > 0);

        printf("protocols: handler %d, task %d\n", objc_getProtocol("WKURLSchemeHandler") != NULL,
               objc_getProtocol("WKURLSchemeTask") != NULL);
        WKWebViewConfiguration *c = [[WKWebViewConfiguration alloc] init];
        Handler *h = [Handler new];
        printf("a handler for tauri: %s\n", raises(^{
                 [c setURLSchemeHandler:h forURLScheme:@"tauri"];
               }));
        printf("found as TAURI %d, none for ipc %d\n", [c urlSchemeHandlerForURLScheme:@"TAURI"] == h,
               [c urlSchemeHandlerForURLScheme:@"ipc"] == nil);
        printf("tauri again: %s\n", raises(^{
                 [c setURLSchemeHandler:h forURLScheme:@"tauri"];
               }));
        printf("https: %s\n", raises(^{
                 [c setURLSchemeHandler:h forURLScheme:@"https"];
               }));
        [c setURLSchemeHandler:h forURLScheme:@"ipc"];
        WKWebViewConfiguration *copy = [c copy];
        printf("a copy has both: %d\n", [copy urlSchemeHandlerForURLScheme:@"tauri"] == h &&
                                            [copy urlSchemeHandlerForURLScheme:@"ipc"] == h);

        printf("media needing a click: none %d\n", c.mediaTypesRequiringUserActionForPlayback == WKAudiovisualMediaTypeNone);
        c.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeAll;
        printf("  all %d, in a copy %d\n", c.mediaTypesRequiringUserActionForPlayback == WKAudiovisualMediaTypeAll,
               ((WKWebViewConfiguration *)[c copy]).mediaTypesRequiringUserActionForPlayback == WKAudiovisualMediaTypeAll);

        WKPreferences *p = c.preferences;
        printf("inactive scheduling: throttle %d\n", p.inactiveSchedulingPolicy == WKInactiveSchedulingPolicyThrottle);
        printf("preferences by key: %s\n", raises(^{
                 [p setValue:@YES forKey:@"developerExtrasEnabled"];
                 [p setValue:@YES forKey:@"fullScreenEnabled"];
                 [p setValue:@YES forKey:@"allowFileAccessFromFileURLs"];
                 [p setValue:@YES forKey:@"javaScriptCanAccessClipboard"];
                 [p setValue:@YES forKey:@"DOMPasteAllowed"];
                 [p setValue:@NO forKey:@"allowsPictureInPictureMediaPlayback"];
                 [p setValue:@(WKInactiveSchedulingPolicyNone) forKey:@"inactiveSchedulingPolicy"];
                 [p setValue:@NO forKey:@"tabFocusesLinks"];
               }));
        printf("  read back: inspector %d, fullscreen %d, files %d, clipboard %d, picture in picture %d, scheduling %ld\n",
               [[p valueForKey:@"developerExtrasEnabled"] boolValue], p.elementFullscreenEnabled,
               [[p valueForKey:@"allowFileAccessFromFileURLs"] boolValue],
               [[p valueForKey:@"javaScriptCanAccessClipboard"] boolValue],
               [[p valueForKey:@"allowsPictureInPictureMediaPlayback"] boolValue], (long)p.inactiveSchedulingPolicy);
        printf("an unknown key: %s\n", raises(^{
                 [p setValue:@YES forKey:@"noSuchPreference"];
               }));

        WKWebView *view = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300) configuration:c];
        printf("a web view with them: %d, its configuration's handler %d\n", view != nil,
               [view.configuration urlSchemeHandlerForURLScheme:@"tauri"] == h);
        [view loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"tauri://localhost"]]];
        view = nil;
        printf("done\n");
    }
    return 0;
}
