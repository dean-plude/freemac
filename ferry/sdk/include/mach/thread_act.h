/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry SDK: stopping a thread of one's own process and reading its
 * registers (freemac 1.NEXT, for garbage collectors such as
 * JavaScriptCore's). Written for freemac from Apple's public Mach
 * documentation; not Apple's header. Implemented in
 * ferry/src/libc_electron.c by a signal of Ferry's own. */
#ifndef _FERRY_MACH_THREAD_ACT_H_
#define _FERRY_MACH_THREAD_ACT_H_
#include <stdint.h>

__FERRY_BEGIN

typedef mach_port_t thread_t;
typedef mach_port_t thread_act_t;
typedef int thread_state_flavor_t;
typedef natural_t *thread_state_t;

#define x86_THREAD_STATE64 4
#define x86_FLOAT_STATE64 5
#define x86_THREAD_STATE 7

typedef struct {
    uint64_t __rax, __rbx, __rcx, __rdx, __rdi, __rsi, __rbp, __rsp;
    uint64_t __r8, __r9, __r10, __r11, __r12, __r13, __r14, __r15;
    uint64_t __rip, __rflags, __cs, __fs, __gs;
} x86_thread_state64_t;
#define x86_THREAD_STATE64_COUNT ((mach_msg_type_number_t)(sizeof(x86_thread_state64_t) / sizeof(int)))

/* the FXSAVE image of the floating-point and vector registers, after two
 * reserved words and before one more */
typedef struct {
    int __fpu_reserved[2];
    unsigned char __fxsave[512];
    int __fpu_reserved1;
} x86_float_state64_t;
#define x86_FLOAT_STATE64_COUNT ((mach_msg_type_number_t)(sizeof(x86_float_state64_t) / sizeof(int)))

kern_return_t thread_suspend(thread_act_t thread);
kern_return_t thread_resume(thread_act_t thread);
kern_return_t thread_get_state(thread_act_t thread, thread_state_flavor_t flavor, thread_state_t state,
                               mach_msg_type_number_t *count);

__FERRY_END
#endif
