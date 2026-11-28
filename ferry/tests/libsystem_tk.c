/* SPDX-License-Identifier: GPL-3.0-or-later
 * The libSystem calls Tcl makes (freemac 1.NEXT, Thonny): linking a module
 * from an image in memory, which fails cleanly so Tcl writes the library
 * out and loads it from the file; finding an architecture in a universal
 * binary's table of contents and swapping its byte order; and making a
 * named pipe; err(3)'s messages; and posix_spawn replacing the process,
 * as Python.org's framework launchers start Python. Declarations written from mach-o/dyld.h and mach-o/fat.h as
 * Apple documents them. */
#include <err.h>
#include <errno.h>
#include <spawn.h>
#include <stdint.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

typedef void *NSObjectFileImage;
typedef void *NSModule;
int NSCreateObjectFileImageFromMemory(const void *address, size_t size, NSObjectFileImage *image);
int NSDestroyObjectFileImage(NSObjectFileImage image);
NSModule NSLinkModule(NSObjectFileImage image, const char *name, uint32_t options);
int NSUnLinkModule(NSModule module, uint32_t options);
void *NSLookupSymbolInModule(NSModule module, const char *name);
void NSLinkEditError(int *kind, int *number, const char **file, const char **message);

struct fat_arch {
    int32_t cputype, cpusubtype;
    uint32_t offset, size, align;
};
const struct fat_arch *NXFindBestFatArch(int32_t cputype, int32_t cpusubtype, const struct fat_arch *archs,
                                         uint32_t count);
void swap_fat_arch(struct fat_arch *archs, uint32_t count, int order);

int puts_marker(void) { return 7; }

int main(void)
{
    static const char bytes[64] = {0};
    NSObjectFileImage image = (void *)1;
    int rc = NSCreateObjectFileImageFromMemory(bytes, sizeof bytes, &image);
    printf("image from memory: %d, image %s\n", rc, image ? "set" : "none");
    printf("link: %s, unlink %d, destroy %d\n", NSLinkModule(image, "m", 0) ? "linked" : "none",
           NSUnLinkModule(NULL, 0), NSDestroyObjectFileImage(image));
    int kind = -1, number = -1;
    const char *file = NULL, *message = NULL;
    NSLinkEditError(&kind, &number, &file, &message);
    printf("error kind %d, number %d, file '%s', message %s\n", kind, number, file, message && *message ? "given" : "none");
    void *sym = NSLookupSymbolInModule(NULL, "_puts_marker");
    printf("symbol in module: %s\n", sym == (void *)puts_marker ? "found" : "missing");

    struct fat_arch archs[3] = {
        {12, 9, 0x4000, 100, 14},          /* arm */
        {0x01000007, 3, 0x8000, 200, 12},  /* x86_64 */
        {0x0100000c, 0, 0xc000, 300, 14},  /* arm64 */
    };
    const struct fat_arch *best = NXFindBestFatArch(0x01000007, 3, archs, 3);
    printf("best for x86_64: offset 0x%x\n", best ? best->offset : 0);
    best = NXFindBestFatArch(0x0100000c, 2, archs, 3);
    printf("best for arm64e: offset 0x%x\n", best ? best->offset : 0);
    printf("best for ppc: %s\n", NXFindBestFatArch(18, 0, archs, 3) ? "found" : "none");
    swap_fat_arch(archs, 1, 0);
    printf("swapped: cputype 0x%08x offset 0x%08x\n", (unsigned)archs[0].cputype, archs[0].offset);

    char path[] = "/tmp/ferry-fifo-XXXXXX";
    int fd = mkstemp(path);
    close(fd);
    unlink(path);
    printf("mkfifo: %d\n", mkfifo(path, 0600));
    struct stat st;
    printf("is a pipe: %d\n", stat(path, &st) == 0 && S_ISFIFO(st.st_mode));
    unlink(path);

    fflush(stdout);
    pid_t child = fork();
    if (child == 0) {
        dup2(1, 2);
        errno = ENOENT;
        warn("looking for %s", "x");
        warnx("plain %d", 4);
        warnc(EACCES, "given");
        errx(3, "leaving");
    }
    int status = 0;
    waitpid(child, &status, 0);
    printf("errx status %d\n", WEXITSTATUS(status));

    fflush(stdout);
    child = fork();
    if (child == 0) {
        posix_spawnattr_t attr;
        posix_spawnattr_init(&attr);
        posix_spawnattr_setflags(&attr, POSIX_SPAWN_SETEXEC);
        char *argv[] = {"sh", "-c", "echo replaced; exit 5", NULL};
        int rc = posix_spawn(NULL, "/bin/sh", NULL, &attr, argv, environ);
        printf("still here: %d\n", rc);
        exit(1);
    }
    waitpid(child, &status, 0);
    printf("setexec status %d\n", WEXITSTATUS(status));

    posix_spawnattr_t attr;
    posix_spawnattr_init(&attr);
    posix_spawnattr_setflags(&attr, POSIX_SPAWN_SETEXEC);
    char *argv[] = {"none", NULL};
    printf("setexec missing: %s\n", posix_spawn(NULL, "/nonexistent/ferry-none", NULL, &attr, argv, environ) == ENOENT ? "ENOENT" : "other");
    return 0;
}
