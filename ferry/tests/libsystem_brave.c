/* libSystem calls Brave makes at start (freemac 1.345): getmntinfo_r_np,
 * the mounted file systems in a buffer the caller frees, and _dirhelper,
 * the user's folder, its temporary and its cache folder by number. */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <unistd.h>

int getmntinfo_r_np(struct statfs **out, int mode);
char *_dirhelper(int which, char *path, size_t len);

int main(void)
{
    struct statfs *list = NULL;
    int n = getmntinfo_r_np(&list, MNT_NOWAIT);
    int root = 0;
    for (int i = 0; i < n; i++)
        root |= !strcmp(list[i].f_mntonname, "/");
    printf("mounts: some %d, the root among them %d\n", n > 0, root);
    free(list);
    printf("no place for the list: %d errno %s\n", getmntinfo_r_np(NULL, MNT_NOWAIT), errno == EINVAL ? "EINVAL" : "?");

    char buf[1024], conf[1024];
    for (int i = 0; i < 3; i++) {
        char *p = _dirhelper(i, buf, sizeof buf);
        confstr(_CS_DARWIN_USER_DIR + i, conf, sizeof conf);
        printf("folder %d: given %d, the buffer %d, as confstr says %d, ends in / %d\n", i, p != NULL, p == buf,
               p && !strcmp(p, conf), p && p[strlen(p) - 1] == '/');
    }
    printf("another number: %s\n", _dirhelper(3, buf, sizeof buf) ? "given" : "NULL");
    printf("too small: %s\n", _dirhelper(0, buf, 2) ? "given" : "NULL");
    return 0;
}
