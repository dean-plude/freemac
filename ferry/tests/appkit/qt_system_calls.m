/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Qt asks of the system outside its windows (freemac 1.377, Veusz):
 * the network's proxy settings by SystemConfiguration's names, with the
 * hosts reached directly, and each printer's location, make, state, the
 * kinds of file it takes and the name of a paper; and the wide and HDR
 * colour spaces Qt 6 names. No display is needed. */
#import <Cocoa/Cocoa.h>
#import <SystemConfiguration/SystemConfiguration.h>
#import <ApplicationServices/ApplicationServices.h>
#include <stdlib.h>

int main(void)
{
    @autoreleasepool {
        setenv("http_proxy", "http://proxy.example:3128", 1);
        unsetenv("https_proxy");
        unsetenv("HTTPS_PROXY");
        unsetenv("NO_PROXY");
        setenv("no_proxy", "localhost, .internal.example,10.0.0.1", 1);
        NSDictionary *p = CFBridgingRelease(SCDynamicStoreCopyProxies(NULL));
        printf("HTTP: %s %s:%s\n", [[p[(__bridge NSString *)kSCPropNetProxiesHTTPEnable] description] UTF8String],
               [p[(__bridge NSString *)kSCPropNetProxiesHTTPProxy] UTF8String],
               [[p[(__bridge NSString *)kSCPropNetProxiesHTTPPort] description] UTF8String]);
        printf("HTTPS set: %s, SOCKS set: %s\n", p[(__bridge NSString *)kSCPropNetProxiesHTTPSEnable] ? "yes" : "no",
               p[(__bridge NSString *)kSCPropNetProxiesSOCKSEnable] ? "yes" : "no");
        printf("direct: %s\n",
               [[p[(__bridge NSString *)kSCPropNetProxiesExceptionsList] componentsJoinedByString:@" "] UTF8String]);
        printf("key names: %s %s\n", [(__bridge NSString *)kSCPropNetProxiesFTPProxy UTF8String],
               [(__bridge NSString *)kSCPropNetProxiesExcludeSimpleHostnames UTF8String]);

        CFArrayRef printers = NULL;
        PMServerCreatePrinterList(NULL, &printers);
        PMPrinter printer = (PMPrinter)CFArrayGetValueAtIndex(printers, 0);
        CFStringRef location = NULL, model = NULL, ppdName = NULL;
        PMPrinterState state = 0;
        Boolean remote = true;
        CFArrayRef mime = NULL;
        CFURLRef ppd = (CFURLRef)1;
        printf("location: %s, '%s'\n", PMPrinterGetLocation(printer, &location) == noErr ? "ok" : "error",
               location ? [(__bridge NSString *)location UTF8String] : "(none)");
        printf("make and model: %s\n", PMPrinterGetMakeAndModelName(printer, &model) == noErr && model ? "given" : "none");
        printf("idle: %s, remote: %s\n", PMPrinterGetState(printer, &state) == noErr && state == kPMPrinterIdle ? "yes" : "no",
               PMPrinterIsRemote(printer, &remote) == noErr && !remote ? "no" : "yes");
        PMPrinterGetMimeTypes(printer, NULL, &mime);
        printf("takes: %s\n", [[(__bridge NSArray *)mime componentsJoinedByString:@" "] UTF8String]);
        printf("PPD: %s\n", PMPrinterCopyDescriptionURL(printer, kPMPPDDescriptionType, &ppd) != noErr && !ppd ? "none" : "?");
        CFArrayRef papers = NULL;
        PMPrinterGetPaperList(printer, &papers);
        PMPaper paper = NULL;
        for (CFIndex i = 0; i < CFArrayGetCount(papers); i++) {
            CFStringRef pid = NULL;
            PMPaperGetID((PMPaper)CFArrayGetValueAtIndex(papers, i), &pid);
            if ([(__bridge NSString *)pid isEqualToString:@"iso-a4"] || [(__bridge NSString *)pid isEqualToString:@"A4"])
                paper = (PMPaper)CFArrayGetValueAtIndex(papers, i);
        }
        if (!paper)
            paper = (PMPaper)CFArrayGetValueAtIndex(papers, 0);
        CFStringRef pid = NULL;
        PMPaperGetID(paper, &pid);
        PMPaperGetPPDPaperName(paper, &ppdName);
        printf("paper name for a PPD is its ID: %s\n", ppdName && CFEqual(ppdName, pid) ? "yes" : "no");
        CFRelease(printers);

        CFStringRef spaces[] = { kCGColorSpaceExtendedLinearDisplayP3, kCGColorSpaceExtendedLinearITUR_2020,
                                 kCGColorSpaceITUR_2100_PQ, kCGColorSpaceITUR_2100_HLG };
        for (int i = 0; i < 4; i++) {
            CGColorSpaceRef cs = CGColorSpaceCreateWithName(spaces[i]);
            printf("%s: %s\n", [(__bridge NSString *)spaces[i] UTF8String],
                   cs && CGColorSpaceGetModel(cs) == kCGColorSpaceModelRGB ? "RGB" : "none");
            CGColorSpaceRelease(cs);
        }
    }
    return 0;
}
