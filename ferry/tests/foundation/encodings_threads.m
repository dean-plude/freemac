/* Text in an encoding this system converts through ICU (Mac Roman, Latin-2),
 * made on many threads at once from the start, as AltTab does on its
 * dispatch queues. Before 1.299 a thread that asked while another was
 * still opening the converter was told the encoding wasn't here, and got
 * nil back about half the time. */
#import <Foundation/Foundation.h>
#include <stdatomic.h>

int main(void)
{
    @autoreleasepool {
        NSStringEncoding encodings[] = {NSMacOSRomanStringEncoding, NSISOLatin2StringEncoding,
                                        NSUTF8StringEncoding};
        const char *names[] = {"Mac Roman", "Latin-2", "UTF-8"};
        for (int e = 0; e < 3; e++) {
            __block atomic_int nils = 0;
            NSStringEncoding enc = encodings[e];
            dispatch_apply(4000, dispatch_get_global_queue(0, 0), ^(size_t i) {
                @autoreleasepool {
                    if (![NSString stringWithCString:"'ab  '" encoding:enc])
                        atomic_fetch_add(&nils, 1);
                }
            });
            printf("%s on many threads: %d of 4000 came back nil\n", names[e], (int)nils);
        }
    }
    return 0;
}
