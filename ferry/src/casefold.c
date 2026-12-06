/* A Mac's disk ignores the case of letters in names by default: a program
 * that asks for "Resources" gets the folder named "resources". Linux's
 * disks don't, so when a lookup finds nothing, Ferry looks again, name by
 * name, for the one name in each folder that differs only in case (freemac
 * 1.371: Spyder's Qt WebEngine asks for Resources/icudtl.dat and the file
 * is in resources). Only a missing path costs this, and a folder's names are
 * read once while it stays unchanged. FERRY_CASE_SENSITIVE=1 turns it off. */
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/stat.h>
#include <unistd.h>

const char *ferry_case_path(int dirfd, const char *path, int creating, char *buf, size_t size);

/* the names of a few folders lately read, kept while each stays unchanged */
#define SLOTS 32
static struct folder {
    dev_t dev;
    ino_t ino;
    struct timespec mtime;
    char *names; /* each ends in a NUL; an empty one ends the list */
    unsigned used;
} folders[SLOTS];
static unsigned clock_hand;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

static char *read_names(int fd)
{
    int d = dup(fd);
    DIR *dir = d >= 0 ? fdopendir(d) : NULL;
    if (!dir) {
        if (d >= 0)
            close(d);
        return NULL;
    }
    size_t len = 0, cap = 4096;
    char *names = malloc(cap);
    struct dirent *e;
    while (names && (e = readdir(dir))) {
        size_t n = strlen(e->d_name) + 1;
        if (n == 2 && e->d_name[0] == '.')
            continue;
        if (len + n + 1 > cap) {
            char *more = realloc(names, cap *= 2);
            if (!more) {
                free(names);
                names = NULL;
                break;
            }
            names = more;
        }
        memcpy(names + len, e->d_name, n);
        len += n;
    }
    if (names)
        names[len] = 0;
    closedir(dir);
    return names;
}

/* The name in the folder at fd that matches want but for case, into out. */
static int find_name(int fd, const char *want, char *out, size_t size)
{
    struct stat s;
    if (fstat(fd, &s) != 0 || !S_ISDIR(s.st_mode))
        return 0;
    int found = 0;
    pthread_mutex_lock(&lock);
    struct folder *f = NULL;
    for (int i = 0; i < SLOTS && !f; i++)
        if (folders[i].names && folders[i].dev == s.st_dev && folders[i].ino == s.st_ino)
            f = &folders[i];
    if (f && (f->mtime.tv_sec != s.st_mtim.tv_sec || f->mtime.tv_nsec != s.st_mtim.tv_nsec)) {
        free(f->names);
        f->names = NULL;
    }
    if (!f || !f->names) {
        if (!f) {
            f = &folders[clock_hand++ % SLOTS];
            free(f->names);
            f->names = NULL;
        }
        f->dev = s.st_dev;
        f->ino = s.st_ino;
        f->mtime = s.st_mtim;
        f->names = read_names(fd);
    }
    for (const char *n = f->names; n && *n; n += strlen(n) + 1)
        if (!strcasecmp(n, want) && strlen(n) < size) {
            strcpy(out, n);
            found = 1;
            break;
        }
    pthread_mutex_unlock(&lock);
    return found;
}

/* An existing path that differs from path only in the case of its letters,
 * in buf, or NULL with errno as it was. With creating, the last name may be
 * missing in any case: its folder is found, and the name kept as given. */
const char *ferry_case_path(int dirfd, const char *path, int creating, char *buf, size_t size)
{
    static int off = -1;
    if (off < 0) {
        const char *e = getenv("FERRY_CASE_SENSITIVE");
        off = e && *e && *e != '0';
    }
    int saved = errno;
    if (off || !path || !*path || strlen(path) >= PATH_MAX || size < 2) {
        errno = saved;
        return NULL;
    }
    char work[PATH_MAX];
    strcpy(work, path);
    size_t len = 0;
    int at = path[0] == '/' ? -1 : dirfd;
    if (path[0] == '/')
        buf[len++] = '/';
    buf[len] = 0;
    int changed = 0;
    char *save = NULL;
    char *name = strtok_r(work, "/", &save);
    while (name) {
        char *next = strtok_r(NULL, "/", &save);
        char real[NAME_MAX + 1];
        const char *use = name;
        size_t need = len + strlen(name) + 2;
        if (need > size)
            goto none;
        char probe[PATH_MAX];
        snprintf(probe, sizeof probe, "%s%s", buf, name);
        struct stat s;
        int there = at == -1 ? lstat(probe, &s) == 0 : fstatat(at, probe, &s, AT_SYMLINK_NOFOLLOW) == 0;
        if (!there && strcmp(name, ".") && strcmp(name, "..")) {
            int fd = at == -1 ? open(len ? buf : "/", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
                              : openat(at, len ? buf : ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
            int found = fd >= 0 && find_name(fd, name, real, sizeof real);
            if (fd >= 0)
                close(fd);
            if (found) {
                use = real;
                changed = 1;
            } else if (!(creating && !next))
                goto none;
        }
        len += (size_t)snprintf(buf + len, size - len, "%s%s", use, next ? "/" : "");
        name = next;
    }
    if (changed) {
        errno = saved;
        return buf;
    }
none:
    errno = saved;
    return NULL;
}
