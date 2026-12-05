/* Notices for ports shared between two processes (freemac 1.345, Brave):
 * a receive right that came from another process, which kept a send right,
 * gets no no-senders notice while that process lives, as Chromium's
 * channels ask for one before their peer first writes, and gets it when the
 * process ends; the notice
 * comes from the kernel (a zero audit token); the other process's port
 * becomes a dead name with a dead-name notice that carries a reference of
 * its own; and a dead name can still be sent in a message, arriving as
 * MACH_PORT_DEAD. */
#include <mach/mach.h>
#include <mach/port.h>
#include <servers/bootstrap.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

typedef struct {
    mach_msg_header_t header;
    int value;
} small_msg;

typedef struct {
    mach_msg_header_t header;
    mach_msg_body_t body;
    mach_msg_port_descriptor_t port;
} port_msg;

static void service_name(char *out, size_t n, int pid) { snprintf(out, n, "org.freemac.test.MachNotices.%d", pid); }

static kern_return_t send_small(mach_port_t to, mach_msg_type_name_t disp, mach_port_t reply,
                                mach_msg_type_name_t rdisp, int id, int value)
{
    small_msg m;
    memset(&m, 0, sizeof m);
    m.header.msgh_bits = MACH_MSGH_BITS(disp, rdisp);
    m.header.msgh_size = sizeof m;
    m.header.msgh_remote_port = to;
    m.header.msgh_local_port = reply;
    m.header.msgh_id = id;
    m.value = value;
    return mach_msg(&m.header, MACH_SEND_MSG, sizeof m, 0, MACH_PORT_NULL, 0, MACH_PORT_NULL);
}

static kern_return_t send_port_reply(mach_port_t to, mach_port_t reply, mach_port_t port,
                                     mach_msg_type_name_t disp, int id)
{
    port_msg m;
    memset(&m, 0, sizeof m);
    m.header.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, reply ? MACH_MSG_TYPE_MAKE_SEND : 0) |
                         MACH_MSGH_BITS_COMPLEX;
    m.header.msgh_size = sizeof m;
    m.header.msgh_remote_port = to;
    m.header.msgh_local_port = reply;
    m.header.msgh_id = id;
    m.body.msgh_descriptor_count = 1;
    m.port = (mach_msg_port_descriptor_t){port, 0, 0, disp, MACH_MSG_PORT_DESCRIPTOR};
    return mach_msg(&m.header, MACH_SEND_MSG, sizeof m, 0, MACH_PORT_NULL, 0, MACH_PORT_NULL);
}

static kern_return_t send_port(mach_port_t to, mach_port_t port, mach_msg_type_name_t disp, int id)
{
    return send_port_reply(to, MACH_PORT_NULL, port, disp, id);
}

static int child(void)
{
    char name[128];
    service_name(name, sizeof name, getppid());
    mach_port_t server = MACH_PORT_NULL;
    if (bootstrap_look_up(bootstrap_port, name, &server) != KERN_SUCCESS)
        return 1;
    /* a port of ours: we keep a send right and give the parent the receive right */
    mach_port_t mine, theirs;
    mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &mine);
    mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &theirs);
    mach_port_insert_right(mach_task_self(), theirs, theirs, MACH_MSG_TYPE_MAKE_SEND);
    if (send_port_reply(server, mine, theirs, MACH_MSG_TYPE_MOVE_RECEIVE, 100))
        return 2;

    /* wait for the go-ahead, then say hello on the parent's port and end */
    struct {
        small_msg m;
        mach_msg_trailer_t t;
    } g;
    if (mach_msg(&g.m.header, MACH_RCV_MSG | MACH_RCV_TIMEOUT, 0, sizeof g, mine, 10000, MACH_PORT_NULL))
        return 3;
    return send_small(theirs, MACH_MSG_TYPE_COPY_SEND, MACH_PORT_NULL, 0, 101, 7) ? 4 : 0;
}

int main(int argc, char **argv)
{
    if (argc > 1 && !strcmp(argv[1], "child"))
        return child();
    mach_port_t self = mach_task_self(), prev;

    char name[128];
    service_name(name, sizeof name, getpid());
    mach_port_t server;
    printf("check in: %d\n", bootstrap_check_in(bootstrap_port, name, &server));

    char *args[] = {argv[0], "child", NULL};
    pid_t pid;
    printf("spawn: %d\n", posix_spawn(&pid, argv[0], NULL, NULL, args, environ));

    /* the child's port, whose receive right comes to us */
    struct {
        port_msg m;
        mach_msg_trailer_t t;
    } q;
    kern_return_t k = mach_msg(&q.m.header, MACH_RCV_MSG | MACH_RCV_TIMEOUT, 0, sizeof q, server, 10000,
                               MACH_PORT_NULL);
    mach_port_t childs = q.m.header.msgh_remote_port, shared = q.m.port.name;
    mach_port_type_t type = 0;
    mach_port_type(self, shared, &type);
    printf("request: %#x id %d, a receive right %d\n", k, q.m.header.msgh_id, (type & MACH_PORT_TYPE_RECEIVE) != 0);

    /* nobody here has a send right, but the child does */
    mach_port_t ns;
    mach_port_allocate(self, MACH_PORT_RIGHT_RECEIVE, &ns);
    printf("no-senders request: %d\n", mach_port_request_notification(self, shared, MACH_NOTIFY_NO_SENDERS, 0, ns,
                                                                       MACH_MSG_TYPE_MAKE_SEND_ONCE, &prev));
    struct {
        mach_no_senders_notification_t n;
        mach_msg_audit_trailer_t t;
    } nr;
    memset(&nr, 0, sizeof nr);
    k = mach_msg(&nr.n.not_header, MACH_RCV_MSG | MACH_RCV_TIMEOUT, 0, sizeof nr, ns, 300, MACH_PORT_NULL);
    printf("no senders while the child lives: %s\n", k == MACH_RCV_TIMED_OUT ? "none" : "came");

    /* the child's port, watched for its death */
    mach_port_t dn;
    mach_port_allocate(self, MACH_PORT_RIGHT_RECEIVE, &dn);
    printf("dead-name request: %d\n", mach_port_request_notification(self, childs, MACH_NOTIFY_DEAD_NAME, 0, dn,
                                                                      MACH_MSG_TYPE_MAKE_SEND_ONCE, &prev));

    send_small(childs, MACH_MSG_TYPE_COPY_SEND, MACH_PORT_NULL, 0, 103, 0);
    struct {
        small_msg m;
        mach_msg_trailer_t t;
    } h;
    k = mach_msg(&h.m.header, MACH_RCV_MSG | MACH_RCV_TIMEOUT, 0, sizeof h, shared, 10000, MACH_PORT_NULL);
    printf("hello from the child: %#x value %d\n", k, h.m.value);
    int status = -1;
    waitpid(pid, &status, 0);
    printf("child exit: %d\n", WIFEXITED(status) ? WEXITSTATUS(status) : -1);

    /* now nobody has a send right */
    memset(&nr, 0, sizeof nr);
    k = mach_msg(&nr.n.not_header, MACH_RCV_MSG | MACH_RCV_TIMEOUT | MACH_RCV_TRAILER_TYPE(MACH_MSG_TRAILER_FORMAT_0) |
                 MACH_RCV_TRAILER_ELEMENTS(MACH_RCV_TRAILER_AUDIT), 0, sizeof nr, ns, 10000, MACH_PORT_NULL);
    int zero = 1;
    for (int i = 0; i < 8; i++)
        zero &= nr.t.msgh_audit.val[i] == 0;
    printf("no senders after it ended: %#x id %d, from the kernel %d\n", k, nr.n.not_header.msgh_id, zero);

    struct {
        mach_dead_name_notification_t n;
        mach_msg_trailer_t t;
    } d;
    k = mach_msg(&d.n.not_header, MACH_RCV_MSG | MACH_RCV_TIMEOUT, 0, sizeof d, dn, 10000, MACH_PORT_NULL);
    printf("dead name: %#x id %d, for its port %d\n", k, d.n.not_header.msgh_id, d.n.not_port == childs);
    mach_port_urefs_t refs = 0;
    mach_port_get_refs(self, childs, MACH_PORT_RIGHT_DEAD_NAME, &refs);
    printf("dead-name references: %u\n", refs);

    /* a dead name sent in a message arrives as MACH_PORT_DEAD */
    mach_port_t local;
    mach_port_allocate(self, MACH_PORT_RIGHT_RECEIVE, &local);
    mach_port_insert_right(self, local, local, MACH_MSG_TYPE_MAKE_SEND);
    printf("send a dead name: %#x\n", send_port(local, childs, MACH_MSG_TYPE_COPY_SEND, 104));
    struct {
        port_msg m;
        mach_msg_trailer_t t;
    } r;
    k = mach_msg(&r.m.header, MACH_RCV_MSG | MACH_RCV_TIMEOUT, 0, sizeof r, local, 1000, MACH_PORT_NULL);
    printf("received: %#x, as dead %d\n", k, r.m.port.name == MACH_PORT_DEAD);
    printf("move it: %#x\n", send_port(local, childs, MACH_MSG_TYPE_MOVE_SEND, 105));
    mach_port_get_refs(self, childs, MACH_PORT_RIGHT_DEAD_NAME, &refs);
    printf("references left: %u\n", refs);
    return 0;
}
