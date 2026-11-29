/* NSURLProtocol (freemac 1.NEXT, BibDesk): a registered class loads its own
 * scheme for NSURLSession and NSURLConnection, a session's own class comes
 * first, a protocol may fail or redirect, and request properties ride along
 * with copies. */
#import <Foundation/Foundation.h>
#include <stdio.h>

@interface Echo : NSURLProtocol
@end
@implementation Echo
+ (BOOL)canInitWithRequest:(NSURLRequest *)request
{
    return [[[request URL] scheme] isEqual:@"echo"];
}
- (void)startLoading
{
    NSURL *u = [[self request] URL];
    if ([[u host] isEqual:@"fail"]) {
        [[self client] URLProtocol:self
                  didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorFileDoesNotExist userInfo:nil]];
        return;
    }
    if ([[u host] isEqual:@"moved"]) {
        NSURLRequest *to = [NSURLRequest requestWithURL:[NSURL URLWithString:@"echo://here/after-move"]];
        [[self client] URLProtocol:self wasRedirectedToRequest:to redirectResponse:nil];
        return;
    }
    NSString *tag = [NSURLProtocol propertyForKey:@"tag" inRequest:[self request]] ?: @"none";
    NSString *body = [NSString stringWithFormat:@"%@ %@ (tag %@)", [u host], [u path], tag];
    NSURLResponse *r = [[NSURLResponse alloc] initWithURL:u MIMEType:@"text/plain" expectedContentLength:-1
                                         textEncodingName:@"utf-8"];
    [[self client] URLProtocol:self didReceiveResponse:r cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [[self client] URLProtocol:self didLoadData:[body dataUsingEncoding:NSUTF8StringEncoding]];
    [[self client] URLProtocolDidFinishLoading:self];
}
- (void)stopLoading
{
}
@end

@interface Shout : Echo
@end
@implementation Shout
- (void)startLoading
{
    NSURL *u = [[self request] URL];
    NSURLResponse *r = [[NSURLResponse alloc] initWithURL:u MIMEType:@"text/plain" expectedContentLength:-1
                                         textEncodingName:nil];
    [[self client] URLProtocol:self didReceiveResponse:r cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [[self client] URLProtocol:self didLoadData:[[[u host] uppercaseString] dataUsingEncoding:NSUTF8StringEncoding]];
    [[self client] URLProtocolDidFinishLoading:self];
}
@end

static void fetch(NSURLSession *session, NSURLRequest *request)
{
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [[session dataTaskWithRequest:request
                completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                    if (error)
                        printf("%s: error %ld\n", request.URL.absoluteString.UTF8String, (long)error.code);
                    else
                        printf("%s: %s [%s] at %s\n", request.URL.absoluteString.UTF8String,
                               [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding].UTF8String,
                               response.MIMEType.UTF8String, response.URL.absoluteString.UTF8String);
                    dispatch_semaphore_signal(done);
                }] resume];
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
}

int main(void)
{
    @autoreleasepool {
        printf("before registering, a connection can load echo: %d\n",
               [NSURLConnection canHandleRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"echo://x/"]]]);
        printf("registered: %d, a non-protocol class: %d\n", [NSURLProtocol registerClass:[Echo class]],
               [NSURLProtocol registerClass:[NSString class]]);
        printf("a connection can load echo: %d\n",
               [NSURLConnection canHandleRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"echo://x/"]]]);

        NSURLSession *session = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration defaultSessionConfiguration]];
        fetch(session, [NSURLRequest requestWithURL:[NSURL URLWithString:@"echo://hello/world"]]);

        NSMutableURLRequest *tagged = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"echo://tagged/one"]];
        [NSURLProtocol setProperty:@"blue" forKey:@"tag" inRequest:tagged];
        fetch(session, [tagged copy]);
        [NSURLProtocol removePropertyForKey:@"tag" inRequest:tagged];
        printf("tag after removing: %s\n", [[NSURLProtocol propertyForKey:@"tag" inRequest:tagged] description].UTF8String);

        fetch(session, [NSURLRequest requestWithURL:[NSURL URLWithString:@"echo://fail/x"]]);
        fetch(session, [NSURLRequest requestWithURL:[NSURL URLWithString:@"echo://moved/x"]]);

        NSURLSessionConfiguration *c = [NSURLSessionConfiguration defaultSessionConfiguration];
        NSMutableArray *classes = [c.protocolClasses mutableCopy];
        [classes insertObject:[Shout class] atIndex:0];
        c.protocolClasses = classes;
        NSURLSession *own = [NSURLSession sessionWithConfiguration:c];
        fetch(own, [NSURLRequest requestWithURL:[NSURL URLWithString:@"echo://quiet/"]]);
        printf("copied configuration keeps it: %lu\n", (unsigned long)[[c copy] protocolClasses].count);

        NSURLResponse *response = nil;
        NSError *error = nil;
        NSData *d = [NSURLConnection sendSynchronousRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"echo://sync/call"]]
                                          returningResponse:&response
                                                      error:&error];
        printf("synchronous: %s [%s]\n", [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding].UTF8String,
               response.MIMEType.UTF8String);

        [NSURLProtocol unregisterClass:[Echo class]];
        fetch(session, [NSURLRequest requestWithURL:[NSURL URLWithString:@"echo://gone/"]]);
    }
    return 0;
}
