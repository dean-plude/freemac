/* SPDX-License-Identifier: GPL-3.0-or-later
 * SearchKit (freemac 1.NEXT, BibDesk), written from Apple's public
 * documentation: full-text indexes of documents and ranked searches of them.
 *
 * An index keeps, for each document it holds, how often each of the
 * document's words ("terms") appears, and for each term the documents that
 * hold it. Words are found as runs of letters and digits, folded to lower
 * case without accents. The whole index is in memory; SKIndexFlush writes it,
 * as a binary property list of Ferry's own, into the mutable data or file it
 * was made with, and SKIndexOpen... reads that back (an index a Mac wrote
 * can't be opened, so apps make a fresh one, as they do for a damaged one).
 *
 * A search's query is words, with * standing for any letters at either end
 * of one, joined by AND (&), OR (|) and NOT (!), with parentheses; words side
 * by side are joined by AND, or OR with kSKSearchOptionSpaceMeansOR, and a
 * quoted phrase is its words joined by AND. Matches are ranked by how often
 * the document holds each term, weighted by how rare the term is.
 *
 * Every call on an index or search takes the index's lock: apps index on one
 * thread and search on another (BibDesk). */
#import "FInternal.h"
#include <CoreServices/SearchKit.h>
#include <math.h>

const CFStringRef kSKMinTermLength = (CFStringRef)@"kSKMinTermLength";
const CFStringRef kSKMaximumTerms = (CFStringRef)@"kSKMaximumTerms";
const CFStringRef kSKStopWords = (CFStringRef)@"kSKStopWords";
const CFStringRef kSKSubstringIndexing = (CFStringRef)@"kSKSubstringIndexing";
const CFStringRef kSKProximityIndexing = (CFStringRef)@"kSKProximityIndexing";
const CFStringRef kSKTermChars = (CFStringRef)@"kSKTermChars";
const CFStringRef kSKStartTermChars = (CFStringRef)@"kSKStartTermChars";
const CFStringRef kSKEndTermChars = (CFStringRef)@"kSKEndTermChars";
const CFStringRef kSKLanguageTypes = (CFStringRef)@"kSKLanguageTypes";

static CFStringRef (*text_extractor)(CFURLRef, CFStringRef);

void FerrySearchKitSetTextExtractor(CFStringRef (*extract)(CFURLRef url, CFStringRef mimeTypeHint))
{
    text_extractor = extract;
}

void SKLoadDefaultExtractorPlugIns(void)
{
}

/* ---- documents ------------------------------------------------------------------- */

@interface FSKDocument : NSObject {
@public
    NSURL *url;
    NSString *scheme, *name;
    FSKDocument *parent;
}
- (NSString *)key;
@end

@implementation FSKDocument
- (void)dealloc
{
    [url release];
    [scheme release];
    [name release];
    [parent release];
    [super dealloc];
}
- (NSString *)key
{
    return [url absoluteString];
}
- (BOOL)isEqual:(id)other
{
    return other == self || ([other isKindOfClass:[FSKDocument class]] && [[self key] isEqual:[other key]]);
}
- (NSUInteger)hash
{
    return [[self key] hash];
}
- (NSString *)description
{
    return [NSString stringWithFormat:@"<SKDocument %@>", [self key]];
}
@end

static FSKDocument *document_for_url(NSURL *u)
{
    if (!u)
        return nil;
    FSKDocument *d = [[FSKDocument alloc] init];
    d->url = [u retain];
    d->scheme = [([u scheme] ?: @"file") copy];
    NSString *n = [u isFileURL] ? [[u path] lastPathComponent] : [u lastPathComponent];
    d->name = [(n.length ? n : [u absoluteString]) copy];
    return d;
}

CFTypeID SKDocumentGetTypeID(void)
{
    return (CFTypeID)[FSKDocument class];
}

SKDocumentRef SKDocumentCreateWithURL(CFURLRef inURL)
{
    return (SKDocumentRef)document_for_url((NSURL *)inURL);
}

SKDocumentRef SKDocumentCreate(CFStringRef inScheme, SKDocumentRef inParent, CFStringRef inName)
{
    if (!inName)
        return NULL;
    FSKDocument *p = (FSKDocument *)inParent;
    NSString *scheme = (NSString *)inScheme ?: (p ? p->scheme : @"file");
    NSURL *u;
    if (p)
        u = [p->url URLByAppendingPathComponent:(NSString *)inName];
    else if ([scheme isEqual:@"file"])
        u = [NSURL fileURLWithPath:[@"/" stringByAppendingPathComponent:(NSString *)inName]];
    else
        u = [NSURL URLWithString:[NSString stringWithFormat:@"%@:%@", scheme,
                                  [(NSString *)inName stringByAddingPercentEncodingWithAllowedCharacters:
                                                          [NSCharacterSet URLPathAllowedCharacterSet]]]];
    FSKDocument *d = document_for_url(u);
    if (!d)
        return NULL;
    [d->scheme release];
    d->scheme = [scheme copy];
    [d->name release];
    d->name = [(NSString *)inName copy];
    d->parent = [p retain];
    return (SKDocumentRef)d;
}

CFURLRef SKDocumentCopyURL(SKDocumentRef inDocument)
{
    return inDocument ? (CFURLRef)[((FSKDocument *)inDocument)->url copy] : NULL;
}

CFStringRef SKDocumentGetName(SKDocumentRef inDocument)
{
    return inDocument ? (CFStringRef)((FSKDocument *)inDocument)->name : NULL;
}

CFStringRef SKDocumentGetSchemeName(SKDocumentRef inDocument)
{
    return inDocument ? (CFStringRef)((FSKDocument *)inDocument)->scheme : NULL;
}

SKDocumentRef SKDocumentGetParent(SKDocumentRef inDocument)
{
    FSKDocument *d = (FSKDocument *)inDocument;
    if (!d)
        return NULL;
    if (!d->parent) {
        NSURL *up = [d->url URLByDeletingLastPathComponent];
        if (up && ![[up absoluteString] isEqual:[d->url absoluteString]] && [[up path] length] > 1)
            d->parent = document_for_url(up);
    }
    return (SKDocumentRef)d->parent;
}

/* ---- words ----------------------------------------------------------------------- */

/* the text's words, folded, each with how often it appears */
static NSMutableDictionary<NSString *, NSNumber *> *count_terms(NSString *text, NSUInteger minLength,
                                                                 NSUInteger maxTerms, NSSet *stopWords)
{
    NSMutableDictionary *counts = [NSMutableDictionary dictionary];
    if (![text isKindOfClass:[NSString class]] || !text.length)
        return counts;
    NSString *folded = [[text decomposedStringWithCanonicalMapping] lowercaseString];
    NSUInteger n = folded.length;
    unichar *chars = malloc((n + 1) * sizeof(unichar));
    [folded getCharacters:chars range:NSMakeRange(0, n)];
    NSCharacterSet *word = [NSCharacterSet alphanumericCharacterSet];
    NSCharacterSet *marks = [NSCharacterSet nonBaseCharacterSet];
    unichar *buf = malloc((n + 1) * sizeof(unichar));
    NSUInteger len = 0;
    for (NSUInteger i = 0; i <= n; i++) {
        unichar c = i < n ? chars[i] : ' ';
        if (i < n && [marks characterIsMember:c])
            continue; /* accents fall away */
        if (i < n && [word characterIsMember:c]) {
            buf[len++] = c;
            continue;
        }
        if (len && len >= minLength) {
            NSString *t = [[NSString alloc] initWithCharacters:buf length:len];
            if (![stopWords containsObject:t]) {
                NSNumber *was = counts[t];
                if (was || !maxTerms || counts.count < maxTerms)
                    counts[t] = @([was integerValue] + 1);
            }
            [t release];
        }
        len = 0;
    }
    free(buf);
    free(chars);
    return counts;
}

static NSString *fold_word(NSString *w)
{
    NSDictionary *d = count_terms(w, 1, 0, nil);
    return d.count == 1 ? [[d allKeys] firstObject] : [[w lowercaseString] stringByTrimmingCharactersInSet:
                                                                          [NSCharacterSet whitespaceCharacterSet]];
}

/* ---- indexes --------------------------------------------------------------------- */

@interface FSKIndex : NSObject {
@public
    NSMutableData *data;  /* where it's kept, or */
    NSURL *file;          /* the file it's kept in */
    NSString *name;
    SKIndexType type;
    NSDictionary *properties;
    NSUInteger minLength, maxTerms;
    NSSet *stopWords;
    SKDocumentID nextID;
    CFIndex bytesBeforeFlush;
    NSMutableDictionary<NSString *, NSNumber *> *ids;            /* document's URL -> its id */
    NSMutableDictionary<NSNumber *, FSKDocument *> *documents;   /* id -> document */
    NSMutableDictionary<NSNumber *, NSDictionary *> *terms;      /* id -> term -> count */
    NSMutableDictionary<NSNumber *, NSDictionary *> *documentProperties;
    NSMutableDictionary<NSString *, NSMutableDictionary *> *postings; /* term -> id -> count */
    NSMutableArray<NSString *> *termList;                        /* term id - 1 -> term */
    NSMutableDictionary<NSString *, NSNumber *> *termIDs;        /* term -> its id, kept as long as the index */
    BOOL dirty;
}
@end

@implementation FSKIndex
- (instancetype)init
{
    if ((self = [super init])) {
        ids = [NSMutableDictionary new];
        documents = [NSMutableDictionary new];
        terms = [NSMutableDictionary new];
        documentProperties = [NSMutableDictionary new];
        postings = [NSMutableDictionary new];
        termList = [NSMutableArray new];
        termIDs = [NSMutableDictionary new];
        nextID = 1;
        minLength = 1;
        maxTerms = 2000;
    }
    return self;
}
- (void)dealloc
{
    [data release];
    [file release];
    [name release];
    [properties release];
    [stopWords release];
    [ids release];
    [documents release];
    [terms release];
    [documentProperties release];
    [postings release];
    [termList release];
    [termIDs release];
    [super dealloc];
}
- (NSString *)description
{
    return [NSString stringWithFormat:@"<SKIndex %@, %lu documents>", name ?: @"", (unsigned long)documents.count];
}
- (void)takeProperties:(NSDictionary *)props
{
    [properties release];
    properties = [props copy] ?: [NSDictionary new];
    id v = properties[(id)kSKMinTermLength];
    if ([v respondsToSelector:@selector(integerValue)] && [v integerValue] > 0)
        minLength = (NSUInteger)[v integerValue];
    v = properties[(id)kSKMaximumTerms];
    if ([v respondsToSelector:@selector(integerValue)] && [v integerValue] >= 0)
        maxTerms = (NSUInteger)[v integerValue];
    v = properties[(id)kSKStopWords];
    if ([v isKindOfClass:[NSSet class]] || [v isKindOfClass:[NSArray class]]) {
        NSMutableSet *s = [NSMutableSet set];
        for (id w in v)
            if ([w isKindOfClass:[NSString class]])
                [s addObject:fold_word(w)];
        [stopWords release];
        stopWords = [s copy];
    }
}
- (void)unpost:(NSNumber *)docID
{
    for (NSString *t in terms[docID]) {
        NSMutableDictionary *p = postings[t];
        [p removeObjectForKey:docID];
        if (!p.count)
            [postings removeObjectForKey:t];
    }
    [terms removeObjectForKey:docID];
}
- (void)post:(NSDictionary *)counts as:(NSNumber *)docID
{
    terms[docID] = counts;
    [counts enumerateKeysAndObjectsUsingBlock:^(NSString *t, NSNumber *c, BOOL *stop) {
        NSMutableDictionary *p = postings[t];
        if (!p)
            postings[t] = p = [NSMutableDictionary dictionary];
        p[docID] = c;
        [self idForTerm:t];
    }];
}
/* a term's id, given it the first time it is seen (from one) */
- (NSNumber *)idForTerm:(NSString *)t
{
    NSNumber *n = termIDs[t];
    if (!n) {
        [termList addObject:t];
        termIDs[t] = n = @(termList.count);
    }
    return n;
}
- (BOOL)addDocument:(FSKDocument *)d text:(NSString *)text replace:(BOOL)replace
{
    NSString *key = [d key];
    if (!key)
        return NO;
    NSNumber *docID = ids[key];
    if (docID && !replace)
        return NO;
    if (docID) {
        [self unpost:docID];
    } else {
        docID = @(nextID++);
        ids[key] = docID;
    }
    documents[docID] = d;
    [self post:count_terms(text, minLength, maxTerms, stopWords) as:docID];
    dirty = YES;
    return YES;
}
- (BOOL)removeDocument:(FSKDocument *)d
{
    NSNumber *docID = ids[[d key]];
    if (!docID)
        return NO;
    [self unpost:docID];
    [documents removeObjectForKey:docID];
    [documentProperties removeObjectForKey:docID];
    [ids removeObjectForKey:[d key]];
    dirty = YES;
    return YES;
}

/* the whole index as a property list, and back */
- (NSDictionary *)plist
{
    NSMutableArray *docs = [NSMutableArray array];
    for (NSNumber *docID in documents) {
        FSKDocument *d = documents[docID];
        NSMutableDictionary *e = [NSMutableDictionary dictionary];
        e[@"id"] = docID;
        e[@"url"] = [d key];
        e[@"scheme"] = d->scheme;
        e[@"name"] = d->name;
        e[@"terms"] = terms[docID] ?: @{};
        NSDictionary *props = documentProperties[docID];
        if (props && [NSPropertyListSerialization propertyList:props isValidForFormat:NSPropertyListBinaryFormat_v1_0])
            e[@"properties"] = props;
        [docs addObject:e];
    }
    NSMutableDictionary *settings = [NSMutableDictionary dictionary];
    settings[@"minLength"] = @(minLength);
    settings[@"maxTerms"] = @(maxTerms);
    if (stopWords)
        settings[@"stopWords"] = [stopWords allObjects];
    return @{
        @"type" : @(type),
        @"nextID" : @(nextID),
        @"settings" : settings,
        @"terms" : termList,
        @"documents" : docs
    };
}
- (BOOL)takePlist:(NSDictionary *)p
{
    if (![p isKindOfClass:[NSDictionary class]] || ![p[@"documents"] isKindOfClass:[NSArray class]])
        return NO;
    type = (SKIndexType)[p[@"type"] integerValue];
    nextID = MAX((SKDocumentID)[p[@"nextID"] integerValue], 1);
    NSDictionary *s = p[@"settings"];
    if ([s isKindOfClass:[NSDictionary class]]) {
        minLength = MAX((NSUInteger)[s[@"minLength"] integerValue], 1);
        maxTerms = (NSUInteger)[s[@"maxTerms"] integerValue];
        if ([s[@"stopWords"] isKindOfClass:[NSArray class]])
            stopWords = [[NSSet alloc] initWithArray:s[@"stopWords"]];
    }
    if ([p[@"terms"] isKindOfClass:[NSArray class]])
        for (id t in p[@"terms"])
            if ([t isKindOfClass:[NSString class]])
                [self idForTerm:t];
    for (NSDictionary *e in p[@"documents"]) {
        if (![e isKindOfClass:[NSDictionary class]])
            continue;
        NSURL *u = [NSURL URLWithString:e[@"url"]];
        FSKDocument *d = document_for_url(u);
        if (!d)
            continue;
        if ([e[@"name"] isKindOfClass:[NSString class]]) {
            [d->name release];
            d->name = [e[@"name"] copy];
        }
        if ([e[@"scheme"] isKindOfClass:[NSString class]]) {
            [d->scheme release];
            d->scheme = [e[@"scheme"] copy];
        }
        NSNumber *docID = @([e[@"id"] integerValue]);
        ids[[d key]] = docID;
        documents[docID] = d;
        [d release];
        NSDictionary *t = e[@"terms"];
        [self post:[t isKindOfClass:[NSDictionary class]] ? t : @{} as:docID];
        if ([e[@"properties"] isKindOfClass:[NSDictionary class]])
            documentProperties[docID] = e[@"properties"];
        if (docID.integerValue >= nextID)
            nextID = docID.integerValue + 1;
    }
    return YES;
}
/* what's kept: a dictionary of index name ("" for none) -> index */
static NSDictionary *read_store(NSData *bytes)
{
    if (!bytes.length)
        return nil;
    id root = [NSPropertyListSerialization propertyListWithData:bytes options:0 format:NULL error:NULL];
    if (![root isKindOfClass:[NSDictionary class]] || ![root[@"FerrySearchKit"] isKindOfClass:[NSDictionary class]])
        return nil;
    return root[@"FerrySearchKit"];
}
- (BOOL)flush
{
    if (!dirty)
        return YES;
    NSData *old = data ?: (file ? [NSData dataWithContentsOfURL:file] : nil);
    NSMutableDictionary *store = [NSMutableDictionary dictionaryWithDictionary:read_store(old) ?: @{}];
    store[name ?: @""] = [self plist];
    NSData *bytes = [NSPropertyListSerialization dataWithPropertyList:@{ @"FerrySearchKit" : store }
                                                               format:NSPropertyListBinaryFormat_v1_0
                                                              options:0
                                                                error:NULL];
    if (!bytes)
        return NO;
    if (data)
        [data setData:bytes];
    else if (file && ![bytes writeToURL:file atomically:YES])
        return NO;
    dirty = NO;
    return YES;
}
@end

static FSKIndex *index_from_bytes(NSData *bytes, NSString *name)
{
    NSDictionary *store = read_store(bytes);
    if (!store.count)
        return nil;
    NSDictionary *p = store[name ?: @""];
    if (!p && !name)
        p = [[store allValues] firstObject];
    FSKIndex *x = [[FSKIndex alloc] init];
    if (![x takePlist:p]) {
        [x release];
        return nil;
    }
    x->name = [name copy];
    [x takeProperties:nil];
    return x;
}

#define INDEX(ref) ((FSKIndex *)(ref))

CFTypeID SKIndexGetTypeID(void)
{
    return (CFTypeID)[FSKIndex class];
}

static FSKIndex *new_index(NSString *name, SKIndexType type, NSDictionary *props)
{
    FSKIndex *x = [[FSKIndex alloc] init];
    x->name = [name copy];
    x->type = type == kSKIndexUnknown ? kSKIndexInverted : type;
    [x takeProperties:props];
    x->dirty = YES;
    return x;
}

SKIndexRef SKIndexCreateWithMutableData(CFMutableDataRef inData, CFStringRef inIndexName, SKIndexType inIndexType,
                                        CFDictionaryRef inAnalysisProperties)
{
    if (!inData)
        return NULL;
    FSKIndex *x = new_index((NSString *)inIndexName, inIndexType, (NSDictionary *)inAnalysisProperties);
    x->data = [(NSMutableData *)inData retain];
    [x flush];
    return (SKIndexRef)x;
}

SKIndexRef SKIndexCreateWithURL(CFURLRef inURL, CFStringRef inIndexName, SKIndexType inIndexType,
                                CFDictionaryRef inAnalysisProperties)
{
    NSURL *u = (NSURL *)inURL;
    if (![u isFileURL])
        return NULL;
    /* an index of this name already in the file isn't replaced */
    NSDictionary *store = read_store([NSData dataWithContentsOfURL:u]);
    if (store[(NSString *)inIndexName ?: @""])
        return NULL;
    FSKIndex *x = new_index((NSString *)inIndexName, inIndexType, (NSDictionary *)inAnalysisProperties);
    x->file = [u retain];
    if (![x flush]) {
        [x release];
        return NULL;
    }
    return (SKIndexRef)x;
}

SKIndexRef SKIndexOpenWithMutableData(CFMutableDataRef inData, CFStringRef inIndexName)
{
    FSKIndex *x = index_from_bytes((NSData *)inData, (NSString *)inIndexName);
    if (x)
        x->data = [(NSMutableData *)inData retain];
    return (SKIndexRef)x;
}

SKIndexRef SKIndexOpenWithData(CFDataRef inData, CFStringRef inIndexName)
{
    /* read only: changes stay in memory */
    return (SKIndexRef)index_from_bytes((NSData *)inData, (NSString *)inIndexName);
}

SKIndexRef SKIndexOpenWithURL(CFURLRef inURL, CFStringRef inIndexName, Boolean inWriteAccess)
{
    NSURL *u = (NSURL *)inURL;
    if (![u isFileURL])
        return NULL;
    FSKIndex *x = index_from_bytes([NSData dataWithContentsOfURL:u], (NSString *)inIndexName);
    if (x && inWriteAccess)
        x->file = [u retain];
    return (SKIndexRef)x;
}

void SKIndexClose(SKIndexRef inIndex)
{
    [INDEX(inIndex) release];
}

Boolean SKIndexFlush(SKIndexRef inIndex)
{
    if (!inIndex)
        return false;
    @synchronized(INDEX(inIndex)) {
        return [INDEX(inIndex) flush];
    }
}

Boolean SKIndexCompact(SKIndexRef inIndex)
{
    return SKIndexFlush(inIndex);
}

SKIndexType SKIndexGetIndexType(SKIndexRef inIndex)
{
    return inIndex ? INDEX(inIndex)->type : kSKIndexUnknown;
}

CFDictionaryRef SKIndexGetAnalysisProperties(SKIndexRef inIndex)
{
    return inIndex ? (CFDictionaryRef)INDEX(inIndex)->properties : NULL;
}

CFIndex SKIndexGetDocumentCount(SKIndexRef inIndex)
{
    if (!inIndex)
        return 0;
    @synchronized(INDEX(inIndex)) {
        return (CFIndex)INDEX(inIndex)->documents.count;
    }
}

SKDocumentID SKIndexGetMaximumDocumentID(SKIndexRef inIndex)
{
    if (!inIndex)
        return 0;
    @synchronized(INDEX(inIndex)) {
        return INDEX(inIndex)->nextID - 1;
    }
}

CFIndex SKIndexGetMaximumTermID(SKIndexRef inIndex)
{
    if (!inIndex)
        return 0;
    @synchronized(INDEX(inIndex)) {
        return (CFIndex)INDEX(inIndex)->termList.count;
    }
}

void SKIndexSetMaximumBytesBeforeFlush(SKIndexRef inIndex, CFIndex inBytesForUpdate)
{
    if (inIndex)
        INDEX(inIndex)->bytesBeforeFlush = inBytesForUpdate;
}

CFIndex SKIndexGetMaximumBytesBeforeFlush(SKIndexRef inIndex)
{
    return inIndex ? INDEX(inIndex)->bytesBeforeFlush : 0;
}

Boolean SKIndexAddDocumentWithText(SKIndexRef inIndex, SKDocumentRef inDocument, CFStringRef inDocumentText,
                                   Boolean inCanReplace)
{
    if (!inIndex || !inDocument)
        return false;
    @synchronized(INDEX(inIndex)) {
        return [INDEX(inIndex) addDocument:(FSKDocument *)inDocument text:(NSString *)inDocumentText
                                   replace:inCanReplace];
    }
}

/* a file's text: what the extractor PDFKit sets reads, or the file itself
 * when it reads as text */
static NSString *document_text(NSURL *u, NSString *mime)
{
    if (text_extractor) {
        CFStringRef s = text_extractor((CFURLRef)u, (CFStringRef)mime);
        if (s)
            return [(NSString *)s autorelease];
    }
    if (![u isFileURL])
        return nil;
    NSData *bytes = [NSData dataWithContentsOfURL:u options:NSDataReadingMappedIfSafe error:NULL];
    if (!bytes)
        return nil;
    BOOL textual = [mime hasPrefix:@"text/"];
    if (!textual) {
        /* text has no NUL bytes in its first few kilobytes */
        NSUInteger probe = MIN(bytes.length, (NSUInteger)4096);
        textual = memchr(bytes.bytes, 0, probe) == NULL;
    }
    if (!textual)
        return nil;
    NSString *s = [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding];
    if (!s)
        s = [[NSString alloc] initWithData:bytes encoding:NSISOLatin1StringEncoding];
    return [s autorelease];
}

Boolean SKIndexAddDocument(SKIndexRef inIndex, SKDocumentRef inDocument, CFStringRef inMIMETypeHint,
                           Boolean inCanReplace)
{
    if (!inIndex || !inDocument)
        return false;
    @autoreleasepool {
        NSString *text = document_text(((FSKDocument *)inDocument)->url, (NSString *)inMIMETypeHint);
        /* a document with no text that can be read is still known to the index */
        return SKIndexAddDocumentWithText(inIndex, inDocument, (CFStringRef)(text ?: @""), inCanReplace);
    }
}

Boolean SKIndexRemoveDocument(SKIndexRef inIndex, SKDocumentRef inDocument)
{
    if (!inIndex || !inDocument)
        return false;
    @synchronized(INDEX(inIndex)) {
        return [INDEX(inIndex) removeDocument:(FSKDocument *)inDocument];
    }
}

/* a document moved or renamed keeps its id and its terms */
static Boolean rekey(FSKIndex *x, FSKDocument *d, FSKDocument *moved)
{
    @synchronized(x) {
        NSNumber *docID = x->ids[[d key]];
        if (!docID || !moved || x->ids[[moved key]])
            return false;
        [x->ids removeObjectForKey:[d key]];
        x->ids[[moved key]] = docID;
        x->documents[docID] = moved;
        x->dirty = YES;
        return true;
    }
}

Boolean SKIndexMoveDocument(SKIndexRef inIndex, SKDocumentRef inDocument, SKDocumentRef inNewParent)
{
    if (!inIndex || !inDocument || !inNewParent)
        return false;
    FSKDocument *d = (FSKDocument *)inDocument;
    FSKDocument *moved = (FSKDocument *)SKDocumentCreate((CFStringRef)d->scheme, inNewParent, (CFStringRef)d->name);
    Boolean ok = rekey(INDEX(inIndex), d, moved);
    [moved release];
    return ok;
}

Boolean SKIndexRenameDocument(SKIndexRef inIndex, SKDocumentRef inDocument, CFStringRef inNewName)
{
    if (!inIndex || !inDocument || !inNewName)
        return false;
    FSKDocument *d = (FSKDocument *)inDocument;
    FSKDocument *moved = (FSKDocument *)SKDocumentCreate((CFStringRef)d->scheme, SKDocumentGetParent(inDocument),
                                                         inNewName);
    Boolean ok = rekey(INDEX(inIndex), d, moved);
    [moved release];
    return ok;
}

SKDocumentIndexState SKIndexGetDocumentState(SKIndexRef inIndex, SKDocumentRef inDocument)
{
    return SKIndexGetDocumentID(inIndex, inDocument) ? kSKDocumentStateIndexed : kSKDocumentStateNotIndexed;
}

SKDocumentID SKIndexGetDocumentID(SKIndexRef inIndex, SKDocumentRef inDocument)
{
    if (!inIndex || !inDocument)
        return 0;
    @synchronized(INDEX(inIndex)) {
        return [INDEX(inIndex)->ids[[(FSKDocument *)inDocument key]] integerValue];
    }
}

SKDocumentRef SKIndexCopyDocumentForDocumentID(SKIndexRef inIndex, SKDocumentID inDocumentID)
{
    if (!inIndex)
        return NULL;
    @synchronized(INDEX(inIndex)) {
        return (SKDocumentRef)[INDEX(inIndex)->documents[@(inDocumentID)] retain];
    }
}

CFIndex SKIndexGetDocumentTermCount(SKIndexRef inIndex, SKDocumentID inDocumentID)
{
    if (!inIndex)
        return 0;
    @synchronized(INDEX(inIndex)) {
        return (CFIndex)INDEX(inIndex)->terms[@(inDocumentID)].count;
    }
}

CFDictionaryRef SKIndexCopyDocumentProperties(SKIndexRef inIndex, SKDocumentRef inDocument)
{
    SKDocumentID docID = SKIndexGetDocumentID(inIndex, inDocument);
    if (!docID)
        return NULL;
    @synchronized(INDEX(inIndex)) {
        return (CFDictionaryRef)[INDEX(inIndex)->documentProperties[@(docID)] copy];
    }
}

void SKIndexSetDocumentProperties(SKIndexRef inIndex, SKDocumentRef inDocument, CFDictionaryRef inProperties)
{
    SKDocumentID docID = SKIndexGetDocumentID(inIndex, inDocument);
    if (!docID)
        return;
    @synchronized(INDEX(inIndex)) {
        FSKIndex *x = INDEX(inIndex);
        if (inProperties)
            x->documentProperties[@(docID)] = [[(NSDictionary *)inProperties copy] autorelease];
        else
            [x->documentProperties removeObjectForKey:@(docID)];
        x->dirty = YES;
    }
}

void SKIndexCopyDocumentRefsForDocumentIDs(SKIndexRef inIndex, CFIndex inCount, SKDocumentID *inDocumentIDsArray,
                                           SKDocumentRef *outDocumentRefsArray)
{
    if (!inIndex || !inDocumentIDsArray || !outDocumentRefsArray)
        return;
    @synchronized(INDEX(inIndex)) {
        for (CFIndex i = 0; i < inCount; i++)
            outDocumentRefsArray[i] = (SKDocumentRef)[INDEX(inIndex)->documents[@(inDocumentIDsArray[i])] retain];
    }
}

void SKIndexCopyDocumentURLsForDocumentIDs(SKIndexRef inIndex, CFIndex inCount, SKDocumentID *inDocumentIDsArray,
                                           CFURLRef *outDocumentURLsArray)
{
    if (!inIndex || !inDocumentIDsArray || !outDocumentURLsArray)
        return;
    @synchronized(INDEX(inIndex)) {
        for (CFIndex i = 0; i < inCount; i++) {
            FSKDocument *d = INDEX(inIndex)->documents[@(inDocumentIDsArray[i])];
            outDocumentURLsArray[i] = d ? (CFURLRef)[d->url copy] : NULL;
        }
    }
}

void SKIndexCopyInfoForDocumentIDs(SKIndexRef inIndex, CFIndex inCount, SKDocumentID *inDocumentIDsArray,
                                   CFStringRef *outNamesArray, SKDocumentID *outParentIDsArray)
{
    if (!inIndex || !inDocumentIDsArray)
        return;
    @synchronized(INDEX(inIndex)) {
        FSKIndex *x = INDEX(inIndex);
        for (CFIndex i = 0; i < inCount; i++) {
            FSKDocument *d = x->documents[@(inDocumentIDsArray[i])];
            if (outNamesArray)
                outNamesArray[i] = d ? (CFStringRef)[d->name copy] : NULL;
            if (outParentIDsArray) {
                FSKDocument *p = d ? (FSKDocument *)SKDocumentGetParent((SKDocumentRef)d) : nil;
                outParentIDsArray[i] = p ? [x->ids[[p key]] integerValue] : 0;
            }
        }
    }
}

/* ---- walking the documents ------------------------------------------------------- */

@interface FSKIterator : NSObject {
@public
    NSArray *left;
    NSUInteger next;
}
@end
@implementation FSKIterator
- (void)dealloc
{
    [left release];
    [super dealloc];
}
@end

CFTypeID SKIndexDocumentIteratorGetTypeID(void)
{
    return (CFTypeID)[FSKIterator class];
}

SKIndexDocumentIteratorRef SKIndexDocumentIteratorCreate(SKIndexRef inIndex, SKDocumentRef inParentDocument)
{
    if (!inIndex)
        return NULL;
    NSMutableArray *found = [NSMutableArray array];
    @synchronized(INDEX(inIndex)) {
        FSKIndex *x = INDEX(inIndex);
        NSArray *sorted = [[x->documents allKeys] sortedArrayUsingSelector:@selector(compare:)];
        for (NSNumber *docID in sorted) {
            FSKDocument *d = x->documents[docID];
            if (!inParentDocument || [(id)SKDocumentGetParent((SKDocumentRef)d) isEqual:(id)inParentDocument])
                [found addObject:d];
        }
    }
    FSKIterator *it = [[FSKIterator alloc] init];
    it->left = [found copy];
    return (SKIndexDocumentIteratorRef)it;
}

SKDocumentRef SKIndexDocumentIteratorCopyNext(SKIndexDocumentIteratorRef inIterator)
{
    FSKIterator *it = (FSKIterator *)inIterator;
    if (!it || it->next >= it->left.count)
        return NULL;
    return (SKDocumentRef)[it->left[it->next++] retain];
}

/* ---- searches -------------------------------------------------------------------- */

/* The query, read by recursive descent into the documents it matches, each
 * with its score: OR is lowest, then AND (written or between neighbours),
 * then NOT, then a term or a parenthesized query. */
typedef struct {
    NSArray<NSString *> *tokens;
    NSUInteger at;
    FSKIndex *index;
    BOOL spaceMeansOR;
} query_reader;

static NSArray<NSString *> *query_tokens(NSString *q)
{
    NSMutableArray *out = [NSMutableArray array];
    NSUInteger n = q.length, i = 0;
    NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    while (i < n) {
        unichar c = [q characterAtIndex:i];
        if ([space characterIsMember:c]) {
            i++;
        } else if (c == '(' || c == ')' || c == '&' || c == '|' || c == '!') {
            [out addObject:[NSString stringWithCharacters:&c length:1]];
            i++;
        } else if (c == '"') {
            /* a phrase: its words, each one joined to the next by AND */
            NSUInteger end = i + 1;
            while (end < n && [q characterAtIndex:end] != '"')
                end++;
            NSString *phrase = [q substringWithRange:NSMakeRange(i + 1, end - i - 1)];
            NSArray *words = [phrase componentsSeparatedByCharactersInSet:space];
            BOOL first = YES;
            [out addObject:@"("];
            for (NSString *w in words) {
                if (!w.length)
                    continue;
                if (!first)
                    [out addObject:@"&"];
                [out addObject:w];
                first = NO;
            }
            if (first)
                [out removeLastObject];
            else
                [out addObject:@")"];
            i = end + 1;
        } else {
            NSUInteger end = i;
            while (end < n) {
                unichar e = [q characterAtIndex:end];
                if ([space characterIsMember:e] || e == '(' || e == ')' || e == '&' || e == '|' || e == '!' ||
                    e == '"')
                    break;
                end++;
            }
            NSString *w = [q substringWithRange:NSMakeRange(i, end - i)];
            if ([w isEqual:@"AND"])
                w = @"&";
            else if ([w isEqual:@"OR"])
                w = @"|";
            else if ([w isEqual:@"NOT"])
                w = @"!";
            [out addObject:w];
            i = end;
        }
    }
    return out;
}

static NSMutableDictionary *read_or(query_reader *r);

static BOOL is_operator(NSString *t)
{
    return [t isEqual:@"&"] || [t isEqual:@"|"] || [t isEqual:@"!"] || [t isEqual:@"("] || [t isEqual:@")"];
}

/* the documents holding a term (with * at either end standing for any
 * letters), scored by how often, weighted by how rare the term is */
static NSMutableDictionary *term_matches(query_reader *r, NSString *raw)
{
    NSMutableDictionary *scores = [NSMutableDictionary dictionary];
    BOOL starts = [raw hasPrefix:@"*"], ends = [raw hasSuffix:@"*"] && raw.length > 1;
    NSString *core = [raw stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"*"]];
    if (!core.length)
        return scores;
    core = fold_word(core);
    double total = (double)MAX(r->index->documents.count, (NSUInteger)1);
    void (^add)(NSDictionary *) = ^(NSDictionary *posting) {
        double idf = log(1.0 + total / (double)MAX(posting.count, (NSUInteger)1));
        [posting enumerateKeysAndObjectsUsingBlock:^(NSNumber *docID, NSNumber *count, BOOL *stop) {
            scores[docID] = @([scores[docID] doubleValue] + [count doubleValue] * idf);
        }];
    };
    if (!starts && !ends) {
        NSDictionary *p = r->index->postings[core];
        if (p)
            add(p);
        return scores;
    }
    [r->index->postings enumerateKeysAndObjectsUsingBlock:^(NSString *t, NSDictionary *p, BOOL *stop) {
        BOOL match;
        if (starts && ends)
            match = [t rangeOfString:core].location != NSNotFound;
        else if (starts)
            match = [t hasSuffix:core];
        else
            match = [t hasPrefix:core];
        if (match)
            add(p);
    }];
    return scores;
}

static NSMutableDictionary *read_primary(query_reader *r)
{
    if (r->at >= r->tokens.count)
        return [NSMutableDictionary dictionary];
    NSString *t = r->tokens[r->at];
    if ([t isEqual:@"("]) {
        r->at++;
        NSMutableDictionary *inside = read_or(r);
        if (r->at < r->tokens.count && [r->tokens[r->at] isEqual:@")"])
            r->at++;
        return inside;
    }
    if (is_operator(t)) {
        r->at++; /* stray: skipped */
        return [NSMutableDictionary dictionary];
    }
    r->at++;
    return term_matches(r, t);
}

static NSMutableDictionary *read_not(query_reader *r)
{
    if (r->at < r->tokens.count && [r->tokens[r->at] isEqual:@"!"]) {
        r->at++;
        NSMutableDictionary *excluded = read_not(r);
        NSMutableDictionary *all = [NSMutableDictionary dictionary];
        for (NSNumber *docID in r->index->documents)
            if (!excluded[docID])
                all[docID] = @0.0;
        return all;
    }
    return read_primary(r);
}

static BOOL starts_operand(query_reader *r)
{
    if (r->at >= r->tokens.count)
        return NO;
    NSString *t = r->tokens[r->at];
    return !is_operator(t) || [t isEqual:@"("] || [t isEqual:@"!"];
}

static NSMutableDictionary *intersect(NSMutableDictionary *a, NSMutableDictionary *b)
{
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    [a enumerateKeysAndObjectsUsingBlock:^(NSNumber *docID, NSNumber *s, BOOL *stop) {
        NSNumber *other = b[docID];
        if (other)
            out[docID] = @([s doubleValue] + [other doubleValue]);
    }];
    return out;
}

static void unite(NSMutableDictionary *a, NSDictionary *b)
{
    [b enumerateKeysAndObjectsUsingBlock:^(NSNumber *docID, NSNumber *s, BOOL *stop) {
        a[docID] = @([a[docID] doubleValue] + [s doubleValue]);
    }];
}

static NSMutableDictionary *read_and(query_reader *r)
{
    NSMutableDictionary *acc = read_not(r);
    for (;;) {
        if (r->at < r->tokens.count && [r->tokens[r->at] isEqual:@"&"]) {
            r->at++;
            acc = intersect(acc, read_not(r));
        } else if (starts_operand(r)) {
            /* neighbours: AND, or OR when spaces mean OR */
            NSMutableDictionary *next = read_not(r);
            if (r->spaceMeansOR)
                unite(acc, next);
            else
                acc = intersect(acc, next);
        } else {
            return acc;
        }
    }
}

static NSMutableDictionary *read_or(query_reader *r)
{
    NSMutableDictionary *acc = read_and(r);
    while (r->at < r->tokens.count && [r->tokens[r->at] isEqual:@"|"]) {
        r->at++;
        unite(acc, read_and(r));
    }
    return acc;
}

@interface FSKSearch : NSObject {
@public
    FSKIndex *index;
    NSString *query;
    SKSearchOptions options;
    NSArray<NSNumber *> *found; /* ids, best first */
    NSDictionary *scores;
    NSUInteger next;
    BOOL cancelled;
}
@end

@implementation FSKSearch
- (void)dealloc
{
    [index release];
    [query release];
    [found release];
    [scores release];
    [super dealloc];
}
- (void)run
{
    @synchronized(index) {
        query_reader r = { query_tokens(query), 0, index, (options & kSKSearchOptionSpaceMeansOR) != 0 };
        NSMutableDictionary *s = read_or(&r);
        scores = [s copy];
        found = [[[s allKeys] sortedArrayUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
            double x = [s[a] doubleValue], y = [s[b] doubleValue];
            if (x != y)
                return x > y ? NSOrderedAscending : NSOrderedDescending;
            return [a compare:b];
        }] retain];
    }
}
@end

CFTypeID SKSearchGetTypeID(void)
{
    return (CFTypeID)[FSKSearch class];
}

SKSearchRef SKSearchCreate(SKIndexRef inIndex, CFStringRef inQuery, SKSearchOptions inSearchOptions)
{
    if (!inIndex || !inQuery)
        return NULL;
    FSKSearch *s = [[FSKSearch alloc] init];
    s->index = [INDEX(inIndex) retain];
    s->query = [(NSString *)inQuery copy];
    s->options = inSearchOptions;
    return (SKSearchRef)s;
}

void SKSearchCancel(SKSearchRef inSearch)
{
    if (inSearch)
        ((FSKSearch *)inSearch)->cancelled = YES;
}

Boolean SKSearchFindMatches(SKSearchRef inSearch, CFIndex inMaximumCount, SKDocumentID *outDocumentIDsArray,
                            float *outScoresArray, CFTimeInterval maximumTime, CFIndex *outFoundCount)
{
    FSKSearch *s = (FSKSearch *)inSearch;
    if (outFoundCount)
        *outFoundCount = 0;
    if (!s || s->cancelled)
        return false;
    @autoreleasepool {
        if (!s->found)
            [s run];
    }
    CFIndex n = 0;
    while (n < inMaximumCount && s->next < s->found.count) {
        NSNumber *docID = s->found[s->next++];
        if (outDocumentIDsArray)
            outDocumentIDsArray[n] = docID.integerValue;
        if (outScoresArray)
            outScoresArray[n] = (s->options & kSKSearchOptionNoRelevanceScores) ? 0.0f
                                                                                 : (float)[s->scores[docID] doubleValue];
        n++;
    }
    if (outFoundCount)
        *outFoundCount = n;
    return s->next < s->found.count;
}

/* ---- terms ------------------------------------------------------------------------- */

CFIndex SKIndexGetTermIDForTermString(SKIndexRef inIndex, CFStringRef inTermString)
{
    if (!inIndex || !inTermString)
        return 0;
    @synchronized(INDEX(inIndex)) {
        FSKIndex *x = INDEX(inIndex);
        NSString *t = fold_word((NSString *)inTermString);
        return x->postings[t] ? [x->termIDs[t] integerValue] : 0;
    }
}

static NSString *term_for_id(FSKIndex *x, CFIndex termID)
{
    return termID >= 1 && (NSUInteger)termID <= x->termList.count ? x->termList[termID - 1] : nil;
}

CFStringRef SKIndexCopyTermStringForTermID(SKIndexRef inIndex, CFIndex inTermID)
{
    if (!inIndex)
        return NULL;
    @synchronized(INDEX(inIndex)) {
        return (CFStringRef)[term_for_id(INDEX(inIndex), inTermID) copy];
    }
}

CFIndex SKIndexGetTermDocumentCount(SKIndexRef inIndex, CFIndex inTermID)
{
    if (!inIndex)
        return 0;
    @synchronized(INDEX(inIndex)) {
        FSKIndex *x = INDEX(inIndex);
        NSString *t = term_for_id(x, inTermID);
        return t ? (CFIndex)x->postings[t].count : 0;
    }
}

CFArrayRef SKIndexCopyDocumentIDArrayForTermID(SKIndexRef inIndex, CFIndex inTermID)
{
    if (!inIndex)
        return NULL;
    @synchronized(INDEX(inIndex)) {
        FSKIndex *x = INDEX(inIndex);
        NSString *t = term_for_id(x, inTermID);
        if (!t || !x->postings[t])
            return NULL;
        return (CFArrayRef)[[[x->postings[t] allKeys] sortedArrayUsingSelector:@selector(compare:)] copy];
    }
}

CFArrayRef SKIndexCopyTermIDArrayForDocumentID(SKIndexRef inIndex, SKDocumentID inDocumentID)
{
    if (!inIndex)
        return NULL;
    @synchronized(INDEX(inIndex)) {
        FSKIndex *x = INDEX(inIndex);
        NSDictionary *counts = x->terms[@(inDocumentID)];
        if (!counts)
            return NULL;
        NSMutableArray *ids = [NSMutableArray array];
        for (NSString *t in counts)
            [ids addObject:[x idForTerm:t]];
        return (CFArrayRef)[[ids sortedArrayUsingSelector:@selector(compare:)] copy];
    }
}

CFIndex SKIndexGetDocumentTermFrequency(SKIndexRef inIndex, SKDocumentID inDocumentID, CFIndex inTermID)
{
    if (!inIndex)
        return 0;
    @synchronized(INDEX(inIndex)) {
        FSKIndex *x = INDEX(inIndex);
        NSString *t = term_for_id(x, inTermID);
        return t ? [x->terms[@(inDocumentID)][t] integerValue] : 0;
    }
}

/* ---- search groups and their results (the older way to search) -------------------- */

@interface FSKSearchGroup : NSObject {
@public
    NSArray *indexes;
}
@end
@implementation FSKSearchGroup
- (void)dealloc
{
    [indexes release];
    [super dealloc];
}
@end

CFTypeID SKSearchGroupGetTypeID(void)
{
    return (CFTypeID)[FSKSearchGroup class];
}

SKSearchGroupRef SKSearchGroupCreate(CFArrayRef inArrayOfInIndexes)
{
    FSKSearchGroup *g = [[FSKSearchGroup alloc] init];
    NSMutableArray *found = [NSMutableArray array];
    for (id x in (NSArray *)inArrayOfInIndexes)
        if ([x isKindOfClass:[FSKIndex class]])
            [found addObject:x];
    g->indexes = [found copy];
    return (SKSearchGroupRef)g;
}

CFArrayRef SKSearchGroupCopyIndexes(SKSearchGroupRef inSearchGroup)
{
    return inSearchGroup ? (CFArrayRef)[((FSKSearchGroup *)inSearchGroup)->indexes copy] : NULL;
}

/* one hit: a document of one of the group's indexes, with its score */
@interface FSKHit : NSObject {
@public
    FSKIndex *index;
    FSKDocument *document;
    NSNumber *documentID;
    float score;
}
@end
@implementation FSKHit
- (void)dealloc
{
    [index release];
    [document release];
    [documentID release];
    [super dealloc];
}
@end

@interface FSKSearchResults : NSObject {
@public
    NSArray<FSKHit *> *hits; /* best first */
    NSArray<NSString *> *words; /* the query's words, for the terms each hit matched */
}
@end
@implementation FSKSearchResults
- (void)dealloc
{
    [hits release];
    [words release];
    [super dealloc];
}
@end

CFTypeID SKSearchResultsGetTypeID(void)
{
    return (CFTypeID)[FSKSearchResults class];
}

/* the hits of a group's indexes, scored by score(index), best first, the
 * filter asked about each one, and no more than the most asked for */
static FSKSearchResults *gather(FSKSearchGroup *g, CFIndex maxCount, void *context,
                                SKSearchResultsFilterCallBack filter,
                                NSDictionary * (^score)(FSKIndex *x))
{
    NSMutableArray *hits = [NSMutableArray array];
    for (FSKIndex *x in g->indexes) {
        NSDictionary *scores;
        @synchronized(x) {
            scores = score(x);
        }
        [scores enumerateKeysAndObjectsUsingBlock:^(NSNumber *docID, NSNumber *s, BOOL *stop) {
            FSKDocument *d;
            @synchronized(x) {
                d = x->documents[docID];
            }
            if (!d)
                return;
            FSKHit *h = [[FSKHit alloc] init];
            h->index = [x retain];
            h->document = [d retain];
            h->documentID = [docID retain];
            h->score = [s floatValue];
            [hits addObject:h];
            [h release];
        }];
    }
    [hits sortUsingComparator:^NSComparisonResult(FSKHit *a, FSKHit *b) {
        if (a->score != b->score)
            return a->score > b->score ? NSOrderedAscending : NSOrderedDescending;
        return [a->documentID compare:b->documentID];
    }];
    NSMutableArray *kept = [NSMutableArray array];
    for (FSKHit *h in hits) {
        if (maxCount > 0 && (CFIndex)kept.count >= maxCount)
            break;
        if (filter && !filter((SKIndexRef)h->index, (SKDocumentRef)h->document, context))
            continue;
        [kept addObject:h];
    }
    FSKSearchResults *r = [[FSKSearchResults alloc] init];
    r->hits = [kept copy];
    return r;
}

static NSDictionary *run_query(FSKIndex *x, NSArray *tokens, BOOL spaceMeansOR)
{
    query_reader r = { tokens, 0, x, spaceMeansOR };
    return read_or(&r);
}

SKSearchResultsRef SKSearchResultsCreateWithQuery(SKSearchGroupRef inSearchGroup, CFStringRef inQuery,
                                                  SKSearchType inSearchType, CFIndex inMaxFoundDocuments,
                                                  void *inContext, SKSearchResultsFilterCallBack inFilterCallBack)
{
    if (!inSearchGroup || !inQuery)
        return NULL;
    @autoreleasepool {
        NSArray *tokens = query_tokens((NSString *)inQuery);
        NSMutableArray *words = [NSMutableArray array];
        for (NSString *t in tokens)
            if (!is_operator(t))
                [words addObject:t];
        /* ranked: any of the words; required: all of them; boolean: the
         * query's own operators, words side by side needing each other;
         * prioritized: any of them, those holding all of them first */
        FSKSearchResults *r = gather(
            (FSKSearchGroup *)inSearchGroup, inMaxFoundDocuments, inContext, inFilterCallBack,
            ^NSDictionary *(FSKIndex *x) {
                switch (inSearchType) {
                case kSKSearchRequiredRanked:
                case kSKSearchBooleanRanked:
                    return run_query(x, tokens, NO);
                case kSKSearchPrioritizedRanked: {
                    NSMutableDictionary *any = [[run_query(x, tokens, YES) mutableCopy] autorelease];
                    NSDictionary *all = run_query(x, tokens, NO);
                    double top = 0;
                    for (NSNumber *s in [any allValues])
                        top = MAX(top, [s doubleValue]);
                    for (NSNumber *docID in all)
                        any[docID] = @([any[docID] doubleValue] + top + 1);
                    return any;
                }
                default:
                    return run_query(x, tokens, YES);
                }
            });
        r->words = [words copy];
        return (SKSearchResultsRef)r;
    }
}

SKSearchResultsRef SKSearchResultsCreateWithDocuments(SKSearchGroupRef inSearchGroup, CFArrayRef inExampleDocuments,
                                                      CFIndex inMaxFoundDocuments, void *inContext,
                                                      SKSearchResultsFilterCallBack inFilterCallBack)
{
    if (!inSearchGroup || !inExampleDocuments)
        return NULL;
    @autoreleasepool {
        NSArray *examples = (NSArray *)inExampleDocuments;
        /* documents like the examples: each scored by the terms it shares
         * with them, as often as the examples hold each, weighted by how
         * rare the term is; the examples themselves aren't among them */
        FSKSearchResults *r = gather(
            (FSKSearchGroup *)inSearchGroup, inMaxFoundDocuments, inContext, inFilterCallBack,
            ^NSDictionary *(FSKIndex *x) {
                NSMutableDictionary *wanted = [NSMutableDictionary dictionary];
                NSMutableSet *own = [NSMutableSet set];
                for (FSKDocument *d in examples) {
                    NSNumber *docID = [d isKindOfClass:[FSKDocument class]] ? x->ids[[d key]] : nil;
                    if (!docID)
                        continue;
                    [own addObject:docID];
                    [x->terms[docID] enumerateKeysAndObjectsUsingBlock:^(NSString *t, NSNumber *c, BOOL *stop) {
                        wanted[t] = @([wanted[t] doubleValue] + [c doubleValue]);
                    }];
                }
                double total = (double)MAX(x->documents.count, (NSUInteger)1);
                NSMutableDictionary *scores = [NSMutableDictionary dictionary];
                [wanted enumerateKeysAndObjectsUsingBlock:^(NSString *t, NSNumber *weight, BOOL *stop) {
                    NSDictionary *posting = x->postings[t];
                    double idf = log(1.0 + total / (double)MAX(posting.count, (NSUInteger)1));
                    [posting enumerateKeysAndObjectsUsingBlock:^(NSNumber *docID, NSNumber *c, BOOL *stop2) {
                        if (![own containsObject:docID])
                            scores[docID] = @([scores[docID] doubleValue] + [c doubleValue] * [weight doubleValue] * idf);
                    }];
                }];
                return scores;
            });
        return (SKSearchResultsRef)r;
    }
}

CFIndex SKSearchResultsGetCount(SKSearchResultsRef inSearchResults)
{
    return inSearchResults ? (CFIndex)((FSKSearchResults *)inSearchResults)->hits.count : 0;
}

CFIndex SKSearchResultsGetInfoInRange(SKSearchResultsRef inSearchResults, CFRange inRange,
                                      SKDocumentRef *outDocumentsArray, SKIndexRef *outIndexesArray,
                                      float *outScoresArray)
{
    FSKSearchResults *r = (FSKSearchResults *)inSearchResults;
    if (!r || inRange.location < 0 || inRange.length <= 0)
        return 0;
    CFIndex n = 0;
    for (CFIndex i = inRange.location; i < inRange.location + inRange.length && (NSUInteger)i < r->hits.count; i++) {
        FSKHit *h = r->hits[i];
        if (outDocumentsArray)
            outDocumentsArray[n] = (SKDocumentRef)h->document;
        if (outIndexesArray)
            outIndexesArray[n] = (SKIndexRef)h->index;
        if (outScoresArray)
            outScoresArray[n] = h->score;
        n++;
    }
    return n;
}

/* the ids of the query's terms that a hit (counted from one) holds */
CFArrayRef SKSearchResultsCopyMatchingTerms(SKSearchResultsRef inSearchResults, CFIndex inItem)
{
    FSKSearchResults *r = (FSKSearchResults *)inSearchResults;
    if (!r || inItem < 1 || (NSUInteger)inItem > r->hits.count)
        return NULL;
    FSKHit *h = r->hits[inItem - 1];
    NSMutableArray *ids = [NSMutableArray array];
    @synchronized(h->index) {
        FSKIndex *x = h->index;
        NSDictionary *held = x->terms[h->documentID];
        NSCharacterSet *star = [NSCharacterSet characterSetWithCharactersInString:@"*"];
        for (NSString *w in r->words) {
            BOOL starts = [w hasPrefix:@"*"], ends = [w hasSuffix:@"*"] && w.length > 1;
            NSString *core = fold_word([w stringByTrimmingCharactersInSet:star]);
            if (!core.length)
                continue;
            for (NSString *t in held) {
                BOOL match = starts && ends ? [t rangeOfString:core].location != NSNotFound
                             : starts       ? [t hasSuffix:core]
                             : ends         ? [t hasPrefix:core]
                                            : [t isEqual:core];
                NSNumber *termID = match ? x->termIDs[t] : nil;
                if (termID && ![ids containsObject:termID])
                    [ids addObject:termID];
            }
        }
    }
    return (CFArrayRef)[[ids sortedArrayUsingSelector:@selector(compare:)] copy];
}

/* ---- summaries --------------------------------------------------------------------- */

/* A text's sentences and paragraphs, each ranked by how much it holds of
 * the words the whole text uses most (short common words aside), so that the
 * best few tell what the text is about. */
@interface FSKSummary : NSObject {
@public
    NSArray<NSString *> *sentences, *paragraphs;
    NSArray<NSNumber *> *sentenceParagraph;  /* the paragraph of each sentence */
    NSArray<NSNumber *> *sentenceOrder;      /* sentence indexes, best first */
    NSArray<NSNumber *> *paragraphOrder;     /* paragraph indexes, best first */
}
@end
@implementation FSKSummary
- (void)dealloc
{
    [sentences release];
    [paragraphs release];
    [sentenceParagraph release];
    [sentenceOrder release];
    [paragraphOrder release];
    [super dealloc];
}
@end

CFTypeID SKSummaryGetTypeID(void)
{
    return (CFTypeID)[FSKSummary class];
}

/* a paragraph's sentences: each ends at . ! or ? (with any closing quotes
 * or brackets) followed by a space, or at the paragraph's end */
static NSArray<NSString *> *split_sentences(NSString *p)
{
    NSMutableArray *out = [NSMutableArray array];
    NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    NSUInteger n = p.length, start = 0;
    for (NSUInteger i = 0; i < n; i++) {
        unichar c = [p characterAtIndex:i];
        if (c != '.' && c != '!' && c != '?')
            continue;
        NSUInteger end = i + 1;
        while (end < n && strchr("\"')]", [p characterAtIndex:end]) && [p characterAtIndex:end] < 128)
            end++;
        if (end < n && ![space characterIsMember:[p characterAtIndex:end]])
            continue;
        NSString *s = [[p substringWithRange:NSMakeRange(start, end - start)] stringByTrimmingCharactersInSet:space];
        if (s.length)
            [out addObject:s];
        start = end;
        i = end;
    }
    NSString *rest = [[p substringFromIndex:MIN(start, n)] stringByTrimmingCharactersInSet:space];
    if (rest.length)
        [out addObject:rest];
    return out;
}

static NSArray<NSNumber *> *best_first(NSArray<NSNumber *> *scores)
{
    NSMutableArray *order = [NSMutableArray array];
    for (NSUInteger i = 0; i < scores.count; i++)
        [order addObject:@(i)];
    [order sortUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
        double x = [scores[a.unsignedIntegerValue] doubleValue], y = [scores[b.unsignedIntegerValue] doubleValue];
        if (x != y)
            return x > y ? NSOrderedAscending : NSOrderedDescending;
        return [a compare:b];
    }];
    return order;
}

SKSummaryRef SKSummaryCreateWithString(CFStringRef inString)
{
    if (!inString)
        return NULL;
    FSKSummary *s = [[FSKSummary alloc] init];
    @autoreleasepool {
        NSString *text = [(NSString *)inString stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
        NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];
        NSMutableArray *paras = [NSMutableArray array], *sents = [NSMutableArray array], *owner = [NSMutableArray array];
        for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
            NSString *p = [line stringByTrimmingCharactersInSet:space];
            if (!p.length)
                continue;
            for (NSString *sentence in split_sentences(p)) {
                [sents addObject:sentence];
                [owner addObject:@(paras.count)];
            }
            [paras addObject:p];
        }
        /* how often the text uses each word of four letters or more */
        NSDictionary *counts = count_terms(text, 4, 0, nil);
        NSMutableArray *sentenceScores = [NSMutableArray array];
        NSMutableArray *paragraphScores = [NSMutableArray array];
        for (NSUInteger i = 0; i < paras.count; i++)
            [paragraphScores addObject:@0.0];
        for (NSUInteger i = 0; i < sents.count; i++) {
            NSDictionary *own = count_terms(sents[i], 4, 0, nil);
            __block double score = 0;
            __block NSUInteger words = 0;
            [own enumerateKeysAndObjectsUsingBlock:^(NSString *t, NSNumber *c, BOOL *stop) {
                words += [c unsignedIntegerValue];
                if ([counts[t] integerValue] > 1)
                    score += [c doubleValue] * ([counts[t] doubleValue] - 1);
            }];
            /* long sentences don't win by length alone */
            score = words ? score / sqrt((double)words) : 0;
            [sentenceScores addObject:@(score)];
            NSUInteger p = [owner[i] unsignedIntegerValue];
            paragraphScores[p] = @([paragraphScores[p] doubleValue] + score);
        }
        s->sentences = [sents copy];
        s->paragraphs = [paras copy];
        s->sentenceParagraph = [owner copy];
        s->sentenceOrder = [best_first(sentenceScores) retain];
        s->paragraphOrder = [best_first(paragraphScores) retain];
    }
    return (SKSummaryRef)s;
}

#define SUMMARY(ref) ((FSKSummary *)(ref))

CFIndex SKSummaryGetSentenceCount(SKSummaryRef summary)
{
    return summary ? (CFIndex)SUMMARY(summary)->sentences.count : 0;
}

CFIndex SKSummaryGetParagraphCount(SKSummaryRef summary)
{
    return summary ? (CFIndex)SUMMARY(summary)->paragraphs.count : 0;
}

CFStringRef SKSummaryCopySentenceAtIndex(SKSummaryRef summary, CFIndex i)
{
    if (!summary || i < 0 || (NSUInteger)i >= SUMMARY(summary)->sentences.count)
        return NULL;
    return (CFStringRef)[SUMMARY(summary)->sentences[i] copy];
}

CFStringRef SKSummaryCopyParagraphAtIndex(SKSummaryRef summary, CFIndex i)
{
    if (!summary || i < 0 || (NSUInteger)i >= SUMMARY(summary)->paragraphs.count)
        return NULL;
    return (CFStringRef)[SUMMARY(summary)->paragraphs[i] copy];
}

/* the best n of an order, put back in the text's own order */
static NSArray<NSNumber *> *chosen(NSArray<NSNumber *> *order, CFIndex n)
{
    if (n <= 0)
        return @[];
    NSArray *best = [order subarrayWithRange:NSMakeRange(0, MIN((NSUInteger)n, order.count))];
    return [best sortedArrayUsingSelector:@selector(compare:)];
}

CFStringRef SKSummaryCopySentenceSummaryString(SKSummaryRef summary, CFIndex numSentences)
{
    if (!summary)
        return NULL;
    FSKSummary *s = SUMMARY(summary);
    NSMutableString *out = [[NSMutableString alloc] init];
    NSNumber *lastParagraph = nil;
    for (NSNumber *i in chosen(s->sentenceOrder, numSentences)) {
        NSNumber *p = s->sentenceParagraph[i.unsignedIntegerValue];
        if (out.length)
            [out appendString:[p isEqual:lastParagraph] ? @" " : @"\n"];
        [out appendString:s->sentences[i.unsignedIntegerValue]];
        lastParagraph = p;
    }
    return (CFStringRef)out;
}

CFStringRef SKSummaryCopyParagraphSummaryString(SKSummaryRef summary, CFIndex numParagraphs)
{
    if (!summary)
        return NULL;
    FSKSummary *s = SUMMARY(summary);
    NSMutableArray *parts = [NSMutableArray array];
    for (NSNumber *i in chosen(s->paragraphOrder, numParagraphs))
        [parts addObject:s->paragraphs[i.unsignedIntegerValue]];
    return (CFStringRef)[[parts componentsJoinedByString:@"\n"] copy];
}

CFIndex SKSummaryGetSentenceSummaryInfo(SKSummaryRef summary, CFIndex numSentencesInSummary,
                                        CFIndex *outRankOrderOfSentences, CFIndex *outSentenceIndexOfSentences,
                                        CFIndex *outParagraphIndexOfSentences)
{
    if (!summary)
        return 0;
    FSKSummary *s = SUMMARY(summary);
    NSArray *picked = chosen(s->sentenceOrder, numSentencesInSummary);
    CFIndex n = 0;
    for (NSNumber *i in picked) {
        if (outRankOrderOfSentences)
            outRankOrderOfSentences[n] = (CFIndex)[s->sentenceOrder indexOfObject:i] + 1;
        if (outSentenceIndexOfSentences)
            outSentenceIndexOfSentences[n] = i.integerValue;
        if (outParagraphIndexOfSentences)
            outParagraphIndexOfSentences[n] = [s->sentenceParagraph[i.unsignedIntegerValue] integerValue];
        n++;
    }
    return n;
}

CFIndex SKSummaryGetParagraphSummaryInfo(SKSummaryRef summary, CFIndex numParagraphsInSummary,
                                         CFIndex *outRankOrderOfParagraphs, CFIndex *outParagraphIndexOfParagraphs)
{
    if (!summary)
        return 0;
    FSKSummary *s = SUMMARY(summary);
    CFIndex n = 0;
    for (NSNumber *i in chosen(s->paragraphOrder, numParagraphsInSummary)) {
        if (outRankOrderOfParagraphs)
            outRankOrderOfParagraphs[n] = (CFIndex)[s->paragraphOrder indexOfObject:i] + 1;
        if (outParagraphIndexOfParagraphs)
            outParagraphIndexOfParagraphs[n] = i.integerValue;
        n++;
    }
    return n;
}
