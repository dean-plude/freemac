# SPDX-License-Identifier: GPL-3.0-or-later
CC ?= cc
CFLAGS ?= -O2 -g
CFLAGS += -std=gnu11 -Wall -Wextra -Wno-unused-parameter -Wno-format-truncation -fno-strict-aliasing
LDLIBS = -Wl,--no-as-needed -lm -ldl -lpthread
PREFIX ?= /usr
DESTDIR ?=

SRC = src/main.c src/loader.c src/lookup.c src/errno.c src/stdio.c src/posix.c src/pthread.c src/passthrough.c src/host.c \
      src/commoncrypto.c src/sysversion.c src/fonts.c src/servercerts.c src/sysctl.c src/attrlist.c src/dyld.c \
      src/socket.c src/kqueue.c src/libc_more.c src/casefold.c \
      src/objc/runtime.c src/objc/nsobject.c src/objc/blocks.c src/objc/dispatch.c src/objc/dispatch_io.c src/objc/exception.c \
      src/objc/symbols.c src/objc/oslog.c src/cxx.c src/cxx_unwind.c src/cxx_threads.c src/wchar.c src/tlv.c \
      src/copyfile.c
# what Swift's runtime asks of libobjc and libSystem (freemac 1.227)
SRC += src/objc/swift.c src/swiftsupport.c
# Mach semaphores, for VLC (freemac 1.232)
SRC += src/libc_vlc.c
SRC += src/compression.c
# posix_spawn, glob, fnmatch, termios and mach_wait_until, for OBS, VLC and FFmpeg (freemac 1.233)
SRC += src/libc_apps.c
# ditto, for Mac programs that start it (Sparkle unpacks updates with it; freemac 1.289)
SRC += src/ditto.c
# dscacheutil, for Mac programs that start it (Gas Mask flushes the name
# cache with it; freemac 1.317)
SRC += src/dscacheutil.c
# profiles and system_profiler, which Chromium-based apps such as ONLYOFFICE
# run at start to ask whether the machine is managed (freemac 1.380)
SRC += src/macadmin.c
# launchctl, for Mac programs that start it (apps that run a background
# service, as Espanso does; freemac 1.325)
SRC += src/launchctl.c
# lsof, for Mac programs that start /usr/sbin/lsof (Sloth; freemac 1.379)
SRC += src/lsof.c
# osascript, for Mac programs that run AppleScript (Espanso adds itself to the
# PATH with it; installers show dialogs; freemac 1.326)
SRC += src/osascript.c
# open, for Mac programs that start it (AltTab starts itself again with it; freemac 1.299)
SRC += src/open.c
# Mach ports and exception ports that fail as when exhausted, confstr and more, for Audacity (freemac 1.263)
SRC += src/libc_audacity.c
# NXArchInfo, Mach clocks, regex, syslog and more, for Blender
SRC += src/libc_blender.c
SRC += src/libc_firefox.c src/heap.c
SRC += src/mach.c
SRC += src/notify.c
SRC += src/xpc.c
SRC += src/library.c
SRC += src/libc_electron.c
SRC += src/pcsc.c
SRC += src/vmnet.c src/pcap.c
# cameras, for AVFoundation's capture (freemac 1.257)
SRC += src/camera.c
# movies, for AVFoundation's player, through this system's GStreamer (freemac 1.410)
SRC += src/player.c
# AAC and other sound codecs through this system's FFmpeg, for Core Audio (freemac 1.264)
SRC += src/codec.c
# FERRY_PROFILE, where a program spends its time (freemac 1.293)
SRC += src/profile.c
# errno for Go 1.26 programs, which read it without asking (freemac 1.323, Ollama)
SRC += src/goerrno.c
OBJ = $(SRC:.c=.o) src/objc/msgsend.o src/objc/unwind.o src/goerrno_call.o
TBD = sdk/lib/libSystem.tbd sdk/lib/libobjc.tbd sdk/lib/libiconv.tbd sdk/lib/libcompression.tbd
# -lm, -ldl, -lpthread and -lc link libSystem, as with a Mac's SDK (freemac 1.249)
TBD_ALIASES = sdk/lib/libm.tbd sdk/lib/libdl.tbd sdk/lib/libpthread.tbd sdk/lib/libc.tbd
# Link stubs for the Mac libraries served by this system's copy (src/host.c).
TWIN_TBD = sdk/lib/libz.tbd sdk/lib/libbz2.tbd sdk/lib/liblzma.tbd sdk/lib/libxml2.tbd sdk/lib/libsqlite3.tbd \
           sdk/lib/libicucore.tbd sdk/lib/libc++.tbd sdk/lib/libc++abi.tbd sdk/lib/libcurl.tbd sdk/lib/libpcap.tbd \
           sdk/lib/libxslt.tbd sdk/lib/libexslt.tbd
# PC/SC smart cards over pcsc-lite (src/pcsc.c): its link stub, for KeePassXC's calls
PCSC_TBD = frameworks/PCSC.framework/PCSC.tbd
# OpenAL, served by this system's OpenAL Soft (src/host.c): its link stub, for Blender's sound
OPENAL_TBD = frameworks/OpenAL.framework/OpenAL.tbd
# vmnet over freemac's networks for virtual machines (src/vmnet.c): its link stub, for QEMU's calls
VMNET_TBD = frameworks/vmnet.framework/vmnet.tbd
SDK_LIBXML2 = sdk/usr/include/libxml2
SDK_CURL = sdk/usr/include/curl

# Ferry's own Foundation, built as a Mac library with ferry-cc (needs clang
# and lld, as the tests do). CoreFoundation is served from the same file.
FOUNDATION_SRC = $(wildcard foundation/*.m)
FOUNDATION_OBJ = $(FOUNDATION_SRC:foundation/%.m=foundation/build/%.o)
FOUNDATION = frameworks/Foundation.framework/Foundation
FOUNDATION_HEADERS = foundation/FInternal.h sdk/include/Foundation/Foundation.h \
                     sdk/include/CoreFoundation/CoreFoundation.h sdk/include/SystemConfiguration/SystemConfiguration.h \
                     $(wildcard sdk/include/Foundation/NS*.h) \
                     sdk/include/CoreFoundation/CFSocket.h sdk/include/CoreFoundation/CFStream.h \
                     sdk/include/CoreFoundation/CFNotificationCenter.h \
                     sdk/include/CoreFoundation/CFMore.h sdk/include/CoreFoundation/CFSet.h sdk/include/CoreFoundation/CFLocale.h sdk/include/CoreFoundation/CFDate.h \
                     sdk/include/CoreFoundation/CFError.h \
                     sdk/include/CFNetwork/CFNetwork.h $(wildcard sdk/include/CoreServices/*.h) foundation/UTCoreTypes.inc \
                     sdk/include/IOKit/IOKitLib.h sdk/include/IOKit/IOReturn.h sdk/include/IOKit/pwr_mgt/IOPMLib.h \
                     foundation/FCurl.h foundation/FURLInternal.h foundation/FExpression.h foundation/FTypedStream.h
OBJCFLAGS = -O2 -g -Wall -Wno-unused-parameter -fno-modules

# Core Graphics and Core Text (M3), one Mac library that draws with this
# system's Cairo and Pango. CoreText, ApplicationServices and ImageIO are served from
# it, as CoreFoundation is from Foundation.
GRAPHICS_SRC = $(wildcard graphics/*.m)
GRAPHICS_OBJ = $(GRAPHICS_SRC:graphics/%.m=graphics/build/%.o)
GRAPHICS = frameworks/CoreGraphics.framework/CoreGraphics
GRAPHICS_HEADERS = graphics/GInternal.h graphics/host.h sdk/include/CoreGraphics/CoreGraphics.h \
                   sdk/include/CoreGraphics/CGEvent.h sdk/include/CoreGraphics/CGWindow.h \
                   sdk/include/CoreText/CoreText.h sdk/include/ImageIO/ImageIO.h $(FOUNDATION_HEADERS)
HOST_TBD = graphics/build/libFerryHost.tbd

# Core Animation (QuartzCore): layers drawn with the library above and
# animated on the main run loop.
QUARTZCORE_SRC = $(wildcard quartzcore/*.m)
QUARTZCORE_OBJ = $(QUARTZCORE_SRC:quartzcore/%.m=quartzcore/build/%.o)
QUARTZCORE = frameworks/QuartzCore.framework/QuartzCore
QUARTZCORE_HEADERS = quartzcore/QInternal.h $(wildcard sdk/include/QuartzCore/*.h) $(GRAPHICS_HEADERS)

# Security: keychain items in the user's own files, code signing answers
# and certificate trust through this system's OpenSSL.
SECURITY_SRC = $(wildcard security/*.m)
SECURITY_OBJ = $(SECURITY_SRC:security/%.m=security/build/%.o)
SECURITY = frameworks/Security.framework/Security
SECURITY_HEADERS = security/SInternal.h $(wildcard sdk/include/Security/*.h) $(wildcard sdk/include/LocalAuthentication/*.h) $(wildcard sdk/include/CommonCrypto/*.h) \
                   $(FOUNDATION_HEADERS)

# AppKit (M4): windows through this system's GTK, drawn with the library
# above. Cocoa is served from it.
APPKIT_SRC = $(wildcard appkit/*.m)
APPKIT_OBJ = $(APPKIT_SRC:appkit/%.m=appkit/build/%.o)
APPKIT = frameworks/AppKit.framework/AppKit
APPKIT_HEADERS = appkit/AInternal.h appkit/AAssetCar.h appkit/gtk.h sdk/include/AppKit/AppKit.h $(QUARTZCORE_HEADERS) \
                 appkit/APoppler.h appkit/APDFKit.h sdk/include/PDFKit/PDFKit.h \
                 appkit/ANotify.h sdk/include/AppKit/NSDockTile.h sdk/include/UserNotifications/UserNotifications.h \
                 sdk/include/AppKit/NSCollectionView.h sdk/include/AppKit/NSRulerView.h \
                 appkit/AWayfire.h sdk/include/AppKit/NSEventMonitors.h sdk/include/HIServices/Accessibility.h \
                 sdk/include/Carbon/Carbon.h sdk/include/ScriptingBridge/ScriptingBridge.h \
                 $(wildcard sdk/include/AppKit/*.h) $(wildcard sdk/include/CoreMedia/*.h) \
                 sdk/include/CoreGraphics/CGDisplayStream.h appkit/ACapture.h

# CloudKit: records, zones and subscriptions as plain objects, with no
# iCloud account behind them (cloudkit/CloudKit.m).
CLOUDKIT_SRC = $(wildcard cloudkit/*.m)
CLOUDKIT_OBJ = $(CLOUDKIT_SRC:cloudkit/%.m=cloudkit/build/%.o)
CLOUDKIT = frameworks/CloudKit.framework/CloudKit
CLOUDKIT_HEADERS = sdk/include/CloudKit/CloudKit.h $(FOUNDATION_HEADERS)

# EventKit: events and reminders kept in freemac's own calendar and
# reminders files, with access asked of the user (eventkit/EventKit.m).
EVENTKIT_SRC = $(wildcard eventkit/*.m)
EVENTKIT_OBJ = $(EVENTKIT_SRC:eventkit/%.m=eventkit/build/%.o)
EVENTKIT = frameworks/EventKit.framework/EventKit
EVENTKIT_HEADERS = sdk/include/EventKit/EventKit.h $(FOUNDATION_HEADERS)

# Core Audio (freemac 1.232; the HAL, audio units, audio queues and
# converters 1.234) in one Mac library, which plays and records through
# this system's sound server (libpulse, opened when a program first touches
# the hardware, src/host.c) or a null device. AudioToolbox, AudioUnit and
# CoreMIDI (with no devices, 1.263) are served from it.
COREAUDIO_SRC = $(wildcard coreaudio/*.m)
COREAUDIO_OBJ = $(COREAUDIO_SRC:coreaudio/%.m=coreaudio/build/%.o)
COREAUDIO = frameworks/CoreAudio.framework/CoreAudio
COREAUDIO_HEADERS = coreaudio/CAInternal.h coreaudio/CAPulse.h $(wildcard sdk/include/CoreAudio/*.h) \
                    $(wildcard sdk/include/CoreAudioTypes/*.h) $(wildcard sdk/include/AudioToolbox/*.h) \
                    $(wildcard sdk/include/AudioUnit/*.h) $(FOUNDATION_HEADERS)

# ScreenCaptureKit (freemac 1.238, Ferry 0.62.0): the shareable content,
# filters and streams over AppKit's capture core (appkit/ACapture.h), which
# reads the X server (or, not yet, the Wayland ScreenCast portal).
SCK_SRC = $(wildcard screencapturekit/*.m)
SCK_OBJ = $(SCK_SRC:screencapturekit/%.m=screencapturekit/build/%.o)
SCK = frameworks/ScreenCaptureKit.framework/ScreenCaptureKit
SCK_HEADERS = $(wildcard sdk/include/ScreenCaptureKit/*.h) $(APPKIT_HEADERS) $(COREAUDIO_HEADERS)

# MetalKit (freemac 1.310, Ferry 0.128.0): MTKView, a view that draws with
# Metal into a CAMetalLayer, and MTKTextureLoader (UTM's virtual machine screen).
MTK_SRC = $(wildcard metalkit/*.m)
MTK_OBJ = $(MTK_SRC:metalkit/%.m=metalkit/build/%.o)
MTK = frameworks/MetalKit.framework/MetalKit
MTK_HEADERS = $(wildcard sdk/include/MetalKit/*.h) $(APPKIT_HEADERS)

# Ferry's own Installer (installer/), a Mac app built against the frameworks above.
INSTALLER_SRC = installer/Installer.m installer/IPackage.m
INSTALLER_APP = installer/Installer.app
INSTALLER = $(INSTALLER_APP)/Contents/MacOS/Installer

# The Mac's command-line tools that Mac programs run and this system lacks,
# built as Mac programs against the frameworks above: defaults (freemac 1.343).
DEFAULTS_CMD = commands/build/defaults

# Core Data: models, contexts and stores (SQLite on this system's SQLite,
# binary and in memory).
COREDATA_SRC = $(wildcard coredata/*.m)
COREDATA_OBJ = $(COREDATA_SRC:coredata/%.m=coredata/build/%.o)
COREDATA = frameworks/CoreData.framework/CoreData
COREDATA_HEADERS = coredata/CDInternal.h sdk/include/CoreData/CoreData.h $(FOUNDATION_HEADERS)

# WebKit: web views shown by this system's WebKitGTK, which is opened only
# when a program first makes one (src/host.c), inside AppKit's windows.
WEBKIT_SRC = $(wildcard webkit/*.m)
WEBKIT_OBJ = $(WEBKIT_SRC:webkit/%.m=webkit/build/%.o)
WEBKIT = frameworks/WebKit.framework/WebKit
WEBKIT_HEADERS = webkit/WKInternal.h webkit/WKHost.h $(wildcard sdk/include/WebKit/*.h) $(APPKIT_HEADERS)

# JavaScriptCore: its C API passed to this system's JavaScriptCore, which is
# opened when a program first makes a call (src/host.c), and the
# Objective-C API built on it.
JSC_SRC = $(wildcard javascriptcore/*.m)
JSC_OBJ = $(JSC_SRC:javascriptcore/%.m=javascriptcore/build/%.o)
JSC = frameworks/JavaScriptCore.framework/JavaScriptCore
JSC_HEADERS = javascriptcore/JSCNames.h $(wildcard sdk/include/JavaScriptCore/*.h) $(FOUNDATION_HEADERS)

# The GPU layer (freemac 1.235): IOSurface's shared image buffers; OpenGL,
# whose contexts are made with this system's EGL and whose calls go to this
# system's OpenGL, both opened only when a program first draws with it; and
# Core Video's pixel buffers, display links and texture caches. Core
# Animation (CAOpenGLLayer) and AppKit (NSOpenGLView) show what it draws.
IOSURFACE_SRC = $(wildcard iosurface/*.m)
IOSURFACE_OBJ = $(IOSURFACE_SRC:iosurface/%.m=iosurface/build/%.o)
IOSURFACE = frameworks/IOSurface.framework/IOSurface
OPENGL_SRC = $(wildcard opengl/*.m)
OPENGL_OBJ = $(OPENGL_SRC:opengl/%.m=opengl/build/%.o)
OPENGL = frameworks/OpenGL.framework/OpenGL
COREVIDEO_SRC = $(wildcard corevideo/*.m)
COREVIDEO_OBJ = $(COREVIDEO_SRC:corevideo/%.m=corevideo/build/%.o)
COREVIDEO = frameworks/CoreVideo.framework/CoreVideo
GPU_HEADERS = opengl/GLInternal.h opengl/FerryGL.h $(wildcard sdk/include/OpenGL/*.h) \
              $(wildcard sdk/include/IOSurface/*.h) $(wildcard sdk/include/CoreVideo/*.h) $(GRAPHICS_HEADERS)
QUARTZCORE_HEADERS += $(GPU_HEADERS)
# OpenGL's own headers (<OpenGL/gl.h>, <OpenGL/gl3.h>) are this system's, laid out by the script
SDK_GL = sdk/usr/include/GL
GPU = $(SDK_GL) $(IOSURFACE) $(OPENGL) $(COREVIDEO)

all: ferry $(TBD) $(TBD_ALIASES) $(TWIN_TBD) $(PCSC_TBD) $(OPENAL_TBD) $(VMNET_TBD) $(SDK_LIBXML2) $(SDK_CURL) $(FOUNDATION) $(GRAPHICS) $(GPU) $(QUARTZCORE) $(SECURITY) $(APPKIT) $(INSTALLER) $(DEFAULTS_CMD) $(COREDATA) $(WEBKIT) $(JSC) $(CLOUDKIT) $(EVENTKIT) $(COREAUDIO) $(SCK) $(MTK)

include media/media.mk

ferry: $(OBJ)
	$(CC) $(CFLAGS) -o $@ $(OBJ) $(LDLIBS)

src/%.o: src/%.c src/ferry.h src/ferry_movie.h src/macho.h src/objc/objc-private.h
	$(CC) $(CFLAGS) -c -o $@ $<

# C++ programs (src/cxx.c): this system's libc++, opened when a program links it.
src/cxx.o src/cxx_unwind.o src/cxx_threads.o src/lookup.o src/loader.o src/objc/exception.o: src/cxx.h

# The Cairo, Pango, fontconfig, HarfBuzz, GTK, GdkPixbuf, Poppler, OpenJPEG and libheif calls Ferry's frameworks
# may make: exactly the ones graphics/host.h, appkit/gtk.h and appkit/APoppler.h declare.
src/host_names.h: graphics/host.h appkit/gtk.h appkit/APoppler.h webkit/WKHost.h
	cat $^ | grep -oE '\b((cairo|pango|g|hb|gtk|gdk|poppler|opj|heif)_[a-z0-9_]+|Fc[A-Z][A-Za-z]+)\(' | tr -d '(' | sort -u | sed 's/.*/    "&",/' > $@

src/host.o: src/host_names.h src/webkit_names.h src/jsc_names.h

# The WebKitGTK, libsoup and JavaScriptCore calls Ferry's WebKit may look up by name:
# exactly the ones webkit/WKHost.h declares.
src/webkit_names.h: webkit/WKHost.h
	grep -oE '\b(webkit|jsc|soup)_[a-z0-9_]+\(' $^ | tr -d '(' | sort -u | sed 's/.*/    "&",/' > $@

# The JavaScriptCore calls Ferry's JavaScriptCore may look up by name:
# exactly the ones javascriptcore/JSCNames.h lists.
src/jsc_names.h: javascriptcore/JSCNames.h
	grep -oE '[XW]\(JS[A-Za-z0-9]+\)' $^ | sed 's/[XW](\(.*\))/    "\1",/' > $@

src/objc/%.o: src/objc/%.S
	$(CC) -c -o $@ $<

src/goerrno_call.o: src/goerrno.S
	$(CC) -c -o $@ $<

sdk/lib/libSystem.tbd: ferry sdk/gen-tbd.sh
	mkdir -p sdk/lib
	sdk/gen-tbd.sh ./ferry libSystem > $@
$(TBD_ALIASES): sdk/lib/libSystem.tbd
	ln -sf libSystem.tbd $@
sdk/lib/libiconv.tbd: ferry sdk/gen-tbd.sh
	@mkdir -p sdk/lib
	sdk/gen-tbd.sh ./ferry libiconv > $@
sdk/lib/libcompression.tbd: ferry sdk/gen-tbd.sh
	@mkdir -p sdk/lib
	sdk/gen-tbd.sh ./ferry libcompression > $@

sdk/lib/libz.tbd: sdk/gen-twin-tbd.sh
	@mkdir -p sdk/lib
	sdk/gen-twin-tbd.sh /usr/lib/libz.1.dylib libz.so.1 > $@
sdk/lib/libbz2.tbd: sdk/gen-twin-tbd.sh
	@mkdir -p sdk/lib
	sdk/gen-twin-tbd.sh /usr/lib/libbz2.1.0.dylib libbz2.so.1.0 > $@
sdk/lib/liblzma.tbd: sdk/gen-twin-tbd.sh
	@mkdir -p sdk/lib
	sdk/gen-twin-tbd.sh /usr/lib/liblzma.5.dylib liblzma.so.5 > $@
sdk/lib/libxml2.tbd: sdk/gen-twin-tbd.sh
	@mkdir -p sdk/lib
	sdk/gen-twin-tbd.sh /usr/lib/libxml2.2.dylib libxml2.so.2 > $@
# libxml2's headers where a Mac's SDK has them (this system's copy, as the
# library is), for $(SDKROOT)/usr/include/libxml2.
$(SDK_LIBXML2): sdk/gen-libxml2-headers.sh
	sdk/gen-libxml2-headers.sh $@
sdk/lib/libsqlite3.tbd: sdk/gen-twin-tbd.sh
	@mkdir -p sdk/lib
	sdk/gen-twin-tbd.sh /usr/lib/libsqlite3.dylib libsqlite3.so.0 > $@
sdk/lib/libicucore.tbd: sdk/gen-twin-tbd.sh
	@mkdir -p sdk/lib
	sdk/gen-twin-tbd.sh /usr/lib/libicucore.A.dylib icu > $@
# libcurl, for OBS (freemac 1.232), and its headers where a Mac's SDK has them
sdk/lib/libcurl.tbd: sdk/gen-twin-tbd.sh
	@mkdir -p sdk/lib
	sdk/gen-twin-tbd.sh /usr/lib/libcurl.4.dylib libcurl.so.4 > $@
$(OPENAL_TBD): sdk/gen-twin-tbd.sh
	@mkdir -p frameworks/OpenAL.framework
	sdk/gen-twin-tbd.sh /System/Library/Frameworks/OpenAL.framework/Versions/A/OpenAL libopenal.so.1 > $@
# libpcap, for Wireshark (freemac 1.440)
sdk/lib/libpcap.tbd: sdk/gen-twin-tbd.sh
	@mkdir -p sdk/lib
	sdk/gen-twin-tbd.sh /usr/lib/libpcap.A.dylib libpcap.so.0.8 > $@
# libxslt and libexslt, for Inkscape (freemac 1.443)
sdk/lib/libxslt.tbd: sdk/gen-twin-tbd.sh
	@mkdir -p sdk/lib
	sdk/gen-twin-tbd.sh /usr/lib/libxslt.1.dylib libxslt.so.1 > $@
sdk/lib/libexslt.tbd: sdk/gen-twin-tbd.sh
	@mkdir -p sdk/lib
	sdk/gen-twin-tbd.sh /usr/lib/libexslt.0.dylib libexslt.so.0 > $@
$(PCSC_TBD): src/pcsc.c
	@mkdir -p frameworks/PCSC.framework
	{ printf -- "--- !tapi-tbd\ntbd-version:     4\ntargets:         [ x86_64-macos ]\n"; \
	  printf "install-name:    '/System/Library/Frameworks/PCSC.framework/Versions/A/PCSC'\n"; \
	  printf "exports:\n  - targets:     [ x86_64-macos ]\n    symbols:     [ "; \
	  sed -n 's/^    {"\([A-Za-z0-9_]*\)", .*/\1/p' src/pcsc.c | sed "s/.*/'_&'/" | paste -sd, -; \
	  printf " ]\n...\n"; } > $@
$(VMNET_TBD): src/vmnet.c
	@mkdir -p frameworks/vmnet.framework
	{ printf -- "--- !tapi-tbd\ntbd-version:     4\ntargets:         [ x86_64-macos ]\n"; \
	  printf "install-name:    '/System/Library/Frameworks/vmnet.framework/Versions/A/vmnet'\n"; \
	  printf "exports:\n  - targets:     [ x86_64-macos ]\n    symbols:     [ "; \
	  sed -n 's/^    {"\([A-Za-z0-9_]*\)", .*/\1/p' src/vmnet.c | sed "s/.*/'_&'/" | paste -sd, -; \
	  printf " ]\n...\n"; } > $@
$(SDK_CURL): sdk/gen-curl-headers.sh
	sdk/gen-curl-headers.sh $@

# A Mac's libc++ and libc++abi, served by this system's LLVM libc++ (empty
# when it isn't installed: C++ programs can't be built then).
sdk/lib/libc++.tbd: sdk/gen-cxx-tbd.sh
	@mkdir -p sdk/lib
	sdk/gen-cxx-tbd.sh libc++ > $@
sdk/lib/libc++abi.tbd: sdk/gen-cxx-tbd.sh
	@mkdir -p sdk/lib
	sdk/gen-cxx-tbd.sh libc++abi > $@

sdk/lib/libobjc.tbd: ferry sdk/gen-tbd.sh
	mkdir -p sdk/lib
	sdk/gen-tbd.sh ./ferry libobjc > $@

foundation/build/%.o: foundation/%.m $(FOUNDATION_HEADERS) sdk/ferry-cc
	@mkdir -p foundation/build
	sdk/ferry-cc $(OBJCFLAGS) -c -o $@ $<

$(FOUNDATION): $(FOUNDATION_OBJ) $(TBD)
	@mkdir -p frameworks/Foundation.framework
	sdk/ferry-cc -dynamiclib -install_name /System/Library/Frameworks/Foundation.framework/Versions/C/Foundation \
	    -o $@ $(FOUNDATION_OBJ) -lobjc
	@mkdir -p frameworks/CoreFoundation.framework
	sdk/gen-cf-tbd.sh $@ > frameworks/CoreFoundation.framework/CoreFoundation.tbd
	@mkdir -p frameworks/SystemConfiguration.framework
	sdk/gen-alias-tbd.sh SystemConfiguration $@ > frameworks/SystemConfiguration.framework/SystemConfiguration.tbd
	@mkdir -p frameworks/CoreServices.framework
	sdk/gen-alias-tbd.sh CoreServices $@ > frameworks/CoreServices.framework/CoreServices.tbd
	@mkdir -p frameworks/ServiceManagement.framework
	sdk/gen-alias-tbd.sh ServiceManagement $@ > frameworks/ServiceManagement.framework/ServiceManagement.tbd
	@mkdir -p frameworks/NetFS.framework
	sdk/gen-alias-tbd.sh NetFS $@ > frameworks/NetFS.framework/NetFS.tbd
	@mkdir -p frameworks/CFNetwork.framework
	sdk/gen-alias-tbd.sh CFNetwork $@ > frameworks/CFNetwork.framework/CFNetwork.tbd
	@mkdir -p frameworks/IOKit.framework
	sdk/gen-alias-tbd.sh IOKit $@ > frameworks/IOKit.framework/IOKit.tbd
	@mkdir -p frameworks/ForceFeedback.framework
	sdk/gen-alias-tbd.sh ForceFeedback $@ > frameworks/ForceFeedback.framework/ForceFeedback.tbd
	@mkdir -p frameworks/UniformTypeIdentifiers.framework
	sdk/gen-alias-tbd.sh UniformTypeIdentifiers $@ > frameworks/UniformTypeIdentifiers.framework/UniformTypeIdentifiers.tbd
	@mkdir -p frameworks/ExceptionHandling.framework
	sdk/gen-alias-tbd.sh ExceptionHandling $@ > frameworks/ExceptionHandling.framework/ExceptionHandling.tbd

$(HOST_TBD): ferry sdk/gen-tbd.sh
	@mkdir -p graphics/build
	sdk/gen-tbd.sh ./ferry libFerryHost > $@

graphics/build/%.o: graphics/%.m $(GRAPHICS_HEADERS) sdk/ferry-cc
	@mkdir -p graphics/build
	sdk/ferry-cc $(OBJCFLAGS) -fblocks -c -o $@ $<

$(GRAPHICS): $(GRAPHICS_OBJ) $(FOUNDATION) $(HOST_TBD)
	@mkdir -p frameworks/CoreGraphics.framework
	sdk/ferry-cc -dynamiclib -install_name /System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics \
	    -o $@ $(GRAPHICS_OBJ) -framework Foundation $(HOST_TBD)
	@mkdir -p frameworks/CoreText.framework frameworks/ApplicationServices.framework frameworks/ImageIO.framework
	sdk/gen-alias-tbd.sh CoreText $@ > frameworks/CoreText.framework/CoreText.tbd
	sdk/gen-alias-tbd.sh ImageIO $@ > frameworks/ImageIO.framework/ImageIO.tbd
	sdk/gen-alias-tbd.sh ApplicationServices $@ > frameworks/ApplicationServices.framework/ApplicationServices.tbd

quartzcore/build/%.o: quartzcore/%.m $(QUARTZCORE_HEADERS) sdk/ferry-cc
	@mkdir -p quartzcore/build
	sdk/ferry-cc $(OBJCFLAGS) -fblocks -c -o $@ $<

$(QUARTZCORE): $(QUARTZCORE_OBJ) $(GRAPHICS) $(OPENGL) $(COREVIDEO)
	@mkdir -p frameworks/QuartzCore.framework
	sdk/ferry-cc -dynamiclib -install_name /System/Library/Frameworks/QuartzCore.framework/Versions/A/QuartzCore \
	    -o $@ $(QUARTZCORE_OBJ) -framework Foundation -framework CoreGraphics \
	    -framework OpenGL -framework CoreVideo

iosurface/build/%.o: iosurface/%.m $(GPU_HEADERS) sdk/ferry-cc
	@mkdir -p iosurface/build
	sdk/ferry-cc $(OBJCFLAGS) -fblocks -c -o $@ $<

$(IOSURFACE): $(IOSURFACE_OBJ) $(FOUNDATION)
	@mkdir -p frameworks/IOSurface.framework
	sdk/ferry-cc -dynamiclib -install_name /System/Library/Frameworks/IOSurface.framework/Versions/A/IOSurface \
	    -o $@ $(IOSURFACE_OBJ) -framework Foundation

opengl/build/%.o: opengl/%.m $(GPU_HEADERS) sdk/ferry-cc
	@mkdir -p opengl/build
	sdk/ferry-cc $(OBJCFLAGS) -fblocks -c -o $@ $<
opengl/build/GLForward.o: opengl/GLNames.h

$(OPENGL): $(OPENGL_OBJ) $(IOSURFACE)
	@mkdir -p frameworks/OpenGL.framework
	sdk/ferry-cc -dynamiclib -install_name /System/Library/Frameworks/OpenGL.framework/Versions/A/OpenGL \
	    -o $@ $(OPENGL_OBJ) -framework Foundation -framework IOSurface
	@mkdir -p frameworks/GLUT.framework
	sdk/gen-alias-tbd.sh GLUT $@ > frameworks/GLUT.framework/GLUT.tbd

corevideo/build/%.o: corevideo/%.m $(GPU_HEADERS) sdk/ferry-cc
	@mkdir -p corevideo/build
	sdk/ferry-cc $(OBJCFLAGS) -fblocks -c -o $@ $<

$(COREVIDEO): $(COREVIDEO_OBJ) $(OPENGL) $(GRAPHICS)
	@mkdir -p frameworks/CoreVideo.framework
	sdk/ferry-cc -dynamiclib -install_name /System/Library/Frameworks/CoreVideo.framework/Versions/A/CoreVideo \
	    -o $@ $(COREVIDEO_OBJ) -framework Foundation -framework CoreGraphics -framework IOSurface -framework OpenGL

$(SDK_GL): sdk/gen-opengl-headers.sh
	sdk/gen-opengl-headers.sh sdk/usr/include

security/build/%.o: security/%.m $(SECURITY_HEADERS) sdk/ferry-cc
	@mkdir -p security/build
	sdk/ferry-cc $(OBJCFLAGS) -fblocks -c -o $@ $<

$(SECURITY): $(SECURITY_OBJ) $(FOUNDATION)
	@mkdir -p frameworks/Security.framework
	sdk/ferry-cc -dynamiclib -install_name /System/Library/Frameworks/Security.framework/Versions/A/Security \
	    -o $@ $(SECURITY_OBJ) -framework Foundation
	@mkdir -p frameworks/LocalAuthentication.framework
	sdk/gen-alias-tbd.sh LocalAuthentication $@ > frameworks/LocalAuthentication.framework/LocalAuthentication.tbd

appkit/build/%.o: appkit/%.m $(APPKIT_HEADERS) sdk/ferry-cc
	@mkdir -p appkit/build
	sdk/ferry-cc $(OBJCFLAGS) -fblocks -c -o $@ $<

$(APPKIT): $(APPKIT_OBJ) $(GRAPHICS) $(QUARTZCORE) $(OPENGL) $(COREVIDEO) $(IOSURFACE) $(HOST_TBD)
	@mkdir -p frameworks/AppKit.framework frameworks/Cocoa.framework
	sdk/ferry-cc -dynamiclib -install_name /System/Library/Frameworks/AppKit.framework/Versions/C/AppKit \
	    -o $@ $(APPKIT_OBJ) -framework Foundation -framework CoreGraphics -framework QuartzCore -framework OpenGL \
	    -framework CoreVideo -framework IOSurface -lcompression $(HOST_TBD)
	sdk/gen-alias-tbd.sh Cocoa $@ $(FOUNDATION) $(GRAPHICS) > frameworks/Cocoa.framework/Cocoa.tbd
	@mkdir -p frameworks/Carbon.framework
	sdk/gen-alias-tbd.sh Carbon $@ $(FOUNDATION) > frameworks/Carbon.framework/Carbon.tbd
	@mkdir -p frameworks/AVFoundation.framework
	sdk/gen-alias-tbd.sh AVFoundation $@ > frameworks/AVFoundation.framework/AVFoundation.tbd
	@mkdir -p frameworks/UserNotifications.framework
	sdk/gen-alias-tbd.sh UserNotifications $@ > frameworks/UserNotifications.framework/UserNotifications.tbd
	@mkdir -p frameworks/ScriptingBridge.framework
	sdk/gen-alias-tbd.sh ScriptingBridge $@ > frameworks/ScriptingBridge.framework/ScriptingBridge.tbd
	@mkdir -p frameworks/Quartz.framework frameworks/QuickLook.framework
	sdk/gen-alias-tbd.sh Quartz $@ > frameworks/Quartz.framework/Quartz.tbd
	@mkdir -p frameworks/PDFKit.framework
	sdk/gen-alias-tbd.sh PDFKit $@ > frameworks/PDFKit.framework/PDFKit.tbd
	sdk/gen-alias-tbd.sh QuickLook $@ > frameworks/QuickLook.framework/QuickLook.tbd
	@mkdir -p frameworks/QuickLookUI.framework frameworks/ExtensionKit.framework
	sdk/gen-alias-tbd.sh QuickLookUI $@ > frameworks/QuickLookUI.framework/QuickLookUI.tbd
	sdk/gen-alias-tbd.sh ExtensionKit $@ > frameworks/ExtensionKit.framework/ExtensionKit.tbd
	@mkdir -p frameworks/CoreImage.framework
	sdk/gen-alias-tbd.sh CoreImage $@ > frameworks/CoreImage.framework/CoreImage.tbd
	@mkdir -p frameworks/MediaPlayer.framework frameworks/CoreMedia.framework frameworks/CoreMediaIO.framework frameworks/AddressBook.framework frameworks/VideoToolbox.framework frameworks/PIP.framework
	sdk/gen-alias-tbd.sh MediaPlayer $@ > frameworks/MediaPlayer.framework/MediaPlayer.tbd
	sdk/gen-alias-tbd.sh CoreMedia $@ > frameworks/CoreMedia.framework/CoreMedia.tbd
	sdk/gen-alias-tbd.sh CoreMediaIO $@ > frameworks/CoreMediaIO.framework/CoreMediaIO.tbd
	sdk/gen-alias-tbd.sh AddressBook $@ > frameworks/AddressBook.framework/AddressBook.tbd
	sdk/gen-alias-tbd.sh VideoToolbox $@ > frameworks/VideoToolbox.framework/VideoToolbox.tbd
	sdk/gen-alias-tbd.sh PIP $@ > frameworks/PIP.framework/PIP.tbd
	@mkdir -p frameworks/ImageCaptureCore.framework frameworks/TWAIN.framework
	sdk/gen-alias-tbd.sh ImageCaptureCore $@ > frameworks/ImageCaptureCore.framework/ImageCaptureCore.tbd
	sdk/gen-alias-tbd.sh TWAIN $@ > frameworks/TWAIN.framework/TWAIN.tbd
	@mkdir -p frameworks/JavaRuntimeSupport.framework
	sdk/gen-alias-tbd.sh JavaRuntimeSupport $@ > frameworks/JavaRuntimeSupport.framework/JavaRuntimeSupport.tbd
	# Quartz window and event services live in AppKit's file (CGServices.m),
	# so ApplicationServices offers them too
	sdk/gen-alias-tbd.sh ApplicationServices $(GRAPHICS) $@ $(FOUNDATION) > frameworks/ApplicationServices.framework/ApplicationServices.tbd

$(INSTALLER): $(INSTALLER_SRC) installer/IPackage.h installer/Info.plist $(APPKIT) $(TWIN_TBD)
	@mkdir -p $(INSTALLER_APP)/Contents/MacOS
	cp installer/Info.plist $(INSTALLER_APP)/Contents/Info.plist
	sdk/ferry-cc $(OBJCFLAGS) -fblocks -o $@ $(INSTALLER_SRC) -framework Cocoa -lz -llzma -lbz2

$(DEFAULTS_CMD): commands/defaults.m $(FOUNDATION) $(TWIN_TBD)
	@mkdir -p commands/build
	sdk/ferry-cc $(OBJCFLAGS) -o $@ commands/defaults.m -framework Foundation

coredata/build/%.o: coredata/%.m $(COREDATA_HEADERS) sdk/ferry-cc
	@mkdir -p coredata/build
	sdk/ferry-cc $(OBJCFLAGS) -fblocks -c -o $@ $<

$(COREDATA): $(COREDATA_OBJ) $(FOUNDATION) $(TWIN_TBD)
	@mkdir -p frameworks/CoreData.framework
	sdk/ferry-cc -dynamiclib -install_name /System/Library/Frameworks/CoreData.framework/Versions/A/CoreData \
	    -o $@ $(COREDATA_OBJ) -framework Foundation -lsqlite3

webkit/build/%.o: webkit/%.m $(WEBKIT_HEADERS) sdk/ferry-cc
	@mkdir -p webkit/build
	sdk/ferry-cc $(OBJCFLAGS) -fblocks -c -o $@ $<

$(WEBKIT): $(WEBKIT_OBJ) $(APPKIT) $(HOST_TBD)
	@mkdir -p frameworks/WebKit.framework
	sdk/ferry-cc -dynamiclib -install_name /System/Library/Frameworks/WebKit.framework/Versions/A/WebKit \
	    -o $@ $(WEBKIT_OBJ) -framework Foundation -framework CoreGraphics -framework AppKit $(HOST_TBD)

javascriptcore/build/%.o: javascriptcore/%.m $(JSC_HEADERS) sdk/ferry-cc
	@mkdir -p javascriptcore/build
	sdk/ferry-cc $(OBJCFLAGS) -fblocks -c -o $@ $<

$(JSC): $(JSC_OBJ) $(FOUNDATION) $(GRAPHICS)
	@mkdir -p frameworks/JavaScriptCore.framework
	sdk/ferry-cc -dynamiclib -install_name /System/Library/Frameworks/JavaScriptCore.framework/Versions/A/JavaScriptCore \
	    -o $@ $(JSC_OBJ) -framework Foundation -framework CoreGraphics

cloudkit/build/%.o: cloudkit/%.m $(CLOUDKIT_HEADERS) sdk/ferry-cc
	@mkdir -p cloudkit/build
	sdk/ferry-cc $(OBJCFLAGS) -fblocks -c -o $@ $<

$(CLOUDKIT): $(CLOUDKIT_OBJ) $(FOUNDATION)
	@mkdir -p frameworks/CloudKit.framework
	sdk/ferry-cc -dynamiclib -install_name /System/Library/Frameworks/CloudKit.framework/Versions/A/CloudKit \
	    -o $@ $(CLOUDKIT_OBJ) -framework Foundation

eventkit/build/%.o: eventkit/%.m $(EVENTKIT_HEADERS) sdk/ferry-cc
	@mkdir -p eventkit/build
	sdk/ferry-cc $(OBJCFLAGS) -fobjc-arc -fblocks -c -o $@ $<

$(EVENTKIT): $(EVENTKIT_OBJ) $(FOUNDATION) $(GRAPHICS)
	@mkdir -p frameworks/EventKit.framework
	sdk/ferry-cc -dynamiclib -install_name /System/Library/Frameworks/EventKit.framework/Versions/A/EventKit \
	    -o $@ $(EVENTKIT_OBJ) -framework Foundation -framework CoreGraphics

coreaudio/build/%.o: coreaudio/%.m $(COREAUDIO_HEADERS) sdk/ferry-cc
	@mkdir -p coreaudio/build
	sdk/ferry-cc $(OBJCFLAGS) -fblocks -c -o $@ $<

$(COREAUDIO): $(COREAUDIO_OBJ) $(FOUNDATION)
	@mkdir -p frameworks/CoreAudio.framework frameworks/AudioToolbox.framework frameworks/AudioUnit.framework frameworks/CoreMIDI.framework
	sdk/ferry-cc -dynamiclib -install_name /System/Library/Frameworks/CoreAudio.framework/Versions/A/CoreAudio \
	    -o $@ $(COREAUDIO_OBJ) -framework Foundation
	sdk/gen-alias-tbd.sh AudioToolbox $@ > frameworks/AudioToolbox.framework/AudioToolbox.tbd
	sdk/gen-alias-tbd.sh AudioUnit $@ > frameworks/AudioUnit.framework/AudioUnit.tbd
	sdk/gen-alias-tbd.sh CoreMIDI $@ > frameworks/CoreMIDI.framework/CoreMIDI.tbd

screencapturekit/build/%.o: screencapturekit/%.m $(SCK_HEADERS) sdk/ferry-cc
	@mkdir -p screencapturekit/build
	sdk/ferry-cc $(OBJCFLAGS) -fblocks -c -o $@ $<

$(SCK): $(SCK_OBJ) $(APPKIT) $(COREAUDIO)
	@mkdir -p frameworks/ScreenCaptureKit.framework
	sdk/ferry-cc -dynamiclib -install_name /System/Library/Frameworks/ScreenCaptureKit.framework/Versions/A/ScreenCaptureKit \
	    -o $@ $(SCK_OBJ) -framework Foundation -framework CoreGraphics -framework CoreVideo -framework IOSurface \
	    -framework AppKit -framework CoreAudio

metalkit/build/%.o: metalkit/%.m $(MTK_HEADERS) sdk/ferry-cc
	@mkdir -p metalkit/build
	sdk/ferry-cc $(OBJCFLAGS) -fblocks -c -o $@ $<

$(MTK): $(MTK_OBJ) $(APPKIT) $(QUARTZCORE)
	@mkdir -p frameworks/MetalKit.framework
	sdk/ferry-cc -dynamiclib -install_name /System/Library/Frameworks/MetalKit.framework/Versions/A/MetalKit \
	    -o $@ $(MTK_OBJ) -framework Foundation -framework CoreGraphics -framework ImageIO -framework QuartzCore \
	    -framework Metal -framework AppKit

check: all
	./tests/run.sh

install: install-metal ferry $(TBD) $(TBD_ALIASES) $(TWIN_TBD) $(SDK_LIBXML2) $(SDK_CURL) $(FOUNDATION) $(GRAPHICS) $(GPU) $(QUARTZCORE) $(SECURITY) $(APPKIT) $(INSTALLER) $(DEFAULTS_CMD) $(COREDATA) $(WEBKIT) $(JSC) $(CLOUDKIT) $(EVENTKIT) $(COREAUDIO) $(MEDIA) $(SCK) $(MTK)
	install -Dm755 $(DEFAULTS_CMD) $(DESTDIR)$(PREFIX)/lib/ferry/commands/defaults
	install -Dm755 $(INSTALLER) $(DESTDIR)$(PREFIX)/lib/ferry/Installer.app/Contents/MacOS/Installer
	install -Dm644 $(INSTALLER_APP)/Contents/Info.plist $(DESTDIR)$(PREFIX)/lib/ferry/Installer.app/Contents/Info.plist
	install -Dm644 packaging/ferry-installer.desktop $(DESTDIR)$(PREFIX)/share/applications/ferry-installer.desktop
	install -Dm755 ferry $(DESTDIR)$(PREFIX)/bin/ferry
	install -Dm755 sdk/ferry-cc $(DESTDIR)$(PREFIX)/bin/ferry-cc
	install -Dm755 sdk/ferry-ibtool $(DESTDIR)$(PREFIX)/bin/ferry-ibtool
	install -Dm755 sdk/ferry-actool $(DESTDIR)$(PREFIX)/bin/ferry-actool
	install -d $(DESTDIR)$(PREFIX)/share/ferry/sdk
	cp -r sdk/include sdk/lib sdk/usr $(DESTDIR)$(PREFIX)/share/ferry/sdk/
	install -Dm755 $(FOUNDATION) $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/Foundation.framework/Foundation
	install -Dm644 frameworks/CoreFoundation.framework/CoreFoundation.tbd \
	    $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/CoreFoundation.framework/CoreFoundation.tbd
	install -Dm755 $(GRAPHICS) $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/CoreGraphics.framework/CoreGraphics
	install -Dm755 $(QUARTZCORE) $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/QuartzCore.framework/QuartzCore
	install -Dm755 $(SECURITY) $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/Security.framework/Security
	install -Dm755 $(APPKIT) $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/AppKit.framework/AppKit
	for f in CoreText ApplicationServices ImageIO Cocoa SystemConfiguration Carbon CoreServices CFNetwork ServiceManagement NetFS IOKit ForceFeedback AVFoundation UserNotifications ScriptingBridge Quartz PDFKit QuickLook QuickLookUI ExtensionKit UniformTypeIdentifiers CoreImage MediaPlayer CoreMedia CoreMediaIO AddressBook VideoToolbox PIP LocalAuthentication ImageCaptureCore TWAIN GLUT; do \
	    install -Dm644 frameworks/$$f.framework/$$f.tbd $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/$$f.framework/$$f.tbd; \
	done
	install -Dm644 binfmt/ferry.conf $(DESTDIR)$(PREFIX)/lib/binfmt.d/ferry.conf
	install -Dm755 $(COREDATA) $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/CoreData.framework/CoreData
	install -Dm755 $(WEBKIT) $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/WebKit.framework/WebKit
	install -Dm755 $(JSC) $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/JavaScriptCore.framework/JavaScriptCore
	install -Dm755 $(CLOUDKIT) $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/CloudKit.framework/CloudKit
	for f in $(MEDIA_FW); do install -Dm755 frameworks/$$f.framework/$$f $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/$$f.framework/$$f; done
	install -Dm755 $(EVENTKIT) $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/EventKit.framework/EventKit
	install -Dm755 $(COREAUDIO) $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/CoreAudio.framework/CoreAudio
	install -Dm644 $(PCSC_TBD) $(DESTDIR)$(PREFIX)/lib/ferry/$(PCSC_TBD)
	install -Dm644 $(OPENAL_TBD) $(DESTDIR)$(PREFIX)/lib/ferry/$(OPENAL_TBD)
	install -Dm644 $(VMNET_TBD) $(DESTDIR)$(PREFIX)/lib/ferry/$(VMNET_TBD)
	for f in AudioToolbox AudioUnit CoreMIDI; do \
	    install -Dm644 frameworks/$$f.framework/$$f.tbd $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/$$f.framework/$$f.tbd; \
	done
	install -Dm755 $(IOSURFACE) $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/IOSurface.framework/IOSurface
	install -Dm755 $(OPENGL) $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/OpenGL.framework/OpenGL
	install -Dm755 $(COREVIDEO) $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/CoreVideo.framework/CoreVideo
	install -Dm755 $(SCK) $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/ScreenCaptureKit.framework/ScreenCaptureKit
	install -Dm755 $(MTK) $(DESTDIR)$(PREFIX)/lib/ferry/frameworks/MetalKit.framework/MetalKit

clean:
	rm -f ferry $(OBJ) $(TBD) $(TBD_ALIASES) src/host_names.h src/webkit_names.h src/jsc_names.h
	rm -rf sdk/usr
	rm -rf tests/build foundation/build graphics/build quartzcore/build security/build appkit/build frameworks \
	    installer/Installer.app commands/build coredata/build webkit/build javascriptcore/build cloudkit/build eventkit/build coreaudio/build \
	    iosurface/build opengl/build corevideo/build media/build metal/build screencapturekit/build metalkit/build

.PHONY: all check install clean
