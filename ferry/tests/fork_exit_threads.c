/* SPDX-License-Identifier: GPL-3.0-or-later
 * exit in a child forked from a process with two threads (freemac 1.380).
 * The child has only the thread that forked, so an exit handler that waits
 * for the other one, as GLib's waits for its D-Bus thread, would wait for
 * ever; ONLYOFFICE's save forks such a child and waited on it. The child
 * ends, with what it printed written out, and the parent's own exit runs
 * as before. */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <unistd.h>

static pthread_mutex_t held = PTHREAD_MUTEX_INITIALIZER;
static pthread_mutex_t ready_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t ready = PTHREAD_COND_INITIALIZER;
static int holding, parent_done;

static void *holder(void *arg)
{
    (void)arg;
    pthread_mutex_lock(&held);
    pthread_mutex_lock(&ready_lock);
    holding = 1;
    pthread_cond_signal(&ready);
    pthread_mutex_unlock(&ready_lock);
    for (;;)
        pause();
    return NULL;
}

/* waits for the other thread: in the child it never comes */
static void handler(void)
{
    if (parent_done)
        return;
    pthread_mutex_lock(&held);
}

int main(void)
{
    pthread_t t;
    pthread_create(&t, NULL, holder, NULL);
    pthread_mutex_lock(&ready_lock);
    while (!holding)
        pthread_cond_wait(&ready, &ready_lock);
    pthread_mutex_unlock(&ready_lock);
    atexit(handler);

    int out[2];
    pipe(out);
    pid_t pid = fork();
    if (pid == 0) {
        alarm(10);   /* in case it does wait */
        dup2(out[1], 1);
        printf("printed by the child, no newline");
        exit(7);
    }
    close(out[1]);
    char buf[128];
    ssize_t n = read(out[0], buf, sizeof buf - 1);
    buf[n > 0 ? n : 0] = 0;
    int status;
    waitpid(pid, &status, 0);
    printf("child: %s\n", WIFEXITED(status) ? "exited" : "killed");
    printf("its status: %d\n", WIFEXITED(status) ? WEXITSTATUS(status) : WTERMSIG(status));
    printf("its output: %s\n", buf);
    parent_done = 1;
    return 0;
}
