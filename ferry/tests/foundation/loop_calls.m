/* SPDX-License-Identifier: GPL-3.0-or-later
 * iCloud's key-value store as Loop uses it (freemac 1.305): kept on this
 * computer, as a Mac keeps it while signed out of iCloud, so what one run
 * writes the next run reads. run.sh runs this twice in one home. */
#import <Foundation/Foundation.h>

int main(int argc, char **argv)
{
    @autoreleasepool {
        NSUbiquitousKeyValueStore *s = [NSUbiquitousKeyValueStore defaultStore];
        printf("one store: %d\n", s == [NSUbiquitousKeyValueStore defaultStore]);
        if (argc > 1 && !strcmp(argv[1], "first")) {
            printf("empty at first: %d\n", [s objectForKey:@"radius"] == nil);
            [s setLongLong:50 forKey:@"radius"];
            [s setString:@"blue" forKey:@"accent"];
            [s setBool:YES forKey:@"radial"];
            [s setDouble:0.25 forKey:@"speed"];
            [s setObject:@"gone soon" forKey:@"temporary"];
            [s removeObjectForKey:@"temporary"];
            printf("synchronize: %d\n", [s synchronize]);
        } else {
            printf("radius %lld, accent %s, radial %d, speed %.2f, temporary %s\n", [s longLongForKey:@"radius"],
                   [[s stringForKey:@"accent"] UTF8String], [s boolForKey:@"radial"], [s doubleForKey:@"speed"],
                   [s objectForKey:@"temporary"] ? "kept" : "gone");
            printf("keys: %s\n", [[[[[s dictionaryRepresentation] allKeys] sortedArrayUsingSelector:@selector(compare:)]
                                      componentsJoinedByString:@","] UTF8String]);
            printf("missing number is 0: %d\n", [s longLongForKey:@"nothing"] == 0);
        }
    }
    return 0;
}
