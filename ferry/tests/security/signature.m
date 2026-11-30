// SPDX-License-Identifier: GPL-3.0-or-later
// Reading and checking another program's code signature (freemac 1.289):
// an ad-hoc signed program has an identifier and a code directory hash and
// passes a validity check, though not "anchor apple generic"; the same
// program with one byte of its code changed fails the check; one with no
// signature reads as unsigned; and a requirement's text is compiled and
// read back. Arguments: the signed program, a damaged copy, an unsigned one.
#import <Foundation/Foundation.h>
#import <Security/Security.h>

static SecStaticCodeRef code_at(const char *path)
{
    SecStaticCodeRef c = NULL;
    NSURL *u = [NSURL fileURLWithPath:@(path)];
    OSStatus s = SecStaticCodeCreateWithPath((__bridge CFURLRef)u, kSecCSDefaultFlags, &c);
    return s ? NULL : c;
}

static void show(const char *what, const char *path)
{
    SecStaticCodeRef c = code_at(path);
    printf("%s: %s\n", what, c ? "made" : "not made");
    if (!c)
        return;
    CFDictionaryRef info = NULL;
    SecCodeCopySigningInformation(c, kSecCSSigningInformation, &info);
    NSDictionary *d = (__bridge NSDictionary *)info;
    NSString *ident = d[(__bridge NSString *)kSecCodeInfoIdentifier];
    NSData *cdhash = d[(__bridge NSString *)kSecCodeInfoUnique];
    printf("  identifier: %s, code directory hash: %s\n", ident ? "yes" : "none",
           cdhash ? ([cdhash length] == 20 ? "20 bytes" : "other") : "none");
    printf("  validity: %d\n", (int)SecStaticCodeCheckValidity(c, kSecCSDefaultFlags, NULL));
    SecRequirementRef apple = NULL;
    SecRequirementCreateWithString(CFSTR("anchor apple generic"), kSecCSDefaultFlags, &apple);
    printf("  anchor apple generic: %d\n", (int)SecStaticCodeCheckValidity(c, kSecCSDefaultFlags, apple));
    if (ident) {
        NSString *t = [NSString stringWithFormat:@"identifier \"%@\"", ident];
        SecRequirementRef r = NULL;
        SecRequirementCreateWithString((__bridge CFStringRef)t, kSecCSDefaultFlags, &r);
        printf("  its own identifier as a requirement: %d\n", (int)SecStaticCodeCheckValidity(c, kSecCSDefaultFlags, r));
        if (r)
            CFRelease(r);
    }
    if (apple)
        CFRelease(apple);
    if (info)
        CFRelease(info);
    CFRelease(c);
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        if (argc < 4)
            return 2;
        show("signed", argv[1]);
        show("one byte changed", argv[2]);
        show("unsigned", argv[3]);
        SecRequirementRef r = NULL;
        OSStatus s = SecRequirementCreateWithString(
            CFSTR("identifier \"org.freemac.test\" and anchor apple generic"), kSecCSDefaultFlags, &r);
        CFStringRef back = NULL;
        if (!s)
            SecRequirementCopyString(r, kSecCSDefaultFlags, &back);
        printf("a requirement compiled: %d, read back: %s\n", (int)s, back ? [(__bridge NSString *)back UTF8String] : "-");
    }
    return 0;
}
