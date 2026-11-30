/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry SDK) */
/* os_unfair_lock, as documented in Apple's public os/lock.h. The calls are
 * in os/_unfair_lock.h, which Darwin's module includes too (freemac 1.287),
 * as a Mac's Darwin module brings them in. */
#ifndef _OS_LOCK_H_
#define _OS_LOCK_H_
#include <os/_unfair_lock.h>
#endif
