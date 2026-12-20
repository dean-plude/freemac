/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Ferry's own Mac frameworks for drawing and windows (Core Graphics, Core
 * Text and AppKit, in frameworks/) are Mac code that does its work with
 * this system's Cairo, Pango, HarfBuzz and GTK. They import those calls from
 * a library name that only exists inside Ferry, /usr/lib/ferry/libFerryHost.dylib; this file serves
 * it. The calls allowed are exactly the ones declared in graphics/host.h
 * and appkit/gtk.h (the list is generated from them at build time), and the
 * Linux libraries are opened only when a program first needs one, so
 * programs that don't draw never load them and Ferry itself doesn't link
 * against them.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "ferry.h"

const char *const ferry_host_names[] = {
#include "host_names.h"
    NULL,
};

/* Six groups: the drawing libraries Core Graphics and Core Text use, GTK,
 * which AppKit uses for windows, GdkPixbuf, Poppler and OpenJPEG, which
 * read image, PDF and JPEG 2000 files, and GIO, whose D-Bus calls, menu
 * models and actions put menu bar items and an app's own menus in the
 * desktop's menu bar, whose content types name the icon for a kind of
 * file and whose settings say whether the desktop is light or dark. Each is opened the first time one of its calls is looked up. */
struct group {
    const char *what;
    const char *const *libraries;
    size_t count;
    void *handles[8];
    int opened;
    int optional; /* quiet if missing: only a call into it stops the program */
};
static const char *const drawing_libraries[] = {
    "libcairo.so.2",     "libpangocairo-1.0.so.0", "libpango-1.0.so.0",
    "libgobject-2.0.so.0", "libglib-2.0.so.0",     "libharfbuzz.so.0",
    /* fonts a program brings, made known to fontconfig (freemac 1.NEXT) */
    "libpangoft2-1.0.so.0", "libfontconfig.so.1",
};
static const char *const window_libraries[] = {"libgtk-3.so.0", "libgdk-3.so.0"};
static const char *const image_libraries[] = {"libgdk_pixbuf-2.0.so.0"};
static const char *const pdf_libraries[] = {"libpoppler-glib.so.8"};
static const char *const gio_libraries[] = {"libgio-2.0.so.0"};
static const char *const jpeg2000_libraries[] = {"libopenjp2.so.7"};
static const char *const heif_libraries[] = {"libheif.so.1"};
static struct group drawing = {"drawing", drawing_libraries, 8, {0}, 0, 0};
static struct group windows = {"windows", window_libraries, 2, {0}, 0, 0};
static struct group images = {"reading image files", image_libraries, 1, {0}, 0, 1};
static struct group pdf = {"reading PDF files", pdf_libraries, 1, {0}, 0, 1};
static struct group gio = {"menu bar items and file icons", gio_libraries, 1, {0}, 0, 1};
static struct group jpeg2000 = {"reading JPEG 2000 pictures", jpeg2000_libraries, 1, {0}, 0, 1};
static struct group heif = {"reading HEIF pictures", heif_libraries, 1, {0}, 0, 1};

static void open_group(struct group *g)
{
    g->opened = 1;
    for (size_t i = 0; i < g->count; i++) {
        g->handles[i] = dlopen(g->libraries[i], RTLD_NOW | RTLD_GLOBAL);
        if (!g->handles[i] && !g->optional)
            fprintf(stderr, "ferry: %s needs %s, which isn't installed (%s)\n", g->what, g->libraries[i],
                    dlerror());
    }
}

void *ferry_host_lookup(const char *name)
{
    const char *const *p;
    for (p = ferry_host_names; *p; p++)
        if (!strcmp(*p, name))
            break;
    if (!*p)
        return NULL;
    struct group *g = !strncmp(name, "gdk_pixbuf_", 11)                  ? &images
                      : !strncmp(name, "poppler_", 8)                   ? &pdf
                      : !strncmp(name, "opj_", 4)                       ? &jpeg2000
                      : !strncmp(name, "heif_", 5)                      ? &heif
                      : !strncmp(name, "g_bus_", 6) || !strncmp(name, "g_dbus_", 7) ||
                              !strncmp(name, "g_content_type_", 15) || !strncmp(name, "g_themed_icon_", 14) ||
                              !strncmp(name, "g_menu_", 7) || !strncmp(name, "g_simple_action", 15) ||
                              !strncmp(name, "g_action_map_", 13) || !strncmp(name, "g_settings_", 11)
                          ? &gio
                      : !strncmp(name, "gtk_", 4) || !strncmp(name, "gdk_", 4) ? &windows
                                                                         : &drawing;
    if (!g->opened)
        open_group(g);
    for (size_t i = 0; i < g->count; i++) {
        void *addr = g->handles[i] ? dlsym(g->handles[i], name) : NULL;
        if (addr)
            return addr;
    }
    return NULL;
}

/* ---- libraries with Linux twins ------------------------------------------------
 * A few of the libraries in a Mac's /usr/lib are the same open-source
 * libraries Linux has, with the same calls and the same data layouts on
 * 64-bit Intel: zlib, bzip2, xz (liblzma), libxml2, SQLite and ICU. A program
 * that links one gets this system's copy. Calls that take a C library FILE
 * (whose layout differs between the two systems) are left out, so they stop
 * the program with their name instead. Each twin is opened only when a
 * program links it. */
static const struct twin {
    const char *mac, *linux_name;
} twins[] = {
    {"/usr/lib/libz.1.dylib", "libz.so.1"},
    {"/usr/lib/libz.dylib", "libz.so.1"},
    {"/usr/lib/libbz2.1.0.dylib", "libbz2.so.1.0"},
    {"/usr/lib/libbz2.dylib", "libbz2.so.1.0"},
    {"/usr/lib/liblzma.5.dylib", "liblzma.so.5"},
    {"/usr/lib/libxml2.2.dylib", "libxml2.so.2"},
    {"/usr/lib/libxml2.dylib", "libxml2.so.2"},
    {"/usr/lib/libsqlite3.dylib", "libsqlite3.so.0"},
    {"/usr/lib/libsqlite3.0.dylib", "libsqlite3.so.0"},
    /* libcurl (OBS, freemac 1.232): the same calls and layouts on 64-bit Intel */
    {"/usr/lib/libcurl.4.dylib", "libcurl.so.4"},
    {"/usr/lib/libcurl.dylib", "libcurl.so.4"},
    /* Expat (fontconfig, freemac 1.262): XML_Char is char on both */
    {"/usr/lib/libexpat.1.dylib", "libexpat.so.1"},
    {"/usr/lib/libexpat.dylib", "libexpat.so.1"},
    /* libffi (p11-kit, freemac 1.262): the same types and the same x86-64
     * calling conventions, numbered alike in libffi's own headers */
    {"/usr/lib/libffi.dylib", "libffi.so.8"},
    /* CUPS, the printing system both use (darktable's print view, freemac
     * Ferry test apps): Apple's libcups and Linux's are the same project */
    {"/usr/lib/libcups.2.dylib", "libcups.so.2"},
    {"/usr/lib/libcups.dylib", "libcups.so.2"},
    /* libxslt and its EXSLT extensions (Inkscape's XSLT import and export
     * extensions, freemac 1.443): the same project on both, working on
     * libxml2's documents, whose layouts are the same */
    {"/usr/lib/libxslt.1.dylib", "libxslt.so.1"},
    {"/usr/lib/libxslt.dylib", "libxslt.so.1"},
    {"/usr/lib/libexslt.0.dylib", "libexslt.so.0"},
    {"/usr/lib/libexslt.dylib", "libexslt.so.0"},
    /* ICU's C calls (regular expressions, collation, breaking), which
     * Linux builds name with the version, as uregex_open_74 */
    {"/usr/lib/libicucore.A.dylib", "icu"},
    /* the same, by the name .NET's globalization library opens it */
    {"/usr/lib/libicucore.dylib", "icu"},
    /* ncurses (Vim's terminal calls, MacVim): the termcap calls and their
     * data (BC, PC, UP, ospeed) have the same types on both; this system's
     * libncurses, or the terminal-info library it is built on */
    {"/usr/lib/libncurses.5.4.dylib", "ncurses"},
    {"/usr/lib/libncurses.dylib", "ncurses"},
    {"/usr/lib/libcurses.dylib", "ncurses"},
    /* PC/SC smart cards (KeePassXC): pcsc-lite, through src/pcsc.c, whose
     * calls widen the Mac's 32-bit numbers; opened when a context is made */
    {"/System/Library/Frameworks/PCSC.framework/Versions/A/PCSC", "pcsc"},
    /* OpenCL (Wings 3D's lighting, freemac 1.346): the Khronos standard,
     * the same calls and types on both; this system's ICD loader
     * (ocl-icd), which hands the calls to the OpenCL drivers installed,
     * PoCL's on the processor at least, as a Mac always has one */
    {"/System/Library/Frameworks/OpenCL.framework/Versions/A/OpenCL", "libOpenCL.so.1"},
    {"/System/Library/Frameworks/OpenCL.framework/OpenCL", "libOpenCL.so.1"},
    /* vmnet (UTM's QEMU): freemac's networks for virtual machines, through
     * src/vmnet.c, which asks the freemac-vmnet service for each */
    {"/System/Library/Frameworks/vmnet.framework/Versions/A/vmnet", "vmnet"},
    /* BLAS and LAPACK, the linear algebra a Mac's Accelerate has: the
     * reference Fortran calls (dgemm_, dgesvd_...), passed every value by
     * address, alike on both; this system's libblas and liblapack (Hugin's
     * optimizer, freemac 1.386) */
    {"/System/Library/Frameworks/Accelerate.framework/Versions/A/Frameworks/vecLib.framework/Versions/A/libBLAS.dylib",
     "libblas.so.3"},
    {"/System/Library/Frameworks/Accelerate.framework/Versions/A/Frameworks/vecLib.framework/Versions/A/libLAPACK.dylib",
     "liblapack.so.3"},
    /* OpenAL (Blender's sound, freemac 1.439): the same standard, the same
     * calls and types on both; this system's OpenAL Soft, which plays
     * through PipeWire, PulseAudio or ALSA, whichever is running */
    {"/System/Library/Frameworks/OpenAL.framework/Versions/A/OpenAL", "libopenal.so.1"},
    {"/System/Library/Frameworks/OpenAL.framework/OpenAL", "libopenal.so.1"},
    /* libpcap (Wireshark's captures, freemac 1.440): the same library on
     * both; pcap.c gives the list of interfaces a Mac's socket addresses */
    {"/usr/lib/libpcap.A.dylib", "libpcap.so.0.8"},
    {"/usr/lib/libpcap.dylib", "libpcap.so.0.8"},
    {NULL, NULL},
};
static char icu_suffix[8];

/* This system's ICU, whichever version it has. */
static void *open_icu(void)
{
    for (int v = 99; v >= 50; v--) {
        char name[32];
        snprintf(name, sizeof name, "libicui18n.so.%d", v);
        void *h = dlopen(name, RTLD_NOW | RTLD_LOCAL);
        if (h) {
            snprintf(icu_suffix, sizeof icu_suffix, "_%d", v);
            return h;
        }
    }
    return NULL;
}
static void *twin_handles[48];
static int twin_linked[48];

static const char *const takes_a_file[] = {
    "BZ2_bzReadOpen", "BZ2_bzWriteOpen", "xmlDocDump", "xmlDocFormatDump", "xmlElemDump", "xmlBufferDump",
    "htmlDocDump", "xmlParserInputBufferCreateFile", "xmlOutputBufferCreateFile", "xmlCatalogDump",
    "xmlACatalogDump", "xmlLsOneNode", "xmlShell", "xmlPrintURI", "xmlMemDisplay", "xmlMemShow",
    "xmlDebugDumpString", "ppdOpen", "xmlDebugDumpAttr", "xmlDebugDumpAttrList", "xmlDebugDumpOneNode", "xmlDebugDumpNode",
    "xmlDebugDumpNodeList", "xmlDebugDumpDocumentHead", "xmlDebugDumpDocument", "xmlDebugDumpDTD",
    "xmlDebugDumpEntities", "xmlDebugCheckDocument", "xmlRegexpPrint", "xmlNanoHTTPSave", "newterm", "putwin",
    "getwin", "pcap_fopen_offline", "pcap_fopen_offline_with_tstamp_precision", "pcap_dump_fopen", "pcap_file",
    "pcap_dump_file", "xsltSaveResultToFile", "xsltSaveProfiling", "xsltDebugDumpExtensions", "xsltProfileStylesheet",
    NULL,
};

static void sqlite_extras(void *h);

int ferry_twin_library(const char *install_name)
{
    for (int i = 0; twins[i].mac; i++)
        if (!strcmp(install_name, twins[i].mac)) {
            if (!twin_linked[i] && (!strcmp(twins[i].linux_name, "pcsc") || !strcmp(twins[i].linux_name, "vmnet")))
                twin_linked[i] = 1;   /* pcsc.c opens pcsc-lite itself, on first use; vmnet.c needs nothing */
            if (!twin_linked[i]) {
                twin_linked[i] = 1;
                int icu = !strcmp(twins[i].linux_name, "icu");
                int curses = !strcmp(twins[i].linux_name, "ncurses");
                if (icu)
                    twin_handles[i] = open_icu();
                else if (curses) {
                    twin_handles[i] = dlopen("libncurses.so.6", RTLD_NOW | RTLD_LOCAL);
                    if (!twin_handles[i])
                        twin_handles[i] = dlopen("libtinfo.so.6", RTLD_NOW | RTLD_LOCAL);
                } else {
                    twin_handles[i] = dlopen(twins[i].linux_name, RTLD_NOW | RTLD_LOCAL);
                    if (twin_handles[i] && !strcmp(twins[i].linux_name, "libsqlite3.so.0"))
                        sqlite_extras(twin_handles[i]);
                }
                if (!twin_handles[i])
                    fprintf(stderr, "ferry: this program uses %s, but %s isn't installed\n",
                            strrchr(twins[i].mac, '/') + 1,
                            icu ? "ICU (libicu)" : curses ? "ncurses (libncurses6)" : twins[i].linux_name);
            }
            return 1;
        }
    return 0;
}

/* bzip2's two calls that take a FILE, given this system's FILE behind the
 * program's (freemac 1.226, Ferry 0.50.0; Sequel Pro's .bz2 imports and
 * exports). The rest of the FILE calls above still stop the program. */
static void *bz2_call(const char *name)
{
    for (int i = 0; twins[i].mac; i++)
        if (!strcmp(twins[i].linux_name, "libbz2.so.1.0") && twin_handles[i])
            return dlsym(twin_handles[i], name);
    return NULL;
}
static void *twin_bzReadOpen(int *err, void *file, int verbosity, int small, void *unused, int n_unused)
{
    void *(*f)(int *, void *, int, int, void *, int) = bz2_call("BZ2_bzReadOpen");
    if (!f) {
        if (err) *err = -6; /* BZ_IO_ERROR */
        return NULL;
    }
    return f(err, ferry_host_file(file), verbosity, small, unused, n_unused);
}
static void *twin_bzWriteOpen(int *err, void *file, int block_size, int verbosity, int work_factor)
{
    void *(*f)(int *, void *, int, int, int) = bz2_call("BZ2_bzWriteOpen");
    if (!f) {
        if (err) *err = -6;
        return NULL;
    }
    return f(err, ferry_host_file(file), block_size, verbosity, work_factor);
}

/* libffi's closures (Gaphor's GTK callbacks through GObject Introspection,
 * freemac 1.330, Ferry 0.148.0). A Mac's libffi keeps 24 bytes for the
 * trampoline at the head of an ffi_closure, so its cif, fun and user_data
 * sit at 24, 32 and 40 and a closure is 48 bytes; Linux's keeps 32, so they
 * sit at 32, 40 and 48 and a closure is 56. A program built for the Mac
 * allocates its closures at the Mac's size, often with its own fields after
 * them, and reads cif where the Mac keeps it. So each closure a program asks
 * for is this system's, 8 bytes longer, and the program is handed the
 * address 8 bytes in: its cif, fun and user_data then land on this system's,
 * and its own fields start right after this system's closure ends. */
#define MAC_FFI_CLOSURE_SHIFT 8
static void *ffi_call_named(const char *name)
{
    for (int i = 0; twins[i].mac; i++)
        if (!strcmp(twins[i].linux_name, "libffi.so.8") && twin_handles[i])
            return dlsym(twin_handles[i], name);
    return NULL;
}
static void *twin_ffi_closure_alloc(size_t size, void **code)
{
    void *(*f)(size_t, void **) = ffi_call_named("ffi_closure_alloc");
    char *closure = f ? f(size + MAC_FFI_CLOSURE_SHIFT, code) : NULL;
    return closure ? closure + MAC_FFI_CLOSURE_SHIFT : NULL;
}
static void twin_ffi_closure_free(void *closure)
{
    void (*f)(void *) = ffi_call_named("ffi_closure_free");
    if (f && closure)
        f((char *)closure - MAC_FFI_CLOSURE_SHIFT);
}
static int twin_ffi_prep_closure_loc(void *closure, void *cif, void *fun, void *user_data, void *code)
{
    int (*f)(void *, void *, void *, void *, void *) = ffi_call_named("ffi_prep_closure_loc");
    if (!f || !closure)
        return 1; /* FFI_BAD_TYPEDEF */
    return f((char *)closure - MAC_FFI_CLOSURE_SHIFT, cif, fun, user_data, code);
}

/* SQLite's uuid(), uuid_str(X) and uuid_blob(X) (Clipy's tables take
 * uuid() as their keys' default, freemac 1.367). A Mac's SQLite has them
 * built in; Linux builds usually leave out the extension they come from. So
 * when this system's SQLite lacks uuid(), Ferry adds the three to every
 * database a program opens, written from SQLite's documentation of them:
 * uuid() a random version 4 UUID as text, uuid_str(X) a UUID given as text
 * or 16 bytes as its canonical text, uuid_blob(X) the same as 16 bytes. */
static struct {
    /* sqlite3_create_function_v2: its last argument is the destructor of
     * the function's data, which there is none of */
    int (*create_function)(void *, const char *, int, int, void *, void (*)(void *, int, void **),
                           void (*)(void *, int, void **), void (*)(void *), void (*)(void *));
    void (*result_text)(void *, const char *, int, void (*)(void *));
    void (*result_blob)(void *, const void *, int, void (*)(void *));
    void (*result_null)(void *);
    int (*value_type)(void *);
    const unsigned char *(*value_text)(void *);
    const void *(*value_blob)(void *);
    int (*value_bytes)(void *);
} sq;
#define SQLITE_TRANSIENT_ ((void (*)(void *))-1)

static void uuid_format(const unsigned char b[16], char out[37])
{
    static const char hex[] = "0123456789abcdef";
    int o = 0;
    for (int i = 0; i < 16; i++) {
        if (i == 4 || i == 6 || i == 8 || i == 10)
            out[o++] = '-';
        out[o++] = hex[b[i] >> 4];
        out[o++] = hex[b[i] & 15];
    }
    out[o] = 0;
}
static int hexval(int c)
{
    return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
}
/* a UUID as 16 bytes, from a value: 16 bytes as they are, or text with or
 * without its dashes and braces; 0 if it isn't one */
static int uuid_parse_value(void *v, unsigned char b[16])
{
    if (sq.value_type(v) == 4 /* SQLITE_BLOB */) {
        if (sq.value_bytes(v) != 16)
            return 0;
        memcpy(b, sq.value_blob(v), 16);
        return 1;
    }
    const unsigned char *t = sq.value_text(v);
    if (!t)
        return 0;
    if (*t == '{')
        t++;
    for (int i = 0; i < 16; i++) {
        if (*t == '-')
            t++;
        int hi = hexval(t[0]), lo = hi < 0 ? -1 : hexval(t[1]);
        if (lo < 0)
            return 0;
        b[i] = (unsigned char)(hi << 4 | lo);
        t += 2;
    }
    if (*t == '}')
        t++;
    return *t == 0;
}
static void sql_uuid(void *ctx, int argc, void **argv)
{
    (void)argc, (void)argv;
    unsigned char b[16];
    FILE *f = fopen("/dev/urandom", "rb");
    if (!f || fread(b, 1, 16, f) != 16) {
        for (int i = 0; i < 16; i++)
            b[i] = (unsigned char)rand();
    }
    if (f)
        fclose(f);
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    char s[37];
    uuid_format(b, s);
    sq.result_text(ctx, s, 36, SQLITE_TRANSIENT_);
}
static void sql_uuid_str(void *ctx, int argc, void **argv)
{
    unsigned char b[16];
    char s[37];
    if (argc != 1 || !uuid_parse_value(argv[0], b)) {
        sq.result_null(ctx);
        return;
    }
    uuid_format(b, s);
    sq.result_text(ctx, s, 36, SQLITE_TRANSIENT_);
}
static void sql_uuid_blob(void *ctx, int argc, void **argv)
{
    unsigned char b[16];
    if (argc != 1 || !uuid_parse_value(argv[0], b)) {
        sq.result_null(ctx);
        return;
    }
    sq.result_blob(ctx, b, 16, SQLITE_TRANSIENT_);
}
static int sqlite_add_uuid(void *db, char **err, const void *api)
{
    (void)err, (void)api;
    const int utf8 = 1, innocuous = 0x000200000, deterministic = 0x000000800;
    sq.create_function(db, "uuid", 0, utf8 | innocuous, NULL, sql_uuid, NULL, NULL, NULL);
    sq.create_function(db, "uuid_str", 1, utf8 | innocuous | deterministic, NULL, sql_uuid_str, NULL, NULL, NULL);
    sq.create_function(db, "uuid_blob", 1, utf8 | innocuous | deterministic, NULL, sql_uuid_blob, NULL, NULL, NULL);
    return 0;
}
static void sqlite_extras(void *h)
{
    int (*auto_extension)(void (*)(void)) = dlsym(h, "sqlite3_auto_extension");
    int (*open)(const char *, void **) = dlsym(h, "sqlite3_open");
    int (*close)(void *) = dlsym(h, "sqlite3_close");
    int (*exec)(void *, const char *, void *, void *, char **) = dlsym(h, "sqlite3_exec");
    sq.create_function = dlsym(h, "sqlite3_create_function_v2");
    sq.result_text = dlsym(h, "sqlite3_result_text");
    sq.result_blob = dlsym(h, "sqlite3_result_blob");
    sq.result_null = dlsym(h, "sqlite3_result_null");
    sq.value_type = dlsym(h, "sqlite3_value_type");
    sq.value_text = dlsym(h, "sqlite3_value_text");
    sq.value_blob = dlsym(h, "sqlite3_value_blob");
    sq.value_bytes = dlsym(h, "sqlite3_value_bytes");
    if (!auto_extension || !open || !close || !exec || !sq.create_function || !sq.result_text || !sq.result_blob ||
        !sq.result_null || !sq.value_type || !sq.value_text || !sq.value_blob || !sq.value_bytes)
        return;
    /* only when this SQLite hasn't uuid() of its own */
    void *db = NULL;
    int has = 0;
    if (open(":memory:", &db) == 0)
        has = exec(db, "SELECT uuid()", NULL, NULL, NULL) == 0;
    if (db)
        close(db);
    if (!has)
        auto_extension((void (*)(void))sqlite_add_uuid);
}

/* SQLite's snapshots (GRDB's database pools, Clipy, freemac 1.367) are
 * built only into SQLite compiled with SQLITE_ENABLE_SNAPSHOT, which most
 * Linux systems' copies aren't. Where this system's SQLite lacks them, each
 * says SQLITE_ERROR, as a Mac's own would for a database not in WAL mode,
 * and a program goes on without a snapshot. */
static void *sqlite_call(const char *name)
{
    for (int i = 0; twins[i].mac; i++)
        if (!strcmp(twins[i].linux_name, "libsqlite3.so.0") && twin_handles[i])
            return dlsym(twin_handles[i], name);
    return NULL;
}
static int twin_sqlite3_snapshot_get(void *db, const char *schema, void **snapshot)
{
    (void)db, (void)schema;
    if (snapshot)
        *snapshot = NULL;
    return 1; /* SQLITE_ERROR */
}
static int twin_sqlite3_snapshot_open(void *db, const char *schema, void *snapshot)
{
    (void)db, (void)schema, (void)snapshot;
    return 1;
}
static void twin_sqlite3_snapshot_free(void *snapshot) { (void)snapshot; }
static int twin_sqlite3_snapshot_cmp(void *a, void *b)
{
    (void)a, (void)b;
    return 0;
}
static int twin_sqlite3_snapshot_recover(void *db, const char *schema)
{
    (void)db, (void)schema;
    return 1;
}

/* The twins' calls that Ferry answers itself, the same whether a program
 * links them or asks dlsym for them: *shimmed is set when name is one. */
static void *twin_shim(const char *name, int *shimmed)
{
    *shimmed = 1;
    if (!strcmp(name, "BZ2_bzReadOpen"))
        return bz2_call(name) ? (void *)twin_bzReadOpen : NULL;
    if (!strcmp(name, "BZ2_bzWriteOpen"))
        return bz2_call(name) ? (void *)twin_bzWriteOpen : NULL;
    if (!strncmp(name, "sqlite3_snapshot_", 17)) {
        void *own = sqlite_call(name);
        if (own)
            return own;
        if (!strcmp(name, "sqlite3_snapshot_get"))
            return (void *)twin_sqlite3_snapshot_get;
        if (!strcmp(name, "sqlite3_snapshot_open"))
            return (void *)twin_sqlite3_snapshot_open;
        if (!strcmp(name, "sqlite3_snapshot_free"))
            return (void *)twin_sqlite3_snapshot_free;
        if (!strcmp(name, "sqlite3_snapshot_cmp"))
            return (void *)twin_sqlite3_snapshot_cmp;
        if (!strcmp(name, "sqlite3_snapshot_recover"))
            return (void *)twin_sqlite3_snapshot_recover;
        *shimmed = 0;
        return NULL;
    }
    if (!strncmp(name, "pcap_f", 6)) {
        void *libpcap = NULL;
        for (int i = 0; twins[i].mac; i++)
            if (!strcmp(twins[i].linux_name, "libpcap.so.0.8") && twin_handles[i])
                libpcap = twin_handles[i];
        void *own = ferry_pcap_shim(name, libpcap, shimmed);
        if (*shimmed)
            return own;
        *shimmed = 1;   /* (as it was on the way in; the end of this function clears it) */
    }
    if (!strcmp(name, "ffi_closure_alloc"))
        return ffi_call_named(name) ? (void *)twin_ffi_closure_alloc : NULL;
    if (!strcmp(name, "ffi_closure_free"))
        return ffi_call_named(name) ? (void *)twin_ffi_closure_free : NULL;
    if (!strcmp(name, "ffi_prep_closure_loc"))
        return ffi_call_named(name) ? (void *)twin_ffi_prep_closure_loc : NULL;
    *shimmed = 0;
    return NULL;
}

void *ferry_twin_lookup(const char *name)
{
    void *pcsc = ferry_pcsc_lookup(name);
    if (pcsc || !strncmp(name, "SCard", 5) || !strncmp(name, "g_rgSCard", 9))
        return pcsc;
    void *vmnet = ferry_vmnet_lookup(name);
    if (vmnet || !strncmp(name, "vmnet_", 6))
        return vmnet;
    int shimmed;
    void *shim = twin_shim(name, &shimmed);
    if (shimmed)
        return shim;
    for (int i = 0; takes_a_file[i]; i++)
        if (!strcmp(name, takes_a_file[i]))
            return NULL;
    for (int i = 0; twins[i].mac; i++) {
        if (!twin_handles[i])
            continue;
        void *addr;
        if (!strcmp(twins[i].linux_name, "icu")) {
            char versioned[256];
            snprintf(versioned, sizeof versioned, "%s%s", name, icu_suffix);
            addr = dlsym(twin_handles[i], versioned);
        } else
            addr = dlsym(twin_handles[i], name);
        if (addr)
            return addr;
    }
    return NULL;
}

/* For Ferry's own Foundation: one call of a twin library, looked up only when
 * Foundation first needs it, so that a program which never makes a regular
 * expression or parses XML doesn't load ICU or libxml2 (and doesn't stop if
 * they aren't installed). Only the twins above are reachable this way, under
 * their Mac install names, and not the calls that take a FILE; NULL when the
 * library or the call isn't there. */
void *ferry_twin_symbol(const char *install_name, const char *name)
{
    if (!install_name || !name || !ferry_twin_library(install_name))
        return NULL;
    for (int i = 0; takes_a_file[i]; i++)
        if (!strcmp(name, takes_a_file[i]))
            return NULL;
    int shimmed;
    void *shim = twin_shim(name, &shimmed);
    if (shimmed)
        return shim;
    for (int i = 0; twins[i].mac; i++)
        if (!strcmp(install_name, twins[i].mac)) {
            if (!twin_handles[i])
                return NULL;
            if (!strcmp(twins[i].linux_name, "icu")) {
                char versioned[256];
                snprintf(versioned, sizeof versioned, "%s%s", name, icu_suffix);
                return dlsym(twin_handles[i], versioned);
            }
            return dlsym(twin_handles[i], name);
        }
    return NULL;
}

/* ---- networking ------------------------------------------------------------------
 * Foundation's URL loading (NSURLSession, NSURLConnection, and reading http
 * and https URLs into NSData and NSString) is done by this system's libcurl.
 * Foundation asks for libcurl's calls by name the first time a program
 * loads a URL from the network, so programs that never do don't open
 * libcurl (or the TLS library it brings). Only libcurl's own calls are
 * served. */
static const char *const network_libraries[] = {"libcurl.so.4", "libcurl-gnutls.so.4"};

/* Each library is opened once, whichever of the program's threads asks first. */
static void *network_handle;
static void open_network(void)
{
    for (size_t i = 0; i < sizeof network_libraries / sizeof network_libraries[0] && !network_handle; i++)
        network_handle = dlopen(network_libraries[i], RTLD_NOW | RTLD_LOCAL);
}

void *ferry_network_symbol(const char *name)
{
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    if (!name || strncmp(name, "curl_", 5))
        return NULL;
    pthread_once(&once, open_network);
    return network_handle ? dlsym(network_handle, name) : NULL;
}

/* ---- cryptography ----------------------------------------------------------------
 * CommonCrypto's encryption (src/commoncrypto.c) and the Security
 * framework's certificates and trust are done by this system's OpenSSL:
 * libcrypto, and libssl to fetch a server's certificates. Each is opened
 * the first time one of its calls is looked up, so programs that never
 * encrypt or look at a certificate don't load them, and Ferry still starts
 * on a system without them. Only OpenSSL's own calls are served. */
static const char *const crypto_libraries[] = {"libcrypto.so.3", "libcrypto.so.1.1"};
static const char *const ssl_libraries[] = {"libssl.so.3", "libssl.so.1.1"};
static const char *const crypto_prefixes[] = {"EVP_", "X509", "d2i_", "i2d_", "PEM_", "BIO_", "OPENSSL_",
                                              "ERR_", "ASN1_", "OBJ_", "CRYPTO_", "CMS_", NULL};
static const char *const ssl_prefixes[] = {"SSL_", "TLS_", NULL};

static int has_prefix(const char *name, const char *const *prefixes)
{
    for (; *prefixes; prefixes++)
        if (!strncmp(name, *prefixes, strlen(*prefixes)))
            return 1;
    return 0;
}

static void *open_first(const char *const *names, size_t count)
{
    void *h = NULL;
    for (size_t i = 0; i < count && !h; i++)
        h = dlopen(names[i], RTLD_NOW | RTLD_LOCAL);
    return h;
}

static void *crypto_handle, *ssl_handle;
static void open_crypto(void)
{
    crypto_handle = open_first(crypto_libraries, sizeof crypto_libraries / sizeof crypto_libraries[0]);
}
static void open_ssl(void) { ssl_handle = open_first(ssl_libraries, sizeof ssl_libraries / sizeof ssl_libraries[0]); }

void *ferry_crypto_symbol(const char *name)
{
    static pthread_once_t crypto_once = PTHREAD_ONCE_INIT, ssl_once = PTHREAD_ONCE_INIT;
    if (!name)
        return NULL;
    if (has_prefix(name, crypto_prefixes)) {
        pthread_once(&crypto_once, open_crypto);
        return crypto_handle ? dlsym(crypto_handle, name) : NULL;
    }
    if (has_prefix(name, ssl_prefixes)) {
        pthread_once(&ssl_once, open_ssl);
        return ssl_handle ? dlsym(ssl_handle, name) : NULL;
    }
    return NULL;
}

/* ---- the session bus ---------------------------------------------------------------
 * Foundation's distributed notifications
 * (foundation/NSDistributedNotificationCenter.m) travel on the D-Bus
 * session bus through this system's GIO, opened the first time one of its
 * calls is looked up, so a program that never uses them doesn't load it.
 * Only GIO's and GLib's bus, variant, main-context and error calls are
 * served. */
static const char *const bus_libraries[] = {"libgio-2.0.so.0"};
static const char *const bus_prefixes[] = {"g_bus_", "g_dbus_", "g_variant_", "g_main_context_", "g_error_free",
                                           NULL};

static void *bus_handle;
static void open_bus(void) { bus_handle = open_first(bus_libraries, sizeof bus_libraries / sizeof bus_libraries[0]); }

void *ferry_bus_symbol(const char *name)
{
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    if (!name || !has_prefix(name, bus_prefixes))
        return NULL;
    pthread_once(&once, open_bus);
    return bus_handle ? dlsym(bus_handle, name) : NULL;
}

/* ---- web views -------------------------------------------------------------------
 * Ferry's WebKit framework (webkit/) shows web content with this system's
 * WebKitGTK (webkit2gtk-4.1) and reads what a page hands back with
 * JavaScriptCore's GLib API. It asks for each call by name the first time
 * it makes one, so a program that links WebKit but never makes a web view
 * doesn't open WebKitGTK, and Ferry runs on a system without it. Only the
 * calls declared in webkit/WKHost.h are served. FERRY_WEBKITGTK names
 * another library to open in WebKitGTK's place (the tests use it to stand
 * for a system without WebKitGTK). */
static const char *const webkit_names[] = {
#include "webkit_names.h"
    NULL,
};
static void *webkit_handle, *jsc_handle;
static void open_webkit(void)
{
    const char *other = getenv("FERRY_WEBKITGTK");
    webkit_handle = dlopen(other && *other ? other : "libwebkit2gtk-4.1.so.0", RTLD_NOW | RTLD_LOCAL);
    if (webkit_handle)
        jsc_handle = dlopen("libjavascriptcoregtk-4.1.so.0", RTLD_NOW | RTLD_LOCAL);
}

void *ferry_webkit_symbol(const char *name)
{
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    const char *const *p;
    if (!name)
        return NULL;
    for (p = webkit_names; *p; p++)
        if (!strcmp(*p, name))
            break;
    if (!*p)
        return NULL;
    pthread_once(&once, open_webkit);
    void *handle = !strncmp(name, "jsc_", 4) ? jsc_handle : webkit_handle;
    return handle ? dlsym(handle, name) : NULL;
}

/* ---- JavaScriptCore --------------------------------------------------------------
 * Ferry's JavaScriptCore framework (javascriptcore/) passes each call of
 * JavaScriptCore's C API to this system's JavaScriptCore
 * (libjavascriptcoregtk-4.1, the library WebKitGTK uses), which has the same
 * C API. It asks for each call by name the first time it is made, so a
 * program that links JavaScriptCore but never runs a script doesn't open
 * the library. Only the calls javascriptcore/JSCNames.h lists are served.
 * FERRY_JAVASCRIPTCORE names another library to open in its place (the
 * tests use it to stand for a system without JavaScriptCore). */
static const char *const jsc_names[] = {
#include "jsc_names.h"
    NULL,
};
static void *jsc_c_handle;
static void open_jsc(void)
{
    const char *other = getenv("FERRY_JAVASCRIPTCORE");
    jsc_c_handle = dlopen(other && *other ? other : "libjavascriptcoregtk-4.1.so.0", RTLD_NOW | RTLD_LOCAL);
}

void *ferry_jsc_symbol(const char *name)
{
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    const char *const *p;
    if (!name)
        return NULL;
    for (p = jsc_names; *p; p++)
        if (!strcmp(*p, name))
            break;
    if (!*p)
        return NULL;
    pthread_once(&once, open_jsc);
    return jsc_c_handle ? dlsym(jsc_c_handle, name) : NULL;
}

/* ---- sound -----------------------------------------------------------------------
 * Ferry's Core Audio (coreaudio/: CoreAudio, AudioToolbox and AudioUnit)
 * plays and records through this system's sound server with libpulse,
 * which PulseAudio has and PipeWire offers through pipewire-pulse
 * (freemac 1.234, Ferry 0.58.0). It asks for each call by name the first
 * time a program touches the audio hardware, so a program that only links
 * the frameworks doesn't open libpulse, and Ferry runs on a system without
 * it (Core Audio then reports a null device that takes audio at real-time
 * pace). Only libpulse's own calls (pa_) are served, from libpulse and
 * libpulse-simple. FERRY_PULSE_LIBRARY names another library to open in
 * libpulse's place (the tests use it to stand for a system without it). */
static void *sound_handle, *sound_simple_handle;
static void open_sound(void)
{
    const char *other = getenv("FERRY_PULSE_LIBRARY");
    sound_handle = dlopen(other && *other ? other : "libpulse.so.0", RTLD_NOW | RTLD_LOCAL);
    if (sound_handle)
        sound_simple_handle = dlopen("libpulse-simple.so.0", RTLD_NOW | RTLD_LOCAL);
}

void *ferry_sound_symbol(const char *name)
{
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    if (!name || strncmp(name, "pa_", 3))
        return NULL;
    pthread_once(&once, open_sound);
    void *addr = sound_handle ? dlsym(sound_handle, name) : NULL;
    if (!addr && sound_simple_handle)
        addr = dlsym(sound_simple_handle, name);
    return addr;
}

/* ---- music synthesis (freemac 1.NEXT) ---------------------------------------------
 * Ferry's Core Audio plays MIDI (its DLS and MIDI synth units, which VLC's
 * MIDI decoder uses) with this system's FluidSynth, libfluidsynth
 * (LGPL-2.1-or-later), and a General MIDI SoundFont that this system has,
 * such as FluidR3_GM (MIT). The library is opened the first time a program
 * makes a synth unit, so Ferry runs on a system without it (the unit then
 * fails to initialize). Only FluidSynth's own calls (fluid_, new_fluid_,
 * delete_fluid_) are served. FERRY_FLUIDSYNTH_LIBRARY names another library
 * to open in its place (the tests use it to stand for a system without it,
 * or for one unpacked beside the tests). */
static void *synth_handle;
static void open_synth(void)
{
    const char *other = getenv("FERRY_FLUIDSYNTH_LIBRARY");
    if (other && *other) {
        synth_handle = dlopen(other, RTLD_NOW | RTLD_LOCAL);
        return;
    }
    synth_handle = dlopen("libfluidsynth.so.3", RTLD_NOW | RTLD_LOCAL);
    if (!synth_handle)
        synth_handle = dlopen("libfluidsynth.so.2", RTLD_NOW | RTLD_LOCAL);
}

void *ferry_synth_symbol(const char *name)
{
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    if (!name || (strncmp(name, "fluid_", 6) && strncmp(name, "new_fluid_", 10) && strncmp(name, "delete_fluid_", 13)))
        return NULL;
    pthread_once(&once, open_synth);
    return synth_handle ? dlsym(synth_handle, name) : NULL;
}

/* ---- OpenGL (freemac 1.235) -------------------------------------------------------
 * Ferry's OpenGL framework (opengl/) makes its contexts with this system's
 * EGL (libEGL.so.1: Mesa, or another vendor's through GLVND) and passes
 * each OpenGL call to this system's OpenGL (libOpenGL.so.0, or libGL.so.1
 * where GLVND's split library isn't installed), whose calls and types are
 * the same on a Mac. Both are opened the first time a program asks for a
 * pixel format or makes an OpenGL call, so a program that never draws with
 * OpenGL doesn't load them, and Ferry runs on a system without them. Only
 * gl and egl calls are served. FERRY_EGL names another library to open in
 * libEGL's place (the tests use it to stand for a system without OpenGL). */
static void *gl_egl_handle, *gl_gl_handle, *gl_glu_handle;
static void *(*gl_get_proc)(const char *);
/* The OpenGL Utility Library's calls (glu...), which a Mac has in its
 * OpenGL framework, are this system's (libGLU.so.1), opened the first time
 * one is asked for (freemac 1.296: KiCad tessellates its board outlines). */
static void open_glu(void) { gl_glu_handle = dlopen("libGLU.so.1", RTLD_NOW | RTLD_LOCAL); }
static void open_gl(void)
{
    const char *other = getenv("FERRY_EGL");
    gl_egl_handle = dlopen(other && *other ? other : "libEGL.so.1", RTLD_NOW | RTLD_LOCAL);
    if (!gl_egl_handle)
        return;
    gl_gl_handle = dlopen("libOpenGL.so.0", RTLD_NOW | RTLD_LOCAL);
    if (!gl_gl_handle)
        gl_gl_handle = dlopen("libGL.so.1", RTLD_NOW | RTLD_LOCAL);
    gl_get_proc = (void *(*)(const char *))dlsym(gl_egl_handle, "eglGetProcAddress");
}

static void *gl_symbol(const char *name);

/* glCompileShader. A Mac's compiler takes more than the language allows
 * for a shader's version: in "#version 150" it multiplies an unsigned
 * number by a plain one, which the language has only from 4.00 on, and
 * Mesa keeps to the letter ("could not implicitly convert operands to
 * arithmetic operator"). Roblox's terrain shaders are written that way
 * (freemac 1.441). A shader of version 1.50 or 3.30 that doesn't compile is
 * tried once more as version 4.00, which has every rule of those and the
 * looser conversions; if that fails too it is left as the program gave it,
 * with the first try's log. */
static void gl_compile_shader(unsigned shader)
{
    static void (*compile)(unsigned), (*get_iv)(unsigned, unsigned, int *);
    static void (*get_source)(unsigned, int, int *, char *), (*set_source)(unsigned, int, const char **, const int *);
    if (!compile) {
        get_iv = (void (*)(unsigned, unsigned, int *))gl_symbol("glGetShaderiv");
        get_source = (void (*)(unsigned, int, int *, char *))gl_symbol("glGetShaderSource");
        set_source = (void (*)(unsigned, int, const char **, const int *))gl_symbol("glShaderSource");
        compile = (void (*)(unsigned))gl_symbol("glCompileShader");
    }
    if (!compile)
        return;
    compile(shader);
    if (!get_iv || !get_source || !set_source)
        return;
    int ok = 1, len = 0;
    get_iv(shader, 0x8B81 /* GL_COMPILE_STATUS */, &ok);
    if (ok)
        return;
    get_iv(shader, 0x8B88 /* GL_SHADER_SOURCE_LENGTH */, &len);
    if (len <= 0)
        return;
    char *src = ferry_heap_system_malloc((size_t)len + 1);
    if (!src)
        return;
    src[0] = 0;
    get_source(shader, len + 1, NULL, src);
    char *v = strstr(src, "#version ");
    char was[3];
    if (v && (!strncmp(v + 9, "150", 3) || !strncmp(v + 9, "330", 3)) && !strstr(v + 12, " es") &&
        (v[12] == '\n' || v[12] == '\r' || v[12] == ' ')) {
        const char *text = src;
        memcpy(was, v + 9, 3);
        memcpy(v + 9, "400", 3);
        set_source(shader, 1, &text, NULL);
        compile(shader);
        ok = 0;
        get_iv(shader, 0x8B81, &ok);
        if (ok) {
            if (ferry_verbose)
                fprintf(stderr, "ferry: a version %.3s shader that only compiles as version 400 is taken as that\n", was);
        } else {
            memcpy(v + 9, was, 3);
            set_source(shader, 1, &text, NULL);
            compile(shader);
        }
    }
    ferry_heap_system_free(src);
}

void *ferry_gl_symbol(const char *name)
{
    if (name && !strcmp(name, "glCompileShader"))
        return gl_symbol(name) ? (void *)gl_compile_shader : NULL;
    return gl_symbol(name);
}

static void *gl_symbol(const char *name)
{
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    if (!name || (strncmp(name, "gl", 2) && strncmp(name, "egl", 3)))
        return NULL;
    if (!strncmp(name, "glu", 3)) {
        static pthread_once_t glu_once = PTHREAD_ONCE_INIT;
        pthread_once(&glu_once, open_glu);
        return gl_glu_handle ? dlsym(gl_glu_handle, name) : NULL;
    }
    pthread_once(&once, open_gl);
    if (!gl_egl_handle)
        return NULL;
    void *p = NULL;
    if (name[0] == 'e')
        p = dlsym(gl_egl_handle, name);
    else if (gl_gl_handle)
        p = dlsym(gl_gl_handle, name);
    if (!p && gl_get_proc)
        p = gl_get_proc(name);
    return p;
}

/* ---- Vulkan (freemac 1.NEXT) ----------------------------------------------------------
 * Ferry's Metal can run a program's compute kernels on the graphics card
 * (metal/fw/MTLGpu.c) through this system's Vulkan loader (libvulkan.so.1),
 * whose calls and structures are the same on both systems. It is opened the
 * first time Metal asks for it, so Ferry runs on a system without it. Only
 * vk calls are served. FERRY_VULKAN names another library to open in its
 * place (the tests use it to stand for a system without Vulkan). */
static void *vk_handle;
static void *(*vk_get_instance_proc)(void *, const char *);
static void open_vk(void)
{
    const char *other = getenv("FERRY_VULKAN");
    vk_handle = dlopen(other && *other ? other : "libvulkan.so.1", RTLD_NOW | RTLD_LOCAL);
    if (vk_handle)
        vk_get_instance_proc = (void *(*)(void *, const char *))dlsym(vk_handle, "vkGetInstanceProcAddr");
}

void *ferry_vk_symbol(const char *name)
{
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    if (!name || strncmp(name, "vk", 2))
        return NULL;
    pthread_once(&once, open_vk);
    if (!vk_handle)
        return NULL;
    void *p = dlsym(vk_handle, name);
    if (!p && vk_get_instance_proc)
        p = vk_get_instance_proc(NULL, name);
    return p;
}

/* ---- screen capture (freemac 1.238, Ferry 0.62.0) ---------------------------------
 * Ferry's screen capture (ScreenCaptureKit, CGDisplayStream and pictures of
 * the screen, appkit/ACaptureX11.m) reads an X11 screen through this
 * system's Xlib (libX11.so.6) and its MIT-SHM, XFIXES and Composite
 * extensions (libXext.so.6, libXfixes.so.3, libXcomposite.so.1), whose
 * calls and structures are the same on both systems. They are opened the
 * first time a program asks what is on the screen, so a program that never
 * does doesn't load them, and Ferry runs on a system without them (capture
 * then finds no screen). Only X calls are served, and the C library's
 * System V shared memory calls, which MIT-SHM needs (a Mac program's own
 * would take the Mac's numbers). FERRY_XLIB names another library to open
 * in libX11's place (the tests use it to stand for a system without it). */
static void *x_handle, *xext_handle, *xfixes_handle, *xcomposite_handle;
static void open_capture(void)
{
    const char *other = getenv("FERRY_XLIB");
    x_handle = dlopen(other && *other ? other : "libX11.so.6", RTLD_NOW | RTLD_LOCAL);
    if (!x_handle)
        return;
    xext_handle = dlopen("libXext.so.6", RTLD_NOW | RTLD_LOCAL);
    xfixes_handle = dlopen("libXfixes.so.3", RTLD_NOW | RTLD_LOCAL);
    xcomposite_handle = dlopen("libXcomposite.so.1", RTLD_NOW | RTLD_LOCAL);
}

/* Under Wayland (freemac 1.240, appkit/ACapturePortal.m) the screen comes
 * through the ScreenCast portal as a PipeWire stream, read with this
 * system's libpipewire-0.3 (pw_ calls), with the displays from
 * libwayland-client where Wayfire can't list them (wl_ calls and its two
 * interface descriptions), and the two GIO calls the portal's file
 * descriptor needs beyond the bus calls ferry_bus_symbol serves. Each is
 * opened the first time it's asked for; FERRY_PIPEWIRE names another
 * library to open in libpipewire's place (the tests use it to stand for a
 * system without PipeWire). */
static void *pw_handle, *wl_handle, *capture_gio_handle;
static void open_pipewire(void)
{
    const char *other = getenv("FERRY_PIPEWIRE");
    pw_handle = dlopen(other && *other ? other : "libpipewire-0.3.so.0", RTLD_NOW | RTLD_LOCAL);
}
static void open_wayland_client(void) { wl_handle = dlopen("libwayland-client.so.0", RTLD_NOW | RTLD_LOCAL); }
static void open_capture_gio(void) { capture_gio_handle = dlopen("libgio-2.0.so.0", RTLD_NOW | RTLD_LOCAL); }

static void *wayland_capture_symbol(const char *name)
{
    static pthread_once_t pw_once = PTHREAD_ONCE_INIT, wl_once = PTHREAD_ONCE_INIT, gio_once = PTHREAD_ONCE_INIT;
    if (!strncmp(name, "pw_", 3)) {
        pthread_once(&pw_once, open_pipewire);
        return pw_handle ? dlsym(pw_handle, name) : NULL;
    }
    if (!strncmp(name, "wl_", 3)) {
        pthread_once(&wl_once, open_wayland_client);
        return wl_handle ? dlsym(wl_handle, name) : NULL;
    }
    if (!strcmp(name, "g_unix_fd_list_get") || !strcmp(name, "g_object_unref")) {
        pthread_once(&gio_once, open_capture_gio);
        return capture_gio_handle ? dlsym(capture_gio_handle, name) : NULL;
    }
    return NULL;
}

void *ferry_capture_symbol(const char *name)
{
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    if (!name)
        return NULL;
    if (name[0] != 'X' && strncmp(name, "shm", 3))
        return wayland_capture_symbol(name);
    if (!strcmp(name, "shmget") || !strcmp(name, "shmat") || !strcmp(name, "shmdt") || !strcmp(name, "shmctl"))
        return dlsym(RTLD_DEFAULT, name);
    if (name[0] != 'X')
        return NULL;
    pthread_once(&once, open_capture);
    if (!x_handle)
        return NULL;
    void *const handles[] = {x_handle, xext_handle, xfixes_handle, xcomposite_handle};
    for (size_t i = 0; i < sizeof handles / sizeof handles[0]; i++) {
        void *p = handles[i] ? dlsym(handles[i], name) : NULL;
        if (p)
            return p;
    }
    return NULL;
}
