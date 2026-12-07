/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry SDK) */
/* Waiting on an address and waking its waiters, as documented in Apple's
 * public os/os_sync_wait_on_address.h (macOS 14.4): libc++'s std::atomic
 * wait and notify use them (freemac 1.378). */
#ifndef _OS_SYNC_WAIT_ON_ADDRESS_H_
#define _OS_SYNC_WAIT_ON_ADDRESS_H_
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef uint32_t os_sync_wait_on_address_flags_t;
typedef uint32_t os_sync_wake_by_address_flags_t;
typedef uint32_t os_clockid_t;
#define OS_SYNC_WAIT_ON_ADDRESS_NONE 0x00000000u
#define OS_SYNC_WAIT_ON_ADDRESS_SHARED 0x00000001u
#define OS_SYNC_WAKE_BY_ADDRESS_NONE 0x00000000u
#define OS_SYNC_WAKE_BY_ADDRESS_SHARED 0x00000001u
#define OS_CLOCK_MACH_ABSOLUTE_TIME 32
int os_sync_wait_on_address(void *addr, uint64_t value, size_t size, os_sync_wait_on_address_flags_t flags);
int os_sync_wait_on_address_with_deadline(void *addr, uint64_t value, size_t size,
                                          os_sync_wait_on_address_flags_t flags, os_clockid_t clockid,
                                          uint64_t deadline);
int os_sync_wait_on_address_with_timeout(void *addr, uint64_t value, size_t size,
                                         os_sync_wait_on_address_flags_t flags, os_clockid_t clockid,
                                         uint64_t timeout_ns);
int os_sync_wake_by_address_any(void *addr, size_t size, os_sync_wake_by_address_flags_t flags);
int os_sync_wake_by_address_all(void *addr, size_t size, os_sync_wake_by_address_flags_t flags);
#ifdef __cplusplus
}
#endif
#endif
