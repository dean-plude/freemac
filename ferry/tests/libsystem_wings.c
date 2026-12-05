/* libSystem calls the Erlang runtime makes, for Wings 3D (freemac 1.346):
 * sysconf(_SC_IOV_MAX), posix2time and time2posix; and a program that
 * ignores SIGCHLD, whose own children are reaped when they end while a
 * child started for it by this system's libraries (here system()'s) can
 * still be waited for, as PoCL's linker is. OpenCL.framework opens. */
#include <dlfcn.h>
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

time_t posix2time(time_t t);
time_t time2posix(time_t t);

int main(void)
{
    printf("iov max positive: %d\n", sysconf(_SC_IOV_MAX) > 0);
    time_t now = time(NULL);
    printf("posix2time and time2posix keep the time: %d %d\n", posix2time(now) == now, time2posix(now) == now);

    struct sigaction ign = {0}, old;
    ign.sa_handler = SIG_IGN;
    sigaction(SIGCHLD, &ign, NULL);
    sigaction(SIGCHLD, NULL, &old);
    printf("SIGCHLD reads back as ignored: %d\n", old.sa_handler == SIG_IGN);

    pid_t pid = fork();
    if (pid == 0)
        _exit(7);
    int gone = 0;
    for (int i = 0; i < 200 && !gone; i++) {
        usleep(10000);
        gone = waitpid(pid, NULL, WNOHANG) < 0 && errno == ECHILD;
    }
    printf("an ended child of its own is reaped: %d\n", gone);

    int st = system("exit 3");
    printf("system() still gets its child's status: %d\n", st != -1 && WIFEXITED(st) && WEXITSTATUS(st) == 3);

    signal(SIGCHLD, SIG_DFL);
    sigaction(SIGCHLD, NULL, &old);
    printf("SIGCHLD back to the default: %d\n", old.sa_handler == SIG_DFL);
    pid = fork();
    if (pid == 0)
        _exit(5);
    int status = 0;
    printf("then waited for as usual: %d\n", waitpid(pid, &status, 0) == pid && WEXITSTATUS(status) == 5);

    void *cl = dlopen("/System/Library/Frameworks/OpenCL.framework/OpenCL", RTLD_NOW);
    printf("OpenCL.framework opens: %d\n", cl != NULL);
    return 0;
}
