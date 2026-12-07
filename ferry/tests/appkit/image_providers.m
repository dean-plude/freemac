/* SPDX-License-Identifier: GPL-3.0-or-later
 * Pictures read through a sequential or direct data provider and written
 * through a data consumer (freemac 1.377, Ferry 0.193.0). Qt's HEIF and
 * JPEG 2000 image plugins, loaded by every Qt app (Veusz first), read and
 * write pictures this way and ask a source for its main image. A 4x2
 * picture is made here, written as PNG to a consumer, and read back from
 * both kinds of provider. */
#import <Cocoa/Cocoa.h>
#import <ImageIO/ImageIO.h>

struct reader {
    NSData *data;
    size_t at;
    int released;
};

static size_t get_bytes(void *info, void *buffer, size_t count)
{
    struct reader *r = info;
    size_t left = r->data.length - r->at;
    if (count > left)
        count = left;
    if (count > 3) /* a few bytes at a time, as a stream would */
        count = 3;
    memcpy(buffer, (const char *)r->data.bytes + r->at, count);
    r->at += count;
    return count;
}
static off_t skip_forward(void *info, off_t count)
{
    ((struct reader *)info)->at += count;
    return count;
}
static void rewind_bytes(void *info) { ((struct reader *)info)->at = 0; }
static void release_info(void *info) { ((struct reader *)info)->released++; }
static size_t bytes_at(void *info, void *buffer, off_t position, size_t count)
{
    struct reader *r = info;
    if (count > 5)
        count = 5;
    if ((size_t)position + count > r->data.length)
        count = r->data.length - (size_t)position;
    memcpy(buffer, (const char *)r->data.bytes + position, count);
    return count;
}

static size_t put_bytes(void *info, const void *buffer, size_t count)
{
    [(__bridge NSMutableData *)info appendBytes:buffer length:count];
    return count;
}

static void describe(const char *how, CGDataProviderRef provider)
{
    CGImageSourceRef source = CGImageSourceCreateWithDataProvider(provider, NULL);
    CGImageRef image = source ? CGImageSourceCreateImageAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), NULL)
                              : NULL;
    printf("%s: main image %zu, %zux%zu\n", how, source ? CGImageSourceGetPrimaryImageIndex(source) : (size_t)99,
           image ? CGImageGetWidth(image) : 0, image ? CGImageGetHeight(image) : 0);
    if (image)
        CGImageRelease(image);
    if (source)
        CFRelease(source);
}

int main(void)
{
    @autoreleasepool {
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(NULL, 4, 2, 8, 0, rgb, kCGImageAlphaPremultipliedFirst);
        CGContextSetRGBFillColor(ctx, 0, 0, 1, 1);
        CGContextFillRect(ctx, CGRectMake(0, 0, 4, 2));
        CGImageRef picture = CGBitmapContextCreateImage(ctx);

        NSMutableData *out = [NSMutableData data];
        CGDataConsumerCallbacks put = { put_bytes, NULL };
        CGDataConsumerRef consumer = CGDataConsumerCreate((__bridge void *)out, &put);
        CGImageDestinationRef dest = CGImageDestinationCreateWithDataConsumer(consumer, CFSTR("public.png"), 1, NULL);
        CGImageDestinationAddImage(dest, picture, NULL);
        bool written = CGImageDestinationFinalize(dest);
        CFRelease(dest);
        CGDataConsumerRelease(consumer);
        printf("written to the consumer: %s, PNG: %s\n", written ? "yes" : "no",
               out.length > 8 && memcmp(out.bytes, "\x89PNG", 4) == 0 ? "yes" : "no");

        struct reader r = { out, 0, 0 };
        CGDataProviderSequentialCallbacks seq = { 0, get_bytes, skip_forward, rewind_bytes, release_info };
        CGDataProviderRef provider = CGDataProviderCreateSequential(&r, &seq);
        describe("sequential", provider);
        CGDataProviderRelease(provider);
        printf("sequential info released: %d\n", r.released);

        struct reader d = { out, 0, 0 };
        CGDataProviderDirectCallbacks direct = { 0, NULL, NULL, bytes_at, release_info };
        provider = CGDataProviderCreateDirect(&d, (off_t)out.length, &direct);
        describe("direct", provider);
        CGDataProviderRelease(provider);
        printf("direct info released: %d\n", d.released);

        printf("orientation key: %s\n", [(__bridge NSString *)kCGImagePropertyOrientation UTF8String]);
        CGImageRelease(picture);
        CGContextRelease(ctx);
        CGColorSpaceRelease(rgb);
    }
    return 0;
}
