/* The libSystem calls Roblox's Mac app needed (freemac 1.441). */
#include <arpa/inet.h>
#include <errno.h>
#include <malloc/malloc.h>
#include <netinet/in.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/uio.h>
#include <unistd.h>

int pthread_cpu_number_np(size_t *cpu);
void vfree(void *p);
void sys_icache_invalidate(void *start, size_t len);
unsigned malloc_zone_batch_malloc(malloc_zone_t *zone, size_t size, void **results, unsigned count);
void malloc_zone_batch_free(malloc_zone_t *zone, void **blocks, unsigned count);
int malloc_zone_check(malloc_zone_t *zone);
int res_9_init(void);

/* <sys/socket.h>'s connectx, as a Mac declares it */
typedef struct {
    unsigned sae_srcif;
    const struct sockaddr *sae_srcaddr;
    socklen_t sae_srcaddrlen;
    const struct sockaddr *sae_dstaddr;
    socklen_t sae_dstaddrlen;
} endpoints;
int connectx(int s, const endpoints *e, unsigned assoc, unsigned flags, const struct iovec *iov, unsigned iovcnt,
             size_t *len, unsigned *connid);

int main(void)
{
    size_t cpu = 999999;
    int r = pthread_cpu_number_np(&cpu);
    printf("pthread_cpu_number_np: %d, a processor this machine has: %s\n", r,
           cpu < (size_t)sysconf(_SC_NPROCESSORS_CONF) ? "yes" : "no");

    void *v = valloc(5000);
    memset(v, 1, 5000);
    vfree(v);
    printf("vfree: done\n");

    void *blocks[8] = {0};
    unsigned n = malloc_zone_batch_malloc(malloc_default_zone(), 48, blocks, 8);
    int ok = n <= 8;
    for (unsigned i = 0; i < n; i++) {
        ok = ok && blocks[i] && malloc_size(blocks[i]) >= 48;
        memset(blocks[i], 0x5a, 48);
    }
    malloc_zone_batch_free(malloc_default_zone(), blocks, n);
    printf("malloc_zone_batch_malloc: %s blocks, each of the size asked: %s\n", n > 0 ? "some" : "no", ok ? "yes" : "no");
    printf("malloc_zone_check: %d\n", malloc_zone_check(NULL));

    char code[16] = {0};
    sys_icache_invalidate(code, sizeof code);
    printf("sys_icache_invalidate: done\n");

    /* connectx to a listening socket of this program's, with the first bytes along */
    int ls = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in a = {0};
    a.sin_len = sizeof a;
    a.sin_family = AF_INET;
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    bind(ls, (struct sockaddr *)&a, sizeof a);
    listen(ls, 1);
    socklen_t alen = sizeof a;
    getsockname(ls, (struct sockaddr *)&a, &alen);
    int c = socket(AF_INET, SOCK_STREAM, 0);
    endpoints e = {0};
    e.sae_dstaddr = (struct sockaddr *)&a;
    e.sae_dstaddrlen = sizeof a;
    struct iovec iov = {"hello", 5};
    size_t sent = 99;
    unsigned id = 99;
    r = connectx(c, &e, 0, 0, &iov, 1, &sent, &id);
    int s = accept(ls, NULL, NULL);
    char buf[8] = {0};
    ssize_t got = s >= 0 ? read(s, buf, 5) : -1;
    printf("connectx: %d, sent %zu, the other end read \"%s\" (%zd)\n", r, sent, buf, got);
    close(s);
    close(c);
    close(ls);
    e.sae_dstaddr = NULL;
    c = socket(AF_INET, SOCK_STREAM, 0);
    r = connectx(c, &e, 0, 0, NULL, 0, NULL, NULL);
    printf("connectx with no address: %d, EINVAL: %s\n", r, errno == EINVAL ? "yes" : "no");
    close(c);
    return 0;
}
