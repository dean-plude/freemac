/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * One heap for the whole process, as on a Mac (freemac 1.273).
 *
 * malloc_zone(3) and malloc_zone_register(3) describe a Mac's heap: every
 * malloc in a process, the system's own libraries' included, comes from
 * the default zone, the first one registered. A program can put a zone of
 * its own first, and Firefox does: its allocator (mozjemalloc, in
 * libmozglue) registers "jemalloc_zone" at start, and from then on the
 * program frees, with its own free(), blocks that the system's calls made
 * (a path from realpath(3), a string from asprintf(3)). Its free reads its
 * own bookkeeping at the block's address, so a block from this system's
 * heap crashes it.
 *
 * So while a program's own zone is first, this process's malloc family
 * serves every new block from that zone: Ferry's frameworks, this system's
 * libraries and the program alike. A block is given back to whichever
 * heap made it, found as a Mac finds a block's zone (malloc_zone_from_ptr:
 * ask the zone for the block's size; 0 means not its). Blocks made before
 * the zone came first stay in this system's heap. Ferry's own zones use
 * this system's heap directly (ferry_heap_system_*), so a program zone that
 * hands some sizes back to the zone it displaced can't loop.
 *
 * This system's libc++ and libc++abi, which serve a Mac program's C++
 * (src/cxx.c), are opened to look among themselves first, so their malloc
 * would be this system's C library's, not this file's: their operator new
 * gives a Mac program's std::string its memory. ferry_heap_bind_cxx points
 * their calls of the malloc family here.
 */
#define _GNU_SOURCE
#include "ferry.h"
#include <dlfcn.h>
#include <elf.h>
#include <link.h>
#include <sys/mman.h>
#include <unistd.h>
#include <errno.h>
#include <malloc.h>
#include <stdatomic.h>
#include <stddef.h>
#include <string.h>

void *__libc_malloc(size_t);
void __libc_free(void *);
void *__libc_calloc(size_t, size_t);
void *__libc_realloc(void *, size_t);
void *__libc_memalign(size_t, size_t);
void *__libc_valloc(size_t);
void *__libc_pvalloc(size_t);

/* the start of a Mac malloc_zone_t, as <malloc/malloc.h> lays it out */
struct heap_zone {
    void *reserved1, *reserved2;
    size_t (*size)(struct heap_zone *, const void *);
    void *(*malloc)(struct heap_zone *, size_t);
    void *(*calloc)(struct heap_zone *, size_t, size_t);
    void *(*valloc)(struct heap_zone *, size_t);
    void (*free)(struct heap_zone *, void *);
    void *(*realloc)(struct heap_zone *, void *, size_t);
    void (*destroy)(struct heap_zone *);
    const char *zone_name;
    void *batch_malloc, *batch_free, *introspect;
    unsigned version;
    void *(*memalign)(struct heap_zone *, size_t, size_t); /* version 5 and later */
};

static _Atomic(struct heap_zone *) serving; /* the program's zone while it is first */
static _Atomic(struct heap_zone *) holding; /* the last such zone: it may still own blocks */

/* libc_more.c calls this whenever the list of zones changes, with the first zone if it's the
 * program's own, otherwise NULL */
static int zone_is_interposed;

void ferry_heap_set_program_zone(void *zone)
{
    if (zone_is_interposed)   /* (loader.c: that zone is the heap for good) */
        return;
    struct heap_zone *z = zone;
    if (z && (!z->size || !z->malloc || !z->free))
        z = NULL;
    if (z)
        atomic_store(&holding, z);
    atomic_store(&serving, z);
}

/* loader.c: the zone of a library that takes malloc's place by interposing
 * (mimalloc in Roblox, freemac 1.441). It serves from now on, whatever
 * zones the program registers after. */
void ferry_heap_set_interposed_zone(void *zone)
{
    ferry_heap_set_program_zone(zone);
    if (atomic_load(&serving) == (struct heap_zone *)zone && zone)
        zone_is_interposed = 1;
}

/* A zone's calls are code built for a Mac, which finds the running thread
 * at gs; a thread a Linux library started (a renderer's, a font loader's)
 * has the gs of the thread that started it until it is given its own
 * (pthread.c). mimalloc keeps each thread's heap there: two threads on one
 * heap handed out nothing, or the same block twice (Roblox, freemac 1.441).
 * So a thread gets its own slots before its first call into a zone. */
static __thread char thread_ready;
static inline void ready_thread(void)
{
    if (!thread_ready) {
        thread_ready = 1;
        ferry_thread_tsd_init();
    }
}

static inline struct heap_zone *zone_serving(void)
{
    struct heap_zone *z = atomic_load_explicit(&serving, memory_order_acquire);
    if (z)
        ready_thread();
    return z;
}

static struct heap_zone *owner(const void *p)
{
    struct heap_zone *z = atomic_load_explicit(&holding, memory_order_acquire);
    if (!p || !z)
        return NULL;
    ready_thread();
    return z->size(z, p) ? z : NULL;
}

static size_t system_usable(void *p)
{
    static size_t (*usable)(void *);
    if (!usable)
        usable = (size_t (*)(void *))dlsym(RTLD_NEXT, "malloc_usable_size");
    return usable ? usable(p) : 0;
}

void *ferry_heap_system_malloc(size_t n) { return __libc_malloc(n); }
void *ferry_heap_system_calloc(size_t n, size_t size) { return __libc_calloc(n, size); }
void *ferry_heap_system_realloc(void *p, size_t n) { return __libc_realloc(p, n); }
void *ferry_heap_system_valloc(size_t n) { return __libc_valloc(n); }
void *ferry_heap_system_memalign(size_t align, size_t n) { return __libc_memalign(align, n); }
void ferry_heap_system_free(void *p) { __libc_free(p); }
size_t ferry_heap_system_usable(void *p) { return p ? system_usable(p) : 0; }

static void *zone_memalign(struct heap_zone *z, size_t align, size_t n)
{
    if (align <= 16)
        return z->malloc(z, n);
    if (z->version >= 5 && z->memalign)
        return z->memalign(z, align, n);
    return __libc_memalign(align, n);
}

void *malloc(size_t n)
{
    struct heap_zone *z = zone_serving();
    return z ? z->malloc(z, n) : __libc_malloc(n);
}

/* Where a Mac program's images are loaded: its static storage. A block
 * there is no zone's, and a Mac's free(3) reports such a block only to a
 * debugger and leaves it alone. Flameshot registers a static converter
 * with Qt, which deletes every converter it holds as the application
 * object goes; this system's free would stop the program on it (freemac
 * 1.351). Ranges are only added, each one before the count that shows it. */
#define MAX_IMAGE_RANGES 1024
static struct {
    uintptr_t lo, hi;
} image_ranges[MAX_IMAGE_RANGES];
static _Atomic int nimage_ranges;
static _Atomic uintptr_t images_lo = UINTPTR_MAX, images_hi;

void ferry_heap_note_image(const void *base, size_t size)
{
    static atomic_flag lock = ATOMIC_FLAG_INIT;
    while (atomic_flag_test_and_set_explicit(&lock, memory_order_acquire))
        ;
    int n = atomic_load_explicit(&nimage_ranges, memory_order_relaxed);
    if (n < MAX_IMAGE_RANGES && size) {
        uintptr_t lo = (uintptr_t)base, hi = lo + size;
        image_ranges[n].lo = lo;
        image_ranges[n].hi = hi;
        if (lo < atomic_load_explicit(&images_lo, memory_order_relaxed))
            atomic_store_explicit(&images_lo, lo, memory_order_relaxed);
        if (hi > atomic_load_explicit(&images_hi, memory_order_relaxed))
            atomic_store_explicit(&images_hi, hi, memory_order_relaxed);
        atomic_store_explicit(&nimage_ranges, n + 1, memory_order_release);
    }
    atomic_flag_clear_explicit(&lock, memory_order_release);
}

static int in_image(const void *p)
{
    uintptr_t a = (uintptr_t)p;
    int n = atomic_load_explicit(&nimage_ranges, memory_order_acquire);
    if (!n || a < atomic_load_explicit(&images_lo, memory_order_relaxed) ||
        a >= atomic_load_explicit(&images_hi, memory_order_relaxed))
        return 0;
    for (int i = 0; i < n; i++)
        if (a >= image_ranges[i].lo && a < image_ranges[i].hi)
            return 1;
    return 0;
}

void free(void *p)
{
    if (!p)
        return;
    struct heap_zone *z = owner(p);
    if (z)
        z->free(z, p);
    else if (in_image(p)) {
        if (ferry_verbose)
            fprintf(stderr, "ferry: free(%p): a block in the program's static storage, not the heap; "
                            "left alone, as on a Mac\n", p);
    }
    else
        __libc_free(p);
}

void *calloc(size_t n, size_t size)
{
    struct heap_zone *z = zone_serving();
    if (z && z->calloc)
        return z->calloc(z, n, size);
    return __libc_calloc(n, size);
}

void *realloc(void *p, size_t n)
{
    if (!p)
        return malloc(n);
    struct heap_zone *z = owner(p);
    if (z) {
        if (z->realloc)
            return z->realloc(z, p, n);
        void *q = z->malloc(z, n);
        if (q) {
            size_t old = z->size(z, p);
            memcpy(q, p, old < n ? old : n);
            z->free(z, p);
        }
        return q;
    }
    return __libc_realloc(p, n); /* a block of this system's heap stays in it */
}

void *memalign(size_t align, size_t n)
{
    struct heap_zone *z = zone_serving();
    return z ? zone_memalign(z, align, n) : __libc_memalign(align, n);
}

void *aligned_alloc(size_t align, size_t n) { return memalign(align, n); }

int posix_memalign(void **out, size_t align, size_t n)
{
    if (!align || (align & (align - 1)) || align % sizeof(void *))
        return EINVAL;
    void *p = memalign(align, n);
    if (!p)
        return ENOMEM;
    *out = p;
    return 0;
}

void *valloc(size_t n)
{
    struct heap_zone *z = zone_serving();
    if (z && z->valloc)
        return z->valloc(z, n);
    return z ? zone_memalign(z, 4096, n) : __libc_valloc(n);
}

void *pvalloc(size_t n)
{
    struct heap_zone *z = zone_serving();
    return z ? valloc((n + 4095) & ~(size_t)4095) : __libc_pvalloc(n);
}

size_t malloc_usable_size(void *p)
{
    if (!p)
        return 0;
    struct heap_zone *z = owner(p);
    return z ? z->size(z, p) : system_usable(p);
}

/* ---- libc++'s calls of the malloc family ------------------------------------------------- */

static const struct {
    const char *name;
    void *to;
} heap_calls[] = {
    {"malloc", (void *)malloc},     {"free", (void *)free},
    {"calloc", (void *)calloc},     {"realloc", (void *)realloc},
    {"memalign", (void *)memalign}, {"aligned_alloc", (void *)aligned_alloc},
    {"posix_memalign", (void *)posix_memalign}, {"valloc", (void *)valloc},
    {"malloc_usable_size", (void *)malloc_usable_size},
};

static void bind_relocs(uintptr_t base, const ElfW(Rela) *r, size_t bytes, const ElfW(Sym) *syms,
                        const char *strs)
{
    long page = sysconf(_SC_PAGESIZE);
    for (size_t i = 0; i < bytes / sizeof *r; i++) {
        unsigned long type = ELF64_R_TYPE(r[i].r_info);
        if (type != R_X86_64_JUMP_SLOT && type != R_X86_64_GLOB_DAT)
            continue;
        const char *name = strs + syms[ELF64_R_SYM(r[i].r_info)].st_name;
        for (size_t k = 0; k < sizeof heap_calls / sizeof heap_calls[0]; k++)
            if (!strcmp(name, heap_calls[k].name)) {
                void **slot = (void **)(base + r[i].r_offset);
                if (*slot == heap_calls[k].to)
                    break;
                uintptr_t start = (uintptr_t)slot & ~(uintptr_t)(page - 1);
                /* the slot may be in the part made read-only after loading (RELRO) */
                if (mprotect((void *)start, (size_t)page, PROT_READ | PROT_WRITE) == 0)
                    *slot = heap_calls[k].to;
                break;
            }
    }
}

static int bind_one(struct dl_phdr_info *info, size_t size, void *data)
{
    (void)size; (void)data;
    const char *name = info->dlpi_name;
    if (!name || (!strstr(name, "libc++") && !strstr(name, "libunwind")))
        return 0;
    uintptr_t base = info->dlpi_addr;
    const ElfW(Dyn) *dyn = NULL;
    for (int i = 0; i < info->dlpi_phnum; i++)
        if (info->dlpi_phdr[i].p_type == PT_DYNAMIC)
            dyn = (const ElfW(Dyn) *)(base + info->dlpi_phdr[i].p_vaddr);
    if (!dyn)
        return 0;
    uintptr_t symtab = 0, strtab = 0, rela = 0, jmprel = 0;
    size_t relasz = 0, pltrelsz = 0;
    for (; dyn->d_tag != DT_NULL; dyn++)
        switch (dyn->d_tag) {
        case DT_SYMTAB: symtab = dyn->d_un.d_ptr; break;
        case DT_STRTAB: strtab = dyn->d_un.d_ptr; break;
        case DT_RELA: rela = dyn->d_un.d_ptr; break;
        case DT_RELASZ: relasz = dyn->d_un.d_val; break;
        case DT_JMPREL: jmprel = dyn->d_un.d_ptr; break;
        case DT_PLTRELSZ: pltrelsz = dyn->d_un.d_val; break;
        }
    /* the loader usually adjusts these by the load address; a read-only dynamic section isn't */
#define AT(a) ((a) && (a) < base ? (a) + base : (a))
    symtab = AT(symtab); strtab = AT(strtab); rela = AT(rela); jmprel = AT(jmprel);
#undef AT
    if (!symtab || !strtab)
        return 0;
    if (rela)
        bind_relocs(base, (const ElfW(Rela) *)rela, relasz, (const ElfW(Sym) *)symtab, (const char *)strtab);
    if (jmprel)
        bind_relocs(base, (const ElfW(Rela) *)jmprel, pltrelsz, (const ElfW(Sym) *)symtab, (const char *)strtab);
    return 0;
}

void ferry_heap_bind_cxx(void) { dl_iterate_phdr(bind_one, NULL); }
