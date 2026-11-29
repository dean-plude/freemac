/* BibDesk's calls (freemac 1.NEXT): CGLayer draws offscreen and back at the
 * context's scale, NSMapTable keeps C-callback tables of pointers and
 * integers, NSZone allocates, and mergesort sorts stably. */
#import <Foundation/Foundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>

/* Apple's stdlib.h and strings.h declare these; the SDK takes glibc's */
int mergesort(void *, size_t, size_t, int (*)(const void *, const void *));
int fls(int);
int flsl(long);

struct pair { int key, order; };
static int by_key(const void *a, const void *b)
{
    return ((const struct pair *)a)->key - ((const struct pair *)b)->key;
}

int main(void)
{
    @autoreleasepool {
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef c = CGBitmapContextCreate(NULL, 40, 40, 8, 0, rgb, kCGImageAlphaPremultipliedLast);
        CGContextScaleCTM(c, 2, 2);
        CGLayerRef layer = CGLayerCreateWithContext(c, CGSizeMake(10, 10), NULL);
        CGSize size = CGLayerGetSize(layer);
        printf("layer: %s, size %.0fx%.0f, type ok %d\n", layer ? "made" : "none", size.width, size.height,
               CFGetTypeID(layer) == CGLayerGetTypeID());
        CGContextRef lc = CGLayerGetContext(layer);
        CGContextSetRGBFillColor(lc, 1, 0, 0, 1);
        CGContextFillRect(lc, CGRectMake(0, 0, 10, 10));
        CGContextDrawLayerAtPoint(c, CGPointMake(5, 5), layer);
        CGContextDrawLayerInRect(c, CGRectMake(0, 15, 5, 5), layer);
        const unsigned char *px = CGBitmapContextGetData(c);
        size_t row = CGBitmapContextGetBytesPerRow(c);
        /* the bitmap's rows run from the top: user y 5..15 is pixels 10..30 from the bottom */
        const unsigned char *in = px + (40 - 1 - 20) * row + 20 * 4;
        const unsigned char *out = px + (40 - 1 - 2) * row + 38 * 4;
        const unsigned char *small = px + (40 - 1 - 35) * row + 5 * 4;
        printf("inside the layer: %d,%d,%d,%d; outside: %d; scaled down copy: %d\n", in[0], in[1], in[2], in[3],
               out[3], small[0]);
        CGLayerRelease(layer);
        CGContextRelease(c);
        CGColorSpaceRelease(rgb);

        NSMapTable *ints = NSCreateMapTable(NSIntegerMapKeyCallBacks, NSNonOwnedPointerMapValueCallBacks, 0);
        NSMapInsert(ints, (void *)0, "zero");
        NSMapInsert(ints, (void *)7, "seven");
        printf("integer keys: %lu, 0 -> %s, 7 -> %s, 8 -> %s\n", (unsigned long)NSCountMapTable(ints),
               (char *)NSMapGet(ints, (void *)0), (char *)NSMapGet(ints, (void *)7),
               NSMapGet(ints, (void *)8) ? "found" : "none");
        NSMapRemove(ints, (void *)0);
        NSMapEnumerator e = NSEnumerateMapTable(ints);
        void *k, *v;
        while (NSNextMapEnumeratorPair(&e, &k, &v))
            printf("left: %ld -> %s\n", (long)k, (char *)v);
        NSEndMapTableEnumeration(&e);
        NSFreeMapTable(ints);

        NSMapTable *objs = NSCreateMapTable(NSObjectMapKeyCallBacks, NSObjectMapValueCallBacks, 0);
        NSMutableString *key = [NSMutableString stringWithString:@"title"];
        NSMapInsert(objs, key, @"Volume 1");
        printf("object keys compare by value: %s\n", [(NSString *)NSMapGet(objs, @"title") UTF8String]);
        NSFreeMapTable(objs);

        int *z = NSZoneCalloc(NSDefaultMallocZone(), 4, sizeof(int));
        z = NSZoneRealloc(NULL, z, 8 * sizeof(int));
        printf("zone memory zeroed: %d, root %s\n", z[3], [NSOpenStepRootDirectory() UTF8String]);
        NSZoneFree(NULL, z);

        struct pair p[] = {{3, 0}, {1, 1}, {3, 2}, {2, 3}, {1, 4}, {3, 5}};
        int r = mergesort(p, 6, sizeof p[0], by_key);
        printf("mergesort %d:", r);
        for (int i = 0; i < 6; i++)
            printf(" %d.%d", p[i].key, p[i].order);
        printf("\nfls(0x50) %d, flsl(1) %d\n", fls(0x50), flsl(1));
    }
    return 0;
}
