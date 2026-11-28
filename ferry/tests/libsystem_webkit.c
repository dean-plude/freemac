/* SPDX-License-Identifier: GPL-3.0-or-later
 * What JavaScriptCore asks of libSystem in JavaFX's web view (freemac
 * 1.NEXT, JabRef): another thread stopped, its registers read and the
 * thread let go again, suspensions counted; dyld's record of whether
 * libSystem has started; the cheap clock; whether a thread is ending; and
 * a reservation of address space larger than the machine's memory. */
#include <mach/mach.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

int pthread_self_is_exiting_np(void);
uint64_t mach_approximate_time(void);

static volatile unsigned long counter;
static volatile int stop;
static mach_port_t worker_port;
static volatile int ready;
static char *stack_low, *stack_high;

static void *spin(void *arg)
{
    (void)arg;
    char here;
    stack_high = &here + 4096;
    stack_low = &here - (512 << 10);
    worker_port = mach_thread_self();
    ready = 1;
    while (!stop)
        counter++;
    return NULL;
}

static int exiting_in_destructor = -1;
static void destructor(void *v)
{
    (void)v;
    exiting_in_destructor = pthread_self_is_exiting_np();
}
static void *ending(void *key)
{
    printf("exiting while running: %d\n", pthread_self_is_exiting_np());
    pthread_setspecific(*(pthread_key_t *)key, (void *)1);
    return NULL;
}

int main(void)
{
    pthread_t t;
    pthread_create(&t, NULL, spin, NULL);
    while (!ready)
        usleep(1000);
    usleep(20000);

    kern_return_t kr = thread_suspend(worker_port);
    unsigned long a = counter;
    usleep(50000);
    unsigned long b = counter;
    printf("suspend %d, stays still: %s\n", kr, a == b ? "yes" : "no");

    x86_thread_state64_t st;
    mach_msg_type_number_t n = x86_THREAD_STATE64_COUNT;
    kr = thread_get_state(worker_port, x86_THREAD_STATE64, (thread_state_t)&st, &n);
    printf("get_state %d, count %u, stack pointer on its stack: %s, at code: %s\n", kr, n,
           (char *)st.__rsp > stack_low && (char *)st.__rsp < stack_high ? "yes" : "no", st.__rip ? "yes" : "no");
    x86_float_state64_t fs;
    n = x86_FLOAT_STATE64_COUNT;
    kr = thread_get_state(worker_port, x86_FLOAT_STATE64, (thread_state_t)&fs, &n);
    printf("float state %d, count %u\n", kr, n);

    printf("suspended twice: %d\n", thread_suspend(worker_port));
    printf("resume %d\n", thread_resume(worker_port));
    a = counter;
    usleep(50000);
    printf("one resume of two, still still: %s\n", a == counter ? "yes" : "no");
    printf("resume %d\n", thread_resume(worker_port));
    a = counter;
    usleep(50000);
    printf("runs again: %s\n", counter != a ? "yes" : "no");
    printf("resume when not suspended: %d\n", thread_resume(worker_port));
    n = x86_THREAD_STATE64_COUNT;
    printf("registers of a running thread: %d\n",
           thread_get_state(worker_port, x86_THREAD_STATE64, (thread_state_t)&st, &n));
    stop = 1;
    pthread_join(t, NULL);
    printf("suspend an ended thread: %d\n", thread_suspend(worker_port));

    pthread_key_t key;
    pthread_key_create(&key, destructor);
    pthread_create(&t, NULL, ending, &key);
    pthread_join(t, NULL);
    printf("exiting in its key's destructor: %d\n", exiting_in_destructor);

    task_dyld_info_data_t di;
    n = TASK_DYLD_INFO_COUNT;
    kr = task_info(mach_task_self(), TASK_DYLD_INFO, (task_info_t)&di, &n);
    const unsigned char *infos = (const unsigned char *)(uintptr_t)di.all_image_info_addr;
    printf("dyld info %d, count %u, format %d, libSystem started %d\n", kr, n, di.all_image_info_format,
           infos ? infos[25] : -1);

    uint64_t t1 = mach_absolute_time(), t2 = mach_approximate_time();
    printf("approximate time keeps up: %s\n", t2 >= t1 && t2 - t1 < 1000000000ull ? "yes" : "no");

    size_t big = (size_t)1 << 37; /* 128 GB */
    void *p = mmap(NULL, big, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
    printf("128 GB reserved: %s\n", p != MAP_FAILED ? "yes" : "no");
    if (p != MAP_FAILED) {
        ((char *)p)[big - 1] = 1;
        munmap(p, big);
    }
    return 0;
}
