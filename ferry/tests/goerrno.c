/* A program Go 1.26 built for a Mac asks for errno's address once, at each
 * thread's start, and reads it after each call into the system's library
 * without asking again (freemac 1.323, for Ollama). Ferry knows such a
 * program by its __go_buildinfo section, which this one has too, and keeps
 * that address up to date after each call. Original freemac code. */
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdio.h>
#include <unistd.h>

__attribute__((used, section("__DATA,__go_buildinfo"))) static const char buildinfo[32] = "\xff Go buildinf:";

static void *on_a_thread(void *unused)
{
    int *e = __error();
    *e = 0;
    int fd = open("/nonexistent/x", O_RDONLY);
    printf("on a thread, open of a missing file: %d, errno ENOENT: %s\n", fd, *e == ENOENT ? "yes" : "no");
    return unused;
}

int main(void)
{
    int *e = __error();
    *e = 0;
    int fd = open("/nonexistent/x", O_RDONLY);
    printf("open of a missing file: %d, errno ENOENT: %s\n", fd, *e == ENOENT ? "yes" : "no");
    *e = 0;
    long r = read(-1, NULL, 0);
    printf("read of no file: %ld, errno EBADF: %s\n", r, *e == EBADF ? "yes" : "no");
    int p[2];
    pipe(p);
    fcntl(p[0], F_SETFL, O_NONBLOCK);
    char c;
    *e = 0;
    r = read(p[0], &c, 1);
    printf("read of an empty pipe: %ld, errno EAGAIN: %s\n", r, *e == EAGAIN ? "yes" : "no");
    *e = 0;
    r = write(p[1], "x", 1);
    printf("a call that works leaves errno as it was: %ld, %d\n", r, *e);
    pthread_t t;
    pthread_create(&t, NULL, on_a_thread, NULL);
    pthread_join(t, NULL);
    return 0;
}
