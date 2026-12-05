/* SPDX-License-Identifier: GPL-3.0-or-later
 * The older certificate calls (freemac 1.291, Ferry 0.114.0) that
 * Chromium 91's certificate checks make, in Electron 13 apps such as Kap:
 * a certificate from a CSSM_DATA, its DER bytes back, its subject and
 * issuer as CSSM_X509_NAME structures (type OID, value type, value), and
 * the normalized name content, and a trust's older results: the chain
 * with each certificate's status bits, and the CSSM code (freemac 1.292).
 * The certificate is the test server's own,
 * self-signed for CN=127.0.0.1, so its issuer is its subject. */
#import <Foundation/Foundation.h>
#import <Security/Security.h>

typedef struct { CSSM_DATA type; uint8_t valueType; CSSM_DATA value; } TypeValue;
typedef struct { uint32_t count; TypeValue *pairs; } RDN;
typedef struct { uint32_t count; RDN *rdns; } Name;

static void show(const char *what, const Name *n)
{
    printf("%s: %u part(s)\n", what, n ? n->count : 0);
    for (uint32_t r = 0; n && r < n->count; r++)
        for (uint32_t i = 0; i < n->rdns[r].count; i++) {
            TypeValue *p = &n->rdns[r].pairs[i];
            printf("  oid");
            for (size_t b = 0; b < p->type.Length; b++)
                printf(" %02x", p->type.Data[b]);
            printf(", value type %u, value '%.*s'\n", p->valueType, (int)p->value.Length, p->value.Data);
        }
}

int main(void)
{
    @autoreleasepool {
        const char *file = getenv("FERRY_TEST_TLS_CERT");
        NSData *der = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:file ?: ""]];
        if (!der) {
            printf("no certificate\n");
            return 1;
        }
        CSSM_DATA in = {der.length, (uint8_t *)der.bytes};
        SecCertificateRef cert = NULL;
        OSStatus st = SecCertificateCreateFromData(&in, 3 /* X.509 v3 */, 3 /* DER */, &cert);
        printf("made from a CSSM_DATA: %d, %s\n", (int)st, cert ? "a certificate" : "none");
        CSSM_DATA junk_bytes = {4, (uint8_t *)"junk"};
        SecCertificateRef junk = NULL;
        printf("from bytes that aren't one: %s\n",
               SecCertificateCreateFromData(&junk_bytes, 3, 3, &junk) != 0 && !junk ? "refused" : "taken");

        CSSM_DATA out = {0, NULL};
        st = SecCertificateGetData(cert, &out);
        printf("its data: %d, the same bytes: %s\n", (int)st,
               out.Length == der.length && !memcmp(out.Data, der.bytes, out.Length) ? "yes" : "no");

        const void *subject = NULL, *issuer = NULL;
        printf("subject: %d, issuer: %d\n", (int)SecCertificateGetSubject(cert, &subject),
               (int)SecCertificateGetIssuer(cert, &issuer));
        show("subject", subject);
        show("issuer", issuer);
        const void *again = NULL;
        SecCertificateGetSubject(cert, &again);
        printf("asked twice, the same name: %s\n", again == subject ? "yes" : "no");

        NSData *ns = (__bridge_transfer NSData *)SecCertificateCopyNormalizedSubjectContent(cert, NULL);
        NSData *ni = (__bridge_transfer NSData *)SecCertificateCopyNormalizedIssuerContent(cert, NULL);
        printf("normalized subject: %lu bytes, starts with a SET: %s, issuer the same: %s\n",
               (unsigned long)ns.length, ns.length && ((const uint8_t *)ns.bytes)[0] == 0x31 ? "yes" : "no",
               [ns isEqual:ni] ? "yes" : "no");

        CFArrayRef list = NULL;
        st = SecKeychainCopySearchList(&list);
        printf("keychain search list: %d, %ld keychain(s)\n", (int)st, list ? (long)CFArrayGetCount(list) : -1L);
        if (list)
            CFRelease(list);
        SecKeychainRef other = NULL;
        printf("opening another keychain: %d\n", (int)SecKeychainOpen("/nowhere.keychain", &other));
        SecTrustRef trust = NULL;
        SecPolicyRef ssl = SecPolicyCreateSSL(true, CFSTR("127.0.0.1"));
        SecTrustCreateWithCertificates(cert, ssl, &trust);
        printf("parameters set: %d\n", (int)SecTrustSetParameters(trust, 0, NULL));
        int32_t code = 1;
        SecTrustGetCssmResultCode(trust, &code);
        printf("not trusted yet, CSSM code: 0x%08x\n", (unsigned)code);
        SecTrustSetAnchorCertificates(trust, (__bridge CFArrayRef) @[ (__bridge id)cert ]);
        SecTrustResultType result = 0;
        CFArrayRef chain = NULL;
        CSSM_TP_APPLE_EVIDENCE_INFO *ev = NULL;
        st = SecTrustGetResult(trust, &result, &chain, &ev);
        long n = chain ? (long)CFArrayGetCount(chain) : -1L;
        printf("with it as the anchor: %d, result %u, %ld in the chain\n", (int)st, (unsigned)result, n);
        for (long i = 0; ev && i < n; i++)
            printf("  %ld: index %u, bits 0x%x, %u code(s)\n", i, ev[i].Index, ev[i].StatusBits, ev[i].NumStatusCodes);
        SecTrustGetCssmResultCode(trust, &code);
        printf("CSSM code: 0x%08x\n", (unsigned)code);
        if (chain)
            CFRelease(chain);
        CFRelease(trust);
        CFRelease(ssl);
        CFArrayRef roots = NULL;
        st = SecTrustSettingsCopyCertificates(kSecTrustSettingsDomainSystem, &roots);
        printf("the system's trust settings: %d, authorities: %s\n", (int)st,
               roots && CFArrayGetCount(roots) > 10 ? "some" : "none");
        /* a system authority's own settings: none, which means trusted for
         * everything (freemac 1.338, Ferry 0.156.0: Qt asks for each root's
         * settings and, refused them, trusted no root, so Mumble couldn't
         * check a server's certificate); the user's domain has none */
        if (roots && CFArrayGetCount(roots) > 0) {
            CFArrayRef settings = NULL;
            SecCertificateRef root = (SecCertificateRef)CFArrayGetValueAtIndex(roots, 0);
            st = SecTrustSettingsCopyTrustSettings(root, kSecTrustSettingsDomainSystem, &settings);
            printf("an authority's settings in the system domain: %d, %s\n", (int)st,
                   !settings                       ? "none given"
                   : CFArrayGetCount(settings) == 0 ? "empty (trusted for everything)"
                                                    : "some");
            if (settings)
                CFRelease(settings);
            settings = NULL;
            st = SecTrustSettingsCopyTrustSettings(root, kSecTrustSettingsDomainUser, &settings);
            printf("and in the user's domain: %d\n", (int)st);
        }
        if (roots)
            CFRelease(roots);
        CFRelease(cert);
    }
    return 0;
}
