/* Dispatch blocks (freemac 1.367, for Clipy): a block made by
 * dispatch_block_create runs once on a queue, can be waited for, and is
 * followed by its notification; one cancelled before it runs never runs,
 * and its notification still comes; dispatch_block_perform runs one at
 * once; a wait with a timeout gives up on a block that hasn't run. */
#include <Block.h>
#include <dispatch/dispatch.h>
#include <stdio.h>

int main(void)
{
    dispatch_queue_t q = dispatch_queue_create("org.freemac.blocks", DISPATCH_QUEUE_SERIAL);
    dispatch_queue_t note = dispatch_queue_create("org.freemac.blocks.note", DISPATCH_QUEUE_SERIAL);
    __block int ran = 0, noted = 0;

    dispatch_block_t b = dispatch_block_create(0, ^{ ran++; });
    dispatch_block_notify(b, note, ^{ noted++; });
    dispatch_async(q, b);
    long w = dispatch_block_wait(b, DISPATCH_TIME_FOREVER);
    dispatch_sync(note, ^{});
    printf("ran %d, wait %ld, notified %d\n", ran, w, noted);

    /* a second call of a block that has run does nothing */
    dispatch_sync(q, b);
    printf("runs once: %d\n", ran);

    __block int skipped = 0;
    dispatch_block_t c = dispatch_block_create(0, ^{ skipped++; });
    printf("cancelled before: %ld\n", dispatch_block_testcancel(c));
    dispatch_block_cancel(c);
    printf("cancelled after: %ld\n", dispatch_block_testcancel(c));
    dispatch_block_notify(c, note, ^{ noted++; });
    dispatch_async(q, c);
    dispatch_sync(q, ^{});
    dispatch_sync(note, ^{});
    printf("cancelled block ran %d times, notified %d\n", skipped, noted);

    /* waiting a short time for a block held behind a busy queue */
    dispatch_semaphore_t hold = dispatch_semaphore_create(0);
    dispatch_async(q, ^{ dispatch_semaphore_wait(hold, DISPATCH_TIME_FOREVER); });
    dispatch_block_t d = dispatch_block_create(0, ^{ ran++; });
    dispatch_async(q, d);
    printf("short wait timed out: %s\n",
           dispatch_block_wait(d, dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC)) ? "yes" : "no");
    dispatch_semaphore_signal(hold);
    printf("then it runs: %ld, ran %d\n", dispatch_block_wait(d, DISPATCH_TIME_FOREVER), ran);

    __block int now = 0;
    dispatch_block_perform(0, ^{ now = 1; });
    printf("performed at once: %d\n", now);

    dispatch_block_t e = dispatch_block_create_with_qos_class(0, 0x19 /* user-initiated */, 0, ^{ ran++; });
    e();
    printf("called directly: ran %d\n", ran);
    Block_release(b), Block_release(c), Block_release(d), Block_release(e);
    return 0;
}
