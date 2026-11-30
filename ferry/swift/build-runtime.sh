#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
#   swift/build-runtime.sh SWIFT_SOURCE [TOOLCHAIN]
#
# Builds the Swift runtime and standard library for an Intel Mac (freemac
# 1.227), from the open-source Swift project's own sources
# (github.com/swiftlang/swift, at the release tag that matches the
# toolchain's compiler: swift-6.1.3-RELEASE for Swift 6.1.3), with Ferry's
# SDK, into Ferry's frameworks folder:
#
#   frameworks/swift/libswiftCore.dylib                the runtime and the standard library
#   frameworks/swift/libswiftSwiftOnoneSupport.dylib   what unoptimized programs link
#   frameworks/swift/usr/lib/swift/                    the compiler's resource folder for them:
#       macosx/Swift.swiftmodule/x86_64-apple-macos.{swiftmodule,swiftinterface}
#       macosx/SwiftOnoneSupport.swiftmodule/...
#       macosx/_Concurrency.swiftmodule/...            Swift's concurrency library (freemac 1.230),
#                                                      with frameworks/swift/libswift_Concurrency.dylib
#       shims/                                         SwiftShims, as a toolchain lays them out
#       clang                                          the toolchain's clang headers (a link)
#
# The runtime's C++ and Objective-C++ are compiled with ferry-cc, as any
# Mac program's are, and the Swift parts with the toolchain's
# swift-frontend aimed at x86_64-apple-macosx, so libswiftCore.dylib is a
# Mac library like a Mac's /usr/lib/swift/libswiftCore.dylib, with
# Objective-C interoperability on, and Ferry loads it for programs that
# link /usr/lib/swift/libswiftCore.dylib (src/swiftsupport.c). Nothing
# here is Ferry's code: it is Swift's (Apache 2.0 with the Runtime Library
# Exception), built unchanged; Ferry's part is this script's settings.
#
# TOOLCHAIN is a Swift toolchain for Linux (the folder holding usr/bin), by
# default $FERRY_SWIFT_TOOLCHAIN. Neither is needed to build or run Ferry
# itself; swift/build-modules.sh then builds Ferry's overlays and SwiftUI.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
top=$(dirname "$here")
src=$(cd "${1:?usage: build-runtime.sh SWIFT_SOURCE [TOOLCHAIN]}" && pwd)
tc=${2:-${FERRY_SWIFT_TOOLCHAIN:-}}
[ -n "$tc" ] && tc=$(cd "$tc" && pwd)
build=${FERRY_SWIFT_BUILD:-$here/build}
dest=${FERRY_FRAMEWORKS:-$top/frameworks}/swift
res=$dest/usr/lib/swift
obj=$build/obj
jobs=${JOBS:-$(nproc 2>/dev/null || echo 4)}
mkdir -p "$obj" "$build/include/swift/Runtime" "$build/gen" "$res/macosx"
cc="$top/sdk/ferry-cc"

# ---- settings ------------------------------------------------------------------
# As Swift's own build sets them for macOS, except: threads through plain
# pthreads (not the Darwin-only reserved thread-specific keys and
# os_unfair_lock), memory through malloc (not malloc zones), no crash
# reporter, no OS version checks, and no backtracer.
defs="-DNDEBUG -DSWIFT_RUNTIME -DSWIFT_TARGET_LIBRARY_NAME=swiftRuntime -DswiftCore_EXPORTS -DSWIFT_OBJC_INTEROP=1
 -DSWIFT_LIBRARY_EVOLUTION=1 -DSWIFT_ENABLE_REFLECTION -DSWIFT_STDLIB_HAS_DLADDR -DSWIFT_STDLIB_HAS_DLSYM=1
 -DSWIFT_STDLIB_HAS_FILESYSTEM -DSWIFT_STDLIB_HAS_DARWIN_LIBMALLOC=0 -DSWIFT_STDLIB_HAS_STDIN
 -DSWIFT_STDLIB_HAS_ENVIRON -DSWIFT_STDLIB_HAS_LOCALE -DSWIFT_THREADING_PTHREADS -DSWIFT_STDLIB_HAS_TYPE_PRINTING
 -DSWIFT_STDLIB_ENABLE_UNICODE_DATA -DSWIFT_STDLIB_SHORT_MANGLING_LOOKUPS -DSWIFT_SUPPORT_OLD_MANGLING
 -DSWIFT_RUNTIME_ENABLE_LEAK_CHECKER=0 -DSWIFT_RUNTIME_CLOBBER_FREED_OBJECTS=0
 -DSWIFT_LIB_SUBDIR=\"macosx\" -DSWIFT_ARCH=\"x86_64\" -D__STDC_CONSTANT_MACROS -D__STDC_FORMAT_MACROS
 -D__STDC_LIMIT_MACROS"
incs="-I$build/include -I$src/include -I$src/stdlib/include -I$src/stdlib/public/SwiftShims -I$src/stdlib/public/runtime"
cflags="-O2 -fPIC -fvisibility=hidden -funwind-tables -fno-modules -w"
export cc defs incs cflags src build obj

cat > "$build/include/swift/Runtime/CMakeConfig.h" <<EOF
#ifndef SWIFT_RUNTIME_CMAKECONFIG_H
#define SWIFT_RUNTIME_CMAKECONFIG_H
#define SWIFT_BNI_OS_BUILD 0
#define SWIFT_BNI_XCODE_BUILD 0
#define SWIFT_VERSION_MAJOR "6"
#define SWIFT_VERSION_MINOR "1"
#endif
EOF

gyb() { python3 "$src/utils/gyb.py" -DCMAKE_SIZEOF_VOID_P=8 --line-directive= -o "$2" "$1"; }

# ---- the C, C++ and Objective-C++ parts -----------------------------------------
gyb "$src/stdlib/public/stubs/SwiftNativeNSXXXBase.mm.gyb" "$build/gen/SwiftNativeNSXXXBase.mm"
rt=$src/stdlib/public/runtime
st=$src/stdlib/public/stubs
{
    echo "$src/stdlib/public/CompatibilityOverride/CompatibilityOverride.cpp"
    for f in AnyHashableSupport Array AutoDiffSupport Bincompat BytecodeLayouts Casting CrashReporter Demangle \
        DynamicCast Enum EnvironmentVariables ErrorObjectCommon ErrorObjectNative Errors ErrorDefaultImpls Exception \
        Exclusivity ExistentialContainer Float16Support FoundationSupport FunctionReplacement GenericMetadataBuilder \
        Heap HeapObject ImageInspectionCommon ImageInspectionMachO SymbolInfo KeyPaths KnownMetadata \
        LibPrespecialized Metadata MetadataLookup Numeric Once Paths Portability ProtocolConformance RefCount \
        ReflectionMirror RuntimeInvocationsTracking SwiftDtoa SwiftTLSContext ThreadingError Tracing \
        AccessibleFunction; do echo "$rt/$f.cpp"; done
    for f in ErrorObject SwiftObject SwiftValue ReflectionMirrorObjC ObjCRuntimeGetImageNameFromClass; do
        echo "$rt/$f.mm"
    done
    for f in ThreadSanitizer Pthreads; do echo "$src/lib/Threading/$f.cpp"; done
    for f in Assert GlobalObjects LibcShims Random Stubs ThreadLocalStorage MathStubs Unicode/UnicodeData \
        Unicode/UnicodeGrapheme Unicode/UnicodeNormalization Unicode/UnicodeScalarProps Unicode/UnicodeWord; do
        echo "$st/$f.cpp"
    done
    for f in Availability FoundationHelpers OptionalBridgingHelper Reflection SwiftNativeNSObject; do echo "$st/$f.mm"; done
    echo "$st/SwiftNativeNSXXXBaseARC.m"
    echo "$build/gen/SwiftNativeNSXXXBase.mm"
    echo "$src/stdlib/public/CommandLineSupport/CommandLine.cpp"
    for f in ErrorHandling Hashing MemAlloc SmallPtrSet SmallVector StringRef; do
        echo "$src/stdlib/public/LLVMSupport/$f.cpp"
    done
    for f in Context Demangler ManglingUtils NodePrinter Punycode Remangler NodeDumper Errors OldDemangler OldRemangler; do
        echo "$src/lib/Demangling/$f.cpp"
    done
} > "$build/gen/files.txt"

# one file: its object is obj/<path with / as _>.o
cat > "$build/gen/compile-one.sh" <<'EOF'
f=$1
o=$obj/$(echo "$f" | sed "s|^$src/||; s|^$build/||; s|/|_|g").o
[ "$o" -nt "$f" ] && exit 0
case $f in
    *.cpp) lang="-std=c++17 -fno-rtti -fno-exceptions" ;;
    *ARC.m) lang="-fobjc-arc" ;;
    *.mm) lang="-std=c++17 -fno-rtti -fno-exceptions -fno-objc-arc" ;;
    *) lang= ;;
esac
# shellcheck disable=SC2086
exec "$cc" -c $cflags $lang $defs $incs -o "$o" "$f"
EOF
echo "build-runtime: compiling the runtime's C++ and Objective-C++ ($(wc -l < "$build/gen/files.txt") files)"
xargs -P "$jobs" -n 1 sh "$build/gen/compile-one.sh" < "$build/gen/files.txt"
objs=
while read -r f; do
    o=$obj/$(echo "$f" | sed "s|^$src/||; s|^$build/||; s|/|_|g").o
    [ -f "$o" ] || { echo "build-runtime: $f didn't compile" >&2; exit 1; }
    objs="$objs $o"
done < "$build/gen/files.txt"

# ---- the standard library, in Swift -----------------------------------------------
if [ -z "$tc" ] || [ ! -x "$tc/usr/bin/swift-frontend" ]; then
    echo "build-runtime: no Swift toolchain (give its folder, or set FERRY_SWIFT_TOOLCHAIN); stopping after the C++ parts" >&2
    exit 1
fi
frontend=$tc/usr/bin/swift-frontend
core=$src/stdlib/public/core
mkdir -p "$build/gen/core"
for g in "$core"/*.swift.gyb; do
    out=$build/gen/core/$(basename "$g" .gyb)
    [ "$out" -nt "$g" ] || gyb "$g" "$out"
done
# the sources in the order Swift's own build lists them (Runtimes/Core/core)
list=$src/Runtimes/Core/core/CMakeLists.txt
swift_files=$(sed -n '/^add_library(swiftCore/,/)/p' "$list" | sed 's/#.*//' | tr -d '"' | grep -o '[^ ]*\.swift' |
    sed "s|\${CMAKE_CURRENT_BINARY_DIR}|$build/gen/core|; t; s|^|$core/|")
swift_files=$(echo $swift_files)
swift_files="$swift_files $core/SIMDVector.swift $build/gen/core/SIMDConcreteOperations.swift $build/gen/core/SIMDVectorTypes.swift"
# and what later Swift releases added that apps built with them use
# (freemac 1.282), from Swift's own sources
swift_files="$swift_files $(echo "$here"/stdlib/*.swift)"
avail=
while IFS= read -r line; do
    case $line in ''|'#'*) continue ;; esac
    avail="$avail -define-availability \"$line\""
done < "$src/utils/availability-macros.def"
# Swift 6.2's parts that Ferry adds (swift/stdlib) are macOS 26's
grep -q '^SwiftStdlib 6.2:' "$src/utils/availability-macros.def" ||
    avail="$avail -define-availability \"SwiftStdlib 6.2:macOS 26, iOS 26, watchOS 26, tvOS 26, visionOS 26\""
common="-target x86_64-apple-macosx10.13 -resource-dir $res -sdk $top/sdk -O -enable-library-evolution -disable-legacy-type-info -suppress-warnings
 -swift-version 5 -enable-objc-interop -Xcc -nostdlibinc -Xcc -isystem -Xcc $top/sdk/include
 -plugin-path $tc/usr/lib/swift/host/plugins -module-cache-path $build/module-cache
 -disable-implicit-concurrency-module-import -disable-implicit-string-processing-module-import
 -enable-experimental-feature NoncopyableGenerics2 -enable-experimental-feature SuppressedAssociatedTypes
 -enable-experimental-feature SE427NoInferenceOnExtension -enable-experimental-feature AllowUnsafeAttribute
 -enable-experimental-feature MemberImportVisibility -enable-experimental-feature TypedThrows
 -enable-experimental-feature Macros -enable-experimental-feature FreestandingMacros
 -enable-experimental-feature BitwiseCopyable -enable-experimental-feature Extern"
common=$(printf '%s' "$common" | tr '\n' ' ')  # one line: eval reads a newline as the end of the command
# Ferry's resource folder: SwiftShims, where the compiler looks for them beside the modules
mkdir -p "$res"; rm -rf "$res/shims"
cp -r "$src/stdlib/public/SwiftShims/swift/shims" "$res/shims"
ln -sfn "$tc/usr/lib/swift/clang" "$res/clang"

mod=$res/macosx/Swift.swiftmodule
mkdir -p "$mod"
if [ ! -f "$obj/Swift.o" ] || [ -n "$(find "$core" "$build/gen/core" "$here/stdlib" -newer "$obj/Swift.o" -name '*.swift' | head -1)" ]; then
    echo "build-runtime: compiling the standard library (this takes a few minutes)"
    # shellcheck disable=SC2086
    eval "\"$frontend\" -frontend -c $swift_files $common $avail -module-name Swift -module-link-name swiftCore \
        -D SWIFT_ENABLE_REFLECTION -D SWIFT_STDLIB_HAS_STDIN -D SWIFT_STDLIB_HAS_COMMANDLINE -D SWIFT_STDLIB_ENABLE_VECTOR_TYPES \
        -parse-stdlib -nostdimport -library-level api -runtime-compatibility-version none \
        -disable-autolinking-runtime-compatibility-dynamic-replacements -disable-autolinking-runtime-compatibility-concurrency \
        -warn-implicit-overrides -group-info-path $core/GroupInfo.json -enable-experimental-concise-pound-file \
        -disable-objc-attr-requires-foundation-module -enforce-exclusivity=unchecked -enable-ossa-modules \
        -target-min-inlining-version min -enable-lexical-lifetimes=false -empty-abi-descriptor \
        -prespecialize-generic-metadata -Xllvm -sil-inline-generics -Xllvm -sil-partial-specialization \
        -Xcc -DswiftCore_EXPORTS -Xcc -DSWIFT_OBJC_INTEROP=1 \
        -emit-module-path $mod/x86_64-apple-macos.swiftmodule \
        -emit-module-interface-path $mod/x86_64-apple-macos.swiftinterface \
        -o $obj/Swift.o"
fi

echo "build-runtime: linking libswiftCore.dylib"
# shellcheck disable=SC2086
"$cc" -dynamiclib -install_name /usr/lib/swift/libswiftCore.dylib -compatibility_version 1.0.0 -current_version 6.1.3 \
    -o "$dest/libswiftCore.dylib" "$obj/Swift.o" $objs -lc++ -lobjc

# SwiftOnoneSupport, which -Onone programs link
onone=$res/macosx/SwiftOnoneSupport.swiftmodule
mkdir -p "$onone"
if [ ! -f "$obj/SwiftOnoneSupport.o" ] || [ "$obj/Swift.o" -nt "$obj/SwiftOnoneSupport.o" ]; then
    # shellcheck disable=SC2086
    eval "\"$frontend\" -frontend -c $src/stdlib/public/SwiftOnoneSupport/SwiftOnoneSupport.swift $common $avail \
        -module-name SwiftOnoneSupport -module-link-name swiftSwiftOnoneSupport -parse-stdlib -runtime-compatibility-version none -I $res/macosx \
        -Xllvm -sil-inline-generics=false -disable-access-control -check-onone-completeness \
        -emit-module-path $onone/x86_64-apple-macos.swiftmodule \
        -emit-module-interface-path $onone/x86_64-apple-macos.swiftinterface -o $obj/SwiftOnoneSupport.o"
fi
"$cc" -dynamiclib -install_name /usr/lib/swift/libswiftSwiftOnoneSupport.dylib \
    -o "$dest/libswiftSwiftOnoneSupport.dylib" "$obj/SwiftOnoneSupport.o" "$dest/libswiftCore.dylib"

# Darwin, Swift's own overlay for the C library (stdlib/public/Platform):
# errno, the type-generic maths (sqrt of a Float and the like), POSIX and
# Mach errors as Swift errors. Built unchanged against Ferry's C headers.
plat=$src/stdlib/public/Platform
darwin=$res/macosx/Darwin.swiftmodule
mkdir -p "$darwin" "$build/gen/platform"
for g in tgmath Darwin; do
    [ "$build/gen/platform/$g.swift" -nt "$plat/$g.swift.gyb" ] || gyb "$plat/$g.swift.gyb" "$build/gen/platform/$g.swift"
done
if [ ! -f "$obj/Darwin.o" ] || [ "$obj/Swift.o" -nt "$obj/Darwin.o" ] ||
   [ -n "$(find "$top/sdk/include" -newer "$obj/Darwin.o" \( -name "*.h" -o -name "*.modulemap" \) | head -1)" ]; then
    echo "build-runtime: compiling Darwin, Swift's overlay for the C library"
    # shellcheck disable=SC2086
    eval "\"$frontend\" -frontend -c $plat/Platform.swift $plat/TiocConstants.swift $plat/POSIXError.swift \
        $plat/MachError.swift $build/gen/platform/tgmath.swift $build/gen/platform/Darwin.swift $common $avail \
        -module-name Darwin -module-link-name swiftDarwin -parse-as-library -I $res/macosx -D SWIFT_ENABLE_REFLECTION \
        -disable-objc-attr-requires-foundation-module -runtime-compatibility-version none \
        -emit-module-path $darwin/x86_64-apple-macos.swiftmodule \
        -emit-module-interface-path $darwin/x86_64-apple-macos.swiftinterface -o $obj/Darwin.o"
fi
"$cc" -dynamiclib -install_name /usr/lib/swift/libswiftDarwin.dylib \
    -o "$dest/libswiftDarwin.dylib" "$obj/Darwin.o" -L"$dest" -lswiftCore

# _Concurrency, Swift's concurrency library (stdlib/public/Concurrency,
# freemac 1.230): tasks, actors, async/await and the main actor. Its jobs
# run on Ferry's libdispatch, as on a Mac (the global executor puts them on
# the global queues, the main actor's on the main queue). Vouchers, which
# it passes along with tasks, are always empty on Ferry. Built unchanged.
conc=$src/stdlib/public/Concurrency
cdefs=$(echo "$defs" | sed 's/-DSWIFT_TARGET_LIBRARY_NAME=swiftRuntime/-DSWIFT_TARGET_LIBRARY_NAME=swift_Concurrency/;
                            s/-DswiftCore_EXPORTS/-Dswift_Concurrency_EXPORTS -DSWIFT_CONCURRENCY_LIBRARY/')
cdefs="$cdefs -DSWIFT_CONCURRENCY_USES_DISPATCH=1 -DSWIFT_STDLIB_CONCURRENCY_TRACING=0 -D__STDC_WANT_LIB_EXT1__=1"
mkdir -p "$obj/concurrency"
cobjs=
for f in "$src/stdlib/public/CompatibilityOverride/CompatibilityOverride.cpp" "$conc/Actor.cpp" "$conc/AsyncLet.cpp" \
         "$conc/Clock.cpp" "$conc/GlobalExecutor.cpp" "$conc/ConcurrencyHooks.cpp" "$conc/EmbeddedSupport.cpp" \
         "$conc/Error.cpp" "$conc/ExecutorChecks.cpp" "$conc/Setup.cpp" "$conc/Task.cpp" "$conc/TaskAlloc.cpp" \
         "$conc/TaskStatus.cpp" "$conc/TaskGroup.cpp" "$conc/TaskLocal.cpp" "$conc/ThreadingError.cpp" \
         "$conc/TracingSignpost.cpp" "$conc/AsyncStream.cpp" "$conc/DispatchGlobalExecutor.cpp" \
         "$conc/linker-support/magic-symbols-for-install-name.c" "$src/lib/Threading/Pthreads.cpp"; do
    o=$obj/concurrency/$(basename "$f").o
    cobjs="$cobjs $o"
    [ "$o" -nt "$f" ] && continue
    case $f in *.cpp) lang="-std=c++17 -fno-rtti -fno-exceptions" ;; *) lang= ;; esac
    # shellcheck disable=SC2086
    "$cc" -c $cflags -fswift-async-fp=always $lang $cdefs $incs -I"$conc" -o "$o" "$f" &
done
wait
for o in $cobjs; do [ -f "$o" ] || { echo "build-runtime: $o didn't compile" >&2; exit 1; }; done
cfiles=$(sed -n '/^set(SWIFT_RUNTIME_CONCURRENCY_SWIFT_SOURCES/,/^)/p' "$conc/CMakeLists.txt" | grep -o '[^ ]*\.swift' | sed "s|^|$conc/|")
cfiles=$(echo $cfiles)
cmod=$res/macosx/_Concurrency.swiftmodule
mkdir -p "$cmod"
if [ ! -f "$obj/_Concurrency.o" ] || [ "$obj/Swift.o" -nt "$obj/_Concurrency.o" ] ||
   [ -n "$(find "$conc" -newer "$obj/_Concurrency.o" -name '*.swift' | head -1)" ]; then
    echo "build-runtime: compiling _Concurrency, Swift's concurrency library"
    # shellcheck disable=SC2086
    eval "\"$frontend\" -frontend -c $cfiles $common $avail -enable-experimental-feature IsolatedAny \
        -module-name _Concurrency -module-link-name swift_Concurrency -parse-stdlib -library-level api \
        -runtime-compatibility-version none -I $conc/InternalShims -I $res/macosx -swift-async-frame-pointer=always \
        -D SWIFT_ENABLE_REFLECTION -D SWIFT_CONCURRENCY_USES_DISPATCH \
        -disable-autolinking-runtime-compatibility-dynamic-replacements -disable-autolinking-runtime-compatibility-concurrency \
        -warn-implicit-overrides -enable-ossa-modules -target-min-inlining-version min -enable-lexical-lifetimes=false \
        -Xcc -DSWIFT_OBJC_INTEROP=1 -Xcc -Dswift_Concurrency_EXPORTS \
        -emit-module-path $cmod/x86_64-apple-macos.swiftmodule \
        -emit-module-interface-path $cmod/x86_64-apple-macos.swiftinterface -o $obj/_Concurrency.o"
fi
# shellcheck disable=SC2086
"$cc" -dynamiclib -install_name /usr/lib/swift/libswift_Concurrency.dylib \
    -o "$dest/libswift_Concurrency.dylib" "$obj/_Concurrency.o" $cobjs -L"$dest" -lswiftCore -lobjc -lc++
# Observation (freemac 1.282): @Observable's registrar and
# withObservationTracking, which SwiftUI apps for macOS 14 and SwiftData's
# models use (stdlib/public/Observation). Built unchanged; its lock and
# thread-local value are C++, on the same threading library as the runtime.
obs=$src/stdlib/public/Observation/Sources/Observation
odefs=$(echo "$defs" | sed 's/-DSWIFT_TARGET_LIBRARY_NAME=swiftRuntime/-DSWIFT_TARGET_LIBRARY_NAME=swiftObservation/;
                            s/-DswiftCore_EXPORTS/-DswiftObservation_EXPORTS/')
mkdir -p "$obj/observation"
oobjs=
for f in "$obs/Locking.cpp" "$obs/ThreadLocal.cpp" "$src/lib/Threading/Errors.cpp"; do
    o=$obj/observation/$(basename "$f").o
    oobjs="$oobjs $o"
    [ "$o" -nt "$f" ] && continue
    # shellcheck disable=SC2086
    "$cc" -c $cflags -std=c++17 -fno-rtti -fno-exceptions $odefs $incs -o "$o" "$f"
done
omod=$res/macosx/Observation.swiftmodule
mkdir -p "$omod"
if [ ! -f "$obj/Observation.o" ] || [ "$obj/Swift.o" -nt "$obj/Observation.o" ] || [ "$obj/_Concurrency.o" -nt "$obj/Observation.o" ] ||
   [ -n "$(find "$obs" "$here/Observation" -newer "$obj/Observation.o" -name '*.swift' | head -1)" ]; then
    echo "build-runtime: compiling Observation"
    # with Ferry's Observations (freemac 1.287), which is Swift 6.2's
    # shellcheck disable=SC2086
    eval "\"$frontend\" -frontend -c $(echo "$obs"/*.swift "$here"/Observation/*.swift) $common $avail \
        -enable-experimental-feature Macros -enable-experimental-feature ExtensionMacros \
        -module-name Observation -module-link-name swiftObservation -library-level api \
        -runtime-compatibility-version none -I $res/macosx -D SWIFT_ENABLE_REFLECTION \
        -disable-autolinking-runtime-compatibility-dynamic-replacements \
        -disable-implicit-string-processing-module-import \
        -emit-module-path $omod/x86_64-apple-macos.swiftmodule \
        -emit-module-interface-path $omod/x86_64-apple-macos.swiftinterface -o $obj/Observation.o"
fi
# shellcheck disable=SC2086
"$cc" -dynamiclib -install_name /usr/lib/swift/libswiftObservation.dylib \
    -o "$dest/libswiftObservation.dylib" "$obj/Observation.o" $oobjs "$obj/concurrency/Pthreads.cpp.o" -L"$dest" -lswiftCore -lswift_Concurrency -lc++
# Synchronization (freemac 1.287): Mutex and Atomic, which CotEditor and
# other apps for macOS 15 use (stdlib/public/Synchronization). Built
# unchanged, as Swift's build does for macOS: its mutex is an
# os_unfair_lock, which Ferry's libSystem has.
syn=$src/stdlib/public/Synchronization
smod=$res/macosx/Synchronization.swiftmodule
mkdir -p "$smod" "$build/gen/synchronization"
for g in AtomicIntegers AtomicStorage; do
    [ "$build/gen/synchronization/$g.swift" -nt "$syn/Atomics/$g.swift.gyb" ] ||
        gyb "$syn/Atomics/$g.swift.gyb" "$build/gen/synchronization/$g.swift"
done
if [ ! -f "$obj/Synchronization.o" ] || [ "$obj/Swift.o" -nt "$obj/Synchronization.o" ] ||
   [ -n "$(find "$syn" -newer "$obj/Synchronization.o" -name '*.swift*' | head -1)" ]; then
    echo "build-runtime: compiling Synchronization"
    # shellcheck disable=SC2086
    eval "\"$frontend\" -frontend -c $(echo "$syn"/Atomics/*.swift) $syn/Cell.swift $syn/Mutex/DarwinImpl.swift \
        $syn/Mutex/Mutex.swift $(echo "$build"/gen/synchronization/*.swift) $common $avail \
        -enable-builtin-module -enable-experimental-feature RawLayout -enable-experimental-feature StaticExclusiveOnly \
        -module-name Synchronization -module-link-name swiftSynchronization -library-level api \
        -runtime-compatibility-version none -I $res/macosx -D SWIFT_ENABLE_REFLECTION \
        -disable-autolinking-runtime-compatibility-dynamic-replacements \
        -emit-module-path $smod/x86_64-apple-macos.swiftmodule \
        -emit-module-interface-path $smod/x86_64-apple-macos.swiftinterface -o $obj/Synchronization.o"
fi
# shellcheck disable=SC2086
"$cc" -dynamiclib -install_name /usr/lib/swift/libswiftSynchronization.dylib \
    -o "$dest/libswiftSynchronization.dylib" "$obj/Synchronization.o" -L"$dest" -lswiftCore -lswiftDarwin
# Swift's regular expressions (freemac 1.281): _RegexParser, the parser;
# _StringProcessing, Regex and string matching, which every Swift file
# imports by itself as on a Mac; and RegexBuilder, the Regex { } DSL.
# Their sources are Swift's swift-experimental-string-processing, at the
# same release tag, in the folder beside SWIFT_SOURCE (or
# FERRY_STRING_PROCESSING_SOURCE). Built unchanged, as Swift's build does.
sp=${FERRY_STRING_PROCESSING_SOURCE:-$(dirname "$src")/swift-experimental-string-processing}
if [ -d "$sp/Sources/_StringProcessing" ]; then
    # regex_module NAME LINK-NAME FLAGS LIBS SOURCE-DIR: one regex library, as _Concurrency is built
    regex_module() {
        rm_name=$1 rm_link=$2 rm_flags=$3 rm_libs=$4 rm_dir=$5
        rm_mod=$res/macosx/$rm_name.swiftmodule
        mkdir -p "$rm_mod"
        rm_files=$(find "$rm_dir" -name '*.swift' | sort)
        rm_files=$(echo $rm_files)
        if [ ! -f "$obj/$rm_name.o" ] || [ "$obj/Swift.o" -nt "$obj/$rm_name.o" ] ||
           [ -n "$(find "$rm_dir" -newer "$obj/$rm_name.o" -name '*.swift' | head -1)" ]; then
            echo "build-runtime: compiling $rm_name"
            # shellcheck disable=SC2086
            eval "\"$frontend\" -frontend -c $rm_files $common $avail $rm_flags \
                -module-name $rm_name -module-link-name $rm_link -library-level api \
                -runtime-compatibility-version none -I $res/macosx -D SWIFT_ENABLE_REFLECTION \
                -disable-autolinking-runtime-compatibility-dynamic-replacements \
                -emit-module-path $rm_mod/x86_64-apple-macos.swiftmodule \
                -emit-module-interface-path $rm_mod/x86_64-apple-macos.swiftinterface -o $obj/$rm_name.o"
        fi
        # shellcheck disable=SC2086
        "$cc" -dynamiclib -install_name /usr/lib/swift/lib$rm_link.dylib \
            -o "$dest/lib$rm_link.dylib" "$obj/$rm_name.o" $rm_extra -L"$dest" $rm_libs
    }
    # the parser is built without library evolution, as Swift's build does
    rm_extra=
    common_saved=$common
    common=$(printf '%s' "$common" | sed 's/-enable-library-evolution//')
    regex_module _RegexParser swift_RegexParser "" "-lswiftCore" "$sp/Sources/_RegexParser"
    common=$common_saved
    # _StringProcessing's Unicode tables are C
    mkdir -p "$obj/cunicode"
    rm_extra=
    for f in "$sp/Sources/_CUnicode/UnicodeData.c" "$sp/Sources/_CUnicode/UnicodeScalarProps.c"; do
        o=$obj/cunicode/$(basename "$f").o
        rm_extra="$rm_extra $o"
        [ "$o" -nt "$f" ] && continue
        # shellcheck disable=SC2086
        "$cc" -c $cflags -Dswift_StringProcessing_EXPORTS -I"$sp/Sources/_CUnicode/include" \
            -I"$sp/Sources/_CUnicode" -o "$o" "$f"
    done
    regex_module _StringProcessing swift_StringProcessing "-D RESILIENT_LIBRARIES" \
        "-lswiftCore -lswift_RegexParser" "$sp/Sources/_StringProcessing"
    rm_extra=
    regex_module RegexBuilder swiftRegexBuilder "" \
        "-lswiftCore -lswift_RegexParser -lswift_StringProcessing" "$sp/Sources/RegexBuilder"
else
    echo "build-runtime: no $sp, so no Regex (_StringProcessing, RegexBuilder)"
fi
echo "build-runtime: done; Swift's runtime is in $dest"
