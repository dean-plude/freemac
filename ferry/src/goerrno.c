/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * errno for Go programs (freemac 1.323, Ferry 0.141.0, for Ollama). Since Go
 * 1.26 a Go program asks each thread once for where errno lives (__error)
 * and afterwards reads it there straight after each system call, without
 * asking again. Ferry moves the system's errno into the Mac's only when
 * __error is called (errno.c), so such a program read an old number: a
 * missing file read as "bad file descriptor", and a read that would block
 * read as no error at all, which stopped it.
 *
 * So the system calls a Go program makes are bound to small stubs that make
 * the call and then bring errno up to date (goerrno.S). Only calls that set
 * errno are wrapped; the rest, and the program's data, are bound as before.
 *
 * Original freemac code.
 */
#define _GNU_SOURCE
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>

#include "ferry.h"

__thread long ferry_go_depth;
__thread void *ferry_go_ret[32];

void ferry_go_call(void);

/* The calls Go's syscall, os, net and runtime packages make whose failure
 * they read from errno. */
static const char *const calls[] = {
    "accept", "access", "bind", "chdir", "chmod", "chroot", "close", "closedir", "connect", "dup", "dup2",
    "execve", "faccessat", "fchdir", "fchmod", "fchown", "fchownat", "fcntl", "fdopendir", "flock", "fork",
    "fsctl", "fstat", "fstat64", "fstatat", "fstatat64", "fstatfs", "fsync", "ftruncate", "futimes",
    "getcwd", "getpeername", "getrlimit", "getsockname", "getsockopt", "ioctl", "kevent", "kill", "kqueue",
    "lchown", "link", "linkat", "listen", "lseek", "lstat", "lstat64", "madvise", "mkdir", "mkdirat",
    "mkfifo", "mmap", "munmap", "open", "openat", "pipe", "pread", "pwrite", "read", "readdir_r",
    "readlink", "readlinkat", "readv", "recvfrom", "recvmsg", "rename", "renameat", "rmdir", "select",
    "sendfile", "sendmsg", "sendto", "setgid", "setgroups", "setpgid", "setrlimit", "setsid",
    "setsockopt", "setuid", "shutdown", "socket", "socketpair", "stat", "stat64", "statfs", "symlink",
    "symlinkat", "sysctl", "sysctlbyname", "truncate", "unlink", "unlinkat", "utimensat", "utimes",
    "wait4", "write", "writev", "ptrace", "getattrlist", "fgetattrlist", "setattrlist", "clonefile",
    "clonefileat", "fclonefileat", "copyfile", "fcopyfile", "getentropy", "mlock", "munlock",
    "mprotect", "msync", "getdirentries64", "getfsstat64", "pathconf", "fpathconf", "fchflags",
    "chflags", "mknod", "mknodat", "exchangedata", "getpriority", "setpriority", "posix_openpt",
    "grantpt", "unlockpt", "ptsname_r", NULL,
};

static int wrapped(const char *name)
{
    size_t n = strcspn(name, "$");   /* stat$INODE64 is stat */
    for (int i = 0; calls[i]; i++)
        if (strlen(calls[i]) == n && !memcmp(calls[i], name, n))
            return 1;
    return 0;
}

#define AREA (64 * 1024)
#define STUB 32   /* a page holds a whole number of them */
static uint8_t *area;
static size_t used = AREA;

void *ferry_go_errno_stub(const char *name, void *fn)
{
    if (!fn || !wrapped(name))
        return fn;
    if (used + STUB > AREA) {
        area = mmap(NULL, AREA, PROT_READ | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (area == MAP_FAILED) {
            area = NULL;
            used = AREA;
            return fn;
        }
        used = 0;
    }
    uint8_t *p = area + used;
    uintptr_t page = (uintptr_t)p & ~(uintptr_t)4095;
    if (mprotect((void *)page, 4096, PROT_READ | PROT_WRITE) < 0)
        return fn;
    uint64_t target = (uint64_t)fn, common = (uint64_t)ferry_go_call;
    p[0] = 0x49; p[1] = 0xbb; memcpy(p + 2, &target, 8);              /* mov r11, the call */
    p[10] = 0xff; p[11] = 0x25; memset(p + 12, 0, 4); memcpy(p + 16, &common, 8); /* jmp [rip] */
    mprotect((void *)page, 4096, PROT_READ | PROT_EXEC);
    used += STUB;
    return p;
}
