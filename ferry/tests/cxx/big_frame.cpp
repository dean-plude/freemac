// SPDX-License-Identifier: GPL-3.0-or-later
// An exception thrown through a function with a frame of 64 KB, whose
// prologue probes the stack with ___chkstk_darwin as Xcode's compilers
// write it ("push %rax; mov $size, %eax; call; sub %rax, %rsp; pop %rax").
// The compact unwind encoding the assembler gives such a function points
// one byte past the mov's immediate, so Ferry's unwinder read a size of
// billions and crashed instead of reaching the catch (Cardinal's patch
// saving, freemac 1.334). The function's frame is written out here as
// Cardinal's is, so the assembler gives it the same encoding.
#include <cstdio>
#include <stdexcept>

extern "C" void through_big_frame(void (*fn)(int), int arg);

__asm__(".text\n"
        ".globl _through_big_frame\n"
        ".p2align 4\n"
        "_through_big_frame:\n"
        ".cfi_startproc\n"
        "pushq %rbp\n"
        ".cfi_def_cfa_offset 16\n"
        "pushq %r15\n"
        ".cfi_def_cfa_offset 24\n"
        "pushq %r14\n"
        ".cfi_def_cfa_offset 32\n"
        "pushq %r13\n"
        ".cfi_def_cfa_offset 40\n"
        "pushq %r12\n"
        ".cfi_def_cfa_offset 48\n"
        "pushq %rbx\n"
        ".cfi_def_cfa_offset 56\n"
        "pushq %rax\n"
        "movl $0x100f8, %eax\n"
        "callq ____chkstk_darwin\n"
        "subq %rax, %rsp\n"
        "popq %rax\n"
        ".cfi_def_cfa_offset 65840\n"
        ".cfi_offset %rbx, -56\n"
        ".cfi_offset %r12, -48\n"
        ".cfi_offset %r13, -40\n"
        ".cfi_offset %r14, -32\n"
        ".cfi_offset %r15, -24\n"
        ".cfi_offset %rbp, -16\n"
        "movq $0x1111, %rbx\n"
        "movq $0x2222, %r12\n"
        "movq $0x3333, %r13\n"
        "movq $0x4444, %r14\n"
        "movq $0x5555, %r15\n"
        "movq $0x6666, %rbp\n"
        "movq %rdi, %rax\n"
        "movl %esi, %edi\n"
        "callq *%rax\n"
        "addq $0x100f8, %rsp\n"
        "popq %rbx\n"
        "popq %r12\n"
        "popq %r13\n"
        "popq %r14\n"
        "popq %r15\n"
        "popq %rbp\n"
        "retq\n"
        ".cfi_endproc\n");

static void maybe_throw(int n)
{
    if (n)
        throw std::runtime_error("could not get next entry");
}

int main()
{
    long rbx = 7, r12 = 8;
    __asm__ volatile("" : "+r"(rbx), "+r"(r12));
    through_big_frame(maybe_throw, 0);
    std::printf("no throw: returned\n");
    for (int i = 0; i < 3; i++) {
        try {
            through_big_frame(maybe_throw, 1);
            std::printf("not thrown\n");
        } catch (const std::exception &e) {
            std::printf("caught %d: %s\n", i, e.what());
        }
    }
    __asm__ volatile("" : "+r"(rbx), "+r"(r12));
    std::printf("callee-saved registers kept: %s\n", rbx == 7 && r12 == 8 ? "yes" : "no");
    return 0;
}
