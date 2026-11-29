// Secure Transport (freemac 1.NEXT), as Rust's security-framework crate
// uses it (Lapce, through reqwest and native-tls): a client context over
// the program's own read and write functions on a TCP socket to run.sh's
// TLS test server, whose certificate this system doesn't trust. Without a
// break on server authentication the handshake fails on the chain; with
// one, the program anchors the certificate itself and goes on. Then the
// same on a non-blocking socket, retried on errSSLWouldBlock.
#import <Foundation/Foundation.h>
#include <Security/SecureTransport.h>
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

static int wouldBlocks;

static OSStatus read_fd(SSLConnectionRef conn, void *data, size_t *len)
{
    int fd = (int)(intptr_t)conn;
    size_t want = *len, got = 0;
    while (got < want) {
        ssize_t r = read(fd, (char *)data + got, want - got);
        if (r > 0) {
            got += (size_t)r;
            continue;
        }
        *len = got;
        if (r == 0)
            return errSSLClosedNoNotify;
        if (errno == EAGAIN) {
            wouldBlocks++;
            return errSSLWouldBlock;
        }
        return errSSLClosedAbort;
    }
    *len = got;
    return noErr;
}
static OSStatus write_fd(SSLConnectionRef conn, const void *data, size_t *len)
{
    int fd = (int)(intptr_t)conn;
    size_t want = *len, sent = 0;
    while (sent < want) {
        ssize_t r = write(fd, (const char *)data + sent, want - sent);
        if (r > 0) {
            sent += (size_t)r;
            continue;
        }
        *len = sent;
        return r < 0 && errno == EAGAIN ? errSSLWouldBlock : errSSLClosedAbort;
    }
    *len = sent;
    return noErr;
}

static int dial(const char *server)
{
    char host[64];
    int port = 0;
    if (sscanf(server, "%63[^:]:%d", host, &port) != 2)
        return -1;
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in a = {.sin_family = AF_INET, .sin_port = htons(port)};
    inet_pton(AF_INET, host, &a.sin_addr);
    if (connect(fd, (struct sockaddr *)&a, sizeof a) != 0)
        return -1;
    return fd;
}

static SSLContextRef make(int fd, BOOL breakOnAuth)
{
    SSLContextRef c = SSLCreateContext(NULL, kSSLClientSide, kSSLStreamType);
    SSLSetIOFuncs(c, read_fd, write_fd);
    SSLSetConnection(c, (SSLConnectionRef)(intptr_t)fd);
    SSLSetPeerDomainName(c, "127.0.0.1", 9);
    SSLSetProtocolVersionMin(c, kTLSProtocol12);
    if (breakOnAuth)
        SSLSetSessionOption(c, kSSLSessionOptionBreakOnServerAuth, true);
    return c;
}

/* Handshake, retrying while the socket would block. */
static OSStatus handshake(SSLContextRef c, int fd)
{
    OSStatus s;
    while ((s = SSLHandshake(c)) == errSSLWouldBlock) {
        struct pollfd p = {fd, POLLIN, 0};
        poll(&p, 1, 5000);
    }
    return s;
}

static void request(SSLContextRef c, int fd, const char *path, BOOL show)
{
    char req[256];
    int n = snprintf(req, sizeof req, "GET %s HTTP/1.0\r\nHost: 127.0.0.1\r\n\r\n", path);
    size_t done = 0, total = 0;
    OSStatus s;
    while ((s = SSLWrite(c, req + done, (size_t)n - done, &total)) == errSSLWouldBlock || (done += total) < (size_t)n)
        if (s == errSSLWouldBlock)
            done += total;
    printf("  wrote the request: %d, %zu of %d bytes\n", (int)s, done, n);
    NSMutableData *all = [NSMutableData data];
    char buf[4096];
    for (;;) {
        size_t got = 0;
        s = SSLRead(c, buf, sizeof buf, &got);
        [all appendBytes:buf length:got];
        if (s == errSSLWouldBlock) {
            struct pollfd p = {fd, POLLIN, 0};
            poll(&p, 1, 5000);
            continue;
        }
        if (s != noErr)
            break;
    }
    printf("  read to the end: %s\n", s == errSSLClosedGraceful || s == errSSLClosedNoNotify ? "yes" : "no");
    NSString *text = [[NSString alloc] initWithData:all encoding:NSISOLatin1StringEncoding];
    NSRange end = [text rangeOfString:@"\r\n\r\n"];
    printf("  status line: %s\n", [[[text componentsSeparatedByString:@"\r\n"] firstObject] UTF8String]);
    if (show)
        printf("  body: %s", end.location == NSNotFound ? "(none)\n" : [[text substringFromIndex:NSMaxRange(end)] UTF8String]);
    else
        printf("  body: %lu bytes\n", end.location == NSNotFound ? 0ul : (unsigned long)([all length] - NSMaxRange(end)));
}

int main(void)
{
    @autoreleasepool {
        const char *file = getenv("FERRY_TEST_TLS_CERT"), *server = getenv("FERRY_TEST_HTTPS");
        NSData *der = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:file ?: ""]];
        SecCertificateRef cert = der ? SecCertificateCreateWithData(NULL, (CFDataRef)der) : NULL;
        if (!server || !cert) {
            printf("no test server\n");
            return 1;
        }

        printf("a context\n");
        printf("  server side: %s\n", SSLCreateContext(NULL, kSSLServerSide, kSSLStreamType) ? "a context" : "NULL");
        SSLContextRef c = SSLCreateContext(NULL, kSSLClientSide, kSSLStreamType);
        SSLSessionState st = 99;
        SSLGetSessionState(c, &st);
        SSLProtocol lo = 0, hi = 0;
        SSLSetProtocolVersionMin(c, kTLSProtocol12);
        SSLGetProtocolVersionMin(c, &lo);
        SSLGetProtocolVersionMax(c, &hi);
        size_t ciphers = 0;
        SSLGetNumberEnabledCiphers(c, &ciphers);
        SSLCipherSuite *list = calloc(ciphers, sizeof *list);
        SSLGetEnabledCiphers(c, list, &ciphers);
        BOOL hasGCM = NO;
        for (size_t i = 0; i < ciphers; i++)
            hasGCM |= list[i] == 0xC02F; /* TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256 */
        printf("  state %d, versions %d to %d, ciphers: %s, ECDHE-RSA-AES128-GCM among them: %s\n", (int)st, (int)lo,
               (int)hi, ciphers ? "some" : "none", hasGCM ? "yes" : "no");
        SSLCipherSuite two[] = {0xC02F, 0x1301};
        printf("  enabling two: %d\n", (int)SSLSetEnabledCiphers(c, two, 2));
        SSLGetNumberEnabledCiphers(c, &ciphers);
        printf("  enabled now: %zu\n", ciphers);
        SSLSetPeerDomainName(c, "example.org", 11);
        char name[32];
        size_t nameLen = sizeof name;
        SSLGetPeerDomainName(c, name, &nameLen);
        printf("  peer name: %.*s\n", (int)nameLen, name);
        CFRelease(c);

        printf("the system's authorities\n");
        int fd = dial(server);
        c = make(fd, NO);
        OSStatus s = handshake(c, fd);
        SSLGetSessionState(c, &st);
        printf("  handshake: %d (errSSLXCertChainInvalid %d), state %d\n", (int)s, (int)errSSLXCertChainInvalid, (int)st);
        CFRelease(c);
        close(fd);

        printf("its own certificate as the anchor\n");
        fd = dial(server);
        c = make(fd, YES);
        s = handshake(c, fd);
        printf("  handshake: %d (errSSLPeerAuthCompleted %d)\n", (int)s, (int)errSSLPeerAuthCompleted);
        SecTrustRef trust = NULL;
        SSLCopyPeerTrust(c, &trust);
        printf("  peer trust: %ld certificate(s), the server's: %s\n", trust ? (long)SecTrustGetCertificateCount(trust) : 0l,
               trust && CFEqual(SecTrustGetCertificateAtIndex(trust, 0), cert) ? "yes" : "no");
        SecTrustSetAnchorCertificates(trust, (CFArrayRef)@[(id)cert]);
        SecTrustResultType result = 0;
        SecTrustEvaluate(trust, &result);
        printf("  evaluated: %s\n", result == kSecTrustResultUnspecified || result == kSecTrustResultProceed
                                        ? "trusted" : "not trusted");
        s = handshake(c, fd);
        SSLGetSessionState(c, &st);
        SSLProtocol p = 0;
        SSLGetNegotiatedProtocolVersion(c, &p);
        printf("  handshake again: %d, state %d, TLS 1.2 or later: %s\n", (int)s, (int)st,
               p == kTLSProtocol12 || p == kTLSProtocol13 ? "yes" : "no");
        request(c, fd, "/hello", YES);
        printf("  close: %d\n", (int)SSLClose(c));
        SSLGetSessionState(c, &st);
        printf("  state %d\n", (int)st);
        CFRelease(trust);
        CFRelease(c);
        close(fd);

        printf("a non-blocking socket\n");
        fd = dial(server);
        fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK);
        wouldBlocks = 0;
        c = make(fd, YES);
        s = handshake(c, fd);
        printf("  handshake: %d, waited: %s\n", (int)s, wouldBlocks ? "yes" : "no");
        s = handshake(c, fd);
        printf("  handshake again: %d\n", (int)s);
        request(c, fd, "/cache/big?n=50000", NO);
        size_t buffered = 99;
        SSLGetBufferedReadSize(c, &buffered);
        printf("  buffered after: %zu\n", buffered);
        SSLClose(c);
        CFRelease(c);
        close(fd);
    }
    return 0;
}
