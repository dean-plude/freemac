/* SPDX-License-Identifier: GPL-3.0-or-later
 * profiles and system_profiler, two Mac tools that apps ask about the
 * machine (freemac 1.380). This system has neither /usr/bin/profiles nor
 * /usr/sbin/system_profiler, so when a Mac program starts one of those
 * paths, Ferry runs this instead (ferry --profiles ARGS, ferry
 * --system_profiler ARGS). Apps built on Chromium, ONLYOFFICE among them,
 * run both at start to learn whether the machine is managed by an
 * organisation; with the tool missing, the spawn fails and the app then
 * waits for "any child", which takes the exit of a child that another part
 * of the app is waiting for.
 * Written from the profiles(1) and system_profiler(8) man pages; our own
 * code. A freemac machine is never enrolled in device management and holds
 * no configuration profiles, so that is what both tools report.
 *
 *   profiles status -type enrollment   "Enrolled via DEP: No" and
 *                                      "MDM enrollment: No"
 *   profiles list | show               no profiles installed
 *   system_profiler [-xml] TYPE...     each data type asked for, with no
 *                                      items; -xml gives the Mac's property
 *                                      list form (an array with one
 *                                      dictionary for each type)
 *   system_profiler -listDataTypes     the types it knows
 */
#include <stdio.h>
#include <string.h>

int ferry_profiles(int argc, char **argv);
int ferry_system_profiler(int argc, char **argv);

int ferry_profiles(int argc, char **argv)
{
    const char *verb = argc > 0 ? argv[0] : "";
    if (!strcmp(verb, "status")) {
        printf("Enrolled via DEP: No\nMDM enrollment: No\n");
        return 0;
    }
    if (!strcmp(verb, "list") || !strcmp(verb, "show") || !strcmp(verb, "-P") || !strcmp(verb, "-L")) {
        printf("There are no configuration profiles installed\n");
        return 0;
    }
    if (!strcmp(verb, "version")) {
        printf("profiles version 1.0 (freemac)\n");
        return 0;
    }
    fprintf(stderr, "Usage: profiles status -type enrollment | list | show\n");
    return 1;
}

static const char *const known_types[] = {
    "SPConfigurationProfileDataType", "SPHardwareDataType", "SPSoftwareDataType", "SPDisplaysDataType",
    "SPStorageDataType", "SPNetworkDataType", "SPUSBDataType", "SPAudioDataType", NULL,
};

static void xml_escape(const char *s)
{
    for (; *s; s++) {
        if (*s == '<')
            fputs("&lt;", stdout);
        else if (*s == '>')
            fputs("&gt;", stdout);
        else if (*s == '&')
            fputs("&amp;", stdout);
        else
            putchar(*s);
    }
}

int ferry_system_profiler(int argc, char **argv)
{
    int xml = 0, ntypes = 0;
    const char *types[64];
    for (int i = 0; i < argc; i++) {
        if (!strcmp(argv[i], "-xml"))
            xml = 1;
        else if (!strcmp(argv[i], "-listDataTypes")) {
            printf("Available Datatypes:\n");
            for (int k = 0; known_types[k]; k++)
                printf("%s\n", known_types[k]);
            return 0;
        } else if (!strcmp(argv[i], "-detailLevel") || !strcmp(argv[i], "-timeout")) {
            i++; /* its value */
        } else if (argv[i][0] != '-' && ntypes < 64) {
            types[ntypes++] = argv[i];
        }
    }
    if (!ntypes) {
        for (int k = 0; known_types[k] && ntypes < 64; k++)
            types[ntypes++] = known_types[k];
    }
    if (!xml)
        return 0; /* nothing to list under any type */
    printf("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
           "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" "
           "\"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
           "<plist version=\"1.0\">\n<array>\n");
    for (int i = 0; i < ntypes; i++) {
        printf("\t<dict>\n\t\t<key>_dataType</key>\n\t\t<string>");
        xml_escape(types[i]);
        printf("</string>\n\t\t<key>_items</key>\n\t\t<array/>\n\t</dict>\n");
    }
    printf("</array>\n</plist>\n");
    return 0;
}
