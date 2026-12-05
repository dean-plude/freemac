/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry SDK)
 * The loaded images and the program's own path, from the dyld(3) man
 * page. */
#ifndef _MACH_O_DYLD_H_
#define _MACH_O_DYLD_H_
#include <_ferry.h>
#include <mach-o/loader.h> /* as on a Mac: the images dyld names begin with these */
__FERRY_BEGIN
struct mach_header;
uint32_t _dyld_image_count(void);
const struct mach_header *_dyld_get_image_header(uint32_t image_index);
intptr_t _dyld_get_image_vmaddr_slide(uint32_t image_index);
const char *_dyld_get_image_name(uint32_t image_index);
void _dyld_register_func_for_add_image(void (*func)(const struct mach_header *mh, intptr_t vmaddr_slide));
void _dyld_register_func_for_remove_image(void (*func)(const struct mach_header *mh, intptr_t vmaddr_slide));
int _NSGetExecutablePath(char *buf, uint32_t *bufsize);
/* whether a library is in the shared cache (macOS 11): Ferry's system
 * libraries and frameworks answer that they are, as they have no file of
 * their own at their Mac paths; no cache to map (freemac 1.NEXT) */
#ifdef __cplusplus
bool _dyld_shared_cache_contains_path(const char *path);
#else
_Bool _dyld_shared_cache_contains_path(const char *path);
#endif
const void *_dyld_get_shared_cache_range(size_t *length);
/* The older symbol calls (deprecated but still in macOS), from the dyld(3)
 * and NSModule(3) man pages: a symbol is named as the linker names it, with
 * a leading underscore (freemac 1.347). */
typedef void *NSSymbol;
typedef void *NSModule;
#define NSADDIMAGE_OPTION_NONE 0x0
#define NSADDIMAGE_OPTION_RETURN_ON_ERROR 0x1
#define NSADDIMAGE_OPTION_WITH_SEARCHING 0x2
#define NSADDIMAGE_OPTION_RETURN_ONLY_IF_LOADED 0x4
#define NSADDIMAGE_OPTION_MATCH_FILENAME_BY_INSTALLNAME 0x8
#define NSLOOKUPSYMBOLINIMAGE_OPTION_BIND 0x0
#define NSLOOKUPSYMBOLINIMAGE_OPTION_BIND_NOW 0x1
#define NSLOOKUPSYMBOLINIMAGE_OPTION_BIND_FULLY 0x2
#define NSLOOKUPSYMBOLINIMAGE_OPTION_RETURN_NULL_IF_NOT_FOUND 0x4
const struct mach_header *NSAddImage(const char *image_name, uint32_t options);
int NSIsSymbolNameDefined(const char *symbolName);
int NSIsSymbolNameDefinedInImage(const struct mach_header *image, const char *symbolName);
NSSymbol NSLookupAndBindSymbol(const char *symbolName);
NSSymbol NSLookupSymbolInImage(const struct mach_header *image, const char *symbolName, uint32_t options);
void *NSAddressOfSymbol(NSSymbol symbol);
NSModule NSModuleForSymbol(NSSymbol symbol);
const char *NSNameOfModule(NSModule m);
__FERRY_END
#endif
