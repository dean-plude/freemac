/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry test (freemac 1.393): the file manager's older path calls, from
 * before Mac OS X 10.5, which programs still make (OpenBoard removes its
 * old files with removeFileAtPath:handler: as it starts). Each does what its
 * newer call does: a folder is made (but not its parents), a file is
 * copied, moved, linked and listed, its attributes are read and changed, a
 * symbolic link is made and read, through to its file, and the disk's
 * attributes come back. A handler hears of the path it works on and is
 * asked whether to go on after an error, with the path. */
#import <Foundation/Foundation.h>
#include <unistd.h>

@interface NSFileManager (OlderCalls)
- (BOOL)removeFileAtPath:(NSString *)path handler:(id)handler;
- (BOOL)copyPath:(NSString *)src toPath:(NSString *)dst handler:(id)handler;
- (BOOL)movePath:(NSString *)src toPath:(NSString *)dst handler:(id)handler;
- (BOOL)linkPath:(NSString *)src toPath:(NSString *)dst handler:(id)handler;
- (NSArray *)directoryContentsAtPath:(NSString *)path;
- (NSDictionary *)fileAttributesAtPath:(NSString *)path traverseLink:(BOOL)follow;
- (BOOL)changeFileAttributes:(NSDictionary *)attributes atPath:(NSString *)path;
- (NSDictionary *)fileSystemAttributesAtPath:(NSString *)path;
- (BOOL)createDirectoryAtPath:(NSString *)path attributes:(NSDictionary *)attributes;
- (BOOL)createSymbolicLinkAtPath:(NSString *)path pathContent:(NSString *)dest;
- (NSString *)pathContentOfSymbolicLinkAtPath:(NSString *)path;
@end

@interface Watcher : NSObject
@property NSMutableArray *heard;
@end
@implementation Watcher
- (void)fileManager:(NSFileManager *)fm willProcessPath:(NSString *)path
{
    [self.heard addObject:[@"working on " stringByAppendingString:[path lastPathComponent]]];
}
- (BOOL)fileManager:(NSFileManager *)fm shouldProceedAfterError:(NSDictionary *)info
{
    [self.heard addObject:[NSString stringWithFormat:@"error at %@, said %s", [info[@"Path"] lastPathComponent],
                                                     [info[@"Error"] length] ? "why" : "nothing"]];
    return NO;
}
@end

static const char *yes(BOOL b) { return b ? "yes" : "no"; }

int main(void)
{
    @autoreleasepool {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *top = [NSTemporaryDirectory() stringByAppendingPathComponent:
                                                    [NSString stringWithFormat:@"ferry-old-calls-%d", getpid()]];
        NSString *dir = [top stringByAppendingPathComponent:@"board"];
        printf("a folder with no parent: %s\n", yes([fm createDirectoryAtPath:dir attributes:nil]));
        printf("its parent: %s\n", yes([fm createDirectoryAtPath:top attributes:nil]));
        printf("then the folder: %s\n", yes([fm createDirectoryAtPath:dir attributes:nil]));
        NSString *page = [dir stringByAppendingPathComponent:@"page.svg"];
        [@"<svg/>" writeToFile:page atomically:NO encoding:NSUTF8StringEncoding error:NULL];

        Watcher *w = [Watcher new];
        w.heard = [NSMutableArray array];
        NSString *copy = [dir stringByAppendingPathComponent:@"copy.svg"];
        printf("copied: %s\n", yes([fm copyPath:page toPath:copy handler:w]));
        NSString *moved = [dir stringByAppendingPathComponent:@"moved.svg"];
        printf("moved: %s\n", yes([fm movePath:copy toPath:moved handler:w]));
        NSString *hard = [dir stringByAppendingPathComponent:@"linked.svg"];
        printf("linked: %s\n", yes([fm linkPath:page toPath:hard handler:w]));
        NSString *sym = [dir stringByAppendingPathComponent:@"pointer.svg"];
        printf("a symbolic link: %s, reads %s\n", yes([fm createSymbolicLinkAtPath:sym pathContent:@"page.svg"]),
               [[fm pathContentOfSymbolicLinkAtPath:sym] UTF8String]);
        NSArray *names = [[fm directoryContentsAtPath:dir] sortedArrayUsingSelector:@selector(compare:)];
        printf("listed: %s\n", [[names componentsJoinedByString:@" "] UTF8String]);

        NSDictionary *own = [fm fileAttributesAtPath:sym traverseLink:NO];
        NSDictionary *through = [fm fileAttributesAtPath:sym traverseLink:YES];
        printf("the link's own type is a link: %s; through it, a file of %llu bytes\n",
               yes([own[NSFileType] isEqual:NSFileTypeSymbolicLink]), [through[NSFileSize] unsignedLongLongValue]);
        printf("permissions changed: %s, now %lo\n",
               yes([fm changeFileAttributes:@{NSFilePosixPermissions : @0600} atPath:page]),
               [[fm fileAttributesAtPath:page traverseLink:NO][NSFilePosixPermissions] unsignedLongValue]);
        printf("the disk has a size: %s\n",
               yes([[fm fileSystemAttributesAtPath:dir][NSFileSystemSize] unsignedLongLongValue] > 0));

        printf("a file that isn't there removed: %s\n",
               yes([fm removeFileAtPath:[dir stringByAppendingPathComponent:@"none.svg"] handler:w]));
        printf("the folder removed: %s, still there %s\n", yes([fm removeFileAtPath:top handler:nil]),
               yes([fm fileExistsAtPath:top]));
        for (NSString *s in w.heard)
            printf("  the handler: %s\n", [s UTF8String]);
    }
    return 0;
}
