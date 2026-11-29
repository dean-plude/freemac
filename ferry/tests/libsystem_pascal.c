/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Free Pascal programs call (freemac 1.NEXT, for Double Commander):
 * the plain names stat, lstat, fstat, readdir and getfsstat, without the
 * $INODE64 suffix Apple's headers add, answer the older Mac layouts: a
 * 120-byte struct stat with a 32-bit inode, a 264-byte struct dirent and
 * a 336-byte struct statfs (Apple's "struct stat", "struct dirent" and
 * "struct statfs" from before 10.6, as their public headers describe them).
 * This test calls those names as Pascal does, through asm labels. */
#include <dirent.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

struct old_stat {
    int32_t dev;
    uint32_t ino;
    uint16_t mode, nlink;
    uint32_t uid, gid;
    int32_t rdev;
    struct timespec atime, mtime, ctime;
    int64_t size, blocks;
    int32_t blksize;
    uint32_t flags, gen;
    int32_t lspare;
    int64_t qspare[2];
};
_Static_assert(sizeof(struct old_stat) == 120, "120 bytes");

struct old_dirent {
    uint32_t ino;
    uint16_t reclen;
    uint8_t type, namlen;
    char name[256];
};
_Static_assert(sizeof(struct old_dirent) == 264, "264 bytes");

struct old_statfs {
    int16_t otype, oflags;
    long bsize, iosize, blocks, bfree, bavail, files, ffree;
    int32_t fsid[2];
    uint32_t owner;
    int16_t reserved1, type;
    long flags;
    long reserved2[2];
    char fstypename[15];
    char mntonname[90];
    char mntfromname[90];
    char reserved3;
    long reserved4[4];
};
_Static_assert(sizeof(struct old_statfs) == 336, "336 bytes");

int old_stat_call(const char *path, struct old_stat *st) __asm__("_stat");
int old_lstat_call(const char *path, struct old_stat *st) __asm__("_lstat");
int old_fstat_call(int fd, struct old_stat *st) __asm__("_fstat");
struct old_dirent *old_readdir_call(DIR *dir) __asm__("_readdir");
int old_getfsstat_call(struct old_statfs *buf, int size, int mode) __asm__("_getfsstat");

int main(void)
{
    char dir[] = "/tmp/ferry-pascal-XXXXXX";
    if (!mkdtemp(dir))
        return 1;
    char file[256], link_path[256];
    snprintf(file, sizeof file, "%s/six.txt", dir);
    snprintf(link_path, sizeof link_path, "%s/link", dir);
    FILE *f = fopen(file, "w");
    fputs("hello\n", f);
    fclose(f);
    symlink("six.txt", link_path);

    /* a guard after the struct shows nothing is written past 120 bytes */
    struct {
        struct old_stat st;
        uint64_t guard;
    } s;
    memset(&s, 0, sizeof s);
    s.guard = 0x5afe5afe5afe5afeull;
    int r = old_stat_call(file, &s.st);
    printf("stat: %d, size %lld, regular %d, guard kept %d, mtime set %d\n", r, (long long)s.st.size,
           S_ISREG(s.st.mode), s.guard == 0x5afe5afe5afe5afeull, s.st.mtime.tv_sec > 0);
    r = old_lstat_call(link_path, &s.st);
    printf("lstat: %d, link %d, guard kept %d\n", r, S_ISLNK(s.st.mode), s.guard == 0x5afe5afe5afe5afeull);
    int fd = open(file, O_RDONLY);
    r = old_fstat_call(fd, &s.st);
    close(fd);
    printf("fstat: %d, size %lld, guard kept %d\n", r, (long long)s.st.size, s.guard == 0x5afe5afe5afe5afeull);

    DIR *d = opendir(dir);
    int seen_file = 0, seen_link = 0, names_match = 1;
    struct old_dirent *e;
    while ((e = old_readdir_call(d))) {
        if (e->namlen != strlen(e->name))
            names_match = 0;
        if (!strcmp(e->name, "six.txt"))
            seen_file = e->type == DT_REG;
        if (!strcmp(e->name, "link"))
            seen_link = e->type == DT_LNK;
    }
    closedir(d);
    printf("readdir: file %d, link %d, lengths right %d\n", seen_file, seen_link, names_match);

    int n = old_getfsstat_call(NULL, 0, 2);
    struct old_statfs mounts[64];
    int got = old_getfsstat_call(mounts, (int)sizeof mounts, 2);
    int root = 0;
    for (int i = 0; i < got && i < 64; i++)
        if (!strcmp(mounts[i].mntonname, "/"))
            root = mounts[i].bsize > 0 && mounts[i].fstypename[0] != 0;
    printf("getfsstat: some %d, same count %d, root found %d\n", n > 0, got == n || got == 64, root);

    unlink(link_path);
    unlink(file);
    rmdir(dir);
    return 0;
}
