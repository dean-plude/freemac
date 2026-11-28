/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Eclipse asks of libSystem besides (freemac 1.NEXT, DBeaver saving a
 * script): a file's flags set back as they were. The hints a Mac's own
 * files carry (no dump, hidden, tracked) and none at all are taken; a
 * flag that would lock a file is refused, as Linux keeps no such thing. */
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

int main(void)
{
    char path[] = "/tmp/ferry-eclipse-XXXXXX";
    int fd = mkstemp(path);
    if (fd < 0)
        return 1;
    printf("chflags none %d\n", chflags(path, 0));
    printf("chflags hidden %d\n", chflags(path, UF_HIDDEN));
    printf("lchflags nodump %d\n", lchflags(path, UF_NODUMP));
    printf("fchflags tracked %d\n", fchflags(fd, UF_TRACKED));
    errno = 0;
    int r = chflags(path, UF_IMMUTABLE);
    printf("chflags immutable %d %s\n", r, errno == ENOTSUP ? "ENOTSUP" : strerror(errno));
    errno = 0;
    r = chflags("/tmp/ferry-eclipse-no-such-file", 0);
    printf("chflags missing %d %s\n", r, errno == ENOENT ? "ENOENT" : strerror(errno));
    close(fd);
    unlink(path);
    return 0;
}
