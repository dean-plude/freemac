/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Sequel Ace needed (freemac 1.307):
 *   - a Boolean in a NIBArchive nib, NS.boolval, reads as YES or NO, not 0
 *     (its fields' "continuously updates value" binding option);
 *   - a string class of the app's own that keeps its characters in
 *     -initWithCharactersNoCopy:length:freeWhenDone: is given them by
 *     -initWithCharacters:length: (its SQL parser);
 *   - a cell's attributed string carries the cell's font, so its -size is
 *     the width the cell needs (its table names);
 *   - NSTextStorage's words, characters and paragraphs (its query editor);
 *   - a pop-up cell of the app's own that tracks the mouse decides what a
 *     press does ("Run Current");
 *   - -tableColumns is the table's own array, which shrinks as columns are
 *     removed (emptying the results table hung on a copy);
 *   - a header cell given an attributed title draws it in its own fonts. */
#import <Cocoa/Cocoa.h>

/* ---- a small NIBArchive, written here byte by byte ---------------------- */

static void put_varint(NSMutableData *d, uint32_t n)
{
    for (;;) {
        uint8_t b = n & 0x7f;
        n >>= 7;
        if (!n) {
            b |= 0x80;
            [d appendBytes:&b length:1];
            return;
        }
        [d appendBytes:&b length:1];
    }
}

static void put32(NSMutableData *d, uint32_t v) { [d appendBytes:&v length:4]; }

static NSData *small_nib(void)
{
    /* keys */
    const char *keys[] = {"on", "off", "count", "NS.boolval", "NS.intval"};
    /* classes: 0 NSObject, 1 NSNumber */
    const char *classes[] = {"NSObject", "NSNumber"};
    /* values: (key, type, payload); types 0 int8, 4 false, 5 true, 10 object */
    NSMutableData *values = [NSMutableData data];
    struct { uint32_t key; uint8_t type; uint32_t ref; } v[] = {
        {0, 10, 1}, {1, 10, 2}, {2, 10, 3},   /* object 0: on, off, count */
        {3, 5, 0},                            /* object 1: true */
        {3, 4, 0},                            /* object 2: false */
        {4, 0, 7},                            /* object 3: 7 */
    };
    for (int i = 0; i < 6; i++) {
        put_varint(values, v[i].key);
        [values appendBytes:&v[i].type length:1];
        if (v[i].type == 10)
            put32(values, v[i].ref);
        else if (v[i].type == 0) {
            int8_t b = (int8_t)v[i].ref;
            [values appendBytes:&b length:1];
        }
    }
    NSMutableData *objects = [NSMutableData data];
    uint32_t o[][3] = {{0, 0, 3}, {1, 3, 1}, {1, 4, 1}, {1, 5, 1}};
    for (int i = 0; i < 4; i++)
        for (int j = 0; j < 3; j++)
            put_varint(objects, o[i][j]);
    NSMutableData *keyTable = [NSMutableData data];
    for (int i = 0; i < 5; i++) {
        put_varint(keyTable, (uint32_t)strlen(keys[i]));
        [keyTable appendBytes:keys[i] length:strlen(keys[i])];
    }
    NSMutableData *classTable = [NSMutableData data];
    for (int i = 0; i < 2; i++) {
        put_varint(classTable, (uint32_t)strlen(classes[i]) + 1);
        put_varint(classTable, 0);
        [classTable appendBytes:classes[i] length:strlen(classes[i]) + 1];
    }
    NSMutableData *nib = [NSMutableData dataWithBytes:"NIBArchive" length:10];
    uint32_t start = 10 + 40;
    uint32_t h[10] = {1, 10, 4, start, 5, start + (uint32_t)[objects length], 6, 0, 2, 0};
    h[7] = h[5] + (uint32_t)[keyTable length];
    h[9] = h[7] + (uint32_t)[values length];
    for (int i = 0; i < 10; i++)
        put32(nib, h[i]);
    [nib appendData:objects];
    [nib appendData:keyTable];
    [nib appendData:values];
    [nib appendData:classTable];
    return nib;
}

/* ---- a string class that keeps its own characters ---------------------- */

@interface OwnString : NSString {
    unichar *_c;
    NSUInteger _n;
}
@end
@implementation OwnString
- (instancetype)initWithCharactersNoCopy:(unichar *)c length:(NSUInteger)n freeWhenDone:(BOOL)f
{
    if ((self = [super init])) {
        _c = c;
        _n = n;
    }
    return self;
}
- (NSUInteger)length { return _n; }
- (unichar)characterAtIndex:(NSUInteger)i { return _c[i]; }
- (void)dealloc
{
    free(_c);
    [super dealloc];
}
- (NSString *)shout { return [[self uppercaseString] stringByAppendingString:@"!"]; }
@end

/* ---- a pop-up cell that runs its action on a press --------------------- */

static int pressed;
@interface RunCell : NSPopUpButtonCell
@end
@implementation RunCell
- (BOOL)trackMouse:(NSEvent *)e inRect:(NSRect)r ofView:(NSView *)v untilMouseUp:(BOOL)up
{
    pressed++;
    return YES;
}
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        Class nibClass = NSClassFromString(@"ANibArchive");
        NSKeyedUnarchiver *u = [[nibClass alloc] initForReadingWithData:small_nib()];
        id on = [u decodeObjectForKey:@"on"], off = [u decodeObjectForKey:@"off"], count = [u decodeObjectForKey:@"count"];
        printf("nib Booleans: on %d, off %d, count %d\n", [on boolValue], [off boolValue], [count intValue]);

        unichar hi[] = {'s', 'e', 'l', 'e', 'c', 't'};
        OwnString *s = [[OwnString alloc] initWithCharacters:hi length:6];
        printf("own string: %s, kept its class %d, %s\n", [s UTF8String], [s isKindOfClass:[OwnString class]],
               [[s shout] UTF8String]);
        NSString *plain = [[NSString alloc] initWithCharacters:hi length:3];
        printf("plain string: %s\n", [plain UTF8String]);

        NSTextFieldCell *cell = [[NSTextFieldCell alloc] initTextCell:@"customers"];
        [cell setFont:[NSFont systemFontOfSize:20]];
        NSAttributedString *as = [cell attributedStringValue];
        NSFont *f = [as attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
        printf("cell's attributed string in its font: %g pt, wider than at 11 pt: %d\n", [f pointSize],
               [as size].width > [@"customers" sizeWithAttributes:@{NSFontAttributeName : [NSFont systemFontOfSize:11]}].width);

        NSTextStorage *ts = [[NSTextStorage alloc] initWithString:@"SELECT name FROM fruit;\nSELECT 1"];
        printf("words %lu, paragraphs %lu, characters %lu, runs %lu, second word %s\n",
               (unsigned long)[[ts words] count], (unsigned long)[[ts paragraphs] count],
               (unsigned long)[[ts characters] count], (unsigned long)[[ts attributeRuns] count],
               [[[[ts words] objectAtIndex:1] string] UTF8String]);

        NSPopUpButton *b = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 200, 22) pullsDown:NO];
        [b setCell:[[RunCell alloc] initTextCell:@"Run Current" pullsDown:NO]];
        [b mouseDown:nil];
        printf("the app's cell had the press: %d\n", pressed);

        NSTableView *t = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
        for (int i = 0; i < 3; i++)
            [t addTableColumn:[[NSTableColumn alloc] initWithIdentifier:[NSString stringWithFormat:@"c%d", i]]];
        NSArray *cols = [t tableColumns];
        int rounds = 0;
        while ([cols count] && rounds < 10) {
            [t removeTableColumn:[cols firstObject]];
            rounds++;
        }
        printf("columns emptied in %d rounds, %ld left\n", rounds, (long)[t numberOfColumns]);

        NSTableColumn *c = [[NSTableColumn alloc] initWithIdentifier:@"name"];
        NSMutableAttributedString *title = [[NSMutableAttributedString alloc]
            initWithString:@"name" attributes:@{NSFontAttributeName : [NSFont systemFontOfSize:11]}];
        [title appendAttributedString:[[NSAttributedString alloc] initWithString:@" VARCHAR"
            attributes:@{NSFontAttributeName : [NSFont systemFontOfSize:8], NSForegroundColorAttributeName : [NSColor grayColor]}]];
        [[c headerCell] setAttributedStringValue:title];
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:120 pixelsHigh:20
            bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
        [[c headerCell] drawInteriorWithFrame:NSMakeRect(0, 0, 120, 20) inView:nil];
        [NSGraphicsContext restoreGraphicsState];
        int inked = 0, right = 0;
        for (int x = 0; x < 120; x++)
            for (int y = 0; y < 20; y++)
                if ([[rep colorAtX:x y:y] alphaComponent] > 0.5) {
                    inked++;
                    right = x;
                }
        /* drawn all in the header's 11 pt font it would reach further */
        CGFloat uniform = 6 + [@"name VARCHAR" sizeWithAttributes:@{NSFontAttributeName : [NSFont systemFontOfSize:11]}].width;
        printf("header title drawn: %d, its type smaller: %d\n", inked > 20, right < uniform - 8);
    }
    return 0;
}
