/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry SDK: SearchKit (freemac 1.NEXT, BibDesk), the full-text indexes and
 * searches of CoreServices. Written for freemac from Apple's public
 * documentation of SearchKit; not Apple's header. An index keeps, for each
 * document, how often each of its words appears; it lives in memory and is
 * written into its mutable data (or file) on SKIndexFlush. A search ranks
 * the documents that match its query by how often they hold its terms. */
#ifndef _FERRY_SEARCHKIT_H_
#define _FERRY_SEARCHKIT_H_
#include <CoreFoundation/CoreFoundation.h>
__FERRY_BEGIN

typedef const struct __SKDocument *SKDocumentRef;
typedef struct __SKIndex *SKIndexRef;
typedef struct __SKSearch *SKSearchRef;
typedef struct __SKIndexDocumentIterator *SKIndexDocumentIteratorRef;
typedef CFIndex SKDocumentID;

typedef enum {
    kSKIndexUnknown = 0,
    kSKIndexInverted = 1,
    kSKIndexVector = 2,
    kSKIndexInvertedVector = 3,
} SKIndexType;

typedef enum {
    kSKDocumentStateNotIndexed = 0,
    kSKDocumentStateIndexed = 1,
    kSKDocumentStateAddPending = 2,
    kSKDocumentStateDeletePending = 3,
} SKDocumentIndexState;

typedef CFOptionFlags SKSearchOptions;
enum {
    kSKSearchOptionDefault = 0,
    kSKSearchOptionNoRelevanceScores = 1 << 0,
    kSKSearchOptionSpaceMeansOR = 1 << 1,
    kSKSearchOptionFindSimilar = 1 << 2,
};

/* the keys of an index's analysis properties */
extern const CFStringRef kSKMinTermLength;
extern const CFStringRef kSKMaximumTerms;
extern const CFStringRef kSKStopWords;
extern const CFStringRef kSKSubstringIndexing;
extern const CFStringRef kSKProximityIndexing;
extern const CFStringRef kSKTermChars;
extern const CFStringRef kSKStartTermChars;
extern const CFStringRef kSKEndTermChars;
extern const CFStringRef kSKLanguageTypes;

/* documents: a URL, or a name under a parent and a scheme */
CFTypeID SKDocumentGetTypeID(void);
SKDocumentRef SKDocumentCreateWithURL(CFURLRef inURL);
SKDocumentRef SKDocumentCreate(CFStringRef inScheme, SKDocumentRef inParent, CFStringRef inName);
CFURLRef SKDocumentCopyURL(SKDocumentRef inDocument);
CFStringRef SKDocumentGetName(SKDocumentRef inDocument);
CFStringRef SKDocumentGetSchemeName(SKDocumentRef inDocument);
SKDocumentRef SKDocumentGetParent(SKDocumentRef inDocument);

/* indexes */
CFTypeID SKIndexGetTypeID(void);
SKIndexRef SKIndexCreateWithURL(CFURLRef inURL, CFStringRef inIndexName, SKIndexType inIndexType,
                                CFDictionaryRef inAnalysisProperties);
SKIndexRef SKIndexOpenWithURL(CFURLRef inURL, CFStringRef inIndexName, Boolean inWriteAccess);
SKIndexRef SKIndexCreateWithMutableData(CFMutableDataRef inData, CFStringRef inIndexName, SKIndexType inIndexType,
                                        CFDictionaryRef inAnalysisProperties);
SKIndexRef SKIndexOpenWithMutableData(CFMutableDataRef inData, CFStringRef inIndexName);
SKIndexRef SKIndexOpenWithData(CFDataRef inData, CFStringRef inIndexName);
void SKIndexClose(SKIndexRef inIndex);
Boolean SKIndexFlush(SKIndexRef inIndex);
Boolean SKIndexCompact(SKIndexRef inIndex);
SKIndexType SKIndexGetIndexType(SKIndexRef inIndex);
CFDictionaryRef SKIndexGetAnalysisProperties(SKIndexRef inIndex);
CFIndex SKIndexGetDocumentCount(SKIndexRef inIndex);
SKDocumentID SKIndexGetMaximumDocumentID(SKIndexRef inIndex);
CFIndex SKIndexGetMaximumTermID(SKIndexRef inIndex);
void SKIndexSetMaximumBytesBeforeFlush(SKIndexRef inIndex, CFIndex inBytesForUpdate);
CFIndex SKIndexGetMaximumBytesBeforeFlush(SKIndexRef inIndex);
Boolean SKIndexAddDocumentWithText(SKIndexRef inIndex, SKDocumentRef inDocument, CFStringRef inDocumentText,
                                   Boolean inCanReplace);
Boolean SKIndexAddDocument(SKIndexRef inIndex, SKDocumentRef inDocument, CFStringRef inMIMETypeHint,
                           Boolean inCanReplace);
Boolean SKIndexRemoveDocument(SKIndexRef inIndex, SKDocumentRef inDocument);
Boolean SKIndexMoveDocument(SKIndexRef inIndex, SKDocumentRef inDocument, SKDocumentRef inNewParent);
Boolean SKIndexRenameDocument(SKIndexRef inIndex, SKDocumentRef inDocument, CFStringRef inNewName);
SKDocumentIndexState SKIndexGetDocumentState(SKIndexRef inIndex, SKDocumentRef inDocument);
SKDocumentID SKIndexGetDocumentID(SKIndexRef inIndex, SKDocumentRef inDocument);
SKDocumentRef SKIndexCopyDocumentForDocumentID(SKIndexRef inIndex, SKDocumentID inDocumentID);
CFIndex SKIndexGetDocumentTermCount(SKIndexRef inIndex, SKDocumentID inDocumentID);
CFDictionaryRef SKIndexCopyDocumentProperties(SKIndexRef inIndex, SKDocumentRef inDocument);
void SKIndexSetDocumentProperties(SKIndexRef inIndex, SKDocumentRef inDocument, CFDictionaryRef inProperties);
void SKIndexCopyDocumentRefsForDocumentIDs(SKIndexRef inIndex, CFIndex inCount, SKDocumentID *inDocumentIDsArray,
                                           SKDocumentRef *outDocumentRefsArray);
void SKIndexCopyDocumentURLsForDocumentIDs(SKIndexRef inIndex, CFIndex inCount, SKDocumentID *inDocumentIDsArray,
                                           CFURLRef *outDocumentURLsArray);
void SKIndexCopyInfoForDocumentIDs(SKIndexRef inIndex, CFIndex inCount, SKDocumentID *inDocumentIDsArray,
                                   CFStringRef *outNamesArray, SKDocumentID *outParentIDsArray);

/* walking an index's documents under a parent (NULL: those at the top) */
CFTypeID SKIndexDocumentIteratorGetTypeID(void);
SKIndexDocumentIteratorRef SKIndexDocumentIteratorCreate(SKIndexRef inIndex, SKDocumentRef inParentDocument);
SKDocumentRef SKIndexDocumentIteratorCopyNext(SKIndexDocumentIteratorRef inIterator);

/* text extraction: there are no Spotlight importers, so nothing to load */
void SKLoadDefaultExtractorPlugIns(void);

/* searches: a query of words, with * for any letters at either end, and
 * AND (&), OR (|), NOT (!) and parentheses between them */
CFTypeID SKSearchGetTypeID(void);
SKSearchRef SKSearchCreate(SKIndexRef inIndex, CFStringRef inQuery, SKSearchOptions inSearchOptions);
void SKSearchCancel(SKSearchRef inSearch);
Boolean SKSearchFindMatches(SKSearchRef inSearch, CFIndex inMaximumCount, SKDocumentID *outDocumentIDsArray,
                            float *outScoresArray, CFTimeInterval maximumTime, CFIndex *outFoundCount);

/* terms: each word an index holds has an id, from one */
CFIndex SKIndexGetTermIDForTermString(SKIndexRef inIndex, CFStringRef inTermString);
CFStringRef SKIndexCopyTermStringForTermID(SKIndexRef inIndex, CFIndex inTermID);
CFIndex SKIndexGetTermDocumentCount(SKIndexRef inIndex, CFIndex inTermID);
CFArrayRef SKIndexCopyDocumentIDArrayForTermID(SKIndexRef inIndex, CFIndex inTermID);
CFArrayRef SKIndexCopyTermIDArrayForDocumentID(SKIndexRef inIndex, SKDocumentID inDocumentID);
CFIndex SKIndexGetDocumentTermFrequency(SKIndexRef inIndex, SKDocumentID inDocumentID, CFIndex inTermID);

/* the older searches, over a group of indexes at once (freemac 1.371, PyObjC
 * in Spyder): any of the query's words (ranked), its own operators
 * (boolean), all of its words (required), or any with those holding all
 * first (prioritized); or documents like some examples */
typedef struct __SKSearchGroup *SKSearchGroupRef;
typedef struct __SKSearchResults *SKSearchResultsRef;
typedef enum {
    kSKSearchRanked = 0,
    kSKSearchBooleanRanked = 1,
    kSKSearchRequiredRanked = 2,
    kSKSearchPrioritizedRanked = 3,
} SKSearchType;
typedef Boolean (*SKSearchResultsFilterCallBack)(SKIndexRef inIndex, SKDocumentRef inDocument, void *inContext);
CFTypeID SKSearchGroupGetTypeID(void);
SKSearchGroupRef SKSearchGroupCreate(CFArrayRef inArrayOfInIndexes);
CFArrayRef SKSearchGroupCopyIndexes(SKSearchGroupRef inSearchGroup);
CFTypeID SKSearchResultsGetTypeID(void);
SKSearchResultsRef SKSearchResultsCreateWithQuery(SKSearchGroupRef inSearchGroup, CFStringRef inQuery,
                                                  SKSearchType inSearchType, CFIndex inMaxFoundDocuments,
                                                  void *inContext, SKSearchResultsFilterCallBack inFilterCallBack);
SKSearchResultsRef SKSearchResultsCreateWithDocuments(SKSearchGroupRef inSearchGroup, CFArrayRef inExampleDocuments,
                                                      CFIndex inMaxFoundDocuments, void *inContext,
                                                      SKSearchResultsFilterCallBack inFilterCallBack);
CFIndex SKSearchResultsGetCount(SKSearchResultsRef inSearchResults);
CFIndex SKSearchResultsGetInfoInRange(SKSearchResultsRef inSearchResults, CFRange inRange,
                                      SKDocumentRef *outDocumentsArray, SKIndexRef *outIndexesArray,
                                      float *outScoresArray);
CFArrayRef SKSearchResultsCopyMatchingTerms(SKSearchResultsRef inSearchResults, CFIndex inItem);

/* summaries: a text's sentences and paragraphs, ranked by how much each
 * holds of the words the text uses most */
typedef struct __SKSummary *SKSummaryRef;
CFTypeID SKSummaryGetTypeID(void);
SKSummaryRef SKSummaryCreateWithString(CFStringRef inString);
CFIndex SKSummaryGetSentenceCount(SKSummaryRef summary);
CFIndex SKSummaryGetParagraphCount(SKSummaryRef summary);
CFStringRef SKSummaryCopySentenceAtIndex(SKSummaryRef summary, CFIndex i);
CFStringRef SKSummaryCopyParagraphAtIndex(SKSummaryRef summary, CFIndex i);
CFStringRef SKSummaryCopySentenceSummaryString(SKSummaryRef summary, CFIndex numSentences);
CFStringRef SKSummaryCopyParagraphSummaryString(SKSummaryRef summary, CFIndex numParagraphs);
CFIndex SKSummaryGetSentenceSummaryInfo(SKSummaryRef summary, CFIndex numSentencesInSummary,
                                        CFIndex *outRankOrderOfSentences, CFIndex *outSentenceIndexOfSentences,
                                        CFIndex *outParagraphIndexOfSentences);
CFIndex SKSummaryGetParagraphSummaryInfo(SKSummaryRef summary, CFIndex numParagraphsInSummary,
                                         CFIndex *outRankOrderOfParagraphs, CFIndex *outParagraphIndexOfParagraphs);

/* Ferry's own (freemac 1.NEXT): where SKIndexAddDocument gets a document's
 * text when it isn't plain text; PDFKit sets one that reads PDFs. Answers a
 * retained string, or NULL. */
void FerrySearchKitSetTextExtractor(CFStringRef (*extract)(CFURLRef url, CFStringRef mimeTypeHint));

__FERRY_END
#endif
