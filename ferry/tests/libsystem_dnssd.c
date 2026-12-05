/* SPDX-License-Identifier: GPL-3.0-or-later
 * DNS Service Discovery's calls (Bonjour) answer that its service isn't
 * running and give no reference, as on a Mac without mDNSResponder, so an
 * app that looks for servers on the network goes on without them
 * (freemac 1.338, Ferry 0.156.0: Mumble browses for servers near by, and
 * stopped at its start when DNSServiceBrowse wasn't there). The header
 * isn't in Ferry's SDK, so the calls are declared here as the Mac's. */
#include <stdint.h>
#include <stdio.h>

typedef struct _DNSServiceRef_t *DNSServiceRef;
typedef void (*Callback)(void);
int32_t DNSServiceBrowse(DNSServiceRef *, uint32_t, uint32_t, const char *, const char *, Callback, void *);
int32_t DNSServiceResolve(DNSServiceRef *, uint32_t, uint32_t, const char *, const char *, const char *, Callback,
                          void *);
int32_t DNSServiceRegister(DNSServiceRef *, uint32_t, uint32_t, const char *, const char *, const char *,
                           const char *, uint16_t, uint16_t, const void *, Callback, void *);
int32_t DNSServiceGetAddrInfo(DNSServiceRef *, uint32_t, uint32_t, uint32_t, const char *, Callback, void *);
int32_t DNSServiceCreateConnection(DNSServiceRef *);
int32_t DNSServiceQueryRecord(DNSServiceRef *, uint32_t, uint32_t, const char *, uint16_t, uint16_t, Callback,
                              void *);
int DNSServiceRefSockFD(DNSServiceRef);
void DNSServiceRefDeallocate(DNSServiceRef);

static void answer(const char *what, int32_t err, DNSServiceRef ref)
{
    printf("%s: %d%s, a reference: %s\n", what, (int)err, err == -65563 ? " (not running)" : "", ref ? "yes" : "no");
}

int main(void)
{
    DNSServiceRef ref = (DNSServiceRef)1;
    answer("browse for _mumble._tcp", DNSServiceBrowse(&ref, 0, 0, "_mumble._tcp", NULL, NULL, NULL), ref);
    ref = (DNSServiceRef)1;
    answer("resolve", DNSServiceResolve(&ref, 0, 0, "Room", "_mumble._tcp", "local.", NULL, NULL), ref);
    ref = (DNSServiceRef)1;
    answer("register", DNSServiceRegister(&ref, 0, 0, "Room", "_mumble._tcp", NULL, NULL, 64738, 0, NULL, NULL, NULL),
           ref);
    ref = (DNSServiceRef)1;
    answer("an address", DNSServiceGetAddrInfo(&ref, 0, 0, 0, "example.local", NULL, NULL), ref);
    ref = (DNSServiceRef)1;
    answer("a connection", DNSServiceCreateConnection(&ref), ref);
    ref = (DNSServiceRef)1;
    answer("a record", DNSServiceQueryRecord(&ref, 0, 0, "example.local", 1, 1, NULL, NULL), ref);
    printf("its socket: %d\n", DNSServiceRefSockFD(NULL));
    DNSServiceRefDeallocate(NULL);
    return 0;
}
