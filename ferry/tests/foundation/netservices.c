/* SPDX-License-Identifier: GPL-3.0-or-later
 * CFNetService, linked under CFNetwork's Mac name (freemac 1.NEXT): a
 * program makes a service record and tries to publish it, as SuperCollider's
 * sound server announces its port once it is ready. Ferry has no Bonjour
 * responder yet, so registering reports kCFNetServicesErrorUnknown and the
 * program carries on. */
#include <CoreFoundation/CoreFoundation.h>
#include <CFNetwork/CFNetwork.h>
#include <stdio.h>

static void print(const char *what, CFStringRef s)
{
    char buf[128] = "(none)";
    if (s) CFStringGetCString(s, buf, sizeof buf, kCFStringEncodingUTF8);
    printf("%s: %s\n", what, buf);
}

int main(void)
{
    CFNetServiceRef s = CFNetServiceCreate(NULL, CFSTR(""), CFSTR("_osc._udp."), CFSTR("SuperCollider"), 57110);
    printf("made: %d, type matches: %d\n", s != NULL, CFGetTypeID(s) == CFNetServiceGetTypeID());
    print("domain", CFNetServiceGetDomain(s));
    print("type", CFNetServiceGetType(s));
    print("name", CFNetServiceGetName(s));
    printf("port: %d\n", (int)CFNetServiceGetPortNumber(s));
    CFStreamError err = {0, 0};
    Boolean ok = CFNetServiceRegisterWithOptions(s, 0, &err);
    printf("registered: %d, error domain %ld code %d\n", ok, (long)err.domain, (int)err.error);
    printf("addressing: %s\n", CFNetServiceGetAddressing(s) ? "some" : "none");
    CFNetServiceCancel(s);
    printf("missing name: %s\n", CFNetServiceCreate(NULL, CFSTR(""), CFSTR("_osc._udp."), NULL, 1) ? "made" : "refused");
    CFRelease(s);
    return 0;
}
