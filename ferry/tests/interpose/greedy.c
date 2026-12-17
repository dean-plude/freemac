/* An allocator that takes malloc's place the way mimalloc does on a Mac:
 * not by registering a zone but with a table of pairs in __DATA,__interpose,
 * which dyld applies to every other image. Its blocks come from one arena,
 * so that the test can tell them from the system's. */
#include <malloc/malloc.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>

#define ARENA (16u << 20)
static char *arena;
static _Atomic size_t used;
static int ready;
static _Atomic int early, made, freed, own_free;

static void arena_init(void)
{
    static atomic_flag once = ATOMIC_FLAG_INIT;
    static _Atomic int done;
    if (!atomic_flag_test_and_set(&once)) {
        arena = mmap(NULL, ARENA, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
        done = 1;
    }
    while (!done)
        ;
}

int greedy_owns(const void *p) { return arena && (const char *)p >= arena && (const char *)p < arena + ARENA; }

static void *greedy_memalign(size_t align, size_t n)
{
    arena_init();
    if (!ready)
        early++;
    if (align < 16)
        align = 16;
    for (;;) {
        size_t at = used;
        size_t start = (at + 16 + align - 1) & ~(align - 1); /* 16 bytes before: the size */
        size_t end = start + ((n + 15) & ~(size_t)15);
        if (end > ARENA)
            return NULL;
        if (atomic_compare_exchange_weak(&used, &at, end)) {
            ((size_t *)(arena + start))[-1] = n;
            made++;
            return arena + start;
        }
    }
}

static size_t greedy_size(const void *p) { return greedy_owns(p) ? ((const size_t *)p)[-1] : 0; }
static void *greedy_malloc(size_t n) { return greedy_memalign(16, n); }
static void *greedy_calloc(size_t n, size_t size)
{
    void *p = greedy_memalign(16, n * size);
    if (p)
        memset(p, 0, n * size);
    return p;
}
static void greedy_free(void *p)
{
    if (!p)
        return;
    if (greedy_owns(p))
        freed++;
    else
        free(p); /* this library's own calls aren't interposed: the system's free */
}
static void *greedy_realloc(void *p, size_t n)
{
    if (p && !greedy_owns(p))
        return realloc(p, n);
    void *q = greedy_memalign(16, n);
    if (p && q) {
        size_t old = greedy_size(p);
        memcpy(q, p, old < n ? old : n);
        freed++;
    }
    return q;
}
static void *greedy_valloc(size_t n) { return greedy_memalign(4096, n); }
static size_t greedy_malloc_size(const void *p) { return greedy_owns(p) ? greedy_size(p) : malloc_size(p); }

/* the zone, for the calls that ask for one (the Mac's layout; the header keeps it opaque) */
struct zone {
    void *reserved1, *reserved2;
    size_t (*size)(void *, const void *);
    void *(*malloc)(void *, size_t);
    void *(*calloc)(void *, size_t, size_t);
    void *(*valloc)(void *, size_t);
    void (*free)(void *, void *);
    void *(*realloc)(void *, void *, size_t);
    void (*destroy)(void *);
    const char *zone_name;
    void *batch_malloc, *batch_free, *introspect;
    unsigned version;
    void *(*memalign)(void *, size_t, size_t);
    void *free_definite_size, *pressure_relief, *claimed_address;
};
static size_t z_size(void *z, const void *p) { return greedy_size(p); }
static void *z_malloc(void *z, size_t n) { return greedy_malloc(n); }
static void *z_calloc(void *z, size_t n, size_t size) { return greedy_calloc(n, size); }
static void *z_valloc(void *z, size_t n) { return greedy_valloc(n); }
static void z_free(void *z, void *p) { greedy_free(p); }
static void *z_realloc(void *z, void *p, size_t n) { return greedy_realloc(p, n); }
static void *z_memalign(void *z, size_t align, size_t n) { return greedy_memalign(align, n); }
static struct zone zone = {
    .size = z_size, .malloc = z_malloc, .calloc = z_calloc, .valloc = z_valloc, .free = z_free,
    .realloc = z_realloc, .zone_name = "greedy", .version = 9, .memalign = z_memalign,
};
static malloc_zone_t *greedy_default_zone(void) { return (malloc_zone_t *)&zone; }
const void *greedy_zone(void) { return &zone; }

struct pair {
    const void *mine, *theirs;
};
#define INTERPOSE(mine, theirs)                                                                 \
    __attribute__((used)) static const struct pair pair_##theirs __attribute__((section("__DATA,__interpose"))) = \
        {(const void *)mine, (const void *)theirs}
INTERPOSE(greedy_malloc, malloc);
INTERPOSE(greedy_calloc, calloc);
INTERPOSE(greedy_free, free);
INTERPOSE(greedy_realloc, realloc);
INTERPOSE(greedy_valloc, valloc);
INTERPOSE(greedy_malloc_size, malloc_size);
INTERPOSE(greedy_default_zone, malloc_default_zone);

/* This library's own malloc is the system's: its block isn't in the arena. */
static void *own_block;
__attribute__((constructor)) static void greedy_start(void)
{
    own_block = malloc(64);
    ready = 1;
}

int greedy_count(int which)
{
    switch (which) {
    case 0: return early;
    case 1: return made;
    case 2: return freed;
    case 3: return own_block && !greedy_owns(own_block);
    }
    return -1;
}
