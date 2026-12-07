/* What ImHex 1.38 asks of the system (freemac 1.381): its menu bar is made
 * by GLFW as the app finishes launching, which GLFW lets happen only when
 * the app hasn't finished yet; the C library's fmtcheck, 128-bit
 * conversions and ctype helpers; the unwind tables of an image; the file
 * mapped at an address; and writing to its own memory. */
#import <Cocoa/Cocoa.h>
#include <mach/mach.h>
#include <mach/vm_map.h>
#include <stdio.h>
#include <string.h>
#include <xlocale.h>

int ___tolower_l(int, locale_t);
int ___toupper_l(int, locale_t);
int proc_regionfilename(int pid, uint64_t address, void *buffer, uint32_t buffersize);
struct dyld_unwind_sections {
    const void *mh;
    const void *dwarf_section;
    uintptr_t dwarf_section_length;
    const void *compact_unwind_section;
    uintptr_t compact_unwind_section_length;
};
bool _dyld_find_unwind_sections(void *addr, struct dyld_unwind_sections *info);

@interface Delegate : NSObject <NSApplicationDelegate>
@end
@implementation Delegate
- (void)applicationWillFinishLaunching:(NSNotification *)n
{
    printf("will finish: finished yet %d\n", [[NSRunningApplication currentApplication] isFinishedLaunching]);
    NSMenu *bar = [[NSMenu alloc] init];
    [bar addItem:[[NSMenuItem alloc] init]];
    [NSApp setMainMenu:bar];
}
- (void)applicationDidFinishLaunching:(NSNotification *)n
{
    [NSApp stop:nil];
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0
                                       timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0]
             atStart:YES];
}
@end

static __int128 big(double d) { return (__int128)d; }
static unsigned __int128 ubig(double d) { return (unsigned __int128)d; }
static double from_big(__int128 v) { return (double)v; }
static long double from_ubig_l(unsigned __int128 v) { return (long double)v; }

static int code_here(void) { return 1; }

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        Delegate *d = [[Delegate alloc] init];
        [NSApp setDelegate:d];
        printf("before run: finished %d\n", [[NSRunningApplication currentApplication] isFinishedLaunching]);
        if (![[NSRunningApplication currentApplication] isFinishedLaunching])
            [NSApp run];
        printf("after run: finished %d, menu items %ld\n",
               [[NSRunningApplication currentApplication] isFinishedLaunching], (long)[[NSApp mainMenu] numberOfItems]);
        printf("index of a missing title: %ld\n", (long)[[NSApp mainMenu] indexOfItemWithTitle:@"Nope"]);

        printf("fmtcheck same: %s\n", !strcmp(fmtcheck("%d of %s", "%d items in %s"), "%d of %s") ? "theirs" : "ours");
        printf("fmtcheck swapped: %s\n", !strcmp(fmtcheck("%s of %d", "%d items in %s"), "%d items in %s") ? "ours" : "theirs");
        printf("fmtcheck fewer: %s\n", !strcmp(fmtcheck("items", "%d items"), "items") ? "theirs" : "ours");
        printf("fmtcheck more: %s\n", !strcmp(fmtcheck("%d %d", "%d"), "%d") ? "ours" : "theirs");
        printf("fmtcheck star: %s\n", !strcmp(fmtcheck("%*s!", "%*s"), "%*s!") ? "theirs" : "ours");
        printf("fmtcheck long: %s\n", !strcmp(fmtcheck("%d", "%ld"), "%ld") ? "ours" : "theirs");

        volatile double half = -2.5e20, large = 3.0e30, other = 1.0e25;
        __int128 b = big(half);
        printf("128-bit: %s, back %.3g, unsigned %.3g, long double %.3Lg\n", b < 0 ? "negative" : "positive",
               from_big(b), (double)ubig(large), from_ubig_l(ubig(other)));

        locale_t c = newlocale(LC_ALL_MASK, "C", NULL);
        printf("ctype: %c %c\n", ___tolower_l('Q', c), ___toupper_l('q', c));
        freelocale(c);

        struct dyld_unwind_sections u;
        bool found = _dyld_find_unwind_sections((void *)code_here, &u);
        printf("unwind tables: found %d, header %d, tables %d\n", found, u.mh != NULL,
               (u.compact_unwind_section_length > 0) || (u.dwarf_section_length > 0));
        printf("not code: %d\n", _dyld_find_unwind_sections((void *)8, &u));

        char path[1024] = "";
        int n = proc_regionfilename(getpid(), (uint64_t)(uintptr_t)strlen, path, sizeof path);
        printf("a library's code is in a file: %s\n", n > 0 && path[0] == '/' ? "yes" : "no");
        static char heap_word[8] = "abc";
        n = proc_regionfilename(getpid(), (uint64_t)(uintptr_t)&n, path, sizeof path);
        printf("the stack is in no file: %d\n", n);

        const char news[4] = "xyz";
        kern_return_t k = vm_write(mach_task_self(), (vm_address_t)heap_word, (vm_offset_t)news, 3);
        printf("vm_write: %d, now \"%s\"\n", k, heap_word);

        vm_address_t a = 0;
        vm_size_t size = 0;
        natural_t depth = 0;
        int info[32];
        mach_msg_type_number_t count = 19;
        printf("region walk ends: %d\n", vm_region_recurse_64(mach_task_self(), &a, &size, &depth, info, &count) != 0);
    }
    return 0;
}
