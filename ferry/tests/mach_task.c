/* SPDX-License-Identifier: GPL-3.0-or-later
 * Another process's task port, as Firefox's parent process uses its
 * children's (freemac 1.273): the child sends its task port and its main
 * thread's port; through the task port the parent makes a receive right
 * in the child, takes a send right to it, sets its queue limit and drops
 * it. A message the child sends before it writes to a pipe is there when
 * the parent has read the pipe, as Firefox counts on. */
#include <mach/mach.h>
#include <mach/port.h>
#include <servers/bootstrap.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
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
    mach_msg_port_descriptor_t task, thread, reply;
} hello_msg;

static void service_name(char *out, size_t n, int pid) { snprintf(out, n, "org.freemac.test.MachTask.%d", pid); }

static kern_return_t send_small(mach_port_t to, int id, int value)
{
    small_msg m;
    memset(&m, 0, sizeof m);
    m.header.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0);
    m.header.msgh_size = sizeof m;
    m.header.msgh_remote_port = to;
    m.header.msgh_id = id;
    m.value = value;
    return mach_msg(&m.header, MACH_SEND_MSG, sizeof m, 0, MACH_PORT_NULL, 0, MACH_PORT_NULL);
}

static int receive_small(mach_port_t on, int timeout, int *value)
{
    struct {
        small_msg m;
        mach_msg_trailer_t t;
    } r;
    memset(&r, 0, sizeof r);
    kern_return_t k = mach_msg(&r.m.header, MACH_RCV_MSG | MACH_RCV_TIMEOUT, 0, sizeof r, on, timeout, MACH_PORT_NULL);
    if (k == KERN_SUCCESS && value)
        *value = r.m.value;
    return k;
}

static int child(int pipe_fd)
{
    char name[128];
    service_name(name, sizeof name, getppid());
    mach_port_t server = MACH_PORT_NULL;
    if (bootstrap_look_up(bootstrap_port, name, &server) != KERN_SUCCESS)
        return 1;
    mach_port_t reply;
    mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &reply);

    hello_msg m;
    memset(&m, 0, sizeof m);
    m.header.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0) | MACH_MSGH_BITS_COMPLEX;
    m.header.msgh_size = sizeof m;
    m.header.msgh_remote_port = server;
    m.header.msgh_id = 700;
    m.body.msgh_descriptor_count = 3;
    m.task = (mach_msg_port_descriptor_t){mach_task_self(), 0, 0, MACH_MSG_TYPE_COPY_SEND, MACH_MSG_PORT_DESCRIPTOR};
    m.thread = (mach_msg_port_descriptor_t){mach_thread_self(), 0, 0, MACH_MSG_TYPE_COPY_SEND,
                                            MACH_MSG_PORT_DESCRIPTOR};
    m.reply = (mach_msg_port_descriptor_t){reply, 0, 0, MACH_MSG_TYPE_MAKE_SEND, MACH_MSG_PORT_DESCRIPTOR};
    if (mach_msg(&m.header, MACH_SEND_MSG, sizeof m, 0, MACH_PORT_NULL, 0, MACH_PORT_NULL) != KERN_SUCCESS)
        return 2;
    /* sent before the pipe is written: the parent will find it there */
    send_small(server, 701, 5);
    write(pipe_fd, "x", 1);

    /* the name of the receive right the parent made here */
    int made = 0;
    if (receive_small(reply, 10000, &made) != KERN_SUCCESS)
        return 3;
    mach_port_type_t type = 0;
    mach_port_type(mach_task_self(), (mach_port_t)made, &type);
    int value = 0;
    int got = receive_small((mach_port_t)made, 10000, &value) == KERN_SUCCESS && value == 77;
    /* the parent can't reach the child's reply port's send right; it
     * answers on the reply port it was given, here on server's side */
    send_small(server, 702, (type & MACH_PORT_TYPE_RECEIVE ? 1 : 0) | got << 1);
    /* wait for the parent to be done with our task */
    receive_small(reply, 10000, NULL);
    return 0;
}

int main(int argc, char **argv)
{
    if (argc > 2 && !strcmp(argv[1], "child"))
        return child(atoi(argv[2]));

    char name[128];
    service_name(name, sizeof name, getpid());
    mach_port_t server;
    printf("check in: %d\n", bootstrap_check_in(bootstrap_port, name, &server));
    int fds[2];
    pipe(fds);
    char fdarg[16];
    snprintf(fdarg, sizeof fdarg, "%d", fds[1]);
    char *args[] = {argv[0], "child", fdarg, NULL};
    pid_t pid;
    printf("spawn: %d\n", posix_spawn(&pid, argv[0], NULL, NULL, args, environ));
    close(fds[1]);

    struct {
        hello_msg m;
        mach_msg_trailer_t t;
    } h;
    memset(&h, 0, sizeof h);
    kern_return_t k = mach_msg(&h.m.header, MACH_RCV_MSG | MACH_RCV_TIMEOUT, 0, sizeof h, server, 10000,
                               MACH_PORT_NULL);
    printf("hello: %#x id %d\n", k, h.m.header.msgh_id);
    mach_port_t task = h.m.task.name, thread = h.m.thread.name, reply = h.m.reply.name;
    mach_port_type_t type = 0;
    mach_port_type(mach_task_self(), thread, &type);
    printf("the child's thread port: a send right %d, not our own %d\n", (type & MACH_PORT_TYPE_SEND) != 0,
           thread != mach_thread_self());
    int pid_of = 0;
    printf("pid_for_task: %d, the child %d\n", pid_for_task(task, &pid_of), pid_of == pid);

    /* the pipe written after the second message: that message is here */
    char c;
    read(fds[0], &c, 1);
    int v = 0;
    k = receive_small(server, 0, &v);
    printf("the message sent before the pipe: %#x, %d\n", k, v);

    /* a receive right made in the child, and a send right taken to it */
    mach_port_name_t made = MACH_PORT_NULL;
    printf("allocate in the child: %d\n", mach_port_allocate(task, MACH_PORT_RIGHT_RECEIVE, &made));
    mach_port_limits_t limits = {.mpl_qlimit = MACH_PORT_QLIMIT_LARGE};
    printf("its queue limit: %d\n", mach_port_set_attributes(task, made, MACH_PORT_LIMITS_INFO,
                                                             (mach_port_info_t)&limits, MACH_PORT_LIMITS_INFO_COUNT));
    mach_port_t send = MACH_PORT_NULL;
    mach_msg_type_name_t got_type = 0;
    printf("extract a send right: %d, a send right %d\n",
           mach_port_extract_right(task, made, MACH_MSG_TYPE_MAKE_SEND, &send, &got_type),
           got_type == MACH_MSG_TYPE_PORT_SEND);
    printf("send through it: %d\n", send_small(send, 703, 77));
    printf("tell the child its name: %d\n", send_small(reply, 704, (int)made));
    k = receive_small(server, 10000, &v);
    printf("the child: holds the receive right %d, got the message %d\n", v & 1, v >> 1 & 1);
    printf("drop it in the child: %d\n", mach_port_mod_refs(task, made, MACH_PORT_RIGHT_RECEIVE, -1));
    printf("the name is gone from the child: %#x\n", mach_port_deallocate(task, made));

    send_small(reply, 705, 0);
    int status = -1;
    waitpid(pid, &status, 0);
    printf("child exit: %d\n", WIFEXITED(status) ? WEXITSTATUS(status) : -1);
    return 0;
}
