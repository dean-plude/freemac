/* SearchKit (freemac 1.NEXT, BibDesk): an index kept in mutable data, documents
 * added from text and from files, ranked searches with AND, OR, NOT, wildcards
 * and phrases, removing, and the index written out and opened again. */
#import <Foundation/Foundation.h>
#include <CoreServices/CoreServices.h>
#include <stdio.h>
#include <unistd.h>

static NSString *search(SKIndexRef index, NSString *query, SKSearchOptions options)
{
    SKSearchRef s = SKSearchCreate(index, (__bridge CFStringRef)query, options);
    NSMutableArray *names = [NSMutableArray array];
    SKDocumentID ids[2];
    float scores[2];
    CFIndex found;
    Boolean more;
    do {
        /* two at a time, to take the matches in more than one go */
        more = SKSearchFindMatches(s, 2, ids, scores, 1, &found);
        SKDocumentRef docs[2];
        SKIndexCopyDocumentRefsForDocumentIDs(index, found, ids, docs);
        for (CFIndex i = 0; i < found; i++) {
            [names addObject:(__bridge NSString *)SKDocumentGetName(docs[i])];
            CFRelease(docs[i]);
        }
    } while (more);
    CFRelease(s);
    return names.count ? [names componentsJoinedByString:@","] : @"-";
}

int main(void)
{
    @autoreleasepool {
        SKLoadDefaultExtractorPlugIns();
        NSMutableData *data = [NSMutableData data];
        NSDictionary *props = @{(__bridge id)kSKMaximumTerms : @0, (__bridge id)kSKMinTermLength : @3};
        SKIndexRef index = SKIndexCreateWithMutableData((__bridge CFMutableDataRef)data, CFSTR("papers"),
                                                        kSKIndexInverted, (__bridge CFDictionaryRef)props);
        printf("made: %s, type %d, %ld documents\n", index ? "yes" : "no", (int)SKIndexGetIndexType(index),
               (long)SKIndexGetDocumentCount(index));

        NSDictionary *texts = @{
            @"knuth.tex" : @"The Art of Computer Programming: sorting and searching, searching again.",
            @"lamport.tex" : @"LaTeX, a document preparation system.",
            @"cormen.tex" : @"Introduction to Algorithms: sorting, graphs, and more sorting.",
            @"curie.tex" : @"Recherches sur les substances radioactives. Thèse présentée à la Faculté.",
        };
        for (NSString *name in [[texts allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
            NSURL *u = [NSURL fileURLWithPath:[@"/papers" stringByAppendingPathComponent:name]];
            SKDocumentRef d = SKDocumentCreateWithURL((__bridge CFURLRef)u);
            SKIndexAddDocumentWithText(index, d, (__bridge CFStringRef)texts[name], true);
            CFRelease(d);
        }
        /* a file, read for its text */
        char dir[] = "/tmp/ferry-searchkit-XXXXXX";
        mkdtemp(dir);
        NSString *path = [NSString stringWithFormat:@"%s/notes.txt", dir];
        [@"Notes on quicksort and heapsort, for sorting fast." writeToFile:path atomically:YES
                                                                  encoding:NSUTF8StringEncoding
                                                                     error:NULL];
        SKDocumentRef file = SKDocumentCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path]);
        printf("file added: %d\n", SKIndexAddDocument(index, file, NULL, true));
        SKIndexFlush(index);
        printf("documents: %ld, file state %d\n", (long)SKIndexGetDocumentCount(index),
               (int)SKIndexGetDocumentState(index, file));

        printf("sorting: %s\n", search(index, @"sorting", 0).UTF8String);
        printf("SORTING: %s\n", search(index, @"SORTING", 0).UTF8String);
        printf("sorting searching: %s\n", search(index, @"sorting searching", 0).UTF8String);
        printf("sorting searching, OR: %s\n",
               search(index, @"sorting searching", kSKSearchOptionSpaceMeansOR).UTF8String);
        printf("sorting | latex: %s\n", search(index, @"sorting | latex", 0).UTF8String);
        printf("sorting !graphs: %s\n", search(index, @"sorting !graphs", 0).UTF8String);
        printf("sort*: %s\n", search(index, @"sort*", 0).UTF8String);
        printf("*sort: %s\n", search(index, @"*sort", 0).UTF8String);
        printf("these (no accents): %s\n", search(index, @"these", 0).UTF8String);
        printf("phrase: %s\n", search(index, @"\"computer programming\"", 0).UTF8String);
        printf("too short (of): %s\n", search(index, @"of", 0).UTF8String);
        printf("(latex OR graphs) AND system: %s\n", search(index, @"(latex OR graphs) AND system", 0).UTF8String);

        SKIndexRemoveDocument(index, file);
        printf("after removing the file: %ld documents, state %d, sorting: %s\n",
               (long)SKIndexGetDocumentCount(index), (int)SKIndexGetDocumentState(index, file),
               search(index, @"sorting", 0).UTF8String);
        CFURLRef copied = SKDocumentCopyURL(file);
        printf("its URL: %s\n", [(__bridge NSURL *)copied path].lastPathComponent.UTF8String);
        CFRelease(copied);
        CFRelease(file);
        unlink(path.fileSystemRepresentation);
        rmdir(dir);

        SKIndexFlush(index);
        printf("written: %s\n", data.length > 0 ? "yes" : "no");
        CFRelease(index);

        /* opened again from the same data */
        SKIndexRef again = SKIndexOpenWithMutableData((__bridge CFMutableDataRef)data, CFSTR("papers"));
        printf("reopened: %ld documents, sorting: %s, max id %ld\n", (long)SKIndexGetDocumentCount(again),
               search(again, @"sorting", 0).UTF8String, (long)SKIndexGetMaximumDocumentID(again));
        CFRelease(again);
        NSMutableData *junk = [[@"not an index" dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
        printf("junk opens: %s\n", SKIndexOpenWithMutableData((__bridge CFMutableDataRef)junk, NULL) ? "yes" : "no");
    }
    return 0;
}
