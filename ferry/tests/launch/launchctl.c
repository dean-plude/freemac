/* SPDX-License-Identifier: GPL-3.0-or-later
 * launchctl as a Mac app runs it to keep a helper going after login, as
 * Espanso's "register the service" step does (freemac 1.325, Ferry 0.143.0):
 * a job's property list in ~/Library/LaunchAgents loaded with -w starts the
 * job at once (RunAtLoad), puts it in the list, and starts it at the next
 * login (an autostart entry); unloading with -w stops it, takes it out of
 * the list and keeps it from starting again; a job that isn't loaded is not
 * found. Ferry's own launchctl, run by its plain name as Espanso runs it. */
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;
#define LABEL "org.freemac.test.helper"

/* launchctl ARGS, its output in OUT; its exit status */
static int launchctl(const char *out, const char *a, const char *b, const char *c)
{
    char *argv[] = {"launchctl", (char *)a, (char *)b, (char *)c, NULL};
    posix_spawn_file_actions_t fa;
    posix_spawn_file_actions_init(&fa);
    posix_spawn_file_actions_addopen(&fa, 1, out ? out : "/dev/null", O_WRONLY | O_CREAT | O_TRUNC, 0644);
    posix_spawn_file_actions_addopen(&fa, 2, "/dev/null", O_WRONLY, 0);
    pid_t pid;
    int rc = posix_spawnp(&pid, "launchctl", &fa, NULL, argv, environ);
    posix_spawn_file_actions_destroy(&fa);
    if (rc) {
        printf("launchctl didn't start: %s\n", strerror(rc));
        return -1;
    }
    int status;
    while (waitpid(pid, &status, 0) < 0 && errno == EINTR)
        ;
    return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

static int exists(const char *path)
{
    struct stat st;
    return stat(path, &st) == 0;
}

static int has(const char *path, const char *text)
{
    char buf[4096] = "";
    FILE *f = fopen(path, "r");
    if (!f)
        return 0;
    size_t n = fread(buf, 1, sizeof buf - 1, f);
    buf[n] = 0;
    fclose(f);
    return strstr(buf, text) != NULL;
}

/* how many times the job has run so far */
static int runs(const char *log)
{
    FILE *f = fopen(log, "r");
    int n = 0, c;
    if (!f)
        return 0;
    while ((c = fgetc(f)) != EOF)
        n += c == '\n';
    fclose(f);
    return n;
}

int main(void)
{
    const char *home = getenv("HOME"), *config = getenv("XDG_CONFIG_HOME");
    char dir[1024], plist[1024], log[1024], listed[1024], autostart[1024], disabled[1024];
    snprintf(dir, sizeof dir, "%s/Library/LaunchAgents", home);
    snprintf(plist, sizeof plist, "%s/" LABEL ".plist", dir);
    snprintf(log, sizeof log, "%s/helper.log", home);
    snprintf(listed, sizeof listed, "%s/listed", home);
    snprintf(autostart, sizeof autostart, "%s/autostart/ferry-launchd-" LABEL ".desktop", config);
    snprintf(disabled, sizeof disabled, "%s/ferry/launchd-disabled/" LABEL, config);
    char lib[1024];
    snprintf(lib, sizeof lib, "%s/Library", home);
    mkdir(lib, 0755);
    mkdir(dir, 0755);
    FILE *f = fopen(plist, "w");
    fprintf(f, "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<plist version=\"1.0\">\n<dict>\n"
               "  <key>Label</key><string>" LABEL "</string>\n"
               "  <key>ProgramArguments</key>\n  <array>\n    <string>/bin/sh</string>\n"
               "    <string>-c</string>\n    <string>echo \"ran with $GREETING\" &gt;&gt; \"$0\"; sleep 30</string>\n"
               "    <string>%s</string>\n  </array>\n"
               "  <key>EnvironmentVariables</key><dict><key>GREETING</key><string>hello</string></dict>\n"
               "  <key>RunAtLoad</key><true/>\n</dict>\n</plist>\n",
            log);
    fclose(f);

    printf("load -w: exit %d\n", launchctl(NULL, "load", "-w", plist));
    for (int i = 0; i < 100 && !runs(log); i++)
        usleep(50000);
    printf("the job ran: %d time(s), with its environment %d\n", runs(log), has(log, "ran with hello"));
    printf("loaded again: exit %d\n", launchctl(NULL, "load", plist, NULL));
    printf("list: exit %d, listed %d\n", launchctl(listed, "list", NULL, NULL), has(listed, "\t" LABEL "\n"));
    int rc = launchctl(listed, "list", LABEL, NULL);
    printf("list " LABEL ": exit %d, running %d\n", rc, has(listed, "\"PID\" = "));
    printf("starts at login: %d (runs launchctl %d)\n", exists(autostart), has(autostart, "--launchctl"));

    printf("unload -w: exit %d\n", launchctl(NULL, "unload", "-w", plist));
    printf("list " LABEL ": exit %d\n", launchctl(NULL, "list", LABEL, NULL));
    printf("starts at login: %d, turned off %d\n", exists(autostart), exists(disabled));
    printf("load a turned-off job: exit %d, runs %d\n", launchctl(NULL, "load", plist, NULL), runs(log));
    printf("load -w turns it on: exit %d\n", launchctl(NULL, "load", "-w", plist));
    for (int i = 0; i < 100 && runs(log) < 2; i++)
        usleep(50000);
    printf("ran again: %d, turned off %d\n", runs(log), exists(disabled));
    printf("stop and remove: exit %d %d\n", launchctl(NULL, "stop", LABEL, NULL), launchctl(NULL, "remove", LABEL, NULL));
    printf("start a job nobody loaded: exit %d\n", launchctl(NULL, "start", "org.freemac.test.nobody", NULL));
    unlink(autostart);
    return 0;
}
