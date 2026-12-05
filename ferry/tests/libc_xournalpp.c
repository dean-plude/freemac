/* SPDX-License-Identifier: GPL-3.0-or-later
 * C library calls that Xournal++ 1.3.5's Mac build and the libraries in
 * its bundle (GLib, poppler, libzip, cairo) bring in (freemac 1.329):
 * mkostemp, nftw, the fstab reader, network service entries, random state,
 * the Mach-O byte swappers and the main program's header. The Mac SDK's
 * headers for these aren't in Ferry's, so they are declared here as the
 * Mac's manual pages give them. */
#include <fcntl.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

int mkostemp(char *path, int oflags);
int mkostemps(char *path, int slen, int oflags);
struct FTW { int base, level; };
int nftw(const char *path, int (*fn)(const char *, const struct stat *, int, struct FTW *), int fds,
         int flags) __asm("_nftw$INODE64");
enum { FTW_F, FTW_D, FTW_DNR, FTW_DP, FTW_NS, FTW_SL, FTW_SLN };
enum { FTW_PHYS = 1, FTW_MOUNT = 2, FTW_DEPTH = 4, FTW_CHDIR = 8 };
struct fstab { char *fs_spec, *fs_file, *fs_vfstype, *fs_mntops, *fs_type; int fs_passno, fs_freq; };
int setfsent(void);
struct fstab *getfsent(void);
void endfsent(void);
struct servent *getservent(void);
void setservent(int);
void endservent(void);
int lchmod(const char *, mode_t);
char *initstate(unsigned, char *, size_t);
char *setstate(const char *);
void swap_mach_header_64(struct mach_header_64 *, int order);
void swap_load_command(struct load_command *, int order);
void swap_nlist_64(struct nlist_64 *, uint32_t, int order);
const struct mach_header_64 *_NSGetMachExecuteHeader(void);

static int files, dirs, dirs_after, links, deepest;
static int walk(const char *path, const struct stat *st, int kind, struct FTW *f)
{
    (void)path;
    if (kind == FTW_F && st->st_size == 5)
        files++;
    if (kind == FTW_D)
        dirs++;
    if (kind == FTW_DP)
        dirs_after++;
    if (kind == FTW_SL)
        links++;
    if (f->level > deepest)
        deepest = f->level;
    return 0;
}

int main(void)
{
    char t[] = "/tmp/ferry-xpp-XXXXXX";
    int fd = mkostemp(t, O_CLOEXEC);
    printf("mkostemp made a file closed on exec: %d\n", fd >= 0 && (fcntl(fd, F_GETFD) & FD_CLOEXEC));
    close(fd);
    unlink(t);
    char t2[] = "/tmp/ferry-xpp-XXXXXX.xopp";
    fd = mkostemps(t2, 5, 0);
    printf("mkostemps kept the suffix: %d\n", fd >= 0 && strcmp(t2 + strlen(t2) - 5, ".xopp") == 0);
    close(fd);
    unlink(t2);

    char d[] = "/tmp/ferry-nftw-XXXXXX";
    mkdtemp(d);
    char p[256];
    snprintf(p, sizeof p, "%s/sub", d);
    mkdir(p, 0755);
    snprintf(p, sizeof p, "%s/sub/a.txt", d);
    FILE *f = fopen(p, "w");
    fputs("hello", f);
    fclose(f);
    snprintf(p, sizeof p, "%s/link", d);
    symlink("sub/a.txt", p);
    int r = nftw(d, walk, 8, FTW_PHYS);
    printf("nftw: %d files of 5 bytes, %d folders, %d link, depth %d (%d)\n", files, dirs, links, deepest, r);
    files = dirs = links = 0;
    nftw(d, walk, 8, FTW_PHYS | FTW_DEPTH);
    printf("folders after their contents: %d, before: %d\n", dirs_after, dirs);
    snprintf(p, sizeof p, "%s/link", d);
    printf("lchmod on a link: %d\n", lchmod(p, 0700) == 0);
    unlink(p);
    snprintf(p, sizeof p, "%s/sub/a.txt", d);
    unlink(p);
    snprintf(p, sizeof p, "%s/sub", d);
    rmdir(p);
    rmdir(d);

    int n = 0;
    if (setfsent())
        while (getfsent() && n < 1000)
            n++;
    endfsent();
    printf("fstab read: %d\n", n < 1000);
    setservent(0);
    getservent();
    endservent();
    printf("services read\n");

    static char state[64];
    char *old = initstate(7, state, sizeof state);
    long a = random();
    setstate(state);
    initstate(7, state, sizeof state);
    printf("random state repeats: %d\n", old != NULL && random() == a);
    setstate(old);

    struct mach_header_64 h = {.magic = 0xfeedfacf, .ncmds = 3};
    swap_mach_header_64(&h, 1);
    printf("header swapped: %d %d\n", h.magic == 0xcffaedfe, h.ncmds == 0x03000000);
    struct load_command lc = {.cmd = 0x19, .cmdsize = 72};
    swap_load_command(&lc, 1);
    printf("load command swapped: %d\n", lc.cmd == 0x19000000 && lc.cmdsize == 0x48000000);
    struct nlist_64 sym = {.n_un.n_strx = 1, .n_type = 0xf, .n_desc = 0x10, .n_value = 0x1000};
    swap_nlist_64(&sym, 1, 1);
    printf("symbol swapped: %d %d %d\n", sym.n_un.n_strx == 0x01000000, sym.n_type == 0xf,
           sym.n_value == 0x0010000000000000ull);

    const struct mach_header_64 *me = _NSGetMachExecuteHeader();
    printf("the program's own header: %d\n", me && me->magic == 0xfeedfacf && me->filetype == 2);
    return 0;
}
