/* SPDX-License-Identifier: GPL-3.0-or-later */
#import <Foundation/Foundation.h>
@protocol Echo
- (void)shout:(NSString *)word times:(NSInteger)n reply:(void (^)(NSString *, NSInteger))reply;
- (void)describe:(NSDictionary *)job reply:(void (^)(NSDictionary *))reply;
- (void)quit;
/* writes the line into the file handle it is given and answers how many bytes (freemac 1.309) */
- (void)write:(NSString *)line into:(NSFileHandle *)handle reply:(void (^)(NSInteger))reply;
@end
