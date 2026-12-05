// SPDX-License-Identifier: GPL-3.0-or-later
/* A Mac program that runs AppleScript with osascript, as Espanso and
 * installers do (freemac 1.326): Ferry runs its own osascript
 * (src/osascript.c), named with or without its folder. With an argument,
 * it runs that script, a line to each argument, and passes on its output
 * and exit status (for osascript_test.sh). Our own test. */
#include <spawn.h>
#include <stdio.h>
#include <string.h>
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
    return 0;
}
