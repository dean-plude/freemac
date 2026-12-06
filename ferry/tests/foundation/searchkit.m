/* SearchKit (freemac 1.NEXT, BibDesk): an index kept in mutable data, documents
 * added from text and from files, ranked searches with AND, OR, NOT, wildcards
 * and phrases, removing, and the index written out and opened again; terms
 * and their ids, the older searches over a group of indexes, and summaries
 * (freemac 1.371, PyObjC in Spyder). */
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
        /* terms and their ids */
        CFIndex term = SKIndexGetTermIDForTermString(again, CFSTR("sorting"));
        CFStringRef termString = SKIndexCopyTermStringForTermID(again, term);
        CFArrayRef termDocs = SKIndexCopyDocumentIDArrayForTermID(again, term);
        printf("term sorting: id found %d, back %s, in %ld documents (%ld ids), unknown %ld\n", term > 0,
               [(__bridge NSString *)termString UTF8String], (long)SKIndexGetTermDocumentCount(again, term),
               (long)CFArrayGetCount(termDocs), (long)SKIndexGetTermIDForTermString(again, CFSTR("zebra")));
        SKDocumentID first = [(__bridge NSNumber *)CFArrayGetValueAtIndex(termDocs, 0) longValue];
        CFArrayRef docTerms = SKIndexCopyTermIDArrayForDocumentID(again, first);
        printf("a document with it: has terms %d, sorting there %ld times\n", CFArrayGetCount(docTerms) > 0,
               (long)SKIndexGetDocumentTermFrequency(again, first, term));
        CFRelease(termString);
        CFRelease(termDocs);
        CFRelease(docTerms);

        /* the older searches, over a group */
        CFArrayRef indexes = CFArrayCreate(NULL, (const void **)&again, 1, &kCFTypeArrayCallBacks);
        SKSearchGroupRef group = SKSearchGroupCreate(indexes);
        CFArrayRef groupIndexes = SKSearchGroupCopyIndexes(group);
        printf("group: %ld index\n", (long)CFArrayGetCount(groupIndexes));
        CFRelease(groupIndexes);
        SKSearchType types[] = {kSKSearchRanked, kSKSearchRequiredRanked, kSKSearchBooleanRanked};
        const char *queries[] = {"sorting graphs", "sorting graphs", "sorting AND NOT graphs"};
        for (int t = 0; t < 3; t++) {
            SKSearchResultsRef results =
                SKSearchResultsCreateWithQuery(group, (__bridge CFStringRef)@(queries[t]), types[t], 10, NULL, NULL);
            CFIndex count = SKSearchResultsGetCount(results);
            SKDocumentRef docs[10];
            SKIndexRef where[10];
            float scores[10];
            CFIndex got = SKSearchResultsGetInfoInRange(results, CFRangeMake(0, count), docs, where, scores);
            NSMutableArray *names = [NSMutableArray array];
            for (CFIndex i = 0; i < got; i++)
                [names addObject:(__bridge NSString *)SKDocumentGetName(docs[i])];
            CFArrayRef matched = got ? SKSearchResultsCopyMatchingTerms(results, 1) : NULL;
            printf("type %d \"%s\": %s, first matched %ld terms\n", (int)types[t], queries[t],
                   [names componentsJoinedByString:@","].UTF8String, matched ? (long)CFArrayGetCount(matched) : 0L);
            if (matched)
                CFRelease(matched);
            CFRelease(results);
        }
        CFRelease(group);
        CFRelease(indexes);

        /* a summary */
        SKSummaryRef summary = SKSummaryCreateWithString(
            CFSTR("Sorting is old. Sorting with quicksort is fast, and sorting with heapsort is steady.\n\n"
                  "Graphs are another matter. Cats are nice."));
        CFStringRef best = SKSummaryCopySentenceSummaryString(summary, 1);
        CFStringRef para = SKSummaryCopyParagraphAtIndex(summary, 1);
        printf("summary: %ld sentences, %ld paragraphs, best \"%s\", second paragraph \"%s\"\n",
               (long)SKSummaryGetSentenceCount(summary), (long)SKSummaryGetParagraphCount(summary),
               [(__bridge NSString *)best UTF8String], [(__bridge NSString *)para UTF8String]);
        CFRelease(best);
        CFRelease(para);
        CFRelease(summary);
        CFRelease(again);
        NSMutableData *junk = [[@"not an index" dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
        printf("junk opens: %s\n", SKIndexOpenWithMutableData((__bridge CFMutableDataRef)junk, NULL) ? "yes" : "no");
    }
    return 0;
}
