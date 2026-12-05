/* SPDX-License-Identifier: GPL-3.0-or-later
 * What .NET 8's runtime asks of libSystem as Pinta starts (freemac 1.276):
 * a second view of the same memory (vm_remap without a copy), which its
 * code allocator writes through while the first runs; a stopped thread sent
 * elsewhere (thread_set_state), as the garbage collector does to reach a
 * safe point; the calls around that; a named semaphore that isn't there
 * (SEM_FAILED is -1 on a Mac); and LLVM's unwinder, which it walks its own
 * stack with. */
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <mach/mach.h>
#include <pthread.h>
#include <semaphore.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

kern_return_t thread_set_state(thread_act_t, thread_state_flavor_t, thread_state_t, mach_msg_type_number_t);
kern_return_t thread_abort_safely(thread_act_t);
/* the SDK's headers don't name these types yet: both are 32-bit on a Mac */
kern_return_t thread_swap_exception_ports(thread_act_t, unsigned int mask, mach_port_t, int behavior,
                                          thread_state_flavor_t, unsigned int *, mach_msg_type_number_t *,
                                          mach_port_t *, int *, thread_state_flavor_t *);
kern_return_t thread_get_register_pointer_values(thread_t, uintptr_t *, size_t *, uintptr_t *);
kern_return_t task_for_pid(mach_port_t, int, mach_port_t *);
kern_return_t task_name_for_pid(mach_port_t, int, mach_port_t *);

static volatile unsigned long counter;
static volatile int ready, landed;
static mach_port_t worker_port;

static void *spin(void *arg)
{
    (void)arg;
    worker_port = mach_thread_self();
    ready = 1;
    for (;;)
        counter++;
    return NULL;
}

/* where the stopped thread is sent: it has no caller to return to */
static void land(void)
{
    landed = 1;
    pthread_exit(NULL);
}

static __attribute__((noinline)) int walk(void)
{
    /* looked up as .NET's libcoreclr finds them, from libSystem */
    int (*unw_getcontext)(void *) = (int (*)(void *))dlsym(RTLD_DEFAULT, "unw_getcontext");
    int (*unw_init_local)(void *, void *) = (int (*)(void *, void *))dlsym(RTLD_DEFAULT, "unw_init_local");
    int (*unw_step)(void *) = (int (*)(void *))dlsym(RTLD_DEFAULT, "unw_step");
    if (!unw_getcontext || !unw_init_local || !unw_step)
        return -2;
    static uint64_t ctx[256], cur[256];
    if (unw_getcontext(ctx) != 0 || unw_init_local(cur, ctx) != 0)
        return -1;
    int steps = 0;
    while (steps < 50 && unw_step(cur) > 0)
        steps++;
    return steps;
}

int main(void)
{
    /* two views of one page */
    vm_address_t a = 0, b = 0;
    vm_allocate(mach_task_self(), &a, 4096, VM_FLAGS_ANYWHERE);
    strcpy((char *)a, "first");
    vm_prot_t cur, max;
    kern_return_t kr = vm_remap(mach_task_self(), &b, 4096, 0, VM_FLAGS_ANYWHERE, mach_task_self(), a, FALSE, &cur,
                                &max, VM_INHERIT_NONE);
    printf("remap %d, a new address: %s, same contents: %s\n", kr, b && b != a ? "yes" : "no",
           kr == 0 && !strcmp((char *)b, "first") ? "yes" : "no");
    if (kr == 0) {
        strcpy((char *)b, "through the second");
        printf("seen in the first: %s\n", (char *)a);
        strcpy((char *)a, "and back");
        printf("seen in the second: %s\n", (char *)b);
        mprotect((void *)b, 4096, PROT_READ);
        strcpy((char *)a, "still writable");
        printf("first writable while second read-only: %s\n", (char *)b);
    }
    vm_address_t c = 0;
    kr = vm_remap(mach_task_self(), &c, 4096, 0, VM_FLAGS_ANYWHERE, mach_task_self(), a, TRUE, &cur, &max,
                  VM_INHERIT_NONE);
    if (kr == 0) {
        strcpy((char *)c, "copy");
        printf("a copy stays apart: %s\n", strcmp((char *)a, "copy") ? "yes" : "no");
    }

    /* a stopped thread sent elsewhere */
    pthread_t t;
    pthread_create(&t, NULL, spin, NULL);
    while (!ready)
        usleep(1000);
    usleep(20000);
    unsigned int masks[16];
    mach_msg_type_number_t nmasks = 16;
    mach_port_t ports[16];
    int behaviors[16];
    thread_state_flavor_t flavors[16];
    printf("swap exception ports %d, old ones %u\n",
           thread_swap_exception_ports(worker_port, 1u << 1 /* bad access */, MACH_PORT_NULL, 1 /* default */, 0, masks,
                                       &nmasks, ports, behaviors, flavors),
           nmasks);
    printf("suspend %d\n", thread_suspend(worker_port));
    printf("abort safely %d\n", thread_abort_safely(worker_port));
    uintptr_t sp = 1, values[64];
    size_t nvalues = 64;
    printf("register pointer values %d\n", thread_get_register_pointer_values(worker_port, &sp, &nvalues, values));
    x86_thread_state64_t st;
    mach_msg_type_number_t n = x86_THREAD_STATE64_COUNT;
    kr = thread_get_state(worker_port, x86_THREAD_STATE64, (thread_state_t)&st, &n);
    st.__rip = (uint64_t)(uintptr_t)land;
    st.__rsp = ((st.__rsp - 512) & ~(uint64_t)15) - 8; /* as if called */
    printf("set_state %d\n", thread_set_state(worker_port, x86_THREAD_STATE64, (thread_state_t)&st, n));
    printf("resume %d\n", thread_resume(worker_port));
    pthread_join(t, NULL);
    printf("landed where sent: %s\n", landed ? "yes" : "no");

    mach_port_t task;
    printf("task_for_pid of itself %d, is its task: %s\n", task_for_pid(mach_task_self(), getpid(), &task),
           task == mach_task_self() ? "yes" : "no");
    /* Electron's Node processes look one up as they start (VSCodium's
     * language servers, freemac 1.322) */
    mach_port_t name = 0, other = 0;
    printf("task_name_for_pid of itself %d, is its task: %s; of its parent refused: %s\n",
           task_name_for_pid(mach_task_self(), getpid(), &name), name == mach_task_self() ? "yes" : "no",
           task_name_for_pid(mach_task_self(), getppid(), &other) != 0 ? "yes" : "no");

    errno = 0;
    sem_t *s = sem_open("/ferry-no-such-semaphore", 0);
    printf("open a missing semaphore: %s, errno ENOENT: %s\n", s == (sem_t *)-1 ? "-1" : s ? "a semaphore" : "NULL",
           errno == ENOENT ? "yes" : "no");

    int w = walk();
    printf("unwinder walks: %s\n", w >= 1 ? "yes" : w == -2 ? "not found" : "no");
    return 0;
}
