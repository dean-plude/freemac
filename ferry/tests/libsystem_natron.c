/* libSystem calls Natron's libraries make (freemac 1.361, Ferry 0.177.0):
 * links read, made and followed from a directory's descriptor and the
 * current directory (whose number differs from this system's), process
 * groups, lockf, ctermid_r, the thread-id system call, and the compiler's
 * helpers for whole powers and 128-bit division. */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

/* the Mac's numbers, declared here as its headers have them */
#ifndef AT_FDCWD
#define AT_FDCWD -2
#endif
#ifndef AT_SYMLINK_NOFOLLOW
#define AT_SYMLINK_NOFOLLOW 0x20
#endif
#ifndef AT_SYMLINK_FOLLOW
#define AT_SYMLINK_FOLLOW 0x40
#endif
#ifndef F_LOCK
#define F_ULOCK 0
#define F_LOCK 1
#endif
int openat(int fd, const char *path, int flags, ...);
int fstatat(int fd, const char *path, struct stat *st, int flags);
int unlinkat(int fd, const char *path, int flags);
int symlinkat(const char *target, int fd, const char *path);
ssize_t readlinkat(int fd, const char *path, char *buf, size_t size);
int linkat(int fd1, const char *from, int fd2, const char *to, int flags);
int fchownat(int fd, const char *path, uid_t owner, gid_t group, int flags);
int lockf(int fd, int cmd, off_t len);
pid_t getpgid(pid_t pid);
char *mkdtemp(char *template);
char *ctermid_r(char *buf);
long syscall(long number, ...);
double __powidf2(double a, int b);
unsigned __int128 __udivmodti4(unsigned __int128 a, unsigned __int128 b, unsigned __int128 *rem);

int main(void)
{
    char dir[] = "/tmp/ferry-natron-XXXXXX";
    if (!mkdtemp(dir))
        return 1;
    int fd = open(dir, O_RDONLY);
    close(openat(fd, "plugin.ofx", O_CREAT | O_WRONLY, 0644));
    printf("symlinkat: %d\n", symlinkat("plugin.ofx", fd, "link.ofx"));
    char buf[64] = {0};
    ssize_t n = readlinkat(fd, "link.ofx", buf, sizeof buf - 1);
    printf("readlinkat: %zd \"%s\"\n", n, n > 0 ? buf : "");
    printf("linkat, following: %d\n", linkat(fd, "link.ofx", fd, "hard.ofx", AT_SYMLINK_FOLLOW));
    struct stat a, b;
    fstatat(fd, "plugin.ofx", &a, 0);
    fstatat(fd, "hard.ofx", &b, AT_SYMLINK_NOFOLLOW);
    printf("  the same file: %d, not a link: %d\n", a.st_ino == b.st_ino, !S_ISLNK(b.st_mode));
    chdir(dir);
    n = readlinkat(AT_FDCWD, "link.ofx", buf, sizeof buf - 1);
    printf("readlinkat from the current directory: %zd\n", n);
    printf("fchownat to myself: %d\n", fchownat(fd, "plugin.ofx", getuid(), getgid(), 0));
    int lf = openat(fd, "plugin.ofx", O_RDWR);
    printf("lockf lock and unlock: %d %d\n", lockf(lf, F_LOCK, 0), lockf(lf, F_ULOCK, 0));
    close(lf);
    unlinkat(fd, "hard.ofx", 0);
    unlinkat(fd, "link.ofx", 0);
    unlinkat(fd, "plugin.ofx", 0);
    close(fd);
    chdir("/");
    rmdir(dir);

    printf("getpgid of me is my group: %d\n", getpgid(0) == getpgrp());
    char term[64];
    printf("ctermid_r: %s\n", ctermid_r(term));
    printf("thread id system call: %d\n", syscall(372) > 0);
    printf("2^10 %g, 2^-2 %g, 3^0 %g\n", __powidf2(2, 10), __powidf2(2, -2), __powidf2(3, 0));
    unsigned __int128 rem, q = __udivmodti4(((unsigned __int128)1 << 100) + 7, 1 << 20, &rem);
    printf("2^100+7 over 2^20: 2^%d, remainder %u\n", q == ((unsigned __int128)1 << 80) ? 80 : -1, (unsigned)rem);
    return 0;
}
