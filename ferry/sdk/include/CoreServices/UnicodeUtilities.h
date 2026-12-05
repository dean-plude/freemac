/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry SDK: turning a key code into what it types (UnicodeUtilities.h),
 * written from Apple's public documentation. Part of CoreServices, as on a
 * Mac, so that Swift code can name CoreServices.UCKeyTranslate (freemac
 * 1.230); the code is Carbon's (appkit/Carbon.m, freemac 1.221), which a
 * program links to get it, and the layout data comes from Carbon's
 * TISGetInputSourceProperty. */
#ifndef _FERRY_UNICODEUTILITIES_H_
#define _FERRY_UNICODEUTILITIES_H_
#include <MacTypes.h>

#ifdef __cplusplus
extern "C" {
#endif

/* A key layout ('uchr') as Apple documents it. Ferry's English (US)
 * source (Carbon's) is in this form from freemac 1.351: its header, a
 * table number for each modifier state, and tables of what each key types,
 * which a program may read to find the key that types a character. */
typedef struct UCKeyboardTypeHeader {
    UInt32 keyboardTypeFirst;
    UInt32 keyboardTypeLast;
    UInt32 keyModifiersToTableNumOffset;
    UInt32 keyToCharTableIndexOffset;
    UInt32 keyStateRecordsIndexOffset;
    UInt32 keyStateTerminatorsOffset;
    UInt32 keySequenceDataIndexOffset;
} UCKeyboardTypeHeader;
typedef struct UCKeyboardLayout {
    UInt16 keyLayoutHeaderFormat;
    UInt16 keyLayoutDataVersion;
    UInt32 keyLayoutFeatureInfoOffset;
    UInt32 keyboardTypeCount;
    UCKeyboardTypeHeader keyboardTypeList[1];
} UCKeyboardLayout;
typedef struct UCKeyModifiersToTableNum {
    UInt16 keyModifiersToTableNumFormat;
    UInt16 defaultTableNum;
    UInt32 modifiersCount;
    UInt8 tableNum[1];
} UCKeyModifiersToTableNum;
typedef struct UCKeyToCharTableIndex {
    UInt16 keyToCharTableIndexFormat;
    UInt16 keyToCharTableSize;
    UInt32 keyToCharTableCount;
    UInt32 keyToCharTableOffsets[1];
} UCKeyToCharTableIndex;
typedef struct UCKeyStateRecordsIndex {
    UInt16 keyStateRecordsIndexFormat;
    UInt16 keyStateRecordCount;
    UInt32 keyStateRecordOffsets[1];
} UCKeyStateRecordsIndex;
typedef struct UCKeyStateRecord {
    UInt16 stateZeroCharData;
    UInt16 stateZeroNextState;
    UInt16 stateEntryCount;
    UInt16 stateEntryFormat;
    UInt32 stateEntryData[1];
} UCKeyStateRecord;
typedef UInt16 UCKeyOutput;
enum {
    kUCKeyModifiersToTableNumFormat = 0x3001,
    kUCKeyToCharTableIndexFormat = 0x4001,
    kUCKeyStateRecordsIndexFormat = 0x5001,
};
enum {
    kUCKeyOutputStateIndexMask = 0x4000,
    kUCKeyOutputSequenceIndexMask = 0x8000,
    kUCKeyOutputTestForIndexMask = 0xC000,
    kUCKeyOutputGetIndexMask = 0x3FFF,
};
typedef unsigned long UniCharCount;
#ifndef _FERRY_OPTIONBITS
#define _FERRY_OPTIONBITS
typedef uint32_t OptionBits;
#endif

enum { kUCKeyActionDown = 0, kUCKeyActionUp = 1, kUCKeyActionAutoKey = 2, kUCKeyActionDisplay = 3 };
enum { kUCKeyTranslateNoDeadKeysBit = 0, kUCKeyTranslateNoDeadKeysMask = 1 << 0 };
enum { kUCKeyLayoutHeaderFormat = 0x1002 };
OSStatus UCKeyTranslate(const UCKeyboardLayout *keyLayoutPtr, UInt16 virtualKeyCode, UInt16 keyAction,
                        UInt32 modifierKeyState, UInt32 keyboardType, OptionBits keyTranslateOptions,
                        UInt32 *deadKeyState, UniCharCount maxStringLength, UniCharCount *actualStringLength,
                        UniChar unicodeString[]);
UInt8 LMGetKbdType(void);

/* Comparing text in a locale's order (freemac 1.232, Ferry 0.56.0), which
 * Qt's QCollator uses on a Mac. Ferry's collator is served from
 * Foundation's file (foundation/UCCollation.m): it orders by letter before
 * case and, when asked, reads digits as numbers; it knows no locale's own
 * rules. */
typedef struct OpaqueCollatorRef *CollatorRef;
typedef struct OpaqueLocaleRef *LocaleRef;
typedef UInt32 LocaleOperationVariant;
typedef UInt32 UCCollateOptions;
typedef UInt32 UCCollationValue;
enum {
    kUCCollateComposeInsensitiveMask = 1 << 1,
    kUCCollateWidthInsensitiveMask = 1 << 2,
    kUCCollateCaseInsensitiveMask = 1 << 3,
    kUCCollateDiacritInsensitiveMask = 1 << 4,
    kUCCollatePunctuationSignificantMask = 1 << 15,
    kUCCollateDigitsOverrideMask = 1 << 16,
    kUCCollateDigitsAsNumberMask = 1 << 17,
};
enum { kUCCollateStandardOptions = kUCCollateComposeInsensitiveMask | kUCCollateWidthInsensitiveMask };
enum { kUCOutputBufferTooSmall = -25340 };
OSStatus LocaleRefFromLocaleString(const char *localeString, LocaleRef *localeRef);
OSStatus UCCreateCollator(LocaleRef locale, LocaleOperationVariant opVariant, UCCollateOptions options,
                          CollatorRef *collatorRef);
OSStatus UCDisposeCollator(CollatorRef *collatorRef);
OSStatus UCCompareText(CollatorRef collatorRef, const UniChar *text1Ptr, UniCharCount text1Length,
                       const UniChar *text2Ptr, UniCharCount text2Length, Boolean *equivalent, SInt32 *order);
OSStatus UCCompareTextDefault(UCCollateOptions options, const UniChar *text1Ptr, UniCharCount text1Length,
                              const UniChar *text2Ptr, UniCharCount text2Length, Boolean *equivalent,
                              SInt32 *order);
OSStatus UCCompareTextNoLocale(UCCollateOptions options, const UniChar *text1Ptr, UniCharCount text1Length,
                               const UniChar *text2Ptr, UniCharCount text2Length, Boolean *equivalent,
                               SInt32 *order);
OSStatus UCGetCollationKey(CollatorRef collatorRef, const UniChar *textPtr, UniCharCount textLength,
                           ItemCount maxKeySize, ItemCount *actualKeySize, UCCollationValue collationKey[]);
OSStatus UCCompareCollationKeys(const UCCollationValue *key1Ptr, ItemCount key1Length,
                                const UCCollationValue *key2Ptr, ItemCount key2Length, Boolean *equivalent,
                                SInt32 *order);

#ifdef __cplusplus
}
#endif
#endif
