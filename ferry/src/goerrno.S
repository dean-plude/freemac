/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Calls from a Go program that read errno the Go 1.26 way (goerrno.c): the
 * call is made, Ferry's errno is brought up to date, and the call returns
 * to the program. The return address is kept on a short per-thread stack
 * rather than the machine stack, so arguments the program put on the stack
 * stay where the call expects them.
 *
 * In: %r11 the call. Everything else as the program called it.
 * Original freemac code.
 */
#define DEPTH 32

    .text
    .globl ferry_go_call
    .type ferry_go_call, @function
ferry_go_call:
    pushq %rax                          /* %al: vector registers of a varargs call */
    movq %fs:ferry_go_depth@tpoff, %rax
    cmpq $DEPTH, %rax
    jae 2f
    movq 8(%rsp), %r10                  /* the return address */
    movq %r10, %fs:ferry_go_ret@tpoff(,%rax,8)
    incq %rax
    movq %rax, %fs:ferry_go_depth@tpoff
    popq %rax
    addq $8, %rsp                       /* the stack as the program had it */
    call *%r11
    subq $48, %rsp
    movq %rax, 0(%rsp)
    movq %rdx, 8(%rsp)
    movdqu %xmm0, 16(%rsp)
    movdqu %xmm1, 32(%rsp)
    call ferry_sync_errno
    movq 0(%rsp), %rax
    movq 8(%rsp), %rdx
    movdqu 16(%rsp), %xmm0
    movdqu 32(%rsp), %xmm1
    addq $48, %rsp
    /* read the return address before giving its place up, so that a signal
     * handler's call in between can't take it */
    movq %fs:ferry_go_depth@tpoff, %r10
    decq %r10
    movq %fs:ferry_go_ret@tpoff(,%r10,8), %r11
    movq %r10, %fs:ferry_go_depth@tpoff
    jmp *%r11
2:  popq %rax                           /* too deep: just the call */
    jmp *%r11
    .size ferry_go_call, .-ferry_go_call

    .section .note.GNU-stack, "", @progbits
