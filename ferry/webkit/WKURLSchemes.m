/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's WebKit: the program's own URL schemes (freemac 1.NEXT), written
 * from Apple's public documentation of WKURLSchemeHandler and
 * WKURLSchemeTask and WebKitGTK's of WebKitURISchemeRequest.
 *
 * A Mac program serves a scheme of its own (Tauri's tauri:// and ipc://, an
 * app's bundled pages) by giving the configuration a handler for it. Here
 * the web view's WebKitGTK context is told to hand each load of that scheme
 * to a callback, which finds the WKWebView the load is for, turns the
 * request into an NSURLRequest and starts a task with the program's
 * handler. The task keeps what the program answers (a response and its
 * data) and, when the program says it has finished, answers WebKitGTK's
 * request with one response over an in-memory stream. A program may answer
 * on any thread; WebKitGTK is answered on the main one. */
#import "WKInternal.h"

static NSString *const WKSchemeOwnerKey = @"ferry-wkwebview";

/* ---- the task ------------------------------------------------------------------------- */

@interface WKFerrySchemeTask : NSObject <WKURLSchemeTask> {
@public
    WebKitURISchemeRequest *_gtk; /* a reference until answered */
    NSURLRequest *_request;
    NSURLResponse *_response;
    NSMutableData *_data;
    WKWebView *_view;             /* not retained: the view stops its tasks when it goes */
    BOOL _done;
}
@end

static NSMutableArray *live_tasks; /* every task not yet answered, main thread only */

/* Runs the block on the main thread: at once there, otherwise in turn. */
static void on_main(void (^block)(void))
{
    if ([NSThread isMainThread])
        block();
    else
        dispatch_async(dispatch_get_main_queue(), block);
}

/* A Mac's WebKit shows TIFF pictures and WebKitGTK doesn't, and an AppKit
 * program's own pictures are often TIFF, NSImage's TIFFRepresentation being
 * the usual way to get an image's bytes (NetNewsWire's article header icon
 * comes so, over its own scheme). Such an answer is given to WebKitGTK as
 * PNG, the same picture (freemac 1.407). Returns nil for anything else. */
static NSData *png_of_tiff(NSData *body)
{
    const unsigned char *b = [body bytes];
    if ([body length] < 8 || !((b[0] == 'I' && b[1] == 'I' && b[2] == 42 && b[3] == 0) ||
                               (b[0] == 'M' && b[1] == 'M' && b[2] == 0 && b[3] == 42)))
        return nil;
    NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:body];
    return rep ? [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] : nil;
}

@implementation WKFerrySchemeTask
- (NSURLRequest *)request { return _request; }

- (void)_end
{
    _done = YES;
    if (_gtk)
        g_object_unref(_gtk);
    _gtk = NULL;
    [live_tasks removeObjectIdenticalTo:self];
}

- (void)_failGtk:(NSString *)message code:(int)code
{
    if (_done || !_gtk)
        return;
    GError *e = g_error_new_literal(WK(webkit_network_error_quark)(), code, [message UTF8String]);
    WK(webkit_uri_scheme_request_finish_error)(_gtk, e);
    g_error_free(e);
    [self _end];
}

- (void)didReceiveResponse:(NSURLResponse *)response
{
    [response retain];
    on_main(^{
      if (!_done && response != _response) {
          [_response release];
          _response = [response retain];
      }
      [response release];
    });
}

- (void)didReceiveData:(NSData *)data
{
    NSData *copy = [data copy];
    on_main(^{
      if (!_done) {
          if (!_data)
              _data = [[NSMutableData alloc] init];
          [_data appendData:copy];
      }
      [copy release];
    });
}

- (void)didFinish
{
    on_main(^{
      if (_done || !_gtk)
          return;
      NSData *body = _data ?: [NSData data];
      NSString *mime = [_response MIMEType];
      NSData *png = ([mime length] == 0 || [[mime lowercaseString] hasPrefix:@"image/tif"]) ? png_of_tiff(body) : nil;
      if (png) {
          body = png;
          mime = @"image/png";
      }
      if (getenv("FERRY_SCHEME_TRACE")) {
          const unsigned char *b = [body bytes];
          fprintf(stderr, "scheme %s: %lu bytes, type %s, starts %02x %02x %02x %02x\n",
                  [[[_request URL] absoluteString] UTF8String] ?: "?", (unsigned long)[body length],
                  [mime UTF8String] ?: "(none)", [body length] > 0 ? b[0] : 0,
                  [body length] > 1 ? b[1] : 0, [body length] > 2 ? b[2] : 0, [body length] > 3 ? b[3] : 0);
      }
      GBytes *bytes = g_bytes_new([body bytes], [body length]);
      GInputStream *stream = g_memory_input_stream_new_from_bytes(bytes);
      g_bytes_unref(bytes);
      WebKitURISchemeResponse *r = WK(webkit_uri_scheme_response_new)(stream, (int64_t)[body length]);
      g_object_unref(stream);
      if ([mime length]) {
          NSString *charset = png ? nil : [_response textEncodingName];
          NSString *type = [charset length] ? [NSString stringWithFormat:@"%@; charset=%@", mime, charset] : mime;
          WK(webkit_uri_scheme_response_set_content_type)(r, [type UTF8String]);
      }
      if ([_response isKindOfClass:[NSHTTPURLResponse class]]) {
          NSHTTPURLResponse *http = (NSHTTPURLResponse *)_response;
          NSInteger status = [http statusCode];
          WK(webkit_uri_scheme_response_set_status)(
              r, (unsigned)(status > 0 ? status : 200),
              [[NSHTTPURLResponse localizedStringForStatusCode:status] UTF8String]);
          SoupMessageHeaders *headers = WK(soup_message_headers_new)(SOUP_MESSAGE_HEADERS_RESPONSE);
          NSDictionary *fields = [http allHeaderFields];
          for (NSString *name in fields) {
              id value = [fields objectForKey:name];
              if ([name isKindOfClass:[NSString class]] && [value isKindOfClass:[NSString class]])
                  WK(soup_message_headers_append)(headers, [name UTF8String], [value UTF8String]);
          }
          WK(webkit_uri_scheme_response_set_http_headers)(r, headers); /* takes the headers */
      }
      WK(webkit_uri_scheme_request_finish_with_response)(_gtk, r);
      g_object_unref(r);
      [self _end];
    });
}

- (void)didFailWithError:(NSError *)error
{
    NSString *message = [[error localizedDescription] copy] ?: @"The load failed";
    if (getenv("FERRY_SCHEME_TRACE"))
        fprintf(stderr, "scheme %s failed: %s\n", [[[_request URL] absoluteString] UTF8String] ?: "?",
                [[error description] UTF8String] ?: "?");
    on_main(^{
      [self _failGtk:message code:WEBKIT_NETWORK_ERROR_FAILED];
      [message release];
    });
}

- (void)dealloc
{
    if (_gtk)
        g_object_unref(_gtk);
    [_request release];
    [_response release];
    [_data release];
    [super dealloc];
}
@end

/* ---- requests from WebKitGTK ---------------------------------------------------------- */

static void add_header(const char *name, const char *value, void *data)
{
    NSMutableURLRequest *r = data;
    NSString *n = WKString(name), *v = WKString(value);
    if (n && v)
        [r addValue:v forHTTPHeaderField:n];
}

static NSURLRequest *request_of(WebKitURISchemeRequest *gtk)
{
    NSString *uri = WKString(WK(webkit_uri_scheme_request_get_uri)(gtk));
    NSURL *url = uri ? [NSURL URLWithString:uri] : nil;
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:url ?: [NSURL URLWithString:@"about:blank"]];
    NSString *method = WKString(WK(webkit_uri_scheme_request_get_http_method)(gtk));
    if ([method length])
        [r setHTTPMethod:method];
    SoupMessageHeaders *headers = WK(webkit_uri_scheme_request_get_http_headers)(gtk);
    if (headers)
        WK(soup_message_headers_foreach)(headers, add_header, r);
    GInputStream *body = WK(webkit_uri_scheme_request_get_http_body)(gtk);
    if (body) {
        NSMutableData *all = [NSMutableData data];
        char buf[16384];
        long n;
        while ((n = g_input_stream_read(body, buf, sizeof buf, NULL, NULL)) > 0)
            [all appendBytes:buf length:(NSUInteger)n];
        g_object_unref(body);
        [r setHTTPBody:all];
    }
    return r;
}

static void on_scheme_request(WebKitURISchemeRequest *gtk, void *data)
{
    @autoreleasepool {
        GtkWidget *web = WK(webkit_uri_scheme_request_get_web_view)(gtk);
        WKWebView *view = web ? (WKWebView *)g_object_get_data(web, [WKSchemeOwnerKey UTF8String]) : nil;
        NSString *scheme = [WKString(WK(webkit_uri_scheme_request_get_scheme)(gtk)) lowercaseString];
        id<WKURLSchemeHandler> handler = view ? [[view configuration] urlSchemeHandlerForURLScheme:scheme] : nil;
        WKFerrySchemeTask *task = [[WKFerrySchemeTask alloc] init];
        task->_gtk = g_object_ref(gtk);
        task->_request = [request_of(gtk) retain];
        task->_view = view;
        if (!live_tasks)
            live_tasks = [[NSMutableArray alloc] init];
        [live_tasks addObject:task];
        if (handler)
            [handler webView:view startURLSchemeTask:task];
        else
            [task _failGtk:@"No handler for this URL scheme" code:WEBKIT_NETWORK_ERROR_UNKNOWN_PROTOCOL];
        [task release];
    }
}

void WKRegisterSchemes(WKWebView *view, GtkWidget *web, WKWebViewConfiguration *configuration,
                       WebKitWebContext *context)
{
    static NSMutableSet *registered; /* "context scheme": WebKitGTK takes each once */
    g_object_set_data(web, [WKSchemeOwnerKey UTF8String], view);
    if (!context)
        return;
    for (NSString *scheme in [configuration _schemeHandlers]) {
        NSString *key = [NSString stringWithFormat:@"%p %@", context, scheme];
        if ([registered containsObject:key])
            continue;
        if (!registered)
            registered = [[NSMutableSet alloc] init];
        [registered addObject:key];
        const char *s = [scheme UTF8String];
        WK(webkit_web_context_register_uri_scheme)(context, s, on_scheme_request, NULL, NULL);
        /* as on a Mac, a page of the program's own scheme is a secure context,
           and its fetches to another of them follow CORS */
        WebKitSecurityManager *security = WK(webkit_web_context_get_security_manager)(context);
        WK(webkit_security_manager_register_uri_scheme_as_secure)(security, s);
        WK(webkit_security_manager_register_uri_scheme_as_cors_enabled)(security, s);
    }
}

void WKStopSchemeTasks(WKWebView *view)
{
    for (WKFerrySchemeTask *task in [[live_tasks copy] autorelease])
        if (task->_view == view) {
            task->_view = nil;
            [task _failGtk:@"The web view was closed" code:WEBKIT_NETWORK_ERROR_CANCELLED];
        }
}
