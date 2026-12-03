/* SPDX-License-Identifier: GPL-3.0-or-later
 * What LMMS's official download needed (freemac 1.308):
 *   - a library named by a full path that isn't there is looked for under
 *     its own file name, as dyld does: its FFTW names Homebrew's
 *     /usr/local/lib/gcc/10/libgcc_s.1.dylib, which is libSystem's here, and
 *     this program also links a library at /opt/gone that waits in ~/lib;
 *   - the old Component Manager calls that SDL 1.2, PortAudio and LMMS use
 *     to find and open the default output unit. */
#include <AudioToolbox/AudioToolbox.h>
#include <stdio.h>
#include <string.h>
#include <dlfcn.h>

/* CoreServices' Components.h and MacMemory.h; on a Mac the program binds
 * these to CoreServices, so here they're looked up by name as Ferry binds them */
typedef AudioComponent Component;
typedef AudioComponentDescription ComponentDescription;
static Component (*FindNextComponent)(Component after, ComponentDescription *desc);
static long (*CountComponents)(ComponentDescription *desc);
static OSErr (*OpenAComponent)(Component c, AudioComponentInstance *out);
static OSErr (*GetComponentInfo)(Component c, ComponentDescription *desc, char **name, char **info, char **icon);
static OSErr (*CloseComponent)(AudioComponentInstance u);
static char **(*NewHandle)(long size);
static void (*DisposeHandle)(char **h);

extern int leaf_answer(void);

int main(void)
{
#define FIND(f) *(void **)&f = dlsym(RTLD_DEFAULT, #f); if (!f) { printf("missing %s\n", #f); return 1; }
    FIND(FindNextComponent) FIND(CountComponents) FIND(OpenAComponent) FIND(GetComponentInfo) FIND(CloseComponent)
    FIND(NewHandle) FIND(DisposeHandle)
    printf("library from ~/lib: %d\n", leaf_answer());

    ComponentDescription want = {kAudioUnitType_Output, kAudioUnitSubType_DefaultOutput, kAudioUnitManufacturer_Apple,
                                 0, 0};
    printf("default outputs: %ld\n", CountComponents(&want));
    Component c = FindNextComponent(NULL, &want);
    printf("found: %d, none after it: %d\n", c != NULL, FindNextComponent(c, &want) == NULL);

    ComponentDescription got;
    memset(&got, 0, sizeof got);
    char **name = NewHandle(0);
    OSErr err = GetComponentInfo(c, &got, name, NULL, NULL);
    int len = name && *name ? (unsigned char)(*name)[0] : -1;
    printf("info: %d, same subtype: %d, name is a Pascal string: %d\n", err,
           got.componentSubType == kAudioUnitSubType_DefaultOutput, len > 0 && len < 256);
    DisposeHandle(name);

    AudioComponentInstance u = NULL;
    printf("opened: %d\n", OpenAComponent(c, &u) == noErr && u != NULL);
    printf("initialized: %d\n", AudioUnitInitialize(u) == noErr);
    AudioUnitUninitialize(u);
    printf("closed: %d\n", CloseComponent(u));
    printf("open nothing: %d\n", OpenAComponent(NULL, &u) != noErr);
    return 0;
}
