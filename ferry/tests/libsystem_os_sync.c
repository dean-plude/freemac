/* SPDX-License-Identifier: GPL-3.0-or-later
 * os_sync_wait_on_address and its wakes (freemac 1.378, TeXstudio 4.9, whose
 * libc++ waits on atomics this way): a wait whose word already changed, a
 * timeout, a past deadline, bad sizes, a wake with no one waiting, and two
 * threads woken, one by a 32-bit and one by a 64-bit word. Ferry's own test. */
#include <errno.h>
#include <os/os_sync_wait_on_address.h>
#include <pthread.h>
#include <stdio.h>
#include <unistd.h>

static uint32_t word32;
static uint64_t word64;

static void *waiter32(void *arg)
{
    while (__atomic_load_n(&word32, __ATOMIC_SEQ_CST) == 0)
        os_sync_wait_on_address(&word32, 0, 4, OS_SYNC_WAIT_ON_ADDRESS_NONE);
    return (void *)(uintptr_t)word32;
}

static void *waiter64(void *arg)
{
    while (__atomic_load_n(&word64, __ATOMIC_SEQ_CST) == 0)
        os_sync_wait_on_address(&word64, 0, 8, OS_SYNC_WAIT_ON_ADDRESS_NONE);
    return (void *)(uintptr_t)(word64 >> 32);
}

int main(void)
{
    uint32_t v = 5;
    printf("changed already: %d\n", os_sync_wait_on_address(&v, 4, 4, 0));
    int r = os_sync_wait_on_address_with_timeout(&v, 5, 4, 0, OS_CLOCK_MACH_ABSOLUTE_TIME, 20000000);
    printf("timeout: %d, timed out: %s\n", r, errno == ETIMEDOUT ? "yes" : "no");
    r = os_sync_wait_on_address_with_deadline(&v, 5, 4, 0, OS_CLOCK_MACH_ABSOLUTE_TIME, 1);
    printf("deadline passed: %d, timed out: %s\n", r, errno == ETIMEDOUT ? "yes" : "no");
    r = os_sync_wait_on_address(&v, 5, 3, 0);
    printf("size 3: %d, invalid: %s\n", r, errno == EINVAL ? "yes" : "no");
    r = os_sync_wake_by_address_any(&v, 4, 0);
    printf("wake with no one waiting: %d, none: %s\n", r, errno == ENOENT ? "yes" : "no");

    pthread_t a, b;
    pthread_create(&a, NULL, waiter32, NULL);
    pthread_create(&b, NULL, waiter64, NULL);
    usleep(100000);
    __atomic_store_n(&word32, 7, __ATOMIC_SEQ_CST);
    os_sync_wake_by_address_any(&word32, 4, 0);
    __atomic_store_n(&word64, (uint64_t)9 << 32, __ATOMIC_SEQ_CST);
    os_sync_wake_by_address_all(&word64, 8, 0);
    void *ra, *rb;
    pthread_join(a, &ra);
    pthread_join(b, &rb);
    printf("woken: %lu and %lu\n", (unsigned long)(uintptr_t)ra, (unsigned long)(uintptr_t)rb);
    return 0;
}
