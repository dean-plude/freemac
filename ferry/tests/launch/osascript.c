// SPDX-License-Identifier: GPL-3.0-or-later
/* A Mac program that runs AppleScript with osascript, as Espanso and
 * installers do (freemac 1.326): Ferry runs its own osascript
 * (src/osascript.c), named with or without its folder. With an argument,
 * it runs that script, a line to each argument, and passes on its output
 * and exit status (for osascript_test.sh). It asks which for osascript
 * first, as the Flutter file picker does, and reaches a file through the
 * Mac's name for the disk, /Volumes/Macintosh HD, as the picker turns the
 * HFS path osascript answers into a POSIX one (freemac 1.360, AppFlowy).
 * Our own test. */
#include <fcntl.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

static int run(const char *program, char *const argv[], char *out, size_t size)
{
    int p[2];
    if (pipe(p))
        return -1;
    posix_spawn_file_actions_t fa;
    posix_spawn_file_actions_init(&fa);
    posix_spawn_file_actions_adddup2(&fa, p[1], 1);
    posix_spawn_file_actions_addclose(&fa, p[0]);
    pid_t pid;
    int rc = strchr(program, '/') ? posix_spawn(&pid, program, &fa, NULL, argv, environ)
                                   : posix_spawnp(&pid, program, &fa, NULL, argv, environ);
    close(p[1]);
    if (rc) {
        close(p[0]);
        return -1;
    }
    size_t got = 0;
    ssize_t n;
    while (got + 1 < size && (n = read(p[0], out + got, size - 1 - got)) > 0)
        got += (size_t)n;
    out[got] = 0;
    close(p[0]);
    int status;
    waitpid(pid, &status, 0);
    return WIFEXITED(status) ? WEXITSTATUS(status) : 128;
}

int main(int argc, char **argv)
{
    char out[4096];
    if (argc > 1) {    /* each argument a line of the script */
        char *av[64] = {"osascript"};
        int n = 1;
        for (int i = 1; i < argc && n < 61; i++) {
            av[n++] = "-e";
            av[n++] = argv[i];
        }
        av[n] = NULL;
        int rc = run("osascript", av, out, sizeof out);
        fputs(out, stdout);
        return rc;
    }
    char *a1[] = {"osascript", "-e", "return \"hello from \" & \"AppleScript\"", NULL};
    int rc = run("osascript", a1, out, sizeof out);
    printf("osascript: %d %s", rc, out);
    char *a2[] = {"/usr/bin/osascript", "-e", "on run argv", "-e", "return (item 1 of argv) & \" \" & (count argv)", "-e",
                  "end run", "one", "two", NULL};
    rc = run("/usr/bin/osascript", a2, out, sizeof out);
    printf("/usr/bin/osascript: %d %s", rc, out);
    char *a3[] = {"osascript", "-e", "do shell script \"printf 'a\\\\nb'\"", NULL};
    rc = run("osascript", a3, out, sizeof out);
    for (char *c = out; *c; c++)
        if (*c == '\r')
            *c = '|';
    printf("do shell script: %d %s", rc, out);
    char *a4[] = {"osascript", "-e", "error \"nope\" number 7", NULL};
    rc = run("osascript", a4, out, sizeof out);
    printf("error: %d\n", rc);

    char *w1[] = {"which", "osascript", NULL};
    rc = run("which", w1, out, sizeof out);
    printf("which osascript: %d %s", rc, out);
    /* as a Dart program runs it: fork, then execvp */
    int p[2];
    pid_t pid;
    fflush(stdout);
    if (pipe(p) == 0 && (pid = fork()) == 0) {
        dup2(p[1], 1);
        close(p[0]);
        execvp("which", w1);
        _exit(127);
    }
    close(p[1]);
    ssize_t got = read(p[0], out, sizeof out - 1);
    out[got > 0 ? got : 0] = 0;
    close(p[0]);
    int status;
    waitpid(pid, &status, 0);
    printf("which, by fork and execvp: %d %s", WEXITSTATUS(status), out);
    char *w2[] = {"which", "no-such-tool-here", NULL};
    rc = run("which", w2, out, sizeof out);
    printf("which no-such-tool-here: %d\n", rc);

    char path[1024], mac[1100], here[512];
    const char *home = getenv("HOME");
    snprintf(path, sizeof path, "%s%s%s/disk-name.txt", home[0] == '/' ? "" : getcwd(here, sizeof here),
             home[0] == '/' ? "" : "/", home);
    snprintf(mac, sizeof mac, "/Volumes/Macintosh HD%s", path);
    int fd = open(mac, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    int wrote = fd >= 0 && write(fd, "kept", 4) == 4;
    if (fd >= 0)
        close(fd);
    char back[8] = {0};
    fd = open(path, O_RDONLY);
    if (fd >= 0) {
        read(fd, back, sizeof back - 1);
        close(fd);
    }
    struct stat st;
    printf("through /Volumes/Macintosh HD: written %d, read back %s, there %d, the disk %d\n", wrote, back,
           stat(mac, &st) == 0, stat("/Volumes/Macintosh HD", &st) == 0 && S_ISDIR(st.st_mode));
    return 0;
}
