/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry SDK) */
/* os_unfair_lock's calls (freemac 1.287): included by os/lock.h and by
 * Darwin's module, so that Swift's Synchronization library finds them by
 * importing Darwin alone, as on a Mac. Written from Apple's public
 * documentation of os_unfair_lock. */
#ifndef _OS__UNFAIR_LOCK_H_
#define _OS__UNFAIR_LOCK_H_
#include <_ferry.h>
#include <stdbool.h>
#include <stdint.h>
__FERRY_BEGIN
typedef struct os_unfair_lock_s { uint32_t _os_unfair_lock_opaque; } os_unfair_lock, *os_unfair_lock_t;
#define OS_UNFAIR_LOCK_INIT ((os_unfair_lock){0})
void os_unfair_lock_lock(os_unfair_lock_t lock);
bool os_unfair_lock_trylock(os_unfair_lock_t lock);
void os_unfair_lock_unlock(os_unfair_lock_t lock);
void os_unfair_lock_assert_owner(const os_unfair_lock *lock);
void os_unfair_lock_assert_not_owner(const os_unfair_lock *lock);
__FERRY_END
#endif
