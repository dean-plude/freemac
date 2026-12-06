/* SPDX-License-Identifier: GPL-3.0-or-later
 * What MusicBrainz Picard, a PyQt 6 tagger, needs besides (freemac 1.373,
 * Ferry 0.189.0): Qt 6's Mac style draws a tree's branch arrows through
 * an NSButtonCell set to the disclosure bezel, so that cell draws a small
 * triangle, pointing right when closed and down when open, and no push
 * button; AVFAudio, the audio half of AVFoundation that PyObjC loads by its
 * path before AVFoundation and MediaPlayer; and the MediaPlayer item and
 * Now Playing names that Picard's player reads from PyObjC's wrapper. */
#import <Cocoa/Cocoa.h>
#include <dlfcn.h>

/* draws the cell into a clear 20 by 20 bitmap and says what it painted */
static NSBitmapImageRep *draw(NSButtonCell *cell)
{
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:20 pixelsHigh:20
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
        bytesPerRow:80 bitsPerPixel:32];
    memset([rep bitmapData], 0, 80 * 20);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    [cell drawBezelWithFrame:NSMakeRect(0, 0, 20, 20) inView:nil];
    [NSGraphicsContext restoreGraphicsState];
    return rep;
}

static void describe(const char *what, NSBitmapImageRep *rep)
{
    const unsigned char *p = [rep bitmapData];
    int painted = 0, bright = 0, minx = 20, maxx = -1, miny = 20, maxy = -1;
    for (int y = 0; y < 20; y++)
        for (int x = 0; x < 20; x++) {
            const unsigned char *px = p + y * 80 + x * 4;
            if (px[3] < 64) continue;
            painted++;
            if (px[0] > 230 && px[1] > 230 && px[2] > 230) bright++;
            if (x < minx) minx = x;
            if (x > maxx) maxx = x;
            if (y < miny) miny = y;
            if (y > maxy) maxy = y;
        }
    /* which way the triangle points: the side where its painted pixels
       bunch up is its broad end */
    int left = 0, right = 0, top = 0, bottom = 0;
    for (int y = 0; y < 20; y++)
        for (int x = 0; x < 20; x++) {
            if (p[y * 80 + x * 4 + 3] < 64) continue;
            if (x < (minx + maxx + 1) / 2) left++; else if (x > (minx + maxx) / 2) right++;
            if (y < (miny + maxy + 1) / 2) top++; else if (y > (miny + maxy) / 2) bottom++;
        }
    const char *broad = abs(left - right) > abs(top - bottom) ? (left > right ? "left" : "right")
                                                              : (top > bottom ? "top" : "bottom");
    printf("%s: %s, %s, no bigger than 13 points %s, %s white, broad end at the %s\n", what,
           painted ? "painted" : "nothing painted",
           painted < 120 ? "a small mark" : "a filled shape",
           maxx - minx < 14 && maxy - miny < 14 ? "yes" : "no",
           bright ? "some" : "none of it", broad);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSButtonCell *cell = [[NSButtonCell alloc] initTextCell:@""];
        [cell setButtonType:NSButtonTypeOnOff];
        [cell setBezelStyle:NSBezelStyleDisclosure];
        [cell setBordered:YES];
        [cell setState:NSControlStateValueOff];
        NSBitmapImageRep *closed = draw(cell);
        describe("closed disclosure cell", closed);
        [cell setState:NSControlStateValueOn];
        NSBitmapImageRep *open = draw(cell);
        describe("open disclosure cell", open);
        printf("open and closed differ: %s\n", memcmp([open bitmapData], [closed bitmapData], 80 * 20) ? "yes" : "no");
        [cell setTransparent:YES];
        NSBitmapImageRep *clear = draw(cell);
        int any = 0;
        for (int i = 0; i < 80 * 20; i += 4) any |= [clear bitmapData][i + 3];
        printf("a transparent cell paints nothing: %s\n", any ? "no" : "yes");

        void *audio = dlopen("/System/Library/Frameworks/AVFAudio.framework/AVFAudio", RTLD_LAZY);
        printf("AVFAudio by its path: %s\n", audio ? "loads" : dlerror());
        NSBundle *bundle = [NSBundle bundleWithPath:@"/System/Library/Frameworks/AVFAudio.framework"];
        printf("AVFAudio as a bundle: %s\n", bundle && [bundle load] ? "loads" : "missing");

        void *mp = dlopen("/System/Library/Frameworks/MediaPlayer.framework/MediaPlayer", RTLD_LAZY);
        printf("MediaPlayer by its path: %s\n", mp ? "loads" : dlerror());
        const char *names[] = {"MPMediaItemPropertyComposer", "MPMediaItemPropertyDiscNumber",
                               "MPMediaItemPropertyReleaseDate", "MPMediaItemPropertyAssetURL",
                               "MPMediaItemPropertyAlbumArtistPersistentID", "MPNowPlayingInfoPropertyChapterNumber",
                               "MPNowPlayingInfoPropertyAssetURL", "MPNowPlayingInfoCollectionIdentifier", NULL};
        for (int i = 0; names[i]; i++) {
            void *sym = mp ? dlsym(mp, names[i]) : NULL;
            NSString *value = sym ? *(__unsafe_unretained NSString **)sym : nil;
            printf("%s = %s\n", names[i], value ? [value UTF8String] : "(missing)");
        }
    }
    return 0;
}
