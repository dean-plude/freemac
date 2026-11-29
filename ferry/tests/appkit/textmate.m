/* SPDX-License-Identifier: GPL-3.0-or-later
 * What TextMate asks of Ferry besides (freemac 1.NEXT): file URLs made
 * relative to a folder, a bundle found from an object, text tables and
 * lists, a scroll view's knob style, a view's constraints made the first
 * time it joins a window, what a scroll view shows of a small document,
 * a document view tied to its clip view sizing the scroll view, tab
 * stops, an attributed string replaced in part, a property list written
 * to a stream, activity tracing, a folder to save a new version in, the
 * standard PATH, a Mac's tar options and the ~/Library folders. */
#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#include <spawn.h>
#include <stdio.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;
void real_os_activity_initiate(const void *dso, const char *description, uint32_t flags, void (^block)(void))
    __asm__("__os_activity_initiate");

static void urls(void)
{
    NSURL *d = [NSURL fileURLWithPath:@"/tmp/docs" isDirectory:YES];
    printf("folder URL ends in a slash %d\n", [[d absoluteString] hasSuffix:@"/"]);
    NSURL *f = [NSURL fileURLWithPath:@"notes/todo.txt" relativeToURL:d];
    printf("relative: %s\n", [[f path] UTF8String]);
    NSURL *g = [[NSURL alloc] initFileURLWithPath:@"sub" isDirectory:YES relativeToURL:d];
    printf("relative folder: %s, directory %d\n", [[g path] UTF8String], [g hasDirectoryPath]);
    NSURL *h = [NSURL fileURLWithPath:@"/etc/hosts" relativeToURL:d];
    printf("absolute stays: %s\n", [[h path] UTF8String]);
}

@interface Prober : NSView
@property int updates;
@end
@implementation Prober
- (void)updateConstraints
{
    self.updates++;
    [super updateConstraints];
}
@end

@interface Sized : NSView
@property NSSize size;
@end
@implementation Sized
- (BOOL)isFlipped { return YES; }
- (NSSize)intrinsicContentSize { return self.size; }
@end

static void text_blocks(void)
{
    NSTextTable *t = [[NSTextTable alloc] init];
    [t setNumberOfColumns:2];
    NSTextTableBlock *b = [[NSTextTableBlock alloc] initWithTable:t startingRow:0 rowSpan:1 startingColumn:1
                                                       columnSpan:1];
    [b setWidth:2 type:NSTextBlockAbsoluteValueType forLayer:NSTextBlockBorder];
    [b setValue:50 type:NSTextBlockPercentageValueType forDimension:NSTextBlockWidth];
    printf("table %ld columns, block in column %ld, border %g, width %g%% %d\n", (long)[[b table] numberOfColumns],
           (long)[b startingColumn], [b widthForLayer:NSTextBlockBorder edge:NSMinXEdge],
           [b valueForDimension:NSTextBlockWidth],
           [b valueTypeForDimension:NSTextBlockWidth] == NSTextBlockPercentageValueType);
    NSTextList *l = [[NSTextList alloc] initWithMarkerFormat:NSTextListMarkerDecimal options:0];
    NSTextList *r = [[NSTextList alloc] initWithMarkerFormat:NSTextListMarkerUppercaseRoman options:0];
    printf("list markers: %s %s\n", [[l markerForItemNumber:3] UTF8String], [[r markerForItemNumber:14] UTF8String]);
    NSMutableParagraphStyle *p = [[NSMutableParagraphStyle alloc] init];
    [p setTextBlocks:@[ b ]];
    [p setTextLists:@[ l ]];
    printf("paragraph keeps %lu block, %lu list; a plain one has %lu\n", (unsigned long)[[p textBlocks] count],
           (unsigned long)[[p textLists] count], (unsigned long)[[[NSParagraphStyle defaultParagraphStyle] textBlocks] count]);
}

static void views(void)
{
    printf("no intrinsic metric %g\n", NSViewNoIntrinsicMetric);
    NSScrollView *sv = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
    [sv setHasVerticalScroller:YES];
    [sv setScrollerKnobStyle:NSScrollerKnobStyleLight];
    printf("knob style %ld, the scroller's %ld\n", (long)[sv scrollerKnobStyle],
           (long)[[sv verticalScroller] knobStyle]);
    printf("bundle from an object is the main bundle %d\n", [NSBundle bundleForClass:(Class)sv] == [NSBundle mainBundle]);

    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 300) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
    [w setContentView:root];
    Prober *pr = [[Prober alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
    pr.translatesAutoresizingMaskIntoConstraints = NO;
    [pr addConstraint:[NSLayoutConstraint constraintWithItem:pr attribute:NSLayoutAttributeWidth
                                                   relatedBy:NSLayoutRelationEqual toItem:nil
                                                   attribute:NSLayoutAttributeNotAnAttribute multiplier:1 constant:10]];
    [root addSubview:pr];
    [root layoutSubtreeIfNeeded];
    printf("updateConstraints when it joined a window %d\n", pr.updates > 0);

    /* a small document: what shows is the whole clip view */
    NSScrollView *text = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
    NSView *doc = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 16, 32)];
    [text setDocumentView:doc];
    NSRect r = [text documentVisibleRect];
    printf("visible part of a small document %gx%g\n", r.size.width, r.size.height);

    /* a gutter: its view tied to the clip view's edges, the scroll view as wide as it */
    Sized *g = [[Sized alloc] initWithFrame:NSZeroRect];
    g.translatesAutoresizingMaskIntoConstraints = NO;
    NSScrollView *gs = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    gs.documentView = g;
    for (NSNumber *a in @[ @(NSLayoutAttributeLeft), @(NSLayoutAttributeTop), @(NSLayoutAttributeRight) ])
        [gs.contentView addConstraint:[NSLayoutConstraint constraintWithItem:g attribute:[a integerValue]
                                                                   relatedBy:NSLayoutRelationEqual
                                                                      toItem:gs.contentView
                                                                   attribute:[a integerValue] multiplier:1 constant:0]];
    NSView *rest = [[NSView alloc] initWithFrame:NSZeroRect];
    for (NSView *v in @[ gs, rest ]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [root addSubview:v];
    }
    NSDictionary *views = @{@"gs" : gs, @"g" : g, @"rest" : rest};
    [root addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|[gs(==g)][rest(>=100)]|"
                                                                 options:NSLayoutFormatAlignAllTop | NSLayoutFormatAlignAllBottom
                                                                 metrics:nil views:views]];
    [root addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"V:|[rest]|" options:0 metrics:nil
                                                                   views:views]];
    g.size = NSMakeSize(30, 400);
    [g invalidateIntrinsicContentSize];
    [root layoutSubtreeIfNeeded];
    printf("gutter %g wide, its scroll view %g, the rest %g\n", g.frame.size.width, gs.frame.size.width,
           rest.frame.size.width);
}

static void core_text(void)
{
    CTTextTabRef tabs[2] = {CTTextTabCreate(kCTTextAlignmentLeft, 40, NULL),
                            CTTextTabCreate(kCTTextAlignmentRight, 120, NULL)};
    CFArrayRef a = CFArrayCreate(NULL, (const void **)tabs, 2, &kCFTypeArrayCallBacks);
    CTParagraphStyleSetting s = {kCTParagraphStyleSpecifierTabStops, sizeof a, &a};
    CTParagraphStyleRef style = CTParagraphStyleCreate(&s, 1);
    CTParagraphStyleRef copy = CTParagraphStyleCreateCopy(style);
    CFArrayRef got = NULL;
    CTParagraphStyleGetValueForSpecifier(copy, kCTParagraphStyleSpecifierTabStops, sizeof got, &got);
    CTTextTabRef second = CFArrayGetValueAtIndex(got, 1);
    printf("tab stops %ld, the second at %g, right aligned %d, its type %d\n", (long)CFArrayGetCount(got),
           CTTextTabGetLocation(second), CTTextTabGetAlignment(second) == kCTTextAlignmentRight,
           CFGetTypeID(second) == CTTextTabGetTypeID());
    CTParagraphStyleRef plain = CTParagraphStyleCreate(NULL, 0);
    CTParagraphStyleGetValueForSpecifier(plain, kCTParagraphStyleSpecifierTabStops, sizeof got, &got);
    printf("default tab stops %ld, every %g points\n", (long)CFArrayGetCount(got),
           CTTextTabGetLocation(CFArrayGetValueAtIndex(got, 0)));
}

static void core_foundation(void)
{
    CFMutableAttributedStringRef s = CFAttributedStringCreateMutable(NULL, 0);
    CFAttributedStringReplaceString(s, CFRangeMake(0, 0), CFSTR("hello world"));
    NSAttributedString *bold = [[NSAttributedString alloc] initWithString:@"there"
                                                               attributes:@{@"weight" : @"bold"}];
    CFAttributedStringReplaceAttributedString(s, CFRangeMake(6, 5), (__bridge CFAttributedStringRef)bold);
    NSAttributedString *ns = (__bridge NSAttributedString *)s;
    printf("replaced: \"%s\", new part bold %d, old part plain %d\n", [[ns string] UTF8String],
           [[ns attribute:@"weight" atIndex:7 effectiveRange:NULL] isEqual:@"bold"],
           [ns attribute:@"weight" atIndex:0 effectiveRange:NULL] == nil);

    CFWriteStreamRef ws = CFWriteStreamCreateWithAllocatedBuffers(NULL, NULL);
    CFWriteStreamOpen(ws);
    CFIndex n = CFPropertyListWrite((__bridge CFPropertyListRef)@{@"tabSize" : @4}, ws, kCFPropertyListXMLFormat_v1_0, 0, NULL);
    NSData *d = CFBridgingRelease(CFWriteStreamCopyProperty(ws, kCFStreamPropertyDataWritten));
    CFWriteStreamClose(ws);
    NSDictionary *back = [NSPropertyListSerialization propertyListWithData:d options:0 format:NULL error:NULL];
    printf("property list written: all bytes %d, reads back %d\n", n > 0 && n == (CFIndex)[d length],
           [back[@"tabSize"] intValue] == 4);
}

static void system_bits(void)
{
    __block int ran = 0;
    real_os_activity_initiate(NULL, "Save", 0, ^{ ran = 1; });
    printf("activity block ran %d\n", ran);

    int mib[2] = {8 /* CTL_USER */, 1 /* USER_CS_PATH */};
    char path[256];
    size_t len = sizeof path;
    int rc = sysctl(mib, 2, path, &len, NULL, 0);
    printf("user.cs_path %d: %s\n", rc, path);

    /* a Mac tar option, left out for this system's tar */
    NSString *home = NSHomeDirectory();
    NSString *src = [home stringByAppendingPathComponent:@"tarred.txt"];
    [@"x" writeToFile:src atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    NSString *archive = [home stringByAppendingPathComponent:@"t.tar"];
    char *argv[] = {"/usr/bin/tar", "-cf", (char *)[archive fileSystemRepresentation], "--disable-copyfile", "-C",
                    (char *)[home fileSystemRepresentation], "tarred.txt", NULL};
    pid_t pid;
    int status = -1;
    if (posix_spawn(&pid, argv[0], NULL, NULL, argv, environ) == 0)
        waitpid(pid, &status, 0);
    printf("tar with --disable-copyfile: exit %d, archive made %d\n", WIFEXITED(status) ? WEXITSTATUS(status) : -1,
           [[NSFileManager defaultManager] fileExistsAtPath:archive]);

    /* a folder beside the file's disk to save a new version in */
    NSURL *doc = [NSURL fileURLWithPath:src];
    NSError *e = nil;
    NSURL *rep = [[NSFileManager defaultManager] URLForDirectory:NSItemReplacementDirectory
                                                        inDomain:NSUserDomainMask appropriateForURL:doc
                                                          create:YES error:&e];
    struct stat a, b;
    stat([[rep path] fileSystemRepresentation], &a);
    stat([src fileSystemRepresentation], &b);
    BOOL isDir = NO;
    printf("replacement folder: made %d, empty %d, same disk %d, new each time %d\n",
           [[NSFileManager defaultManager] fileExistsAtPath:[rep path] isDirectory:&isDir] && isDir,
           [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:[rep path] error:NULL] count] == 0,
           a.st_dev == b.st_dev,
           ![[[[NSFileManager defaultManager] URLForDirectory:NSItemReplacementDirectory inDomain:NSUserDomainMask
                                            appropriateForURL:doc create:YES error:NULL] path] isEqual:[rep path]]);
    NSURL *none = [[NSFileManager defaultManager] URLForDirectory:NSItemReplacementDirectory inDomain:NSUserDomainMask
                                                appropriateForURL:nil create:YES error:&e];
    printf("with no file: nil %d, an error %d\n", none == nil, e != nil);

    /* ~/Library leads where NSSearchPath does */
    NSString *support = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES) firstObject];
    NSString *mine = [home stringByAppendingPathComponent:@"Library/Application Support/Demo"];
    [[NSFileManager defaultManager] createDirectoryAtPath:mine withIntermediateDirectories:YES attributes:nil error:NULL];
    printf("made under ~/Library, found by NSSearchPath %d\n",
           [[NSFileManager defaultManager] fileExistsAtPath:[support stringByAppendingPathComponent:@"Demo"]]);
    NSString *caches = [[NSFileManager defaultManager] destinationOfSymbolicLinkAtPath:
                                                           [home stringByAppendingPathComponent:@"Library/Caches"] error:NULL];
    printf("Caches leads to %s\n", [[caches lastPathComponent] UTF8String]);
    NSString *hidden = [NSString stringWithContentsOfFile:[home stringByAppendingPathComponent:@".hidden"]
                                                 encoding:NSUTF8StringEncoding error:NULL];
    printf("hidden: %s", [hidden UTF8String]);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        urls();
        text_blocks();
        views();
        core_text();
        core_foundation();
        system_bits();
    }
    return 0;
}
