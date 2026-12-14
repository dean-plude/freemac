/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Finding what a Mac program imports.
 *
 *   1. Ferry's own versions (the tables in errno.c, stdio.c, posix.c and here),
 *      for calls whose numbers or data layouts differ between macOS and Linux.
 *   2. A list of C library calls that behave the same on both systems; those
 *      come straight from this system's C library.
 *   3. For Ferry's own drawing frameworks only, the Cairo, Pango and HarfBuzz
 *      calls listed in graphics/host.h (see host.c).
 *   4. Anything else becomes a stub that stops the program with a clear
 *      message if it is ever called. Ferry never guesses.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <malloc.h>
#include <math.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/mman.h>
#include <sys/random.h>
#include <time.h>
#include <unistd.h>
#include <wctype.h>

#include "ferry.h"
#include "cxx.h"

/* ---- libraries ---------------------------------------------------------------- */

int ferry_library_supported(const char *name)
{
    /* libSystem is macOS's C library; its pieces live under /usr/lib/system. */
    return !strcmp(name, "/usr/lib/libSystem.B.dylib")
        || !strncmp(name, "/usr/lib/system/", 16)
        || !strcmp(name, "/usr/lib/libobjc.A.dylib")
        || !strcmp(name, "/usr/lib/libiconv.2.dylib") /* libc_vlc.c */
        || !strcmp(name, "/usr/lib/libcompression.dylib") /* compression.c */
        /* Mac's libgcc_s is the unwinder and compiler helpers, which libSystem
         * holds here too (freemac 1.308, LMMS's FFTW) */
        || !strcmp(name, "/usr/lib/libgcc_s.1.dylib")
        || !strcmp(name, FERRY_HOST_LIBRARY)
        || ferry_twin_library(name)
        || ferry_cxx_library(name);
}

/* ---- the program's own details ------------------------------------------------- */

static int program_argc;
static char **program_argv;
static char program_path[4096];
extern char **environ;

void ferry_program_started(const char *path, int argc, char **argv)
{
    program_argc = argc;
    program_argv = argv;
    if (!realpath(path, program_path))
        snprintf(program_path, sizeof program_path, "%s", path);
}

static char ***mac_NSGetEnviron(void) { return ferry_program_environ(); }
static int *mac_NSGetArgc(void) { return &program_argc; }
static char ***mac_NSGetArgv(void) { return &program_argv; }
static char **mac_NSGetProgname(void) { return &program_argv[0]; }

static int mac_NSGetExecutablePath(char *buf, uint32_t *size)
{
    size_t need = strlen(program_path) + 1;
    if (need > *size) {
        *size = need;
        return -1;
    }
    memcpy(buf, program_path, need);
    return 0;
}

static const char *mac_getprogname(void)
{
    const char *slash = program_argv && program_argv[0] ? strrchr(program_argv[0], '/') : NULL;
    return slash ? slash + 1 : program_argv && program_argv[0] ? program_argv[0] : "";
}

/* ---- safety checks the compiler adds ---------------------------------------- */

static uintptr_t stack_guard;

__attribute__((constructor)) static void make_guard(void)
{
    if (getrandom(&stack_guard, sizeof stack_guard, 0) != sizeof stack_guard)
        stack_guard = (uintptr_t)&stack_guard ^ (uintptr_t)time(NULL) ^ 0x5f3759df;
    stack_guard &= ~(uintptr_t)0xff; /* a zero byte stops string overruns */
}

static void mac_stack_chk_fail(void)
{
    fputs("ferry: the program overran a buffer on its stack and was stopped\n", stderr);
    abort();
}

static void mac_assert_rtn(const char *func, const char *file, int line, const char *expr)
{
    fflush(stdout);
    if (func)
        fprintf(stderr, "Assertion failed: (%s), function %s, file %s, line %d.\n", expr, func, file, line);
    else
        fprintf(stderr, "Assertion failed: (%s), file %s, line %d.\n", expr, file, line);
    abort();
}

/* ---- timing --------------------------------------------------------------------- */

struct mac_timebase { uint32_t numer, denom; };

static uint64_t mac_absolute_time(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ull + ts.tv_nsec;
}

static int mac_timebase_info(struct mac_timebase *info)
{
    info->numer = 1;
    info->denom = 1; /* mach_absolute_time counts nanoseconds here */
    return 0;
}

/* clang turns sin(x) and cos(x) of the same x into one call on a Mac; both
 * systems return the pair of results in xmm0 and xmm1. */
struct mac_sincos { double s, c; };
struct mac_sincosf { float s, c; };
static struct mac_sincos mac_sincos_stret(double x) { return (struct mac_sincos){sin(x), cos(x)}; }
static struct mac_sincosf mac_sincosf_stret(float x) { return (struct mac_sincosf){sinf(x), cosf(x)}; }
/* A Mac's math library also has 10^x and sin, cos and tan of pi times x
   under these names (its <math.h> declares them for FFmpeg and others). */
/* <simd/math.h> calls a Mac's math library for whole vectors under these
   names (freemac Godot work: _simd_pow_f4); a vector goes in and comes
   back in xmm registers on both systems, one lane at a time here. */
typedef float mac_f2 __attribute__((vector_size(8)));
typedef float mac_f4 __attribute__((vector_size(16)));
typedef double mac_d2 __attribute__((vector_size(16)));
#define MAC_SIMD1(name, f, d)                                                                        \
    static mac_f2 mac_simd_##name##_f2(mac_f2 x) { return (mac_f2){f(x[0]), f(x[1])}; }              \
    static mac_f4 mac_simd_##name##_f4(mac_f4 x) { return (mac_f4){f(x[0]), f(x[1]), f(x[2]), f(x[3])}; } \
    static mac_d2 mac_simd_##name##_d2(mac_d2 x) { return (mac_d2){d(x[0]), d(x[1])}; }
#define MAC_SIMD2(name, f, d)                                                                        \
    static mac_f2 mac_simd_##name##_f2(mac_f2 x, mac_f2 y) { return (mac_f2){f(x[0], y[0]), f(x[1], y[1])}; } \
    static mac_f4 mac_simd_##name##_f4(mac_f4 x, mac_f4 y)                                           \
    {                                                                                                \
        return (mac_f4){f(x[0], y[0]), f(x[1], y[1]), f(x[2], y[2]), f(x[3], y[3])};                 \
    }                                                                                                \
    static mac_d2 mac_simd_##name##_d2(mac_d2 x, mac_d2 y) { return (mac_d2){d(x[0], y[0]), d(x[1], y[1])}; }
MAC_SIMD2(pow, powf, pow)
MAC_SIMD2(atan2, atan2f, atan2)
MAC_SIMD2(fmod, fmodf, fmod)
MAC_SIMD1(exp, expf, exp)
MAC_SIMD1(exp2, exp2f, exp2)
MAC_SIMD1(log, logf, log)
MAC_SIMD1(log2, log2f, log2)
MAC_SIMD1(log10, log10f, log10)
MAC_SIMD1(sin, sinf, sin)
MAC_SIMD1(cos, cosf, cos)
MAC_SIMD1(tan, tanf, tan)
MAC_SIMD1(asin, asinf, asin)
MAC_SIMD1(acos, acosf, acos)
MAC_SIMD1(atan, atanf, atan)
MAC_SIMD1(cbrt, cbrtf, cbrt)
static double mac_exp10(double x) { return pow(10.0, x); }
/* What math_errhandling reads on a Mac, where the math library reports errors
 * through the floating-point exception flags and leaves errno alone
 * (MATH_ERREXCEPT); Electron 39's Chromium asks (freemac 1.356, Beekeeper
 * Studio) */
static int mac_math_errhandling(void) { return 2; }
static float mac_exp10f(float x) { return powf(10.0f, x); }
static double mac_sinpi(double x) { double r = fmod(x, 2.0); return (r == 0.0 || r == 1.0 || r == -1.0) ? copysign(0.0, x) : sin(M_PI * r); }
static float mac_sinpif(float x) { return (float)mac_sinpi(x); }
static double mac_cospi(double x) { double r = fmod(fabs(x), 2.0); return (r == 0.5 || r == 1.5) ? 0.0 : cos(M_PI * r); }
static float mac_cospif(float x) { return (float)mac_cospi(x); }
static double mac_tanpi(double x) { return mac_sinpi(x) / mac_cospi(x); }
static float mac_tanpif(float x) { return (float)mac_tanpi(x); }


/* ---- character classes ----------------------------------------------------------
 * Mac headers test ASCII characters against a table in _DefaultRuneLocale and
 * call __maskrune for the rest. The bit values are the BSD _CTYPE_ ones. */

#define CT_A 0x00000100u /* alpha */
#define CT_C 0x00000200u /* control */
#define CT_D 0x00000400u /* digit */
#define CT_G 0x00000800u /* graph */
#define CT_L 0x00001000u /* lower */
#define CT_P 0x00002000u /* punct */
#define CT_S 0x00004000u /* space */
#define CT_U 0x00008000u /* upper */
#define CT_X 0x00010000u /* hex digit */
#define CT_B 0x00020000u /* blank */
#define CT_R 0x00040000u /* print */

struct mac_rune_locale {
    char magic[8];
    char encoding[32];
    void *sgetrune, *sputrune;
    int32_t invalid_rune;
    uint32_t runetype[256];
    int32_t maplower[256];
    int32_t mapupper[256];
    uint8_t rest[256]; /* range tables and variable data we leave empty */
};
_Static_assert(__builtin_offsetof(struct mac_rune_locale, runetype) == 60, "runetype offset");

static struct mac_rune_locale default_rune = {.magic = "RuneMagA", .encoding = "NONE", .invalid_rune = 0xfffd};

static uint32_t classify(int c)
{
    uint32_t t = 0;
    if (c < 0 || c > 127)
        return 0;
    if (c < 32 || c == 127)
        t |= CT_C;
    if (c == ' ' || c == '\t')
        t |= CT_B;
    if (c == ' ' || (c >= '\t' && c <= '\r'))
        t |= CT_S;
    if (c >= 32 && c < 127)
        t |= CT_R;
    if (c > 32 && c < 127)
        t |= CT_G;
    if (c >= '0' && c <= '9')
        t |= CT_D | CT_X | (uint32_t)(c - '0');
    if (c >= 'a' && c <= 'z')
        t |= CT_A | CT_L;
    if (c >= 'A' && c <= 'Z')
        t |= CT_A | CT_U;
    if ((c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'))
        t |= CT_X;
    if ((t & CT_G) && !(t & (CT_A | CT_D)))
        t |= CT_P;
    return t;
}

__attribute__((constructor)) static void make_runes(void)
{
    for (int c = 0; c < 256; c++) {
        default_rune.runetype[c] = classify(c);
        default_rune.maplower[c] = (c >= 'A' && c <= 'Z') ? c + 32 : c;
        default_rune.mapupper[c] = (c >= 'a' && c <= 'z') ? c - 32 : c;
    }
}

static struct mac_rune_locale *current_rune = &default_rune;

/* ASCII from the table; past it, what the locale says (freemac 1.394) */
static uint32_t mac_maskrune(int32_t c, unsigned long mask)
{
    if (c >= 0 && c < 128)
        return default_rune.runetype[c] & mask;
    return ferry_wide_ctype(c, 0, NULL) & mask;
}
static uint32_t mac_maskrune_l(int32_t c, unsigned long mask, void *locale)
{
    if (c >= 0 && c < 128)
        return default_rune.runetype[c] & mask;
    return ferry_wide_ctype(c, 1, locale) & mask;
}
/* past ASCII, the character's case in the thread's locale (freemac 1.394) */
static int32_t mac_tolower(int32_t c) { return c >= 0 && c < 128 ? default_rune.maplower[c] : c < 0 ? c : (int32_t)towlower((wint_t)c); }
static int32_t mac_toupper(int32_t c) { return c >= 0 && c < 128 ? default_rune.mapupper[c] : c < 0 ? c : (int32_t)towupper((wint_t)c); }

/* ---- tables ------------------------------------------------------------------- */

void ferry_unwind_resume(void *exception); /* objc/unwind.S */

int *mac_error(void);
/* <err.h>: a message after the program's name, then the error's text, as a
 * Mac prints them; the err forms then exit. Python.org's app launcher reports
 * a failed exec so (Thonny, freemac 1.NEXT). */
static void mac_vwarnc(int code, int with_code, const char *fmt, va_list ap)
{
    fprintf(stderr, "%s: ", mac_getprogname());
    if (fmt) {
        vfprintf(stderr, fmt, ap);
        if (with_code)
            fputs(": ", stderr);
    }
    if (with_code)
        fputs(strerror(ferry_errno_to_linux(code)), stderr);
    fputc('\n', stderr);
}
static int current_errno(void) { return *mac_error(); }
static void mac_vwarn(const char *fmt, va_list ap) { mac_vwarnc(current_errno(), 1, fmt, ap); }
static void mac_vwarnx(const char *fmt, va_list ap) { mac_vwarnc(0, 0, fmt, ap); }
static void mac_vwarnc_(int code, const char *fmt, va_list ap) { mac_vwarnc(code, 1, fmt, ap); }
static void mac_warn(const char *fmt, ...) { int e = current_errno(); va_list ap; va_start(ap, fmt); mac_vwarnc(e, 1, fmt, ap); va_end(ap); }
static void mac_warnx(const char *fmt, ...) { va_list ap; va_start(ap, fmt); mac_vwarnc(0, 0, fmt, ap); va_end(ap); }
static void mac_warnc(int code, const char *fmt, ...) { va_list ap; va_start(ap, fmt); mac_vwarnc(code, 1, fmt, ap); va_end(ap); }
static void mac_verr(int status, const char *fmt, va_list ap) { mac_vwarnc(current_errno(), 1, fmt, ap); exit(status); }
static void mac_verrx(int status, const char *fmt, va_list ap) { mac_vwarnc(0, 0, fmt, ap); exit(status); }
static void mac_verrc(int status, int code, const char *fmt, va_list ap) { mac_vwarnc(code, 1, fmt, ap); exit(status); }
static void mac_err(int status, const char *fmt, ...) { int e = current_errno(); va_list ap; va_start(ap, fmt); mac_vwarnc(e, 1, fmt, ap); va_end(ap); exit(status); }
static void mac_errx(int status, const char *fmt, ...) { va_list ap; va_start(ap, fmt); mac_vwarnc(0, 0, fmt, ap); va_end(ap); exit(status); }
static void mac_errc(int status, int code, const char *fmt, ...) { va_list ap; va_start(ap, fmt); mac_vwarnc(code, 1, fmt, ap); va_end(ap); exit(status); }

char *mac_strerror(int);
int mac_strerror_r(int, char *, size_t);
void mac_perror(const char *);

const struct ferry_symbol ferry_core_symbols[] = {
    {"__error", mac_error},
    {"strerror", mac_strerror},
    {"strerror_r", mac_strerror_r},
    {"perror", mac_perror},
    {"err", mac_err}, {"errx", mac_errx}, {"errc", mac_errc},
    {"verr", mac_verr}, {"verrx", mac_verrx}, {"verrc", mac_verrc},
    {"warn", mac_warn}, {"warnx", mac_warnx}, {"warnc", mac_warnc},
    {"vwarn", mac_vwarn}, {"vwarnx", mac_vwarnx}, {"vwarnc", mac_vwarnc_},
    {"_NSGetEnviron", mac_NSGetEnviron},
    {"_NSGetArgc", mac_NSGetArgc},
    {"_NSGetArgv", mac_NSGetArgv},
    {"_NSGetProgname", mac_NSGetProgname},
    {"_NSGetExecutablePath", mac_NSGetExecutablePath},
    {"getprogname", mac_getprogname},
    {"__stack_chk_guard", &stack_guard},
    {"__stack_chk_fail", mac_stack_chk_fail},
    {"__assert_rtn", mac_assert_rtn},
    {"mach_absolute_time", mac_absolute_time},
    {"mach_continuous_time", mac_absolute_time},
    /* the same clock, read cheaply on a Mac; as cheap here (freemac 1.NEXT, JabRef's web view) */
    {"mach_approximate_time", mac_absolute_time},
    {"mach_continuous_approximate_time", mac_absolute_time},
    {"mach_timebase_info", mac_timebase_info},
    {"_DefaultRuneLocale", &default_rune},
    {"_CurrentRuneLocale", &current_rune},
    {"__maskrune", mac_maskrune},
    {"__maskrune_l", mac_maskrune_l},
    {"__tolower", mac_tolower},
    {"__toupper", mac_toupper},
    {"_Unwind_Resume", ferry_unwind_resume},
    /* clang lowers memset(p, 0, n) to this name on a Mac */
    {"__bzero", bzero},
    /* clang calls it on a Mac before a frame larger than a page */
    /* not a symbol of this system's C library (it wraps __cxa_atexit) */
    {"atexit", atexit},
    {"__sincos_stret", mac_sincos_stret},
    {"__sincosf_stret", mac_sincosf_stret},
    {"__exp10", mac_exp10},
    {"__exp10f", mac_exp10f},
    {"__math_errhandling", mac_math_errhandling},
    {"_simd_pow_f2", mac_simd_pow_f2},
    {"_simd_pow_f4", mac_simd_pow_f4},
    {"_simd_pow_d2", mac_simd_pow_d2},
    {"_simd_atan2_f2", mac_simd_atan2_f2},
    {"_simd_atan2_f4", mac_simd_atan2_f4},
    {"_simd_atan2_d2", mac_simd_atan2_d2},
    {"_simd_fmod_f2", mac_simd_fmod_f2},
    {"_simd_fmod_f4", mac_simd_fmod_f4},
    {"_simd_fmod_d2", mac_simd_fmod_d2},
    {"_simd_exp_f2", mac_simd_exp_f2},
    {"_simd_exp_f4", mac_simd_exp_f4},
    {"_simd_exp_d2", mac_simd_exp_d2},
    {"_simd_exp2_f2", mac_simd_exp2_f2},
    {"_simd_exp2_f4", mac_simd_exp2_f4},
    {"_simd_exp2_d2", mac_simd_exp2_d2},
    {"_simd_log_f2", mac_simd_log_f2},
    {"_simd_log_f4", mac_simd_log_f4},
    {"_simd_log_d2", mac_simd_log_d2},
    {"_simd_log2_f2", mac_simd_log2_f2},
    {"_simd_log2_f4", mac_simd_log2_f4},
    {"_simd_log2_d2", mac_simd_log2_d2},
    {"_simd_log10_f2", mac_simd_log10_f2},
    {"_simd_log10_f4", mac_simd_log10_f4},
    {"_simd_log10_d2", mac_simd_log10_d2},
    {"_simd_sin_f2", mac_simd_sin_f2},
    {"_simd_sin_f4", mac_simd_sin_f4},
    {"_simd_sin_d2", mac_simd_sin_d2},
    {"_simd_cos_f2", mac_simd_cos_f2},
    {"_simd_cos_f4", mac_simd_cos_f4},
    {"_simd_cos_d2", mac_simd_cos_d2},
    {"_simd_tan_f2", mac_simd_tan_f2},
    {"_simd_tan_f4", mac_simd_tan_f4},
    {"_simd_tan_d2", mac_simd_tan_d2},
    {"_simd_asin_f2", mac_simd_asin_f2},
    {"_simd_asin_f4", mac_simd_asin_f4},
    {"_simd_asin_d2", mac_simd_asin_d2},
    {"_simd_acos_f2", mac_simd_acos_f2},
    {"_simd_acos_f4", mac_simd_acos_f4},
    {"_simd_acos_d2", mac_simd_acos_d2},
    {"_simd_atan_f2", mac_simd_atan_f2},
    {"_simd_atan_f4", mac_simd_atan_f4},
    {"_simd_atan_d2", mac_simd_atan_d2},
    {"_simd_cbrt_f2", mac_simd_cbrt_f2},
    {"_simd_cbrt_f4", mac_simd_cbrt_f4},
    {"_simd_cbrt_d2", mac_simd_cbrt_d2},
    {"__sinpi", mac_sinpi},
    {"__sinpif", mac_sinpif},
    {"__cospi", mac_cospi},
    {"__cospif", mac_cospif},
    {"__tanpi", mac_tanpi},
    {"__tanpif", mac_tanpif},
    /* Ferry's Foundation reaches ICU and libxml2 through this (src/host.c) */
    {"ferry_twin_symbol", ferry_twin_symbol},
    /* Ferry's own: this system's libcurl, for Foundation (host.c) */
    {"ferry_network_symbol", ferry_network_symbol},
    /* Ferry's own: this system's OpenSSL, for the Security framework (host.c) */
    {"ferry_crypto_symbol", ferry_crypto_symbol},
    {"ferry_server_certificates", ferry_server_certificates},
    /* Ferry's own: the macOS version it presents, for Foundation (sysversion.c) */
    {"ferry_macos_version", ferry_macos_version},
    /* Ferry's own: Ferry's path, which the Mac program's /proc/self/exe no
     * longer gives (libc_apps.c) */
    {"ferry_self_exe", ferry_self_exe},
    /* Ferry's own: this system's GIO, for distributed notifications (host.c) */
    {"ferry_bus_symbol", ferry_bus_symbol},
    /* Ferry's own: this system's WebKitGTK, for Ferry's WebKit (host.c) */
    {"ferry_webkit_symbol", ferry_webkit_symbol},
    /* Ferry's own: this system's JavaScriptCore, for Ferry's JavaScriptCore (host.c) */
    {"ferry_jsc_symbol", ferry_jsc_symbol},
    /* Ferry's own: this system's libpulse, for Ferry's Core Audio (host.c, 1.234) */
    {"ferry_sound_symbol", ferry_sound_symbol},
    /* Ferry's own: this system's FluidSynth, for Core Audio's synth units (host.c) */
    {"ferry_synth_symbol", ferry_synth_symbol},
    /* Ferry's own: this system's EGL and OpenGL, for Ferry's OpenGL (host.c) */
    {"ferry_gl_symbol", ferry_gl_symbol},
    /* Ferry's own: this system's Vulkan, for Metal on the graphics card (host.c) */
    {"ferry_vk_symbol", ferry_vk_symbol},
    /* Ferry's own: this system's Xlib, for screen capture (host.c, freemac 1.238) */
    {"ferry_capture_symbol", ferry_capture_symbol},
    /* Ferry's own: this system's cameras, for AVFoundation (camera.c, freemac 1.257) */
    {"ferry_camera_symbol", ferry_camera_symbol},
    /* Ferry's own: this system's GStreamer, for AVFoundation's movie player (player.c, freemac 1.410) */
    {"ferry_movie_symbol", ferry_movie_symbol},
    /* Ferry's own: sound codecs through this system's FFmpeg, for Core Audio (codec.c, freemac 1.264) */
    {"ferry_acodec_available", ferry_acodec_available},
    {"ferry_acodec_open", ferry_acodec_open},
    {"ferry_acodec_info", ferry_acodec_info},
    {"ferry_acodec_send", ferry_acodec_send},
    {"ferry_acodec_receive", ferry_acodec_receive},
    {"ferry_acodec_close", ferry_acodec_close},
    /* Ferry's own: H.264 encoding through it, for AVFoundation's movie files (codec.c, freemac 1.291) */
    {"ferry_vcodec_open", ferry_vcodec_open},
    {"ferry_vcodec_config", ferry_vcodec_config},
    {"ferry_vcodec_send", ferry_vcodec_send},
    {"ferry_vcodec_receive", ferry_vcodec_receive},
    {"ferry_vcodec_close", ferry_vcodec_close},
    {NULL, NULL},
};

static const struct ferry_symbol *const tables[] = {
    ferry_core_symbols, ferry_stdio_symbols, ferry_posix_symbols, ferry_pthread_symbols, ferry_blocks_symbols,
    ferry_dispatch_symbols, ferry_dispatch_io_symbols, ferry_objc_symbols, ferry_commoncrypto_symbols, ferry_sysversion_symbols,
    ferry_sysctl_symbols, ferry_attrlist_symbols, ferry_dyld_symbols, ferry_wchar_symbols,
    ferry_tlv_symbols, ferry_socket_symbols, ferry_kqueue_symbols, ferry_libc_more_symbols, ferry_oslog_symbols,
    ferry_swift_symbols, ferry_copyfile_symbols, ferry_libc_vlc_symbols, ferry_compression_symbols,
    ferry_libc_apps_symbols, ferry_libc_audacity_symbols, ferry_libc_blender_symbols,
    ferry_mach_symbols, ferry_notify_symbols, ferry_libc_electron_symbols, ferry_libc_firefox_symbols,
    ferry_xpc_symbols,
};

static void *find_own(const char *name)
{
    for (size_t t = 0; t < sizeof tables / sizeof tables[0]; t++)
        for (const struct ferry_symbol *s = tables[t]; s->name; s++)
            if (!strcmp(s->name, name))
                return s->addr;
    return NULL;
}

static void *find_passthrough(const char *name)
{
    for (const char *const *p = ferry_passthrough; *p; p++)
        if (!strcmp(*p, name))
            return dlsym(RTLD_DEFAULT, name);
    return NULL;
}

void *ferry_lookup(const char *name)
{
    /* C++ names, once a program has brought in libc++ (cxx.c): ahead of
     * libobjc's own personality routine for C++ */
    void *addr = ferry_cxx_active ? ferry_cxx_lookup(name) : NULL;
    if (addr)
        return addr;
    addr = find_own(name);
    if (addr)
        return addr;
    /* Variant suffixes such as "$UNIX2003" or "$INODE64": Ferry lists the
     * variants whose data layout matters by their full name, so for the rest
     * the plain call is the right one. */
    char base[256];
    snprintf(base, sizeof base, "%s", name);
    char *dollar = strchr(base, '$');
    if (dollar) {
        *dollar = 0;
        if ((addr = find_own(base)))
            return addr;
    }
    if ((addr = ferry_unwind_lookup(base)))
        return addr;
    if ((addr = find_passthrough(base)))
        return addr;
    if ((addr = ferry_host_lookup(base)))
        return addr;
    return ferry_twin_lookup(base);
}

/* For dlsym: what a Mac's libSystem and libobjc would answer, and the Linux
 * twins a program linked (host.c). Not the drawing libraries Ferry's own
 * frameworks reach through libFerryHost, which no Mac has. */
void *ferry_lookup_libsystem(const char *name)
{
    void *addr = find_own(name);
    if (addr)
        return addr;
    char base[256];
    snprintf(base, sizeof base, "%s", name);
    char *dollar = strchr(base, '$');
    if (dollar) {
        *dollar = 0;
        if ((addr = find_own(base)))
            return addr;
    }
    /* the unwinder's calls, which a Mac's libSystem has too (cxx.c) */
    if ((addr = ferry_unwind_lookup(base)))
        return addr;
    if ((addr = find_passthrough(base)))
        return addr;
    return ferry_twin_lookup(base);
}

/* For dladdr: the name under which Ferry's tables serve an address. */
const char *ferry_symbol_name(const void *addr)
{
    if (!addr)
        return NULL;
    for (size_t t = 0; t < sizeof tables / sizeof tables[0]; t++)
        for (const struct ferry_symbol *s = tables[t]; s->name; s++)
            if (s->addr == addr)
                return s->name;
    /* the calls passed through to this system's C library, some of which
     * (strlen, memcpy...) the C library picks a version of at run time */
    for (const char *const *p = ferry_passthrough; *p; p++)
        if (dlsym(RTLD_DEFAULT, *p) == addr)
            return *p;
    return NULL;
}

const char *ferry_program_path(void) { return program_path; }

void ferry_program_args(int *argc, char ***argv)
{
    *argc = program_argc;
    *argv = program_argv;
}

/* ---- stubs for what Ferry doesn't have ---------------------------------------- */

#define STUB_SIZE 22
#define STUB_PAGES 16

/* Stubs are written into an area that is sealed (made executable, no longer
 * writable) once the program is loaded. A library loaded later with dlopen
 * gets a fresh area for its own, sealed in turn: code may be running in the
 * old one. */
static uint8_t *stub_area;
static size_t stub_used;
static int stub_sealed;

static void unsupported(const char *raw_name)
{
    fflush(stdout);
    const char *name = raw_name[0] == '_' ? raw_name + 1 : raw_name;
    if (!strcmp(name, "dyld_stub_binder"))
        fprintf(stderr, "ferry: the program tried to bind a symbol lazily, which Ferry does ahead of time\n");
    else
        fprintf(stderr, "ferry: this program uses %s, which Ferry doesn't support yet\n", name);
    _exit(127);
}

void *ferry_missing_stub(const char *raw_name)
{
    if (!stub_area || stub_sealed) {
        stub_area = mmap(NULL, STUB_PAGES * 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (stub_area == MAP_FAILED) {
            perror("ferry: mmap");
            exit(126);
        }
        stub_used = 0;
        stub_sealed = 0;
    }
    if (stub_used + STUB_SIZE > STUB_PAGES * 4096) {
        fputs("ferry: the program imports too many unsupported calls\n", stderr);
        exit(126);
    }
    char *saved = strdup(raw_name);
    uint8_t *p = stub_area + stub_used;
    stub_used += STUB_SIZE;
    uint64_t arg = (uint64_t)saved, fn = (uint64_t)unsupported;
    p[0] = 0x48; p[1] = 0xbf; memcpy(p + 2, &arg, 8);   /* mov rdi, name */
    p[10] = 0x48; p[11] = 0xb8; memcpy(p + 12, &fn, 8); /* mov rax, unsupported */
    p[20] = 0xff; p[21] = 0xe0;                         /* jmp rax */
    return p;
}

void ferry_seal_stubs(void)
{
    if (!stub_area || stub_sealed)
        return;
    if (mprotect(stub_area, STUB_PAGES * 4096, PROT_READ | PROT_EXEC) < 0) {
        perror("ferry: mprotect");
        exit(126);
    }
    stub_sealed = 1;
}
