/* SPDX-License-Identifier: GPL-3.0-or-later
 * A launchd job that offers a mach service (freemac 1.289, Ferry 0.112.0),
 * as Sparkle's installer and its progress agent are: the job is submitted
 * with SMJobSubmit and starts when the first connection to its name is
 * made; it answers from another process, which SMJobCopyDictionary shows
 * as the job's PID; an error crosses the connection; the service outlives
 * a client that goes away; a name no job offers can't be reached; and
 * SMJobRemove ends the job, a second remove finding none. The same program
 * is the service when started with --serve. */
#import <Foundation/Foundation.h>
#import <ServiceManagement/ServiceManagement.h>
#include <signal.h>
#include <unistd.h>

#define LABEL @"org.freemac.ferry.machtest"
#define SERVICE @"org.freemac.ferry.machtest.service"

@protocol Mach
- (void)ping:(NSString *)word reply:(void (^)(NSString *, NSInteger))reply;
- (void)failWithReply:(void (^)(NSError *))reply;
@end

@interface Server : NSObject <Mach, NSXPCListenerDelegate>
@end
@implementation Server
- (BOOL)listener:(NSXPCListener *)l shouldAcceptNewConnection:(NSXPCConnection *)c
{
    c.exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(Mach)];
    c.exportedObject = self;
    [c resume];
    return YES;
}
- (void)ping:(NSString *)word reply:(void (^)(NSString *, NSInteger))reply
{
    reply([word stringByAppendingString:@" back"], getpid());
}
- (void)failWithReply:(void (^)(NSError *))reply
{
    reply([NSError errorWithDomain:@"org.freemac.test" code:42
                          userInfo:@{NSLocalizedDescriptionKey : @"it failed on purpose"}]);
}
@end

static NSXPCConnection *connect_to(NSString *name)
{
    NSXPCConnection *c = [[NSXPCConnection alloc] initWithMachServiceName:name options:0];
    c.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(Mach)];
    [c resume];
    return c;
}

/* one ping; the PID that answered, or 0 with the error's code printed */
static NSInteger ping(NSXPCConnection *c, NSString *word)
{
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block NSInteger who = 0;
    id<Mach> proxy = [c remoteObjectProxyWithErrorHandler:^(NSError *e) {
        printf("error: %ld\n", (long)e.code);
        dispatch_semaphore_signal(done);
    }];
    [proxy ping:word reply:^(NSString *s, NSInteger pid) {
        printf("reply: %s\n", s.UTF8String);
        who = pid;
        dispatch_semaphore_signal(done);
    }];
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC)))
        printf("no answer\n");
    return who;
}

static NSInteger job_pid(void)
{
    CFDictionaryRef d = SMJobCopyDictionary(kSMDomainUserLaunchd, (__bridge CFStringRef)LABEL);
    if (!d)
        return -1;
    NSInteger pid = [((__bridge NSDictionary *)d)[@"PID"] integerValue];
    CFRelease(d);
    return pid;
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        if (argc > 1 && !strcmp(argv[1], "--serve")) {
            static Server *s;
            static NSXPCListener *l;
            s = [Server new];
            l = [[NSXPCListener alloc] initWithMachServiceName:SERVICE];
            l.delegate = s;
            [l resume];
            dispatch_main();
        }

        NSString *me = [[NSBundle mainBundle] executablePath];
        NSDictionary *job = @{
            @"Label" : LABEL,
            @"ProgramArguments" : @[ me, @"--serve" ],
            @"MachServices" : @{SERVICE : @YES},
        };
        CFErrorRef err = NULL;
        Boolean ok = SMJobSubmit(kSMDomainUserLaunchd, (__bridge CFDictionaryRef)job, NULL, &err);
        printf("submitted: %s\n", ok ? "yes" : "no");
        printf("not running before a connection: %s\n", job_pid() == 0 ? "yes" : "no");

        NSXPCConnection *c = connect_to(SERVICE);
        NSInteger pid = ping(c, @"hello");
        printf("answered from another process: %s\n", pid > 0 && pid != getpid() ? "yes" : "no");
        printf("the job's PID is the one that answered: %s\n", job_pid() == pid ? "yes" : "no");

        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        [[c remoteObjectProxy] failWithReply:^(NSError *e) {
            printf("error crossed: %s %ld '%s'\n", e.domain.UTF8String, (long)e.code,
                   e.localizedDescription.UTF8String);
            dispatch_semaphore_signal(done);
        }];
        dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC));

        [c invalidate];
        NSXPCConnection *again = connect_to(SERVICE);
        NSInteger pid2 = ping(again, @"again");
        printf("the same service after a client left: %s\n", pid2 == pid ? "yes" : "no");
        [again invalidate];

        NSXPCConnection *nobody = connect_to(@"org.freemac.ferry.nobody");
        ping(nobody, @"anyone?");
        [nobody invalidate];

        ok = SMJobRemove(kSMDomainUserLaunchd, (__bridge CFStringRef)LABEL, NULL, true, &err);
        printf("removed: %s\n", ok ? "yes" : "no");
        printf("the service ended: %s\n", kill((pid_t)pid, 0) != 0 ? "yes" : "no");
        printf("the job is gone: %s\n", job_pid() < 0 ? "yes" : "no");
        err = NULL;
        ok = SMJobRemove(kSMDomainUserLaunchd, (__bridge CFStringRef)LABEL, NULL, true, &err);
        printf("removed again: %s, error %ld\n", ok ? "yes" : "no", err ? (long)CFErrorGetCode(err) : 0L);
    }
    return 0;
}
