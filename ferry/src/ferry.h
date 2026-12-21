/* SPDX-License-Identifier: GPL-3.0-or-later */
#ifndef FERRY_H
#define FERRY_H

#include <stddef.h>
#include <stdint.h>
#include <sys/sysmacros.h>
#include <sys/types.h>

/* A device number in the Mac's form: the major number in the top byte, the
 * minor below, as stat's st_dev, getfsstat's volume ids and lsof give it.
 * The top bit is left clear, as no Mac device number is negative and a
 * program may hold one in a signed int and another in an unsigned one
 * (Sloth matches lsof's to getfsstat's): this system's disks have majors
 * as high as 259, which keep their low seven bits (freemac 1.379). */
static inline int32_t ferry_mac_dev(dev_t d)
{
    return (int32_t)(((major(d) & 0x7f) << 24) | (minor(d) & 0xffffff));
}

/* One function or variable a Mac program can import. Names are written the
 * way C code spells them, without the leading underscore Mach-O adds. */
struct ferry_symbol {
    const char *name;
    void *addr;
};

extern int ferry_verbose;

/* loader.c */
int ferry_run(const char *path, int argc, char **argv, char **envp);
int ferry_ditto(int argc, char **argv);   /* ferry --ditto ARGS (ditto.c) */
int ferry_uname_command(int argc, char **argv);   /* ferry --uname ARGS (sysversion.c) */
int ferry_sw_vers_command(int argc, char **argv); /* ferry --sw_vers ARGS (sysversion.c) */
int ferry_open(int argc, char **argv);    /* ferry --open ARGS (open.c) */
int ferry_find_app(const char *name, const char *id, char *out, size_t size);  /* an app by name or bundle id (open.c) */
int ferry_osascript(int argc, char **argv);   /* ferry --osascript ARGS (osascript.c) */
int ferry_dscacheutil(int argc, char **argv); /* ferry --dscacheutil ARGS (dscacheutil.c) */
int ferry_profiles(int argc, char **argv);        /* ferry --profiles ARGS (macadmin.c) */
int ferry_system_profiler(int argc, char **argv); /* ferry --system_profiler ARGS (macadmin.c) */
int ferry_launchctl(int argc, char **argv);   /* ferry --launchctl ARGS (launchctl.c) */
int ferry_lsof(int argc, char **argv);        /* ferry --lsof ARGS (lsof.c) */

/* lookup.c */
int ferry_library_supported(const char *install_name);
void *ferry_lookup(const char *name);
void *ferry_lookup_libsystem(const char *name); /* Ferry's own and the passthrough calls, for dlsym */
const char *ferry_symbol_name(const void *addr); /* the name a table gives an address, for dladdr */
const char *ferry_objc_method_near(const void *addr, const void **start); /* objc/runtime.c */
void *ferry_missing_stub(const char *raw_name);
const char *ferry_host_locale(const char *name); /* a locale glibc has, for a Mac name (wchar.c) */
/* the Mac's _CTYPE_ bits for a character past ASCII, in the thread's locale or the one given (wchar.c) */
uint32_t ferry_wide_ctype(int32_t c, int use_loc, void *loc);
const char *ferry_program_path(void);           /* the Mac program's real path */
ssize_t ferry_self_exe(char *buf, size_t size); /* Ferry's own program, as readlink gives it */
void ferry_program_args(int *argc, char ***argv);

/* loader.c: the Mach-O images loaded, for dlopen, dlsym, dladdr and the
 * _dyld_ calls (dyld.c). Images are never unloaded. */
struct image;
int ferry_image_count(void);
struct image *ferry_image_at(int index);
struct image *ferry_main_image(void);
struct image *ferry_image_containing(const void *addr);
void ferry_crash_report_init(void); /* FERRY_CRASH_REPORT (posix.c) */
void ferry_crash_report_here(void); /* the same, from the caller */
void ferry_profile_init(void); /* FERRY_PROFILE: where a program spends its time (profile.c) */
void ferry_profile_thread(void); /* starts this thread's profiling timer, if on */
void ferry_library_init(void);       /* ~/Library leads to Ferry's folders (library.c) */
const char *ferry_image_path(struct image *im);
void *ferry_image_header(struct image *im);
intptr_t ferry_image_slide(struct image *im);
int ferry_image_is_bundle(struct image *im);
void *ferry_image_symbol(struct image *im, const char *macho_name); /* what it exports */
int ferry_image_dependencies(struct image *im, struct image **out, int max, int *builtin);
const char *ferry_image_nearest(struct image *im, const void *addr, void **symbol_addr);
void ferry_image_each_symbol(struct image *im, void (*fn)(const char *name, void *addr, void *ctx), void *ctx);
int ferry_image_replace_pointers(struct image *im, uintptr_t (*pairs)[2], int n); /* sorts pairs by [0] */
void ferry_image_each_data_range(struct image *im, void (*fn)(uintptr_t start, uintptr_t end, void *ctx), void *ctx);
void *ferry_image_first_class(struct image *im); /* its first Objective-C class Ferry kept */
/* Loads a library or bundle while the program runs (path already expanded
 * by ferry_image_resolve); NULL with the reason in err if it can't be. */
struct image *ferry_image_load(const char *path, char *err, size_t errsize);
int ferry_image_resolve(struct image *caller, const char *name, char *out, size_t size);
int ferry_find_system_framework(const char *install_name, char *out, size_t size);

/* Where a loaded image's unwind tables are, for the exception unwinder. */
struct ferry_unwind_sections {
    const char *path;
    uint64_t base;                  /* the image's Mach-O header */
    const uint8_t *unwind_info, *eh_frame;
    size_t unwind_size, eh_size;
    uint64_t text_end;              /* where the image's code segment ends, from base */
};
int ferry_find_unwind(uint64_t pc, struct ferry_unwind_sections *out);
extern const struct ferry_ehtype { const void *vtable; const char *name; void *cls; } ferry_ehtype_missing;
void ferry_seal_stubs(void);
void ferry_program_started(const char *path, int argc, char **argv);
/* the routing sysctl's interface list (socket.c), as a Mac lays it out */
int ferry_route_iflist(int family, int index, unsigned char **out, size_t *size);

/* Symbol tables provided by each shim file, each ending with {NULL, NULL}. */
extern const struct ferry_symbol ferry_core_symbols[];
extern const struct ferry_symbol ferry_stdio_symbols[];
extern const struct ferry_symbol ferry_posix_symbols[];
extern const struct ferry_symbol ferry_pthread_symbols[];  /* libSystem's pthreads and locks */
void ferry_commpage_init(void);      /* maps the Mac commpage (sysctl.c) */
void ferry_thread_tsd_init(void);    /* points gs at the thread's Mac slots */
void ferry_thread_forget_self(void); /* a dispatch thread is ending */
int ferry_pthread_live_threads(void);   /* threads the program started, still running */
int ferry_pthread_is_main(void);
unsigned long ferry_pthread_to_host(unsigned long t);   /* a Mac program's pthread_t to this system's */
extern const char *const ferry_passthrough[];
extern const struct ferry_symbol ferry_blocks_symbols[];   /* libSystem's blocks */
extern const struct ferry_symbol ferry_dispatch_symbols[]; /* libSystem's libdispatch */
extern const struct ferry_symbol ferry_dispatch_io_symbols[]; /* its data objects and I/O channels */
void ferry_dispatch_io_init(void);
int ferry_open_flags_from_mac(int mac);
extern const struct ferry_symbol ferry_objc_symbols[];     /* libobjc.A.dylib */

/* host.c: this system's drawing libraries, for Ferry's own frameworks */
#define FERRY_HOST_LIBRARY "/usr/lib/ferry/libFerryHost.dylib"
extern const char *const ferry_host_names[];
void *ferry_host_lookup(const char *name);
int ferry_twin_library(const char *install_name);   /* zlib and the like: this system's copy */
void *ferry_twin_lookup(const char *name);
void *ferry_twin_symbol(const char *install_name, const char *name); /* lazily, for Foundation */
void *ferry_host_file(void *mac_file);              /* stdio.c: this system's FILE behind a Mac FILE */
void *ferry_network_symbol(const char *name);       /* libcurl, for Foundation's URL loading */
void *ferry_crypto_symbol(const char *name);        /* OpenSSL, for CommonCrypto and Security */
void *ferry_bus_symbol(const char *name);           /* GIO's D-Bus, for distributed notifications */
void *ferry_webkit_symbol(const char *name);        /* WebKitGTK, for Ferry's WebKit (webkit/) */
void *ferry_jsc_symbol(const char *name);           /* JavaScriptCore, for Ferry's (javascriptcore/) */
void *ferry_sound_symbol(const char *name);         /* libpulse, for Ferry's Core Audio (coreaudio/) */
void *ferry_synth_symbol(const char *name);         /* FluidSynth, for Core Audio's synth units */
void *ferry_pcsc_lookup(const char *name);          /* PCSC.framework over pcsc-lite (pcsc.c) */
void *ferry_vmnet_lookup(const char *name);         /* vmnet.framework over freemac-vmnet (vmnet.c) */
void ferry_heap_set_interposed_zone(void *zone);    /* heap.c: an interposing allocator's zone */
void *ferry_pcap_shim(const char *name, void *libpcap, int *shimmed); /* libpcap's calls that need a Mac's layouts (pcap.c) */
struct sockaddr;
void ferry_sockaddr_to_mac(const struct sockaddr *lnx, unsigned int lnxlen, void *mac, unsigned int *maclen); /* socket.c */
void *ferry_gl_symbol(const char *name);            /* EGL and OpenGL, for Ferry's OpenGL (opengl/) */
void *ferry_vk_symbol(const char *name);            /* Vulkan, for Metal on the graphics card (metal/) */
void *ferry_capture_symbol(const char *name);       /* Xlib and its extensions, for screen capture (1.238) */
void *ferry_camera_symbol(const char *name);        /* cameras, for AVFoundation's capture (camera.c, 1.257) */
#include "ferry_movie.h"                            /* movies, for AVFoundation's player (player.c, 1.410) */
/* sound codecs through this system's FFmpeg, for Core Audio (codec.c, 1.264) */
struct ferry_acodec;
int ferry_acodec_available(int encode, uint32_t id);
struct ferry_acodec *ferry_acodec_open(int encode, uint32_t id, int rate, int channels, int bit_rate,
                                       const uint8_t *cookie, int cookie_len);
int ferry_acodec_info(struct ferry_acodec *h, int *frame_size, int *padding, uint8_t *config, int *config_len);
int ferry_acodec_send(struct ferry_acodec *h, const void *data, int count);
int ferry_acodec_receive(struct ferry_acodec *h, void *out, int cap, int *channels);
void ferry_acodec_close(struct ferry_acodec *h);
/* H.264 video encoding through it too, for movie files (codec.c, 1.291) */
struct ferry_vcodec;
struct ferry_vcodec *ferry_vcodec_open(int width, int height, int timescale, int fps, int bit_rate);
int ferry_vcodec_config(struct ferry_vcodec *h, uint8_t *out, int cap);
int ferry_vcodec_send(struct ferry_vcodec *h, const uint8_t *y, int ystride, const uint8_t *uv, int uvstride,
                      int64_t pts);
int ferry_vcodec_receive(struct ferry_vcodec *h, const uint8_t **data, int *size, int64_t *pts, int64_t *dts, int *key);
void ferry_vcodec_close(struct ferry_vcodec *h);

/* servercerts.c: the certificates an https server presents, for Security */
int ferry_server_certificates(const char *host, int port, int timeout_ms,
                              void (*each)(void *ctx, const unsigned char *der, size_t len), void *ctx);

/* commoncrypto.c: libSystem's CommonCrypto */
extern const struct ferry_symbol ferry_commoncrypto_symbols[];

/* sysversion.c: the macOS version Ferry presents, the same in uname, the
 * Mac's version file, NSProcessInfo and Gestalt. Darwin 23 is macOS 14. */
#define FERRY_MACOS_VERSION "14.7"
#define FERRY_MACOS_BUILD "23H124"
#define FERRY_DARWIN_RELEASE "23.6.0"
/* The Intel Mac model Ferry presents (hw.model): a 2018 Mac mini, which
 * macOS 14 supports. */
#define FERRY_MAC_MODEL "Macmini8,1"
struct stat;
const char *ferry_macos_version(const char **build);
const char *ferry_kernel_version(void);   /* uname's version and kern.version */
uint32_t ferry_macos_version_packed(void); /* 14.7.0 as 0x000e0700, as dyld writes versions */
extern const struct ferry_symbol ferry_sysversion_symbols[]; /* the availability checks */

/* sysctl.c: sysctl, the proc_ calls and the Mach host and task figures */
extern const struct ferry_symbol ferry_sysctl_symbols[];
/* attrlist.c: getattrlist */
extern const struct ferry_symbol ferry_attrlist_symbols[];
/* dyld.c: dlopen and the rest of <dlfcn.h>, and the _dyld_ image calls */
extern const struct ferry_symbol ferry_dyld_symbols[];
extern const struct ferry_symbol ferry_wchar_symbols[]; /* wchar.c: wide characters, xlocale, __cxa_atexit */
/* tlv.c: thread-local variables (_tlv_bootstrap, _tlv_atexit) */
extern const struct ferry_symbol ferry_tlv_symbols[];
struct ferry_tlv_section { uint8_t *addr; uint64_t size; uint32_t type, align; };
int ferry_tlv_image_loaded(const char *path, const struct ferry_tlv_section *s, int n); /* -1: too many */
void ferry_tlv_exit(void);   /* the calling thread's thread-local destructors, as exit runs them */
void *ferry_tlv_address(void *descriptor); /* the calling thread's copy of a variable, for dlsym */
extern const char *const ferry_mac_tools[][2];             /* the Mac tools Ferry stands in for, and their Mac paths (libc_apps.c) */
int ferry_is_virtual(const char *path);                    /* /System/Library/CoreServices/SystemVersion.plist */
int ferry_virtual_open(const char *path, int linux_flags); /* -1 and errno if it can't be */
int ferry_virtual_stat(const char *path, struct stat *s);  /* 1 if it was one of Ferry's files */
/* fonts.c: a path into a Mac Fonts folder, taken to Ferry's folder of links
 * to this system's fonts (in buf), or the path itself */
const char *ferry_font_path(const char *path, char *buf, size_t size);
const char *ferry_mac_tool_path(const char *path);
/* fonts.c: a path under /Applications, taken to ~/Applications when what it
 * names is there and not in /Applications (in buf), or the path itself */
const char *ferry_apps_path(const char *path, char *buf, size_t size);

/* socket.c: a socket's pending error, which Linux forgets once it is read
 * and a Mac keeps until the program reads it with getsockopt (SO_ERROR) */
int ferry_socket_error(int fd, int take);

/* errno.c */
int ferry_errno_to_mac(int linux_errno);
int ferry_errno_to_linux(int mac_errno);
void ferry_sync_errno(void);
/* a Go program's system call, bound so that errno is current after it (goerrno.c) */
void *ferry_go_errno_stub(const char *name, void *fn);
void ferry_thread_tsd_signal(void);
void ferry_set_mac_errno(int mac_errno); /* a Mac number with no Linux twin (ENOATTR) */

/* posix.c */
int ferry_signal_to_linux(int mac_signal);
int ferry_signal_to_mac(int linux_signal);
int ferry_open_flags_to_linux(int mac_flags); /* open(2)'s O_ flags (freemac 1.233) */

/* libc_apps.c: posix_spawn, glob, fnmatch, termios and mach_wait_until (freemac 1.233) */
extern const struct ferry_symbol ferry_libc_apps_symbols[];
extern const struct ferry_symbol ferry_libc_audacity_symbols[]; /* libc_audacity.c (freemac 1.263) */
extern const struct ferry_symbol ferry_libc_blender_symbols[];
extern const struct ferry_symbol ferry_libc_firefox_symbols[];
/* src/heap.c: the process's one heap, served from the program's zone while it is first */
void ferry_heap_set_program_zone(void *zone);
void ferry_heap_note_image(const void *base, size_t size);
void ferry_heap_bind_cxx(void);
/* src/mach.c: the process whose task port a name is, or 0 */
int ferry_mach_task_pid(uint32_t name);
void *ferry_heap_system_malloc(size_t n);
void *ferry_heap_system_calloc(size_t n, size_t size);
void *ferry_heap_system_realloc(void *p, size_t n);
void *ferry_heap_system_valloc(size_t n);
void *ferry_heap_system_memalign(size_t align, size_t n);
void ferry_heap_system_free(void *p);
size_t ferry_heap_system_usable(void *p);
extern const struct ferry_symbol ferry_mach_symbols[];
int ferry_mach_port_fd(uint32_t name, int dead);
unsigned ferry_mach_port_pending(uint32_t name, uint32_t *member);
int ferry_mach_receive(uint32_t name, void *buf, unsigned size, int option);
int ferry_mach_send_empty(uint32_t port, int32_t id);
uint32_t ferry_mach_new_receive(void);
int ferry_mach_is_receive(uint32_t name);
extern const struct ferry_symbol ferry_notify_symbols[];
extern const struct ferry_symbol ferry_libc_electron_symbols[];

/* xpc.c: XPC objects (dictionaries, arrays, strings, numbers and the rest) */
extern const struct ferry_symbol ferry_xpc_symbols[];

/* socket.c: BSD sockets, name lookups and interfaces with the Mac's layouts */
extern const struct ferry_symbol ferry_socket_symbols[];
int ferry_af_to_linux(int mac_af); /* -1 for a family Ferry doesn't know */
int ferry_af_to_mac(int linux_af);
int ferry_fd_nosigpipe(int fd);    /* SO_NOSIGPIPE is set on it */
void ferry_socket_closed(int fd);

/* kqueue.c: kqueue and kevent on epoll, select and poll with the Mac's
 * structures, and the close that forgets a descriptor's events */
extern const struct ferry_symbol ferry_kqueue_symbols[];
extern const struct ferry_symbol ferry_libc_more_symbols[]; /* libc_more.c: malloc zones, basename, xattrs,
                                                             * fts, statfs, asl */
/* libc_more.c: the variable list a program reads (_NSGetEnviron), which
 * agrees with its getenv, and the list a program it starts gets */
char ***ferry_program_environ(void);
char **ferry_child_env(char *const envp[]);
void ferry_take_mac_env(void);
extern const struct ferry_symbol ferry_oslog_symbols[]; /* objc/oslog.c: os_log */
extern const struct ferry_symbol ferry_copyfile_symbols[]; /* copyfile.c: copyfile and fcopyfile */
/* swiftsupport.c: Swift's libraries, and the libSystem calls its runtime makes */
extern const struct ferry_symbol ferry_swift_symbols[];
void *ferry_swift_override(const char *name);
extern const struct ferry_symbol ferry_libc_vlc_symbols[]; /* libc_vlc.c: Mach semaphores (VLC) */
extern const struct ferry_symbol ferry_compression_symbols[]; /* compression.c: libcompression */
size_t ferry_compression_decode(uint8_t *dst, size_t cap, const uint8_t *src, size_t n, int algorithm);
size_t ferry_lzvn_decode(uint8_t *dst, size_t cap, const uint8_t *src, size_t n);
int ferry_find_swift_library(const char *install_name, char *out, size_t size);
struct stat;
/* posix.c: this system's stat as a Mac's 144-byte, 64-bit-inode struct stat */
void ferry_to_mac_stat(const struct stat *s, void *out);
struct sigaction;
/* sigaction for posix.c: while a kqueue watches a signal, the program's
 * handler is kept here and called from the watcher's. */
int ferry_sigaction(int linux_signal, const struct sigaction *act, struct sigaction *old);
/* a child the program started itself (posix.c: reaped when it ignores SIGCHLD) */
void ferry_note_child(int pid);
int ferry_forked_from_threads(void);
/* Mac struct kevent64_s calls, for libdispatch's sources */
struct kevent64_s {
    uint64_t ident;
    int16_t filter;
    uint16_t flags;
    uint32_t fflags;
    int64_t data;
    uint64_t udata;
    uint64_t ext[2];
};
#define FERRY_EVFILT_READ (-1)
#define FERRY_EVFILT_WRITE (-2)
#define FERRY_EVFILT_VNODE (-4)
#define FERRY_EVFILT_PROC (-5)
#define FERRY_EVFILT_SIGNAL (-6)
#define FERRY_EVFILT_TIMER (-7)
#define FERRY_EVFILT_MACHPORT (-8)
/* memory entries (mach.c): forget mappings vm_deallocate removes; an entry's size */
void ferry_mach_unmapped(uintptr_t addr, size_t len);
uint64_t ferry_mach_entry_size(uint32_t name);
#define FERRY_EVFILT_USER (-10)
#define FERRY_EV_ADD 0x0001
#define FERRY_EV_DELETE 0x0002
#define FERRY_EV_ENABLE 0x0004
#define FERRY_EV_DISABLE 0x0008
#define FERRY_EV_ONESHOT 0x0010
#define FERRY_EV_CLEAR 0x0020
#define FERRY_EV_RECEIPT 0x0040
#define FERRY_EV_DISPATCH 0x0080
#define FERRY_EV_ERROR 0x4000
#define FERRY_EV_EOF 0x8000
#define FERRY_NOTE_TRIGGER 0x01000000
#define FERRY_NOTE_EXIT 0x80000000u
#define FERRY_NOTE_EXITSTATUS 0x04000000u
struct timespec;
int ferry_kqueue(void);
int ferry_kevent64(int kq, const struct kevent64_s *changes, int nchanges, struct kevent64_s *events, int nevents,
                   unsigned int flags, const struct timespec *timeout);

#endif
