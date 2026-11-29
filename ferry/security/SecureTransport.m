/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's Security framework: Secure Transport (freemac 1.NEXT). Our own
 * code, written from Apple's public documentation of SecureTransport.h.
 * Programs that speak TLS through the security-framework crate (Rust's
 * native-tls, so reqwest: Lapce, for one) and older C programs call it.
 *
 * A context is TLS over the program's own read and write functions. The
 * TLS itself is this system's OpenSSL (libssl), reached through
 * ferry_crypto_symbol() and declared here from OpenSSL's published API
 * documentation, as Foundation's socket streams do: a BIO of our own
 * hands OpenSSL's reads and writes to the program's functions, and their
 * errSSLWouldBlock becomes OpenSSL's "retry", so a program on
 * non-blocking sockets gets errSSLWouldBlock back from SSLHandshake,
 * SSLRead and SSLWrite as on a Mac.
 *
 * The server's certificates are checked once the handshake is done: by
 * the program, if it asked to break on server authentication (it gets
 * errSSLPeerAuthCompleted once, reads SSLCopyPeerTrust, and calls
 * SSLHandshake again), and otherwise by Ferry's SecTrust, for an SSL
 * server policy with the peer domain name, against this system's
 * certificate authorities. A Mac breaks before its last handshake
 * message; here nothing of the program's has been sent by then either.
 * Client side only, with no client certificate. */
#include "SInternal.h"
#include <string.h>
#include <pthread.h>

/* ---- libssl, from OpenSSL's published API documentation ----------------------------- */

static struct {
    const void *(*TLS_client_method)(void);
    void *(*SSL_CTX_new)(const void *);
    void (*SSL_CTX_free)(void *);
    void *(*SSL_new)(void *);
    void (*SSL_free)(void *);
    void (*SSL_set_bio)(void *, void *, void *);
    long (*SSL_ctrl)(void *, int, long, void *);
    int (*SSL_connect)(void *);
    int (*SSL_read)(void *, void *, int);
    int (*SSL_write)(void *, const void *, int);
    int (*SSL_get_error)(const void *, int);
    int (*SSL_shutdown)(void *);
    int (*SSL_pending)(const void *);
    int (*SSL_version)(const void *);
    void *(*SSL_get_peer_cert_chain)(const void *);
    void *(*SSL_get_ciphers)(const void *);
    const void *(*SSL_get_current_cipher)(const void *);
    uint16_t (*SSL_CIPHER_get_protocol_id)(const void *);
    const char *(*SSL_CIPHER_get_name)(const void *);
    const void *(*SSL_CIPHER_find)(void *, const unsigned char *);
    int (*SSL_set_cipher_list)(void *, const char *);
    int (*SSL_set_ciphersuites)(void *, const char *);
    int (*SSL_set_alpn_protos)(void *, const unsigned char *, unsigned);
    void (*SSL_get0_alpn_selected)(const void *, const unsigned char **, unsigned *);
    int (*i2d_X509)(void *, unsigned char **);
    int (*OPENSSL_sk_num)(const void *);
    void *(*OPENSSL_sk_value)(const void *, int);
    int (*BIO_get_new_index)(void);
    void *(*BIO_meth_new)(int, const char *);
    int (*BIO_meth_set_write)(void *, int (*)(void *, const char *, int));
    int (*BIO_meth_set_read)(void *, int (*)(void *, char *, int));
    int (*BIO_meth_set_ctrl)(void *, long (*)(void *, int, long, void *));
    void *(*BIO_new)(const void *);
    void (*BIO_set_data)(void *, void *);
    void *(*BIO_get_data)(void *);
    void (*BIO_set_init)(void *, int);
    void (*BIO_set_flags)(void *, int);
    void (*BIO_clear_flags)(void *, int);
    void (*ERR_clear_error)(void);
    void (*CRYPTO_free)(void *, const char *, int);
} L;
static void *bio_method;

enum {
    SSL_ERROR_SSL = 1,
    SSL_ERROR_WANT_READ = 2,
    SSL_ERROR_WANT_WRITE = 3,
    SSL_ERROR_SYSCALL = 5,
    SSL_ERROR_ZERO_RETURN = 6,
    SSL_CTRL_MODE = 33,
    SSL_CTRL_SET_TLSEXT_HOSTNAME = 55,
    SSL_CTRL_SET_MIN_PROTO_VERSION = 123,
    SSL_CTRL_SET_MAX_PROTO_VERSION = 124,
    SSL_MODE_ENABLE_PARTIAL_WRITE = 0x1,
    SSL_MODE_ACCEPT_MOVING_WRITE_BUFFER = 0x2,
    TLSEXT_NAMETYPE_host_name = 0,
    BIO_TYPE_SOURCE_SINK = 0x0400,
    BIO_FLAGS_READ = 0x01,
    BIO_FLAGS_WRITE = 0x02,
    BIO_FLAGS_RWS = 0x07,
    BIO_FLAGS_SHOULD_RETRY = 0x08,
    BIO_CTRL_FLUSH = 11,
};

/* ---- the context ------------------------------------------------------------------- */

@interface SSLContextObject : NSObject {
@public
    SSLReadFunc readFunc;
    SSLWriteFunc writeFunc;
    SSLConnectionRef connection;
    char *peerName;
    SSLProtocol minVersion, maxVersion;
    BOOL breakOnServerAuth, authReported;
    SSLSessionState state;
    OSStatus endStatus; /* how the connection ended, said again to later reads */
    void *ctx, *ssl;
    OSStatus ioStatus; /* what the program's function said, when it failed */
    BOOL sawEnd;       /* the program's read function said the connection ended */
    SecTrustRef trust;
    NSArray *alpn;
    char *cipherList, *suiteList;
}
@end

#define FERRY_TYPE_SSLCONTEXT 0x46520049

@implementation SSLContextObject
- (CFTypeID)_ferryCFTypeID { return FERRY_TYPE_SSLCONTEXT; }
- (void)dealloc
{
    if (ssl)
        L.SSL_free(ssl); /* and its BIO */
    if (ctx)
        L.SSL_CTX_free(ctx);
    free(peerName);
    free(cipherList);
    free(suiteList);
    if (trust)
        CFRelease(trust);
    [alpn release];
    [super dealloc];
}
@end

#define CTX(c) ((SSLContextObject *)(c))

/* OpenSSL reaches the connection through these, with the program's functions. */
static int bio_write(void *b, const char *in, int n)
{
    SSLContextObject *c = L.BIO_get_data(b);
    L.BIO_clear_flags(b, BIO_FLAGS_RWS | BIO_FLAGS_SHOULD_RETRY);
    size_t len = (size_t)n;
    OSStatus s = c->writeFunc ? c->writeFunc(c->connection, in, &len) : errSSLInternal;
    if (s == errSecSuccess || (len > 0 && s == errSSLWouldBlock))
        return (int)len;
    if (s == errSSLWouldBlock) {
        L.BIO_set_flags(b, BIO_FLAGS_WRITE | BIO_FLAGS_SHOULD_RETRY);
        return -1;
    }
    c->ioStatus = s;
    return -1;
}
static int bio_read(void *b, char *out, int n)
{
    SSLContextObject *c = L.BIO_get_data(b);
    L.BIO_clear_flags(b, BIO_FLAGS_RWS | BIO_FLAGS_SHOULD_RETRY);
    size_t len = (size_t)n;
    OSStatus s = c->readFunc ? c->readFunc(c->connection, out, &len) : errSSLInternal;
    if (len > 0 && (s == errSecSuccess || s == errSSLWouldBlock || s == errSSLClosedGraceful ||
                    s == errSSLClosedNoNotify || s == errSSLClosedAbort))
        return (int)len; /* what came; an end shows on the next read */
    if (s == errSecSuccess || s == errSSLWouldBlock) {
        L.BIO_set_flags(b, BIO_FLAGS_READ | BIO_FLAGS_SHOULD_RETRY);
        return -1;
    }
    if (s == errSSLClosedGraceful || s == errSSLClosedNoNotify || s == errSSLClosedAbort) {
        c->sawEnd = YES;
        return 0;
    }
    c->ioStatus = s;
    return -1;
}
static long bio_ctrl(void *b, int cmd, long num, void *ptr) { return cmd == BIO_CTRL_FLUSH; }

static BOOL tls_available(void)
{
    static int state; /* 0 not tried, 1 found, -1 missing */
    static pthread_mutex_t m = PTHREAD_MUTEX_INITIALIZER;
    pthread_mutex_lock(&m);
    if (!state) {
        state = 1;
#define GET(name) if (!(*(void **)&L.name = ferry_crypto_symbol(#name))) state = -1;
        GET(TLS_client_method) GET(SSL_CTX_new) GET(SSL_CTX_free) GET(SSL_new) GET(SSL_free) GET(SSL_set_bio)
        GET(SSL_ctrl) GET(SSL_connect) GET(SSL_read) GET(SSL_write) GET(SSL_get_error) GET(SSL_shutdown)
        GET(SSL_pending) GET(SSL_version) GET(SSL_get_peer_cert_chain) GET(SSL_get_ciphers)
        GET(SSL_get_current_cipher) GET(SSL_CIPHER_get_protocol_id) GET(SSL_CIPHER_get_name) GET(SSL_CIPHER_find)
        GET(SSL_set_cipher_list) GET(SSL_set_alpn_protos) GET(SSL_get0_alpn_selected) GET(i2d_X509)
        GET(OPENSSL_sk_num) GET(OPENSSL_sk_value) GET(BIO_get_new_index) GET(BIO_meth_new) GET(BIO_meth_set_write)
        GET(BIO_meth_set_read) GET(BIO_meth_set_ctrl) GET(BIO_new) GET(BIO_set_data) GET(BIO_get_data)
        GET(BIO_set_init) GET(BIO_set_flags) GET(BIO_clear_flags) GET(ERR_clear_error) GET(CRYPTO_free)
#undef GET
        *(void **)&L.SSL_set_ciphersuites = ferry_crypto_symbol("SSL_set_ciphersuites"); /* OpenSSL 1.1.1 and later */
        if (state > 0) {
            bio_method = L.BIO_meth_new(L.BIO_get_new_index() | BIO_TYPE_SOURCE_SINK, "ferry secure transport");
            if (!bio_method || !L.BIO_meth_set_write(bio_method, bio_write) ||
                !L.BIO_meth_set_read(bio_method, bio_read) || !L.BIO_meth_set_ctrl(bio_method, bio_ctrl))
                state = -1;
        }
        if (state < 0)
            SVerboseOnce(@"this system's OpenSSL (libssl) was not found: Secure Transport can't make TLS connections");
    }
    pthread_mutex_unlock(&m);
    return state > 0;
}

static int openssl_version(SSLProtocol p)
{
    switch (p) {
    case kSSLProtocol3: case kSSLProtocol3Only: return 0x300;
    case kTLSProtocol1: case kTLSProtocol1Only: return 0x301;
    case kTLSProtocol11: return 0x302;
    case kTLSProtocol12: return 0x303;
    case kTLSProtocol13: return 0x304;
    default: return 0; /* the library's own limit */
    }
}
static SSLProtocol protocol_of(int v)
{
    switch (v) {
    case 0x300: return kSSLProtocol3;
    case 0x301: return kTLSProtocol1;
    case 0x302: return kTLSProtocol11;
    case 0x303: return kTLSProtocol12;
    case 0x304: return kTLSProtocol13;
    default: return kSSLProtocolUnknown;
    }
}

S_EXPORT CFTypeID SSLContextGetTypeID(void) { return FERRY_TYPE_SSLCONTEXT; }

S_EXPORT SSLContextRef SSLCreateContext(CFAllocatorRef alloc, SSLProtocolSide side, SSLConnectionType type)
{
    (void)alloc;
    if (side != kSSLClientSide || type != kSSLStreamType) {
        SVerboseOnce(@"Secure Transport: only client stream contexts are supported");
        return NULL;
    }
    if (!tls_available())
        return NULL;
    SSLContextObject *c = [[SSLContextObject alloc] init];
    c->ctx = L.SSL_CTX_new(L.TLS_client_method());
    c->ssl = c->ctx ? L.SSL_new(c->ctx) : NULL;
    void *bio = c->ssl ? L.BIO_new(bio_method) : NULL;
    if (!bio) {
        [c release];
        return NULL;
    }
    L.BIO_set_data(bio, c);
    L.BIO_set_init(bio, 1);
    L.SSL_set_bio(c->ssl, bio, bio);
    /* a write the connection can't take now is retried with what's left, as SSLWrite's callers do */
    L.SSL_ctrl(c->ssl, SSL_CTRL_MODE, SSL_MODE_ENABLE_PARTIAL_WRITE | SSL_MODE_ACCEPT_MOVING_WRITE_BUFFER, NULL);
    c->state = kSSLIdle;
    return (SSLContextRef)c;
}

S_EXPORT OSStatus SSLNewContext(Boolean isServer, SSLContextRef *contextPtr)
{
    if (!contextPtr)
        return errSecParam;
    *contextPtr = SSLCreateContext(NULL, isServer ? kSSLServerSide : kSSLClientSide, kSSLStreamType);
    return *contextPtr ? errSecSuccess : (isServer ? errSecUnimplemented : errSecAllocate);
}
S_EXPORT OSStatus SSLDisposeContext(SSLContextRef c)
{
    if (!c)
        return errSecParam;
    CFRelease((CFTypeRef)c);
    return errSecSuccess;
}

S_EXPORT OSStatus SSLGetSessionState(SSLContextRef c, SSLSessionState *state)
{
    if (!c || !state)
        return errSecParam;
    *state = CTX(c)->state;
    return errSecSuccess;
}

S_EXPORT OSStatus SSLSetSessionOption(SSLContextRef c, SSLSessionOption option, Boolean value)
{
    if (!c || option > kSSLSessionOptionEnableSessionTickets)
        return errSecParam;
    if (option == kSSLSessionOptionBreakOnServerAuth)
        CTX(c)->breakOnServerAuth = value;
    return errSecSuccess; /* the others change nothing a client here would see */
}
S_EXPORT OSStatus SSLGetSessionOption(SSLContextRef c, SSLSessionOption option, Boolean *value)
{
    if (!c || !value || option > kSSLSessionOptionEnableSessionTickets)
        return errSecParam;
    *value = option == kSSLSessionOptionBreakOnServerAuth ? CTX(c)->breakOnServerAuth : false;
    return errSecSuccess;
}

S_EXPORT OSStatus SSLSetIOFuncs(SSLContextRef c, SSLReadFunc readFunc, SSLWriteFunc writeFunc)
{
    if (!c || CTX(c)->state != kSSLIdle)
        return errSecParam;
    CTX(c)->readFunc = readFunc;
    CTX(c)->writeFunc = writeFunc;
    return errSecSuccess;
}
S_EXPORT OSStatus SSLSetConnection(SSLContextRef c, SSLConnectionRef connection)
{
    if (!c || CTX(c)->state != kSSLIdle)
        return errSecParam;
    CTX(c)->connection = connection;
    return errSecSuccess;
}
S_EXPORT OSStatus SSLGetConnection(SSLContextRef c, SSLConnectionRef *connection)
{
    if (!c || !connection)
        return errSecParam;
    *connection = CTX(c)->connection;
    return errSecSuccess;
}

S_EXPORT OSStatus SSLSetPeerDomainName(SSLContextRef c, const char *name, size_t len)
{
    if (!c || CTX(c)->state != kSSLIdle)
        return errSecParam;
    free(CTX(c)->peerName);
    CTX(c)->peerName = name ? strndup(name, len) : NULL;
    return errSecSuccess;
}
S_EXPORT OSStatus SSLGetPeerDomainNameLength(SSLContextRef c, size_t *len)
{
    if (!c || !len)
        return errSecParam;
    *len = CTX(c)->peerName ? strlen(CTX(c)->peerName) : 0;
    return errSecSuccess;
}
S_EXPORT OSStatus SSLGetPeerDomainName(SSLContextRef c, char *name, size_t *len)
{
    if (!c || !name || !len)
        return errSecParam;
    size_t have = CTX(c)->peerName ? strlen(CTX(c)->peerName) : 0;
    if (*len < have)
        return errSSLBufferOverflow;
    memcpy(name, CTX(c)->peerName ?: "", have);
    *len = have;
    return errSecSuccess;
}

S_EXPORT OSStatus SSLSetProtocolVersionMin(SSLContextRef c, SSLProtocol v)
{
    if (!c || CTX(c)->state != kSSLIdle || v == kDTLSProtocol1 || v == kDTLSProtocol12)
        return errSecParam;
    CTX(c)->minVersion = v;
    L.SSL_ctrl(CTX(c)->ssl, SSL_CTRL_SET_MIN_PROTO_VERSION, openssl_version(v), NULL);
    return errSecSuccess;
}
S_EXPORT OSStatus SSLGetProtocolVersionMin(SSLContextRef c, SSLProtocol *v)
{
    if (!c || !v)
        return errSecParam;
    *v = CTX(c)->minVersion ?: kTLSProtocol1;
    return errSecSuccess;
}
S_EXPORT OSStatus SSLSetProtocolVersionMax(SSLContextRef c, SSLProtocol v)
{
    if (!c || CTX(c)->state != kSSLIdle || v == kDTLSProtocol1 || v == kDTLSProtocol12)
        return errSecParam;
    CTX(c)->maxVersion = v;
    L.SSL_ctrl(CTX(c)->ssl, SSL_CTRL_SET_MAX_PROTO_VERSION, openssl_version(v), NULL);
    return errSecSuccess;
}
S_EXPORT OSStatus SSLGetProtocolVersionMax(SSLContextRef c, SSLProtocol *v)
{
    if (!c || !v)
        return errSecParam;
    *v = CTX(c)->maxVersion && CTX(c)->maxVersion != kTLSProtocolMaxSupported ? CTX(c)->maxVersion : kTLSProtocol13;
    return errSecSuccess;
}
S_EXPORT OSStatus SSLGetNegotiatedProtocolVersion(SSLContextRef c, SSLProtocol *p)
{
    if (!c || !p)
        return errSecParam;
    *p = CTX(c)->state == kSSLConnected ? protocol_of(L.SSL_version(CTX(c)->ssl)) : kSSLProtocolUnknown;
    return errSecSuccess;
}

/* ---- cipher suites, by their IANA numbers --------------------------------------------- */

static OSStatus list_ciphers(SSLContextRef c, SSLCipherSuite *out, size_t *n)
{
    if (!c || !n)
        return errSecParam;
    void *sk = L.SSL_get_ciphers(CTX(c)->ssl);
    size_t count = sk ? (size_t)L.OPENSSL_sk_num(sk) : 0;
    if (out) {
        if (*n < count)
            return errSecParam;
        for (size_t i = 0; i < count; i++)
            out[i] = L.SSL_CIPHER_get_protocol_id(L.OPENSSL_sk_value(sk, (int)i));
    }
    *n = count;
    return errSecSuccess;
}
S_EXPORT OSStatus SSLGetNumberSupportedCiphers(SSLContextRef c, size_t *n) { return list_ciphers(c, NULL, n); }
S_EXPORT OSStatus SSLGetSupportedCiphers(SSLContextRef c, SSLCipherSuite *out, size_t *n)
{
    return out ? list_ciphers(c, out, n) : errSecParam;
}
S_EXPORT OSStatus SSLGetNumberEnabledCiphers(SSLContextRef c, size_t *n) { return list_ciphers(c, NULL, n); }
S_EXPORT OSStatus SSLGetEnabledCiphers(SSLContextRef c, SSLCipherSuite *out, size_t *n)
{
    return out ? list_ciphers(c, out, n) : errSecParam;
}

/* The suites OpenSSL knows of those given, named for its two lists (TLS 1.3's apart). */
S_EXPORT OSStatus SSLSetEnabledCiphers(SSLContextRef c, const SSLCipherSuite *ciphers, size_t n)
{
    if (!c || (!ciphers && n) || CTX(c)->state != kSSLIdle)
        return errSecParam;
    NSMutableArray *older = [NSMutableArray array], *tls13 = [NSMutableArray array];
    for (size_t i = 0; i < n; i++) {
        unsigned char id[2] = {(unsigned char)(ciphers[i] >> 8), (unsigned char)ciphers[i]};
        const void *cipher = ciphers[i] <= 0xffff ? L.SSL_CIPHER_find(CTX(c)->ssl, id) : NULL;
        const char *name = cipher ? L.SSL_CIPHER_get_name(cipher) : NULL;
        if (name)
            [(ciphers[i] >= 0x1301 && ciphers[i] <= 0x13ff ? tls13 : older) addObject:@(name)];
    }
    if (![older count] && ![tls13 count])
        return errSSLBadCipherSuite;
    if ([older count] && !L.SSL_set_cipher_list(CTX(c)->ssl, [[older componentsJoinedByString:@":"] UTF8String]))
        return errSSLBadCipherSuite;
    if (L.SSL_set_ciphersuites && [tls13 count])
        L.SSL_set_ciphersuites(CTX(c)->ssl, [[tls13 componentsJoinedByString:@":"] UTF8String]);
    if (![older count]) /* only TLS 1.3's: nothing older then */
        L.SSL_ctrl(CTX(c)->ssl, SSL_CTRL_SET_MIN_PROTO_VERSION, 0x304, NULL);
    if (![tls13 count]) /* none of TLS 1.3's: no TLS 1.3 */
        L.SSL_ctrl(CTX(c)->ssl, SSL_CTRL_SET_MAX_PROTO_VERSION, 0x303, NULL);
    L.ERR_clear_error();
    return errSecSuccess;
}
S_EXPORT OSStatus SSLGetNegotiatedCipher(SSLContextRef c, SSLCipherSuite *suite)
{
    if (!c || !suite)
        return errSecParam;
    const void *cipher = CTX(c)->state == kSSLConnected ? L.SSL_get_current_cipher(CTX(c)->ssl) : NULL;
    if (!cipher)
        return errSecParam;
    *suite = L.SSL_CIPHER_get_protocol_id(cipher);
    return errSecSuccess;
}

/* ---- ALPN ----------------------------------------------------------------------------- */

S_EXPORT OSStatus SSLSetALPNProtocols(SSLContextRef c, CFArrayRef protocols)
{
    if (!c || !protocols || CTX(c)->state != kSSLIdle)
        return errSecParam;
    NSMutableData *wire = [NSMutableData data];
    for (id p in (NSArray *)protocols) {
        if (![p isKindOfClass:[NSString class]])
            return errSecParam;
        NSData *d = [p dataUsingEncoding:NSUTF8StringEncoding];
        unsigned char len = (unsigned char)[d length];
        if (![d length] || [d length] > 255)
            return errSecParam;
        [wire appendBytes:&len length:1];
        [wire appendData:d];
    }
    if (L.SSL_set_alpn_protos(CTX(c)->ssl, [wire bytes], (unsigned)[wire length]) != 0)
        return errSecParam;
    [CTX(c)->alpn release];
    CTX(c)->alpn = [(NSArray *)protocols copy];
    return errSecSuccess;
}
S_EXPORT OSStatus SSLCopyALPNProtocols(SSLContextRef c, CFArrayRef *protocols)
{
    if (!c || !protocols)
        return errSecParam;
    const unsigned char *p = NULL;
    unsigned len = 0;
    if (CTX(c)->state == kSSLConnected)
        L.SSL_get0_alpn_selected(CTX(c)->ssl, &p, &len);
    NSString *chosen = len ? [[[NSString alloc] initWithBytes:p length:len encoding:NSUTF8StringEncoding] autorelease]
                           : nil;
    *protocols = (CFArrayRef)[(chosen ? [NSArray arrayWithObject:chosen] : [NSArray array]) retain];
    return errSecSuccess;
}

/* ---- client authentication: none ------------------------------------------------------ */

S_EXPORT OSStatus SSLSetCertificate(SSLContextRef c, CFArrayRef certRefs)
{
    if (!c)
        return errSecParam;
    if (certRefs && CFArrayGetCount(certRefs)) {
        SVerboseOnce(@"Secure Transport: a client certificate is not supported");
        return errSecUnimplemented;
    }
    return errSecSuccess;
}
S_EXPORT OSStatus SSLSetClientSideAuthenticate(SSLContextRef c, SSLAuthenticate auth)
{
    return !c ? errSecParam : errSecUnimplemented; /* a server's choice, and this is the client side */
}
S_EXPORT OSStatus SSLGetClientCertificateState(SSLContextRef c, SSLClientCertificateState *state)
{
    if (!c || !state)
        return errSecParam;
    *state = kSSLClientCertNone;
    return errSecSuccess;
}

/* ---- the server's certificates -------------------------------------------------------- */

/* A trust for the certificates the server sent (retained), or NULL before them. */
static SecTrustRef peer_trust(SSLContextObject *c)
{
    if (c->trust)
        return c->trust;
    void *sk = L.SSL_get_peer_cert_chain(c->ssl);
    int n = sk ? L.OPENSSL_sk_num(sk) : 0;
    NSMutableArray *certs = [NSMutableArray array];
    for (int i = 0; i < n; i++) {
        unsigned char *der = NULL;
        int len = L.i2d_X509(L.OPENSSL_sk_value(sk, i), &der);
        if (len <= 0)
            continue;
        SecCertificateRef cert = SecCertificateCreateWithData(NULL, (CFDataRef)[NSData dataWithBytes:der length:len]);
        L.CRYPTO_free(der, __FILE__, __LINE__);
        if (cert) {
            [certs addObject:(id)cert];
            CFRelease(cert);
        }
    }
    if (![certs count])
        return NULL;
    CFStringRef host = c->peerName ? (CFStringRef)[NSString stringWithUTF8String:c->peerName] : NULL;
    SecPolicyRef policy = SecPolicyCreateSSL(true, host);
    SecTrustCreateWithCertificates((CFArrayRef)certs, policy, &c->trust);
    CFRelease(policy);
    return c->trust;
}

S_EXPORT OSStatus SSLCopyPeerTrust(SSLContextRef c, SecTrustRef *trust)
{
    if (!c || !trust)
        return errSecParam;
    SecTrustRef t = CTX(c)->state == kSSLIdle ? NULL : peer_trust(CTX(c));
    *trust = t ? (SecTrustRef)CFRetain(t) : NULL;
    return errSecSuccess;
}

/* ---- the connection ------------------------------------------------------------------- */

/* What an OpenSSL call that returned r means, as Secure Transport says it. */
static OSStatus status_of(SSLContextObject *c, int r)
{
    int e = L.SSL_get_error(c->ssl, r);
    OSStatus s;
    if (e == SSL_ERROR_WANT_READ || e == SSL_ERROR_WANT_WRITE)
        s = errSSLWouldBlock;
    else if (e == SSL_ERROR_ZERO_RETURN)
        s = errSSLClosedGraceful;
    else if (c->ioStatus)
        s = c->ioStatus;
    else if (c->sawEnd)
        s = errSSLClosedNoNotify;
    else
        s = errSSLProtocol;
    c->ioStatus = 0;
    L.ERR_clear_error();
    return s;
}

S_EXPORT OSStatus SSLHandshake(SSLContextRef ref)
{
    SSLContextObject *c = CTX(ref);
    if (!c || !c->readFunc || !c->writeFunc)
        return errSecParam;
    switch (c->state) {
    case kSSLConnected:
        return errSecSuccess;
    case kSSLClosed:
        return errSSLClosedGraceful;
    case kSSLAborted:
        return errSSLClosedAbort;
    default:
        break;
    }
    if (c->state == kSSLIdle) {
        if (c->peerName && *c->peerName)
            L.SSL_ctrl(c->ssl, SSL_CTRL_SET_TLSEXT_HOSTNAME, TLSEXT_NAMETYPE_host_name, c->peerName);
        c->state = kSSLHandshake;
    }
    if (!c->authReported) {
        int r = L.SSL_connect(c->ssl);
        if (r != 1) {
            OSStatus s = status_of(c, r);
            if (s != errSSLWouldBlock)
                c->state = kSSLAborted;
            return s;
        }
        if (c->breakOnServerAuth) {
            c->authReported = YES;
            return errSSLPeerAuthCompleted; /* the program checks the trust, then calls again */
        }
        SecTrustRef t = peer_trust(c);
        CFErrorRef error = NULL;
        if (!t || !SecTrustEvaluateWithError(t, &error)) {
            if (error) {
                SVerboseOnce([NSString stringWithFormat:@"Secure Transport: the server %s isn't trusted: %@",
                                                        c->peerName ?: "", [(NSError *)error localizedDescription]]);
                CFRelease(error);
            }
            L.SSL_shutdown(c->ssl);
            L.ERR_clear_error();
            c->state = kSSLAborted;
            return errSSLXCertChainInvalid;
        }
    }
    c->state = kSSLConnected;
    return errSecSuccess;
}

S_EXPORT OSStatus SSLRead(SSLContextRef ref, void *data, size_t len, size_t *processed)
{
    SSLContextObject *c = CTX(ref);
    if (processed)
        *processed = 0;
    if (!c || !processed || (!data && len))
        return errSecParam;
    if (c->state == kSSLClosed)
        return c->endStatus ?: errSSLClosedGraceful;
    if (c->state == kSSLAborted)
        return errSSLClosedAbort;
    if (c->state != kSSLConnected) {
        OSStatus s = SSLHandshake(ref);
        if (s != errSecSuccess)
            return s;
    }
    size_t got = 0;
    while (got < len) {
        int want = len - got > INT_MAX ? INT_MAX : (int)(len - got);
        int r = L.SSL_read(c->ssl, (char *)data + got, want);
        if (r > 0) {
            got += (size_t)r;
            if (!L.SSL_pending(c->ssl))
                break; /* what has come; the program asks again for more */
            continue;
        }
        OSStatus s = status_of(c, r);
        if (s == errSSLClosedGraceful || s == errSSLClosedNoNotify) {
            c->state = kSSLClosed;
            c->endStatus = s;
        } else if (s != errSSLWouldBlock)
            c->state = kSSLAborted;
        *processed = got;
        return got && s == errSSLWouldBlock ? errSecSuccess : s;
    }
    *processed = got;
    return errSecSuccess;
}

S_EXPORT OSStatus SSLWrite(SSLContextRef ref, const void *data, size_t len, size_t *processed)
{
    SSLContextObject *c = CTX(ref);
    if (processed)
        *processed = 0;
    if (!c || !processed || (!data && len))
        return errSecParam;
    if (c->state == kSSLClosed)
        return errSSLClosedGraceful;
    if (c->state == kSSLAborted)
        return errSSLClosedAbort;
    if (c->state != kSSLConnected) {
        OSStatus s = SSLHandshake(ref);
        if (s != errSecSuccess)
            return s;
    }
    size_t sent = 0;
    while (sent < len) {
        int want = len - sent > INT_MAX ? INT_MAX : (int)(len - sent);
        int r = L.SSL_write(c->ssl, (const char *)data + sent, want);
        if (r > 0) {
            sent += (size_t)r;
            continue;
        }
        OSStatus s = status_of(c, r);
        if (s != errSSLWouldBlock)
            c->state = kSSLAborted;
        *processed = sent;
        return s;
    }
    *processed = sent;
    return errSecSuccess;
}

S_EXPORT OSStatus SSLGetBufferedReadSize(SSLContextRef c, size_t *size)
{
    if (!c || !size)
        return errSecParam;
    *size = CTX(c)->state == kSSLConnected ? (size_t)L.SSL_pending(CTX(c)->ssl) : 0;
    return errSecSuccess;
}

S_EXPORT OSStatus SSLClose(SSLContextRef ref)
{
    SSLContextObject *c = CTX(ref);
    if (!c)
        return errSecParam;
    if (c->state == kSSLConnected || c->state == kSSLHandshake)
        L.SSL_shutdown(c->ssl); /* our close_notify; we don't wait for the server's */
    L.ERR_clear_error();
    if (c->state != kSSLAborted)
        c->state = kSSLClosed;
    return errSecSuccess;
}
