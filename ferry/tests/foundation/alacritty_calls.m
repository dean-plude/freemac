/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Alacritty, the terminal written in Rust, asks of the run loop and
 * of the system before its window shows (freemac 1.272, Alacritty 0.14.0):
 * winit's waker, a timer repeating every tenth of a microsecond that a
 * BeforeWaiting observer pushes to the far future, as a Mac's run loop
 * calls its BeforeWaiting observers before it handles a due timer; and
 * its shell started as /bin/zsh, which every Mac has, with bash standing
 * in where this system has no zsh. */
#import <Foundation/Foundation.h>
#include <float.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

static CFRunLoopTimerRef waker;
static int wakes, stops;

static void wake(CFRunLoopTimerRef t, void *info) { wakes++; }
static void before_waiting(CFRunLoopObserverRef o, CFRunLoopActivity a, void *info)
{
    if (CFRunLoopTimerGetNextFireDate(waker) < DBL_MAX) {
        CFRunLoopTimerSetNextFireDate(waker, DBL_MAX);
        stops++;
    }
}
static void finish(CFRunLoopTimerRef t, void *info) { CFRunLoopStop(CFRunLoopGetCurrent()); }

static void read_child(int fd, pid_t pid, const char *what)
{
    char buf[64] = {0};
    ssize_t n = read(fd, buf, sizeof buf - 1);
    close(fd);
    int status = 0;
    waitpid(pid, &status, 0);
    if (n > 0 && buf[n - 1] == '\n')
        buf[n - 1] = 0;
    printf("%s: \"%s\", exit %d\n", what, buf, WIFEXITED(status) ? WEXITSTATUS(status) : -1);
}

int main(void)
{
    @autoreleasepool {
        CFRunLoopRef loop = CFRunLoopGetCurrent();
        waker = CFRunLoopTimerCreate(NULL, DBL_MAX, 0.0000001, 0, 0, wake, NULL);
        CFRunLoopAddTimer(loop, waker, kCFRunLoopCommonModes);
        CFRunLoopObserverRef o = CFRunLoopObserverCreate(NULL, kCFRunLoopBeforeWaiting, true, 0, before_waiting, NULL);
        CFRunLoopAddObserver(loop, o, kCFRunLoopCommonModes);
        CFRunLoopTimerRef end = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent() + 0.2, 0, 0, 0, finish, NULL);
        CFRunLoopAddTimer(loop, end, kCFRunLoopDefaultMode);
        CFRunLoopTimerSetNextFireDate(waker, -DBL_MAX);   /* winit's "wake now" */
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 5, false);
        printf("the observer stopped the waker: %s\n", stops >= 1 ? "yes" : "no");
        printf("the waker fired a few times, not without end: %s\n", wakes <= 3 ? "yes" : "no");
        CFRunLoopTimerInvalidate(waker);
        CFRunLoopObserverInvalidate(o);
        CFRelease(waker); CFRelease(o); CFRelease(end);

        /* the shell, as Alacritty starts it: fork and exec */
        int p[2];
        pipe(p);
        fflush(stdout);
        pid_t pid = fork();
        if (pid == 0) {
            dup2(p[1], 1);
            close(p[0]);
            char *argv[] = {"/bin/zsh", "-fc", "exec -a -shell /bin/sh -c 'echo started'", NULL};
            execve("/bin/zsh", argv, environ);
            _exit(127);
        }
        close(p[1]);
        read_child(p[0], pid, "exec of /bin/zsh");

        /* and through posix_spawn */
        pipe(p);
        fflush(stdout);
        posix_spawn_file_actions_t fa;
        posix_spawn_file_actions_init(&fa);
        posix_spawn_file_actions_adddup2(&fa, p[1], 1);
        posix_spawn_file_actions_addclose(&fa, p[0]);
        char *argv[] = {"zsh", "-fc", "echo spawned", NULL};
        int rc = posix_spawn(&pid, "/bin/zsh", &fa, NULL, argv, environ);
        posix_spawn_file_actions_destroy(&fa);
        close(p[1]);
        if (rc == 0)
            read_child(p[0], pid, "posix_spawn of /bin/zsh");
        else
            printf("posix_spawn of /bin/zsh: %s\n", strerror(rc));
    }
    return 0;
}
