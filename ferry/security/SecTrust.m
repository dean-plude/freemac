/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's Security framework: certificates, policies and trust. Our own
 * code, written from Apple's public API documentation of Security
 * (SecCertificate.h, SecPolicy.h, SecTrust.h and "Evaluating a Trust and
 * Parsing the Result").
 *
 * A trust is checked by this system's OpenSSL against this system's
 * certificate authorities (OpenSSL's default places, the ones every
 * program here trusts), or against the anchors a program gives: the chain
 * is built from the certificates given, the dates checked (now, or the
 * verify date), and for an SSL policy the host name or IP address and the
 * certificate's purpose. What a Mac adds on top (its own trust settings,
 * revocation, certificate transparency, its rules for certificate
 * lifetimes) is not done.
 *
 * NSURLSession's server-trust object (the challenge's
 * protectionSpace.serverTrust) is a trust here too: the first time it is
 * asked about, Ferry connects to the server itself, directly and never
 * through a proxy, and reads the certificates it presents
 * (ferry_server_certificates, in src/servercerts.c).
 *
 * SecTrustCopyAnchorCertificates gives this system's certificate
 * authorities, read from its CA bundle (the PEM file OpenSSL and every
 * program here read), so no OpenSSL is needed for it. */
#include "SInternal.h"
#include <string.h>
#include <time.h>

/* ---- libcrypto, from OpenSSL's published API documentation -------------------------- */

typedef void X509, X509_STORE, X509_STORE_CTX, X509_VERIFY_PARAM, OPENSSL_STACK, X509_NAME, X509_NAME_ENTRY,
    ASN1_STRING;
enum {
    NID_commonName = 13,
    NID_organizationName = 17,
    X509_PURPOSE_SSL_CLIENT = 1,
    X509_PURPOSE_SSL_SERVER = 2,
    X509_V_ERR_CERT_NOT_YET_VALID = 9,
    X509_V_ERR_CERT_HAS_EXPIRED = 10,
    X509_V_ERR_HOSTNAME_MISMATCH = 62,
    X509_V_ERR_IP_ADDRESS_MISMATCH = 64,
};
#define X509_V_FLAG_PARTIAL_CHAIN 0x80000UL

static struct {
    X509 *(*d2i_X509)(X509 **, const unsigned char **, long);
    int (*i2d_X509)(X509 *, unsigned char **);
    void (*X509_free)(X509 *);
    X509_NAME *(*X509_get_subject_name)(const X509 *);
    int (*X509_NAME_get_index_by_NID)(X509_NAME *, int, int);
    X509_NAME_ENTRY *(*X509_NAME_get_entry)(const X509_NAME *, int);
    ASN1_STRING *(*X509_NAME_ENTRY_get_data)(const X509_NAME_ENTRY *);
    int (*ASN1_STRING_to_UTF8)(unsigned char **, const ASN1_STRING *);
    void (*CRYPTO_free)(void *, const char *, int);
    X509_STORE *(*X509_STORE_new)(void);
    void (*X509_STORE_free)(X509_STORE *);
    int (*X509_STORE_set_default_paths)(X509_STORE *);
    int (*X509_STORE_add_cert)(X509_STORE *, X509 *);
    X509_STORE_CTX *(*X509_STORE_CTX_new)(void);
    void (*X509_STORE_CTX_free)(X509_STORE_CTX *);
    int (*X509_STORE_CTX_init)(X509_STORE_CTX *, X509_STORE *, X509 *, OPENSSL_STACK *);
    X509_VERIFY_PARAM *(*X509_STORE_CTX_get0_param)(X509_STORE_CTX *);
    int (*X509_VERIFY_PARAM_set_flags)(X509_VERIFY_PARAM *, unsigned long);
    void (*X509_VERIFY_PARAM_set_time)(X509_VERIFY_PARAM *, time_t);
    int (*X509_VERIFY_PARAM_set1_host)(X509_VERIFY_PARAM *, const char *, size_t);
    int (*X509_VERIFY_PARAM_set1_ip_asc)(X509_VERIFY_PARAM *, const char *);
    int (*X509_VERIFY_PARAM_set_purpose)(X509_VERIFY_PARAM *, int);
    int (*X509_verify_cert)(X509_STORE_CTX *);
    int (*X509_STORE_CTX_get_error)(X509_STORE_CTX *);
    const char *(*X509_verify_cert_error_string)(long);
    OPENSSL_STACK *(*X509_STORE_CTX_get1_chain)(X509_STORE_CTX *);
    OPENSSL_STACK *(*OPENSSL_sk_new_null)(void);
    int (*OPENSSL_sk_push)(OPENSSL_STACK *, const void *);
    int (*OPENSSL_sk_num)(const OPENSSL_STACK *);
    void *(*OPENSSL_sk_value)(const OPENSSL_STACK *, int);
    void (*OPENSSL_sk_free)(OPENSSL_STACK *);
} X;

/* YES once libcrypto's calls are found; NO when this system has no libcrypto. */
static BOOL crypto(void)
{
    static int state; /* 0 not tried, 1 found, -1 missing */
    @synchronized([SCertificate class]) {
        if (!state) {
            state = 1;
#define CALL(name) if (!(*(void **)&X.name = ferry_crypto_symbol(#name))) state = -1;
            CALL(d2i_X509) CALL(i2d_X509) CALL(X509_free) CALL(X509_get_subject_name)
            CALL(X509_NAME_get_index_by_NID) CALL(X509_NAME_get_entry) CALL(X509_NAME_ENTRY_get_data)
            CALL(ASN1_STRING_to_UTF8) CALL(CRYPTO_free) CALL(X509_STORE_new) CALL(X509_STORE_free)
            CALL(X509_STORE_set_default_paths) CALL(X509_STORE_add_cert) CALL(X509_STORE_CTX_new)
            CALL(X509_STORE_CTX_free) CALL(X509_STORE_CTX_init) CALL(X509_STORE_CTX_get0_param)
            CALL(X509_VERIFY_PARAM_set_flags) CALL(X509_VERIFY_PARAM_set_time) CALL(X509_VERIFY_PARAM_set1_host)
            CALL(X509_VERIFY_PARAM_set1_ip_asc) CALL(X509_VERIFY_PARAM_set_purpose) CALL(X509_verify_cert)
            CALL(X509_STORE_CTX_get_error) CALL(X509_verify_cert_error_string) CALL(X509_STORE_CTX_get1_chain)
            CALL(OPENSSL_sk_new_null) CALL(OPENSSL_sk_push) CALL(OPENSSL_sk_num) CALL(OPENSSL_sk_value)
            CALL(OPENSSL_sk_free)
#undef CALL
            if (state < 0)
                SVerboseOnce(@"this system's OpenSSL (libcrypto) was not found: certificates can't be read");
        }
    }
    return state > 0;
}

static X509 *parse_der(NSData *der)
{
    const unsigned char *p = [der bytes];
    X509 *x = X.d2i_X509(NULL, &p, (long)[der length]);
    if (x && p != (const unsigned char *)[der bytes] + [der length]) { /* something after it */
        X.X509_free(x);
        return NULL;
    }
    return x;
}

static NSData *der_of(X509 *x)
{
    int n = X.i2d_X509(x, NULL);
    if (n <= 0)
        return nil;
    NSMutableData *d = [NSMutableData dataWithLength:(NSUInteger)n];
    unsigned char *p = [d mutableBytes];
    return X.i2d_X509(x, &p) == n ? d : nil;
}

/* ---- certificates --------------------------------------------------------------------- */

@implementation SCertificate
- (void)dealloc
{
    [der release];
    [super dealloc];
}
- (BOOL)isEqual:(id)other { return [other isKindOfClass:[SCertificate class]] && [((SCertificate *)other)->der isEqual:der]; }
- (NSUInteger)hash { return [der hash]; }
- (NSString *)description
{
    NSString *s = [(id)SecCertificateCopySubjectSummary((SecCertificateRef)self) autorelease];
    return [NSString stringWithFormat:@"<SecCertificate %p %@>", self, s ?: @"?"];
}
@end

static SCertificate *new_certificate(NSData *der)
{
    SCertificate *c = [[SCertificate alloc] init];
    c->der = [der copy];
    return c;
}

/* DER only, as on a Mac; NULL for anything else, or when this system has no libcrypto. */
S_EXPORT SecCertificateRef SecCertificateCreateWithData(CFAllocatorRef allocator, CFDataRef data)
{
    NSData *d = (NSData *)data;
    if (![d isKindOfClass:[NSData class]] || ![d length] || !crypto())
        return NULL;
    X509 *x = parse_der(d);
    if (!x)
        return NULL;
    X.X509_free(x);
    return (SecCertificateRef)new_certificate(d);
}

/* The older call, from before 10.7, that Chromium (and so Electron) still
 * makes for the certificates of a connection: the bytes in a CSSM_DATA, DER
 * whatever the type and encoding say (freemac 1.291, Kap). */
S_EXPORT OSStatus SecCertificateCreateFromData(const CSSM_DATA *data, CSSM_CERT_TYPE type, CSSM_CERT_ENCODING encoding,
                                               SecCertificateRef *certificate)
{
    if (!data || !data->Data || !data->Length || !certificate)
        return errSecParam;
    NSData *d = [NSData dataWithBytes:data->Data length:data->Length];
    *certificate = SecCertificateCreateWithData(NULL, (CFDataRef)d);
    return *certificate ? errSecSuccess : errSecDecode;
}

S_EXPORT CFDataRef SecCertificateCopyData(SecCertificateRef certificate)
{
    SCertificate *c = (SCertificate *)certificate;
    return [c isKindOfClass:[SCertificate class]] ? (CFDataRef)[c->der copy] : NULL;
}

static NSString *name_entry(SCertificate *c, int nid)
{
    if (![c isKindOfClass:[SCertificate class]] || !crypto())
        return nil;
    X509 *x = parse_der(c->der);
    if (!x)
        return nil;
    NSString *s = nil;
    X509_NAME *name = X.X509_get_subject_name(x);
    int i = name ? X.X509_NAME_get_index_by_NID(name, nid, -1) : -1;
    unsigned char *utf8 = NULL;
    int n = i >= 0 ? X.ASN1_STRING_to_UTF8(&utf8, X.X509_NAME_ENTRY_get_data(X.X509_NAME_get_entry(name, i))) : -1;
    if (n >= 0) {
        s = [[NSString alloc] initWithBytes:utf8 length:(NSUInteger)n encoding:NSUTF8StringEncoding];
        X.CRYPTO_free(utf8, "", 0);
    }
    X.X509_free(x);
    return s; /* retained */
}

/* The subject's common name, or else its organization. */
S_EXPORT CFStringRef SecCertificateCopySubjectSummary(SecCertificateRef certificate)
{
    NSString *s = name_entry((SCertificate *)certificate, NID_commonName);
    return (CFStringRef)(s ?: name_entry((SCertificate *)certificate, NID_organizationName));
}

S_EXPORT OSStatus SecCertificateCopyCommonName(SecCertificateRef certificate, CFStringRef *commonName)
{
    if (!commonName || ![(id)certificate isKindOfClass:[SCertificate class]])
        return errSecParam;
    *commonName = (CFStringRef)name_entry((SCertificate *)certificate, NID_commonName);
    return *commonName ? errSecSuccess : errSecNoSuchAttr;
}

/* ---- policies ----------------------------------------------------------------------------- */

@implementation SPolicy
- (void)dealloc
{
    [host release];
    [super dealloc];
}
- (NSString *)description
{
    return ssl ? [NSString stringWithFormat:@"<SecPolicy %p SSL %@ %@>", self, server ? @"server" : @"client", host ?: @""]
               : [NSString stringWithFormat:@"<SecPolicy %p basic X.509>", self];
}
@end

S_EXPORT SecPolicyRef SecPolicyCreateBasicX509(void)
{
    return (SecPolicyRef)[[SPolicy alloc] init];
}

S_EXPORT SecPolicyRef SecPolicyCreateSSL(Boolean server, CFStringRef hostname)
{
    SPolicy *p = [[SPolicy alloc] init];
    p->ssl = YES;
    p->server = server != 0;
    p->host = [[(NSString *)hostname description] copy];
    return (SecPolicyRef)p;
}

/* A revocation-checking policy (freemac 1.NEXT: .NET adds one to each chain
 * it builds). Ferry checks no revocation lists or OCSP responders, as a Mac
 * that can't reach them doesn't fail a chain for it, so it asks nothing
 * beyond a valid X.509 chain. */
S_EXPORT SecPolicyRef SecPolicyCreateRevocation(CFOptionFlags revocationFlags)
{
    (void)revocationFlags;
    return (SecPolicyRef)[[SPolicy alloc] init];
}

/* ---- trust -------------------------------------------------------------------------------- */

@implementation STrust
- (void)dealloc
{
    [certificates release];
    [policies release];
    [anchors release];
    [verifyDate release];
    [fetchHost release];
    [chain release];
    [error release];
    free(evidence);
    [super dealloc];
}
- (void)invalidate
{
    evaluated = trusted = NO;
    result = kSecTrustResultInvalid;
    [chain release];
    chain = nil;
    [error release];
    error = nil;
    free(evidence);
    evidence = NULL;
}
- (NSString *)description
{
    return [NSString stringWithFormat:@"<SecTrust %p %lu certificates>", self, (unsigned long)[certificates count]];
}
@end

/* One of these, or an array of them; nil for anything else. */
static NSArray *array_of(id value, Class cls)
{
    NSArray *a = [value isKindOfClass:[NSArray class]] ? value : value ? [NSArray arrayWithObject:value] : nil;
    for (id o in a)
        if (![o isKindOfClass:cls])
            return nil;
    return a;
}

/* The trust behind a SecTrustRef: our own, or the one behind NSURLSession's server trust. */
static STrust *trust_of(SecTrustRef ref)
{
    id o = (id)ref;
    if ([o isKindOfClass:[STrust class]])
        return o;
    if (![o respondsToSelector:@selector(_ferrySecurityTrust)])
        return nil;
    @synchronized(o) {
        STrust *t = [o _ferrySecurityTrust];
        if (!t) {
            t = [[STrust alloc] init];
            t->fetchHost = [[o _ferryTrustHost] copy];
            t->fetchPort = [o _ferryTrustPort] ?: 443;
            t->certificates = [[NSArray alloc] init];
            t->anchorsOnly = YES;
            SPolicy *p = (SPolicy *)SecPolicyCreateSSL(YES, (CFStringRef)t->fetchHost);
            t->policies = [[NSArray alloc] initWithObjects:p, nil];
            [p release];
            [o _setFerrySecurityTrust:t];
            [t release];
        }
        return t;
    }
}

S_EXPORT OSStatus SecTrustCreateWithCertificates(CFTypeRef certificates, CFTypeRef policies, SecTrustRef *trust)
{
    if (!trust)
        return errSecParam;
    *trust = NULL;
    NSArray *certs = array_of((id)certificates, [SCertificate class]);
    NSArray *pols = policies ? array_of((id)policies, [SPolicy class]) : [NSArray array];
    if (![certs count] || !pols)
        return errSecParam;
    STrust *t = [[STrust alloc] init];
    t->certificates = [certs copy];
    t->policies = [pols copy];
    t->anchorsOnly = YES;
    *trust = (SecTrustRef)t;
    return errSecSuccess;
}

S_EXPORT OSStatus SecTrustSetPolicies(SecTrustRef trust, CFTypeRef policies)
{
    STrust *t = trust_of(trust);
    NSArray *pols = array_of((id)policies, [SPolicy class]);
    if (!t || !pols)
        return errSecParam;
    @synchronized(t) {
        [t->policies release];
        t->policies = [pols copy];
        [t invalidate];
    }
    return errSecSuccess;
}

S_EXPORT OSStatus SecTrustCopyPolicies(SecTrustRef trust, CFArrayRef *policies)
{
    STrust *t = trust_of(trust);
    if (!t || !policies)
        return errSecParam;
    @synchronized(t) {
        *policies = (CFArrayRef)[t->policies copy];
    }
    return errSecSuccess;
}

/* Only these from then on; NULL goes back to the system's. */
S_EXPORT OSStatus SecTrustSetAnchorCertificates(SecTrustRef trust, CFArrayRef anchorCertificates)
{
    STrust *t = trust_of(trust);
    NSArray *a = anchorCertificates ? array_of((id)anchorCertificates, [SCertificate class]) : nil;
    if (!t || (anchorCertificates && !a))
        return errSecParam;
    @synchronized(t) {
        [t->anchors release];
        t->anchors = [a copy];
        t->anchorsOnly = YES;
        [t invalidate];
    }
    return errSecSuccess;
}

S_EXPORT OSStatus SecTrustSetAnchorCertificatesOnly(SecTrustRef trust, Boolean anchorCertificatesOnly)
{
    STrust *t = trust_of(trust);
    if (!t)
        return errSecParam;
    @synchronized(t) {
        t->anchorsOnly = anchorCertificatesOnly != 0;
        [t invalidate];
    }
    return errSecSuccess;
}

S_EXPORT OSStatus SecTrustSetVerifyDate(SecTrustRef trust, CFDateRef verifyDate)
{
    STrust *t = trust_of(trust);
    if (!t || ![(id)verifyDate isKindOfClass:[NSDate class]])
        return errSecParam;
    @synchronized(t) {
        [t->verifyDate release];
        t->verifyDate = [(NSDate *)verifyDate retain];
        [t invalidate];
    }
    return errSecSuccess;
}

static void collect(void *ctx, const unsigned char *der, size_t len)
{
    SCertificate *c = new_certificate([NSData dataWithBytes:der length:len]);
    [(NSMutableArray *)ctx addObject:c];
    [c release];
}

/* An IPv6 address, or four numbers with dots: checked as an address, not a name. */
static BOOL is_ip_address(NSString *host)
{
    if ([host rangeOfString:@":"].location != NSNotFound)
        return YES;
    NSArray *parts = [host componentsSeparatedByString:@"."];
    if ([parts count] != 4)
        return NO;
    for (NSString *part in parts) {
        if (![part length] || [part length] > 3)
            return NO;
        for (NSUInteger i = 0; i < [part length]; i++)
            if ([part characterAtIndex:i] < '0' || [part characterAtIndex:i] > '9')
                return NO;
    }
    return YES;
}

static void fail(STrust *t, OSStatus status, NSString *why)
{
    t->trusted = NO;
    t->result = kSecTrustResultRecoverableTrustFailure;
    t->error = SCopyError(status, why);
}

/* Builds and checks the chain once; called with the trust locked. */
static void evaluate(STrust *t)
{
    if (t->evaluated)
        return;
    t->evaluated = YES;
    if (t->fetchHost && !t->fetched) {
        t->fetched = YES;
        NSMutableArray *got = [NSMutableArray array];
        if (ferry_server_certificates([t->fetchHost UTF8String], (int)t->fetchPort, 10000, collect, got) > 0) {
            [t->certificates release];
            t->certificates = [got copy];
        }
    }
    if (![t->certificates count]) {
        t->chain = [[NSArray alloc] init];
        fail(t, errSecNotTrusted,
             [NSString stringWithFormat:@"No certificates were received from %@.", t->fetchHost ?: @"the server"]);
        return;
    }
    if (!crypto()) {
        t->chain = [t->certificates copy];
        fail(t, errSecInternalComponent, @"This system's OpenSSL (libcrypto) is needed to check certificates.");
        return;
    }

    X509_STORE *store = X.X509_STORE_new();
    X509_STORE_CTX *ctx = X.X509_STORE_CTX_new();
    OPENSSL_STACK *others = X.OPENSSL_sk_new_null();
    NSMutableArray *parsed = [NSMutableArray array];   /* to free */
    X509 *leaf = NULL;
    BOOL ok = store && ctx && others;
    for (SCertificate *c in t->certificates) {
        X509 *x = ok ? parse_der(c->der) : NULL;
        if (!x) {
            ok = NO;
            break;
        }
        [parsed addObject:[NSValue valueWithPointer:x]];
        if (!leaf)
            leaf = x;
        else
            X.OPENSSL_sk_push(others, x);
    }
    if (ok && (!t->anchors || !t->anchorsOnly))
        X.X509_STORE_set_default_paths(store);
    for (SCertificate *c in t->anchors) {
        X509 *x = ok ? parse_der(c->der) : NULL;
        if (x) {
            X.X509_STORE_add_cert(store, x);
            X.X509_free(x); /* the store keeps its own reference */
        }
    }
    int err = 0;
    if (ok && X.X509_STORE_CTX_init(ctx, store, leaf, others) == 1) {
        X509_VERIFY_PARAM *param = X.X509_STORE_CTX_get0_param(ctx);
        if (t->anchors)
            X.X509_VERIFY_PARAM_set_flags(param, X509_V_FLAG_PARTIAL_CHAIN);
        if (t->verifyDate)
            X.X509_VERIFY_PARAM_set_time(param, (time_t)[t->verifyDate timeIntervalSince1970]);
        for (SPolicy *p in t->policies) {
            if (!p->ssl)
                continue;
            X.X509_VERIFY_PARAM_set_purpose(param, p->server ? X509_PURPOSE_SSL_SERVER : X509_PURPOSE_SSL_CLIENT);
            if ([p->host length]) {
                if (is_ip_address(p->host))
                    X.X509_VERIFY_PARAM_set1_ip_asc(param, [p->host UTF8String]);
                else
                    X.X509_VERIFY_PARAM_set1_host(param, [p->host UTF8String], 0);
            }
        }
        t->trusted = X.X509_verify_cert(ctx) == 1;
        err = X.X509_STORE_CTX_get_error(ctx);
        OPENSSL_STACK *built = X.X509_STORE_CTX_get1_chain(ctx);
        if (built) {
            NSMutableArray *c = [NSMutableArray array];
            for (int i = 0; i < X.OPENSSL_sk_num(built); i++) {
                X509 *x = X.OPENSSL_sk_value(built, i);
                NSData *d = der_of(x);
                if (d) {
                    SCertificate *sc = new_certificate(d);
                    [c addObject:sc];
                    [sc release];
                }
                X.X509_free(x);
            }
            X.OPENSSL_sk_free(built);
            if ([c count])
                t->chain = [c copy];
        }
    } else {
        ok = NO;
    }
    if (!t->chain)
        t->chain = [t->certificates copy];
    NSString *name = [(id)SecCertificateCopySubjectSummary((SecCertificateRef)[t->certificates objectAtIndex:0]) autorelease];
    if (!ok) {
        fail(t, errSecDecode, @"A certificate could not be read.");
    } else if (t->trusted) {
        t->result = kSecTrustResultUnspecified;
    } else {
        NSString *why = [NSString stringWithFormat:@"The certificate for “%@” is not trusted: %s.", name ?: @"?",
                                                   X.X509_verify_cert_error_string(err)];
        if (err == X509_V_ERR_CERT_NOT_YET_VALID)
            fail(t, errSecCertificateNotValidYet, why);
        else if (err == X509_V_ERR_CERT_HAS_EXPIRED)
            fail(t, errSecCertificateExpired, why);
        else if (err == X509_V_ERR_HOSTNAME_MISMATCH || err == X509_V_ERR_IP_ADDRESS_MISMATCH)
            fail(t, errSecHostNameMismatch, why);
        else
            fail(t, errSecNotTrusted, why);
    }
    if (others)
        X.OPENSSL_sk_free(others);
    for (NSValue *v in parsed)
        X.X509_free([v pointerValue]);
    if (ctx)
        X.X509_STORE_CTX_free(ctx);
    if (store)
        X.X509_STORE_free(store);
}

S_EXPORT bool SecTrustEvaluateWithError(SecTrustRef trust, CFErrorRef *error)
{
    STrust *t = trust_of(trust);
    if (error)
        *error = NULL;
    if (!t) {
        if (error)
            *error = (CFErrorRef)SCopyError(errSecParam, nil);
        return false;
    }
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    bool trusted;
    @synchronized(t) {
        evaluate(t);
        trusted = t->trusted;
        if (error && !trusted)
            *error = (CFErrorRef)[t->error retain];
    }
    [pool drain];
    return trusted;
}

S_EXPORT OSStatus SecTrustEvaluate(SecTrustRef trust, SecTrustResultType *result)
{
    STrust *t = trust_of(trust);
    if (!t)
        return errSecParam;
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    @synchronized(t) {
        evaluate(t);
        if (result)
            *result = t->result;
    }
    [pool drain];
    return errSecSuccess;
}

S_EXPORT OSStatus SecTrustEvaluateAsyncWithError(SecTrustRef trust, dispatch_queue_t queue,
                                                 void (^result)(SecTrustRef trust, bool trusted, CFErrorRef error))
{
    STrust *t = trust_of(trust);
    if (!t || !queue || !result)
        return errSecParam;
    id ref = (id)trust;
    dispatch_async(queue, ^{
      CFErrorRef error = NULL;
      bool trusted = SecTrustEvaluateWithError((SecTrustRef)ref, &error);
      result((SecTrustRef)ref, trusted, error);
      if (error)
          CFRelease(error);
    });
    return errSecSuccess;
}

/* Whether evaluating may fetch missing intermediates and revocation answers
 * from the network; kept and reported back (freemac 1.NEXT, .NET). */
S_EXPORT OSStatus SecTrustSetNetworkFetchAllowed(SecTrustRef trust, Boolean allowFetch)
{
    STrust *t = trust_of(trust);
    if (!t)
        return errSecParam;
    @synchronized(t) {
        t->noNetworkFetch = !allowFetch;
    }
    return errSecSuccess;
}

S_EXPORT OSStatus SecTrustGetNetworkFetchAllowed(SecTrustRef trust, Boolean *allowFetch)
{
    STrust *t = trust_of(trust);
    if (!t || !allowFetch)
        return errSecParam;
    @synchronized(t) {
        *allowFetch = !t->noNetworkFetch;
    }
    return errSecSuccess;
}

S_EXPORT const CFStringRef kSecTrustResultValue = (CFStringRef)@"TrustResultValue";
S_EXPORT const CFStringRef kSecTrustEvaluationDate = (CFStringRef)@"TrustEvaluationDate";

/* The last evaluation's result, as a dictionary: its result value and when
 * it was made; NULL before any evaluation (freemac 1.NEXT, .NET). */
S_EXPORT CFDictionaryRef SecTrustCopyResult(SecTrustRef trust)
{
    STrust *t = trust_of(trust);
    if (!t)
        return NULL;
    @synchronized(t) {
        if (!t->evaluated)
            return NULL;
        NSDate *when = t->verifyDate ? t->verifyDate : [NSDate date];
        return (CFDictionaryRef)[[NSDictionary alloc]
            initWithObjectsAndKeys:@(t->result), (NSString *)kSecTrustResultValue, when,
                                   (NSString *)kSecTrustEvaluationDate, nil];
    }
}

S_EXPORT OSStatus SecTrustGetTrustResult(SecTrustRef trust, SecTrustResultType *result)
{
    STrust *t = trust_of(trust);
    if (!t || !result)
        return errSecParam;
    @synchronized(t) {
        *result = t->evaluated ? t->result : kSecTrustResultInvalid;
    }
    return errSecSuccess;
}

/* The chain, evaluated first if need be; the trust keeps it until it is changed. */
static NSArray *chain_of(SecTrustRef trust)
{
    STrust *t = trust_of(trust);
    if (!t)
        return nil;
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSArray *chain;
    @synchronized(t) {
        evaluate(t);
        chain = t->chain;
    }
    [pool drain];
    return chain;
}

S_EXPORT CFIndex SecTrustGetCertificateCount(SecTrustRef trust)
{
    return (CFIndex)[chain_of(trust) count];
}

S_EXPORT SecCertificateRef SecTrustGetCertificateAtIndex(SecTrustRef trust, CFIndex ix)
{
    NSArray *chain = chain_of(trust);
    return ix >= 0 && (NSUInteger)ix < [chain count] ? (SecCertificateRef)[chain objectAtIndex:(NSUInteger)ix] : NULL;
}

S_EXPORT CFArrayRef SecTrustCopyCertificateChain(SecTrustRef trust)
{
    NSArray *chain = chain_of(trust);
    return chain ? (CFArrayRef)[chain copy] : NULL;
}

/* ---- the system's anchors ---------------------------------------------------------- */

/* Where Linux distributions keep the bundle of trusted authorities, as PEM. */
static const char *const ca_bundles[] = {
    "/etc/ssl/certs/ca-certificates.crt", /* Debian, Ubuntu (freemac) */
    "/etc/pki/tls/certs/ca-bundle.crt",   /* Fedora */
    "/etc/ssl/ca-bundle.pem",             /* openSUSE */
    "/etc/ssl/cert.pem",                  /* Alpine, Arch */
    NULL,
};

S_EXPORT OSStatus SecTrustCopyAnchorCertificates(CFArrayRef *anchors)
{
    if (!anchors)
        return errSecParam;
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSMutableArray *out = [[NSMutableArray alloc] init];
    for (int i = 0; ca_bundles[i] && ![out count]; i++) {
        NSString *text = [NSString stringWithContentsOfFile:[NSString stringWithUTF8String:ca_bundles[i]]
                                                   encoding:NSUTF8StringEncoding
                                                      error:NULL];
        NSString *begin = @"-----BEGIN CERTIFICATE-----", *end = @"-----END CERTIFICATE-----";
        NSUInteger at = 0, length = [text length];
        while (text && at < length) {
            NSRange b = [text rangeOfString:begin options:0 range:NSMakeRange(at, length - at)];
            if (b.location == NSNotFound)
                break;
            NSUInteger body = NSMaxRange(b);
            NSRange e = [text rangeOfString:end options:0 range:NSMakeRange(body, length - body)];
            if (e.location == NSNotFound)
                break;
            NSString *base64 = [text substringWithRange:NSMakeRange(body, e.location - body)];
            NSData *der = [[NSData alloc] initWithBase64EncodedString:base64
                                                              options:NSDataBase64DecodingIgnoreUnknownCharacters];
            if ([der length]) {
                SCertificate *c = new_certificate(der);
                [out addObject:c];
                [c release];
            }
            [der release];
            at = NSMaxRange(e);
        }
    }
    *anchors = (CFArrayRef)out;
    [pool release];
    return errSecSuccess;
}

/* ---- the older certificate calls (CDSA), from Apple's public headers -------------------
 * Before 10.7 a certificate's parts were read through CSSM structures.
 * Chromium, and so Electron up to about version 20, still reads a
 * certificate's DER bytes and its subject and issuer names that way when
 * it looks at the certificates of the system and of a connection (freemac
 * 1.291, Kap). The names are read from the DER by this system's OpenSSL and
 * kept with the certificate, as a Mac keeps them for as long as the
 * certificate lives. The rest of CDSA (its trust policies and search
 * objects, its keys' CSP handles) isn't here: those calls answer that they
 * aren't, so a caller falls back or reports an error rather than stopping. */

typedef void ASN1_OBJECT;
static struct {
    X509_NAME *(*X509_get_issuer_name)(const X509 *);
    int (*X509_NAME_entry_count)(const X509_NAME *);
    int (*X509_NAME_ENTRY_set)(const X509_NAME_ENTRY *);
    ASN1_OBJECT *(*X509_NAME_ENTRY_get_object)(const X509_NAME_ENTRY *);
    const unsigned char *(*OBJ_get0_data)(const ASN1_OBJECT *);
    size_t (*OBJ_length)(const ASN1_OBJECT *);
    int (*ASN1_STRING_type)(const ASN1_STRING *);
    const unsigned char *(*ASN1_STRING_get0_data)(const ASN1_STRING *);
    int (*ASN1_STRING_length)(const ASN1_STRING *);
    int (*i2d_X509_NAME)(const X509_NAME *, unsigned char **);
} N;

static BOOL name_calls(void)
{
    static int state;
    @synchronized([SCertificate class]) {
        if (!state) {
            state = crypto() ? 1 : -1;
#define CALL(name) if (!(*(void **)&N.name = ferry_crypto_symbol(#name))) state = -1;
            CALL(X509_get_issuer_name) CALL(X509_NAME_entry_count) CALL(X509_NAME_ENTRY_set)
            CALL(X509_NAME_ENTRY_get_object) CALL(OBJ_get0_data) CALL(OBJ_length) CALL(ASN1_STRING_type)
            CALL(ASN1_STRING_get0_data) CALL(ASN1_STRING_length) CALL(i2d_X509_NAME)
#undef CALL
        }
    }
    return state > 0;
}

typedef struct { CSSM_DATA type; uint8_t valueType; CSSM_DATA value; } FCSSMTypeValuePair;
typedef struct { uint32_t numberOfPairs; FCSSMTypeValuePair *pairs; } FCSSMRDN;
typedef struct { uint32_t numberOfRDNs; FCSSMRDN *rdns; } FCSSMName;

/* One block holding the name, its RDNs, their pairs and every byte they
 * point at, kept with the certificate. */
static const FCSSMName *cssm_name(SCertificate *c, BOOL issuer)
{
    static char subject_key, issuer_key;
    void *key = issuer ? &issuer_key : &subject_key;
    NSData *kept = objc_getAssociatedObject(c, key);
    if (kept)
        return [kept bytes];
    if (!name_calls())
        return NULL;
    X509 *x = parse_der(c->der);
    if (!x)
        return NULL;
    X509_NAME *name = issuer ? N.X509_get_issuer_name(x) : X.X509_get_subject_name(x);
    int n = name ? N.X509_NAME_entry_count(name) : 0;
    int nrdn = 0;
    size_t bytes = 0;
    for (int i = 0; i < n; i++) {
        X509_NAME_ENTRY *e = X.X509_NAME_get_entry(name, i);
        int set = N.X509_NAME_ENTRY_set(e);
        if (set + 1 > nrdn)
            nrdn = set + 1;
        bytes += N.OBJ_length(N.X509_NAME_ENTRY_get_object(e)) +
                 (size_t)N.ASN1_STRING_length(X.X509_NAME_ENTRY_get_data(e));
    }
    size_t size = sizeof(FCSSMName) + (size_t)nrdn * sizeof(FCSSMRDN) + (size_t)n * sizeof(FCSSMTypeValuePair) + bytes;
    NSMutableData *block = [NSMutableData dataWithLength:size];
    uint8_t *base = [block mutableBytes];
    FCSSMName *out = (FCSSMName *)base;
    FCSSMRDN *rdns = (FCSSMRDN *)(out + 1);
    FCSSMTypeValuePair *pairs = (FCSSMTypeValuePair *)(rdns + nrdn);
    uint8_t *text = (uint8_t *)(pairs + n);
    out->numberOfRDNs = (uint32_t)nrdn;
    out->rdns = nrdn ? rdns : NULL;
    /* entries come in order, those of one RDN together */
    int at = 0;
    for (int r = 0; r < nrdn; r++) {
        rdns[r].pairs = pairs + at;
        for (int i = 0; i < n; i++) {
            X509_NAME_ENTRY *e = X.X509_NAME_get_entry(name, i);
            if (N.X509_NAME_ENTRY_set(e) != r)
                continue;
            FCSSMTypeValuePair *p = &pairs[at++];
            rdns[r].numberOfPairs++;
            ASN1_OBJECT *o = N.X509_NAME_ENTRY_get_object(e);
            size_t olen = N.OBJ_length(o);
            memcpy(text, N.OBJ_get0_data(o), olen);
            p->type = (CSSM_DATA){olen, text};
            text += olen;
            ASN1_STRING *v = X.X509_NAME_ENTRY_get_data(e);
            size_t vlen = (size_t)N.ASN1_STRING_length(v);
            memcpy(text, N.ASN1_STRING_get0_data(v), vlen);
            p->value = (CSSM_DATA){vlen, text};
            text += vlen;
            p->valueType = (uint8_t)N.ASN1_STRING_type(v);   /* OpenSSL's types are the BER tags */
        }
    }
    X.X509_free(x);
    @synchronized(c) {
        kept = objc_getAssociatedObject(c, key);
        if (!kept) {
            objc_setAssociatedObject(c, key, block, OBJC_ASSOCIATION_RETAIN);
            kept = block;
        }
    }
    return [kept bytes];
}

S_EXPORT OSStatus SecCertificateGetSubject(SecCertificateRef certificate, const void **subject)
{
    if (![(id)certificate isKindOfClass:[SCertificate class]] || !subject)
        return errSecParam;
    *subject = cssm_name((SCertificate *)certificate, NO);
    return *subject ? errSecSuccess : errSecDecode;
}

S_EXPORT OSStatus SecCertificateGetIssuer(SecCertificateRef certificate, const void **issuer)
{
    if (![(id)certificate isKindOfClass:[SCertificate class]] || !issuer)
        return errSecParam;
    *issuer = cssm_name((SCertificate *)certificate, YES);
    return *issuer ? errSecSuccess : errSecDecode;
}

/* the DER bytes, kept by the certificate */
S_EXPORT OSStatus SecCertificateGetData(SecCertificateRef certificate, CSSM_DATA *data)
{
    SCertificate *c = (SCertificate *)certificate;
    if (![c isKindOfClass:[SCertificate class]] || !data)
        return errSecParam;
    data->Length = [c->der length];
    data->Data = (uint8_t *)[c->der bytes];
    return errSecSuccess;
}

/* CDSA's handles and search objects: not here */
S_EXPORT OSStatus SecCertificateGetCLHandle(SecCertificateRef certificate, intptr_t *handle) { return errSecUnimplemented; }
S_EXPORT OSStatus SecKeyGetCSPHandle(SecKeyRef key, intptr_t *handle) { return errSecUnimplemented; }
S_EXPORT OSStatus SecKeyGetCSSMKey(SecKeyRef key, const void **cssmKey) { return errSecUnimplemented; }
S_EXPORT OSStatus SecKeyGetCredentials(SecKeyRef key, uint32_t operation, uint32_t type, const void **credentials)
{
    return errSecUnimplemented;
}
S_EXPORT OSStatus SecPolicySearchCreate(uint32_t certType, const void *policyOID, const void *value, void **searchRef)
{
    if (searchRef)
        *searchRef = NULL;
    return errSecUnimplemented;
}
S_EXPORT OSStatus SecPolicySearchCopyNext(void *searchRef, SecPolicyRef *policyRef) { return errSecUnimplemented; }
S_EXPORT OSStatus SecPolicySetValue(SecPolicyRef policyRef, const CSSM_DATA *value) { return errSecUnimplemented; }
/* The older (CDSA) results, as Chromium 91's certificate checks read them
 * (Electron 13): the result, the chain, and for each certificate in it a
 * CSSM_TP_APPLE_EVIDENCE_INFO whose status bits say whether it came with
 * the trust, is an anchor, is self-signed, or is out of date. The layout
 * and the numbers are those of the public cssmapple.h and cssmerr.h. */
typedef struct {
    uint32_t statusBits, numStatusCodes;
    int32_t *statusCodes;
    uint32_t index;
    intptr_t dlHandle, dbHandle;
    void *uniqueRecord;
} Evidence;
_Static_assert(sizeof(Evidence) == sizeof(CSSM_TP_APPLE_EVIDENCE_INFO), "the evidence layout");
enum {
    kStatusExpired = 0x1,
    kStatusNotValidYet = 0x2,
    kStatusInInputCerts = 0x4,
    kStatusInAnchors = 0x8,
    kStatusIsRoot = 0x10,
};
#define CSSMERR_TP_NOT_TRUSTED ((int32_t)0x8001212A)
#define CSSMERR_TP_CERT_EXPIRED ((int32_t)0x8001210A)
#define CSSMERR_TP_CERT_NOT_VALID_YET ((int32_t)0x8001210B)
#define CSSMERR_TP_INVALID_CERTIFICATE ((int32_t)0x80012106)
#define CSSMERR_APPLETP_HOSTNAME_MISMATCH ((int32_t)0x80012400)
#define CSSMERR_TP_INTERNAL_ERROR ((int32_t)0x80012001)

static CFDataRef name_content(SecCertificateRef certificate, BOOL issuer);

/* the CSSM code for why the trust failed; 0 when trusted */
static int32_t cssm_code(STrust *t)
{
    if (t->trusted)
        return 0;
    switch ([t->error code]) {
    case errSecCertificateExpired: return CSSMERR_TP_CERT_EXPIRED;
    case errSecCertificateNotValidYet: return CSSMERR_TP_CERT_NOT_VALID_YET;
    case errSecHostNameMismatch: return CSSMERR_APPLETP_HOSTNAME_MISMATCH;
    case errSecDecode: return CSSMERR_TP_INVALID_CERTIFICATE;
    case errSecInternalComponent: return CSSMERR_TP_INTERNAL_ERROR;
    default: return CSSMERR_TP_NOT_TRUSTED;
    }
}

/* called with the trust locked and evaluated */
static Evidence *evidence_of(STrust *t)
{
    if (t->evidence)
        return t->evidence;
    NSUInteger n = [t->chain count];
    /* the entries, then one status code each */
    Evidence *e = calloc(n ? n : 1, sizeof(Evidence) + sizeof(int32_t));
    if (!e)
        return NULL;
    int32_t *codes = (int32_t *)(e + (n ? n : 1));
    int32_t why = cssm_code(t);
    for (NSUInteger i = 0; i < n; i++) {
        SCertificate *c = [t->chain objectAtIndex:i];
        Evidence *x = &e[i];
        x->index = (uint32_t)i;
        x->statusCodes = &codes[i];
        BOOL given = [t->certificates containsObject:c];
        if (given)
            x->statusBits |= kStatusInInputCerts;
        CFDataRef subj = name_content((SecCertificateRef)c, NO), iss = name_content((SecCertificateRef)c, YES);
        BOOL root = subj && iss && CFEqual(subj, iss);
        if (subj)
            CFRelease(subj);
        if (iss)
            CFRelease(iss);
        if (root)
            x->statusBits |= kStatusIsRoot;
        /* the chain ends at an anchor when it was trusted, or at one the caller gave */
        if (i == n - 1 && ((t->trusted && (root || !given)) || [t->anchors containsObject:c]))
            x->statusBits |= kStatusInAnchors;
        /* the failure belongs to the server's own certificate */
        if (i == 0 && why) {
            if (why == CSSMERR_TP_CERT_EXPIRED)
                x->statusBits |= kStatusExpired;
            else if (why == CSSMERR_TP_CERT_NOT_VALID_YET)
                x->statusBits |= kStatusNotValidYet;
            codes[i] = why;
            x->numStatusCodes = 1;
        }
    }
    t->evidence = e;
    return e;
}

/* CSSM_TP_ACTION_DEFAULT and Apple's TLS flags: Ferry's check has nothing to set */
S_EXPORT OSStatus SecTrustSetParameters(SecTrustRef trust, uint32_t action, CFDataRef actionData)
{
    return trust_of(trust) ? errSecSuccess : errSecParam;
}
S_EXPORT OSStatus SecTrustGetResult(SecTrustRef trust, SecTrustResultType *result, CFArrayRef *chain,
                                    CSSM_TP_APPLE_EVIDENCE_INFO **statusChain)
{
    STrust *t = trust_of(trust);
    if (!t)
        return errSecParam;
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    @synchronized(t) {
        evaluate(t);
        if (result)
            *result = t->result;
        if (chain)
            *chain = (CFArrayRef)[t->chain copy];
        if (statusChain)
            *statusChain = (CSSM_TP_APPLE_EVIDENCE_INFO *)evidence_of(t);
    }
    [pool drain];
    return errSecSuccess;
}
S_EXPORT OSStatus SecTrustGetCssmResultCode(SecTrustRef trust, int32_t *resultCode)
{
    STrust *t = trust_of(trust);
    if (!t || !resultCode)
        return errSecParam;
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    @synchronized(t) {
        evaluate(t);
        *resultCode = cssm_code(t);
    }
    [pool drain];
    return errSecSuccess;
}
/* the keychains to look in for the chain: Ferry's trust looks in the system's authorities */
S_EXPORT OSStatus SecTrustSetKeychains(SecTrustRef trust, CFTypeRef keychainOrArray) { return errSecSuccess; }
/* stapled revocation answers and certificate transparency: not checked here (see the top) */
S_EXPORT OSStatus SecTrustSetOCSPResponse(SecTrustRef trust, CFTypeRef responseData) { return errSecSuccess; }
S_EXPORT OSStatus SecTrustSetSignedCertificateTimestamps(SecTrustRef trust, CFArrayRef sctArray) { return errSecSuccess; }

/* A name's DER content, without the SEQUENCE around it, which is how the
 * normalized names are compared: a certificate's issuer with its issuer's
 * subject. The name is given as the certificate holds it; a Mac also folds
 * case and spaces, which certificates from one authority already agree in. */
static CFDataRef name_content(SecCertificateRef certificate, BOOL issuer)
{
    SCertificate *c = (SCertificate *)certificate;
    if (![c isKindOfClass:[SCertificate class]] || !name_calls())
        return NULL;
    X509 *x = parse_der(c->der);
    if (!x)
        return NULL;
    X509_NAME *name = issuer ? N.X509_get_issuer_name(x) : X.X509_get_subject_name(x);
    NSData *out = nil;
    int n = name ? N.i2d_X509_NAME(name, NULL) : 0;
    if (n > 2) {
        NSMutableData *d = [NSMutableData dataWithLength:(NSUInteger)n];
        unsigned char *p = [d mutableBytes];
        if (N.i2d_X509_NAME(name, &p) == n) {
            const uint8_t *b = [d bytes];
            size_t head = 2;   /* the SEQUENCE's tag and its length, short or long form */
            if (b[1] & 0x80)
                head += b[1] & 0x7f;
            if (head < (size_t)n)
                out = [[NSData alloc] initWithBytes:b + head length:(NSUInteger)n - head];
        }
    }
    X.X509_free(x);
    return (CFDataRef)out;
}

S_EXPORT CFDataRef SecCertificateCopyNormalizedIssuerContent(SecCertificateRef certificate, CFErrorRef *error)
{
    return name_content(certificate, YES);
}
S_EXPORT CFDataRef SecCertificateCopyNormalizedSubjectContent(SecCertificateRef certificate, CFErrorRef *error)
{
    return name_content(certificate, NO);
}
