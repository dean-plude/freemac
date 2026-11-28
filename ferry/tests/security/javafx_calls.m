/* SPDX-License-Identifier: GPL-3.0-or-later
 * What JabRef's Java code asks of Core Foundation and Security before its
 * window opens (freemac 1.NEXT): a deep, mutable copy of a property list,
 * and its stored passwords read and changed through an item, as the
 * java-keyring library does, with the keychain preference domain it sets. */
#import <Foundation/Foundation.h>
#import <Security/Security.h>
#include <stdio.h>
#include <string.h>

int main(void)
{
    @autoreleasepool {
        NSDictionary *plist = @{@"a" : @[ @"x", @{@"n" : @1} ], @"s" : @"text"};
        CFPropertyListRef copy = CFPropertyListCreateDeepCopy(NULL, (__bridge CFPropertyListRef)plist,
                                                              kCFPropertyListMutableContainersAndLeaves);
        NSMutableDictionary *m = (__bridge NSMutableDictionary *)copy;
        BOOL equal = [m isEqual:plist];
        [m setObject:@"changed" forKey:@"s"];
        [(NSMutableArray *)m[@"a"] addObject:@"y"];
        [(NSMutableString *)m[@"a"][0] appendString:@"z"];
        printf("deep copy equal %d, mutable all through %d, original untouched %d\n", equal,
               [m[@"a"] count] == 3 && [m[@"a"][0] isEqual:@"xz"],
               [plist[@"s"] isEqual:@"text"] && [plist[@"a"] count] == 2 && [plist[@"a"][0] isEqual:@"x"]);
        CFRelease(copy);
        copy = CFPropertyListCreateDeepCopy(NULL, (__bridge CFPropertyListRef)@[ @"q" ], kCFPropertyListImmutable);
        printf("immutable copy is its own: %d\n", copy != (__bridge CFPropertyListRef)plist && CFGetTypeID(copy) == CFArrayGetTypeID());
        CFRelease(copy);

        SecPreferencesDomain d = kSecPreferencesDomainSystem;
        printf("set domain %d, ", (int)SecKeychainSetPreferenceDomain(kSecPreferencesDomainUser));
        printf("get %d, domain %d\n", (int)SecKeychainGetPreferenceDomain(&d), (int)d);

        SecKeychainItemRef item = NULL;
        OSStatus st = SecKeychainAddGenericPassword(NULL, 6, "JabRef", 4, "dean", 6, "secret", &item);
        SecItemClass cls = 0;
        UInt32 len = 0;
        void *data = NULL;
        OSStatus rd = SecKeychainItemCopyContent(item, &cls, NULL, &len, &data);
        printf("added %d, content %d, class generic %d, password %.*s\n", (int)st, (int)rd,
               cls == kSecGenericPasswordItemClass, (int)len, (const char *)data);
        SecKeychainItemFreeContent(NULL, data);
        printf("modify %d\n", (int)SecKeychainItemModifyContent(item, NULL, 7, "changed"));
        data = NULL;
        SecKeychainItemCopyContent(item, NULL, NULL, &len, &data);
        printf("now %.*s\n", (int)len, (const char *)data);
        SecKeychainItemFreeContent(NULL, data);
        printf("delete %d\n", (int)SecKeychainItemDelete(item));
        CFRelease(item);
    }
    return 0;
}
