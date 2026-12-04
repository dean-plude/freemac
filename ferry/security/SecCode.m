/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's Security framework: code signing. Our own code, written from
 * Apple's public API documentation of Security (SecCode.h,
 * SecStaticCode.h, SecRequirement.h, CSCommon.h and the "Code Signing
 * Services" reference).
 *
 * Since freemac 1.289 a signature is really read and checked
 * (SecCodeSignature.m): a program's identifier, team, certificates,
 * entitlements and requirements come from its signature; a validity
 * check goes over its code, its sealed resources and its CMS signature;
 * a requirement is compiled and evaluated, "anchor apple generic" holding
 * only for a chain that ends at Apple's root certificate authority. Code
 * with no signature reads as unsigned (errSecCSUnsigned).
 *
 * One case is answered without a check: a validity check of the running
 * program's own code (SecCodeCopySelf, its static code, or a static code
 * made for the main bundle's or the main executable's path), with or
 * without a requirement, answers errSecSuccess. Many apps check their own
 * signature when they start and stop if it fails; copying an app onto a
 * PC can leave files beside it that a Mac doesn't, and that check only
 * guards the bundle the user already chose to run, so it is allowed to go
 * on. Its signing information and designated requirement are still read
 * from its signature.
 * With FERRY_VERBOSE set, each of these answers is said once on stderr. */
#include "SInternal.h"

#include <stdlib.h>
#include <unistd.h>

#define K(name, value) S_EXPORT const CFStringRef name = (CFStringRef)@value;
K(kSecCodeInfoCertificates, "kSecCodeInfoCertificates")
K(kSecCodeInfoChangedFiles, "kSecCodeInfoChangedFiles")
K(kSecCodeInfoCMS, "kSecCodeInfoCMS")
K(kSecCodeInfoDesignatedRequirement, "kSecCodeInfoDesignatedRequirement")
K(kSecCodeInfoEntitlements, "kSecCodeInfoEntitlements")
K(kSecCodeInfoEntitlementsDict, "kSecCodeInfoEntitlementsDict")
K(kSecCodeInfoFlags, "kSecCodeInfoFlags")
K(kSecCodeInfoFormat, "kSecCodeInfoFormat")
K(kSecCodeInfoDigestAlgorithm, "kSecCodeInfoDigestAlgorithm")
K(kSecCodeInfoIdentifier, "kSecCodeInfoIdentifier")
K(kSecCodeInfoImplicitDesignatedRequirement, "kSecCodeInfoImplicitDesignatedRequirement")
K(kSecCodeInfoMainExecutable, "kSecCodeInfoMainExecutable")
K(kSecCodeInfoPList, "kSecCodeInfoPList")
K(kSecCodeInfoRequirements, "kSecCodeInfoRequirements")
K(kSecCodeInfoRequirementData, "kSecCodeInfoRequirementData")
K(kSecCodeInfoSource, "kSecCodeInfoSource")
K(kSecCodeInfoStatus, "kSecCodeInfoStatus")
K(kSecCodeInfoTeamIdentifier, "kSecCodeInfoTeamIdentifier")
K(kSecCodeInfoTime, "kSecCodeInfoTime")
K(kSecCodeInfoTimestamp, "kSecCodeInfoTimestamp")
K(kSecCodeInfoTrust, "kSecCodeInfoTrust")
K(kSecCodeInfoUnique, "kSecCodeInfoUnique")
K(kSecGuestAttributePid, "kSecGuestAttributePid")
K(kSecGuestAttributeAudit, "kSecGuestAttributeAudit")
#undef K

static NSString *canonical(NSString *path)
{
    char buf[1024]; /* PATH_MAX on a Mac */
    if (!path)
        return nil;
    const char *real = realpath([path fileSystemRepresentation], buf);
    return real ? [NSString stringWithUTF8String:real] : [path stringByStandardizingPath];
}

/* The running program's code: its app bundle, or its executable when it has none. */
static NSString *own_path(void)
{
    NSBundle *b = [NSBundle mainBundle];
    NSString *exe = canonical([b executablePath]), *bundle = canonical([b bundlePath]);
    if (bundle && exe && ![bundle isEqual:[exe stringByDeletingLastPathComponent]])
        return bundle;
    return exe;
}

static BOOL is_own(NSString *path)
{
    NSString *p = canonical(path);
    return p && ([p isEqual:own_path()] || [p isEqual:canonical([[NSBundle mainBundle] executablePath])]);
}

@implementation SCode
- (void)dealloc
{
    [path release];
    [super dealloc];
}
- (BOOL)isEqual:(id)other
{
    return [other isKindOfClass:[SCode class]] && ((SCode *)other)->dynamic == dynamic &&
           [((SCode *)other)->path isEqual:path];
}
- (NSUInteger)hash { return [path hash]; }
- (NSString *)description
{
    return [NSString stringWithFormat:@"<%@ %p %@>", dynamic ? @"SecCode" : @"SecStaticCode", self, path];
}
@end

@implementation SRequirement
- (void)dealloc
{
    [text release];
    [blob release];
    [super dealloc];
}
- (BOOL)isEqual:(id)other
{
    if (![other isKindOfClass:[SRequirement class]])
        return NO;
    SRequirement *o = other;
    return blob && o->blob ? [o->blob isEqual:blob] : [o->text isEqual:text];
}
- (NSUInteger)hash { return [text hash]; }
- (NSString *)description { return [NSString stringWithFormat:@"<SecRequirement %p %@>", self, text]; }
@end

static SCode *new_code(NSString *path, BOOL dynamic)
{
    SCode *c = [[SCode alloc] init];
    c->path = [path copy];
    c->dynamic = dynamic;
    c->isSelf = is_own(path);
    return c;
}

static OSStatus with_errors(OSStatus status, CFErrorRef *errors)
{
    if (errors)
        *errors = status == errSecSuccess ? NULL : (CFErrorRef)SCopyError(status, nil);
    return status;
}

S_EXPORT OSStatus SecCodeCopySelf(SecCSFlags flags, SecCodeRef *self)
{
    if (!self)
        return errSecCSObjectRequired;
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *path = own_path();
    *self = path ? (SecCodeRef)new_code(path, YES) : NULL;
    [pool drain];
    return *self ? errSecSuccess : errSecCSNoSuchCode;
}

S_EXPORT OSStatus SecCodeCopyStaticCode(SecCodeRef code, SecCSFlags flags, SecStaticCodeRef *staticCode)
{
    SCode *c = (SCode *)code;
    if (!staticCode || !c)
        return errSecCSObjectRequired;
    if (![c isKindOfClass:[SCode class]])
        return errSecCSInvalidObjectRef;
    *staticCode = (SecStaticCodeRef)new_code(c->path, NO);
    return errSecSuccess;
}

/* Only the running program is a guest Ferry knows: by its process id. */
S_EXPORT OSStatus SecCodeCopyGuestWithAttributes(SecCodeRef host, CFDictionaryRef attributes, SecCSFlags flags,
                                                 SecCodeRef *guest)
{
    if (!guest)
        return errSecCSObjectRequired;
    *guest = NULL;
    id pid = [(NSDictionary *)attributes objectForKey:(id)kSecGuestAttributePid];
    if (![pid isKindOfClass:[NSNumber class]])
        return errSecCSUnsupportedGuestAttributes;
    if ([pid intValue] != getpid())
        return errSecCSNoSuchCode;
    return SecCodeCopySelf(flags, guest);
}

S_EXPORT OSStatus SecCodeCopyPath(SecStaticCodeRef staticCode, SecCSFlags flags, CFURLRef *path)
{
    SCode *c = (SCode *)staticCode;
    if (!path || !c)
        return errSecCSObjectRequired;
    if (![c isKindOfClass:[SCode class]])
        return errSecCSInvalidObjectRef;
    *path = (CFURLRef)[[NSURL alloc] initFileURLWithPath:c->path];
    return errSecSuccess;
}

S_EXPORT OSStatus SecStaticCodeCreateWithPath(CFURLRef path, SecCSFlags flags, SecStaticCodeRef *staticCode)
{
    NSURL *url = (NSURL *)path;
    if (!staticCode || !url)
        return errSecCSObjectRequired;
    *staticCode = NULL;
    if (![url isKindOfClass:[NSURL class]] || ![url isFileURL])
        return errSecParam;
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *p = [url path];
    OSStatus status = errSecCSStaticCodeNotFound;
    if ([[NSFileManager defaultManager] fileExistsAtPath:p]) {
        *staticCode = (SecStaticCodeRef)new_code(canonical(p), NO);
        status = errSecSuccess;
    }
    [pool drain];
    return status;
}

S_EXPORT OSStatus SecStaticCodeCreateWithPathAndAttributes(CFURLRef path, SecCSFlags flags, CFDictionaryRef attributes,
                                                           SecStaticCodeRef *staticCode)
{
    return SecStaticCodeCreateWithPath(path, flags, staticCode);
}

static OSStatus check(id code, SecCSFlags flags, id requirement)
{
    if (!code)
        return errSecCSObjectRequired;
    if (![code isKindOfClass:[SCode class]] || (requirement && ![requirement isKindOfClass:[SRequirement class]]))
        return errSecCSInvalidObjectRef;
    SCode *c = code;
    if (c->isSelf) {
        SVerboseOnce(@"the program's check of its own code signature passes; Ferry lets a program's check of itself "
                     @"go on (other code is checked)");
        return errSecSuccess;
    }
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    OSStatus status = errSecSuccess;
    SSignature *sig = SReadSignature(c->path, &status);
    if (!sig) {
        if (status == errSecCSUnsigned)
            SVerboseOnce(@"code with no signature reads as unsigned (errSecCSUnsigned)");
    } else {
        status = SValidateSignature(sig, flags, 0);
        if (status == errSecSuccess && requirement) {
            SRequirement *r = requirement;
            int ok = r->blob ? SRequirementEvaluate(r->blob, sig) : -1;
            status = ok > 0 ? errSecSuccess : ok == 0 ? errSecCSReqFailed : errSecCSReqUnsupported;
            if (ok <= 0)
                SVerboseOnce([NSString stringWithFormat:@"%@ doesn't satisfy the requirement %@",
                                                        [c->path lastPathComponent], r->text]);
        }
    }
    [pool drain];
    return status;
}

S_EXPORT OSStatus SecCodeCheckValidity(SecCodeRef code, SecCSFlags flags, SecRequirementRef requirement)
{
    return check((id)code, flags, (id)requirement);
}

S_EXPORT OSStatus SecCodeCheckValidityWithErrors(SecCodeRef code, SecCSFlags flags, SecRequirementRef requirement,
                                                 CFErrorRef *errors)
{
    return with_errors(check((id)code, flags, (id)requirement), errors);
}

S_EXPORT OSStatus SecStaticCodeCheckValidity(SecStaticCodeRef staticCode, SecCSFlags flags,
                                             SecRequirementRef requirement)
{
    return check((id)staticCode, flags, (id)requirement);
}

S_EXPORT OSStatus SecStaticCodeCheckValidityWithErrors(SecStaticCodeRef staticCode, SecCSFlags flags,
                                                       SecRequirementRef requirement, CFErrorRef *errors)
{
    return with_errors(check((id)staticCode, flags, (id)requirement), errors);
}

static SRequirement *new_requirement(NSData *blob)
{
    NSString *text = SRequirementDecompile(blob);
    if (!text)
        return nil;
    SRequirement *r = [[SRequirement alloc] init];
    r->text = [text copy];
    r->blob = [blob copy];
    return r;
}

/* What the signature says: where the executable is and the Info.plist
 * always; the identifier, team, code directory hash and flags when it is
 * signed; certificates and CMS with kSecCSSigningInformation; the
 * requirements and the raw entitlements with kSecCSRequirementInformation;
 * the entitlements dictionary whenever it is signed. */
S_EXPORT OSStatus SecCodeCopySigningInformation(SecStaticCodeRef code, SecCSFlags flags, CFDictionaryRef *information)
{
    SCode *c = (SCode *)code;
    if (!information || !c)
        return errSecCSObjectRequired;
    *information = NULL;
    if (![c isKindOfClass:[SCode class]])
        return errSecCSInvalidObjectRef;
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSMutableDictionary *info = [[NSMutableDictionary alloc] init];
    BOOL isDir = NO;
    [[NSFileManager defaultManager] fileExistsAtPath:c->path isDirectory:&isDir];
    NSString *exe = c->path;
    if (isDir) {
        NSBundle *b = c->isSelf ? [NSBundle mainBundle] : [NSBundle bundleWithPath:c->path];
        exe = [b executablePath];
        NSDictionary *plist = [b infoDictionary];
        if ([plist count])
            [info setObject:plist forKey:(id)kSecCodeInfoPList];
    }
    if (exe)
        [info setObject:[NSURL fileURLWithPath:exe] forKey:(id)kSecCodeInfoMainExecutable];
    OSStatus status = errSecSuccess;
    SSignature *sig = SReadSignature(c->path, &status);
    if (sig) {
        [info setObject:sig->identifier forKey:(id)kSecCodeInfoIdentifier];
        if (sig->teamIdentifier)
            [info setObject:sig->teamIdentifier forKey:(id)kSecCodeInfoTeamIdentifier];
        [info setObject:sig->cdhash forKey:(id)kSecCodeInfoUnique];
        [info setObject:[NSNumber numberWithUnsignedInt:sig->flags] forKey:(id)kSecCodeInfoFlags];
        [info setObject:[NSNumber numberWithInt:sig->hashType] forKey:(id)kSecCodeInfoDigestAlgorithm];
        [info setObject:sig->format forKey:(id)kSecCodeInfoFormat];
        [info setObject:@"embedded" forKey:(id)kSecCodeInfoSource];
        if (flags & kSecCSSigningInformation) {
            NSMutableArray *certs = [NSMutableArray array];
            for (NSData *der in sig->certificates) {
                SecCertificateRef cert = SecCertificateCreateWithData(NULL, (CFDataRef)der);
                if (cert) {
                    [certs addObject:(id)cert];
                    CFRelease(cert);
                }
            }
            if ([certs count])
                [info setObject:certs forKey:(id)kSecCodeInfoCertificates];
            if (sig->cms)
                [info setObject:sig->cms forKey:(id)kSecCodeInfoCMS];
        }
        if (flags & kSecCSRequirementInformation) {
            NSString *text = sig->requirements ? SRequirementSetText(sig->requirements) : nil;
            if (text)
                [info setObject:text forKey:(id)kSecCodeInfoRequirements];
            if (sig->requirements)
                [info setObject:sig->requirements forKey:(id)kSecCodeInfoRequirementData];
            BOOL implicit = NO;
            SRequirement *dr = new_requirement(SDesignatedRequirement(sig, &implicit));
            if (dr) {
                [info setObject:dr forKey:(id)(implicit ? kSecCodeInfoImplicitDesignatedRequirement
                                                        : kSecCodeInfoDesignatedRequirement)];
                [dr release];
            }
            if (sig->entitlements)
                [info setObject:sig->entitlements forKey:(id)kSecCodeInfoEntitlements];
        }
        /* Programs read the entitlements dictionary with no flags at all
         * (UTM asks whether its QEMU helper may use vmnet that way), so it
         * comes with the basic information. */
        if (sig->entitlementsDict)
            [info setObject:sig->entitlementsDict forKey:(id)kSecCodeInfoEntitlementsDict];
        if ((flags & kSecCSDynamicInformation) && c->dynamic)
            [info setObject:[NSNumber numberWithUnsignedInt:sig->flags | 1 /* valid */]
                     forKey:(id)kSecCodeInfoStatus];
    }
    *information = (CFDictionaryRef)info;
    [pool drain];
    return errSecSuccess;
}

S_EXPORT OSStatus SecCodeCopyDesignatedRequirement(SecStaticCodeRef code, SecCSFlags flags,
                                                   SecRequirementRef *requirement)
{
    if (!requirement || !code)
        return errSecCSObjectRequired;
    *requirement = NULL;
    if (![(id)code isKindOfClass:[SCode class]])
        return errSecCSInvalidObjectRef;
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    OSStatus status = errSecSuccess;
    SSignature *sig = SReadSignature(((SCode *)code)->path, &status);
    if (sig) {
        BOOL implicit = NO;
        *requirement = (SecRequirementRef)new_requirement(SDesignatedRequirement(sig, &implicit));
        status = *requirement ? errSecSuccess : errSecCSReqUnsupported;
    }
    [pool drain];
    return status;
}

/* Compiled to a Mac's binary form; text Ferry can't compile but whose
 * shape is right (something written, quotes closed, brackets balanced) is
 * kept as text, and a check against it answers errSecCSReqUnsupported. */
static OSStatus make_requirement(NSString *text, SecRequirementRef *requirement)
{
    if (!requirement)
        return errSecCSObjectRequired;
    *requirement = NULL;
    if (![text isKindOfClass:[NSString class]])
        return errSecParam;
    NSString *t = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    const char *s = [t UTF8String];
    int depth = 0;
    BOOL quoted = NO;
    for (; *s; s++) {
        if (quoted) {
            if (*s == '\\' && s[1])
                s++;
            else if (*s == '"')
                quoted = NO;
        } else if (*s == '"') {
            quoted = YES;
        } else if (*s == '(') {
            depth++;
        } else if (*s == ')' && --depth < 0) {
            break;
        }
    }
    if (![t length] || quoted || depth)
        return errSecCSReqInvalid;
    NSData *blob = SRequirementCompile(t);
    SRequirement *r = blob ? new_requirement(blob) : nil;
    if (!r) {
        r = [[SRequirement alloc] init];
        r->text = [t copy];
        SVerboseOnce([NSString stringWithFormat:@"the requirement %@ is kept as text: Ferry can't compile it", t]);
    }
    *requirement = (SecRequirementRef)r;
    return errSecSuccess;
}

S_EXPORT OSStatus SecRequirementCreateWithString(CFStringRef text, SecCSFlags flags, SecRequirementRef *requirement)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    OSStatus status = make_requirement((NSString *)text, requirement);
    [pool drain];
    return status;
}

S_EXPORT OSStatus SecRequirementCreateWithStringAndErrors(CFStringRef text, SecCSFlags flags, CFErrorRef *errors,
                                                          SecRequirementRef *requirement)
{
    return with_errors(SecRequirementCreateWithString(text, flags, requirement), errors);
}

S_EXPORT OSStatus SecRequirementCopyString(SecRequirementRef requirement, SecCSFlags flags, CFStringRef *text)
{
    SRequirement *r = (SRequirement *)requirement;
    if (!text || !r)
        return errSecCSObjectRequired;
    if (![r isKindOfClass:[SRequirement class]])
        return errSecCSInvalidObjectRef;
    *text = (CFStringRef)[r->text copy];
    return errSecSuccess;
}

/* A requirement as data: its compiled blob, as on a Mac. One kept as text
 * is its text in UTF-8 (freemac 1.265, for Chromium), and data made that
 * way reads back. */
S_EXPORT OSStatus SecRequirementCopyData(SecRequirementRef requirement, SecCSFlags flags, CFDataRef *data)
{
    SRequirement *r = (SRequirement *)requirement;
    if (!data || !r)
        return errSecCSObjectRequired;
    if (![r isKindOfClass:[SRequirement class]])
        return errSecCSInvalidObjectRef;
    *data = (CFDataRef)(r->blob ? [r->blob copy] : [[r->text dataUsingEncoding:NSUTF8StringEncoding] copy]);
    return errSecSuccess;
}

S_EXPORT OSStatus SecRequirementCreateWithData(CFDataRef data, SecCSFlags flags, SecRequirementRef *requirement)
{
    NSData *d = (NSData *)data;
    if (!d || !requirement)
        return errSecCSObjectRequired;
    *requirement = NULL;
    const unsigned char *b = d.bytes;
    if (d.length >= 4 && b[0] == 0xfa && b[1] == 0xde && b[2] == 0x0c) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        *requirement = (SecRequirementRef)new_requirement(d);
        [pool drain];
        return *requirement ? errSecSuccess : errSecCSReqUnsupported;
    }
    NSString *text = [[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] autorelease];
    if (!text)
        return errSecCSReqInvalid;
    return SecRequirementCreateWithString((CFStringRef)text, flags, requirement);
}

/* ---- tasks (SecTask.h) ----------------------------------------------------------------
 * The running program as a task. It has no entitlements and no signing
 * identifier: a Mac would read them from the kernel, which here knows
 * nothing of Mac signatures, and apps change what they do (a sandbox's
 * folders, for one) on the entitlements they find. */
#define FERRY_TYPE_SECTASK 0x46520040
@interface STask : NSObject
@end
@implementation STask
- (CFTypeID)_ferryCFTypeID { return FERRY_TYPE_SECTASK; }
@end

S_EXPORT CFTypeID SecTaskGetTypeID(void) { return FERRY_TYPE_SECTASK; }

S_EXPORT SecTaskRef SecTaskCreateFromSelf(CFAllocatorRef allocator)
{
    return (SecTaskRef)[[STask alloc] init];
}

/* another process's task, by its audit token: Ferry describes it as it
 * does this one (freemac 1.264, Electron) */
S_EXPORT SecTaskRef SecTaskCreateWithAuditToken(CFAllocatorRef allocator, const void *token)
{
    return (SecTaskRef)[[STask alloc] init];
}

/* the code signing flags (csops' CS_ bits): none, since this kernel knows no
 * Mac signature, so the program reads as neither signed nor hardened */
S_EXPORT uint32_t SecTaskGetCodeSignStatus(SecTaskRef task) { return 0; }

S_EXPORT CFTypeRef SecTaskCopyValueForEntitlement(SecTaskRef task, CFStringRef entitlement, CFErrorRef *error)
{
    if (error)
        *error = NULL;
    if (task && entitlement)
        SVerboseOnce([NSString stringWithFormat:@"the program has no entitlement %@ (Ferry gives a program none)",
                                                (NSString *)entitlement]);
    return NULL;
}

S_EXPORT CFDictionaryRef SecTaskCopyValuesForEntitlements(SecTaskRef task, CFArrayRef entitlements, CFErrorRef *error)
{
    if (error)
        *error = NULL;
    return task ? (CFDictionaryRef)[[NSDictionary alloc] init] : NULL;
}

S_EXPORT CFStringRef SecTaskCopySigningIdentifier(SecTaskRef task, CFErrorRef *error)
{
    if (error)
        *error = NULL;
    return NULL;
}
