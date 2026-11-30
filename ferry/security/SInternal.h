/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's Security framework: shared internals. Our own code, written from
 * Apple's public API documentation of Security; built as a Mach-O library
 * with ferry-cc, without ARC. Every Security object is an Objective-C
 * object here, so CFRetain, CFRelease and CFEqual work on them as on any
 * CF object in Ferry.
 *
 * Certificates are checked by this system's OpenSSL (libcrypto), reached
 * through ferry_crypto_symbol() the first time one is needed, as
 * Foundation reaches libcurl; libcrypto's calls are declared here from its
 * published API documentation (the Mac build can't include Linux
 * headers). */
#ifndef FERRY_SECURITY_INTERNAL_H
#define FERRY_SECURITY_INTERNAL_H
#include <Foundation/Foundation.h>
#include <Security/Security.h>
#include <CommonCrypto/CommonCrypto.h>

#define S_EXPORT __attribute__((visibility("default")))

/* Says what Ferry decided, once per message, when FERRY_VERBOSE is set. */
void SVerboseOnce(NSString *message);
/* An error in NSOSStatusErrorDomain with our message for the status (retained, for out parameters). */
NSError *SCopyError(OSStatus status, NSString *detail);
BOOL SIsTrue(id value);   /* a CFBoolean or a number that is non-zero */

/* src/host.c and src/servercerts.c, in libSystem */
void *ferry_crypto_symbol(const char *name);
int ferry_server_certificates(const char *host, int port, int timeout_ms,
                              void (*each)(void *ctx, const unsigned char *der, size_t len), void *ctx);

/* ---- keychain items (SecItem.m) ------------------------------------------------------ */

/* A reference to a stored item (SecKeychainItemRef, and kSecReturnRef's answer). */
@interface SItem : NSObject {
@public
    NSString *uuid;
    NSString *itemClass;
}
@end

/* ---- certificates and trust (SecTrust.m) ------------------------------------------------ */

@interface SCertificate : NSObject {
@public
    NSData *der;
}
@end

@interface SPolicy : NSObject {
@public
    BOOL ssl, server;
    NSString *host;
}
@end

@interface STrust : NSObject {
@public
    NSArray *certificates;     /* SCertificate, the leaf first */
    NSArray *policies;
    NSArray *anchors;          /* nil: the system's */
    BOOL anchorsOnly;
    NSDate *verifyDate;
    NSString *fetchHost;       /* a server's, read when first needed */
    NSInteger fetchPort;
    BOOL fetched, evaluated, trusted;
    BOOL noNetworkFetch;       /* SecTrustSetNetworkFetchAllowed(NO): kept and answered back */
    SecTrustResultType result;
    NSArray *chain;
    NSError *error;
    void *evidence;            /* SecTrustGetResult's per-certificate statuses, kept until changed */
}
@end

/* What Foundation's NSURLProtectionSpace serverTrust answers (FURLServerTrust). */
@interface NSObject (FerryServerTrust)
- (NSString *)_ferryTrustHost;
- (NSInteger)_ferryTrustPort;
- (id)_ferrySecurityTrust;
- (void)_setFerrySecurityTrust:(id)trust;
@end

/* ---- code signing (SecCode.m) ------------------------------------------------------------ */

@interface SCode : NSObject {
@public
    NSString *path;     /* the bundle or the file */
    BOOL dynamic;       /* a SecCodeRef rather than a SecStaticCodeRef */
    BOOL isSelf;        /* the running program's own code */
}
@end

@interface SRequirement : NSObject {
@public
    NSString *text;     /* as written, or decompiled */
    NSData *blob;       /* compiled (0xfade0c00); nil when Ferry can't compile the text */
}
@end

/* ---- a code signature, read and checked (SecCodeSignature.m) ----------------------------- */

@interface SSignature : NSObject {
@public
    NSString *identifier, *teamIdentifier;
    NSData *cdhash;            /* of the strongest code directory */
    NSArray *cdhashes;         /* of each */
    NSArray *allCdhashes;      /* of each, in every architecture (a seal names the signing Mac's) */
    NSData *codeDirectory;     /* the strongest */
    int hashType;
    uint32_t flags;            /* the code directory's */
    NSData *requirements;      /* the requirement set blob, if any */
    NSData *entitlements;      /* the entitlements blob, if any */
    NSDictionary *entitlementsDict;
    NSData *cms;               /* nil for an ad-hoc signature */
    BOOL adhoc, cmsVerified, appleAnchored;
    NSArray *certificates;     /* DER, the leaf first, the root last */
    NSDictionary *infoPlist;
    NSString *executable, *base, *format;
}
@end

/* The signature of the code at a path (a bundle or a file): nil, with
 * errSecCSUnsigned when it has none (autoreleased). */
SSignature *SReadSignature(NSString *path, OSStatus *status);
/* Checks it: code pages, special slots, CMS, resources (and nested code). */
OSStatus SValidateSignature(SSignature *sig, SecCSFlags flags, int depth);
NSData *SRequirementCompile(NSString *text);           /* nil: not understood */
NSString *SRequirementDecompile(NSData *blob);         /* nil: not understood */
NSString *SRequirementSetText(NSData *set);
NSData *SRequirementFromSet(NSData *set, uint32_t type);
int SRequirementEvaluate(NSData *blob, SSignature *sig); /* 1, 0, -1 not understood */
NSData *SDesignatedRequirement(SSignature *sig, BOOL *implicit);

#endif
