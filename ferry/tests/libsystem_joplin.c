/* A refused connection, as Joplin finds its free port (freemac 1.355): the
 * program starts a non-blocking connect, waits for the socket to be
 * writable, with kqueue or with poll, then reads SO_ERROR. A Mac keeps the
 * error until that read; without it libuv took the refused connection for a
 * made one and Joplin said every port was in use. */
#include <stdio.h>
#include <string.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <unistd.h>
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/event.h>
#include <sys/socket.h>

/* a port on the loopback that nothing listens on */
static int closed_port(void)
{
    int s = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in a = {0};
    a.sin_len = sizeof a; a.sin_family = AF_INET;
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    socklen_t l = sizeof a;
    bind(s, (struct sockaddr *)&a, sizeof a);
    getsockname(s, (struct sockaddr *)&a, &l);
    close(s);
    return ntohs(a.sin_port);
}

static int start_connect(int port)
{
    int s = socket(AF_INET, SOCK_STREAM, 0);
    fcntl(s, F_SETFL, O_NONBLOCK);
    struct sockaddr_in a = {0};
    a.sin_len = sizeof a; a.sin_family = AF_INET; a.sin_port = htons(port);
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    int r = connect(s, (struct sockaddr *)&a, sizeof a);
    printf("connect: %s\n", r == 0 ? "made at once" :
           errno == EINPROGRESS ? "in progress" : errno == ECONNREFUSED ? "refused at once" : "other");
    return s;
}

static void read_error(int s, const char *how)
{
    int e = -1;
    socklen_t l = sizeof e;
    int g = getsockopt(s, SOL_SOCKET, SO_ERROR, &e, &l);
    printf("%s: SO_ERROR %d, refused: %s\n", how, g, e == ECONNREFUSED ? "yes" : "no");
    e = -1;
    getsockopt(s, SOL_SOCKET, SO_ERROR, &e, &l);
    printf("%s: read again: %d\n", how, e);
}

int main(void)
{
    int port = closed_port();

    int s = start_connect(port);
    int kq = kqueue();
    struct kevent ev, out;
    EV_SET(&ev, s, EVFILT_WRITE, EV_ADD, 0, 0, NULL);
    kevent(kq, &ev, 1, NULL, 0, NULL);
    struct timespec ts = {5, 0};
    int n = kevent(kq, NULL, 0, &out, 1, &ts);
    printf("kevent: %d, EOF: %s, error kept: %s\n", n, n > 0 && (out.flags & EV_EOF) ? "yes" : "no",
           n > 0 && out.fflags == ECONNREFUSED ? "yes" : "no");
    read_error(s, "kqueue");
    close(kq);
    close(s);

    s = start_connect(port);
    struct pollfd p = {s, POLLOUT, 0};
    n = poll(&p, 1, 5000);
    printf("poll: %d\n", n);
    read_error(s, "poll");
    close(s);
    return 0;
}
