#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
#   swift/build-modules.sh [TOOLCHAIN]
#
# Builds Ferry's own Swift modules (freemac 1.227), after
# swift/build-runtime.sh has built Swift's runtime and standard library:
#
#   the overlays, which give the Objective-C frameworks the Swift side that
#   Swift code expects of them (swift/overlays/NAME/*.swift):
#       ObjectiveC     BOOL as Bool, selectors, NSObject's == and hashing
#       CoreGraphics   CGFloat and the geometry helpers
#       Foundation     String, Array, Dictionary and Set to and from their
#                      NS classes, Error and NSError, and the rest
#       AppKit         what AppKit's Swift side adds
#       Network        the path monitor's Swift side (NWPathMonitor)
#       UniformTypeIdentifiers  UTType as a Swift value
#       CoreMedia      CMTime and CMTimeRange's Swift side
#   DeveloperToolsSupport  the names of an asset catalog's images and colours
#   CryptoKit         the hash functions (swift/CryptoKit), on CommonCrypto
#   CoreTransferable  what a value is when dragged, copied or exported
#   Symbols           the effects a symbol image can show
#   StoreKit          the App Store's products, none found here
#   _StoreKit_SwiftUI StoreKit's views and the tasks that load products
#   SwiftUI           Ferry's own SwiftUI, drawn with AppKit (swift/SwiftUI)
#
# Each goes into the "swift" folder of Ferry's frameworks, as Swift's own
# libraries do on a Mac: /usr/lib/swift/libswiftNAME.dylib there, and its
# module in usr/lib/swift/macosx/NAME.swiftmodule for ferry-swiftc.
#
# The toolchain is the swift.org one build-runtime.sh used: the folder
# given, FERRY_SWIFT_TOOLCHAIN, or swift-frontend on PATH.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
top=$(dirname "$here")
dest=${FERRY_FRAMEWORKS:-$top/frameworks}/swift
res=$dest/usr/lib/swift
build=${FERRY_SWIFT_BUILD:-$here/build}/modules
sdk=$top/sdk
tc=${1:-${FERRY_SWIFT_TOOLCHAIN:-}}
if [ -n "$tc" ]; then frontend=$tc/usr/bin/swift-frontend
else frontend=$(command -v swift-frontend 2>/dev/null || true)
fi
[ -n "$frontend" ] && [ -x "$frontend" ] || { echo "build-modules: no Swift toolchain" >&2; exit 1; }
[ -f "$dest/libswiftCore.dylib" ] || { echo "build-modules: build Swift's runtime first (swift/build-runtime.sh)" >&2; exit 1; }
mkdir -p "$build"
# clang's modules of the SDK's headers, for this module map and these API notes
cache=$build/module-cache-$(cat "$sdk/include/module.modulemap" "$sdk"/include/*.apinotes | cksum | cut -d' ' -f1)

# module NAME LINK-FLAGS SOURCES...: compile one module and link its library,
# unless it is newer than its sources and the modules before it.
stamp=$build/.none
modflags=
# A module's aliases.txt (freemac 1.288) gives some of its names a second
# name, as a Mac's library has them: "NAME OTHER-NAME" a line, the names
# mangled. A Mac's SwiftUI declares some members of its types in another
# module than the type's own, which their names say.
deps= aliases=
aliases_of() {
    deps= aliases=
    [ -f "$1" ] || return 0
    deps=$1
    while read -r from to; do
        case $from in ''|'#'*) continue ;; esac
        aliases="$aliases -Wl,-alias,_$from,_$to"
    done < "$1"
}
# Swift's concurrency library, when build-runtime.sh has built it, is
# imported by itself, as on a Mac; the modules are rebuilt when it is new.
noconc=-disable-implicit-concurrency-module-import
if [ -f "$res/macosx/_Concurrency.swiftmodule/x86_64-apple-macos.swiftmodule" ]; then
    noconc= stamp=$dest/libswift_Concurrency.dylib
fi
module() {
    name=$1 link=$2
    shift 2
    mod=$res/macosx/$name.swiftmodule
    lib=$dest/libswift$name.dylib
    if [ -f "$lib" ] && { [ ! -e "$stamp" ] || [ "$lib" -nt "$stamp" ]; } && [ -z "$(find "$@" $deps -newer "$lib" | head -1)" ] &&
       [ -z "$(find "$sdk/include" -newer "$lib" \( -name '*.h' -o -name '*.modulemap' -o -name '*.apinotes' \) | head -1)" ]; then
        stamp=$lib
        return 0
    fi
    echo "build-modules: $name"
    mkdir -p "$mod"
    # shellcheck disable=SC2086
    "$frontend" -frontend -c "$@" -module-name "$name" -module-link-name "swift$name" -parse-as-library \
        -target x86_64-apple-macosx11.0 -resource-dir "$res" -sdk "$sdk" -O -enable-objc-interop \
        -swift-version 5 -Xcc -nostdlibinc -Xcc -isystem -Xcc "$sdk/include" \
        -Xcc -fmodules-validate-system-headers -I "$res/macosx" \
        -module-cache-path "$cache" -runtime-compatibility-version none \
        $noconc $plugins $modflags -disable-implicit-string-processing-module-import \
        -disable-autolinking-runtime-compatibility-dynamic-replacements \
        -disable-autolinking-runtime-compatibility-concurrency \
        -enable-library-evolution -autolink-force-load -emit-module-path "$mod/x86_64-apple-macos.swiftmodule" \
        -emit-module-interface-path "$mod/x86_64-apple-macos.swiftinterface" \
        -o "$build/$name.o"
    # shellcheck disable=SC2086
    "$sdk/ferry-cc" -dynamiclib -install_name "/usr/lib/swift/libswift$name.dylib" -o "$lib" "$build/$name.o" \
        -L"$dest" -F"${FERRY_FRAMEWORKS:-$top/frameworks}" -lobjc $link $aliases 2>&1 | grep -v 'which is newer than target minimum' || true
    [ -f "$lib" ] && [ "$lib" -nt "$build/$name.o" ] || { echo "build-modules: $name didn't link" >&2; exit 1; }
    stamp=$lib
}

# SwiftUI declares #Preview, whose plugin (sdk/ferry-swift-macros) the
# compiler looks for when it reads the declaration
plugins=
if [ -x "$sdk/ferry-swift-macros" ] && command -v python3 > /dev/null 2>&1; then
    plugins="-load-plugin-executable $sdk/ferry-swift-macros#FerrySwiftMacros"
fi

o=$here/overlays
module ObjectiveC "-lswiftCore" "$o"/ObjectiveC/*.swift
module CoreFoundation "-lswiftCore -framework CoreFoundation" "$o"/CoreFoundation/*.swift
module CoreGraphics "-lswiftCore -framework CoreGraphics" "$o"/CoreGraphics/*.swift
# Combine comes before Dispatch and Foundation, which extend it, as on a Mac
if [ -d "$here/Combine" ]; then
    module Combine "-lswiftCore -lswiftDarwin" "$here"/Combine/*.swift
fi
module Dispatch "-lswiftCore -lswiftObjectiveC -lswiftCombine" "$o"/Dispatch/*.swift
if [ -d "$o/Foundation" ] && [ -n "$(ls "$o/Foundation")" ]; then
    # Predicate (freemac 1.282) is swift-foundation's, which marks its
    # availability with macros of its own; it is macOS 14's
    for v in 0.1 0.2 0.3 0.4 6.0.2; do
        printf -- '-define-availability "FoundationPredicate %s:macOS 14"\n' "$v"
        printf -- '-define-availability "FoundationPreview %s:macOS 13.3"\n' "$v"
        printf -- '-define-availability "FoundationPredicateRegex %s:macOS 15"\n' "$v"
    done > "$build/foundation-availability.rsp"
    modflags="@$build/foundation-availability.rsp -package-name Foundation -target x86_64-apple-macosx13.3"
    module Foundation "-lswiftCore -lswiftDispatch -lswiftCombine -lswift_StringProcessing -framework Foundation" "$o"/Foundation/*.swift "$o"/Foundation/Predicate/*.swift
    modflags=
fi
# DeveloperToolsSupport (freemac 1.286): the names Xcode gives an asset
# catalog's images and colours, which AppKit and SwiftUI turn into either
module DeveloperToolsSupport "-lswiftCore -lswiftFoundation -framework Foundation" "$here"/DeveloperToolsSupport/*.swift
if [ -d "$o/AppKit" ] && [ -n "$(ls "$o/AppKit")" ]; then
    module AppKit "-lswiftCore -lswiftObjectiveC -lswiftFoundation -lswiftDeveloperToolsSupport -framework AppKit" "$o"/AppKit/*.swift
fi
module os "-lswiftCore -lswiftFoundation -framework Foundation" "$o"/os/*.swift
module IOKit "-lswiftCore -framework IOKit" "$o"/IOKit/*.swift
# CoreMedia (freemac 1.291): CMTime and CMTimeRange in Swift
module CoreMedia "-lswiftCore -framework CoreMedia" "$o"/CoreMedia/*.swift
# Network's listeners and connections (freemac 1.287) are macOS 26's, async
# and built on task groups that macOS 14 brought
modflags="-target x86_64-apple-macosx15.0"
module Network "-lswiftCore -lswiftObjectiveC -lswiftDispatch -lswiftFoundation -lswift_Concurrency -framework Foundation -framework Network" "$o"/Network/*.swift
modflags=
module UniformTypeIdentifiers "-lswiftCore -lswiftObjectiveC -lswiftFoundation -framework Foundation -framework UniformTypeIdentifiers" "$o"/UniformTypeIdentifiers/*.swift
module CryptoKit "-lswiftCore -lswiftFoundation -framework Foundation" "$here"/CryptoKit/*.swift
module ExtensionFoundation "-lswiftCore -lswiftFoundation -lswift_Concurrency -framework Foundation" "$here"/ExtensionFoundation/*.swift
module ExtensionKit "-lswiftCore -lswiftObjectiveC -lswiftAppKit -lswiftExtensionFoundation -framework AppKit -framework ExtensionKit" "$o"/ExtensionKit/*.swift
# CoreTransferable (freemac 1.288): what a value is when dragged, copied or
# exported, which SwiftUI's drag and file-export modifiers read; its builder
# lists representations as a parameter pack, which needs macOS 14
modflags="-target x86_64-apple-macosx14.0"
module CoreTransferable "-lswiftCore -lswiftFoundation -lswiftCombine -lswiftUniformTypeIdentifiers -lswift_Concurrency -framework Foundation -framework UniformTypeIdentifiers" "$here"/CoreTransferable/*.swift
module Symbols "-lswiftCore" "$here"/Symbols/*.swift
modflags=
if [ -d "$here/SwiftUI" ]; then
    aliases_of "$here/SwiftUI/aliases.txt"
    module SwiftUI "-lswiftCore -lswiftCoreTransferable -lswiftSymbols -lswiftObjectiveC -lswiftCoreGraphics -lswiftFoundation -lswiftAppKit -lswiftCombine -lswiftDarwin -lswiftos -lswiftUniformTypeIdentifiers -lswiftObservation -lswiftDeveloperToolsSupport -framework AppKit -framework CoreText -framework UniformTypeIdentifiers" "$here"/SwiftUI/*.swift
    deps= aliases=
fi
# StoreKit and its SwiftUI views (freemac 1.288, CotEditor's tip jar): the
# App Store's products, which Ferry has no store to find
if [ -d "$here/StoreKit" ] && [ -f "$dest/libswiftSwiftUI.dylib" ]; then
    modflags="-target x86_64-apple-macosx14.0"
    module StoreKit "-lswiftCore -lswiftFoundation -lswift_Concurrency -framework Foundation" "$here"/StoreKit/*.swift
    module _StoreKit_SwiftUI "-lswiftCore -lswiftFoundation -lswiftSwiftUI -lswiftStoreKit -lswift_Concurrency -framework Foundation" "$here"/_StoreKit_SwiftUI/*.swift
    modflags=
fi
# SwiftData (freemac 1.282), whose models are Observable, for macOS 14's SDK,
# and its SwiftUI side, @Query and modelContainer (1.433)
if [ -d "$here/SwiftData" ] && [ -f "$dest/libswiftObservation.dylib" ] && [ -f "$dest/libswiftSwiftUI.dylib" ]; then
    modflags="-target x86_64-apple-macosx14.0"
    module SwiftData "-lswiftCore -lswiftObjectiveC -lswiftFoundation -lswiftDispatch -lswiftObservation -lswift_StringProcessing -lswiftSwiftUI -framework Foundation" "$here"/SwiftData/*.swift
    modflags=
fi
# App Intents (freemac 1.282), which apps since macOS 13's SDK declare their
# intents for Shortcuts with
if [ -d "$here/AppIntents" ]; then
    modflags="-target x86_64-apple-macosx13.0"
    module AppIntents "-lswiftCore -lswiftFoundation -lswift_Concurrency -framework Foundation" "$here"/AppIntents/*.swift
    modflags=
fi
# TipKit (freemac 1.309, UTM): an app's tips, for macOS 14's SDK
if [ -d "$here/TipKit" ] && [ -f "$dest/libswiftSwiftUI.dylib" ]; then
    modflags="-target x86_64-apple-macosx14.0"
    module TipKit "-lswiftCore -lswiftFoundation -lswiftSwiftUI -lswift_Concurrency -framework Foundation" "$here"/TipKit/*.swift
    modflags=
fi
echo "build-modules: done; Ferry's Swift modules are in $res/macosx"
