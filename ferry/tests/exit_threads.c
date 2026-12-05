/* Ferry test: several threads calling exit at the same moment. On a Mac
 * the first one ends the process and the exit handlers run once
 * (UltiMaker Cura's CuraEngine, whose worker threads all exit on a bad
 * setting, freemac 1.328). */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

/* a Mac has no pthread barrier: a count under a lock */
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t ready = PTHREAD_COND_INITIALIZER;
static int waiting;
enum { N = 8 };
static int handled;

static void handler(void)
{
    handled++;
    usleep(20000);
    printf("exit handlers ran %d time%s\n", handled, handled == 1 ? "" : "s");
}

static void *worker(void *arg)
{
    (void)arg;
    pthread_mutex_lock(&lock);
    if (++waiting == N)
        pthread_cond_broadcast(&ready);
    while (waiting < N)
        pthread_cond_wait(&ready, &lock);
    pthread_mutex_unlock(&lock);
    exit(2);
}

int main(void)
{
    atexit(handler);
    pthread_t t[N];
    for (int i = 0; i < N; i++)
        pthread_create(&t[i], NULL, worker, NULL);
    for (int i = 0; i < N; i++)
        pthread_join(t[i], NULL);
    puts("not reached");
    return 0;
}
