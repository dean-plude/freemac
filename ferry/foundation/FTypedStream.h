/* FTypedStream.h: a reader for NSArchiver's typedstream archives (freemac 1.NEXT). */
#import <Foundation/Foundation.h>

@interface FTypedStream : NSObject
+ (BOOL)isTypedStream:(NSData *)data;
- (instancetype)initWithData:(NSData *)data coder:(NSCoder *)coder;
/* Reads the next value as the given type; an object comes back retained. */
- (void)decode:(const char *)type at:(void *)out;
- (BOOL)atEnd;
/* Whether the archive was cut short or malformed somewhere. */
- (BOOL)failed;
- (NSInteger)versionForClassName:(NSString *)name;
@end
