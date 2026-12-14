/* SPDX-License-Identifier: GPL-3.0-or-later
 * callAsyncJavaScript on a display, with this system's WebKitGTK (freemac
 * 1.407): the body runs as an async function whose parameters are the
 * arguments' names, a promise it returns is waited for, and its value or
 * exception comes to the handler, in the page's world or one of the
 * program's own. A page from a string, nothing from the network. */
#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>

static void turn(void)
{
    NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]
                                       inMode:NSDefaultRunLoopMode
                                      dequeue:YES];
    if (e)
        [NSApp sendEvent:e];
}

static BOOL spin_until(BOOL (^done)(void))
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:20];
    while (!done() && [end timeIntervalSinceNow] > 0)
        turn();
    return done();
}

@interface Loads : NSObject <WKNavigationDelegate>
@property int finished;
@end
@implementation Loads
- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation { self.finished++; }
@end

static NSString *show(id value)
{
    if (!value)
        return @"nil";
    if ([value isKindOfClass:[NSArray class]] || [value isKindOfClass:[NSDictionary class]]) {
        NSData *json = [NSJSONSerialization dataWithJSONObject:value options:NSJSONWritingSortedKeys error:NULL];
        return json ? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] : [value description];
    }
    const char *kind = [value isKindOfClass:[NSString class]] ? "string"
                       : [value isKindOfClass:[NSNumber class]] ? "number"
                       : [value isKindOfClass:[NSDate class]] ? "date" : "other";
    return [NSString stringWithFormat:@"%@ (%s)", value, kind];
}

static void call(WKWebView *web, NSString *what, NSString *body, NSDictionary *arguments, WKContentWorld *world)
{
    __block BOOL answered = NO;
    [web callAsyncJavaScript:body arguments:arguments inFrame:nil inContentWorld:world
           completionHandler:^(id result, NSError *error) {
             if (error)
                 printf("%s: error %ld %s\n", [what UTF8String], (long)error.code,
                        [error.userInfo[WKJavaScriptExceptionMessage] ?: @"" UTF8String]);
             else
                 printf("%s: %s\n", [what UTF8String], [show(result) UTF8String]);
             answered = YES;
           }];
    if (!spin_until(^{ return answered; }))
        printf("%s: no answer\n", [what UTF8String]);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        WKWebView *web = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)
                                            configuration:[[WKWebViewConfiguration alloc] init]];
        Loads *loads = [Loads new];
        web.navigationDelegate = loads;
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 300)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
        [w setContentView:web];
        [w orderFront:nil];
        [web loadHTMLString:@"<html><body><p id=p>Hello</p><script>window.shared = 7;</script></body></html>"
                    baseURL:nil];
        printf("page loaded: %d\n", spin_until(^{ return (BOOL)(loads.finished > 0); }));
        WKContentWorld *page = [WKContentWorld pageWorld];
        call(web, @"sum", @"return a + b;", @{@"a" : @2, @"b" : @40}, page);
        call(web, @"promise", @"return new Promise(done => setTimeout(() => done(name + '!'), 30));",
             @{@"name" : @"later"}, page);
        call(web, @"await", @"const t = await Promise.resolve(document.getElementById('p').textContent); return t;",
             nil, page);
        call(web, @"values", @"return [list.length, opts.on, opts.label, typeof when, when.getUTCFullYear(), none];",
             @{@"list" : @[ @1, @"two", @[ @3 ] ],
               @"opts" : @{@"on" : @YES, @"label" : @"quote \" and \\ and\nline"},
               @"when" : [NSDate dateWithTimeIntervalSince1970:86400 * 366],
               @"none" : [NSNull null]},
             page);
        call(web, @"text back", @"return label;", @{@"label" : @"quote \" and \\ and\nline é"}, page);
        call(web, @"nothing", @"let x = 1;", nil, page);
        call(web, @"throws", @"throw new Error('broken here');", nil, page);
        call(web, @"rejects", @"return Promise.reject(new Error('turned down'));", nil, page);
        call(web, @"page world sees the page", @"return typeof window.shared;", nil, page);
        call(web, @"own world doesn't", @"return typeof window.shared;", nil, [WKContentWorld worldWithName:@"tools"]);
        call(web, @"own world sees the document", @"return document.getElementById('p').textContent;", nil,
             [WKContentWorld worldWithName:@"tools"]);
    }
    return 0;
}
