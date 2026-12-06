/* Ferry test: a Mac's disk ignores the case of names, so apps open their
 * own files under names that differ in case from the ones on disk (a
 * Resources folder asked for as resources). Ferry looks again for a name
 * that differs only in case when a lookup finds nothing (freemac 1.371,
 * Spyder's QtWebEngine). With FERRY_CASE_SENSITIVE=1 it doesn't. */
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

int main(void)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    char top[] = "/tmp/ferry-case-XXXXXX";
    if (!mkdtemp(top))
        return 1;
    char path[PATH_MAX];
    snprintf(path, sizeof path, "%s/Contents", top);
    mkdir(path, 0755);
    snprintf(path, sizeof path, "%s/Contents/Resources", top);
    mkdir(path, 0755);
    snprintf(path, sizeof path, "%s/Contents/Resources/icudtl.dat", top);
    FILE *f = fopen(path, "w");
    fputs("data", f);
    fclose(f);

    snprintf(path, sizeof path, "%s/contents/resources/ICUDTL.dat", top);
    int fd = open(path, O_RDONLY);
    char buf[8] = {0};
    printf("open: %s\n", fd >= 0 && read(fd, buf, 4) == 4 ? buf : "missing");
    if (fd >= 0)
        close(fd);
    f = fopen(path, "r");
    printf("fopen: %s\n", f ? "found" : "missing");
    if (f)
        fclose(f);
    struct stat st;
    printf("stat: %d size %lld\n", stat(path, &st), stat(path, &st) == 0 ? (long long)st.st_size : -1LL);
    printf("access: %d\n", access(path, R_OK));
    char *real = realpath(path, NULL);
    const char *tail = real ? strstr(real, "/Contents/") : NULL;
    printf("realpath: %s\n", tail ? tail : "missing");
    free(real);

    snprintf(path, sizeof path, "%s/CONTENTS/resources", top);
    DIR *d = opendir(path);
    int names = 0;
    if (d) {
        struct dirent *e;
        while ((e = readdir(d)))
            names += e->d_name[0] != '.';
        closedir(d);
    }
    printf("opendir: %s, %d name\n", d ? "found" : "missing", names);

    snprintf(path, sizeof path, "%s/Contents", top);
    int dir = open(path, O_RDONLY | O_DIRECTORY);
    printf("openat: %d\n", dir >= 0 && (fd = openat(dir, "RESOURCES/Icudtl.DAT", O_RDONLY)) >= 0);
    if (dir >= 0 && fd >= 0)
        close(fd);
    printf("fstatat: %d\n", dir >= 0 ? fstatat(dir, "resources/icudtl.dat", &st, 0) : -2);
    if (dir >= 0)
        close(dir);

    snprintf(path, sizeof path, "%s/contents/RESOURCES/New.txt", top);
    fd = open(path, O_WRONLY | O_CREAT, 0644);
    if (fd >= 0)
        close(fd);
    snprintf(path, sizeof path, "%s/Contents/Resources/New.txt", top);
    printf("created in the folder on disk: %d\n", access(path, F_OK) == 0);

    snprintf(path, sizeof path, "%s/Contents/Resources/nothing.dat", top);
    errno = 0;
    printf("a name that isn't there: %d errno %d\n", open(path, O_RDONLY), errno);

    snprintf(path, sizeof path, "%s/Contents/Resources/icudtl.dat", top);
    unlink(path);
    snprintf(path, sizeof path, "%s/Contents/Resources/New.txt", top);
    unlink(path);
    snprintf(path, sizeof path, "%s/contents/RESOURCES/New.txt", top);
    unlink(path);
    snprintf(path, sizeof path, "%s/Contents/Resources", top);
    rmdir(path);
    snprintf(path, sizeof path, "%s/Contents", top);
    rmdir(path);
    rmdir(top);
    return 0;
}
