/* A thread's pthread_t as a Mac program uses it (freemac 1.344, Ferry 0.162.0).
 *
 * A Mac's <pthread.h> lays out the start of the structure a pthread_t points
 * at, a signature and then the thread's list of cleanup handlers, and its
 * pthread_cleanup_push and pthread_cleanup_pop macros change that list in
 * place. Programs built that way (Qt's QThread, in mGBA) write through
 * pthread_self(). Ferry once handed out this system's own thread block, whose
 * second word is its table of thread-local storage, and each such write
 * overwrote it. This test writes handlers the way those macros do, mixed with
 * Ferry's own, and checks that the handle is one thing throughout: the same
 * from pthread_self, pthread_create and the Mach calls, and accepted back by
 * join, kill, getname and threadid. */
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <errno.h>
#include <sched.h>

struct handler {
    void (*routine)(void *);
    void *arg;
    struct handler *next;
};
struct mac_thread_start {
    long sig;
    struct handler *cleanup;
};

static char order[16];
static int order_n;
static void note(void *arg) { order[order_n++] = *(const char *)arg; }

static __thread int local = 7;
static pthread_t from_inside;
static uint64_t id_inside;
static volatile int checked;   /* main has looked at the running thread */

static void apple_push(struct handler *h, void (*routine)(void *), void *arg)
{
    struct mac_thread_start *self = (struct mac_thread_start *)pthread_self();
    h->routine = routine;
    h->arg = arg;
    h->next = self->cleanup;
    self->cleanup = h;
}
static void apple_pop(struct handler *h, int execute)
{
    struct mac_thread_start *self = (struct mac_thread_start *)pthread_self();
    self->cleanup = h->next;
    if (execute)
        h->routine(h->arg);
}

static void *worker(void *arg)
{
    (void)arg;
    from_inside = pthread_self();
    pthread_threadid_np(NULL, &id_inside);
    pthread_setname_np("handle test");
    printf("signature: %s\n", ((struct mac_thread_start *)pthread_self())->sig == 0x54485244 ? "THRD" : "other");

    /* pushed and popped again the way a Mac's macros do, then thread-local
     * storage and errno still in place */
    struct handler once;
    apple_push(&once, note, "x");
    apple_pop(&once, 1);
    local += 1;
    errno = EAGAIN;
    printf("after a push and pop: local %d, errno %s\n", local, errno == EAGAIN ? "kept" : "lost");

    while (!checked)
        sched_yield();

    /* still pushed when the thread exits: run newest first, both kinds */
    pthread_cleanup_push(note, "a");
    struct handler b;
    apple_push(&b, note, "b");
    pthread_cleanup_push(note, "c");
    pthread_exit((void *)42);
    pthread_cleanup_pop(0);
    pthread_cleanup_pop(0);
    return NULL;
}

int main(void)
{
    pthread_t t;
    pthread_create(&t, NULL, worker, NULL);
    void *value = NULL;
    /* pthread_kill with no signal only asks whether the thread is there */
    int alive = pthread_kill(t, 0);
    checked = 1;
    int joined = pthread_join(t, &value);
    order[order_n] = 0;
    printf("join: %d, value %ld\n", joined, (long)value);
    printf("handlers ran: %s\n", order);
    printf("same handle inside and out: %s\n", pthread_equal(t, from_inside) ? "yes" : "no");
    printf("kill 0 while running: %d\n", alive);

    pthread_t me = pthread_self();
    uint64_t id = 0, id_main = 0;
    pthread_threadid_np(me, &id);
    pthread_threadid_np(NULL, &id_main);
    printf("main thread id by handle: %s\n", id && id == id_main ? "matches" : "differs");
    printf("from its Mach port: %s\n",
           pthread_equal(pthread_from_mach_thread_np(pthread_mach_thread_np(me)), me) ? "same" : "other");
    printf("main signature: %s\n", ((struct mac_thread_start *)me)->sig == 0x54485244 ? "THRD" : "other");
    printf("worker id known inside: %s\n", id_inside ? "yes" : "no");

    char name[32] = "";
    pthread_setname_np("main test");
    pthread_getname_np(me, name, sizeof name);
    printf("name by handle: %s\n", name);
    printf("stack size by handle: %s\n", pthread_get_stacksize_np(me) > 0 ? "known" : "unknown");
    return 0;
}
