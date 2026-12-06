/* What Beekeeper Studio 6.3.5's official download asked of Ferry (freemac
 * 1.356): the math library's error-reporting style, which Electron 39's
 * Chromium reads, and ports whose receive rights go while messages still
 * wait on them, which its page made with every key typed. Each such port
 * kept an eventfd until the page ran out of memory entries and crashed. */
#include <dirent.h>
#include <mach/mach.h>
#include <stdio.h>

int __math_errhandling(void);

/* the descriptors this process has open */
static int open_fds(void)
{
    int n = 0;
    DIR *d = opendir("/dev/fd");
    if (!d)
        return -1;
    while (readdir(d))
        n++;
    closedir(d);
    return n;
}

static mach_port_t new_port(void)
{
    mach_port_options_t o = {0};
    o.flags = MPO_INSERT_SEND_RIGHT;
    mach_port_t n = MACH_PORT_NULL;
    if (mach_port_construct(mach_task_self(), &o, 0, &n) != KERN_SUCCESS)
        return MACH_PORT_NULL;
    return n;
}

int main(void)
{
    /* MATH_ERREXCEPT: errors are raised as floating-point exceptions */
    printf("math_errhandling: %d\n", __math_errhandling());

    int before = open_fds();
    int sent = 0;
    for (int i = 0; i < 300; i++) {
        mach_port_t n = new_port();
        mach_msg_header_t m = {0};
        m.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0);
        m.msgh_remote_port = n;
        m.msgh_size = sizeof m;
        m.msgh_id = 1356;
        if (mach_msg(&m, MACH_SEND_MSG | MACH_SEND_TIMEOUT, sizeof m, 0, MACH_PORT_NULL, 0, MACH_PORT_NULL)
            == MACH_MSG_SUCCESS)
            sent++;
        mach_port_deallocate(mach_task_self(), n);
        mach_port_mod_refs(mach_task_self(), n, MACH_PORT_RIGHT_RECEIVE, -1);
    }
    printf("messages left waiting: %d, descriptors kept: %d\n", sent, open_fds() - before);

    /* a no-senders notice the port asked to have sent to itself, waiting
     * when its receive right goes */
    before = open_fds();
    int asked = 0;
    for (int i = 0; i < 300; i++) {
        mach_port_t n = new_port();
        mach_port_t previous = MACH_PORT_NULL;
        if (mach_port_request_notification(mach_task_self(), n, MACH_NOTIFY_NO_SENDERS, 0, n,
                                           MACH_MSG_TYPE_MAKE_SEND_ONCE, &previous)
            == KERN_SUCCESS)
            asked++;
        mach_port_deallocate(mach_task_self(), n);
        mach_port_mod_refs(mach_task_self(), n, MACH_PORT_RIGHT_RECEIVE, -1);
    }
    printf("notices asked for: %d, descriptors kept: %d\n", asked, open_fds() - before);

    /* a message read before the receive right goes leaves nothing either */
    before = open_fds();
    int read_back = 0;
    for (int i = 0; i < 300; i++) {
        mach_port_t n = new_port();
        struct {
            mach_msg_header_t h;
            char trailer[64];
        } m = {0};
        m.h.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0);
        m.h.msgh_remote_port = n;
        m.h.msgh_size = sizeof m.h;
        mach_msg(&m.h, MACH_SEND_MSG, sizeof m.h, 0, MACH_PORT_NULL, 0, MACH_PORT_NULL);
        if (mach_msg(&m.h, MACH_RCV_MSG | MACH_RCV_TIMEOUT, 0, sizeof m, n, 0, MACH_PORT_NULL) == MACH_MSG_SUCCESS)
            read_back++;
        mach_port_destruct(mach_task_self(), n, -1, 0);
    }
    printf("messages read: %d, descriptors kept: %d\n", read_back, open_fds() - before);
    return 0;
}
