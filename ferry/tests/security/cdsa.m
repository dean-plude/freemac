/* SPDX-License-Identifier: GPL-3.0-or-later
 * The older certificate calls (freemac 1.291, Ferry 0.114.0) that
 * Chromium 91's certificate checks make, in Electron 13 apps such as Kap:
 * a certificate from a CSSM_DATA, its DER bytes back, its subject and
 * issuer as CSSM_X509_NAME structures (type OID, value type, value), and
 * the normalized name content. The certificate is the test server's own,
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
        CFRelease(cert);
    }
    return 0;
}
