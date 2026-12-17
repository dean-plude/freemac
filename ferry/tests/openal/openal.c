/* SPDX-License-Identifier: GPL-3.0-or-later */
/* OpenAL, which a Mac has as a framework and Ferry serves with this system's
 * OpenAL Soft (freemac 1.439, for Blender's sound): a device with no sound
 * hardware behind it, a context, a buffer of a tone and a source that plays
 * it to the end. The calls are declared here as the OpenAL 1.1 specification
 * gives them. */
#include <math.h>
#include <stdio.h>
#include <unistd.h>

typedef struct ALCdevice ALCdevice;
typedef struct ALCcontext ALCcontext;
ALCdevice *alcOpenDevice(const char *name);
char alcCloseDevice(ALCdevice *device);
ALCcontext *alcCreateContext(ALCdevice *device, const int *attributes);
char alcMakeContextCurrent(ALCcontext *context);
void alcDestroyContext(ALCcontext *context);
char alcIsExtensionPresent(ALCdevice *device, const char *name);
int alcGetError(ALCdevice *device);
const char *alGetString(int name);
int alGetError(void);
void alGenBuffers(int n, unsigned *buffers);
void alDeleteBuffers(int n, const unsigned *buffers);
void alBufferData(unsigned buffer, int format, const void *data, int size, int frequency);
void alGetBufferi(unsigned buffer, int name, int *value);
void alGenSources(int n, unsigned *sources);
void alDeleteSources(int n, const unsigned *sources);
void alSourcei(unsigned source, int name, int value);
void alSourcePlay(unsigned source);
void alGetSourcei(unsigned source, int name, int *value);
#define AL_VERSION 0xB002
#define AL_FORMAT_MONO16 0x1101
#define AL_SIZE 0x2004
#define AL_BUFFER 0x1009
#define AL_SOURCE_STATE 0x1010
#define AL_PLAYING 0x1012
#define AL_STOPPED 0x1014

int main(void)
{
    ALCdevice *device = alcOpenDevice(NULL);
    printf("a device: %s\n", device ? "yes" : "no");
    ALCcontext *context = alcCreateContext(device, NULL);
    printf("a context: %s, made current: %d\n", context ? "yes" : "no", alcMakeContextCurrent(context));
    const char *version = alGetString(AL_VERSION);
    printf("OpenAL 1.1: %s\n", version && version[0] == '1' && version[1] == '.' && version[2] == '1' ? "yes" : "no");
    printf("can list its devices: %d\n", alcIsExtensionPresent(NULL, "ALC_ENUMERATION_EXT"));

    static short tone[4410];   /* a tenth of a second at 44.1 kHz */
    for (int i = 0; i < 4410; i++)
        tone[i] = (short)(8000 * sin(i * 2 * M_PI * 440 / 44100));
    unsigned buffer = 0, source = 0;
    alGenBuffers(1, &buffer);
    alBufferData(buffer, AL_FORMAT_MONO16, tone, sizeof tone, 44100);
    int size = 0;
    alGetBufferi(buffer, AL_SIZE, &size);
    printf("a buffer of %d bytes\n", size);
    alGenSources(1, &source);
    alSourcei(source, AL_BUFFER, (int)buffer);
    alSourcePlay(source);
    int state = 0;
    alGetSourcei(source, AL_SOURCE_STATE, &state);
    printf("playing: %s\n", state == AL_PLAYING ? "yes" : "no");
    for (int i = 0; i < 300 && state == AL_PLAYING; i++) {
        usleep(10000);
        alGetSourcei(source, AL_SOURCE_STATE, &state);
    }
    printf("played to the end: %s\n", state == AL_STOPPED ? "yes" : "no");
    printf("errors: %d, %d\n", alGetError(), alcGetError(device));
    alDeleteSources(1, &source);
    alDeleteBuffers(1, &buffer);
    alcMakeContextCurrent(NULL);
    alcDestroyContext(context);
    printf("closed: %d\n", alcCloseDevice(device));
    return 0;
}
