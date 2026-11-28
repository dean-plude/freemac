/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Hammerspoon's official download (1.0.0) calls in Foundation besides
 * (freemac 1.274): keys picked by a test, a data object's byte ranges,
 * forced defaults, a bookmark's resource values and replacing a file in
 * place. Written from Apple's public documentation; no Apple code was
 * read. Built without ARC. */
#import "FInternal.h"
#include <stdio.h>

/* ---- the keys whose entries pass a test ------------------------------------------------ */

@implementation NSDictionary (FerryKeysPassingTest)
- (NSSet *)keysOfEntriesWithOptions:(NSEnumerationOptions)opts passingTest:(BOOL (^)(id key, id obj, BOOL *stop))test
{
    NSMutableSet *keys = [NSMutableSet set];
    if (!test)
        return keys;
    /* the test is run in order, also for NSEnumerationConcurrent, which only allows otherwise */
    __block BOOL stop = NO;
    NSArray *all = [self allKeys];
    NSEnumerator *e = (opts & NSEnumerationReverse) ? [all reverseObjectEnumerator] : [all objectEnumerator];
    for (id key in e) {
        if (test(key, [self objectForKey:key], &stop))
            [keys addObject:key];
        if (stop)
            break;
    }
    return keys;
}
- (NSSet *)keysOfEntriesPassingTest:(BOOL (^)(id key, id obj, BOOL *stop))test
{
    return [self keysOfEntriesWithOptions:0 passingTest:test];
}
@end

/* ---- a data object's byte ranges ----------------------------------------------------------- *
 * A data object here keeps its bytes in one piece, so there is one range, the whole of it (none
 * for empty data, as on a Mac). */

@implementation NSData (FerryByteRanges)
- (void)enumerateByteRangesUsingBlock:(void (^)(const void *bytes, NSRange byteRange, BOOL *stop))block
{
    if (!block || ![self length])
        return;
    BOOL stop = NO;
    block([self bytes], NSMakeRange(0, [self length]), &stop);
}
@end

/* ---- forced defaults ---------------------------------------------------------------------- *
 * A forced default is one a managed computer's profile sets for the user. This system has no
 * managed profiles, so none is forced. */

@implementation NSUserDefaults (FerryForced)
- (BOOL)objectIsForcedForKey:(NSString *)key { return NO; }
- (BOOL)objectIsForcedForKey:(NSString *)key inDomain:(NSString *)domain { return NO; }
@end

/* ---- a bookmark's resource values ---------------------------------------------------------- *
 * Read from the file the bookmark leads to, as this system's bookmarks keep its path and not a
 * copy of its values; nil when it leads nowhere now. */

@implementation NSURL (FerryBookmarkValues)
+ (NSDictionary *)resourceValuesForKeys:(NSArray *)keys fromBookmarkData:(NSData *)data
{
    BOOL stale = NO;
    NSURL *url = [NSURL URLByResolvingBookmarkData:data options:NSURLBookmarkResolutionWithoutUI relativeToURL:nil
                               bookmarkDataIsStale:&stale error:NULL];
    return url ? [url resourceValuesForKeys:keys error:NULL] : nil;
}
@end

/* ---- replacing a file in place ------------------------------------------------------------ *
 * The new item takes the original's place by a rename, so the swap is whole at every moment;
 * the original is first moved aside to the backup name, if one is given, and the backup is
 * removed afterwards unless the caller asks to keep it. The original's attributes and the new
 * item's are not merged: the new item keeps its own (as with
 * NSFileManagerItemReplacementUsingNewMetadataOnly). */

@implementation NSFileManager (FerryReplaceItem)
- (BOOL)replaceItemAtURL:(NSURL *)original withItemAtURL:(NSURL *)replacement backupItemName:(NSString *)backup
                 options:(NSFileManagerItemReplacementOptions)options resultingItemURL:(NSURL **)result
                   error:(NSError **)error
{
    NSString *orig = [original path], *repl = [replacement path];
    if (![original isFileURL] || ![replacement isFileURL] || !orig || !repl) {
        if (error)
            *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError userInfo:nil];
        return NO;
    }
    NSString *backupPath = nil;
    if ([backup length]) {
        backupPath = [[orig stringByDeletingLastPathComponent] stringByAppendingPathComponent:backup];
        if (rename([orig fileSystemRepresentation], [backupPath fileSystemRepresentation]) != 0 && errno != ENOENT) {
            if (error)
                *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:@{NSFilePathErrorKey : orig}];
            return NO;
        }
    }
    if (rename([repl fileSystemRepresentation], [orig fileSystemRepresentation]) != 0) {
        int e = errno;
        if (backupPath) /* put the original back */
            rename([backupPath fileSystemRepresentation], [orig fileSystemRepresentation]);
        if (error)
            *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:e userInfo:@{NSFilePathErrorKey : repl}];
        return NO;
    }
    if (backupPath && !(options & NSFileManagerItemReplacementWithoutDeletingBackupItem))
        [self removeItemAtPath:backupPath error:NULL];
    if (result)
        *result = [[original retain] autorelease];
    return YES;
}
@end

/* ---- an attributed string's CF type, a map table's keys -------------------------------- */

#define FERRY_TYPE_ATTRIBUTED_STRING 0x46520018
CFTypeID CFAttributedStringGetTypeID(void) { return FERRY_TYPE_ATTRIBUTED_STRING; }
@implementation NSAttributedString (FerryCFType)
- (CFTypeID)_ferryCFTypeID { return FERRY_TYPE_ATTRIBUTED_STRING; }
@end

NSArray *NSAllMapTableKeys(NSMapTable *table) { return [[table keyEnumerator] allObjects]; }
NSArray *NSAllMapTableValues(NSMapTable *table) { return [[table objectEnumerator] allObjects]; }
