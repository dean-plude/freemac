/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry SDK: the Security framework subset Ferry provides. Written for
 * freemac from Apple's public API documentation; not Apple's header.
 * Every call declared here is implemented in ferry/security:
 *
 * - random bytes (SecRandomCopyBytes);
 * - keychain items: generic and internet passwords, through SecItem and
 *   the older SecKeychain calls, kept for the user in a file under
 *   ~/.local/share/ferry/keychain (see security/SecItem.m for how, and how
 *   little the file's encryption protects);
 * - code signing (SecCode, SecStaticCode, SecRequirement): Ferry can't
 *   check Apple's signatures; see security/SecCode.m for what it answers;
 * - certificates, policies and trust (SecCertificate, SecPolicy, SecTrust),
 *   checked by this system's OpenSSL against its certificate authorities;
 * - public keys imported from PEM or DER (SecItemImport), and the
 *   transforms that read, digest and check a signature (SecTransform),
 *   also by this system's OpenSSL;
 * - authorization (Authorization.h), which never grants a right.
 * - Secure Transport (SecureTransport.h): TLS clients over the program's
 *   own read and write functions, by this system's OpenSSL.
 *
 * In Ferry every Security object is also an Objective-C object, so
 * CFRetain, CFRelease and CFEqual work on them. */
#ifndef _FERRY_SECURITY_H_
#define _FERRY_SECURITY_H_
#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>
#include <stdbool.h>
#include <stdio.h>

__FERRY_BEGIN

/* ---- basics (SecBase.h) ------------------------------------------------------------ */

typedef int32_t OSStatus;
typedef uint32_t FourCharCode;
typedef FourCharCode OSType;
typedef uint16_t UInt16;

#ifndef _FERRY_SECURITY_TYPES_
#define _FERRY_SECURITY_TYPES_
typedef struct __SecTrust *SecTrustRef;
typedef struct __SecIdentity *SecIdentityRef;
#endif
typedef struct __SecCertificate *SecCertificateRef;
typedef struct __SecPolicy *SecPolicyRef;
typedef struct __SecKeychain *SecKeychainRef;
typedef struct __SecKeychainItem *SecKeychainItemRef;
typedef struct __SecKey *SecKeyRef;
typedef struct __SecAccess *SecAccessRef;

enum {
    errSecSuccess = 0,
    errSecUnimplemented = -4,
    errSecDiskFull = -34,
    errSecIO = -36,
    errSecOpWr = -49,
    errSecParam = -50,
    errSecWrPerm = -61,
    errSecAllocate = -108,
    errSecUserCanceled = -128,
    errSecBadReq = -909,
    errSecInternalComponent = -2070,
    errSecCoreFoundationUnknown = -4960,
    errSecNotAvailable = -25291,
    errSecReadOnly = -25292,
    errSecAuthFailed = -25293,
    errSecNoSuchKeychain = -25294,
    errSecInvalidKeychain = -25295,
    errSecDuplicateKeychain = -25296,
    errSecDuplicateCallback = -25297,
    errSecInvalidCallback = -25298,
    errSecDuplicateItem = -25299,
    errSecItemNotFound = -25300,
    errSecBufferTooSmall = -25301,
    errSecDataTooLarge = -25302,
    errSecNoSuchAttr = -25303,
    errSecInvalidItemRef = -25304,
    errSecInvalidSearchRef = -25305,
    errSecNoSuchClass = -25306,
    errSecNoDefaultKeychain = -25307,
    errSecInteractionNotAllowed = -25308,
    errSecReadOnlyAttr = -25309,
    errSecWrongSecVersion = -25310,
    errSecKeySizeNotAllowed = -25311,
    errSecNoStorageModule = -25312,
    errSecNoCertificateModule = -25313,
    errSecNoPolicyModule = -25314,
    errSecInteractionRequired = -25315,
    errSecDataNotAvailable = -25316,
    errSecDataNotModifiable = -25317,
    errSecCreateChainFailed = -25318,
    errSecInvalidPrefsDomain = -25319,
    errSecInDarkWake = -25320,
    errSecACLNotSimple = -25240,
    errSecPolicyNotFound = -25241,
    errSecInvalidTrustSetting = -25242,
    errSecNoAccessForItem = -25243,
    errSecInvalidOwnerEdit = -25244,
    errSecTrustNotAvailable = -25245,
    errSecUnsupportedFormat = -25256,
    errSecUnknownFormat = -25257,
    errSecKeyIsSensitive = -25258,
    errSecMultiplePrivKeys = -25259,
    errSecPassphraseRequired = -25260,
    errSecInvalidPasswordRef = -25261,
    errSecInvalidTrustSettings = -25262,
    errSecNoTrustSettings = -25263,
    errSecPkcs12VerifyFailure = -25264,
    errSecDecode = -26275,
    errSecMissingEntitlement = -34018,
    errSecHostNameMismatch = -67602,
    errSecCertificateExpired = -67818,
    errSecCertificateNotValidYet = -67819,
    errSecNotTrusted = -67843,
};

/* A message for a status, or NULL if there is none. */
CFStringRef SecCopyErrorMessageString(OSStatus status, void *reserved) CF_RETURNS_RETAINED;

/* ---- random bytes (SecRandom.h) ------------------------------------------------------ */

typedef const struct __SecRandom *SecRandomRef;
extern const SecRandomRef kSecRandomDefault;
/* errSecSuccess, from this system's kernel */
int SecRandomCopyBytes(SecRandomRef rnd, size_t count, void *bytes);

/* ---- keychain items (SecItem.h) ------------------------------------------------------
 * Generic passwords (kSecClassGenericPassword) and internet passwords
 * (kSecClassInternetPassword). Certificates, keys and identities are never
 * found, and can't be added (errSecUnimplemented). */

extern const CFStringRef kSecClass;
extern const CFStringRef kSecClassGenericPassword;
extern const CFStringRef kSecClassInternetPassword;
extern const CFStringRef kSecClassCertificate;
extern const CFStringRef kSecClassKey;
extern const CFStringRef kSecClassIdentity;

extern const CFStringRef kSecAttrAccessible;
extern const CFStringRef kSecAttrAccessGroup;
extern const CFStringRef kSecAttrSynchronizable;
extern const CFStringRef kSecAttrSynchronizableAny;
extern const CFStringRef kSecAttrCreationDate;
extern const CFStringRef kSecAttrModificationDate;
extern const CFStringRef kSecAttrDescription;
extern const CFStringRef kSecAttrComment;
extern const CFStringRef kSecAttrCreator;
extern const CFStringRef kSecAttrType;
extern const CFStringRef kSecAttrLabel;
extern const CFStringRef kSecAttrIsInvisible;
extern const CFStringRef kSecAttrIsNegative;
extern const CFStringRef kSecAttrAccount;
extern const CFStringRef kSecAttrService;
extern const CFStringRef kSecAttrGeneric;
extern const CFStringRef kSecAttrSecurityDomain;
extern const CFStringRef kSecAttrServer;
extern const CFStringRef kSecAttrProtocol;
extern const CFStringRef kSecAttrAuthenticationType;
extern const CFStringRef kSecAttrPort;
extern const CFStringRef kSecAttrPath;

extern const CFStringRef kSecAttrAccessibleWhenUnlocked;
extern const CFStringRef kSecAttrAccessibleAfterFirstUnlock;
extern const CFStringRef kSecAttrAccessibleWhenUnlockedThisDeviceOnly;
extern const CFStringRef kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
extern const CFStringRef kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly;

extern const CFStringRef kSecAttrProtocolFTP;
extern const CFStringRef kSecAttrProtocolFTPAccount;
extern const CFStringRef kSecAttrProtocolFTPS;
extern const CFStringRef kSecAttrProtocolFTPProxy;
extern const CFStringRef kSecAttrProtocolHTTP;
extern const CFStringRef kSecAttrProtocolHTTPS;
extern const CFStringRef kSecAttrProtocolHTTPProxy;
extern const CFStringRef kSecAttrProtocolHTTPSProxy;
extern const CFStringRef kSecAttrProtocolSSH;
extern const CFStringRef kSecAttrProtocolSMTP;
extern const CFStringRef kSecAttrProtocolIMAP;
extern const CFStringRef kSecAttrProtocolIMAPS;
extern const CFStringRef kSecAttrProtocolPOP3;
extern const CFStringRef kSecAttrProtocolLDAP;
extern const CFStringRef kSecAttrProtocolSOCKS;
extern const CFStringRef kSecAttrProtocolAFP;
extern const CFStringRef kSecAttrProtocolSMB;

extern const CFStringRef kSecAttrAuthenticationTypeDefault;
extern const CFStringRef kSecAttrAuthenticationTypeHTTPBasic;
extern const CFStringRef kSecAttrAuthenticationTypeHTTPDigest;
extern const CFStringRef kSecAttrAuthenticationTypeHTMLForm;
extern const CFStringRef kSecAttrAuthenticationTypeNTLM;

extern const CFStringRef kSecMatchLimit;
extern const CFStringRef kSecMatchLimitOne;
extern const CFStringRef kSecMatchLimitAll;
extern const CFStringRef kSecMatchCaseInsensitive;

extern const CFStringRef kSecReturnData;
extern const CFStringRef kSecReturnAttributes;
extern const CFStringRef kSecReturnRef;
extern const CFStringRef kSecReturnPersistentRef;

extern const CFStringRef kSecValueData;
extern const CFStringRef kSecValueRef;
extern const CFStringRef kSecValuePersistentRef;

extern const CFStringRef kSecUseDataProtectionKeychain;
extern const CFStringRef kSecUseKeychain;
extern const CFStringRef kSecUseAuthenticationUI;
extern const CFStringRef kSecUseAuthenticationUIAllow;
extern const CFStringRef kSecUseAuthenticationUIFail;
extern const CFStringRef kSecUseAuthenticationUISkip;
extern const CFStringRef kSecUseOperationPrompt;

OSStatus SecItemAdd(CFDictionaryRef attributes, CFTypeRef *result);
OSStatus SecItemCopyMatching(CFDictionaryRef query, CFTypeRef *result);
OSStatus SecItemUpdate(CFDictionaryRef query, CFDictionaryRef attributesToUpdate);
OSStatus SecItemDelete(CFDictionaryRef query);

/* ---- the older keychain calls (SecKeychain.h, SecKeychainItem.h) ---------------------- */

typedef FourCharCode SecProtocolType;
typedef FourCharCode SecAuthenticationType;
typedef FourCharCode SecItemClass;
typedef FourCharCode SecKeychainAttrType;

enum {
    kSecProtocolTypeAny = 0,
    kSecProtocolTypeFTP = 'ftp ',
    kSecProtocolTypeHTTP = 'http',
    kSecProtocolTypeHTTPS = 'htps',
    kSecProtocolTypeHTTPProxy = 'htpx',
    kSecProtocolTypeHTTPSProxy = 'htsx',
    kSecProtocolTypeSSH = 'ssh ',
    kSecProtocolTypeSMTP = 'smtp',
    kSecProtocolTypeIMAP = 'imap',
    kSecProtocolTypeIMAPS = 'imps',
    kSecProtocolTypePOP3 = 'pop3',
    kSecProtocolTypeLDAP = 'ldap',
    kSecProtocolTypeSOCKS = 'sox ',
    kSecProtocolTypeAFP = 'afp ',
    kSecProtocolTypeSMB = 'smb ',
};
enum {
    kSecAuthenticationTypeAny = 0,
    kSecAuthenticationTypeNTLM = 'ntlm',
    kSecAuthenticationTypeHTTPBasic = 'http',
    kSecAuthenticationTypeHTTPDigest = 'httd',
    kSecAuthenticationTypeHTMLForm = 'form',
    kSecAuthenticationTypeDefault = 'dflt',
};
enum {
    kSecInternetPasswordItemClass = 'inet',
    kSecGenericPasswordItemClass = 'genp',
};
enum {
    kSecCreationDateItemAttr = 'cdat',
    kSecModDateItemAttr = 'mdat',
    kSecDescriptionItemAttr = 'desc',
    kSecCommentItemAttr = 'icmt',
    kSecCreatorItemAttr = 'crtr',
    kSecTypeItemAttr = 'type',
    kSecLabelItemAttr = 'labl',
    kSecInvisibleItemAttr = 'invi',
    kSecNegativeItemAttr = 'nega',
    kSecAccountItemAttr = 'acct',
    kSecServiceItemAttr = 'svce',
    kSecGenericItemAttr = 'gena',
    kSecSecurityDomainItemAttr = 'sdmn',
    kSecServerItemAttr = 'srvr',
    kSecAuthenticationTypeItemAttr = 'atyp',
    kSecPortItemAttr = 'port',
    kSecPathItemAttr = 'path',
    kSecProtocolItemAttr = 'ptcl',
};

typedef struct SecKeychainAttribute {
    SecKeychainAttrType tag;
    UInt32 length;
    void *data;
} SecKeychainAttribute;
typedef struct SecKeychainAttributeList {
    UInt32 count;
    SecKeychainAttribute *attr;
} SecKeychainAttributeList;

/* The user's one keychain; a keychain argument may be NULL for it. */
OSStatus SecKeychainCopyDefault(SecKeychainRef *keychain);
OSStatus SecKeychainCopySearchList(CFArrayRef *searchList);
OSStatus SecKeychainOpen(const char *pathName, SecKeychainRef *keychain);   /* errSecNoSuchKeychain */
OSStatus SecKeychainItemCopyKeychain(SecKeychainItemRef item, SecKeychainRef *keychain);
OSStatus SecKeychainSetUserInteractionAllowed(Boolean state);
OSStatus SecKeychainGetUserInteractionAllowed(Boolean *state);

OSStatus SecKeychainAddGenericPassword(SecKeychainRef keychain, UInt32 serviceNameLength, const char *serviceName,
                                      UInt32 accountNameLength, const char *accountName, UInt32 passwordLength,
                                      const void *passwordData, SecKeychainItemRef *itemRef);
/* A NULL (or empty) service or account matches any; *passwordData is
 * freed with SecKeychainItemFreeContent. */
OSStatus SecKeychainFindGenericPassword(CFTypeRef keychainOrArray, UInt32 serviceNameLength, const char *serviceName,
                                       UInt32 accountNameLength, const char *accountName, UInt32 *passwordLength,
                                       void **passwordData, SecKeychainItemRef *itemRef);
OSStatus SecKeychainAddInternetPassword(SecKeychainRef keychain, UInt32 serverNameLength, const char *serverName,
                                       UInt32 securityDomainLength, const char *securityDomain,
                                       UInt32 accountNameLength, const char *accountName, UInt32 pathLength,
                                       const char *path, UInt16 port, SecProtocolType protocol,
                                       SecAuthenticationType authenticationType, UInt32 passwordLength,
                                       const void *passwordData, SecKeychainItemRef *itemRef);
OSStatus SecKeychainFindInternetPassword(CFTypeRef keychainOrArray, UInt32 serverNameLength, const char *serverName,
                                        UInt32 securityDomainLength, const char *securityDomain,
                                        UInt32 accountNameLength, const char *accountName, UInt32 pathLength,
                                        const char *path, UInt16 port, SecProtocolType protocol,
                                        SecAuthenticationType authenticationType, UInt32 *passwordLength,
                                        void **passwordData, SecKeychainItemRef *itemRef);
typedef CF_ENUM(int, SecPreferencesDomain) {
    kSecPreferencesDomainUser = 0,
    kSecPreferencesDomainSystem = 1,
    kSecPreferencesDomainCommon = 2,
    kSecPreferencesDomainDynamic = 3,
};
OSStatus SecKeychainSetPreferenceDomain(SecPreferencesDomain domain);
OSStatus SecKeychainGetPreferenceDomain(SecPreferencesDomain *domain);
OSStatus SecKeychainItemCopyContent(SecKeychainItemRef itemRef, SecItemClass *itemClass,
                                    SecKeychainAttributeList *attrList, UInt32 *length, void **outData);
OSStatus SecKeychainItemModifyContent(SecKeychainItemRef itemRef, const SecKeychainAttributeList *attrList,
                                      UInt32 length, const void *data);
OSStatus SecKeychainItemModifyAttributesAndData(SecKeychainItemRef itemRef, const SecKeychainAttributeList *attrList,
                                                UInt32 length, const void *data);
OSStatus SecKeychainItemDelete(SecKeychainItemRef itemRef);
OSStatus SecKeychainItemFreeContent(SecKeychainAttributeList *attrList, void *data);

/* (freemac 1.226, Ferry 0.50.0) Adding an item from an attribute list,
 * searching by one, and the access lists an item is made with. Ferry's
 * keychain is the user's own files and asks no one, so an access list is
 * kept with nothing to check: SecAccessCreate and
 * SecTrustedApplicationCreateFromPath make objects that only remember what
 * they were given. A search's items are found when it is made. */
typedef struct __SecKeychainSearch *SecKeychainSearchRef;
typedef struct __SecTrustedApplication *SecTrustedApplicationRef;
OSStatus SecKeychainItemCreateFromContent(SecItemClass itemClass, SecKeychainAttributeList *attrList, UInt32 length,
                                          const void *data, SecKeychainRef keychainRef, SecAccessRef initialAccess,
                                          SecKeychainItemRef *itemRef);
OSStatus SecKeychainSearchCreateFromAttributes(CFTypeRef keychainOrArray, SecItemClass itemClass,
                                               const SecKeychainAttributeList *attrList,
                                               SecKeychainSearchRef *searchRef);
OSStatus SecKeychainSearchCopyNext(SecKeychainSearchRef searchRef, SecKeychainItemRef *itemRef);
OSStatus SecTrustedApplicationCreateFromPath(const char *path, SecTrustedApplicationRef *app);
OSStatus SecTrustedApplicationCopyData(SecTrustedApplicationRef appRef, CFDataRef *data);
OSStatus SecAccessCreate(CFStringRef descriptor, CFArrayRef trustedlist, SecAccessRef *accessRef);

/* ---- code signing (CSCommon.h, SecCode.h, SecStaticCode.h, SecRequirement.h) -------------
 * Ferry can't check Apple's code signatures. It answers the same way every
 * time: every piece of code reads as unsigned (its signing information has
 * no identifier, team or certificates, and it has no designated
 * requirement: errSecCSUnsigned), except that a validity check of the
 * running program's own code, with or without a requirement, passes. */

typedef struct __SecCode *SecCodeRef;
typedef struct __SecCode const *SecStaticCodeRef;
typedef struct __SecRequirement *SecRequirementRef;
typedef uint32_t SecCSFlags;

enum {
    kSecCSDefaultFlags = 0,
    kSecCSConsiderExpiration = 1u << 31,
    kSecCSEnforceRevocationChecks = 1u << 30,
    kSecCSNoNetworkAccess = 1u << 29,
    kSecCSReportProgress = 1u << 28,
    kSecCSCheckTrustedAnchors = 1u << 27,
    kSecCSQuickCheck = 1u << 26,
    kSecCSApplyEmbeddedPolicy = 1u << 25,
};
enum {
    kSecCSInternalInformation = 1 << 0,
    kSecCSSigningInformation = 1 << 1,
    kSecCSRequirementInformation = 1 << 2,
    kSecCSDynamicInformation = 1 << 3,
    kSecCSContentInformation = 1 << 4,
    kSecCSSkipResourceDirectory = 1 << 5,
    kSecCSCalculateCMSDigest = 1 << 6,
};
enum {
    kSecCSCheckAllArchitectures = 1 << 0,
    kSecCSDoNotValidateExecutable = 1 << 1,
    kSecCSDoNotValidateResources = 1 << 2,
    kSecCSBasicValidateOnly = kSecCSDoNotValidateExecutable | kSecCSDoNotValidateResources,
    kSecCSCheckNestedCode = 1 << 3,
    kSecCSStrictValidate = 1 << 4,
    kSecCSFullReport = 1 << 5,
    kSecCSCheckGatekeeperArchitectures = (1 << 6) | kSecCSCheckAllArchitectures,
    kSecCSRestrictSymlinks = 1 << 7,
    kSecCSRestrictToAppLike = 1 << 8,
    kSecCSRestrictSidebandData = 1 << 9,
    kSecCSUseSoftwareSigningCert = 1 << 10,
    kSecCSValidatePEH = 1 << 11,
    kSecCSSingleThreaded = 1 << 12,
};

enum {
    errSecCSUnimplemented = -67072,
    errSecCSInvalidObjectRef = -67071,
    errSecCSInvalidFlags = -67070,
    errSecCSObjectRequired = -67069,
    errSecCSStaticCodeNotFound = -67068,
    errSecCSUnsupportedGuestAttributes = -67067,
    errSecCSInvalidAttributeValues = -67066,
    errSecCSNoSuchCode = -67065,
    errSecCSMultipleGuests = -67064,
    errSecCSGuestInvalid = -67063,
    errSecCSUnsigned = -67062,
    errSecCSSignatureFailed = -67061,
    errSecCSSignatureNotVerifiable = -67060,
    errSecCSSignatureUnsupported = -67059,
    errSecCSBadDictionaryFormat = -67058,
    errSecCSResourcesNotSealed = -67057,
    errSecCSResourcesNotFound = -67056,
    errSecCSResourcesInvalid = -67055,
    errSecCSBadResource = -67054,
    errSecCSResourceRulesInvalid = -67053,
    errSecCSReqInvalid = -67052,
    errSecCSReqUnsupported = -67051,
    errSecCSReqFailed = -67050,
    errSecCSBadObjectFormat = -67049,
    errSecCSInternalError = -67048,
    errSecCSHostReject = -67047,
    errSecCSNotAHost = -67046,
    errSecCSSignatureInvalid = -67045,
    errSecCSInfoPlistFailed = -67030,
};

extern const CFStringRef kSecCodeInfoCertificates;
extern const CFStringRef kSecCodeInfoChangedFiles;
extern const CFStringRef kSecCodeInfoCMS;
extern const CFStringRef kSecCodeInfoDesignatedRequirement;
extern const CFStringRef kSecCodeInfoEntitlements;
extern const CFStringRef kSecCodeInfoEntitlementsDict;
extern const CFStringRef kSecCodeInfoFlags;
extern const CFStringRef kSecCodeInfoFormat;
extern const CFStringRef kSecCodeInfoDigestAlgorithm;
extern const CFStringRef kSecCodeInfoIdentifier;
extern const CFStringRef kSecCodeInfoImplicitDesignatedRequirement;
extern const CFStringRef kSecCodeInfoMainExecutable;
extern const CFStringRef kSecCodeInfoPList;
extern const CFStringRef kSecCodeInfoRequirements;
extern const CFStringRef kSecCodeInfoRequirementData;
extern const CFStringRef kSecCodeInfoSource;
extern const CFStringRef kSecCodeInfoStatus;
extern const CFStringRef kSecCodeInfoTeamIdentifier;
extern const CFStringRef kSecCodeInfoTime;
extern const CFStringRef kSecCodeInfoTimestamp;
extern const CFStringRef kSecCodeInfoTrust;
extern const CFStringRef kSecCodeInfoUnique;
extern const CFStringRef kSecGuestAttributePid;
/* freemac 1.224: a guest named by its audit token, which here is never found */
extern const CFStringRef kSecGuestAttributeAudit;

OSStatus SecCodeCopySelf(SecCSFlags flags, SecCodeRef *self);
OSStatus SecCodeCopyStaticCode(SecCodeRef code, SecCSFlags flags, SecStaticCodeRef *staticCode);
OSStatus SecCodeCopyGuestWithAttributes(SecCodeRef host, CFDictionaryRef attributes, SecCSFlags flags,
                                        SecCodeRef *guest);
OSStatus SecCodeCopyPath(SecStaticCodeRef staticCode, SecCSFlags flags, CFURLRef *path);
OSStatus SecStaticCodeCreateWithPath(CFURLRef path, SecCSFlags flags, SecStaticCodeRef *staticCode);
OSStatus SecStaticCodeCreateWithPathAndAttributes(CFURLRef path, SecCSFlags flags, CFDictionaryRef attributes,
                                                  SecStaticCodeRef *staticCode);
OSStatus SecCodeCheckValidity(SecCodeRef code, SecCSFlags flags, SecRequirementRef requirement);
OSStatus SecCodeCheckValidityWithErrors(SecCodeRef code, SecCSFlags flags, SecRequirementRef requirement,
                                        CFErrorRef *errors);
OSStatus SecStaticCodeCheckValidity(SecStaticCodeRef staticCode, SecCSFlags flags, SecRequirementRef requirement);
OSStatus SecStaticCodeCheckValidityWithErrors(SecStaticCodeRef staticCode, SecCSFlags flags,
                                              SecRequirementRef requirement, CFErrorRef *errors);
OSStatus SecCodeCopySigningInformation(SecStaticCodeRef code, SecCSFlags flags, CFDictionaryRef *information);
OSStatus SecCodeCopyDesignatedRequirement(SecStaticCodeRef code, SecCSFlags flags, SecRequirementRef *requirement);
OSStatus SecRequirementCreateWithString(CFStringRef text, SecCSFlags flags, SecRequirementRef *requirement);
OSStatus SecRequirementCreateWithStringAndErrors(CFStringRef text, SecCSFlags flags, CFErrorRef *errors,
                                                 SecRequirementRef *requirement);
OSStatus SecRequirementCopyString(SecRequirementRef requirement, SecCSFlags flags, CFStringRef *text);

/* ---- tasks and their entitlements (SecTask.h) ---------------------------------------
 * A program run by Ferry carries no entitlements: Ferry reads no code
 * signature, so SecTaskCopyValueForEntitlement answers NULL for every
 * entitlement, as on a Mac for a program signed without any. */
typedef struct __SecTask *SecTaskRef;
CFTypeID SecTaskGetTypeID(void);
SecTaskRef SecTaskCreateFromSelf(CFAllocatorRef allocator) CF_RETURNS_RETAINED;
CFTypeRef SecTaskCopyValueForEntitlement(SecTaskRef task, CFStringRef entitlement, CFErrorRef *error)
    CF_RETURNS_RETAINED;
CFDictionaryRef SecTaskCopyValuesForEntitlements(SecTaskRef task, CFArrayRef entitlements, CFErrorRef *error)
    CF_RETURNS_RETAINED;
CFStringRef SecTaskCopySigningIdentifier(SecTaskRef task, CFErrorRef *error) CF_RETURNS_RETAINED;
uint32_t SecTaskGetCodeSignStatus(SecTaskRef task);

/* ---- certificates, policies and trust (SecCertificate.h, SecPolicy.h, SecTrust.h) -------- */

SecCertificateRef SecCertificateCreateWithData(CFAllocatorRef allocator, CFDataRef data) CF_RETURNS_RETAINED;
/* the older form (before 10.7): DER bytes in a CSSM_DATA */
typedef struct cssm_data { size_t Length; uint8_t *Data; } CSSM_DATA;
typedef uint32_t CSSM_CERT_TYPE, CSSM_CERT_ENCODING;
OSStatus SecCertificateCreateFromData(const CSSM_DATA *data, CSSM_CERT_TYPE type, CSSM_CERT_ENCODING encoding,
                                      SecCertificateRef *certificate);
OSStatus SecCertificateGetData(SecCertificateRef certificate, CSSM_DATA *data);
/* the names as CSSM_X509_NAME structures, kept by the certificate */
OSStatus SecCertificateGetSubject(SecCertificateRef certificate, const void **subject);
OSStatus SecCertificateGetIssuer(SecCertificateRef certificate, const void **issuer);
CFDataRef SecCertificateCopyNormalizedIssuerContent(SecCertificateRef certificate, CFErrorRef *error)
    CF_RETURNS_RETAINED;
CFDataRef SecCertificateCopyNormalizedSubjectContent(SecCertificateRef certificate, CFErrorRef *error)
    CF_RETURNS_RETAINED;
CFDataRef SecCertificateCopyData(SecCertificateRef certificate) CF_RETURNS_RETAINED;
CFStringRef SecCertificateCopySubjectSummary(SecCertificateRef certificate) CF_RETURNS_RETAINED;
OSStatus SecCertificateCopyCommonName(SecCertificateRef certificate, CFStringRef *commonName);

SecPolicyRef SecPolicyCreateBasicX509(void) CF_RETURNS_RETAINED;
SecPolicyRef SecPolicyCreateSSL(Boolean server, CFStringRef hostname) CF_RETURNS_RETAINED;

typedef uint32_t SecTrustResultType;
enum {
    kSecTrustResultInvalid = 0,
    kSecTrustResultProceed = 1,
    kSecTrustResultConfirm = 2,
    kSecTrustResultDeny = 3,
    kSecTrustResultUnspecified = 4,
    kSecTrustResultRecoverableTrustFailure = 5,
    kSecTrustResultFatalTrustFailure = 6,
    kSecTrustResultOtherError = 7,
};

/* certificates: one certificate or an array, the server's own first;
 * policies: one policy, an array of them, or NULL (basic X.509) */
OSStatus SecTrustCreateWithCertificates(CFTypeRef certificates, CFTypeRef policies, SecTrustRef *trust);
OSStatus SecTrustSetPolicies(SecTrustRef trust, CFTypeRef policies);
OSStatus SecTrustCopyPolicies(SecTrustRef trust, CFArrayRef *policies);
/* Only these are trusted from then on, unless SecTrustSetAnchorCertificatesOnly(trust, false). */
OSStatus SecTrustSetAnchorCertificates(SecTrustRef trust, CFArrayRef anchorCertificates);
OSStatus SecTrustSetAnchorCertificatesOnly(SecTrustRef trust, Boolean anchorCertificatesOnly);
OSStatus SecTrustSetVerifyDate(SecTrustRef trust, CFDateRef verifyDate);
bool SecTrustEvaluateWithError(SecTrustRef trust, CFErrorRef *error);
OSStatus SecTrustEvaluate(SecTrustRef trust, SecTrustResultType *result);
/* the older (CDSA) results: the chain, and for each certificate in it a
 * CSSM_TP_APPLE_EVIDENCE_INFO (status bits: 1 expired, 2 not valid yet,
 * 4 came with the trust, 8 an anchor, 0x10 self-signed) */
typedef struct {
    uint32_t StatusBits;
    uint32_t NumStatusCodes;
    int32_t *StatusCodes;
    uint32_t Index;
    struct { intptr_t DLHandle, DBHandle; } DlDbHandle;
    void *UniqueRecord;
} CSSM_TP_APPLE_EVIDENCE_INFO;
OSStatus SecTrustSetParameters(SecTrustRef trust, uint32_t action, CFDataRef actionData);
OSStatus SecTrustGetResult(SecTrustRef trust, SecTrustResultType *result, CFArrayRef *certChain,
                           CSSM_TP_APPLE_EVIDENCE_INFO **statusChain);
OSStatus SecTrustGetCssmResultCode(SecTrustRef trust, int32_t *resultCode);
OSStatus SecTrustEvaluateAsyncWithError(SecTrustRef trust, dispatch_queue_t queue,
                                        void (^result)(SecTrustRef trust, bool trusted, CFErrorRef error));
/* (freemac 1.NEXT, .NET) */
SecPolicyRef SecPolicyCreateRevocation(CFOptionFlags revocationFlags);
enum {
    kSecRevocationOCSPMethod = 1 << 0, kSecRevocationCRLMethod = 1 << 1, kSecRevocationPreferCRL = 1 << 2,
    kSecRevocationRequirePositiveResponse = 1 << 3, kSecRevocationNetworkAccessDisabled = 1 << 4,
    kSecRevocationUseAnyAvailableMethod = kSecRevocationOCSPMethod | kSecRevocationCRLMethod,
};
OSStatus SecTrustSetNetworkFetchAllowed(SecTrustRef trust, Boolean allowFetch);
OSStatus SecTrustGetNetworkFetchAllowed(SecTrustRef trust, Boolean *allowFetch);
extern const CFStringRef kSecTrustResultValue, kSecTrustEvaluationDate;
CFDictionaryRef SecTrustCopyResult(SecTrustRef trust);
OSStatus SecTrustGetTrustResult(SecTrustRef trust, SecTrustResultType *result);
/* The chain after evaluation (evaluated first if need be), the server's own first. */
CFIndex SecTrustGetCertificateCount(SecTrustRef trust);
SecCertificateRef SecTrustGetCertificateAtIndex(SecTrustRef trust, CFIndex ix);
CFArrayRef SecTrustCopyCertificateChain(SecTrustRef trust) CF_RETURNS_RETAINED;
/* The certificate authorities this system trusts, as certificates
 * (freemac OBS work): OBS's RTMP output gives them to mbedTLS. */
OSStatus SecTrustCopyAnchorCertificates(CFArrayRef *anchors);

/* ---- authorization (Authorization.h, AuthorizationTags.h) ------------------------------
 * (freemac 1.223, Ferry 0.47.0) Ferry never runs a program's code as
 * another user: an authorization can be made and freed, and asking it for
 * rights answers errAuthorizationDenied, so a program falls back to what
 * it can do as the user (Sparkle then updates only an app the user can
 * write to). Running a tool with privileges answers the same. */

#ifndef _FERRY_AUTHORIZATIONREF_
#define _FERRY_AUTHORIZATIONREF_
typedef const struct AuthorizationOpaqueRef *AuthorizationRef;
#endif
typedef const char *AuthorizationString;
typedef uint32_t AuthorizationFlags;
enum {
    kAuthorizationFlagDefaults = 0,
    kAuthorizationFlagInteractionAllowed = (1 << 0),
    kAuthorizationFlagExtendRights = (1 << 1),
    kAuthorizationFlagPartialRights = (1 << 2),
    kAuthorizationFlagDestroyRights = (1 << 3),
    kAuthorizationFlagPreAuthorize = (1 << 4),
    kAuthorizationFlagSkipInternalAuth = (1 << 9),
    kAuthorizationFlagNoData = (1 << 20),
};
enum { kAuthorizationFlagCanNotPreAuthorize = (1 << 0) };
typedef struct {
    AuthorizationString name;
    size_t valueLength;
    void *value;
    uint32_t flags;
} AuthorizationItem;
typedef struct {
    uint32_t count;
    AuthorizationItem *items;
} AuthorizationItemSet;
typedef AuthorizationItemSet AuthorizationRights;
typedef AuthorizationItemSet AuthorizationEnvironment;
enum { kAuthorizationExternalFormLength = 32 };
typedef struct {
    char bytes[kAuthorizationExternalFormLength];
} AuthorizationExternalForm;
#define kAuthorizationEmptyEnvironment NULL
#define kAuthorizationRightExecute "system.privilege.admin"
#define kAuthorizationEnvironmentUsername "username"
#define kAuthorizationEnvironmentPassword "password"
#define kAuthorizationEnvironmentPrompt "prompt"
#define kAuthorizationEnvironmentIcon "icon"
enum {
    errAuthorizationSuccess = 0,
    errAuthorizationInvalidSet = -60001,
    errAuthorizationInvalidRef = -60002,
    errAuthorizationInvalidTag = -60003,
    errAuthorizationInvalidPointer = -60004,
    errAuthorizationDenied = -60005,
    errAuthorizationCanceled = -60006,
    errAuthorizationInteractionNotAllowed = -60007,
    errAuthorizationInternal = -60008,
    errAuthorizationExternalizeNotAllowed = -60009,
    errAuthorizationInternalizeNotAllowed = -60010,
    errAuthorizationInvalidFlags = -60011,
    errAuthorizationToolExecuteFailure = -60031,
    errAuthorizationToolEnvironmentError = -60032,
    errAuthorizationBadAddress = -60033,
};

OSStatus AuthorizationCreate(const AuthorizationRights *rights, const AuthorizationEnvironment *environment,
                             AuthorizationFlags flags, AuthorizationRef *authorization);
OSStatus AuthorizationFree(AuthorizationRef authorization, AuthorizationFlags flags);
OSStatus AuthorizationCopyRights(AuthorizationRef authorization, const AuthorizationRights *rights,
                                 const AuthorizationEnvironment *environment, AuthorizationFlags flags,
                                 AuthorizationRights **authorizedRights);
void AuthorizationCopyRightsAsync(AuthorizationRef authorization, const AuthorizationRights *rights,
                                  const AuthorizationEnvironment *environment, AuthorizationFlags flags,
                                  void (^callbackBlock)(OSStatus err, AuthorizationRights *blockAuthorizedRights));
OSStatus AuthorizationCopyInfo(AuthorizationRef authorization, AuthorizationString tag, AuthorizationItemSet **info);
OSStatus AuthorizationMakeExternalForm(AuthorizationRef authorization, AuthorizationExternalForm *extForm);
OSStatus AuthorizationCreateFromExternalForm(const AuthorizationExternalForm *extForm,
                                             AuthorizationRef *authorization);
OSStatus AuthorizationFreeItemSet(AuthorizationItemSet *set);
OSStatus AuthorizationExecuteWithPrivileges(AuthorizationRef authorization, const char *pathToTool,
                                            AuthorizationFlags options, char *const *arguments,
                                            FILE **communicationsPipe);
OSStatus AuthorizationCopyPrivilegedReference(AuthorizationRef *authorization, AuthorizationFlags flags);
/* The rights database (freemac 1.224, Ferry 0.48.0): it holds no rights,
 * so reading one answers errAuthorizationDenied, as for a right that isn't
 * defined, and defining or removing one is denied too. */
#define kAuthorizationRuleClassAllow "allow"
#define kAuthorizationRuleClassDeny "deny"
#define kAuthorizationRuleIsAdmin "is-admin"

/* AuthSession.h: security sessions */
typedef UInt32 SecuritySessionId;
typedef UInt32 SessionAttributeBits;
enum {
    noSecuritySession = 0,
    callerSecuritySession = (SecuritySessionId)-1
};
enum {
    sessionIsRoot = 0x0001,
    sessionHasGraphicAccess = 0x0010,
    sessionHasTTY = 0x0020,
    sessionIsRemote = 0x1000
};
enum { errSessionSuccess = 0, errSessionInvalidId = -60500 };
OSStatus SessionGetInfo(SecuritySessionId session, SecuritySessionId *sessionId, SessionAttributeBits *attributes);

#define kAuthorizationRuleAuthenticateAsSessionUser "authenticate-session-owner"
#define kAuthorizationRuleAuthenticateAsAdmin "authenticate-admin"
#define kAuthorizationRightRule "rule"
OSStatus AuthorizationRightGet(const char *rightName, CFDictionaryRef *rightDefinition);
OSStatus AuthorizationRightSet(AuthorizationRef authRef, const char *rightName, CFTypeRef rightDefinition,
                               CFStringRef descriptionKey, CFBundleRef bundle, CFStringRef localeTableName);
OSStatus AuthorizationRightRemove(AuthorizationRef authRef, const char *rightName);

/* ---- importing keys (SecImportExport.h) ---------------------------------------------
 * (freemac 1.223, Ferry 0.47.0) A public key in PEM ("-----BEGIN PUBLIC
 * KEY-----") or DER (SubjectPublicKeyInfo), RSA, DSA or EC, read by this
 * system's OpenSSL; the result is an array of one SecKeyRef. Private keys,
 * certificates and PKCS#12 files are not imported (errSecUnsupportedFormat). */

typedef uint32_t SecExternalFormat;
enum {
    kSecFormatUnknown = 0,
    kSecFormatOpenSSL = 1,
    kSecFormatSSH = 2,
    kSecFormatBSAFE = 3,
    kSecFormatRawKey = 4,
    kSecFormatWrappedPKCS8 = 5,
    kSecFormatWrappedOpenSSL = 6,
    kSecFormatWrappedSSH = 7,
    kSecFormatWrappedLSH = 8,
    kSecFormatX509Cert = 9,
    kSecFormatPEMSequence = 10,
    kSecFormatPKCS7 = 11,
    kSecFormatPKCS12 = 12,
    kSecFormatNetscapeCertSequence = 13,
    kSecFormatSSHv2 = 14,
};
typedef uint32_t SecExternalItemType;
enum {
    kSecItemTypeUnknown = 0,
    kSecItemTypePrivateKey = 1,
    kSecItemTypePublicKey = 2,
    kSecItemTypeSessionKey = 3,
    kSecItemTypeCertificate = 4,
    kSecItemTypeAggregate = 5,
};
typedef uint32_t SecItemImportExportFlags;
enum { kSecItemPemArmour = 0x00000001 };
typedef struct SecItemImportExportKeyParameters SecItemImportExportKeyParameters;

OSStatus SecItemImport(CFDataRef importedData, CFStringRef fileNameOrExtension, SecExternalFormat *inputFormat,
                       SecExternalItemType *itemType, SecItemImportExportFlags flags,
                       const SecItemImportExportKeyParameters *keyParams, SecKeychainRef importKeychain,
                       CFArrayRef *outItems);
/* The key's SubjectPublicKeyInfo, DER-encoded (Ferry keeps a key as that). */
CFDataRef SecKeyCopyExternalRepresentation(SecKeyRef key, CFErrorRef *error) CF_RETURNS_RETAINED;

/* ---- keys made and used (SecKey.h) and access control (SecAccessControl.h) -------------
 * (freemac 1.225, Ferry 0.49.0) Ferry makes no keys: SecKeyCreateRandomKey
 * fails (errSecUnimplemented), no key supports an algorithm, and nothing is
 * encrypted or decrypted with one. An access control is an object that
 * keeps its protection and flags; nothing asks for Touch ID, a watch or a
 * password, as no key it would guard is made. (MacPass's Touch ID unlock is
 * therefore never offered.) */
typedef CFStringRef SecKeyAlgorithm;
typedef CF_ENUM(CFIndex, SecKeyOperationType) {
    kSecKeyOperationTypeSign = 0, kSecKeyOperationTypeVerify = 1, kSecKeyOperationTypeEncrypt = 2,
    kSecKeyOperationTypeDecrypt = 3, kSecKeyOperationTypeKeyExchange = 4,
};
extern const SecKeyAlgorithm kSecKeyAlgorithmRSAEncryptionRaw;
extern const SecKeyAlgorithm kSecKeyAlgorithmRSAEncryptionPKCS1;
extern const SecKeyAlgorithm kSecKeyAlgorithmRSAEncryptionOAEPSHA1;
extern const SecKeyAlgorithm kSecKeyAlgorithmRSAEncryptionOAEPSHA224;
extern const SecKeyAlgorithm kSecKeyAlgorithmRSAEncryptionOAEPSHA256;
extern const SecKeyAlgorithm kSecKeyAlgorithmRSAEncryptionOAEPSHA384;
extern const SecKeyAlgorithm kSecKeyAlgorithmRSAEncryptionOAEPSHA512;
extern const SecKeyAlgorithm kSecKeyAlgorithmRSAEncryptionOAEPSHA1AESGCM;
extern const SecKeyAlgorithm kSecKeyAlgorithmRSAEncryptionOAEPSHA224AESGCM;
extern const SecKeyAlgorithm kSecKeyAlgorithmRSAEncryptionOAEPSHA256AESGCM;
extern const SecKeyAlgorithm kSecKeyAlgorithmRSAEncryptionOAEPSHA384AESGCM;
extern const SecKeyAlgorithm kSecKeyAlgorithmRSAEncryptionOAEPSHA512AESGCM;
extern const SecKeyAlgorithm kSecKeyAlgorithmRSASignatureMessagePKCS1v15SHA1;
extern const SecKeyAlgorithm kSecKeyAlgorithmRSASignatureMessagePKCS1v15SHA256;
extern const SecKeyAlgorithm kSecKeyAlgorithmRSASignatureMessagePKCS1v15SHA512;
extern const SecKeyAlgorithm kSecKeyAlgorithmRSASignatureMessagePSSSHA256;
extern const SecKeyAlgorithm kSecKeyAlgorithmECDSASignatureMessageX962SHA256;
extern const SecKeyAlgorithm kSecKeyAlgorithmECIESEncryptionStandardX963SHA256AESGCM;
extern const SecKeyAlgorithm kSecKeyAlgorithmECIESEncryptionCofactorVariableIVX963SHA256AESGCM;
extern const SecKeyAlgorithm kSecKeyAlgorithmECDHKeyExchangeStandard;
extern const CFStringRef kSecAttrApplicationTag;
extern const CFStringRef kSecAttrApplicationLabel;
extern const CFStringRef kSecAttrKeyType;
extern const CFStringRef kSecAttrKeyTypeRSA;
extern const CFStringRef kSecAttrKeyTypeEC;
extern const CFStringRef kSecAttrKeyTypeECSECPrimeRandom;
extern const CFStringRef kSecAttrKeySizeInBits;
extern const CFStringRef kSecAttrEffectiveKeySize;
extern const CFStringRef kSecAttrKeyClass;
extern const CFStringRef kSecAttrKeyClassPublic;
extern const CFStringRef kSecAttrKeyClassPrivate;
extern const CFStringRef kSecAttrKeyClassSymmetric;
extern const CFStringRef kSecAttrIsPermanent;
extern const CFStringRef kSecPublicKeyAttrs;
extern const CFStringRef kSecPrivateKeyAttrs;
extern const CFStringRef kSecAttrAccessControl;
extern const CFStringRef kSecAttrTokenID;
extern const CFStringRef kSecAttrTokenIDSecureEnclave;
extern const CFStringRef kSecUseAuthenticationContext;
SecKeyRef SecKeyCreateRandomKey(CFDictionaryRef parameters, CFErrorRef *error) CF_RETURNS_RETAINED;
/* a key's public key: a public key is its own */
SecKeyRef SecKeyCopyPublicKey(SecKeyRef key) CF_RETURNS_RETAINED;
CFDictionaryRef SecKeyCopyAttributes(SecKeyRef key) CF_RETURNS_RETAINED;
size_t SecKeyGetBlockSize(SecKeyRef key);
Boolean SecKeyIsAlgorithmSupported(SecKeyRef key, SecKeyOperationType operation, SecKeyAlgorithm algorithm);
CFDataRef SecKeyCreateEncryptedData(SecKeyRef key, SecKeyAlgorithm algorithm, CFDataRef plaintext,
                                    CFErrorRef *error) CF_RETURNS_RETAINED;
CFDataRef SecKeyCreateDecryptedData(SecKeyRef key, SecKeyAlgorithm algorithm, CFDataRef ciphertext,
                                    CFErrorRef *error) CF_RETURNS_RETAINED;
CFDataRef SecKeyCreateSignature(SecKeyRef key, SecKeyAlgorithm algorithm, CFDataRef data,
                                CFErrorRef *error) CF_RETURNS_RETAINED;

typedef struct __SecAccessControl *SecAccessControlRef;
typedef CF_OPTIONS(CFOptionFlags, SecAccessControlCreateFlags) {
    kSecAccessControlUserPresence = 1u << 0,
    kSecAccessControlBiometryAny = 1u << 1,
    kSecAccessControlTouchIDAny = 1u << 1,
    kSecAccessControlBiometryCurrentSet = 1u << 3,
    kSecAccessControlTouchIDCurrentSet = 1u << 3,
    kSecAccessControlDevicePasscode = 1u << 4,
    kSecAccessControlWatch = 1u << 5,
    kSecAccessControlOr = 1u << 14,
    kSecAccessControlAnd = 1u << 15,
    kSecAccessControlPrivateKeyUsage = 1u << 30,
    kSecAccessControlApplicationPassword = 1u << 31,
};
CFTypeID SecAccessControlGetTypeID(void);
/* protection is one of the kSecAttrAccessible values (errSecParam for anything else) */
SecAccessControlRef SecAccessControlCreateWithFlags(CFAllocatorRef allocator, CFTypeRef protection,
                                                    SecAccessControlCreateFlags flags,
                                                    CFErrorRef *error) CF_RETURNS_RETAINED;

/* ---- transforms (SecTransform.h, SecReadTransform.h, SecDigestTransform.h,
 * SecSignVerifyTransform.h) ----------------------------------------------------------
 * (freemac 1.223, Ferry 0.47.0) A group of transforms connected output to
 * input, run by SecTransformExecute: a stream read whole, a digest (MD5,
 * SHA-1, SHA-2), and the check of a signature by a public key (OpenSSL's
 * EVP_PKEY_verify), whose output is kCFBooleanTrue or kCFBooleanFalse. A
 * transform runs once, when executed; the dispatch-queue form calls its
 * block once with the final result. Signing is not done here. */

typedef CFTypeRef SecTransformRef;
typedef CFTypeRef SecGroupTransformRef;
typedef void (^SecMessageBlock)(CFTypeRef message, CFErrorRef error, Boolean isFinal);

extern const CFStringRef kSecTransformErrorDomain;
extern const CFStringRef kSecTransformInputAttributeName;
extern const CFStringRef kSecTransformOutputAttributeName;
extern const CFStringRef kSecTransformDebugAttributeName;
extern const CFStringRef kSecTransformTransformName;
extern const CFStringRef kSecTransformAbortAttributeName;
enum {
    kSecTransformErrorAttributeNotFound = 1,
    kSecTransformErrorInvalidOperation = 2,
    kSecTransformErrorNotInitializedCorrectly = 3,
    kSecTransformErrorMoreThanOneOutput = 4,
    kSecTransformErrorInvalidInputDictionary = 5,
    kSecTransformErrorInvalidAlgorithm = 6,
    kSecTransformErrorInvalidLength = 7,
    kSecTransformErrorInvalidType = 8,
    kSecTransformErrorInvalidInput = 10,
    kSecTransformErrorNameAlreadyRegistered = 11,
    kSecTransformErrorUnsupportedAttribute = 12,
    kSecTransformOperationNotSupportedOnGroup = 13,
    kSecTransformErrorMissingParameter = 14,
    kSecTransformErrorInvalidConnection = 15,
    kSecTransformTransformIsExecuting = 16,
    kSecTransformInvalidOverride = 17,
    kSecTransformTransformIsNotRegistered = 18,
    kSecTransformErrorAbortInProgress = 19,
    kSecTransformErrorAborted = 20,
    kSecTransformInvalidArgument = 21,
};

SecGroupTransformRef SecTransformCreateGroupTransform(void) CF_RETURNS_RETAINED;
SecGroupTransformRef SecTransformConnectTransforms(SecTransformRef sourceTransform, CFStringRef sourceAttributeName,
                                                   SecTransformRef destinationTransform,
                                                   CFStringRef destinationAttributeName, SecGroupTransformRef group,
                                                   CFErrorRef *error);
Boolean SecTransformSetAttribute(SecTransformRef transform, CFStringRef key, CFTypeRef value, CFErrorRef *error);
CFTypeRef SecTransformGetAttribute(SecTransformRef transform, CFStringRef key);
CFTypeRef SecTransformExecute(SecTransformRef transform, CFErrorRef *errorRef) CF_RETURNS_RETAINED;
void SecTransformExecuteAsync(SecTransformRef transform, dispatch_queue_t deliveryQueue,
                              SecMessageBlock deliveryBlock);
CFTypeID SecTransformGetTypeID(void);

SecTransformRef SecTransformCreateReadTransformWithReadStream(CFReadStreamRef inputStream) CF_RETURNS_RETAINED;

extern const CFStringRef kSecDigestMD5;
extern const CFStringRef kSecDigestSHA1;
extern const CFStringRef kSecDigestSHA2;
extern const CFStringRef kSecDigestTypeAttribute;
extern const CFStringRef kSecDigestLengthAttribute;
extern const CFStringRef kSecDigestHMACKeyAttribute;
SecTransformRef SecDigestTransformCreate(CFTypeRef digestType, CFIndex digestLength, CFErrorRef *error)
    CF_RETURNS_RETAINED;

extern const CFStringRef kSecKeyAttributeName;
extern const CFStringRef kSecSignatureAttributeName;
extern const CFStringRef kSecInputIsAttributeName;
extern const CFStringRef kSecInputIsPlainText;
extern const CFStringRef kSecInputIsDigest;
extern const CFStringRef kSecInputIsRaw;
SecTransformRef SecVerifyTransformCreate(SecKeyRef key, CFDataRef signature, CFErrorRef *error) CF_RETURNS_RETAINED;
SecTransformRef SecSignTransformCreate(SecKeyRef key, CFErrorRef *error) CF_RETURNS_RETAINED;

/* encoding and decoding (freemac 1.225, Ferry 0.49.0): Base64 and
 * Base32 as RFC 4648 gives them (Base32 also in its extended-hex
 * alphabet); a Base64 encoding's line length is kSecEncodeLineLengthAttribute
 * (0, the default, for one line) */
extern const CFStringRef kSecEncodeTypeAttribute;
extern const CFStringRef kSecDecodeTypeAttribute;
extern const CFStringRef kSecEncodeLineLengthAttribute;
extern const CFStringRef kSecBase64Encoding;
extern const CFStringRef kSecBase32Encoding;
extern const CFStringRef kSecBase32HexEncoding;
extern const CFStringRef kSecZLibEncoding;   /* not made: the transform answers an error */
enum { kSecLineLength64 = 64, kSecLineLength76 = 76 };
SecTransformRef SecEncodeTransformCreate(CFTypeRef encodeType, CFErrorRef *error) CF_RETURNS_RETAINED;
SecTransformRef SecDecodeTransformCreate(CFTypeRef decodeType, CFErrorRef *error) CF_RETURNS_RETAINED;

/* ---- identities, keychain callbacks, trust settings, type IDs (freemac 1.265,
 * security/SecIdentity.m). Ferry keeps no identities and no trust settings. */
typedef struct __SecIdentitySearch *SecIdentitySearchRef;
CFTypeID SecCertificateGetTypeID(void);
CFTypeID SecPolicyGetTypeID(void);
CFTypeID SecTrustGetTypeID(void);
CFTypeID SecIdentityGetTypeID(void);
CFTypeID SecIdentitySearchGetTypeID(void);
extern const CFStringRef kSecPolicyOid, kSecPolicyName, kSecPolicyClient, kSecPolicyRevocationFlags,
    kSecPolicyTeamIdentifier, kSecPolicyAppleX509Basic, kSecPolicyAppleSSL;
CFDictionaryRef SecPolicyCopyProperties(SecPolicyRef policyRef) CF_RETURNS_RETAINED;
OSStatus SecIdentitySearchCreate(CFTypeRef keychainOrArray, uint32_t keyUsage, SecIdentitySearchRef *searchRef);
OSStatus SecIdentitySearchCopyNext(SecIdentitySearchRef searchRef, SecIdentityRef *identity);
SecIdentityRef SecIdentityCopyPreferred(CFStringRef name, CFArrayRef keyUsage, CFArrayRef validIssuers);
OSStatus SecIdentityCopyPreference(CFStringRef name, uint32_t keyUsage, CFArrayRef validIssuers,
                                   SecIdentityRef *identity);
OSStatus SecIdentitySetPreferred(SecIdentityRef identity, CFStringRef name, CFArrayRef keyUsage);
OSStatus SecIdentityCreateWithCertificate(CFTypeRef keychainOrArray, SecCertificateRef certificateRef,
                                          SecIdentityRef *identityRef);
OSStatus SecIdentityCopyCertificate(SecIdentityRef identityRef, SecCertificateRef *certificateRef);
OSStatus SecIdentityCopyPrivateKey(SecIdentityRef identityRef, SecKeyRef *privateKeyRef);
typedef uint32_t SecKeychainEvent;
typedef uint32_t SecKeychainEventMask;
typedef OSStatus (*SecKeychainCallback)(SecKeychainEvent keychainEvent, void *info, void *context);
OSStatus SecKeychainAddCallback(SecKeychainCallback callbackFunction, SecKeychainEventMask eventMask, void *userContext);
OSStatus SecKeychainRemoveCallback(SecKeychainCallback callbackFunction);
typedef uint32_t SecTrustSettingsDomain;
enum { kSecTrustSettingsDomainUser = 0, kSecTrustSettingsDomainAdmin = 1, kSecTrustSettingsDomainSystem = 2 };
OSStatus SecTrustSettingsCopyCertificates(SecTrustSettingsDomain domain, CFArrayRef *certArray);
OSStatus SecTrustSettingsCopyTrustSettings(SecCertificateRef certRef, SecTrustSettingsDomain domain,
                                           CFArrayRef *trustSettings);
OSStatus SecTrustSettingsCopyModificationDate(SecCertificateRef certRef, SecTrustSettingsDomain domain,
                                              CFDateRef *modificationDate);
OSStatus SecTrustSettingsSetTrustSettings(SecCertificateRef certRef, SecTrustSettingsDomain domain,
                                          CFTypeRef trustSettingsDictOrArray);
OSStatus SecRequirementCopyData(SecRequirementRef requirement, SecCSFlags flags, CFDataRef *data);
OSStatus SecRequirementCreateWithData(CFDataRef data, SecCSFlags flags, SecRequirementRef *requirement);

/* ---- Secure Transport (SecureTransport.h, CipherSuite.h), freemac 1.NEXT ----------- *
 * TLS over the program's own read and write functions, on this system's
 * OpenSSL (libssl). Client side only; the server's certificates are
 * checked by Ferry's SecTrust against this system's authorities, or left
 * to the program after errSSLPeerAuthCompleted when it asks to break on
 * server authentication. A client certificate is not supported. */
typedef struct SSLContext *SSLContextRef;
typedef const void *SSLConnectionRef;
typedef uint32_t SSLCipherSuite;
typedef enum { kSSLServerSide = 0, kSSLClientSide = 1 } SSLProtocolSide;
typedef enum { kSSLStreamType = 0, kSSLDatagramType = 1 } SSLConnectionType;
typedef enum { kSSLIdle = 0, kSSLHandshake = 1, kSSLConnected = 2, kSSLClosed = 3, kSSLAborted = 4 } SSLSessionState;
typedef enum {
    kSSLProtocolUnknown = 0, kSSLProtocol3 = 2, kTLSProtocol1 = 4, kTLSProtocol11 = 7, kTLSProtocol12 = 8,
    kDTLSProtocol1 = 9, kTLSProtocol13 = 10, kDTLSProtocol12 = 11, kTLSProtocolMaxSupported = 999,
    kSSLProtocol2 = 1, kSSLProtocol3Only = 3, kTLSProtocol1Only = 5, kSSLProtocolAll = 6
} SSLProtocol;
typedef enum {
    kSSLSessionOptionBreakOnServerAuth = 0, kSSLSessionOptionBreakOnCertRequested = 1,
    kSSLSessionOptionBreakOnClientAuth = 2, kSSLSessionOptionFalseStart = 3, kSSLSessionOptionSendOneByteRecord = 4,
    kSSLSessionOptionAllowServerIdentityChange = 5, kSSLSessionOptionFallback = 6,
    kSSLSessionOptionBreakOnClientHello = 7, kSSLSessionOptionAllowRenegotiation = 8,
    kSSLSessionOptionEnableSessionTickets = 9
} SSLSessionOption;
typedef enum { kNeverAuthenticate = 0, kAlwaysAuthenticate = 1, kTryAuthenticate = 2 } SSLAuthenticate;
typedef enum { kSSLClientCertNone = 0, kSSLClientCertRequested = 1, kSSLClientCertSent = 2, kSSLClientCertRejected = 3 } SSLClientCertificateState;
enum {
    errSSLProtocol = -9800, errSSLNegotiation = -9801, errSSLFatalAlert = -9802, errSSLWouldBlock = -9803,
    errSSLSessionNotFound = -9804, errSSLClosedGraceful = -9805, errSSLClosedAbort = -9806,
    errSSLXCertChainInvalid = -9807, errSSLBadCert = -9808, errSSLCrypto = -9809, errSSLInternal = -9810,
    errSSLModuleAttach = -9811, errSSLUnknownRootCert = -9812, errSSLNoRootCert = -9813,
    errSSLCertExpired = -9814, errSSLCertNotYetValid = -9815, errSSLClosedNoNotify = -9816,
    errSSLBufferOverflow = -9817, errSSLBadCipherSuite = -9818, errSSLPeerUnexpectedMsg = -9819,
    errSSLPeerBadRecordMac = -9820, errSSLPeerHandshakeFail = -9824, errSSLIllegalParam = -9830,
    errSSLHostNameMismatch = -9843, errSSLConnectionRefused = -9844, errSSLDecryptionFail = -9845,
    errSSLBadRecordMac = -9846, errSSLRecordOverflow = -9847, errSSLBadConfiguration = -9848,
    errSSLUnexpectedRecord = -9849, errSSLWeakPeerEphemeralDHKey = -9850, errSSLClientHelloReceived = -9851,
    errSSLPeerAuthCompleted = -9841, errSSLClientCertRequested = -9842,
    errSSLServerAuthCompleted = -9841
};
typedef OSStatus (*SSLReadFunc)(SSLConnectionRef connection, void *data, size_t *dataLength);
typedef OSStatus (*SSLWriteFunc)(SSLConnectionRef connection, const void *data, size_t *dataLength);
CFTypeID SSLContextGetTypeID(void);
SSLContextRef SSLCreateContext(CFAllocatorRef alloc, SSLProtocolSide protocolSide, SSLConnectionType connectionType)
    CF_RETURNS_RETAINED;
OSStatus SSLNewContext(Boolean isServer, SSLContextRef *contextPtr);
OSStatus SSLDisposeContext(SSLContextRef context);
OSStatus SSLGetSessionState(SSLContextRef context, SSLSessionState *state);
OSStatus SSLSetSessionOption(SSLContextRef context, SSLSessionOption option, Boolean value);
OSStatus SSLGetSessionOption(SSLContextRef context, SSLSessionOption option, Boolean *value);
OSStatus SSLSetIOFuncs(SSLContextRef context, SSLReadFunc readFunc, SSLWriteFunc writeFunc);
OSStatus SSLSetConnection(SSLContextRef context, SSLConnectionRef connection);
OSStatus SSLGetConnection(SSLContextRef context, SSLConnectionRef *connection);
OSStatus SSLSetPeerDomainName(SSLContextRef context, const char *peerName, size_t peerNameLen);
OSStatus SSLGetPeerDomainNameLength(SSLContextRef context, size_t *peerNameLen);
OSStatus SSLGetPeerDomainName(SSLContextRef context, char *peerName, size_t *peerNameLen);
OSStatus SSLSetProtocolVersionMin(SSLContextRef context, SSLProtocol minVersion);
OSStatus SSLGetProtocolVersionMin(SSLContextRef context, SSLProtocol *minVersion);
OSStatus SSLSetProtocolVersionMax(SSLContextRef context, SSLProtocol maxVersion);
OSStatus SSLGetProtocolVersionMax(SSLContextRef context, SSLProtocol *maxVersion);
OSStatus SSLGetNegotiatedProtocolVersion(SSLContextRef context, SSLProtocol *protocol);
OSStatus SSLGetNumberSupportedCiphers(SSLContextRef context, size_t *numCiphers);
OSStatus SSLGetSupportedCiphers(SSLContextRef context, SSLCipherSuite *ciphers, size_t *numCiphers);
OSStatus SSLGetNumberEnabledCiphers(SSLContextRef context, size_t *numCiphers);
OSStatus SSLGetEnabledCiphers(SSLContextRef context, SSLCipherSuite *ciphers, size_t *numCiphers);
OSStatus SSLSetEnabledCiphers(SSLContextRef context, const SSLCipherSuite *ciphers, size_t numCiphers);
OSStatus SSLGetNegotiatedCipher(SSLContextRef context, SSLCipherSuite *cipherSuite);
OSStatus SSLSetALPNProtocols(SSLContextRef context, CFArrayRef protocols);
OSStatus SSLCopyALPNProtocols(SSLContextRef context, CFArrayRef *protocols);
OSStatus SSLSetCertificate(SSLContextRef context, CFArrayRef certRefs);
OSStatus SSLSetClientSideAuthenticate(SSLContextRef context, SSLAuthenticate auth);
OSStatus SSLGetClientCertificateState(SSLContextRef context, SSLClientCertificateState *clientState);
OSStatus SSLCopyPeerTrust(SSLContextRef context, SecTrustRef *trust);
OSStatus SSLHandshake(SSLContextRef context);
OSStatus SSLRead(SSLContextRef context, void *data, size_t dataLength, size_t *processed);
OSStatus SSLWrite(SSLContextRef context, const void *data, size_t dataLength, size_t *processed);
OSStatus SSLGetBufferedReadSize(SSLContextRef context, size_t *bufferSize);
OSStatus SSLClose(SSLContextRef context);

__FERRY_END
#endif
