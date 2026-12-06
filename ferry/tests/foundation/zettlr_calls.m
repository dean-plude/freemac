/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Zettlr and the pandoc it carries ask of a Mac (freemac 1.354): a
 * language identifier made canonical, as Chromium's spelling languages are,
 * and a terabyte of address space reserved at once, as the runtime pandoc
 * is written in does before it touches any of it. */
#import <Foundation/Foundation.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <mach/vm_map.h>
#include <stdio.h>

static void lang(NSString *s)
{
    printf("%s -> %s\n", [s UTF8String], [[NSLocale canonicalLanguageIdentifierFromString:s] UTF8String]);
}

/* reserved, its first and last pages written and read back, then given up */
static void check(const char *how, kern_return_t kr, unsigned long long addr, unsigned long long size)
{
    if (kr != KERN_SUCCESS) {
        printf("%s: refused (%d)\n", how, kr);
        return;
    }
    volatile char *p = (volatile char *)(uintptr_t)addr;
    p[0] = 'a';
    p[size - 1] = 'z';
    printf("%s: reserved, ends usable: %s\n", how, p[0] == 'a' && p[size - 1] == 'z' ? "yes" : "no");
}

int main(void)
{
    @autoreleasepool {
        lang(@"en_US");
        lang(@"en-us");
        lang(@"zh_hans_CN");
        lang(@"de");
        lang(@"pt_BR_POSIX");

        const unsigned long long tb = 1ULL << 40;
        vm_address_t a = 0;
        kern_return_t kr = vm_allocate(mach_task_self(), &a, tb, VM_FLAGS_ANYWHERE);
        check("vm_allocate 1 TB", kr, a, tb);
        if (kr == KERN_SUCCESS)
            vm_deallocate(mach_task_self(), a, tb);

        mach_vm_address_t b = 0;
        kr = mach_vm_allocate(mach_task_self(), &b, tb, VM_FLAGS_ANYWHERE);
        check("mach_vm_allocate 1 TB", kr, b, tb);
        if (kr == KERN_SUCCESS)
            mach_vm_deallocate(mach_task_self(), b, tb);

        mach_vm_address_t c = 0;
        kr = mach_vm_map(mach_task_self(), &c, tb, 0, VM_FLAGS_ANYWHERE, MACH_PORT_NULL, 0, FALSE,
                         VM_PROT_READ | VM_PROT_WRITE, VM_PROT_ALL, VM_INHERIT_DEFAULT);
        check("mach_vm_map 1 TB", kr, c, tb);
        if (kr == KERN_SUCCESS)
            mach_vm_deallocate(mach_task_self(), c, tb);
    }
    return 0;
}
