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
__FERRY_END
#endif
