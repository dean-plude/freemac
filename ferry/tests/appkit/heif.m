// HEIF pictures (freemac 1.299): AltTab ships its preferences' pictures as
// .heic files beside @2x in their names and shows one with NSImage
// imageNamed:. A 16x8 picture, blue on the left and red on the right,
// made for this test, is read by this system's libheif. Without libheif and
// its HEVC reader the test says so and passes.
#import <Cocoa/Cocoa.h>
#import <ImageIO/ImageIO.h>

static const char *colour(NSBitmapImageRep *rep, int x, int y)
{
    NSColor *c = [[rep colorAtX:x y:y] colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    if (c.blueComponent > 0.6 && c.redComponent < 0.3)
        return "blue";
    if (c.redComponent > 0.7 && c.blueComponent < 0.3)
        return "red";
    return "other";
}

int main(void)
{
    @autoreleasepool {
        NSString *data = [NSString stringWithUTF8String:getenv("FERRY_TEST_DATA")];
        NSString *file = [data stringByAppendingPathComponent:@"heif-sample.heic"];
        NSData *bytes = [NSData dataWithContentsOfFile:file];
        CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)bytes, NULL);
        CGImageRef cg = source ? CGImageSourceCreateImageAtIndex(source, 0, NULL) : NULL;
        if (!cg) {
            printf("no HEIF reader here (libheif and its libde265 plugin)\n");
            return 0;
        }
        printf("type %s, %zux%zu\n", [(__bridge NSString *)CGImageSourceGetType(source) UTF8String],
               CGImageGetWidth(cg), CGImageGetHeight(cg));
        CGImageRelease(cg);
        CFRelease(source);

        NSImage *im = [[NSImage alloc] initWithContentsOfFile:file];
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithData:[im TIFFRepresentation]];
        printf("NSImage %gx%g: left %s, right %s\n", im.size.width, im.size.height, colour(rep, 2, 4),
               colour(rep, 13, 4));

        // as AltTab's bundle holds them: name@2x.heic, asked for by name
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"heif-test.bundle"];
        NSString *res = [dir stringByAppendingPathComponent:@"Contents/Resources"];
        [[NSFileManager defaultManager] removeItemAtPath:dir error:nil];
        [[NSFileManager defaultManager] createDirectoryAtPath:res withIntermediateDirectories:YES attributes:nil error:nil];
        [bytes writeToFile:[res stringByAppendingPathComponent:@"thumbnails_light@2x.heic"] atomically:YES];
        [@{@"CFBundleIdentifier" : @"org.freemac.test.heif"}
            writeToFile:[dir stringByAppendingPathComponent:@"Contents/Info.plist"]
             atomically:YES];
        NSBundle *bundle = [NSBundle bundleWithPath:dir];
        NSImage *named = [bundle imageForResource:@"thumbnails_light"];
        printf("by name: %s, %gx%g\n", named ? "found" : "missing", named.size.width, named.size.height);
        printf("image types include public.heic: %s\n",
               [[NSImage imageTypes] containsObject:@"public.heic"] ? "yes" : "no");
        [[NSFileManager defaultManager] removeItemAtPath:dir error:nil];
    }
    return 0;
}
