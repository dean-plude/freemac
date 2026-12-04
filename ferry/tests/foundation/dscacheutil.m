/* dscacheutil as Gas Mask runs it (freemac 1.317): a Mac program that
 * starts /usr/bin/dscacheutil, which this system lacks, gets Ferry's
 * stand-in, which flushes the name cache and looks up a host. */
#import <Foundation/Foundation.h>

static NSString *run(NSArray *args, int *status)
{
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:@"/usr/bin/dscacheutil"];
    [task setArguments:args];
    NSPipe *pipe = [NSPipe pipe];
    [task setStandardOutput:pipe];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    [task launch];
    NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    *status = [task terminationStatus];
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

int main(void)
{
    @autoreleasepool {
        int status;
        /* Gas Mask's own call, through launchedTaskWithLaunchPath: */
        NSTask *flush = [NSTask launchedTaskWithLaunchPath:@"/usr/bin/dscacheutil" arguments:@[ @"-flushcache" ]];
        [flush waitUntilExit];
        printf("flushcache: %d\n", [flush terminationStatus]);
        NSString *out = run(@[ @"-q", @"host", @"-a", @"name", @"localhost" ], &status);
        printf("query: %d, %s\n", status,
               [out containsString:@"name: localhost\nip_address: 127.0.0.1\n"] ? "finds 127.0.0.1" : [out UTF8String]);
        out = run(@[ @"-nonsense" ], &status);
        printf("unknown: %d, %lu bytes out\n", status, (unsigned long)[out length]);
    }
    return 0;
}
