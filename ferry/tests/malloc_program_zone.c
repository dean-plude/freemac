/* A program's own malloc zone, put first (freemac 1.273): while it is
 * first, malloc itself comes from it, as on a Mac (Firefox's mozjemalloc
 * frees blocks that system calls made). Chromium's PartitionAlloc, in every
 * Electron app, is left out: this system's malloc keeps serving. */
#include <malloc/malloc.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* the start of a Mac malloc zone, as a program fills one in */
struct zone {
    void *reserved1, *reserved2;
    size_t (*size)(struct zone *, const void *);
    void *(*malloc)(struct zone *, size_t);
    void *(*calloc)(struct zone *, size_t, size_t);
    void *(*valloc)(struct zone *, size_t);
    void (*free)(struct zone *, void *);
    void *(*realloc)(struct zone *, void *, size_t);
    void (*destroy)(struct zone *);
    const char *zone_name;
    void *batch_malloc, *batch_free, *introspect;
    unsigned version;
    void *(*memalign)(struct zone *, size_t, size_t);
    void (*free_definite_size)(struct zone *, void *, size_t);
    size_t (*pressure_relief)(struct zone *, size_t);
    int (*claimed_address)(struct zone *, void *);
};

static malloc_zone_t *def;
static int mallocs, frees;

/* blocks of its own: the default zone's, with a mark in front */
#define MARK 0x5a6f6e65u
static size_t z_size(struct zone *z, const void *p)
{
    (void)z;
    return p && ((const unsigned *)p)[-4] == MARK ? ((const size_t *)p)[-1] : 0;
}
static void *z_malloc(struct zone *z, size_t n)
{
    (void)z;
    unsigned char *b = malloc_zone_malloc(def, n + 16);
    if (!b)
        return NULL;
    ((unsigned *)b)[0] = MARK;
    ((size_t *)b)[1] = n;
    mallocs++;
    return b + 16;
}
static void *z_calloc(struct zone *z, size_t a, size_t b)
{
    void *p = z_malloc(z, a * b);
    if (p)
        memset(p, 0, a * b);
    return p;
}
static void z_free(struct zone *z, void *p)
{
    (void)z;
    if (!p)
        return;
    frees++;
    ((unsigned *)p)[-4] = 0;
    malloc_zone_free(def, (unsigned char *)p - 16);
}
static void *z_realloc(struct zone *z, void *p, size_t n)
{
    void *q = z_malloc(z, n);
    if (q && p) {
        size_t old = z_size(z, p);
        memcpy(q, p, old < n ? old : n);
        z_free(z, p);
    }
    return q;
}

static void first_then_back(struct zone *mine)
{
    malloc_zone_register((malloc_zone_t *)mine);
    malloc_zone_unregister(def);
    malloc_zone_register(def);
    char *p = malloc(40);
    strcpy(p, "a block");
    int from_mine = z_size(mine, p) != 0;
    free(p);
    printf("%s first: malloc from it %s, its mallocs %d, frees %d\n", mine->zone_name, from_mine ? "yes" : "no",
           mallocs, frees);
    malloc_zone_unregister((malloc_zone_t *)mine);
    mallocs = frees = 0;
}

int main(void)
{
    def = malloc_default_zone();
    static struct zone mine = {.size = z_size, .malloc = z_malloc, .calloc = z_calloc, .free = z_free,
                               .realloc = z_realloc, .zone_name = "CountingZone", .version = 9};
    first_then_back(&mine);
    mine.zone_name = "PartitionAlloc";
    first_then_back(&mine);
    char *q = malloc(16);
    strcpy(q, "back");
    printf("%s to this system's malloc\n", q);
    free(q);
    return 0;
}
