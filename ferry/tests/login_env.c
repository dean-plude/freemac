/* Ferry test: a Mac program always has USER and LOGNAME, as launchd sets
 * them, even when the program was started without them (UltiMaker Cura's
 * CuraEngine, freemac 1.328). The test runs with both unset. */
#include <pwd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(void)
{
    const char *user = getenv("USER"), *logname = getenv("LOGNAME");
    struct passwd *pw = getpwuid(getuid());
    printf("USER set: %s\n", user && *user ? "yes" : "no");
    printf("LOGNAME is USER: %s\n", user && logname && !strcmp(user, logname) ? "yes" : "no");
    printf("USER is the signed-in name: %s\n", user && pw && !strcmp(user, pw->pw_name) ? "yes" : "no");
    return 0;
}
