/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry SDK) */
/* os_signpost, as Apple's public documentation of it describes it (freemac
 * 1.301, AeroSpace). Ferry records no signposts: os_signpost_enabled says
 * so, and an app that asks anyway has its signposts dropped
 * (src/libc_electron.c). */
#ifndef _OS_SIGNPOST_H_
#define _OS_SIGNPOST_H_
#include <os/log.h>
__FERRY_BEGIN

#if defined(__OBJC__) && defined(__swift__)
/* As Swift sees it on a Mac: a type of its own, which the os overlay adds
 * .begin, .end and .event to (swift/overlays/os/Signpost.swift). */
typedef uint8_t os_signpost_type_t __attribute__((swift_wrapper(struct)));
#else
typedef uint8_t os_signpost_type_t;
#endif
typedef uint64_t os_signpost_id_t;

#define OS_SIGNPOST_EVENT ((os_signpost_type_t)0x00)
#define OS_SIGNPOST_INTERVAL_BEGIN ((os_signpost_type_t)0x01)
#define OS_SIGNPOST_INTERVAL_END ((os_signpost_type_t)0x02)
#define OS_SIGNPOST_ID_NULL ((os_signpost_id_t)0)
#define OS_SIGNPOST_ID_INVALID ((os_signpost_id_t)~0)
#define OS_SIGNPOST_ID_EXCLUSIVE ((os_signpost_id_t)0xEEEEB0B5B2B2EEEE)

bool os_signpost_enabled(os_log_t log);
os_signpost_id_t os_signpost_id_generate(os_log_t log);
os_signpost_id_t os_signpost_id_make_with_pointer(os_log_t log, const void *ptr);

__FERRY_END
#endif
