/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's Security framework: reading and checking a Mac program's code
 * signature (freemac 1.289). Our own code, written from Apple's public
 * documentation of code signing (TN2206 "macOS Code Signing In Depth",
 * the "Code Signing Guide", the codesign(1) and csreq(1) manual pages and
 * the Code Signing Requirement Language), the published layout of a
 * Mach-O file's LC_CODE_SIGNATURE data, and the description of the
 * signature's blobs and of compiled requirements in two open source
 * projects: apple-codesign (MPL 2.0) and Sparkle (MIT). No Apple code is
 * used.
 *
 * A signature is read from the program's executable (the x86_64 part of a
 * universal one, or each part when all are asked for) and checked the way
 * the documentation describes: every page of the code against the code
 * directory's hashes; the Info.plist, the requirements, the sealed
 * resources (_CodeSignature/CodeResources) and the entitlements against
 * its special slots; each resource file against its seal, with code
 * nested in the bundle checked by its own signature's hash; and the CMS
 * signature over the code directory, by this system's OpenSSL.
 *
 * Whom to trust: a signature counts as Apple's (what "anchor apple
 * generic" asks) only when its certificate chain ends at Apple's root
 * certificate authority, recognised by the published SHA-256 fingerprint
 * of the "Apple Root CA" certificate, which travels in every signature.
 * Nothing else on this system is trusted for code. A signature's dates
 * aren't checked against today, as a Mac doesn't for a signature made
 * while its certificate was valid.
 *
 * Requirements are compiled from their text into the binary form a Mac
 * uses, decompiled back to text, and evaluated against a signature. Built
 * without ARC. */
#include "SInternal.h"

#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

/* ---- libcrypto, from OpenSSL's published API documentation ---------------------------- */

typedef void X509, X509_STORE, X509_STORE_CTX, X509_VERIFY_PARAM, OPENSSL_STACK, X509_NAME, X509_NAME_ENTRY,
    ASN1_STRING, ASN1_OBJECT, X509_EXTENSION, CMS_ContentInfo, BIO;
enum {
    CMS_NO_SIGNER_CERT_VERIFY = 0x20,
    CMS_BINARY = 0x80,
};
#define X509_V_FLAG_IGNORE_CRITICAL 0x10UL
#define X509_V_FLAG_NO_CHECK_TIME 0x200000UL

static struct {
    X509 *(*d2i_X509)(X509 **, const unsigned char **, long);
    int (*i2d_X509)(X509 *, unsigned char **);
    void (*X509_free)(X509 *);
    X509_NAME *(*X509_get_subject_name)(const X509 *);
    X509_NAME *(*X509_get_issuer_name)(const X509 *);
    int (*X509_NAME_get_index_by_OBJ)(X509_NAME *, const ASN1_OBJECT *, int);
    X509_NAME_ENTRY *(*X509_NAME_get_entry)(const X509_NAME *, int);
    ASN1_STRING *(*X509_NAME_ENTRY_get_data)(const X509_NAME_ENTRY *);
    int (*ASN1_STRING_to_UTF8)(unsigned char **, const ASN1_STRING *);
    const unsigned char *(*ASN1_STRING_get0_data)(const ASN1_STRING *);
    int (*ASN1_STRING_length)(const ASN1_STRING *);
    void (*CRYPTO_free)(void *, const char *, int);
    ASN1_OBJECT *(*OBJ_txt2obj)(const char *, int);
    void (*ASN1_OBJECT_free)(ASN1_OBJECT *);
    int (*X509_get_ext_by_OBJ)(const X509 *, const ASN1_OBJECT *, int);
    X509_EXTENSION *(*X509_get_ext)(const X509 *, int);
    ASN1_STRING *(*X509_EXTENSION_get_data)(X509_EXTENSION *);
    X509_STORE *(*X509_STORE_new)(void);
    void (*X509_STORE_free)(X509_STORE *);
    int (*X509_STORE_add_cert)(X509_STORE *, X509 *);
    X509_STORE_CTX *(*X509_STORE_CTX_new)(void);
    void (*X509_STORE_CTX_free)(X509_STORE_CTX *);
    int (*X509_STORE_CTX_init)(X509_STORE_CTX *, X509_STORE *, X509 *, OPENSSL_STACK *);
    X509_VERIFY_PARAM *(*X509_STORE_CTX_get0_param)(X509_STORE_CTX *);
    int (*X509_VERIFY_PARAM_set_flags)(X509_VERIFY_PARAM *, unsigned long);
    int (*X509_verify_cert)(X509_STORE_CTX *);
    OPENSSL_STACK *(*X509_STORE_CTX_get1_chain)(X509_STORE_CTX *);
    int (*OPENSSL_sk_num)(const OPENSSL_STACK *);
    void *(*OPENSSL_sk_value)(const OPENSSL_STACK *, int);
    void (*OPENSSL_sk_free)(OPENSSL_STACK *);
    void (*OPENSSL_sk_pop_free)(OPENSSL_STACK *, void (*)(void *));
    CMS_ContentInfo *(*d2i_CMS_ContentInfo)(CMS_ContentInfo **, const unsigned char **, long);
    void (*CMS_ContentInfo_free)(CMS_ContentInfo *);
    int (*CMS_verify)(CMS_ContentInfo *, OPENSSL_STACK *, X509_STORE *, BIO *, BIO *, unsigned int);
    OPENSSL_STACK *(*CMS_get0_signers)(CMS_ContentInfo *);
    OPENSSL_STACK *(*CMS_get1_certs)(CMS_ContentInfo *);
    BIO *(*BIO_new_mem_buf)(const void *, int);
    int (*BIO_free)(BIO *);
    void (*ERR_clear_error)(void);
} X;

static BOOL crypto(void)
{
    static int state;
    @synchronized([SSignature class]) {
        if (!state) {
            state = 1;
#define CALL(name) if (!(*(void **)&X.name = ferry_crypto_symbol(#name))) state = -1;
            CALL(d2i_X509) CALL(i2d_X509) CALL(X509_free) CALL(X509_get_subject_name) CALL(X509_get_issuer_name)
            CALL(X509_NAME_get_index_by_OBJ) CALL(X509_NAME_get_entry) CALL(X509_NAME_ENTRY_get_data)
            CALL(ASN1_STRING_to_UTF8) CALL(ASN1_STRING_get0_data) CALL(ASN1_STRING_length) CALL(CRYPTO_free)
            CALL(OBJ_txt2obj) CALL(ASN1_OBJECT_free) CALL(X509_get_ext_by_OBJ) CALL(X509_get_ext)
            CALL(X509_EXTENSION_get_data) CALL(X509_STORE_new) CALL(X509_STORE_free) CALL(X509_STORE_add_cert)
            CALL(X509_STORE_CTX_new) CALL(X509_STORE_CTX_free) CALL(X509_STORE_CTX_init)
            CALL(X509_STORE_CTX_get0_param) CALL(X509_VERIFY_PARAM_set_flags) CALL(X509_verify_cert)
            CALL(X509_STORE_CTX_get1_chain) CALL(OPENSSL_sk_num) CALL(OPENSSL_sk_value) CALL(OPENSSL_sk_free)
            CALL(OPENSSL_sk_pop_free) CALL(d2i_CMS_ContentInfo) CALL(CMS_ContentInfo_free) CALL(CMS_verify)
            CALL(CMS_get0_signers) CALL(CMS_get1_certs) CALL(BIO_new_mem_buf) CALL(BIO_free) CALL(ERR_clear_error)
#undef CALL
            if (state < 0)
                SVerboseOnce(@"this system's OpenSSL (libcrypto) was not found: code signatures can't be checked");
        }
    }
    return state > 0;
}

static X509 *x509_of(NSData *der)
{
    const unsigned char *p = [der bytes];
    return X.d2i_X509(NULL, &p, (long)[der length]);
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

/* The published SHA-256 fingerprint of Apple's root certificate authority
 * ("Apple Root CA"), whose certificate every Developer ID and Mac App
 * Store signature carries at the end of its chain. */
static const unsigned char kAppleRootSHA256[32] = {
    0xb0, 0xb1, 0x73, 0x0e, 0xcb, 0xc7, 0xff, 0x45, 0x05, 0x14, 0x2c, 0x49, 0xf1, 0x29, 0x5e, 0x6e,
    0xda, 0x6b, 0xca, 0xed, 0x7e, 0x2c, 0x68, 0xc5, 0xbe, 0x91, 0xb5, 0xa1, 0x10, 0x01, 0xf0, 0x24,
};

static BOOL is_apple_root(NSData *der)
{
    unsigned char md[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256([der bytes], (CC_LONG)[der length], md);
    return !memcmp(md, kAppleRootSHA256, sizeof md);
}

/* ---- bytes ------------------------------------------------------------------------------ */

static uint32_t be32(const uint8_t *p) { return (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3]; }
static uint64_t be64(const uint8_t *p) { return (uint64_t)be32(p) << 32 | be32(p + 4); }
static uint32_t le32(const uint8_t *p) { return (uint32_t)p[3] << 24 | (uint32_t)p[2] << 16 | (uint32_t)p[1] << 8 | p[0]; }

/* the digest a code directory's hashType names, at its full length (0: not known) */
static size_t digest(int type, const void *data, size_t len, unsigned char *out)
{
    const uint8_t *p = data;
    switch (type) {
    case 1: {
        CC_SHA1_CTX c;
        CC_SHA1_Init(&c);
        for (size_t o = 0; o < len; o += 1u << 20)
            CC_SHA1_Update(&c, p + o, (CC_LONG)MIN(len - o, (size_t)1 << 20));
        CC_SHA1_Final(out, &c);
        return 20;
    }
    case 2:
    case 3: {
        CC_SHA256_CTX c;
        CC_SHA256_Init(&c);
        for (size_t o = 0; o < len; o += 1u << 20)
            CC_SHA256_Update(&c, p + o, (CC_LONG)MIN(len - o, (size_t)1 << 20));
        CC_SHA256_Final(out, &c);
        return 32;
    }
    case 4: {
        CC_SHA384_CTX c;
        CC_SHA384_Init(&c);
        for (size_t o = 0; o < len; o += 1u << 20)
            CC_SHA384_Update(&c, p + o, (CC_LONG)MIN(len - o, (size_t)1 << 20));
        CC_SHA384_Final(out, &c);
        return 48;
    }
    }
    return 0;
}

static int strength(int type) { return type == 4 ? 4 : type == 2 ? 3 : type == 3 ? 2 : type == 1 ? 1 : 0; }

static NSData *map_file(NSString *path)
{
    return [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:NULL];
}

/* ---- Mach-O: the parts of a file and the signature in each ----------------------------- */

typedef struct {
    NSUInteger offset, size;
    uint32_t cputype;
} Slice;

enum { CPU_X86_64 = 0x01000007, CPU_ARM64 = 0x0100000c, CPU_I386 = 7 };

/* the parts of a Mach-O file, or 0 when it is none */
static int slices_of(NSData *file, Slice *out, int max)
{
    const uint8_t *b = [file bytes];
    NSUInteger len = [file length];
    if (len < 8)
        return 0;
    uint32_t magic = be32(b);
    if (magic == 0xcafebabe || magic == 0xcafebabf) {
        BOOL wide = magic == 0xcafebabf;
        uint32_t n = be32(b + 4), size = wide ? 32 : 20;
        if (n == 0 || n > 16 || 8 + (NSUInteger)n * size > len)
            return 0;
        int got = 0;
        for (uint32_t i = 0; i < n && got < max; i++) {
            const uint8_t *e = b + 8 + i * size;
            uint64_t off = wide ? be64(e + 8) : be32(e + 8), sz = wide ? be64(e + 16) : be32(e + 12);
            if (off > len || sz > len - off)
                return 0;
            out[got++] = (Slice){(NSUInteger)off, (NSUInteger)sz, be32(e)};
        }
        return got;
    }
    uint32_t m = le32(b);
    if (m == 0xfeedfacf || m == 0xfeedface) {
        out[0] = (Slice){0, len, le32(b + 4)};
        return 1;
    }
    return 0;
}

/* where a part's signature is: its LC_CODE_SIGNATURE data, offsets within the part */
static BOOL signature_of(NSData *file, Slice s, NSUInteger *dataoff, NSUInteger *datasize)
{
    const uint8_t *b = (const uint8_t *)[file bytes] + s.offset;
    if (s.size < 32)
        return NO;
    uint32_t magic = le32(b);
    NSUInteger header = magic == 0xfeedfacf ? 32 : magic == 0xfeedface ? 28 : 0;
    if (!header)
        return NO;
    uint32_t ncmds = le32(b + 16), sizeofcmds = le32(b + 20);
    if (header + (NSUInteger)sizeofcmds > s.size)
        return NO;
    NSUInteger at = header;
    for (uint32_t i = 0; i < ncmds; i++) {
        if (at + 8 > header + sizeofcmds)
            return NO;
        uint32_t cmd = le32(b + at), size = le32(b + at + 4);
        if (size < 8 || at + size > header + sizeofcmds)
            return NO;
        if (cmd == 0x1d && size >= 16) {
            uint32_t off = le32(b + at + 8), sz = le32(b + at + 12);
            if (off > s.size || sz > s.size - off || sz < 12)
                return NO;
            *dataoff = off;
            *datasize = sz;
            return YES;
        }
        at += size;
    }
    return NO;
}

/* ---- the signature's blobs ---------------------------------------------------------------- */

/* A code directory, its fields checked against its length. */
typedef struct {
    const uint8_t *p;
    uint32_t length, version, flags, hashOffset, identOffset, nSpecial, nCode, teamOffset;
    uint64_t codeLimit;
    uint8_t hashSize, hashType, pageSize;
} CDir;

static BOOL read_cd(NSData *blob, CDir *cd)
{
    const uint8_t *p = [blob bytes];
    NSUInteger len = [blob length];
    if (len < 44 || be32(p) != 0xfade0c02)
        return NO;
    memset(cd, 0, sizeof *cd);
    cd->p = p;
    cd->length = be32(p + 4);
    cd->version = be32(p + 8);
    cd->flags = be32(p + 12);
    cd->hashOffset = be32(p + 16);
    cd->identOffset = be32(p + 20);
    cd->nSpecial = be32(p + 24);
    cd->nCode = be32(p + 28);
    cd->codeLimit = be32(p + 32);
    cd->hashSize = p[36];
    cd->hashType = p[37];
    cd->pageSize = p[39];
    if (cd->length != len || cd->identOffset >= len || !memchr(p + cd->identOffset, 0, len - cd->identOffset))
        return NO;
    if (cd->version >= 0x20200 && len >= 52)
        cd->teamOffset = be32(p + 48);
    if (cd->teamOffset && (cd->teamOffset >= len || !memchr(p + cd->teamOffset, 0, len - cd->teamOffset)))
        return NO;
    if (cd->version >= 0x20300 && len >= 64 && be64(p + 56))
        cd->codeLimit = be64(p + 56);
    unsigned char probe[64];
    size_t full = digest(cd->hashType, "", 0, probe);
    if (!full || cd->hashSize == 0 || cd->hashSize > full || cd->pageSize > 30)
        return NO;
    uint64_t special = (uint64_t)cd->nSpecial * cd->hashSize, code = (uint64_t)cd->nCode * cd->hashSize;
    return special <= cd->hashOffset && cd->hashOffset + code <= len;
}

static const uint8_t *slot_hash(const CDir *cd, int slot) /* slot < 0: special */
{
    return cd->p + (int64_t)cd->hashOffset + (int64_t)slot * cd->hashSize;
}

static BOOL is_zero(const uint8_t *p, size_t n)
{
    for (size_t i = 0; i < n; i++)
        if (p[i])
            return NO;
    return YES;
}

static NSData *cdhash_of(NSData *blob, int type)
{
    unsigned char md[64];
    digest(type, [blob bytes], [blob length], md);
    return [NSData dataWithBytes:md length:20];
}

/* the blobs of a part's embedded signature, by their slot type */
static NSDictionary *blobs_of(NSData *file, Slice s, NSUInteger dataoff, NSUInteger datasize)
{
    const uint8_t *b = (const uint8_t *)[file bytes] + s.offset + dataoff;
    if (be32(b) != 0xfade0cc0)
        return nil;
    uint32_t length = be32(b + 4), count = be32(b + 8);
    if (length > datasize || length < 12 || count > 64 || 12 + (NSUInteger)count * 8 > length)
        return nil;
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (uint32_t i = 0; i < count; i++) {
        uint32_t type = be32(b + 12 + i * 8), off = be32(b + 16 + i * 8);
        if (off + 8 > length)
            return nil;
        uint32_t blen = be32(b + off + 4);
        if (blen < 8 || off + blen > length)
            return nil;
        [d setObject:[NSData dataWithBytes:b + off length:blen] forKey:[NSNumber numberWithUnsignedInt:type]];
    }
    return d;
}

/* ---- a signature as read --------------------------------------------------------------- */

@implementation SSignature
- (void)dealloc
{
    [identifier release];
    [teamIdentifier release];
    [cdhash release];
    [cdhashes release];
    [allCdhashes release];
    [codeDirectory release];
    [requirements release];
    [entitlements release];
    [entitlementsDict release];
    [cms release];
    [certificates release];
    [infoPlist release];
    [executable release];
    [base release];
    [format release];
    [super dealloc];
}
@end

static NSString *cpu_name(uint32_t t)
{
    return t == CPU_X86_64 ? @"x86_64" : t == CPU_ARM64 ? @"arm64" : t == CPU_I386 ? @"i386" : @"?";
}

/* Where a piece of code's parts are: its executable, and for a bundle the
 * folder its signature seals (Contents for an app, Versions/A for a
 * framework, the bundle itself otherwise). */
static BOOL locate(NSString *path, NSString **exe, NSString **base)
{
    BOOL dir = NO;
    if (![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&dir])
        return NO;
    if (!dir) {
        *exe = path;
        *base = nil;
        return YES;
    }
    NSBundle *b = [NSBundle bundleWithPath:path];
    NSString *e = [b executablePath];
    if (!e)
        return NO;
    char buf[1024];
    const char *real = realpath([e fileSystemRepresentation], buf);
    e = real ? [NSString stringWithUTF8String:real] : e;
    NSString *d = [e stringByDeletingLastPathComponent];
    *exe = e;
    *base = [[d lastPathComponent] isEqual:@"MacOS"] ? [d stringByDeletingLastPathComponent] : d;
    return YES;
}

static NSString *info_plist_path(NSString *base)
{
    NSString *p = [base stringByAppendingPathComponent:@"Info.plist"];
    if ([[NSFileManager defaultManager] fileExistsAtPath:p])
        return p;
    p = [base stringByAppendingPathComponent:@"Resources/Info.plist"];
    return [[NSFileManager defaultManager] fileExistsAtPath:p] ? p : nil;
}

/* the part a signature is read from: x86_64, else arm64, else the first */
static int preferred(const Slice *s, int n)
{
    for (int i = 0; i < n; i++)
        if (s[i].cputype == CPU_X86_64)
            return i;
    for (int i = 0; i < n; i++)
        if (s[i].cputype == CPU_ARM64)
            return i;
    return 0;
}

/* The code directories of one part, strongest first. */
static NSArray *directories_of(NSDictionary *blobs)
{
    NSMutableArray *cds = [NSMutableArray array];
    for (uint32_t type = 0; type <= 0x1004; type = type ? type + 1 : 0x1000) {
        NSData *b = [blobs objectForKey:[NSNumber numberWithUnsignedInt:type]];
        CDir cd;
        if (b && read_cd(b, &cd))
            [cds addObject:b];
    }
    [cds sortUsingComparator:^NSComparisonResult(NSData *a, NSData *b) {
        CDir x, y;
        read_cd(a, &x);
        read_cd(b, &y);
        int sx = strength(x.hashType), sy = strength(y.hashType);
        return sx > sy ? NSOrderedAscending : sx < sy ? NSOrderedDescending : NSOrderedSame;
    }];
    return cds;
}

static NSString *str_at(const uint8_t *p) { return [NSString stringWithUTF8String:(const char *)p]; }

/* The CMS signature: checked over the primary code directory, and its
 * signer's chain built to Apple's root when it ends there. */
static void read_cms(SSignature *sig, NSData *cmsBlob, NSData *primary)
{
    sig->adhoc = YES;
    if ([cmsBlob length] <= 8 || be32([cmsBlob bytes]) != 0xfade0b01)
        return;
    sig->adhoc = NO;
    NSData *payload = [cmsBlob subdataWithRange:NSMakeRange(8, [cmsBlob length] - 8)];
    sig->cms = [payload retain];
    if (!crypto())
        return;
    const unsigned char *p = [payload bytes];
    CMS_ContentInfo *cms = X.d2i_CMS_ContentInfo(NULL, &p, (long)[payload length]);
    if (!cms)
        return;
    BIO *content = X.BIO_new_mem_buf([primary bytes], (int)[primary length]);
    X509_STORE *empty = X.X509_STORE_new();
    OPENSSL_STACK *certs = X.CMS_get1_certs(cms);
    BOOL ok = content && empty &&
              X.CMS_verify(cms, NULL, empty, content, NULL, CMS_BINARY | CMS_NO_SIGNER_CERT_VERIFY) == 1;
    NSMutableArray *chain = [NSMutableArray array];
    if (ok) {
        sig->cmsVerified = YES;
        OPENSSL_STACK *signers = X.CMS_get0_signers(cms);
        X509 *leaf = signers && X.OPENSSL_sk_num(signers) > 0 ? X.OPENSSL_sk_value(signers, 0) : NULL;
        X509 *root = NULL;
        for (int i = 0; certs && i < X.OPENSSL_sk_num(certs); i++) {
            X509 *c = X.OPENSSL_sk_value(certs, i);
            NSData *der = der_of(c);
            if (der && is_apple_root(der))
                root = c;
        }
        if (leaf && root) {
            X509_STORE *store = X.X509_STORE_new();
            X509_STORE_CTX *ctx = X.X509_STORE_CTX_new();
            if (store && ctx && X.X509_STORE_add_cert(store, root) == 1 &&
                X.X509_STORE_CTX_init(ctx, store, leaf, certs) == 1) {
                X.X509_VERIFY_PARAM_set_flags(X.X509_STORE_CTX_get0_param(ctx),
                                              X509_V_FLAG_IGNORE_CRITICAL | X509_V_FLAG_NO_CHECK_TIME);
                if (X.X509_verify_cert(ctx) == 1) {
                    OPENSSL_STACK *built = X.X509_STORE_CTX_get1_chain(ctx);
                    for (int i = 0; built && i < X.OPENSSL_sk_num(built); i++) {
                        NSData *der = der_of(X.OPENSSL_sk_value(built, i));
                        if (der)
                            [chain addObject:der];
                    }
                    if (built)
                        X.OPENSSL_sk_pop_free(built, (void (*)(void *))X.X509_free);
                    sig->appleAnchored = [chain count] && is_apple_root([chain lastObject]);
                }
            }
            if (ctx)
                X.X509_STORE_CTX_free(ctx);
            if (store)
                X.X509_STORE_free(store);
        }
        if (![chain count] && leaf) { /* not Apple's: the signer, then the others as given */
            NSData *l = der_of(leaf);
            if (l)
                [chain addObject:l];
            for (int i = 0; certs && i < X.OPENSSL_sk_num(certs); i++) {
                NSData *der = der_of(X.OPENSSL_sk_value(certs, i));
                if (der && ![chain containsObject:der])
                    [chain addObject:der];
            }
        }
    }
    sig->certificates = [chain copy];
    if (certs)
        X.OPENSSL_sk_pop_free(certs, (void (*)(void *))X.X509_free);
    if (empty)
        X.X509_STORE_free(empty);
    if (content)
        X.BIO_free(content);
    X.CMS_ContentInfo_free(cms);
    X.ERR_clear_error();
}

SSignature *SReadSignature(NSString *path, OSStatus *status)
{
    NSString *exe = nil, *base = nil;
    if (!locate(path, &exe, &base)) {
        *status = errSecCSStaticCodeNotFound;
        return nil;
    }
    NSData *file = map_file(exe);
    Slice slices[16];
    int n = file ? slices_of(file, slices, 16) : 0;
    if (!n) {
        *status = errSecCSUnsigned;
        return nil;
    }
    Slice s = slices[preferred(slices, n)];
    NSUInteger off = 0, size = 0;
    NSDictionary *blobs = signature_of(file, s, &off, &size) ? blobs_of(file, s, off, size) : nil;
    NSArray *cds = directories_of(blobs);
    if (![cds count]) {
        *status = blobs ? errSecCSSignatureInvalid : errSecCSUnsigned;
        return nil;
    }
    SSignature *sig = [[[SSignature alloc] init] autorelease];
    NSData *primaryBlob = [blobs objectForKey:@0] ?: [cds objectAtIndex:0];
    CDir best;
    read_cd([cds objectAtIndex:0], &best);
    sig->codeDirectory = [[cds objectAtIndex:0] retain];
    sig->hashType = best.hashType;
    sig->flags = best.flags;
    sig->identifier = [str_at(best.p + best.identOffset) retain];
    if (best.teamOffset)
        sig->teamIdentifier = [str_at(best.p + best.teamOffset) retain];
    sig->cdhash = [cdhash_of([cds objectAtIndex:0], best.hashType) retain];
    NSMutableArray *all = [NSMutableArray array];
    for (NSData *b in cds) {
        CDir cd;
        read_cd(b, &cd);
        [all addObject:cdhash_of(b, cd.hashType)];
    }
    sig->cdhashes = [all copy];
    NSMutableArray *every = [NSMutableArray arrayWithArray:all];
    for (int i = 0; i < n; i++) {
        NSUInteger o = 0, z = 0;
        NSDictionary *bl = signature_of(file, slices[i], &o, &z) ? blobs_of(file, slices[i], o, z) : nil;
        for (NSData *b in directories_of(bl)) {
            CDir cd;
            read_cd(b, &cd);
            NSData *h = cdhash_of(b, cd.hashType);
            if (![every containsObject:h])
                [every addObject:h];
        }
    }
    sig->allCdhashes = [every copy];
    sig->requirements = [[blobs objectForKey:@2] retain];
    NSData *ent = [blobs objectForKey:@5];
    if ([ent length] > 8 && be32([ent bytes]) == 0xfade7171) {
        sig->entitlements = [ent retain];
        id dict = [NSPropertyListSerialization propertyListWithData:[ent subdataWithRange:NSMakeRange(8, [ent length] - 8)]
                                                            options:0
                                                             format:NULL
                                                              error:NULL];
        if ([dict isKindOfClass:[NSDictionary class]])
            sig->entitlementsDict = [dict retain];
    }
    read_cms(sig, [blobs objectForKey:@0x10000], primaryBlob);
    sig->executable = [exe copy];
    sig->base = [base copy];
    NSString *plist = base ? info_plist_path(base) : nil;
    if (plist)
        sig->infoPlist = [[NSDictionary dictionaryWithContentsOfFile:plist] retain];
    NSMutableArray *arches = [NSMutableArray array];
    for (int i = 0; i < n; i++)
        [arches addObject:cpu_name(slices[i].cputype)];
    NSString *kind = n > 1 ? [NSString stringWithFormat:@"Mach-O universal (%@)", [arches componentsJoinedByString:@" "]]
                           : [NSString stringWithFormat:@"Mach-O thin (%@)", [arches firstObject]];
    sig->format = [(base ? [@"bundle with " stringByAppendingString:kind] : kind) copy];
    *status = errSecSuccess;
    return sig;
}

/* ---- checking a signature ----------------------------------------------------------------- */

static OSStatus fail(NSString *why, OSStatus status)
{
    SVerboseOnce([NSString stringWithFormat:@"code signature check: %@", why]);
    return status;
}

/* one part's code pages against each code directory, and its special slots */
static OSStatus check_slice(NSData *file, Slice s, NSString *base, SecCSFlags flags, NSString *name)
{
    NSUInteger off = 0, size = 0;
    NSDictionary *blobs = signature_of(file, s, &off, &size) ? blobs_of(file, s, off, size) : nil;
    if (!blobs)
        return fail([NSString stringWithFormat:@"%@ (%@) is not signed", name, cpu_name(s.cputype)], errSecCSUnsigned);
    NSArray *cds = directories_of(blobs);
    if (![cds count] || ![blobs objectForKey:@0])
        return fail([NSString stringWithFormat:@"%@ has no code directory", name], errSecCSSignatureInvalid);
    const uint8_t *code = (const uint8_t *)[file bytes] + s.offset;
    for (NSData *b in cds) {
        CDir cd;
        read_cd(b, &cd);
        unsigned char md[64];
        if (!(flags & kSecCSDoNotValidateExecutable)) {
            uint64_t page = cd.pageSize ? (uint64_t)1 << cd.pageSize : cd.codeLimit;
            if (cd.codeLimit > off || cd.codeLimit < off || (page && (cd.codeLimit + page - 1) / page != cd.nCode) ||
                (!page && cd.nCode))
                return fail([NSString stringWithFormat:@"%@'s code directory doesn't cover its code", name],
                            errSecCSSignatureInvalid);
            for (uint32_t i = 0; i < cd.nCode; i++) {
                uint64_t start = i * page, end = MIN(start + page, cd.codeLimit);
                digest(cd.hashType, code + start, (size_t)(end - start), md);
                if (memcmp(md, slot_hash(&cd, (int)i), cd.hashSize))
                    return fail([NSString stringWithFormat:@"page %u of %@ (%@) was changed", i, name,
                                                           cpu_name(s.cputype)],
                                errSecCSSignatureFailed);
            }
        }
        /* special slots: -1 Info.plist, -2 requirements, -3 resources, -5 and -7 entitlements */
        struct {
            int slot;
            NSData *data;
            BOOL file;
        } special[] = {
            {1, nil, YES}, {2, [blobs objectForKey:@2], NO}, {3, nil, YES}, {5, [blobs objectForKey:@5], NO},
            {7, [blobs objectForKey:@7], NO},
        };
        if (base) {
            NSString *plist = info_plist_path(base);
            special[0].data = plist ? map_file(plist) : nil;
            special[2].data = map_file([base stringByAppendingPathComponent:@"_CodeSignature/CodeResources"]);
        }
        for (unsigned i = 0; i < sizeof special / sizeof *special; i++) {
            int slot = special[i].slot;
            if (special[i].file && !base)
                continue; /* a plain file's Info.plist is inside it, under the signed pages */
            BOOL sealed = (uint32_t)slot <= cd.nSpecial && !is_zero(slot_hash(&cd, -slot), cd.hashSize);
            if (!sealed) {
                if (special[i].data && !special[i].file)
                    return fail([NSString stringWithFormat:@"%@ has a blob (slot %d) its signature doesn't seal", name,
                                                           -slot],
                                errSecCSSignatureInvalid);
                if (slot == 3 && base && !(flags & kSecCSDoNotValidateResources))
                    return fail([NSString stringWithFormat:@"%@'s resources aren't sealed", name],
                                errSecCSResourcesNotSealed);
                continue;
            }
            if (!special[i].data) {
                if (slot == 3 && (flags & kSecCSDoNotValidateResources))
                    continue;
                return fail([NSString stringWithFormat:@"%@ is missing what its signature seals (slot %d)", name,
                                                       -slot],
                            slot == 3 ? errSecCSResourcesNotFound : errSecCSSignatureFailed);
            }
            digest(cd.hashType, [special[i].data bytes], [special[i].data length], md);
            if (memcmp(md, slot_hash(&cd, -slot), cd.hashSize))
                return fail([NSString stringWithFormat:@"%@: what slot %d seals was changed", name, -slot],
                            slot == 1 ? errSecCSInfoPlistFailed : errSecCSSignatureFailed);
        }
    }
    return errSecSuccess;
}

/* the sealed resources, against _CodeSignature/CodeResources */
static OSStatus check_resources(SSignature *sig, SecCSFlags flags, int depth);

static BOOL skippable(NSString *rel)
{
    /* what a Mac keeps beside a file rather than in it (a resource fork or
     * extended attributes), as copied to a disk that can't hold them */
    NSString *leaf = [rel lastPathComponent];
    return [leaf hasPrefix:@"._"] || [leaf rangeOfString:@":com.apple."].location != NSNotFound;
}

static NSDictionary *rule_for(NSDictionary *rules, NSString *rel)
{
    NSDictionary *best = nil;
    double weight = -1;
    for (NSString *pattern in rules) {
        id v = [rules objectForKey:pattern];
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:NULL];
        if (!re || ![re firstMatchInString:rel options:0 range:NSMakeRange(0, [rel length])])
            continue;
        NSDictionary *d = [v isKindOfClass:[NSDictionary class]] ? v : @{};
        double w = [d objectForKey:@"weight"] ? [[d objectForKey:@"weight"] doubleValue] : 1;
        if (w > weight) {
            weight = w;
            best = d;
        }
    }
    return best;
}

static OSStatus check_resources(SSignature *sig, SecCSFlags flags, int depth)
{
    NSString *base = sig->base;
    if (!base || (flags & kSecCSDoNotValidateResources))
        return errSecSuccess;
    NSData *data = map_file([base stringByAppendingPathComponent:@"_CodeSignature/CodeResources"]);
    NSDictionary *seal = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL]
                              : nil;
    if (![seal isKindOfClass:[NSDictionary class]])
        return fail(@"the sealed resources can't be read", errSecCSResourcesInvalid);
    NSDictionary *files = [seal objectForKey:@"files2"];
    NSDictionary *rules = [seal objectForKey:@"rules2"];
    BOOL v2 = [files isKindOfClass:[NSDictionary class]];
    if (!v2) {
        files = [seal objectForKey:@"files"];
        rules = [seal objectForKey:@"rules"];
    }
    if (![files isKindOfClass:[NSDictionary class]])
        return fail(@"the sealed resources list no files", errSecCSResourcesInvalid);
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *nestedDirs = [NSMutableArray array];
    for (NSString *rel in files) {
        id entry = [files objectForKey:rel];
        NSDictionary *d = [entry isKindOfClass:[NSDictionary class]] ? entry : nil;
        NSString *full = [base stringByAppendingPathComponent:rel];
        struct stat st;
        if (lstat([full fileSystemRepresentation], &st) != 0) {
            if (SIsTrue([d objectForKey:@"optional"]))
                continue;
            return fail([NSString stringWithFormat:@"a sealed resource is missing: %@", rel], errSecCSBadResource);
        }
        NSString *link = [d objectForKey:@"symlink"];
        if (S_ISLNK(st.st_mode) || link) {
            NSString *target = S_ISLNK(st.st_mode) ? [fm destinationOfSymbolicLinkAtPath:full error:NULL] : nil;
            if (!link || ![target isEqual:link])
                return fail([NSString stringWithFormat:@"a sealed link was changed: %@", rel], errSecCSBadResource);
            continue;
        }
        NSData *nestedHash = [d objectForKey:@"cdhash"];
        if (nestedHash) {
            OSStatus st2 = errSecSuccess;
            SSignature *inner = SReadSignature(full, &st2);
            if (!inner || ![inner->allCdhashes containsObject:nestedHash])
                return fail([NSString stringWithFormat:@"nested code was changed: %@", rel], errSecCSBadResource);
            if ((flags & kSecCSCheckNestedCode) && depth < 8) {
                OSStatus r = SValidateSignature(inner, flags, depth + 1);
                if (r != errSecSuccess)
                    return r;
            }
            BOOL isDir = NO;
            if ([fm fileExistsAtPath:full isDirectory:&isDir] && isDir)
                [nestedDirs addObject:[rel stringByAppendingString:@"/"]];
            continue;
        }
        NSData *want = [d objectForKey:@"hash2"];
        int type = 2;
        if (![want isKindOfClass:[NSData class]]) {
            want = d ? [d objectForKey:@"hash"] : entry;
            type = 1;
        }
        if (![want isKindOfClass:[NSData class]] || [want length] < 20)
            return fail([NSString stringWithFormat:@"a sealed resource has no hash: %@", rel], errSecCSResourcesInvalid);
        NSData *got = S_ISREG(st.st_mode) ? map_file(full) : nil;
        if (!got && st.st_size == 0)
            got = [NSData data];
        unsigned char md[64];
        if (!got || digest(type, [got bytes], [got length], md) < [want length] ||
            memcmp(md, [want bytes], [want length]))
            return fail([NSString stringWithFormat:@"a sealed resource was changed: %@", rel], errSecCSBadResource);
    }
    /* anything added that the rules would have sealed */
    NSString *exeRel = [sig->executable hasPrefix:[base stringByAppendingString:@"/"]]
                           ? [sig->executable substringFromIndex:[base length] + 1]
                           : nil;
    NSDirectoryEnumerator *walk = [fm enumeratorAtPath:base];
    for (NSString *rel in walk) {
        NSString *type = [[walk fileAttributes] fileType];
        if ([rel isEqual:@"_CodeSignature"]) {
            [walk skipDescendants];
            continue;
        }
        BOOL inside = NO;
        for (NSString *n in nestedDirs)
            if ([rel hasPrefix:n] || [[rel stringByAppendingString:@"/"] isEqual:n])
                inside = YES;
        if (inside) {
            [walk skipDescendants];
            continue;
        }
        /* "CodeResources" at the top: the link older bundles keep to their seal, never sealed itself */
        if ([type isEqual:NSFileTypeDirectory] || [files objectForKey:rel] || [rel isEqual:exeRel] || skippable(rel) ||
            [rel isEqual:@"CodeResources"])
            continue;
        NSDictionary *rule = [rules isKindOfClass:[NSDictionary class]] ? rule_for(rules, rel) : nil;
        if (!rule || SIsTrue([rule objectForKey:@"omit"]) || SIsTrue([rule objectForKey:@"optional"]))
            continue;
        return fail([NSString stringWithFormat:@"a file was added to the sealed resources: %@", rel],
                    errSecCSBadResource);
    }
    return errSecSuccess;
}

OSStatus SValidateSignature(SSignature *sig, SecCSFlags flags, int depth)
{
    NSData *file = map_file(sig->executable);
    Slice slices[16];
    int n = file ? slices_of(file, slices, 16) : 0;
    if (!n)
        return errSecCSUnsigned;
    NSString *name = [sig->executable lastPathComponent];
    if (flags & kSecCSCheckAllArchitectures) {
        for (int i = 0; i < n; i++) {
            OSStatus s = check_slice(file, slices[i], sig->base, flags, name);
            if (s != errSecSuccess)
                return s;
        }
    } else {
        OSStatus s = check_slice(file, slices[preferred(slices, n)], sig->base, flags, name);
        if (s != errSecSuccess)
            return s;
    }
    if (!sig->adhoc && !sig->cmsVerified)
        return fail([NSString stringWithFormat:@"%@'s CMS signature doesn't match its code directory", name],
                    errSecCSSignatureFailed);
    return check_resources(sig, flags, depth);
}

/* ---- requirements: their binary form --------------------------------------------------------
 * A requirement blob: magic 0xfade0c00, length, kind 1, then an expression
 * of 32-bit big-endian opcodes and their operands; data is a length and
 * the bytes, padded to four. */

enum {
    opFalse, opTrue, opIdent, opAppleAnchor, opAnchorHash, opInfoKeyValue, opAnd, opOr, opCDHash, opNot,
    opInfoKeyField, opCertField, opTrustedCert, opTrustedCerts, opCertGeneric, opAppleGenericAnchor,
    opEntitlementField, opCertPolicy, opNamedAnchor, opNamedCode, opPlatform, opNotarized, opCertFieldDate,
    opLegacyDevID,
};
enum {
    matchExists, matchEqual, matchContains, matchBeginsWith, matchEndsWith, matchLess, matchGreater,
    matchLessEqual, matchGreaterEqual, matchOn, matchBefore, matchAfter, matchOnOrBefore, matchOnOrAfter,
    matchAbsent,
};

typedef struct {
    const uint8_t *p;
    size_t at, end;
    BOOL bad;
} Reader;

static uint32_t r32(Reader *r)
{
    if (r->at + 4 > r->end) {
        r->bad = YES;
        return 0;
    }
    uint32_t v = be32(r->p + r->at);
    r->at += 4;
    return v;
}

static NSData *rdata(Reader *r)
{
    uint32_t n = r32(r);
    if (r->bad || n > r->end - r->at) {
        r->bad = YES;
        return nil;
    }
    NSData *d = [NSData dataWithBytes:r->p + r->at length:n];
    r->at += (n + 3) & ~3u;
    if (r->at > r->end)
        r->at = r->end;
    return d;
}

static NSString *dstr(NSData *d) { return [[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] autorelease]; }

/* OID content bytes to dotted text, and back */
static NSString *oid_text(NSData *d)
{
    const uint8_t *b = [d bytes];
    NSUInteger n = [d length];
    if (!n)
        return nil;
    NSMutableString *s = [NSMutableString stringWithFormat:@"%u.%u", b[0] / 40 > 2 ? 2 : b[0] / 40,
                                                           b[0] / 40 > 2 ? b[0] - 80 : b[0] % 40];
    uint64_t v = 0;
    for (NSUInteger i = 1; i < n; i++) {
        v = v << 7 | (b[i] & 0x7f);
        if (!(b[i] & 0x80)) {
            [s appendFormat:@".%llu", (unsigned long long)v];
            v = 0;
        }
    }
    return s;
}

static NSData *oid_bytes(NSString *text)
{
    NSArray *parts = [text componentsSeparatedByString:@"."];
    if ([parts count] < 2)
        return nil;
    NSMutableData *d = [NSMutableData data];
    for (NSUInteger i = 0; i < [parts count]; i++) {
        NSString *p = [parts objectAtIndex:i];
        if (![p length] || [p rangeOfCharacterFromSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]].location !=
                               NSNotFound)
            return nil;
        unsigned long long v = strtoull([p UTF8String], NULL, 10);
        if (i == 0) {
            unsigned long long second = strtoull([[parts objectAtIndex:1] UTF8String], NULL, 10);
            v = v * 40 + second;
            i++;
        }
        uint8_t tmp[10];
        int k = 0;
        do {
            tmp[k++] = v & 0x7f;
            v >>= 7;
        } while (v);
        while (k--) {
            uint8_t c = tmp[k] | (k ? 0x80 : 0);
            [d appendBytes:&c length:1];
        }
    }
    return d;
}

static NSString *hex(NSData *d)
{
    NSMutableString *s = [NSMutableString string];
    const uint8_t *b = [d bytes];
    for (NSUInteger i = 0; i < [d length]; i++)
        [s appendFormat:@"%02x", b[i]];
    return s;
}

/* ---- decompiling: a blob to text, in the requirement language ------------------------ */

static NSString *quoted(NSString *s)
{
    NSMutableString *q = [NSMutableString stringWithString:@"\""];
    for (NSUInteger i = 0; i < [s length]; i++) {
        unichar c = [s characterAtIndex:i];
        if (c == '"' || c == '\\')
            [q appendString:@"\\"];
        [q appendFormat:@"%C", c];
    }
    [q appendString:@"\""];
    return q;
}

static NSString *slot_text(int32_t slot)
{
    return slot == 0 ? @"leaf" : slot == -1 ? @"root" : [NSString stringWithFormat:@"%d", slot];
}

static NSString *match_text(Reader *r)
{
    uint32_t op = r32(r);
    if (op == matchExists)
        return @" /* exists */";
    if (op == matchAbsent)
        return @" absent";
    NSData *v = rdata(r);
    if (r->bad)
        return nil;
    NSString *s = quoted(dstr(v) ?: @"");
    switch (op) {
    case matchEqual: return [@" = " stringByAppendingString:s];
    case matchContains: return [NSString stringWithFormat:@" = *%@*", s];
    case matchBeginsWith: return [NSString stringWithFormat:@" = %@*", s];
    case matchEndsWith: return [NSString stringWithFormat:@" = *%@", s];
    case matchLess: return [@" < " stringByAppendingString:s];
    case matchGreater: return [@" > " stringByAppendingString:s];
    case matchLessEqual: return [@" <= " stringByAppendingString:s];
    case matchGreaterEqual: return [@" >= " stringByAppendingString:s];
    }
    r->bad = YES;
    return nil;
}

/* level: 0 a whole expression, 1 inside "and", 2 inside "!" */
static NSString *decompile(Reader *r, int level, int depth)
{
    if (depth > 64 || r->bad) {
        r->bad = YES;
        return nil;
    }
    uint32_t op = r32(r) & 0x00ffffff;
    NSString *s = nil;
    switch (op) {
    case opFalse: s = @"never"; break;
    case opTrue: s = @"always"; break;
    case opIdent: s = [@"identifier " stringByAppendingString:quoted(dstr(rdata(r)) ?: @"")]; break;
    case opAppleAnchor: s = @"anchor apple"; break;
    case opAppleGenericAnchor: s = @"anchor apple generic"; break;
    case opTrustedCerts: s = @"anchor trusted"; break;
    case opNotarized: s = @"notarized"; break;
    case opLegacyDevID: s = @"legacy"; break;
    case opAnchorHash: {
        int32_t slot = (int32_t)r32(r);
        NSData *h = rdata(r);
        s = [NSString stringWithFormat:@"certificate %@ = H\"%@\"", slot_text(slot), hex(h)];
        break;
    }
    case opTrustedCert: s = [NSString stringWithFormat:@"certificate %@ trusted", slot_text((int32_t)r32(r))]; break;
    case opCDHash: s = [NSString stringWithFormat:@"cdhash H\"%@\"", hex(rdata(r))]; break;
    case opPlatform: s = [NSString stringWithFormat:@"platform = %u", r32(r)]; break;
    case opNamedAnchor: s = [@"anchor apple " stringByAppendingString:dstr(rdata(r)) ?: @""]; break;
    case opNamedCode: s = [@"(" stringByAppendingFormat:@"%@)", dstr(rdata(r)) ?: @""]; break;
    case opInfoKeyValue: {
        NSString *k = dstr(rdata(r)), *v = dstr(rdata(r));
        s = [NSString stringWithFormat:@"info[%@] = %@", k, quoted(v ?: @"")];
        break;
    }
    case opInfoKeyField:
    case opEntitlementField: {
        NSString *k = dstr(rdata(r));
        NSString *m = match_text(r);
        s = [NSString stringWithFormat:@"%@[%@]%@", op == opInfoKeyField ? @"info" : @"entitlement", quoted(k ?: @""),
                                       m];
        break;
    }
    case opCertField:
    case opCertGeneric:
    case opCertPolicy:
    case opCertFieldDate: {
        int32_t slot = (int32_t)r32(r);
        NSData *f = rdata(r);
        NSString *field = op == opCertField ? dstr(f)
                                            : [NSString stringWithFormat:@"%@.%@",
                                                                         op == opCertGeneric  ? @"field"
                                                                         : op == opCertPolicy ? @"policy"
                                                                                              : @"timestamp",
                                                                         oid_text(f)];
        NSString *m = match_text(r);
        s = [NSString stringWithFormat:@"certificate %@[%@]%@", slot_text(slot), field, m];
        break;
    }
    case opNot: {
        NSString *a = decompile(r, 2, depth + 1);
        s = a ? [@"! " stringByAppendingString:a] : nil;
        break;
    }
    case opAnd: {
        NSString *a = decompile(r, 1, depth + 1), *b = decompile(r, 1, depth + 1);
        s = a && b ? [NSString stringWithFormat:@"%@ and %@", a, b] : nil;
        if (s && level == 2)
            s = [NSString stringWithFormat:@"(%@)", s];
        break;
    }
    case opOr: {
        NSString *a = decompile(r, 0, depth + 1), *b = decompile(r, 0, depth + 1);
        s = a && b ? [NSString stringWithFormat:@"%@ or %@", a, b] : nil;
        if (s && level)
            s = [NSString stringWithFormat:@"(%@)", s];
        break;
    }
    default: r->bad = YES; return nil;
    }
    if (r->bad || !s) {
        r->bad = YES;
        return nil;
    }
    return s;
}

NSString *SRequirementDecompile(NSData *blob)
{
    const uint8_t *b = [blob bytes];
    if ([blob length] < 12 || be32(b) != 0xfade0c00 || be32(b + 4) > [blob length] || be32(b + 8) != 1)
        return nil;
    Reader r = {b, 12, be32(b + 4), NO};
    NSString *s = decompile(&r, 0, 0);
    return r.bad || r.at != r.end ? nil : s;
}

/* A requirement set (0xfade0c01) as text: "designated => ..." and so on. */
NSString *SRequirementSetText(NSData *set)
{
    const uint8_t *b = [set bytes];
    NSUInteger len = [set length];
    if (len < 12 || be32(b) != 0xfade0c01)
        return nil;
    uint32_t count = be32(b + 8);
    if (count > 16 || 12 + (NSUInteger)count * 8 > len)
        return nil;
    static NSString *names[] = {nil, @"host", @"guest", @"designated", @"library", @"plugin"};
    NSMutableArray *lines = [NSMutableArray array];
    for (uint32_t i = 0; i < count; i++) {
        uint32_t type = be32(b + 12 + i * 8), off = be32(b + 16 + i * 8);
        if (off + 8 > len || be32(b + off + 4) > len - off)
            return nil;
        NSString *text = SRequirementDecompile([NSData dataWithBytes:b + off length:be32(b + off + 4)]);
        if (!text)
            return nil;
        NSString *name = type < 6 && names[type] ? names[type] : [NSString stringWithFormat:@"%u", type];
        [lines addObject:[NSString stringWithFormat:@"%@ => %@", name, text]];
    }
    return [lines componentsJoinedByString:@"\n"];
}

NSData *SRequirementFromSet(NSData *set, uint32_t which)
{
    const uint8_t *b = [set bytes];
    NSUInteger len = [set length];
    if (len < 12 || be32(b) != 0xfade0c01)
        return nil;
    uint32_t count = be32(b + 8);
    for (uint32_t i = 0; i < count && 12 + (NSUInteger)(i + 1) * 8 <= len; i++) {
        uint32_t type = be32(b + 12 + i * 8), off = be32(b + 16 + i * 8);
        if (type == which && off + 8 <= len && be32(b + off + 4) <= len - off)
            return [NSData dataWithBytes:b + off length:be32(b + off + 4)];
    }
    return nil;
}

/* ---- compiling: the requirement language to a blob ---------------------------------------- */

typedef struct {
    NSString *s;
    NSUInteger at;
    NSMutableData *out;
    BOOL bad;
} Parser;

static void put32(Parser *p, uint32_t v)
{
    uint8_t b[4] = {v >> 24, v >> 16, v >> 8, v};
    [p->out appendBytes:b length:4];
}

static void putdata(Parser *p, NSData *d)
{
    put32(p, (uint32_t)[d length]);
    [p->out appendData:d];
    static const uint8_t zero[4];
    if ([d length] % 4)
        [p->out appendBytes:zero length:4 - [d length] % 4];
}

static void skip_space(Parser *p)
{
    NSString *s = p->s;
    while (p->at < [s length]) {
        unichar c = [s characterAtIndex:p->at];
        if (c == ' ' || c == '\t' || c == '\n' || c == '\r') {
            p->at++;
        } else if (c == '/' && p->at + 1 < [s length] && [s characterAtIndex:p->at + 1] == '*') {
            NSRange end = [s rangeOfString:@"*/" options:0 range:NSMakeRange(p->at + 2, [s length] - p->at - 2)];
            if (end.location == NSNotFound) {
                p->bad = YES;
                p->at = [s length];
            } else {
                p->at = NSMaxRange(end);
            }
        } else if (c == '/' && p->at + 1 < [s length] && [s characterAtIndex:p->at + 1] == '/') {
            while (p->at < [s length] && [s characterAtIndex:p->at] != '\n')
                p->at++;
        } else {
            break;
        }
    }
}

static BOOL word_char(unichar c)
{
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '.' || c == '_' ||
           c == '-' || c == '/' || c == ':' || c == '+' || c == '$' || c == '@';
}

/* the next token, without taking it: a word, a quoted string (with its quotes), H"..", or punctuation */
static NSString *peek(Parser *p, NSUInteger *next)
{
    skip_space(p);
    NSString *s = p->s;
    NSUInteger i = p->at, n = [s length];
    if (i >= n) {
        *next = i;
        return nil;
    }
    unichar c = [s characterAtIndex:i];
    if (c == '"' || ((c == 'H' || c == 'h') && i + 1 < n && [s characterAtIndex:i + 1] == '"')) {
        NSUInteger j = c == '"' ? i + 1 : i + 2;
        while (j < n && [s characterAtIndex:j] != '"')
            j += [s characterAtIndex:j] == '\\' ? 2 : 1;
        if (j >= n) {
            p->bad = YES;
            *next = n;
            return nil;
        }
        *next = j + 1;
        return [s substringWithRange:NSMakeRange(i, j + 1 - i)];
    }
    if (word_char(c)) {
        NSUInteger j = i;
        while (j < n && word_char([s characterAtIndex:j]))
            j++;
        *next = j;
        return [s substringWithRange:NSMakeRange(i, j - i)];
    }
    if ((c == '<' || c == '>' || c == '=') && i + 1 < n && [s characterAtIndex:i + 1] == '=') {
        *next = i + 2;
        return [s substringWithRange:NSMakeRange(i, 2)];
    }
    if ((c == '&' || c == '|') && i + 1 < n && [s characterAtIndex:i + 1] == c) {
        *next = i + 2;
        return c == '&' ? @"and" : @"or";
    }
    *next = i + 1;
    return [s substringWithRange:NSMakeRange(i, 1)];
}

static NSString *take(Parser *p)
{
    NSUInteger next;
    NSString *t = peek(p, &next);
    p->at = next;
    return t;
}

static BOOL accept(Parser *p, NSString *word)
{
    NSUInteger next;
    NSString *t = peek(p, &next);
    if (t && [t isEqual:word]) {
        p->at = next;
        return YES;
    }
    return NO;
}

static NSString *unquote(NSString *t)
{
    if (![t hasPrefix:@"\""])
        return t;
    NSMutableString *s = [NSMutableString string];
    for (NSUInteger i = 1; i + 1 < [t length]; i++) {
        unichar c = [t characterAtIndex:i];
        if (c == '\\' && i + 2 < [t length])
            c = [t characterAtIndex:++i];
        [s appendFormat:@"%C", c];
    }
    return s;
}

/* a string value: quoted, or a plain word */
static NSString *value(Parser *p)
{
    NSString *t = take(p);
    if (!t || (![t hasPrefix:@"\""] && !word_char([t characterAtIndex:0])) || [t hasPrefix:@"H\""]) {
        p->bad = YES;
        return nil;
    }
    return unquote(t);
}

static NSData *hexvalue(Parser *p)
{
    NSString *t = take(p);
    if (![t hasPrefix:@"H\""] && ![t hasPrefix:@"h\""]) {
        p->bad = YES;
        return nil;
    }
    NSString *h = [t substringWithRange:NSMakeRange(2, [t length] - 3)];
    if ([h length] % 2) {
        p->bad = YES;
        return nil;
    }
    NSMutableData *d = [NSMutableData data];
    for (NSUInteger i = 0; i < [h length]; i += 2) {
        unsigned v;
        if (sscanf([[h substringWithRange:NSMakeRange(i, 2)] UTF8String], "%2x", &v) != 1) {
            p->bad = YES;
            return nil;
        }
        uint8_t c = (uint8_t)v;
        [d appendBytes:&c length:1];
    }
    return d;
}

static void match(Parser *p)
{
    NSUInteger next;
    NSString *t = peek(p, &next);
    if (!t || [t isEqual:@"exists"]) {
        if (t)
            p->at = next;
        put32(p, matchExists);
        return;
    }
    if ([t isEqual:@"absent"]) {
        p->at = next;
        put32(p, matchAbsent);
        return;
    }
    struct {
        NSString *op;
        uint32_t m;
    } ops[] = {{@"<=", matchLessEqual}, {@">=", matchGreaterEqual}, {@"<", matchLess}, {@">", matchGreater}};
    for (unsigned i = 0; i < 4; i++)
        if ([t isEqual:ops[i].op]) {
            p->at = next;
            put32(p, ops[i].m);
            putdata(p, [value(p) dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data]);
            return;
        }
    if ([t isEqual:@"="] || [t isEqual:@"=="]) {
        p->at = next;
        BOOL lead = accept(p, @"*");
        NSString *v = value(p);
        BOOL trail = accept(p, @"*");
        put32(p, lead && trail ? matchContains : lead ? matchEndsWith : trail ? matchBeginsWith : matchEqual);
        putdata(p, [v dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data]);
        return;
    }
    put32(p, matchExists); /* no operator: the field exists */
}

static int32_t slot(Parser *p)
{
    NSString *t = take(p);
    if ([t isEqual:@"leaf"])
        return 0;
    if ([t isEqual:@"root"] || [t isEqual:@"anchor"])
        return -1;
    if (t && [t length] && ([t characterAtIndex:0] == '-' || isdigit([t characterAtIndex:0])))
        return (int32_t)[t intValue];
    p->bad = YES;
    return 0;
}

static void cert_tail(Parser *p, int32_t s)
{
    if (accept(p, @"trusted")) {
        put32(p, s == -1 ? opTrustedCerts : opTrustedCert);
        if (s != -1)
            put32(p, (uint32_t)s);
        return;
    }
    if (accept(p, @"=")) {
        put32(p, opAnchorHash);
        put32(p, (uint32_t)s);
        putdata(p, hexvalue(p) ?: [NSData data]);
        return;
    }
    if (!accept(p, @"[")) {
        p->bad = YES;
        return;
    }
    NSString *field = unquote(take(p) ?: @"");
    if (!accept(p, @"]")) {
        p->bad = YES;
        return;
    }
    NSRange dot = [field rangeOfString:@"."];
    NSString *kind = dot.location == NSNotFound ? field : [field substringToIndex:dot.location];
    NSString *rest = dot.location == NSNotFound ? @"" : [field substringFromIndex:dot.location + 1];
    if ([kind isEqual:@"field"] || [kind isEqual:@"policy"] || [kind isEqual:@"timestamp"]) {
        NSData *oid = oid_bytes(rest);
        if (!oid) {
            p->bad = YES;
            return;
        }
        put32(p, [kind isEqual:@"field"] ? opCertGeneric : [kind isEqual:@"policy"] ? opCertPolicy : opCertFieldDate);
        put32(p, (uint32_t)s);
        putdata(p, oid);
    } else if ([kind isEqual:@"subject"] || [kind isEqual:@"issuer"]) {
        put32(p, opCertField);
        put32(p, (uint32_t)s);
        putdata(p, [field dataUsingEncoding:NSUTF8StringEncoding]);
    } else {
        p->bad = YES;
        return;
    }
    match(p);
}

static void expr(Parser *p, int depth);

static void primary(Parser *p, int depth)
{
    NSString *t = take(p);
    if (!t || p->bad) {
        p->bad = YES;
        return;
    }
    if ([t isEqual:@"("]) {
        expr(p, depth + 1);
        if (!accept(p, @")"))
            p->bad = YES;
    } else if ([t isEqual:@"!"] || [t isEqual:@"not"]) {
        put32(p, opNot);
        primary(p, depth + 1);
    } else if ([t isEqual:@"always"] || [t isEqual:@"true"]) {
        put32(p, opTrue);
    } else if ([t isEqual:@"never"] || [t isEqual:@"false"]) {
        put32(p, opFalse);
    } else if ([t isEqual:@"identifier"]) {
        accept(p, @"=");
        put32(p, opIdent);
        putdata(p, [value(p) dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data]);
    } else if ([t isEqual:@"cdhash"]) {
        accept(p, @"=");
        put32(p, opCDHash);
        putdata(p, hexvalue(p) ?: [NSData data]);
    } else if ([t isEqual:@"platform"]) {
        accept(p, @"=");
        put32(p, opPlatform);
        put32(p, (uint32_t)[value(p) intValue]);
    } else if ([t isEqual:@"notarized"]) {
        put32(p, opNotarized);
    } else if ([t isEqual:@"legacy"]) {
        put32(p, opLegacyDevID);
    } else if ([t isEqual:@"anchor"]) {
        if (accept(p, @"apple")) {
            NSUInteger next;
            NSString *n = peek(p, &next);
            if ([n isEqual:@"generic"]) {
                p->at = next;
                put32(p, opAppleGenericAnchor);
            } else if (n && ([n hasPrefix:@"\""] ||
                             (word_char([n characterAtIndex:0]) && ![n isEqual:@"and"] && ![n isEqual:@"or"]))) {
                p->at = next;
                put32(p, opNamedAnchor);
                putdata(p, [unquote(n) dataUsingEncoding:NSUTF8StringEncoding]);
            } else {
                put32(p, opAppleAnchor);
            }
        } else {
            cert_tail(p, -1);
        }
    } else if ([t isEqual:@"certificate"] || [t isEqual:@"cert"]) {
        int32_t s = slot(p);
        cert_tail(p, s);
    } else if ([t isEqual:@"info"] || [t isEqual:@"entitlement"]) {
        if (!accept(p, @"[")) {
            p->bad = YES;
            return;
        }
        NSString *key = value(p);
        if (!accept(p, @"]")) {
            p->bad = YES;
            return;
        }
        put32(p, [t isEqual:@"info"] ? opInfoKeyField : opEntitlementField);
        putdata(p, [key dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data]);
        match(p);
    } else {
        p->bad = YES;
    }
}

/* "and" binds closer than "or"; each operator's operands follow it */
static void and_expr(Parser *p, int depth)
{
    NSMutableData *saved = p->out;
    NSMutableData *left = [NSMutableData data];
    p->out = left;
    primary(p, depth);
    while (!p->bad && accept(p, @"and")) {
        NSMutableData *right = [NSMutableData data];
        p->out = right;
        primary(p, depth);
        NSMutableData *both = [NSMutableData data];
        p->out = both;
        put32(p, opAnd);
        [both appendData:left];
        [both appendData:right];
        left = both;
    }
    p->out = saved;
    [p->out appendData:left];
}

static void expr(Parser *p, int depth)
{
    if (depth > 64) {
        p->bad = YES;
        return;
    }
    NSMutableData *saved = p->out;
    NSMutableData *left = [NSMutableData data];
    p->out = left;
    and_expr(p, depth);
    while (!p->bad && accept(p, @"or")) {
        NSMutableData *right = [NSMutableData data];
        p->out = right;
        and_expr(p, depth);
        NSMutableData *both = [NSMutableData data];
        p->out = both;
        put32(p, opOr);
        [both appendData:left];
        [both appendData:right];
        left = both;
    }
    p->out = saved;
    [p->out appendData:left];
}

NSData *SRequirementCompile(NSString *text)
{
    if (![text isKindOfClass:[NSString class]])
        return nil;
    Parser p = {text, 0, [NSMutableData data], NO};
    NSUInteger next;
    NSString *t = peek(&p, &next);
    if ([t isEqual:@"designated"]) { /* "designated => ..." as codesign writes it */
        p.at = next;
        if (!accept(&p, @"=") || !accept(&p, @">"))
            return nil;
    }
    expr(&p, 0);
    skip_space(&p);
    if (p.bad || p.at != [text length])
        return nil;
    NSMutableData *blob = [NSMutableData data];
    uint8_t head[12] = {0xfa, 0xde, 0x0c, 0x00};
    uint32_t len = (uint32_t)(12 + [p.out length]);
    head[4] = len >> 24, head[5] = len >> 16, head[6] = len >> 8, head[7] = len;
    head[11] = 1;
    [blob appendBytes:head length:12];
    [blob appendData:p.out];
    return blob;
}

/* ---- evaluating a requirement against a signature ---------------------------------------- */

static BOOL match_value(uint32_t op, NSString *have, NSString *want)
{
    switch (op) {
    case matchExists: return have != nil;
    case matchAbsent: return have == nil;
    case matchEqual: return have && [have isEqual:want];
    case matchContains: return have && [have rangeOfString:want].location != NSNotFound;
    case matchBeginsWith: return have && [have hasPrefix:want];
    case matchEndsWith: return have && [have hasSuffix:want];
    case matchLess: return have && [have compare:want options:NSNumericSearch] == NSOrderedAscending;
    case matchGreater: return have && [have compare:want options:NSNumericSearch] == NSOrderedDescending;
    case matchLessEqual: return have && [have compare:want options:NSNumericSearch] != NSOrderedDescending;
    case matchGreaterEqual: return have && [have compare:want options:NSNumericSearch] != NSOrderedAscending;
    }
    return NO;
}

/* reads a match's operator and value; returns NO when it isn't understood */
static BOOL read_match(Reader *r, uint32_t *op, NSString **want)
{
    *op = r32(r);
    *want = nil;
    if (*op == matchExists || *op == matchAbsent)
        return !r->bad;
    if (*op > matchGreaterEqual) { /* the date matches */
        rdata(r);
        return NO;
    }
    *want = dstr(rdata(r));
    return !r->bad && *want;
}

static NSData *cert_at(SSignature *sig, int32_t slot)
{
    NSInteger n = (NSInteger)[sig->certificates count], i = slot >= 0 ? slot : n + slot;
    return i >= 0 && i < n ? [sig->certificates objectAtIndex:(NSUInteger)i] : nil;
}

static NSString *string_value(id v)
{
    if ([v isKindOfClass:[NSString class]])
        return v;
    if ([v isKindOfClass:[NSNumber class]])
        return [v description];
    return v ? @"" : nil;
}

/* the values of a certificate's subject or issuer field ("subject.OU") */
static NSArray *name_values(NSData *der, NSString *field)
{
    NSRange dot = [field rangeOfString:@"."];
    if (dot.location == NSNotFound || !crypto())
        return nil;
    NSString *which = [field substringToIndex:dot.location], *attr = [field substringFromIndex:dot.location + 1];
    NSDictionary *names = @{@"E" : @"emailAddress", @"STREET" : @"street", @"SN" : @"serialNumber"};
    attr = [names objectForKey:attr] ?: attr;
    X509 *x = x509_of(der);
    if (!x)
        return nil;
    NSMutableArray *values = [NSMutableArray array];
    ASN1_OBJECT *obj = X.OBJ_txt2obj([attr UTF8String], 0);
    X509_NAME *name = [which isEqual:@"issuer"] ? X.X509_get_issuer_name(x) : X.X509_get_subject_name(x);
    for (int i = -1; obj && name && (i = X.X509_NAME_get_index_by_OBJ(name, obj, i)) >= 0;) {
        unsigned char *utf8 = NULL;
        int n = X.ASN1_STRING_to_UTF8(&utf8, X.X509_NAME_ENTRY_get_data(X.X509_NAME_get_entry(name, i)));
        if (n >= 0 && utf8)
            [values addObject:[[[NSString alloc] initWithBytes:utf8 length:(NSUInteger)n encoding:NSUTF8StringEncoding]
                                  autorelease] ?: @""];
        if (utf8)
            X.CRYPTO_free(utf8, "", 0);
    }
    if (obj)
        X.ASN1_OBJECT_free(obj);
    X.X509_free(x);
    X.ERR_clear_error();
    return values;
}

/* whether a certificate has an extension (field) or names a policy */
static BOOL has_oid(NSData *der, NSData *oid, BOOL policy)
{
    if (!der || !crypto())
        return NO;
    X509 *x = x509_of(der);
    if (!x)
        return NO;
    BOOL found = NO;
    ASN1_OBJECT *obj = X.OBJ_txt2obj([(policy ? @"2.5.29.32" : oid_text(oid)) UTF8String], 1);
    int i = obj ? X.X509_get_ext_by_OBJ(x, obj, -1) : -1;
    if (i >= 0 && !policy) {
        found = YES;
    } else if (i >= 0) { /* look for the policy's OID in the extension's value */
        ASN1_STRING *v = X.X509_EXTENSION_get_data(X.X509_get_ext(x, i));
        const uint8_t *b = v ? X.ASN1_STRING_get0_data(v) : NULL;
        int n = v ? X.ASN1_STRING_length(v) : 0;
        NSUInteger ol = [oid length];
        for (int k = 0; b && k + 2 + (int)ol <= n && !found; k++)
            found = b[k] == 0x06 && b[k + 1] == ol && !memcmp(b + k + 2, [oid bytes], ol);
    }
    if (obj)
        X.ASN1_OBJECT_free(obj);
    X.X509_free(x);
    X.ERR_clear_error();
    return found;
}

/* Apple's own code: Apple's chain, and a leaf certificate Apple issued to itself */
static BOOL apple_own(SSignature *sig)
{
    NSData *leaf = cert_at(sig, 0);
    return sig->appleAnchored && leaf && [name_values(leaf, @"subject.O") containsObject:@"Apple Inc."] &&
           ![name_values(leaf, @"subject.OU") count];
}

/* 1 true, 0 false, -1 not understood */
static int eval(Reader *r, SSignature *sig, int depth)
{
    if (depth > 64 || r->bad)
        return -1;
    uint32_t op = r32(r) & 0x00ffffff;
    switch (op) {
    case opFalse: return 0;
    case opTrue: return 1;
    case opIdent: {
        NSString *id = dstr(rdata(r));
        return r->bad ? -1 : [id isEqual:sig->identifier];
    }
    case opAppleAnchor: return apple_own(sig);
    case opAppleGenericAnchor:
    case opTrustedCerts: return sig->appleAnchored;
    case opTrustedCert: {
        r32(r);
        return r->bad ? -1 : sig->appleAnchored;
    }
    case opAnchorHash: {
        int32_t slot = (int32_t)r32(r);
        NSData *want = rdata(r), *cert = cert_at(sig, slot);
        if (r->bad)
            return -1;
        if (!cert)
            return 0;
        unsigned char md[20];
        CC_SHA1([cert bytes], (CC_LONG)[cert length], md);
        return [want length] == 20 && !memcmp(md, [want bytes], 20);
    }
    case opCDHash: {
        NSData *want = rdata(r);
        return r->bad ? -1 : [sig->cdhashes containsObject:want];
    }
    case opInfoKeyValue: {
        NSString *k = dstr(rdata(r)), *v = dstr(rdata(r));
        return r->bad ? -1 : k && [string_value([sig->infoPlist objectForKey:k]) isEqual:v];
    }
    case opInfoKeyField:
    case opEntitlementField: {
        NSString *k = dstr(rdata(r)), *want;
        uint32_t m;
        if (!read_match(r, &m, &want) || !k)
            return r->bad ? -1 : 0;
        id v = [(op == opInfoKeyField ? sig->infoPlist : sig->entitlementsDict) objectForKey:k];
        return match_value(m, string_value(v), want);
    }
    case opCertField: {
        int32_t slot = (int32_t)r32(r);
        NSString *field = dstr(rdata(r)), *want;
        uint32_t m;
        if (!read_match(r, &m, &want) || !field)
            return r->bad ? -1 : 0;
        NSData *cert = cert_at(sig, slot);
        NSArray *values = cert ? name_values(cert, field) : nil;
        if (m == matchAbsent)
            return ![values count];
        for (NSString *v in values)
            if (match_value(m, v, want))
                return 1;
        return 0;
    }
    case opCertGeneric:
    case opCertPolicy: {
        int32_t slot = (int32_t)r32(r);
        NSData *oid = rdata(r);
        NSString *want;
        uint32_t m;
        if (!read_match(r, &m, &want))
            return r->bad ? -1 : 0;
        BOOL has = has_oid(cert_at(sig, slot), oid, op == opCertPolicy);
        return m == matchExists ? has : m == matchAbsent ? !has : 0;
    }
    case opCertFieldDate: {
        r32(r);
        rdata(r);
        NSString *want;
        uint32_t m;
        read_match(r, &m, &want);
        return r->bad ? -1 : 0;
    }
    case opNamedAnchor:
    case opNamedCode:
        rdata(r);
        return r->bad ? -1 : 0;
    case opPlatform:
        r32(r);
        return r->bad ? -1 : 0; /* no Mac platform binaries here */
    case opNotarized:
    case opLegacyDevID: return 0;
    case opNot: {
        int a = eval(r, sig, depth + 1);
        return a < 0 ? -1 : !a;
    }
    case opAnd:
    case opOr: {
        int a = eval(r, sig, depth + 1), b = eval(r, sig, depth + 1);
        if (a < 0 || b < 0)
            return -1;
        return op == opAnd ? (a && b) : (a || b);
    }
    }
    return -1;
}

int SRequirementEvaluate(NSData *blob, SSignature *sig)
{
    const uint8_t *b = [blob bytes];
    if ([blob length] < 12 || be32(b) != 0xfade0c00 || be32(b + 4) > [blob length])
        return -1;
    Reader r = {b, 12, be32(b + 4), NO};
    int v = eval(&r, sig, 0);
    return r.bad ? -1 : v;
}

/* The designated requirement: the one the signature carries, or the one a
 * Mac makes when it carries none. */
NSData *SDesignatedRequirement(SSignature *sig, BOOL *implicit)
{
    NSData *dr = sig->requirements ? SRequirementFromSet(sig->requirements, 3) : nil;
    *implicit = dr == nil;
    if (dr)
        return dr;
    NSString *text;
    if (sig->adhoc || ![sig->certificates count]) {
        text = [NSString stringWithFormat:@"cdhash H\"%@\"", hex(sig->cdhash)];
    } else if (sig->appleAnchored && sig->teamIdentifier) {
        text = [NSString stringWithFormat:@"identifier %@ and anchor apple generic and certificate "
                                          @"1[field.1.2.840.113635.100.6.2.6] and certificate "
                                          @"leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = %@",
                                          quoted(sig->identifier), quoted(sig->teamIdentifier)];
    } else {
        unsigned char md[20];
        NSData *leaf = cert_at(sig, 0);
        CC_SHA1([leaf bytes], (CC_LONG)[leaf length], md);
        text = [NSString stringWithFormat:@"identifier %@ and certificate leaf = H\"%@\"", quoted(sig->identifier),
                                          hex([NSData dataWithBytes:md length:20])];
    }
    return SRequirementCompile(text);
}
