// SPDX-License-Identifier: GPL-3.0-or-later
// An app icon's set from a compiled asset catalogue (freemac 1.409): it
// holds pictures at several sizes, at 2x, and its biggest one again at 1x
// (tests/appkit/make_car.py writes one like Stats's). The image's own size
// is the biggest size it has at 2x: Stats's welcome page, whose icon gave
// its 1x picture's size, came out 1024 points wide.
//
//   asset_icon BUNDLE
#import <AppKit/AppKit.h>

int main(int argc, char **argv)
{
    @autoreleasepool {
        if (argc < 2)
            return 2;
        NSBundle *b = [NSBundle bundleWithPath:[NSString stringWithUTF8String:argv[1]]];
        NSImage *im = [b imageForResource:@"AppIcon"];
        if (!im) {
            printf("no icon\n");
            return 1;
        }
        printf("icon: %g x %g points\n", [im size].width, [im size].height);
        NSMutableArray *sizes = [NSMutableArray array];
        for (NSImageRep *r in [im representations])
            [sizes addObject:[NSString stringWithFormat:@"%gpt/%ldpx", [r size].width, (long)[r pixelsWide]]];
        [sizes sortUsingSelector:@selector(compare:)];
        printf("pictures: %s\n", [[sizes componentsJoinedByString:@" "] UTF8String]);
        NSImage *raw = [b imageForResource:@"Raw"];
        printf("one picture: %g x %g points\n", [raw size].width, [raw size].height);
    }
    return 0;
}
