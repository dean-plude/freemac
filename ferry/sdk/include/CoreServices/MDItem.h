/* SPDX-License-Identifier: GPL-3.0-or-later
 * Spotlight's metadata items, as Ferry answers them: from the file itself. */
#ifndef FERRY_CORESERVICES_MDITEM_H
#define FERRY_CORESERVICES_MDITEM_H
#include <CoreFoundation/CoreFoundation.h>

typedef const struct __MDItem *MDItemRef;

#ifdef __cplusplus
extern "C" {
#endif
MDItemRef MDItemCreate(CFAllocatorRef allocator, CFStringRef path);
MDItemRef MDItemCreateWithURL(CFAllocatorRef allocator, CFURLRef url);
CFTypeRef MDItemCopyAttribute(MDItemRef item, CFStringRef name);
CFDictionaryRef MDItemCopyAttributes(MDItemRef item, CFArrayRef names);
CFArrayRef MDItemCopyAttributeNames(MDItemRef item);

extern const CFStringRef kMDItemContentType, kMDItemKind, kMDItemDisplayName, kMDItemFSName, kMDItemPath,
    kMDItemFSSize, kMDItemFSCreationDate, kMDItemFSContentChangeDate, kMDItemCFBundleIdentifier, kMDItemDateAdded,
    kMDItemLastUsedDate;
#ifdef __cplusplus
}
#endif
#endif
