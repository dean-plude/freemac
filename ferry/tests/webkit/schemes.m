/* SPDX-License-Identifier: GPL-3.0-or-later
 * A program's own URL scheme on a display, with this system's WebKitGTK
 * (freemac 1.407): a page the handler serves shows pictures the handler
 * also serves, TIFF ones among them, as a Mac's WebKit shows them. An
 * AppKit program often has only TIFF bytes for a picture (NSImage's
 * TIFFRepresentation); NetNewsWire serves its article header icon so, with
 * no content type at all. Nothing comes from the network. */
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

/* a w x h picture, all one colour, as TIFF or PNG bytes */
static NSData *picture(int w, int h, NSBitmapImageFileType type)
{
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h
                                                                 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                                                                      isPlanar:NO
                                                                colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:0 bitsPerPixel:32];
    unsigned char *p = [rep bitmapData];
    for (int i = 0; i < w * h; i++, p += 4) {
        p[0] = 200;
        p[1] = 30;
        p[2] = 40;
        p[3] = 255;
    }
    return type == NSBitmapImageFileTypeTIFF ? [rep TIFFRepresentation]
                                             : [rep representationUsingType:type properties:@{}];
}

@interface Pictures : NSObject <WKURLSchemeHandler>
@property (strong) NSMutableArray *served;
@end

@implementation Pictures
- (void)webView:(WKWebView *)webView startURLSchemeTask:(id<WKURLSchemeTask>)task
{
    NSURL *url = task.request.URL;
    NSString *name = url.host.length ? url.host : url.resourceSpecifier;
    NSData *body;
    NSString *type = nil;
    NSDictionary *fields = @{@"Cache-Control" : @"no-cache"};
    if ([name isEqualToString:@"page"]) {
        body = [@"<html><body>"
                @"<img id=typed src='pics://typed'>"
                @"<img id=untyped src='pics://untyped'>"
                @"<img id=png src='pics://png'>"
                @"</body></html>" dataUsingEncoding:NSUTF8StringEncoding];
        type = @"text/html";
    } else if ([name isEqualToString:@"typed"]) {
        body = picture(12, 7, NSBitmapImageFileTypeTIFF);
        type = @"image/tiff";
    } else if ([name isEqualToString:@"untyped"]) {
        body = picture(48, 48, NSBitmapImageFileTypeTIFF);
    } else {
        body = picture(5, 9, NSBitmapImageFileTypePNG);
        type = @"image/png";
    }
    if (type)
        fields = @{@"Content-Type" : type, @"Cache-Control" : @"no-cache"};
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:url statusCode:200 HTTPVersion:nil
                                                            headerFields:fields];
    [self.served addObject:[NSString stringWithFormat:@"%@ (%s)", name,
                                                      ((const char *)body.bytes)[0] == 'I' ? "TIFF bytes" : "other"]];
    [task didReceiveResponse:response];
    [task didReceiveData:body];
    [task didFinish];
}
- (void)webView:(WKWebView *)webView stopURLSchemeTask:(id<WKURLSchemeTask>)task {}
@end

@interface Loads : NSObject <WKNavigationDelegate>
@property int finished;
@end
@implementation Loads
- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation { self.finished++; }
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        WKWebViewConfiguration *c = [[WKWebViewConfiguration alloc] init];
        Pictures *pictures = [Pictures new];
        pictures.served = [NSMutableArray array];
        [c setURLSchemeHandler:pictures forURLScheme:@"pics"];
        WKWebView *web = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300) configuration:c];
        Loads *loads = [Loads new];
        web.navigationDelegate = loads;
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 300)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
        [w setContentView:web];
        [w orderFront:nil];
        [web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"pics://page"]]];
        printf("page loaded: %d\n", spin_until(^{ return (BOOL)(loads.finished > 0); }));
        __block NSString *sizes = nil;
        NSString *script = @"[...document.images].every(i => i.complete) ? [...document.images].map(i => i.id + ' ' +"
                           @" i.naturalWidth + 'x' + i.naturalHeight).join(', ') : ''";
        NSDate *end = [NSDate dateWithTimeIntervalSinceNow:20];
        while (!sizes.length && [end timeIntervalSinceNow] > 0) {
            __block BOOL answered = NO;
            [web evaluateJavaScript:script completionHandler:^(id result, NSError *error) {
              sizes = [result isKindOfClass:[NSString class]] ? result : nil;
              answered = YES;
            }];
            spin_until(^{ return answered; });
            if (!sizes.length)
                for (int i = 0; i < 5; i++)
                    turn();
        }
        printf("pictures as the page sees them: %s\n", [sizes UTF8String] ?: "(no answer)");
        for (NSString *s in [pictures.served sortedArrayUsingSelector:@selector(compare:)])
            printf("served %s\n", [s UTF8String]);
    }
    return 0;
}
