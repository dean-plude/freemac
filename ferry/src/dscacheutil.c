/* SPDX-License-Identifier: GPL-3.0-or-later
 * dscacheutil, the Mac's tool for the directory service's cache, for Mac
 * programs that start it (freemac 1.317). This system has no
 * /usr/bin/dscacheutil, so when a Mac program starts that path, Ferry
 * runs this instead (ferry --dscacheutil ARGS). Hosts-file editors such as
 * Gas Mask run "dscacheutil -flushcache" after they write the hosts file,
 * so that names are looked up afresh.
 * Written from the dscacheutil(1) man page; our own code.
 *
 *   dscacheutil -flushcache   forget the names looked up so far: this
 *                             system's resolver cache is flushed where it
 *                             keeps one (systemd-resolved, through
 *                             resolvectl); with none, there is nothing
 *                             to forget
 *   dscacheutil -q host -a name NAME
 *                             the addresses NAME has, as "name:" and
 *                             "ip_address:" or "ipv6_address:" lines
 *   -cachedump and -statistics show an empty cache.
 */
#include <arpa/inet.h>
#include <fcntl.h>
#include <netdb.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <unistd.h>

int ferry_dscacheutil(int argc, char **argv);

static void flush(void)
{
    static const char *const tools[] = {"/usr/bin/resolvectl", "/bin/resolvectl", NULL};
    for (int i = 0; tools[i]; i++) {
        if (access(tools[i], X_OK) != 0)
            continue;
        pid_t pid = fork();
        if (pid == 0) {
            /* quietly: without systemd-resolved running there is no cache */
            int null = open("/dev/null", O_WRONLY);
            if (null >= 0) {
                dup2(null, 1);
                dup2(null, 2);
            }
            execl(tools[i], "resolvectl", "flush-caches", (char *)NULL);
            _exit(127);
        }
        if (pid > 0) {
            int status;
            waitpid(pid, &status, 0);
        }
        return;
    }
}

static int query_host(const char *name)
{
    struct addrinfo hints = {.ai_socktype = SOCK_STREAM}, *res;
    if (getaddrinfo(name, NULL, &hints, &res) != 0)
        return 0; /* nothing found: nothing printed, as on a Mac */
    for (int v6 = 0; v6 < 2; v6++) {
        int any = 0;
        for (struct addrinfo *a = res; a; a = a->ai_next) {
            char text[INET6_ADDRSTRLEN];
            if (a->ai_family == AF_INET && !v6)
                inet_ntop(AF_INET, &((struct sockaddr_in *)a->ai_addr)->sin_addr, text, sizeof text);
            else if (a->ai_family == AF_INET6 && v6)
                inet_ntop(AF_INET6, &((struct sockaddr_in6 *)a->ai_addr)->sin6_addr, text, sizeof text);
            else
                continue;
            if (!any)
                printf("name: %s\n", name);
            any = 1;
            printf("%s: %s\n", v6 ? "ipv6_address" : "ip_address", text);
        }
        if (any)
            printf("\n");
    }
    freeaddrinfo(res);
    return 0;
}

int ferry_dscacheutil(int argc, char **argv)
{
    if (argc == 1 && !strcmp(argv[0], "-flushcache")) {
        flush();
        return 0;
    }
    if (argc == 1 && (!strcmp(argv[0], "-cachedump") || !strcmp(argv[0], "-statistics")))
        return 0;
    if (argc == 5 && !strcmp(argv[0], "-q") && !strcmp(argv[1], "host") && !strcmp(argv[2], "-a") &&
        !strcmp(argv[3], "name"))
        return query_host(argv[4]);
    fprintf(stderr, "Usage: dscacheutil -flushcache | -q host -a name NAME | -cachedump | -statistics\n");
    return 1;
}
