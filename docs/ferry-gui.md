# Ferry: running Mac GUI apps

This file is the working notebook for teaching Ferry to run windowed Mac apps
(apps built with AppKit). It says what the plan is, what is done, what isn't,
and where to pick up. Any session continuing this work should read it first,
then `ferry/README.md`.

Ferry today runs command-line programs for Intel Macs: a Mach-O loader
(`ferry/src/loader.c`), a libSystem layer that converts Mac C library calls
to Linux ones, and an SDK (`ferry/sdk`) that builds Mac test programs on
Linux with clang and lld. GUI apps need four more layers, built in order:

| Milestone | Layer | Status |
| --- | --- | --- |
| M1 | Objective-C runtime (libobjc) and blocks | **done**, merged (#25) |
| M2 | Foundation core + CoreFoundation basics | **done**, merged (#28) |
| M3 | Drawing: Core Graphics subset, Core Text basics (Cairo, Pango/HarfBuzz) | **done**, merged (#33) |
| M4 | AppKit minimum on Wayland (through GTK 3) | **done**, merged (#35) |
| M5 | Nibs (compiled .nib) | **done**, merged (#37) |
| M6 | Real apps, with a compatibility table in `docs/ferry-compat.md` | **done**, merged (#136) |
| M7 | What the apps needed first (`NSImage`, exceptions, window and view controllers), then polish: Dock icons, Open/Save panels, clipboard, drag and drop, scaling | **done**, merged (#171) |
| After M7 | More apps, and a graphical installer: Ferry's Installer, scroll and text views, key-value observing, Carbon answers | **done**, merged (#174); real apps since, see `docs/ferry-compat.md` |

Note (2026-12-04): the paragraph above the table describes Ferry before
M1. Ferry now runs windowed Mac apps built with AppKit, SwiftUI, Qt,
Electron and more, Swift apps included; `docs/ferry-compat.md` lists them.

## Ground rules

- **Clean room.** Everything is written from public material: the Mach-O
  format, the data structures clang itself emits for Objective-C (seen with
  LLVM's own `llvm-objdump --objc-meta-data` on programs we compile
  ourselves), clang's published documents (the Objective-C ARC specification
  `AutomaticReferenceCounting.rst` and the block ABI `Block-ABI-Apple.rst`),
  Apple's public API documentation for what each runtime call does, and our
  own tests. No Apple binary, framework or header is read, disassembled or
  copied. Apple's objc4 source (APSL) is not used; neither is GNUstep's or
  Darling's code.
- **No Apple files** in the repo or on the ISO: no frameworks, fonts, icons or
  system binaries.
- **Stay in `ferry/`** (and this file). The desktop, theme and apps belong to
  other work.
- Each milestone keeps `make check` green and adds tests.

## M1: the Objective-C runtime

### What a Mac program expects

A program compiled from Objective-C for an Intel Mac (`clang -target
x86_64-apple-macos11`) links against `/usr/lib/libobjc.A.dylib` and expects:

- **Message sending**: `objc_msgSend`, `objc_msgSendSuper2`, their `_stret`
  variants (methods returning large structs, where the result address comes
  first), `objc_msgSend_fpret` (`long double` results), and the
  `objc_alloc`, `objc_alloc_init`, `objc_opt_*` shortcuts newer compilers
  emit.
- **Metadata in the binary**, in `__DATA` sections named `__objc_*`:
  - `__objc_classlist` / `__objc_nlclslist`: the classes the image defines
    (and those with `+load`). Each class is a 5-word structure (isa,
    superclass, cache, vtable, data) whose data points at a read-only
    description: flags, instance start and size, name, method list, protocol
    list, ivar list, property list.
  - `__objc_catlist` / `__objc_nlcatlist`: categories, which add methods,
    protocols and properties to existing classes.
  - `__objc_selrefs`: references to selector names; the runtime makes every
    selector with the same name the same pointer.
  - `__objc_classrefs`, `__objc_superrefs`: class references (already right
    after binding).
  - `__objc_protolist`, `__objc_protorefs`: protocols, uniqued by name.
  - `__objc_ivar`: one offset variable per instance variable. The runtime
    moves ivars down when a superclass turned out bigger than the compiler
    assumed ("non-fragile ivars").
  - `__objc_imageinfo`: version and flags.
- **Memory management**: `retain`/`release`/`autorelease` on `NSObject`,
  autorelease pools (`objc_autoreleasePoolPush`/`Pop`), and the ARC entry
  points (`objc_retain`, `objc_release`, `objc_storeStrong`,
  `objc_autoreleaseReturnValue`, `objc_retainAutoreleasedReturnValue`, weak
  references `objc_initWeak`/`objc_storeWeak`/`objc_loadWeakRetained`/...).
- **The root class `NSObject`**, which on a Mac lives in libobjc.
- **Properties**: `objc_getProperty`, `objc_setProperty*`, `objc_copyStruct`.
- **`@synchronized`**: `objc_sync_enter`/`objc_sync_exit`.
- **Blocks** (from libSystem): `_Block_copy`, `_Block_release`,
  `_Block_object_assign`, `_Block_object_dispose` and the block classes
  `_NSConcreteStackBlock`, `_NSConcreteGlobalBlock`, `_NSConcreteMallocBlock`.
- **The public runtime API** in `<objc/runtime.h>`: `objc_getClass`,
  `class_addMethod`, `class_copyMethodList`, `method_exchangeImplementations`,
  `objc_setAssociatedObject`, `objc_allocateClassPair` and so on, which real
  apps use for introspection and swizzling.

### Design

- **Where it lives.** `ferry/src/objc/`, compiled into the `ferry` binary
  like the libSystem layer. Imports from `libobjc.A.dylib` are looked up in a
  new symbol table; the SDK gets a generated `libobjc.tbd` next to
  `libSystem.tbd`, plus our own `<objc/*.h>` and `<Block.h>` headers.
- **Loading.** After the loader applies fixups it hands every `__objc_*`
  section to the runtime, which uniques selectors, realizes classes
  (superclass first, sliding ivars when needed), attaches categories and
  uniques protocols, all before the segments are made read-only. `+load`
  methods run after that, classes before categories, superclasses first.
- **Classes.** The binary's class structures are used as they are; the
  `cache` word (which the compiler points at `_objc_empty_cache`) is set to
  the runtime's own per-class record: method cache, method lists (copied into
  one normalized form so compiled lists, relative "small" method lists,
  categories and `class_addMethod` all look alike), ivars, properties,
  protocols and flags.
- **Dispatch.** `objc_msgSend` is a short x86-64 assembly routine: nil
  receivers return zero; otherwise it looks the selector up in the class's
  cache and jumps to the method. A cache miss saves the argument registers
  and calls the C slow path, which runs `+initialize` the first time a class
  is used, searches the method lists up the superclass chain, tries
  `+resolveInstanceMethod:`/`+resolveClassMethod:`, and fills the cache. An
  unknown selector goes to the forwarding path (`forwardingTargetForSelector:`,
  then `doesNotRecognizeSelector:`, which stops the program with the usual
  message). `forwardInvocation:` needs NSInvocation and waits for M2.
- **Objects and reference counts.** Each object allocated by the runtime has
  a 16-byte header in front of it holding the extra retain count and flags
  (deallocating, has weak references, has associated objects). The object
  pointer itself starts with `isa`, as on a Mac. Classes that override
  retain/release (and block and protocol objects, which are static) are sent
  real messages instead.
- **Weak references, associated objects and `@synchronized`** use side
  tables keyed by object address.
- **Autorelease pools** are a per-thread stack of objects with boundary
  markers.
- **Blocks** follow clang's published block ABI. Heap blocks are runtime
  objects (class `__NSMallocBlock__`), so `objc_retain`/`release` work on
  them; `__block` variables move to the heap with a small reference count.
- **Thread safety.** Ferry can't run threaded programs yet, but the runtime
  already takes a lock around its tables and uses atomic reference counts,
  so it won't need rewriting when threads arrive.

### Tests (all built with `ferry-cc`, run by `make check`)

- `objc_basic.m`: classes, inheritance, `super`, class methods, ivars and
  synthesized properties, categories, protocols, `+load` and `+initialize`
  order, struct and floating-point returns, variadic methods, introspection,
  dynamic classes, swizzling, associated objects, method resolution and
  forwarding. Built with both relocation formats.
- `objc_arc.m`: ARC: dealloc timing, weak references zeroing, autorelease
  pools, strong and copy properties, blocks capturing objects, `__block`,
  `imp_implementationWithBlock`, `@synchronized`.
- `objc_mrr.m`: manual retain/release and `retainCount`.
- `blocks.c`: blocks from plain C (libSystem only).
- `objc_unknown.m`: an unknown selector stops the program with the Mac's
  message and status.

### M1 report (2026-11-20)

**What works now.** Objective-C command-line programs built for an Intel Mac
run on Ferry, using Ferry's own runtime and `NSObject`. `make check` runs
18 tests (10 before M1), all passing. The new ones:

| Test | Proves |
| --- | --- |
| `blocks` | blocks in plain C: global, stack and heap blocks, `Block_copy`/`Block_release`, `__block` variables shared between copies, nested blocks |
| `objc_basic` (also built with chained fixups and at `-O0`) | classes, inheritance and `super`, class methods, ivars, properties, categories (including `+load` in a category), protocols, `+load`/`+initialize` order, struct, `float`, `long double` and variadic methods, nil receivers, `objc_msgSend`/`objc_msgSendSuper` by hand, introspection (ivars, properties, method types), classes made at run time, swizzling, associated objects, `+resolveInstanceMethod:`, `forwardingTargetForSelector:`, manual retain/release/autorelease |
| `objc_arc` (also with chained fixups) | ARC: objects freed the moment their last strong reference goes (including those returned from convenience constructors), weak references turning nil, `__autoreleasing` and `@autoreleasepool`, `copy` and atomic properties, blocks capturing objects and `__block` objects, `__weak` captured in blocks, `imp_implementationWithBlock`, nested `@synchronized` |
| `objc_unknown` | an unrecognized selector stops the program with the Mac's message (`-[Quiet speak]: unrecognized selector sent to instance ...`) and SIGABRT |

**Design notes for the next session.**

- The runtime is in `ferry/src/objc/`: `runtime.c` (selectors, classes,
  image loading, lookup, `<objc/runtime.h>`), `nsobject.c` (`NSObject`,
  reference counts, ARC, weak, associated objects, `@synchronized`,
  properties), `blocks.c`, `msgsend.S` (dispatch), `symbols.c` (what
  `libobjc.A.dylib` exports). The SDK headers are in
  `ferry/sdk/include/objc/` and `Block.h`; `sdk/gen-tbd.sh` writes
  `libobjc.tbd` from `ferry --list-symbols=libobjc`.
- A class's `cache` word points at the method cache's buckets and its
  `vtable` word holds the cache mask; the bucket array is preceded by a
  header pointing at the runtime's record for the class (`class_rt()`).
- Built-in classes (`NSObject`, `Protocol`, the block classes) are made in C
  with `ferry_objc_make_class()`. Foundation classes in M2 should instead be
  written in Objective-C and built as a Mach-O dylib (see the M2 sketch).
- ARC's return-value handshake: `objc_autoreleaseReturnValue` looks at the
  caller's code at the return address; if it is `mov %rax,%rdi` followed by
  a call (direct, through a stub, or through a pointer) to
  `objc_retainAutoreleasedReturnValue`/`objc_claimAutoreleasedReturnValue`/
  `objc_unsafeClaimAutoreleasedReturnValue`, the object is handed over
  without the autorelease pool. Unoptimized (`-O0`) methods don't tail-call
  the runtime, so their results still go through the pool.

**What isn't done yet (and why).**

- Objective-C exceptions: needs an unwinder for Mach-O (`__unwind_info`,
  `__eh_frame`). Throwing prints the exception's class and stops.
- `forwardInvocation:`: needs `NSInvocation` and `NSMethodSignature` (M2).
  The program stops with a message naming the selector.
- "Small" (relative) method lists, which newer Apple linkers emit, are
  implemented but untested: LLVM 18's lld can't produce them. They need a
  test once a binary that uses them is available.
- Moving ivars for a superclass that grew ("non-fragile ivars") is
  implemented but not exercised: `NSObject` is the only superclass outside
  the program so far, and its size matches what the compiler assumes.
- Threads: Ferry has no pthreads yet. The runtime takes a lock around its
  tables and uses atomic reference counts, but method-cache growth isn't
  safe against a message being sent on another thread at the same moment.
  That needs revisiting with threads.
- `@"..."` string literals: Foundation's constant string class (M2).

**What's next.** M2, Foundation core. First the loader learns Mach-O
dylibs, then Foundation is written in Objective-C as Ferry's own
`Foundation.framework`.

### Not in M1

- **Objective-C exceptions** (`@try`/`@throw`) need a Mach-O stack unwinder.
  `objc_exception_throw` prints the exception and stops the program;
  `@try` blocks compile and run when nothing is thrown.
- **`forwardInvocation:`** (needs NSInvocation, M2).
- **String literals `@"..."`** need Foundation's constant string class (M2).
- **Threads**: Ferry itself has no pthreads yet.

## M2: Foundation and CoreFoundation basics

### Design

- **Ferry loads Mac libraries now.** The loader reads `MH_DYLIB` files,
  their export tries (including re-exports), `LC_LOAD_DYLIB` dependencies
  with two-level namespace ordinals, `LC_RPATH` and `@rpath`,
  `@executable_path` and `@loader_path`, and runs each library's
  initializers (its Objective-C `+load` methods, then its C constructors)
  after the libraries it depends on. `libSystem` and `libobjc` stay built
  into the `ferry` binary.
- **Frameworks.** A program asking for
  `/System/Library/Frameworks/X.framework/...` gets Ferry's own
  `X.framework/X`, searched in `$FERRY_FRAMEWORKS`, then `frameworks/` next
  to the `ferry` binary, then `/usr/lib/ferry/frameworks`. CoreFoundation is
  an alias for Foundation's file (one library serves both, so every CF
  object is the Foundation object and toll-free bridging is automatic).
- **Foundation is Objective-C**, in `ferry/foundation/`, built by `make` with
  `ferry-cc -dynamiclib` into `ferry/frameworks/Foundation.framework/Foundation`
  (install name `/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation`).
  It uses manual reference counting, like Apple's frameworks, and runs on
  the M1 runtime. For linking, `CoreFoundation.framework` holds a
  generated `CoreFoundation.tbd` (`sdk/gen-cf-tbd.sh`), so C programs record
  CoreFoundation's real Mac name, which exercises the loader's alias.
- **Class clusters as on a Mac.** `NSString`, `NSArray`, `NSDictionary`,
  `NSSet`, `NSNumber`, `NSData`, `NSDate`, `NSValue` are abstract; allocating
  one gives a private concrete class (`NSConcreteString`, `FArray`,
  `FMutableArray`, `FDictionary`, ...). Subclasses of the public classes work
  through the primitive methods.
- **Strings** hold UTF-16 code units, so lengths and indexes match a Mac's.
  `@"..."` literals are clang's constant strings (`{isa, flags, chars,
  length}`), whose class `___CFConstantStringClassReference` is an alias of
  Ferry's `__NSCFConstantString`. Formatting (`%@`, the C conversions,
  widths, `*`, positional `%1$@`) is Ferry's own (`FFormat`).
- **Empty literals.** clang refers to `__NSArray0__` and `__NSDictionary0__`
  for `@[]` and `@{}`; Foundation exports them.
- **Exceptions.** `-[NSException raise]` prints the Mac's message (`***
  Terminating app due to uncaught exception 'NSRangeException', reason:
  '...'`) and ends the program (still no unwinder; see below).
- **Run loop.** One run loop on the main thread, waiting in `poll()`, with
  timers, a queue of blocks (`performBlock:`, `CFRunLoopPerformBlock`) and
  file-descriptor sources. `FerryRunLoopAddDescriptor(fd, callback, ctx)` is
  the hook AppKit (M4) will use for its Wayland connection.
- **Where things go on freemac.** `NSUserDefaults` writes through to
  `~/.config/ferry/preferences/<bundle id or program name>.plist` (XML,
  honouring `XDG_CONFIG_HOME`); `-Key value` on the command line overrides a
  default, as on a Mac. Documents is `~/Documents`, Application Support and
  Library are `~/.local/share` (`XDG_DATA_HOME`), Caches is `~/.cache`
  (`XDG_CACHE_HOME`), Applications is `~/Applications`, Movies is
  `~/Videos`. Only the user domain has folders.
- **Bundles.** A program at `X.app/Contents/MacOS/X` gets `X.app` as its main
  bundle, reads `Contents/Info.plist` and finds resources in
  `Contents/Resources`, then in `<language>.lproj` folders, picking the
  language from `LC_ALL`/`LC_MESSAGES`/`LANG`, then English, then `Base`.
  `.strings` files (UTF-8 or UTF-16) are read with the OpenStep parser.

### M2 report (2026-11-20)

**What works now.** A Mac program written against Foundation (manual
reference counting or ARC) runs on Ferry with Ferry's own Foundation,
including programs that live in an `.app` bundle. `make check` runs 31
tests (20 before M2's Foundation part, 18 before M2), all passing. The new
ones:

| Test | Proves |
| --- | --- |
| `dylib_classic`, `dylib_chained` | a program using its own Mac library, found through `@rpath`, in both relocation formats (classes, categories and C calls across the library boundary, `+load` and constructors in order) |
| `foundation_strings` | `@"..."` literals, `stringWithFormat:` (flags, widths, `*`, `%@`, positional arguments), comparing and searching, numeric compare, substrings, case, trimming, padding, splitting and joining, number parsing, UTF-16 lengths for accented letters and emoji, paths, `NSMutableString` editing, copies, line enumeration, `NSData` round trip |
| `foundation_collections` (also with chained fixups) | `NSNumber` (types, equality across int/float, shortest float text, shared booleans), `NSValue`, `NSArray` (literals, stable sorting by selector and block, filtering, enumerators, fast enumeration, blocks), `NSMutableArray`, `NSDictionary` (literal, description with sorted keys and nesting, 100-key growth and removal, copied keys, sorting by value), `NSSet`, `NSData` and base64, `NSNull`, key-value coding, and objects freed when collections and pools release them |
| `foundation_system` | property lists: XML out and back, binary out and back (mutable containers), OpenStep text and `.strings`, a bad plist giving error 3840; `NSFileManager` (nested folders, attributes, copy, move, listing, subpaths, removal, the Mac's error messages); search paths; `NSUserDefaults` (registered defaults, typed setters, the file on disk, reloading, a command-line override); `NSURL` (parts, relative resolution, file URLs with escaping); `NSDate`; `NSError`; `NSProcessInfo` |
| `foundation_runloop` | `NSRunLoop` (returns at once with nothing to do, runs until its timers are done), repeating and one-shot timers with targets and blocks, `performSelector:withObject:afterDelay:`, queued blocks, a pipe as an input source, `CFRunLoopRunInMode`, `CFRunLoopStop`, notifications (selector and block observers, object filtering, removal), and CF calls on Foundation objects and back |
| `foundation_corefoundation` | CoreFoundation from plain C, linked under CoreFoundation's own Mac name |
| `foundation_arc` | Foundation from ARC code: collections owning objects, weak references clearing when the last owner goes |
| `foundation_bundle` (C and French) | a program inside `Hello.app`: bundle path, identifier, Info.plist values, resources, `NSLocalizedString` from `en.lproj` and `fr.lproj`, `CFBundle`, preferences named after the bundle identifier |
| `foundation_exception` (+ message check) | reading past the end of an array stops the program with the Mac's "Terminating app due to uncaught exception 'NSRangeException'" message |

The expected outputs were written from Apple's documented behaviour and
checked by hand; they were not captured on a Mac (we have none), so small
differences in wording from real macOS output are possible.

**Design notes for the next session.**

- Sources: `foundation/NSString.m` (strings, character sets, formatting),
  `NSValue.m` (numbers), `NSArray.m`, `NSDictionary.m` (dictionaries and
  sets on one hash table), `NSData.m`, `NSDate.m` (dates and URLs),
  `NSObject.m` (NSObject additions, errors, exceptions, `NSLog`, functions,
  descriptions), `NSPropertyList.m`, `NSSystem.m` (process info, bundles,
  defaults, files), `NSRunLoop.m` (run loop, timers, notifications),
  `CoreFoundation.m`. Shared helpers are in `FInternal.h`.
- Headers: `sdk/include/Foundation/Foundation.h` declares everything (the
  per-class headers just include it) and `sdk/include/CoreFoundation/`.
  Everything declared there is implemented; keep it that way.
- `ferry-cc` passes `-F` for Ferry's frameworks and adds `-lobjc` when a
  program links a framework (on a Mac, Foundation re-exports libobjc; lld
  can't follow that re-export to a library outside a Mac SDK).
- Foundation's own singletons and the run loop have no locks: Ferry still
  has no threads.

**What isn't done yet (and why).**

- Exceptions still can't be caught (`@try`/`@catch`): that needs a Mach-O
  unwinder. An uncaught exception prints the Mac's message and stops.
- Not written yet: `NSInvocation`/`NSMethodSignature` (so no
  `forwardInvocation:`), `NSThread`, `NSOperationQueue`, `NSTask`,
  `NSDateFormatter`, `NSCalendar`, `NSLocale`, `NSNumberFormatter`,
  `NSRegularExpression`, `NSScanner`, `NSPredicate`, `NSSortDescriptor`,
  `NSIndexSet`, `NSUUID`, `NSCache`, `NSJSONSerialization`, keyed archiving
  (`NSCoding`, needed for nibs in M5) and key-value observing
  (`NSAttributedString` came with M3). M4 to M6 will add what real apps turn out to need.
- Simplifications: upper/lower case mapping covers ASCII and Latin-1 only;
  `localizedCompare:` is plain `compare:`; dates print in UTC;
  `bundleForClass:` returns the main bundle; only the user domain has
  search paths; there's no global defaults domain; notification queues are
  ignored (observers run at once); there's one run loop.
- The private class names differ from Apple's (`FArray` instead of
  `__NSArrayI`), so exception messages name Ferry's classes.
- A pre-existing difference in Ferry's C library layer: `printf("%p", NULL)`
  prints `(nil)` (Linux) instead of `0x0`. Foundation's own formatting
  prints `0x0`.

**What's next.** M3, drawing: a Core Graphics subset and Core Text basics on
Cairo, Pango/HarfBuzz and FreeType, using freemac's system font.

## M3: drawing (Core Graphics and Core Text)

### Design

- **The bridge to this system's libraries.** Ferry's frameworks are Mac code,
  but the System V calling convention is the same on both systems, so a Mac
  library can call a Linux one directly. Ferry's own drawing framework
  imports Cairo, Pango and HarfBuzz calls from a library name that exists
  only inside Ferry, `/usr/lib/ferry/libFerryHost.dylib`. The loader treats
  it as built in (like libSystem) and resolves those names with `dlopen` and
  `dlsym` on `libcairo.so.2`, `libpangocairo-1.0.so.0`, `libpango-1.0.so.0`,
  `libgobject-2.0.so.0`, `libglib-2.0.so.0` and `libharfbuzz.so.0`
  (`src/host.c`). Only the calls declared in `graphics/host.h` are allowed;
  the list is generated from that header at build time, and so is the link
  stub `graphics/build/libFerryHost.tbd`. The libraries are opened the first
  time a program needs one, so programs that don't draw never load them,
  and the `ferry` binary doesn't link against them (a test checks both).
  The declarations in `host.h` are written from each library's published API
  documentation, because a Mac build can't include Linux headers. Building
  needs no `-dev` packages; running a drawing program needs the libraries.
- **One file, three frameworks.** `ferry/graphics/` builds
  `frameworks/CoreGraphics.framework/CoreGraphics` (install name
  `/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics`).
  CoreText and ApplicationServices are aliases for that file in the loader,
  like CoreFoundation for Foundation, with generated `.tbd` link stubs
  (`sdk/gen-alias-tbd.sh`) so programs record the real Mac names.
- **CG objects are Objective-C objects** (`GColor`, `GPath`, `GContext`,
  `GFont`, `GLine`, ...), so `CFRetain`, `CFRelease` and `CFEqual` work on
  them and they can sit in `NSArray`s.
- **Coordinates.** A CG context's origin is the bottom left with y going up;
  Cairo's is the top left with y going down. Each context keeps a base
  transform (`[1 0 0 -1 0 height]`) under the user's CTM, and
  `CGContextGetCTM` reports the CTM without it, as on a Mac (identity for a
  new bitmap context). A bitmap's first row in memory is its top, as on a
  Mac. Arcs, ellipses and rounded rectangles become Bézier curves when they
  are added, so `CGPathApply` reports curves as it does on a Mac.
- **Bitmap layouts.** Cairo's own layout (32-bit premultiplied ARGB in host
  order, which is `kCGImageAlphaPremultipliedFirst |
  kCGBitmapByteOrder32Little` on Intel, the same with the alpha byte
  skipped, and 8-bit alpha only) is drawn into the caller's memory directly.
  Every other supported layout (RGBA, i.e. `kCGImageAlphaPremultipliedLast`,
  the most common in Mac code; big-endian ARGB; 8-bit grey) is drawn in a
  Cairo copy and converted in and out around each drawing call. Supported:
  8 bits per component, RGB with alpha or a skipped byte, grey, alpha only.
  16-bit, float and CMYK bitmaps give `NULL` with the Mac's "unsupported
  parameter combination" message.
- **Colour.** Everything is drawn as sRGB with no colour management: a
  colour's components are used as sRGB values whatever space they are in
  (grey and CMYK are converted simply).
- **Text.** A `CTFont` is a Pango font loaded at an absolute size in points
  in a Pango context at 72 dpi with metric hinting off, so one point is one
  unit of user space and widths scale exactly with size. Metrics, glyphs,
  advances and glyph boxes come from HarfBuzz in font units. Mac font names
  are matched to the system's fonts: Helvetica, Helvetica Neue, Arial, SF
  (`.SFNS...`, `.AppleSystemUIFont`), Lucida Grande, Geneva and others ask
  for `sans-serif`, which freemac's fontconfig maps to Inter; Menlo, Monaco,
  Courier and SF Mono ask for `monospace`; Times, Georgia and Palatino for
  `serif`. Weights and italics are read from the name (`Helvetica-Bold`,
  `HelveticaNeue-LightItalic`). The font then reports its real name
  (`Inter`, `Inter-Bold`), never the Mac name it was asked for.
  `CTFontCreateUIFontForLanguage` gives the Mac's documented default sizes
  (13 pt for the system font).
- **Lines and frames** are Pango layouts built from the attributed string
  (font, colour, colour from the context, kerning, underline), with a map
  between the string's UTF-16 indexes and Pango's UTF-8 byte offsets.
  `CTLineDraw` and `CTFrameDraw` draw at the text position (the text
  matrix's translation, as on a Mac), flipping y locally so glyphs stand
  upright. Pango shapes with HarfBuzz and falls back to other installed
  fonts for missing characters (emoji, for example), which Core Text also
  does. Frames lay lines out from the top of the rectangle down and stop at
  the last line that fits.
- **NSAttributedString** joined Foundation (`foundation/NSAttributedString.m`):
  a string plus a list of runs (length and attribute dictionary), merged when
  neighbours are equal, with the Mac's rules for what new text inherits.
  `CFAttributedString` calls work on the same objects.

### M3 report (2026-11-20)

**What works now.** A Mac program can draw with Core Graphics and Core
Text into bitmaps: shapes, paths, colours, transforms, clipping, gradients,
images (including PNG files), and text in the system's fonts, laid out in
lines and wrapped in rectangles. `make check` runs 38 tests (31 before M3),
all passing. The new ones:

| Test | Proves |
| --- | --- |
| `foundation_attributed` | `NSAttributedString` and `NSMutableAttributedString`: adding, setting and removing attributes, replacing text (what the new text inherits), appending, deleting, effective ranges, substrings, copies, enumeration forwards and in reverse, and `CFAttributedString` from C |
| `graphics_geometry` (also as `graphics_appservices`, linked under ApplicationServices' name) | `CGRect` functions (standardizing, union, intersection, inset, integral, divide, containment, null and infinite rectangles), affine transforms (make, translate, scale, rotate, invert, concatenate, apply to points and rectangles), dictionary forms |
| `graphics_drawing` (also with chained fixups) | RGBA bitmap contexts checked pixel by pixel: filled rectangles and ellipses where y-up puts them, stroked lines, colours with alpha and a global alpha, save and restore, translate, scale and rotate, `CGContextGetCTM`, clipping and its bounding box, even-odd fill, clearing, linear gradients (rising, half-way grey in the middle, the before/after options) and radial ones, an image from one context drawn into another the right way up and cropped, a PNG decoded with its colours and transparency, the BGRA, xRGB, grey and alpha-only memory layouts, `NULL` for an unsupported layout, path elements (lines, quadratic curves, arcs as curves), bounding boxes, containment, `CGPathIsRect`, transformed copies, rounded rectangles, `CGContextAddArcToPoint`, copying the context's path, and colours |
| `graphics_text` | Helvetica and the system font are the same family, Menlo and SF Mono the same monospace one; default sizes; bold and monospace traits; a bold copy; metrics that double with the size; glyphs and advances; glyph boxes and outlines on the baseline; a line's width, ascent, offsets and hit testing; drawn text landing inside its image bounds above the baseline and nothing below the descent; red text drawn red; truncation; a framesetter's suggested size; a frame's lines going down the rectangle in order, starting at the top, with all ink inside it; a short frame showing one line; centred paragraphs |
| `Cairo loaded only when drawing` | a Foundation-only program doesn't load Cairo; a drawing program does |

Text tests check properties that hold for any font (sizes scale, ink lands
where it should, Mac names map to the right kind of font) rather than exact
pixel widths, so they pass with whatever fonts a machine has. They were
also checked by eye: text stands upright on its baseline, wraps inside its
frame and starts at the top; arcs go the documented way round.

**Design notes for the next session.**

- Sources: `graphics/GInternal.h` (shared types), `host.h` (the Linux calls),
  `CGGeometry.m`, `CGColor.m`, `CGPath.m` (paths and the shape builders
  shared with contexts), `CGImage.m` (pixel layouts, data providers, images,
  gradients), `CGContext.m`, `CoreText.m`. Public headers are in
  `sdk/include/CoreGraphics/`, `CoreText/` and `ApplicationServices/`.
- For M4: `GContextCreateWithSurface(cairo_surface_t *, height)` (exported
  from CoreGraphics) makes a context on any Cairo surface; AppKit will use
  it for window contents. AppKit's `NSFont` and `NSColor` can sit on
  `GFont` and `GColor`: Core Text already accepts the `NSFont` key (it is the
  same string as `kCTFontAttributeName`) and any colour object that answers
  `-CGColor`, under `NSColor` or `CTForegroundColor`.
- Adding a Linux call means declaring it in `graphics/host.h`; the allow
  list and link stub follow from that.
- Programs link Core Text, Core Graphics and CoreFoundation separately, as
  on a Mac (none of them re-exports the others).
- `__sincos_stret` and `__sincosf_stret` (clang on a Mac turns `sin(x)` and
  `cos(x)` of the same x into one call) were added to Ferry's libSystem.

**What isn't done yet (and why).**

- Not written: transparency layers, patterns, masks (`CGImageMaskCreate`,
  `CGContextClipToMask`), `CGContextReplacePathWithStrokedPath`, PDF
  contexts and documents, `CGFont` and the old CG text calls
  (`CGContextShowText`...), `CTRun` and `CTLineGetGlyphRuns`, font
  descriptors and collections, font name lists, vertical text, and
  ImageIO (so only PNG images can be read, through
  `CGImageCreateWithPNGDataProvider`; no JPEG, and nothing can be written).
- Simplifications: no colour management (see above); a radial gradient
  drawn with only one of the before/after options extends both ends;
  `kCGBlendModePlusDarker` draws as normal; justified text is left-aligned;
  a text frame that isn't a rectangle uses its bounding box; truncation
  always uses "…" (a custom token is ignored); `CTFontGetBoundingBox` is an
  estimate (HarfBuzz doesn't expose the font's own box); clip text drawing
  modes draw without clipping; line spacing in frames is Pango's (ascent
  plus descent), which can be a little tighter than a Mac's.
- Bitmaps in a layout Cairo doesn't have are converted around every
  drawing call, which is slow for big bitmaps; drawing in
  `kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little` avoids it.
- Fonts: the font a Mac name maps to depends on what the machine has; on
  freemac that is Inter, DejaVu Sans Mono and DejaVu Serif (or Noto, if
  installed). The real Mac fonts are never used or shipped.
- Still no threads, so the shared Pango context and caches have no locks.

**What's next.** M4, the AppKit minimum on Wayland: `NSApplication`,
`NSWindow`, `NSView` with `drawRect:` on the M3 contexts, events, `NSFont`
and `NSColor`, a few controls. The first M4 task is to choose how windows
reach Wayland (directly with libwayland and xdg-shell, or through GTK) and
record the choice and the reason here.

## M4: the AppKit minimum

### Decision: windows go through GTK 3, not raw libwayland

Ferry's AppKit opens its windows with this system's GTK 3 (`libgtk-3.so.0`,
`libgdk-3.so.0`), called directly like Cairo and Pango, and draws every
window's contents itself with the M3 Core Graphics. GTK is used only as a
window and input layer: no GTK widgets appear inside a Mac window. Reasons:

- freemac already ships GTK 3 and runs Wayfire, which prefers server-side
  decorations, so a GTK window gets the same title bar, borders and
  resizing as every other freemac app with no work from Ferry.
- Raw libwayland plus xdg-shell would mean writing, and keeping working,
  things GTK already does well: shared-memory buffers, frame callbacks,
  output scale (HiDPI), cursors, keyboard maps (xkbcommon), input methods,
  clipboard, drag and drop and file choosers. The last few are M7 work,
  and GTK has them ready.
- GTK draws with Cairo, which is what M3 already uses, so a window's
  backing image goes to the screen with no conversion.
- It also works on X11 (with `DISPLAY`) for free, which helps testing.

The cost is one more library (about 6 MB, already on freemac) and GTK's
own main loop, which Ferry drives from its run loop (below) rather than
handing control to `gtk_main`.

### Design

- Sources are in `ferry/appkit/` (Objective-C, built into
  `frameworks/AppKit.framework/AppKit`). `Cocoa` is an alias for AppKit in
  the loader, and `Cocoa.tbd` lists AppKit, Foundation and Core Graphics, so
  `-framework Cocoa` links like on a Mac. Headers:
  `sdk/include/AppKit/AppKit.h` and `sdk/include/Cocoa/Cocoa.h`.
- **Host calls.** `src/host.c` now opens two groups of Linux libraries on
  first use: "drawing" (Cairo, Pango, HarfBuzz, GLib) and "windows" (GTK and
  GDK, for `gtk_`/`gdk_` names, declared in `appkit/gtk.h`). A drawing-only
  program never loads GTK (a test checks this). If a library is missing,
  Ferry says which one.
- **Windows.** Each `NSWindow` keeps a backing image (a Cairo image surface
  at the screen's scale) and a Core Graphics context on it
  (`GContextCreateWithSurface`). Views draw into it with `drawRect:`; a
  `GtkDrawingArea` copies it to the screen. The window frame equals its
  content rectangle, because the compositor draws the title bar. Wayland
  doesn't let apps place windows, so `setFrameOrigin:` is remembered but
  has no effect on screen.
- **No display.** If neither `WAYLAND_DISPLAY` nor `DISPLAY` is set (or GTK
  can't connect), AppKit still works off screen: windows draw into their
  backing images, events can be posted, `NSScreen` reports 1440x900. The
  off-screen tests rely on this.
- **Run loop.** M2's `NSRunLoop` gained a poll hook
  (`FerryRunLoopSetPollHook`), and AppKit installs one that runs GLib's main
  context (prepare, query, poll, check, dispatch) inside the run loop's own
  `poll`. So timers, `performSelector:afterDelay:`, run-loop sources and GTK
  events all wake the same loop, and `[NSApp run]` is the Mac's loop, not
  `gtk_main`.
- **Events.** GTK signals become `NSEvent`s in the application's queue;
  `nextEventMatchingMask:` redraws windows that need it before waiting.
  `NSWindow` routes mouse events to the view under the pointer (and keeps
  the view a drag started in), key events to the first responder, and walks
  the responder chain. Clicks are counted by Ferry. Linux key codes map to
  the Mac's virtual key codes; arrows and function keys use the Mac's
  `NSUpArrowFunctionKey` range.
- **Modifier keys.** Alt is Option. Super is Command. Ctrl is also Command,
  because on freemac the Strata command key sends Ctrl to apps while the
  Command (Super) key is held, and Linux users expect Ctrl+C. Setting
  `FERRY_CONTROL_KEY=control` makes Ctrl the Mac's Control key instead.
- **Fonts and colours.** `NSFont` is a subclass of Core Text's font class,
  and Core Text creates `NSFont` objects when AppKit is loaded, so `CTFontRef`
  and `NSFont *` are the same object, as on a Mac. `NSParagraphStyle` is
  Core Text's paragraph style the same way. `NSColor` holds sRGB components
  and hands out a `CGColor`. Named system colours (`controlTextColor`,
  `controlAccentColor`...) are Ferry's own palette, not Apple's values.
- **Controls** are Ferry's own drawing (rounded rectangles, a blue default
  button, check boxes and radio buttons, a focus ring), not imitations of
  Apple artwork. There is no `NSCell`: `NSButton` and `NSTextField` draw and
  track themselves, without nested event loops.
- **Text fields** edit in place: typing, Backspace and Delete, arrows,
  Option-arrows by word, Command-arrows to the ends, Shift to select,
  Command-A, placeholder text, secure fields (bullets), and wrapping labels.
  Keys go through `interpretKeyEvents:` and the Mac's standard key bindings
  (`moveLeft:`, `deleteBackward:`, `insertNewline:`...), so a subclass can
  override the same methods it would on a Mac.
- **Keyboard navigation.** Tab and Shift-Tab move between key views (in
  reading order if the app set none); Return presses the default button
  and Escape the Cancel one. Menus aren't shown yet, but `NSMenu` and
  `NSMenuItem` exist, are validated, and their key equivalents work, so
  Command-Q, Command-W and an app's own shortcuts do what the app set up.
- **Geometry** (`NSRect`, `NSPoint`, `NSMakeRect`, `NSStringFromRect`...)
  moved into Foundation, where it is on a Mac, as typedefs of the CG
  structures; `NSValue` holds points, sizes, rectangles and edge insets.

### M4 report (2026-11-20)

**What works now.** A Mac program written in code (no nib) can open
windows on freemac's desktop, draw in them with `drawRect:`, and respond to
the mouse and keyboard: buttons (push, check box, radio groups, default
and Cancel buttons), editable and secure text fields, labels, custom views,
flipped views, autoresizing, key equivalents through `NSMenu`, the
responder chain, the window delegate (`windowShouldClose:`,
`windowWillClose:`, resize and focus notifications) and
`applicationShouldTerminateAfterLastWindowClosed:`. Windows follow the
screen's scale, so they are sharp on HiDPI. `make check` runs 41 tests (38
before M4), all passing. The new ones:

| Test | Proves |
| --- | --- |
| `appkit_views` (built with `-framework Cocoa`) and `appkit_views_appkit` (with AppKit, Foundation, Core Graphics and Core Text linked separately) | Off screen: `NSRect` functions and strings, `NSValue` geometry; view trees, frames and bounds, flipped and unflipped coordinate conversion, hit testing, autoresizing; `drawRect:` checked pixel by pixel through `cacheDisplayInRect:`; `NSBezierPath`, `NSColor`, `NSFont` (and that it is a `CTFont`), string drawing; buttons, check boxes and radio groups by posted mouse events; typing, selection, word movement and deletion in a text field; Tab and Shift-Tab; menu key equivalents with validation; the responder chain and `sendAction:to:from:`; `[NSApp run]` with a timer and an application event, `stop:`; closing a window |
| `appkit_window` | On a real Wayland display (a headless Weston started by the test): a window shows, is drawn, is resized and redrawn at the new size, closes through its delegate, and the app terminates after the last window closes. Skipped, with a message, if `weston` isn't installed |
| `Cairo loaded only when drawing` | now also checks that a drawing program doesn't load GTK |

It was also checked by eye under Weston at scale 1 and 2: a decorated
window with a text field (selection and focus ring), a blue default button,
a check box, radio buttons, a wrapping label and a flipped view, all drawn
where they should be.

**What isn't done yet (and why).**

- **Nibs.** `NSApplicationMain` starts the app but can't load
  `MainMenu.nib` yet; it says so. That is M5, so most real apps don't start
  yet.
- **Menus aren't shown.** There is no menu bar on screen (freemac's global
  menu is the desktop's business; M7 can export menus to it). Key
  equivalents work.
- Not written: `NSCell` and its subclasses, `NSImage` and `NSImageView`,
  `NSScrollView`, `NSTextView`, `NSTableView`, `NSStackView` and Auto
  Layout, alerts and sheets, Open/Save panels, the pasteboard and drag and
  drop, input methods (text fields take what
  the keyboard layout types, not composed text from an IME), and
  accessibility. A few stand-ins (`lockFocus`, `scrollPoint:`, the About
  panel) print a one-time "not supported yet" warning.
- Simplifications: a window redraws in full whenever any part needs it;
  `lockFocus` does nothing and `NSBezierPath setClip` adds to the clip
  rather than replacing it; window positions are
  ignored on Wayland; `runModalForWindow:` ignores events for other windows
  but the compositor doesn't know the window is modal; colours aren't managed (all
  sRGB).
- Under headless Weston GTK prints a harmless warning about the seat on
  stderr; the test ignores stderr.

**What's next.** M5: load compiled nib files (`NSKeyedArchiver` archives,
`.nib` bundles in an app's Resources), so that `NSApplicationMain` can
build `MainMenu.nib` and an app's windows from Interface Builder, with
outlets, actions and bindings of the simple kind.

## M5: nib files

### What a nib is

A compiled Mac nib (what Xcode makes from a `.xib`, in an app's
`Resources`, often inside `Base.lproj` or a language's `.lproj`) is a
keyed archive: a property list written by `NSKeyedArchiver`, with
`$archiver`, `$version`, `$top` and `$objects`, where objects refer to each
other by UID and each names its class. A nib is either one such file or a
folder holding `keyedobjects.nib`. Its top object, `IB.objectdata`, is an
`NSIBObjectData` listing the nib's root (File's Owner), every object with
its parent, the connections (outlets and actions) and the windows to show
at launch. Interface Builder stores stand-ins for some objects:
`NSCustomObject` (File's Owner, First Responder, the Application, the app's
own objects such as its delegate), `NSCustomView` and `NSClassSwapper`
(views and controls of the app's own classes) and `NSWindowTemplate`
(each window).

### Design

- **Foundation** gained `NSCoder`, `NSKeyedArchiver` and
  `NSKeyedUnarchiver` (`foundation/NSCoder.m`), with `NSCoding` for
  strings, arrays, dictionaries, sets, data, dates, numbers, `NSNull`,
  `NSURL`, `NSValue` (points, sizes, rectangles, ranges) and
  `NSAttributedString`. Secure decoding checks the allowed classes. An
  object of a class the program doesn't have is decoded as the nearest
  superclass the archive names, with a warning. The binary property-list
  writer learned UIDs. Archives are written in binary by default, or XML.
- **AppKit**: `appkit/NSNib.m` has the stand-ins, the connectors and
  `NSNib`; `appkit/NSCell.m` has `NSCell`, `NSActionCell`, `NSButtonCell`,
  `NSTextFieldCell` and `NSSecureTextFieldCell`. `NSView`, `NSControl`,
  `NSButton`, `NSTextField`, `NSMenu`, `NSMenuItem`, `NSColor` and `NSFont`
  can be decoded from a nib.
- **Cells.** Ferry's controls still draw and keep their state themselves
  (M4). A nib stores a control's settings in its cell, so a control loaded
  from a nib copies them from the cell, and keeps the cell for `-cell`.
- **Loading** (`-[NSNib instantiateWithOwner:topLevelObjects:]`):
  1. Decode the archive.
  2. Replace the stand-ins: File's Owner becomes the owner, First Responder
     becomes nil (an action with no target, which goes up the responder
     chain), the Application becomes `NSApp`, and anything else becomes a
     new object of its class made with `-init`. Custom views are made with
     `-initWithFrame:` and swapped classes with `-initWithCoder:`, as on a
     Mac. Each window template becomes its window as it is decoded.
  3. Make the connections. Outlets use the setter, or an instance variable
     of that name, as key-value coding does. An outlet the object doesn't
     have is reported rather than crashing. Actions set the target and
     action. "User Defined Runtime Attributes" are set too.
  4. Set the main menu and the Windows menu from the menus named
     `_NSMainMenu` and `_NSWindowsMenu`.
  5. Send `awakeFromNib` to every object the nib made, then to the owner.
  6. Show the windows marked visible at launch.
- `NSApplicationMain` loads the main nib named by `NSMainNibFile` in
  `Info.plist`, with `NSApp` as its owner, before running. `NSBundle`'s
  `loadNibNamed:owner:topLevelObjects:` (and the older
  `+loadNibNamed:owner:`) find a nib through the bundle's resources,
  including `Base.lproj` and the user's language.
- **Sources.** Keyed archives follow Apple's public documentation of
  `NSKeyedArchiver`/`NSKeyedUnarchiver` and of property lists. Nib loading
  follows Apple's documentation of `NSNib`, File's Owner, outlets, actions
  and `awakeFromNib`. The names of the stand-in classes and their keys
  (`NSWindowRect`, `NSvFlags`, `NSCellFlags`...) and the meaning of their
  flag bits follow descriptions of the format published by developers and
  by the GNUstep project. No code was copied from GNUstep, Darling or
  Apple, and no Apple nib is in the repository: the test nibs are written
  by our own script (`tests/appkit/make_nibs.py`) with Python's plistlib.

### M5 report (2026-11-20)

**What works now.** An app bundle whose `Info.plist` names a main nib
starts with `NSApplicationMain`. It gets its menu bar's menus (with their
keyboard shortcuts), its application delegate, its windows with their
views, buttons, check boxes, text fields, secure fields and labels, its own
custom view and control classes, and its outlets and actions connected,
then `awakeFromNib` and `applicationDidFinishLaunching:`. A program can
load more nibs with `NSNib` or `NSBundle`. Keyed archives also work on
their own (for apps that save documents or settings with
`NSKeyedArchiver`). `make check` runs 43 tests (41 before M5), all
passing. The new ones:

| Test | Proves |
| --- | --- |
| `foundation_archive` | Reading an archive made by another program (`archive.bplist`, written with Python's plistlib by `make_archive.py`): strings, numbers, booleans, arrays, sets, dates, data, mutable strings, rectangles, attributed strings with two runs, URLs, an object shared in two places, an object that refers to itself, a class the program doesn't have. Secure decoding refusing the wrong class. Junk data giving an error, not a crash. Writing and reading back a graph of objects (sharing and loops kept, mutable stays mutable, `classForKeyedArchiver`), the archive's layout, XML output and class renaming both ways |
| `appkit_nib` | `NibApp.app`, started by `NSApplicationMain` from `Base.lproj/MainMenu.nib`, with no display: the main menu, its submenus and shortcuts; the delegate connected to `NSApp`; ten outlets; the window's title, size, minimum size and style; each view's class, frame and autoresizing; the text field's text, placeholder, font and switches; the default button (Return), its target and action; a check box; a custom view made with `initWithFrame:` and given runtime attributes; a swapped button class; a wrapping label; the key-view loop; the custom view's colour drawn in the window; button actions, the check box, Command-H and Command-Q through the menu, which quits. Then `Panel.nib` (the folder form) loaded with its own owner: top-level objects, a panel not shown, `awakeFromNib` order, and warnings (not crashes) for a missing class, a missing outlet and a missing nib |

It was also checked by eye on a headless Weston display: the window from
the nib draws as it should (screenshot attached to the M5 report).

**What isn't done yet (and why).**

- **Not yet tried with nibs made by Xcode.** The test nibs are written by
  our own script, following the published descriptions of the format.
  Ferry can't use Apple's tools to make nibs here, and the rules say no
  Apple files in the repository. Real nibs carry many more keys and
  classes than the tests, and some flag bits (in `NSCellFlags`,
  `NSButtonFlags`) may be read wrong. A key or class Ferry doesn't know is
  skipped or warned about, so a real nib should load with some settings
  missing rather than crash, but that is unproven. Trying a few real
  apps' nibs is the first job of M6.
- **Not read:** storyboards (`NSMainStoryboardFile` warns), the newer
  `NIBArchive` container (says so), Cocoa bindings (skipped, with a
  warning), images in nibs (Ferry has no `NSImage` yet; image names are
  kept), toolbars, and classes Ferry doesn't have (`NSScrollView`,
  `NSTableView`, `NSTextView`, `NSPopUpButton`, `NSBox`, `NSImageView`,
  `NSStackView`, `NSTabView`, `NSSplitView`, `NSWindowController` and
  `NSViewController` and so on). Such objects are left out with a
  warning, which is what most real nibs will hit first.
- **Writing AppKit objects** to archives is partial: views, menus, colours,
  fonts and cells have `encodeWithCoder:`, but controls made in code have
  no cell, so their titles aren't written. Apps rarely archive views.
- The window position in a nib is ignored on Wayland, as in M4.
- Auto Layout constraints in nibs are ignored; views keep their frames and
  autoresizing masks.

**What's next.** M6: real apps, with a compatibility table in
`docs/ferry-compat.md`. The first step is trying real nibs; the next is
the AppKit classes they need most (likely `NSWindowController`,
`NSViewController`, `NSImage`, `NSBox`, `NSPopUpButton`, `NSScrollView`
and `NSTextView`).

## M6: real apps

Dean chose the apps to aim for: small open-source Objective-C apps with
Intel builds. Seven were downloaded from their GitHub release pages and run
here without being added to the repository (they are third-party code, and
their nibs hold Apple colour profiles): Hex Fiend, Flycut, KeyCastr,
ShiftIt, Spectacle, MacPass and Gas Mask. `docs/ferry-compat.md` has the
table of how far each gets. Work went app by app: run it, find the first
thing that stops it, fix that if it is general, run it again.

### What stopped them first, and the fixes

- **Every app links a framework Ferry doesn't have** (Carbon, IOKit,
  Security, WebKit, Quartz, CloudKit...). Ferry stopped at load. Now
  (`src/loader.c`) a missing `/System/Library` framework or `/usr/lib`
  library is named once and skipped. Its functions become the usual stubs
  that stop the program with their name if called. Its Objective-C classes
  are bound to nil, as a Mac binds a weakly linked class an older system
  lacks (a stub there would be read as a class and crash); the count is
  printed, and `FERRY_VERBOSE=1` lists them. A class of the app's own built
  on a missing one is left out with its name (`src/objc/runtime.c`), and a
  message sent to it later stops the program with both names rather than
  looping. A missing variable named like one of Apple's string constants
  (`NS...Notification`, `NS...Key`, `kAX...`) gets a constant string
  holding its own name, which is what most of them hold on a Mac.
- **Nibs from current Xcode are `NIBArchive` files**, not keyed archives
  (all of Hex Fiend's, KeyCastr's and MacPass's). `appkit/ANibArchive.m`
  is an `NSCoder` that reads them: a header with four tables (objects,
  keys, values, classes), seven-bit variable-length numbers whose last byte
  has the top bit set, typed values (integers of four sizes, booleans,
  float, double, bytes, nil, object references), strings and data under
  `NS.bytes`, and arrays, sets and dictionaries as repeated
  `UINibEncoderEmptyKey` values. It feeds the same `initWithCoder:`
  methods as M5's keyed archives, so nothing else changed. The format was
  worked out from developers' published notes and by reading the real
  nibs' structure with a small script (kept outside the repository).
- **Grand Central Dispatch** (`src/objc/dispatch.c`, header
  `sdk/include/dispatch/dispatch.h`): every app calls `dispatch_once` or
  `dispatch_async`. Ferry runs a program on one thread, so all queues run
  their work on it, in order, from Foundation's run loop (or
  `dispatch_main`). That keeps what programs rely on: a serial queue runs
  one block at a time in order, `dispatch_sync` returns after its block
  ran. A semaphore or group wait runs queued work until what it waits for
  happens; if nothing could, Ferry says so and stops instead of hanging.
  Dispatch objects are Objective-C objects, so ARC manages them. Covered:
  queues (serial, concurrent, global, main, suspend and resume, labels,
  specific values, target queues), `dispatch_async`/`sync`/`after`/`apply`/
  `once` and the `_f` forms, groups, semaphores, timer sources and the
  data-merging sources; other source types say they won't fire.
- **Libraries built before Mac OS X 10.6** (ShiftIt's Sparkle, from 2011)
  have no `LC_DYLD_INFO`: their fixups are relocation entries (local ones
  slide, external ones bind a symbol, at offsets from the first writable
  segment), their imports sit in symbol-pointer sections named by the
  indirect symbol table, and their exports are only in the symbol table.
  The loader now reads all three. Their compiler also sent messages
  through `__objc_msgrefs` pairs (`objc_msgSend_fixup`); the runtime
  registers those selectors and `msgsend.S` has the `_fixup` entry points.
- **Smaller things the apps hit**, each fixed where the app hit it:
  `valueForKeyPath:`/`setValue:forKeyPath:`; `NSValueTransformer` with the
  named transformers (negate, is nil, is not nil, unarchive from data) and
  transformers found by class name; Cocoa bindings
  (`appkit/NSKeyValueBinding.m`: `bind:toObject:withKeyPath:options:`
  records the binding and sets the bound value once, `infoForBinding:`,
  `exposeBinding:`; Foundation has no key-value observing yet, so changes
  aren't followed); `NSUserDefaults` through key-value coding;
  `+[NSValue valueWithNonretainedObject:]`; `initWithContentsOfFile:` and
  `initWithContentsOfURL:` for arrays and dictionaries; `atexit` (not a
  symbol of glibc itself); `formatter`, `allowsEditingTextAttributes` and
  `importsGraphics` kept on controls; `colorWithPatternImage:` giving plain
  grey until there is `NSImage`.

### M6 report (2026-11-22)

**What works now.** Five of the seven apps start (Hex Fiend needs Swift
and Gas Mask an older start-up format), and four of those get through
`NSApplicationMain` and their main nib into their own launch code. All 53 nib files in them load (16 in Hex Fiend, 30 in MacPass,
the rest one or two each), in both of Xcode's formats, with the windows,
panels, menus, buttons, labels and text fields Ferry has, and a warning for
each class it hasn't. No app runs all the way yet; `docs/ferry-compat.md`
says what stops each one. `make check` runs 48 tests (43 before M6), all
passing. The new ones:

| Test | Proves |
| --- | --- |
| `dispatch` | Dispatch from plain C: queue labels, `dispatch_once` once only, `dispatch_async` and `_f` in order, `dispatch_sync` at once, a group of work on a global queue with a wait and a notify, a semaphore signalled from queued work and one timing out, a suspended queue holding its work until `dispatch_after` resumes it, `dispatch_apply`, queue-specific values, a repeating timer source cancelled after three firings with its cancel handler, `dispatch_main` |
| `foundation_dispatch` | Dispatch with Foundation and ARC: work hopping from a queue back to the main queue on the run loop, a queue freed with its owner (a weak reference turns nil), `dispatch_after` waking `CFRunLoopRun` after the right time, dispatch and run-loop blocks sharing the loop |
| `foundation_missing` (+ message check) | A program linked against a framework that doesn't exist (`Imaginary.framework`, only a `.tbd` for the linker): it starts, the framework's class is nil, the program's subclass of it is left out, its notification name and key constants hold their names and work as dictionary keys, and calling its function stops the program with the function's name; each step's message checked |
| `appkit_bindings` | Key paths both ways; the named value transformers, one found by class name, and data through the unarchiving transformer and back; `valueWithNonretainedObject:`; arrays and dictionaries read from a file, mutable ones staying mutable; a text field's value and a button's enabled state bound to an object, a binding to a missing key leaving the property alone, `infoForBinding:`, `exposedBindings`, `unbind:`; `NSUserDefaults` by key-value coding |
| `appkit_nib` | now also loads `PanelArchive.nib`, the M5 panel written in the `NIBArchive` form by `make_nibs.py`, and checks it gives the same objects, frames, outlets and `awakeFromNib` calls as the keyed-archive copy |

**What isn't done yet (and why).**

- **No real app is usable yet.** Each one stops at the next missing piece
  (see `docs/ferry-compat.md`). The pieces that come up most: `NSImage`;
  exceptions that can be caught (Ferry has no Mach-O unwinder, so the first
  `@throw` stops the program); `NSWindowController`, `NSViewController` and
  the document classes; `NSScrollView`, `NSTableView`, `NSTextView`,
  `NSPopUpButton`, `NSBox` and the other views nibs use; `NSInvocation`;
  `NSAlert`, `NSWorkspace`, `NSStatusBar`.
- **Flycut crashes** on a bad object pointer during its launch code; not
  traced yet. It is the only app here that crashes rather than stopping
  with a message.
- **Some apps' core features can't work on Wayland as written**: global hotkeys (Carbon's `RegisterEventHotKey`), watching other apps' key presses (KeyCastr) and moving other apps' windows through the Accessibility API (ShiftIt, Spectacle). Those need a desktop-side service, and are out of M6's scope. (Global hotkeys and moving other apps' windows came in freemac 1.215, Ferry 0.41.0, through Strata; watching other apps' key presses stays out of reach.)
- **One thread.** Dispatch work never runs in parallel, and a program that
  starts a thread (`pthread_create`, `NSThread`) still stops there. Programs
  that wait for another thread without dispatch would stop too.
- **Bindings don't follow changes**, because Foundation has no key-value
  observing yet.
- **Old start-up format.** Gas Mask's program uses `LC_UNIXTHREAD`
  (Mac OS X 10.7 and earlier), which the loader doesn't run yet.
- The old-relocation loading was tested on one real library (ShiftIt's
  Sparkle) only, because current linkers can't produce that format for a
  test.

**What's next.** M7 was planned as polish (Dock icons, Open/Save panels,
clipboard, drag and drop, scaling). Given what the apps need, I'd suggest
starting it with `NSImage`, catchable exceptions and `NSWindowController`/
`NSViewController`, which every app here reaches before any polish.

## M7: what the apps needed, then polish

M6 showed every app reaching `NSImage`, a caught exception or a window
controller before any of the planned polish would matter, so M7 did those
first (Dean: "Do whatever is best"), then the polish.

### Design

- **Images** (`appkit/NSImage.m`, `appkit/NSImageView.m`,
  `graphics/ImageIO.m`). Files are decoded by this system's GdkPixbuf
  (PNG, JPEG, GIF, TIFF, BMP, ICO, `.icns`) and PDF pages are drawn by
  Poppler, both new optional groups in `src/host.c` (quiet when missing).
  An `NSImage` holds representations: bitmaps (`NSBitmapImageRep`, which
  caches its `CGImage`), PDF pages (`NSPDFImageRep`) and drawing blocks
  (`NSCustomImageRep`); drawing picks the best one for the destination's
  pixels. `imageNamed:` looks in the registry, the app bundle (with `@2x`
  files) and then at a few standard images Ferry draws itself (never
  Apple's artwork); names ending in `Template` tint. Image I/O's
  `CGImageSource` calls are served from Core Graphics. Fixed on the way: a
  bitmap context's contents were wiped when an image was made from it.
- **Exceptions** (`src/objc/exception.c`, `src/objc/unwind.S`). Ferry's
  own two-phase unwinder, as the Itanium C++ ABI describes: the throw
  captures the registers, the search phase walks the frames with each
  image's compact unwind entries (frame-pointer, frameless with the stack
  size in the entry or in the code, and DWARF), reads each function's
  table of `@catch` clauses (the LSDA) and matches the exception's class;
  the cleanup phase runs `@finally` blocks and lands in the handler. An
  exception nobody catches goes to the uncaught-exception handler, where
  Foundation prints the Mac's "Terminating app due to uncaught exception"
  message; `NSApplication`'s event loop catches what an app's event
  handling throws, reports it and carries on, as a Mac app does. Only
  frames of Mac code can be unwound.
- **Controllers** (`appkit/NSViewController.m`). A window controller loads
  its window from its nib when first asked, and is the window's next
  responder; a view controller loads the nib named after its class (or its
  `nibName`), and sits between its view and the view's superview in the
  responder chain. `windowWithContentViewController:` makes a window
  around one. Sheets, modal windows and popovers presented by a view
  controller open a window of their own, with a warning.
- **Clipboard** (`appkit/NSPasteboard.m`). Pasteboards are Ferry's own
  objects; the general one also talks to GTK's clipboard: text written to
  it goes there, and when another app has copied something, the next read
  takes its text, files or image. Text fields cut, copy and paste.
- **Open and Save panels** (`appkit/NSSavePanel.m`): GTK's file chooser
  (`GtkFileChooserNative`, so the desktop's own through a portal where
  there is one), with filters from the allowed types. With no display, a
  panel answers Cancel, or the paths in `FERRY_PANEL_ANSWER`.
- **Drag and drop** (`appkit/NSDragging.m`): each window's GTK drawing area
  becomes a drop target once something in it registers types; files and
  text dropped from other apps go on the drag pasteboard and through the
  `NSDraggingDestination` messages. Dragging out of a Ferry window is not
  done.
- **Dock icons**: an app bundle with an icon, started on a display, writes
  a hidden desktop entry named after its bundle identifier (its Wayland app
  id) and its icon as a PNG into `~/.local/share`, which is how a Wayland
  dock finds an app's icon (`FERRY_NO_DESKTOP_ENTRY=1` turns it off). Under
  X11 the icon is also the windows' own.
- **Scaling**: windows were already drawn at the screen's whole-number
  scale; M7 adds the conversions between points and pixels
  (`convertRectToBacking:` and friends, `backingAlignedRect:options:`) and
  tells windows and views when their scale changes.

### M7 report (2026-11-23)

**What works now.** A Mac program can load and draw images, catch
exceptions, use window and view controllers with their own nibs, copy and
paste (with other apps too), ask for files with the system's Open and Save
panels, take files dropped on it, and show its icon in the dock. In the
seven apps from M6, 160 of the 162 image files load and draw, and Flycut
no longer crashes. `make check` runs 60 tests (48 before M7), all passing.
The new ones:

| Test | Proves |
| --- | --- |
| `foundation_trycatch` (three builds: ARC, `-O2 -fomit-frame-pointer`, `-O0` without ARC) | `@catch` by class and by `id`, the first matching clause winning, a string thrown, `@finally` with and without an exception, `@throw;` rethrowing, exceptions through Foundation's own frames (a block called by `enumerateObjectsUsingBlock:`), `NSArray`'s range exception, `@synchronized` unlocking on the way out, `NS_DURING`/`NS_HANDLER`, a thousand in a row, and values in callee-saved registers surviving the unwind, over frame-pointer, frameless and DWARF frames |
| `appkit_report` (+ message check) | An exception raised in the event loop (from a timer) is reported and the app keeps running |
| `appkit_image` | An image drawn with `lockFocus`, written as PNG, JPEG, TIFF and BMP into the test's own app bundle and read back, unreadable data refused, `imageNamed:` finding a file and its `@2x` twin, drawing scaled, from part of the image, into a flipped context and at half strength (checked pixel by pixel), a PDF page as an image, standard and template images (tinted), the app icon, an image view and image buttons, Image I/O's `CGImageSource`, a pattern colour |
| `appkit_nib` | now also an image view in both panel nibs, its image (`NSCustomResource`) found in the bundle |
| `appkit_controllers` | A window controller loading its window lazily (`windowWillLoad`, `windowDidLoad`), its outlets and the button's action, the window's next responder, `showWindow:` and `close`; a view controller loading the nib named after its class (in the `NIBArchive` form), `viewDidLoad`, the responder chain view → controller → superview, `windowWithContentViewController:`, a window controller's `contentViewController`, child controllers |
| `appkit_pasteboard` | Types by old and new names, items, `writeObjects:`/`readObjectsForClasses:` with strings, URLs (file URLs only, on request), `NSFilenamesPboardType` both ways, an image, data promised by an owner and by an item's provider (asked once), a separate pasteboard, and cut/copy/paste in a text field with the Edit menu items enabled to match (copy disabled in a password field) |
| `appkit_panels` | Open panels choosing one or several files, by extension or type identifier in either case, folders only when allowed, missing files and the delegate turned down; save panels adding the extension and remembering the folder; begin calls running their handler after they return |
| `appkit_dragging` | Which view gets a drop (the one under the pointer that took the pasteboard's types, else the window's delegate), the order of the destination messages, the operation limited to what the source allows, the dropped files read back |
| `appkit_icon` | An app bundle with an icon writing its desktop entry and a 256-pixel icon, on the headless Weston |
| `appkit_hidpi` | On a headless Weston at scale 2: the scale reported by screen and window, points to pixels and back, aligned rectangles, an image drawn with twice the pixels |

Checked by hand, beyond `make check`: copying text from one Ferry program
and pasting it in another, the file chooser opening on the right folder
with its filter, and a real drag of two files from a GTK program into a
Ferry window, all under Xvfb (the headless Weston has no seat, so no
clipboard or drag there).

**What isn't done yet (and why).**

- **No real app is usable yet.** The next things they stop at: the views
  nibs use (`NSScrollView`, `NSTableView`, `NSTextView`, `NSPopUpButton`,
  `NSBox`...), the document classes (MacPass), `NSInvocation` (KeyCastr),
  and Carbon's hotkeys (Flycut, Spectacle). See `docs/ferry-compat.md`.
- **Exceptions through Linux code.** Only Mac frames can be unwound, so an
  exception can't cross a frame of a Linux library. AppKit catches and
  reports exceptions in the code GTK calls back into (drawing, resizing,
  closing, focus, drops) before they reach GTK's frames; an exception
  thrown inside some other Linux callback would be treated as uncaught.
- **JPEG 2000 icons.** `.icns` files holding only JPEG 2000 artwork (both
  of KeyCastr's) don't load: GdkPixbuf has no reader for it.
- **Drag sources.** Dragging out of a Ferry window, or between views of
  the same app, is not done; only drops from other apps.
- **The clipboard is text both ways, and files and images one way.**
  Files and images copied in a Ferry app stay inside it.
- **Panel accessory views** aren't shown, and an Open panel can't choose
  files and folders at once (GTK's chooser does one or the other); each
  says so once.
- **Dock icons on Wayland** depend on the dock reading desktop entries by
  app id, as GNOME's and KDE's do; whether freemac's own dock does is for
  the desktop side. Changing the icon while the app runs
  (`setApplicationIconImage:`) only reaches X11 windows opened later.
- **Whole-number scales only**, as GTK 3 draws: at a fractional scale the
  compositor scales the next whole one down.

**What's next.** From what the apps hit: the scrolling views and tables
(every app's nibs use them), then `NSDocument`/`NSDocumentController`,
`NSInvocation`, and `NSAlert`/`NSWorkspace`/`NSStatusBar`.

## More apps, and the Installer

Dean (2026-11-23): "can you make sure other apps will work as well, try
something with a GUI installer". Two new apps (MacDown, Sequel Pro) and
three real installers (MacPorts' and XQuartz's `.pkg`, Sequel Pro's
`.dmg`) were added to the seven of M6, and the gaps they showed were
filled in order.

### Design

- **`ferry` and bundles** (`src/main.c`). `ferry Foo.app` runs the bundle's
  program (`CFBundleExecutable`, else `Contents/MacOS/<name>`). A `.pkg`,
  `.mpkg` or `.dmg` (or a file that starts with `xar!` or ends with a disk
  image's `koly` trailer) starts the Installer instead, found through
  `FERRY_INSTALLER`, next to `ferry`, or in `/usr/lib/ferry`.
- **The Installer** (`installer/`), a Mac app built with `ferry-cc`
  against Ferry's own frameworks. `IPackage.m` reads the formats:
  - a flat package is a xar archive: a header, a zlib-compressed XML table
    of contents, then the heap; the Distribution file gives the title,
    the welcome, read-me, licence and conclusion documents (RTF, HTML or
    text, from `en.lproj`, `English.lproj`, `Base.lproj`...) and the
    components; each component's PackageInfo gives its install location;
  - a Payload is a cpio archive (the portable `070707` form or the newer
    `070701`), gzip-compressed or in `pbzx` chunks of xz, read as a stream
    a megabyte at a time so the window stays live;
  - an old bundle package's `Contents/Archive.pax.gz`;
  - a disk image is opened with this system's 7-Zip (`7z`, else `7zz`) into
    a temporary folder; it is searched for packages, and if there are none
    its apps are copied (7-Zip's `com.apple.*` metadata files left out).
  Where things go (`IDestination`): anything inside an `X.app` folder to
  `~/Applications`, everything else under `~/.local/share/ferry/root`.
  Paths that climb out are skipped, nothing is written through a link the
  archive made, and an app already installed is replaced. A component's
  own `preinstall` and `postinstall` scripts run (1.372), before and after
  its files, as the person using the Installer, from a temporary copy of
  its Scripts folder; they get the package, where the component installs,
  Ferry's folder and `/`, the Mac's `INSTALLER_TEMP`, `PACKAGE_PATH`,
  `DSTROOT`, `DSTVOLUME` and `SCRIPT_NAME`, and Ferry's own `osascript`,
  `open`, `defaults`, `launchctl`, `dscacheutil` and `ditto` first on the
  `PATH`. What they print goes to `~/.local/share/ferry/install-logs`; one
  that fails or runs past its time limit stops the installation. Apps the
  scripts make (a conda installer builds its own) are listed with the
  rest. The destination page can turn the scripts off, and so can
  `--no-scripts`. The Distribution's JavaScript checks are never run; the
  pages say so. The
  window (`Installer.m`) has the usual steps in a sidebar, a licence to
  agree to, a destination page that says where things go and how much
  space it takes, a progress page and a summary with "Open <App>"; an
  installed app is added to the desktop's list with `freemac-mac-app
  install` when the desktop has it (`FERRY_NO_DESKTOP_ENTRY=1` turns that
  off). `--info` and `--install` do the same without a window.
- **Scroll views and text views** (`appkit/NSScrollView.m`,
  `appkit/NSTextView.m`, `appkit/ATextFormats.m`). `NSClipView` scrolls by
  moving its bounds origin; scrollers are drawn and dragged; wheel events
  scroll by lines or by the touchpad's exact amounts. The text view lays
  out its storage with a Core Text framesetter, draws selection and
  caret, takes the standard key commands (`moveWordLeft:`,
  `deleteBackward:`...), copy and paste, and reads and writes RTF (from
  Microsoft's published RTF specification) and simple HTML, which the
  Installer's pages use. `NSProgressIndicator` and `NSBox` came with them.
- **Key-value observing** (`foundation/NSKeyValueObserving.m`).
  Observers registered for a key path hear changes an object announces
  with `will/didChangeValueForKey:` and changes made through
  `setValue:forKey:`, with the New, Old, Initial and Prior options and
  contexts; an observed object that goes away takes its registrations
  along. Bindings (`appkit/NSKeyValueBinding.m`) now observe the key path
  they are bound to and set the view again on a change.
  `NSUserDefaultsController` reads and writes defaults through its
  `values` proxy.
- **Libraries from this system** (`src/host.c`). ICU joins zlib, bzip2,
  xz, libxml2 and SQLite: a Mac's `libicucore` calls go to this system's
  ICU under its versioned names (`uregex_open_74`), and
  `sdk/gen-twin-tbd.sh` writes the matching link stub.
- **Carbon and Accessibility** (`appkit/Carbon.m`, served as `Carbon`
  from AppKit's file) and **SystemConfiguration**
  (`foundation/SystemConfiguration.m`, from Foundation's file): each call
  answers as a Mac does when the thing isn't available, so apps carry on.
  Hotkeys are pressed on freemac's desktop, where Strata binds them and sends each press to the app alone, and are registered but never pressed elsewhere (Wayland doesn't let one app see another's keys); the keyboard layout has no Mac layout data; the process is trusted for Accessibility once the user allows it, and moves other apps' windows through Wayfire's IPC (freemac 1.215, Ferry 0.41.0); every address is reachable.
- **Smaller pieces**: `OSSpinLock`, `OSAtomic...` and `os_unfair_lock`
  (`src/posix.c`, with headers in the SDK), the old garbage collector's
  write barriers (plain stores), `CFPreferences`, `CFStringGetCharacters`,
  cancelling delayed performs, the Services menu's provider, paragraph
  styles in archives, content borders, cell background styles.
- **Fixes**: a class left out for a missing superclass now gets an empty
  method cache, so a message to it is reported instead of crashing (older
  linkers fill a class's cache words with `_objc_empty_cache` and
  `_objc_empty_vtable`); `freopen` on stdout or stderr moves the file onto
  the same descriptor and leaves the stream open when the new file can't
  be opened, so Ferry's own messages still reach the terminal (Gas Mask
  redirects its stderr to a log); the Installer counts files it couldn't
  write and fails instead of reporting success.

### Report (2026-11-23)

**What works now.** A Mac installer package or disk image opens in
Ferry's Installer and installs for the user: MacPorts' package (1,364
files, the same as 7-Zip extracts), XQuartz's (310 MB in about 1.5
seconds) and Sequel Pro's disk image all install through the window,
checked page by page under Xvfb, and "Open Sequel Pro" starts the app. Of
the nine apps, ShiftIt now runs into its event loop and stays there, and
Gas Mask, Flycut and Spectacle get much further than before. `make
check` runs 87 tests (60 at M7, 69 before freemac 1.170, 74 before
freemac 1.173, 77 before freemac 1.178, 79 before freemac 1.184, 82
before freemac 1.188, 84 before freemac 1.190, 85 before freemac
(1.191)), all passing.
The new or extended ones:

| Test | Proves |
| --- | --- |
| `installer` | A package made by `tests/tools/make_pkg.py` (two components, a gzip/`070707` payload and a `pbzx`/`070701` one, an RTF licence, an HTML welcome, a member that climbs out, a link): `--info`, `--install` into test folders (apps and the rest in the right places, nothing outside them, the link kept), the same package cut short failing cleanly, and `ferry Bundled.app` running the bundle's program |
| `atomics` | Spin locks, unfair locks, the `OSAtomic` calls' results, and stderr still working after a failed `freopen` of it |
| `twins` | now also ICU's regular expressions through `libicucore` |
| `foundation_kvo` | Key-value observing: options, contexts, key paths, will/didChange around a setter, `setValue:forKey:`, removal, an observed object going away |
| `foundation_runloop` | now also cancelling delayed performs, by object and by selector |
| `appkit_bindings` | now also bindings following changes, and `NSUserDefaultsController` (applied at once, held until saved, reverted); from freemac 1.184 a view's exposed bindings include `NSView`'s `hidden` and `toolTip` |
| `foundation_kvo_auto` | (freemac 1.184, Ferry 0.17.0) automatic key-value observing: the hidden `NSKVONotifying_` subclass made when an object first gets an observer (`class` still the original, `isMemberOfClass:`, the description), setters of objects, integers, `BOOL`, `double`, rects, points and ranges announced; `automaticallyNotifiesObserversForKey:` and `automaticallyNotifiesObserversOf<Key>`; instance variables set by `setValue:forKey:` announced; the subclass kept after the last observer goes; a subclass of an observed class; dependent keys by `keyPathsForValuesAffectingValueForKey:` and `keyPathsForValuesAffecting<Key>`, through a to-one relationship; key paths through a replaced object (the old one no longer followed); the Prior, Initial, Old and New options; `mutableArrayValueForKey:` through indexed accessors, a setter and an instance variable, with insertion, removal and replacement at indexes; `willChange:valuesAtIndexes:forKey:` by hand; nested changes; mutable dictionaries and `NSUserDefaults`; key-value coding's search order, `setValuesForKeysWithDictionary:`, `setNilValueForKey:` and the undefined-key exceptions |
| `appkit_formatters` | (freemac 1.184, Ferry 0.17.0) formatters on text fields: the value shown with `stringForObjectValue:`, editing started from `editingStringForObjectValue:`, a keystroke `isPartialStringValid:` refuses (a beep, `control:didFailToValidatePartialString:errorDescription:`), Return and the end of editing reading the text with `getObjectValue:forString:errorDescription:`; a string it can't read beeping, asking `control:didFailToFormatString:errorDescription:` and keeping the editing going (or kept as the value when the delegate says so); `control:isValidObject:` refusing a value; focus with no typing keeping the value; `abortEditing` and `validateEditing`; an `NSNumberFormatter`; a cell's formatter, kept by its copy; a cell-based table's column cell formatter showing the value, starting the editing and giving the data source a number, a bad entry beeping once and Escape |
| `appkit_binding_controls` | (freemac 1.184, Ferry 0.17.0) bindings that follow and write back: a text field's value (written when the editing ends or on Return, not when nothing was typed, or as it is typed with `NSContinuouslyUpdatesValueBindingOption`), the null placeholder shown as the field's placeholder and an emptied field writing nil, a check box through `NSNegateBoolean`, `enabled` and `enabled2` combined with AND and `hidden` and `hidden2` (through `NSIsNotNil`) with OR, a key path through a to-one relationship, pop-up buttons' `content`, `selectedObject`, `selectedIndex` and `selectedValue` (chosen with the mouse and written back, new content), a slider kept in its range and clicked; `NSObjectController` with no content (the no-selection placeholder, the binding's own), its `selection.name` followed and written, a new content, `remove:` and `add:` (from freemac 1.188 carried out on the run loop's next turn); `NSUserDefaultsController`'s `values.*` changed by a click, in the defaults and through the controller; exposed bindings, `infoForBinding:` and the markers; and a nib (`Bindings.nib`) with binding connectors to an object controller and the shared defaults controller, its slider snapping to its tick marks |
| `foundation_kvc_collections` | (freemac 1.188, Ferry 0.18.0) `mutableSetValueForKey:` through a class's set accessors (one object at a time, and `add<Key>:` for a union), through its setter and straight to an instance variable, with the set mutation kinds observers hear (insertion of what a union adds, removal of what a minus or an intersect takes away, replacement for `setSet:`) and the old, new and prior options, and `willChangeValueForKey:withSetMutation:usingObjects:` by hand; the collection operators `@count`, `@sum`, `@avg`, `@min`, `@max`, `@unionOfObjects`, `@distinctUnionOfObjects`, `@unionOfArrays`, `@distinctUnionOfArrays` and `@distinctUnionOfSets` on arrays, sets and through a to-one key, with nil values, empty collections and an unknown operator; arrays and sets answering and taking keys; removing an observer that isn't registered (or with the wrong context) raising `NSRangeException`; `NSPredicate`'s format strings (comparisons, `[c]`, `[d]`, `LIKE`, `BETWEEN`, `IN`, `ANY`, `ALL`, `NONE`, `AND`, `OR`, `NOT`, the format arguments and an argument array), `$variables`, blocks, `NSCompoundPredicate`, filtering arrays and sets, and formats it can't read |
| `appkit_array_controller` | (freemac 1.188, Ferry 0.18.0) `NSArrayController`: its defaults, content given (an array and a set) and bound (`contentArray`, changed through the owner's indexed accessors and by the owner), `arrangedObjects` sorted and filtered, `selectionIndexes` and `selectedObjects`, `selection.name` with the multiple-values, no-selection and not-applicable markers and `alwaysUsesMultipleValuesMarker`, writing through the selection, `preservesSelection`, `avoidsEmptySelection`, `selectsInsertedObjects`, `clearsFilterPredicateOnInsertion`, adding, inserting at an index and removing, `add:`, `insert:` and `remove:` on the run loop's next turn, `selectNext:` and `selectPrevious:`, `canAdd`, `canInsert` and `canRemove`, `automaticallyRearrangesObjects`, observers of `arrangedObjects.name`, `arrangedObjects.@count`, `selection.name` and `selectionIndexes`, and the `selectionIndexes` binding both ways; a cell-based table whose columns are bound to `arrangedObjects.key`: its content, `selectionIndexes` and `sortDescriptors` bound for it, the columns' sort descriptors (and `NSCreatesSortDescriptorBindingOption`), the null placeholder, a column title bound, clicks and command-clicks selecting in the controller and the controller's selection shown, a model change redrawn, clicks on column titles sorting the controller, cells edited in place written back, rows added and removed |
| `appkit_tree_controller` | (freemac 1.190, Ferry 0.19.0) `NSIndexPath` (adding and removing an index, `indexAtPosition:` past the end, `getIndexes:range:`, equality, hashing, `compare:` and sorting, `section` and `item`); `NSTreeNode` on its own (children through `mutableChildNodes`, observed, a node taken from its old parent, `parentNode`, `indexPath`, `descendantNodeAtIndexPath:`, sorting recursively); `NSTreeController`: its defaults and exposed bindings, content with `childrenKeyPath`, a leaf decided by having no children, by `leafKeyPath` or by `countKeyPath`, `arrangedObjects` as a tree of nodes kept across rearranging, `selectionIndexPaths`, `selectedObjects`, `selectedNodes` and `selection.name` with the multiple-values marker, writing through the selection, sorting level by level with `preservesSelection` on and off, the model adding, removing and replacing children (observed through its indexed accessors), inserting at an index path, removing (a node and its child at once), an index path that has no parent raising, `moveNode:toIndexPath:`, `add:`, `insert:`, `addChild:`, `insertChild:` and `remove:` on the run loop's next turn, `canAddChild` on a leaf, with `countKeyPath` and with no selection, `canAdd` and the rest when not editable, the `contentArray` and `selectionIndexPaths` bindings both ways, and dictionaries as the objects; an outline view whose columns are bound to `arrangedObjects.key`: its `content`, `selectionIndexPaths` and `sortDescriptors` bound for it, its items the controller's nodes, rows opened by code and by a click on a chevron, clicks and command-clicks selecting in the controller, a node the controller selects shown with its parents opened, a model change redrawn, clicks on column titles sorting the controller with open rows kept open, cells edited in place written back (text and a number), no editing and no write back when the controller isn't editable, `addChild:` and `remove:` shown; a table column's per-row `editable` (through `NSNegateBoolean`) and `enabled` bindings for text cells and check boxes, and `NSConditionallySetsEditable`; `NSDictionaryController`: its defaults, a bound `contentDictionary` with included, excluded and localized keys, a pair's value and key changed and written back, `add:` making unique keys, `remove:`, a new dictionary from the model, and an unbound mutable dictionary changed in place |
| `appkit_nib_controllers` | (freemac 1.191, Ferry 0.20.0) A nib written in the test with Ferry's own `NSKeyedArchiver` (an `NSIBObjectData` with custom objects, outlet and binding connectors, and a window template), loaded with `NSNib` and nothing bound in code: an `NSArrayController` (object class, editable, prepares content, avoids empty selection, preserves selection, selects inserted objects, clears the filter on insertion, rearranges automatically, always uses the multiple-values marker, declared keys), an `NSTreeController` (children and leaf key paths), an `NSObjectController` (an entity name, and content prepared at `awakeFromNib`) and an `NSDictionaryController` (initial key and value, included, excluded and localized keys) read back; their `contentArray`, `sortDescriptors` and `contentDictionary` bound to File's Owner by connectors; a cell-based table whose columns are bound to `arrangedObjects.key` (content, selection and sorting bound for it); a view-based table and a view-based outline with no delegate and no data source, bound to the controllers, making their cell views from the table's own prototype nibs (`NSTableViewArchivedReusableViewsKey`), with a text field and a check box in each cell view bound to `objectValue.key`; the rows, a click selecting through the controller, a field bound to `selection.title` and its no-selection and multiple-values placeholders, the field edited and the table and cell views rearranged, a cell view's field edited in place and its check box clicked (written back), the model changed under the views, `add:` and `remove:`, the outline's cell views given the nodes' represented objects and edited in place, `addChild:`, the object controller's prepared dictionary edited through a field with a null placeholder, and the dictionary controller's pairs written back |
| `appkit_binding_validation` | (freemac 1.191, Ferry 0.20.0) `NSValidatesImmediatelyBindingOption`: values typed into fields bound through an object controller's and an array controller's selection put to `validate<Key>:error:` before they are written; a refused one presented (the application delegate's `application:willPresentError:` sees it, and the alert is answered) and the field showing the model's value again, a changed one (trimmed, a string made a number, clamped) written changed and shown, nothing asked without the option; the selection proxies' own `validateValue:forKeyPath:error:`; the same for a cell-based table's columns and for a field in a view-based table's cell view bound to `objectValue.age`; `NSRaisesForNotApplicableKeysBindingOption` absent (the field kept), NO ("Not Applicable", not editable) and YES (raises); a field made uneditable and a check box disabled with no selection, with a controller that isn't editable (followed as it changes) and with multiple values when `NSAllowsEditingMultipleValuesSelection` is NO; an `enabled` binding taken together with them; `NSConditionallySetsEnabled` and `...Editable` set by hand; the views' own settings given back when unbound; `NSDeletesObjectsOnRemove` (through the objects' `managedObjectContext`), `NSSelectsAllWhenSettingContent`, and `NSHandlesContentAsCompoundValue` into an owner's immutable array and into the user defaults through `NSUserDefaultsController` |
| `foundation_task` | (freemac 1.194, Ferry 0.21.0) `NSTask`, `NSPipe` and `NSFileHandle`: running this system's programs with arguments, environment, working directory and pipes, background reads, readability handlers, the termination handler and notification, waiting, signals and exit status |
| `foundation_regex` | (freemac 1.194, Ferry 0.21.0) `NSRegularExpression` on ICU: options, groups and named groups, the searches, templates, escaping, and `NSString`'s `NSRegularExpressionSearch` |
| `foundation_scanner` | (freemac 1.194, Ferry 0.21.0) `NSScanner`: integers with overflow, hexadecimal, floating point, a locale's decimal separator, strings, character sets, case and skipped characters |
| `foundation_xmlparser` | (freemac 1.194, Ferry 0.21.0) `NSXMLParser` on libxml2: elements, attributes, text, CDATA, comments, processing instructions, entities, namespaces, errors with codes and lines, aborting, nested parses |
| `foundation_operation` | (freemac 1.194, Ferry 0.21.0) `NSOperationQueue` with block, invocation and an app's own operations: dependencies, priorities, cancelling, completion blocks, suspending, barriers, key-value notifications, waits; the locks |
| `foundation_cache` | (freemac 1.194, Ferry 0.21.0) `NSCache` (count and cost limits, least recently used first, the delegate) and `NSProgress` (trees of progress, fraction completed with key-value notifications, cancel and pause) |
| `appkit_more_controls` | (freemac 1.195, Ferry 0.22.0) Steppers by click, keys and holding the mouse down (autorepeat, wrapping or stopping at the ends, the value kept within the limits); level indicators in each style (tick marks and their rectangles, a click or drag setting the level when editable, continuous actions, the arrow keys, rating stars); colour wells taking turns with the shared colour panel (one active well, `changeColor:` sent to the active well and down the responder chain, a second click letting go, closing the panel letting go); date pickers in text-and-stepper style (each part stepped by the arrows without carrying into the next, typed digits moving on to the next part, a year typed short, AM and PM, the stepper, the minimum and maximum, the delegate's validation) and graphical style (days clicked, months turned, a range dragged, the clock beside the calendar); combo boxes with their own items and with a data source (the list opened by the button or the keys, chosen by Return or a click, closed by Escape or a click outside, the four notifications in order, completion keeping what was typed, the arrows stepping through the items with the list closed); popovers in each behaviour (shown beside a rectangle on any edge, moved to the other side when there is no room, kept in the window, closed by Escape, a click outside, `performClose:` or the delegate's refusal, the four notifications) and view controllers presented as popovers; path controls (components from a file URL and a web address, clicks and double clicks, own items, a placeholder, long paths cut in the middle, the pop-up style's menu); `NSSound` played through a stand-in player (named sounds, a sound from data, the volume, pause and resume, stop, looping, the delegate told whether it finished); token fields (tokens made at commas or at a character set, Return and end of editing, Backspace selecting then removing a token, the delegate's represented objects, display strings and refusals); and all of them loaded from a nib with their targets and actions |
| `foundation_urlsession` (ARC, dispatch) | (freemac 1.196, Ferry 0.23.0) `NSURLSession` against a server on 127.0.0.1: data tasks with handlers (task state before and after `resume`, handler run after `resume` returns), `NSHTTPURLResponse` (status, MIME type, charset, length, headers in any case, suggested name), POST/PUT/DELETE/HEAD with bodies and headers, 404 and 204 not being errors, redirects, gzip, the URL errors (can't connect -1004, timeouts -1001 while connecting and mid-body, no host -1000, unsupported URL -1002, redirect loop -1007, connection lost -1005, cancel -999), cancelling before and after `resume`, tasks together in a dispatch group, the configuration and session headers, delegates (data, refused response, upload progress, download progress, invalidation), download tasks to a temp file removed after the handler, upload tasks, and a handler under `dispatch_main()` |
| `foundation_urlconnection` (manual retain/release) | (freemac 1.196, Ferry 0.23.0) `NSURLConnection`: synchronous (200, 404, closed port), asynchronous (on the main queue or a private one; a redirect; a bad URL), with a delegate (PATCH with a body, a closed port, `startImmediately:NO`, cancel), `canHandleRequest:`; `NSData` and `NSString` `...ContentsOfURL:` over http (charset from the response, Cocoa error 256 with the URL error underneath); requests and responses made by hand (header case, `addValue:`, copies, Content-Type parsing, status texts) |
| `libcurl loaded only when loading URLs` (check in `run.sh`) | (freemac 1.196, Ferry 0.23.0) a Foundation program that loads no URL never opens libcurl (`LD_DEBUG`) |
| `foundation_xmldocument` | (freemac 1.197, Ferry 0.24.0) `NSXMLDocument` on libxml2: a document with a declaration, a comment, a processing instruction, a default and a prefixed namespace and an entity read into objects (kinds, names, local names, prefixes, URIs, namespaces, attributes, string values, indexes and levels, siblings, next and previous nodes, `elementsForName:` with a prefix, `elementsForLocalName:URI:`, `attributeForLocalName:URI:`, resolving namespaces and prefixes); written out compact, pretty printed, with compact empty elements and single quotes; XPath (by local name, with a prefix, attributes, a relative path, processing instructions, comments, the document, the namespace axis, a result that isn't nodes and a bad expression); the tree changed (inserting, removing, replacing, `setChildren:`, `insertChildren:atIndex:`, a duplicate attribute ignored, removing an attribute, setting string values, normalizing text nodes, a namespace added and a node detached) and XPath and `XMLString` seeing every change; a node that has a parent and an attribute added as children (exceptions); documents built in code, written as ISO-8859-1, US-ASCII (character references) and UTF-16 data and read back; `setRootElement:`; object values (a number, a date, a boolean); resolving entities; CDATA with `]]>` in it; `NSXMLNode` making an `NSXMLElement` for its kind; an element from a string, copied deeply; whitespace and CDATA with and without the preserve options; a document that isn't well formed (error 76 and its line), tidied, empty (error 4) and invalid with `NSXMLDocumentValidate`; a DTD with public and system ids, an entity, an element and an attribute declaration (kinds, values, written back, changed), a declaration made from a string, a predefined entity; canonical XML with and without comments, and of an element; data in ISO-8859-1, a file URL, a web URL refused; a document class whose `replacementClassForClass:` makes its own elements |
| `quartzcore_layers` | (freemac 1.198, Ferry 0.25.0) Layer geometry (frame from bounds, position, anchor point and transform, through scaling and a quarter turn), key-value coding of layer properties and of keys of the caller's own, a subclass's `@dynamic` properties with `defaultValueForKey:` and `needsDisplayForKey:`, sublayer order and replacing, point conversion and hit-testing; drawing checked pixel by pixel: background, border, rounded corners and `maskedCorners`, opacity per layer and as a group, hidden, `masksToBounds`, transforms, `sublayerTransform`, `geometryFlipped`, `zPosition`, an image's contents with the gravities, the delegate's `drawLayer:inContext:` and `displayLayer:`, `needsDisplayOnBoundsChange`, shape layers (fill, stroke, stroke start and end, dashes, even-odd), axial and radial gradients, and text layers |
| `quartzcore_animations` | (freemac 1.198, Ferry 0.25.0) One animation on the real run-loop clock, then everything on the test clock: the transform functions, the named timing functions, implicit animations and when they start, transactions (duration, disabling actions, nesting, the completion block), actions from the `actions` dictionary and the delegate, `onOrderIn`; basic animations (fill modes, replacing, `byValue`, additive, autoreverse, cumulative repeats, a later begin time, speed, a key path into the transform); keyframe animations in every calculation mode, with key times, timing functions and a path; groups; springs; the delegate's start and stop messages; a layer drawn while a property animates |
| `appkit_layers` | (freemac 1.198, Ferry 0.25.0) A view's backing layer and its geometry, `makeBackingLayer`, a layer-backed view drawn with its layer's background, border, corner radius, opacity and sublayers (in plain and flipped views), `wantsUpdateLayer`/`updateLayer`, a hosted layer; `NSAnimationContext` groups with the view's `animator` for `frame` and `alphaValue`, the completion handler, the default duration outside a group, a duration of 0, a new animation taking over, the `animations` dictionary; implicit layer animations only with `allowsImplicitAnimation`; an explicit animation of a view's layer moving where the view is drawn; a window drawing a layer-backed content view |
| `foundation_urlredirects` (ARC) | (freemac 1.199, Ferry 0.26.0) Redirects decided by the delegate, against the server on 127.0.0.1: `URLSession:task:willPerformHTTPRedirection:newRequest:completionHandler:` following (also answered later, from the run loop), changing (another URL and header) and refusing a redirect (the 3xx response and its body come back), two redirects in a row, a relative `Location`, what 301, 302, 303, 307 and 308 do to a POST and 303 to a PUT, `currentRequest` before and after; `NSURLConnection`'s `connection:willSendRequest:redirectResponse:` (first with no response, then per redirect; refusing the redirect; refusing the first request); synchronous calls and `stringWithContentsOfURL:` following redirects |
| `foundation_urlauth` (ARC) | (freemac 1.199, Ferry 0.26.0) `NSURLCredential`, `NSURLProtectionSpace` (equality, proxies), `NSURL`'s `user` and `password`, `NSURLCredentialStorage` (credentials per space, the default one, persistence None not kept, removal, its notification); HTTP Basic and Digest (MD5, qop=auth) challenges answered by the task delegate with each disposition (a credential, one given later, a wrong one then cancel, none, reject the space, default handling), previous failure counts and proposed credentials, the URL's user and password, a credential kept for the session and used afterwards by default handling, a session-level method not asked about a password, an ephemeral session's own storage; `NSURLConnection`'s `connection:willSendRequestForAuthenticationChallenge:` with each sender message (cancel gives -1012) and the older `canAuthenticateAgainstProtectionSpace:` and `didReceiveAuthenticationChallenge:` pair |
| `foundation_urlcookies` (ARC, run twice) | (freemac 1.199, Ferry 0.26.0) `NSHTTPCookie` from properties (and without a name or domain, from an origin URL) and from `Set-Cookie` fields (Domain, Path and its default, Expires, Max-Age, Secure, HttpOnly, a foreign domain refused, several in one field), `requestHeaderFieldsWithCookies:`; the shared `NSHTTPCookieStorage` (matching by domain, path and scheme, replacing, deleting, sorting, the accept policy with and without a main document, its notification, the file it saves); sessions sending and keeping cookies (paths, a cookie the server expires, a request that turns cookies off or has its own Cookie field, a cookie set by a redirect, `dataWithContentsOfURL:` and `NSURLConnection` sharing them, `HTTPShouldSetCookies` off, the policy Never, no storage, an ephemeral session's own); a second run reading the lasting cookies back, and the file going when the last is deleted |
| `foundation_urlcache` (ARC, run twice) | (freemac 1.199, Ferry 0.26.0) `NSURLCache` by hand (memory and disk, a second cache on the same files, memory-only and not-allowed entries, the fragment ignored, removal) and through sessions, counted by the server: `max-age`, `max-age=0`, `Expires`, `ETag` and `Last-Modified` revalidated with a 304, `no-store`, a POST; each request cache policy, the configuration's policy, the request's `Cache-Control: no-cache`; the twentieth-of-the-cache size rule; no cache; `URLSession:dataTask:willCacheResponse:completionHandler:` keeping, refusing and changing the entry; downloads not kept; the shared cache through `dataWithContentsOfURL:` and `NSURLConnection`, and its files; a second run answered from disk without the network |
| `foundation_urldata` (ARC) | (freemac 1.199, Ferry 0.26.0) `data:` URLs (RFC 2397) through `NSURLSession`, `NSURLConnection`, `NSData` and `NSString`: plain and percent-encoded, base64, a charset, a MIME type, a fragment, bad base64 (-1015) and no comma (-1000), `canHandleRequest:` |
| `foundation_urltrust` (ARC; needs openssl) | (freemac 1.199, Ferry 0.26.0) An https server whose certificate run.sh made, which the system doesn't trust: no delegate (-1202), the session-level challenge with default handling (-1202), cancel (-999) and a trust credential (the page loads), a password challenge after it, the task-level method alone, `NSURLConnection` accepting it, `dataWithContentsOfURL:` refusing it |
| `commoncrypto_digests` | (freemac 1.200, Ferry 0.27.0) MD5, SHA-1, SHA-224, SHA-256, SHA-384 and SHA-512 against RFC 1321's suite and FIPS 180's examples (the empty message, "abc", the 448- and 896-bit messages, a million "a"), each one-shot and fed in every split; HMAC against RFC 2202 and RFC 4231 (keys shorter and longer than a block), one-shot and incremental; PBKDF2 against RFC 6070 and RFC 7914; `CCCalibratePBKDF`; `CCRandomGenerateBytes` and `CCRandomCopyBytes` |
| `commoncrypto_cryptor` | (freemac 1.200, Ferry 0.27.0) AES through this system's OpenSSL: FIPS 197's ECB examples for 128, 192 and 256-bit keys, SP 800-38A's CBC (AES-128 and AES-256) and CTR (AES-128) examples, PKCS#7 padding and its lengths, `CCCrypt` and the `CCCryptor` calls fed in pieces, `CCCryptorReset`, `CCCryptorGetOutputLength`, and the documented status for a spoilt padding, a buffer too small (with the size needed), unaligned input, a wrong key size, an unknown option and an algorithm or mode Ferry doesn't have |
| `foundation_sysversion` | (freemac 1.200, Ferry 0.27.0) One macOS version (14.7, build 23H124) everywhere: `/System/Library/CoreServices/SystemVersion.plist` read as a property list, with stdio (also through a doubled slash), with `open` and `stat`, refused for writing (`EACCES`, and `access` says so); `uname`'s Darwin 23.6.0; `NSProcessInfo`'s `operatingSystemVersion`, `operatingSystemVersionString` and `isOperatingSystemAtLeastVersion:`; `Gestalt`'s `sys1`, `sys2`, `sys3` and `sysv`, and an unknown selector |
| `foundation_sysversion_carbon` | (freemac 1.200, Ferry 0.27.0) The same program linked against Carbon instead of CoreServices, for `Gestalt` |
| `security_keychain` | (freemac 1.200, Ferry 0.27.0) Generic and internet passwords in a home of the test's own, run twice: `SecItemAdd`, `SecItemCopyMatching` (data, attributes, a reference, a persistent reference, several at once, one or all, case-insensitive), `SecItemUpdate` and `SecItemDelete`; the documented status for a duplicate, nothing found, a wrong type, a missing class, another class's attribute, a match limit where none belongs, a certificate (not kept); synchronizable items found only when asked for; the older `SecKeychain...` calls on the same items; the folder at mode 0700 and its files at 0600, no secret in the clear in the file, a tampered secret refused (`errSecDecode`); items kept for the second run; `SecCopyErrorMessageString`; `SecRandomCopyBytes` |
| `security_code` | (freemac 1.200, Ferry 0.27.0) Code signing as Ferry answers it: `SecCodeCopySelf`, its static code and a static code made for the executable's path pass `SecCodeCheckValidity` and `SecStaticCodeCheckValidity`, with and without a requirement; `/bin/sh` reads as unsigned (`errSecCSUnsigned`, also as a `CFError`); signing information with no identifier, team or certificates; no designated requirement; the program found by its process id and no other; a path with nothing there; requirements kept as text and malformed ones refused |
| `security_code message` | (freemac 1.200, Ferry 0.27.0) With `FERRY_VERBOSE` set, each of the two code-signing answers is said once on stderr, however often it is given |
| `security_selfcheck` | (freemac 1.200, Ferry 0.27.0) An app's check of its own signature from inside its bundle: the running code is the bundle, static codes made for the bundle's and the executable's paths pass, the signing information carries the bundle's Info.plist and main executable but no identifier |
| `security_trust` (needs openssl) | (freemac 1.200, Ferry 0.27.0) The test server's own certificate: read from DER (garbage refused), its subject summary and common name, its data back, `CFEqual`; a trust refused against the system's authorities (`errSecNotTrusted`), accepted with it as the anchor (alone and with the system's), refused in 2000 and 2100 (not yet valid, expired) and for another host name; basic X.509; `SecTrustEvaluate`, `SecTrustGetTrustResult`, the policies, the chain, `SecTrustEvaluateAsyncWithError`; and in an `NSURLSession` challenge, the server trust's certificates read from the server, refused as received and accepted once given its own certificate as the anchor, after which the page loads |
| `libsystem_sysctl` | (freemac 1.201, Ferry 0.28.0) `sysctlbyname` and `sysctl` by number: `kern.ostype`, `kern.osrelease` and `kern.version` matching `uname`, `kern.osproductversion` 14.7 and `kern.osversion` 23H124, `hw.machine`, `hw.model`, `kern.hostname` matching `gethostname`, `hw.ncpu`, `hw.activecpu`, `hw.logicalcpu(_max)`, `hw.physicalcpu` and `machdep.cpu.core_count`/`thread_count` agreeing with `sysconf` and each other, `hw.memsize`, `hw.pagesize` (also read into an int), `hw.cachelinesize`, `hw.byteorder`, `hw.optional.*`, `machdep.cpu.brand_string` and `vendor` matching `cpuid`, `kern.boottime`, `sysctl.proc_translated` 0; the documented rules (a NULL buffer gives the size, a small buffer `ENOMEM` with the start copied, an unknown name `ENOENT`, a write `EPERM`); `sysctlnametomib` and the numbers it gives; `kinfo_proc` for this process (648 bytes, pid, parent, `p_comm`, `P_TRACED` clear, `P_LP64`, user, start time), for the parent and for a pid that doesn't exist; `KERN_PROCARGS2`; `proc_pidpath` and `proc_name`; `host_page_size`, `host_statistics64`, `host_statistics`, `host_info` and `task_info`; `getattrlist` on the program (name, type, modification time, full path, size, returned attributes, `FSOPT_REPORT_FULLSIZE`) and on its folder (entry count) |
| `libsystem_dlsym` | (freemac 1.201, Ferry 0.28.0) `RTLD_DEFAULT`, `RTLD_MAIN_ONLY`, `RTLD_NEXT` and `RTLD_SELF` from the program and from a library; `dlopen(NULL)`; a library built here opened through `@rpath`, `@executable_path` and (from inside it) `@loader_path` as one handle, its initializer run, `RTLD_NOLOAD`, `dlopen_preflight`; a bundle built with `-bundle -undefined dynamic_lookup` opened `RTLD_LOCAL`, calling back into the program and hidden from `RTLD_DEFAULT`; libSystem by path and by leaf name, Foundation and CoreFoundation by their `/System/Library/Frameworks` paths; `dlerror` after each failure (a missing name, a missing library, a framework Ferry doesn't have, a file that isn't a Mac library, a handle that isn't one) and cleared after reading; `dladdr` in a library, inside a program's function and on libSystem's `strlen`; `_dyld_image_count`, `_dyld_get_image_name` and `_dyld_get_image_header`, the add-image callback, `_NSGetExecutablePath`; `_availability_version_check` found with `dlsym` |
| `libsystem_available` | (freemac 1.201, Ferry 0.28.0) `@available` and `__builtin_available` compiled the normal way (macOS 10.15, 14, 14.7 and 13.5 available; 14.7.1, 14.8 and 15 not), `__isOSVersionAtLeast`, `__isPlatformVersionAtLeast` and `NSProcessInfo`'s `isOperatingSystemAtLeastVersion:` agreeing on each, an iOS version not available; `operatingSystemVersion` matching `kern.osproductversion`, `processorCount`, `activeProcessorCount` and `physicalMemory` matching `hw.ncpu`, `hw.activecpu` and `hw.memsize` |
| `libsystem_plugin` | (freemac 1.201, Ferry 0.28.0) Plug-in bundles built here: `NSBundle` not loaded until `load` (its description says so), one bundle per path, `preflightAndReturnError:`, `loadAndReturnError:`, `principalClass` from `NSPrincipalClass`, the plug-in's class finding its own bundle with `bundleForClass:` (Foundation's classes give the main bundle), `classNamed:`, `bundleWithIdentifier:`, `unload` refused; the same bundle through `CFBundleCreate`, `CFBundleIsExecutableLoaded`, `CFBundleGetFunctionPointerForName`, `CFBundleGetDataPointerForName`, `CFBundleCopyExecutableURL` and `CFBundleGetBundleWithIdentifier`; a bundle with no `NSPrincipalClass` (the first class it defines) loaded with `CFBundleLoadExecutable`; a bundle whose program is missing (`NSCocoaErrorDomain` 4, no principal class); a folder that isn't there |
| `pthreads` | (freemac 1.202, Ferry 0.29.0) the pthread calls of a Mac's libSystem on this system's threads: eight threads adding to one counter under a mutex, an `os_unfair_lock` and an `OSSpinLock` (160000 each), threads joined with their results, `pthread_main_np` before and after, a condition variable between a producer and a consumer, `pthread_once` from many threads, keys with destructors, `pthread_exit`'s value, a read-write lock, thread names, detach states, a stack too small refused and the stack size kept, recursive and error-checking mutexes (`EDEADLK`, `EBUSY`), timed waits returning `ETIMEDOUT`, thread ids and stack addresses, `pthread_equal`, Mac static initialisers |
| `dispatch_concurrent` | (freemac 1.202, Ferry 0.29.0) libdispatch across threads: four blocks on a global queue all running at once and none on the main thread, a serial queue running 4000 blocks one at a time in order, `dispatch_sync` from 16 threads, a barrier waiting for the blocks before it and running alone, `dispatch_apply` on more than one thread, semaphore ping-pong between threads and a counting semaphore's limit, `dispatch_once` from eight threads, `dispatch_after` on a global queue, a group's notify after 100 blocks, a stress run of 10000 global and four serial queues' blocks, and the main queue running only on the main thread |
| `foundation_threads` | (freemac 1.202, Ferry 0.29.0) `NSThread`: the main thread's answers (`isMainThread`, name, `threadDictionary`), a thread made with `initWithTarget:selector:object:` and started (executing and finished, the argument, its name, `NSWillBecomeMultiThreadedNotification` once and `NSThreadWillExitNotification`), starting it twice refused, `initWithBlock:` with cancel, its own dictionary, `sleepForTimeInterval:`, its autorelease pool, `+exit` and its quality of service, `detachNewThreadSelector:...` and `detachNewThreadWithBlock:`, `performSelectorOnMainThread:` (with and without waiting, and from the main thread itself), a thread's own run loop, `performSelector:onThread:` waited for and not, `performBlock:` on that thread's run loop, `performSelectorInBackground:`, an operation queue running two operations at once and keeping to a limit of four, main-queue operations from a worker running on the main thread, and 16 threads at once |
| `foundation_locks` | (freemac 1.202, Ferry 0.29.0) Foundation's locks and the runtime under many threads: `NSLock` (counting, its name, `tryLock` and `lockBeforeDate:` against a lock held elsewhere), `NSRecursiveLock`, `NSCondition` between producers and consumers and a wait that times out, `NSConditionLock` handing over in order and a condition never set timing out, `@synchronized`, `+initialize` run once with no thread getting in before it ends, messages sent while a method is added, retain and release, weak references loaded while the object goes away, associated objects, autorelease pools on eight threads, and notifications posted from eight threads |
| `cxx_basics` | (freemac 1.203, Ferry 0.30.0) a C++ program on this system's libc++: a global object constructed before `main` and destroyed after it, a replaced `operator new` used by containers, `vector`, `map`, `unordered_map`, `set`, algorithms and `accumulate`, `string` (find, `stod`, `stoll`), `iomanip` (precision, hex, fill), `printf` and `cout` alternating in order, `ctype` classes and `toupper`, words read with `>>`, `regex`, `stringstream` with `seekg`, `tellg` and `tellp`, `function`, `unique_ptr` and `shared_ptr`, `chrono` clocks and durations, and `filesystem` (directories, files, sizes, `ifstream` and `ofstream`, iteration, extensions, removal) in a temporary folder |
| `cxx_exceptions` | (freemac 1.203, Ferry 0.30.0) C++ exceptions thrown and caught by this system's libc++abi in a Mac program: through six recursive frames running their destructors, out of a function with no frame pointer, through this system's `qsort`, out of a Mac library of the program's own with its own exception class (`BadShape`), typeinfo compared and `dynamic_cast` across the two images, rethrown, kept in an `exception_ptr`, nested, caught by a second base class, `bad_cast` and `out_of_range` from the library, `uncaught_exceptions` during unwinding, and `std::terminate`'s handler for an exception leaving a `noexcept` function |
| `cxx_threads` | (freemac 1.203, Ferry 0.30.0) C++ threads on the Mac's layouts: a counter under `std::mutex` from eight threads, a queue under a `condition_variable`, `wait_for` timing out and `wait_until` woken, `recursive_mutex`, `timed_mutex`, `recursive_timed_mutex`, `shared_mutex` and `shared_timed_mutex`, `call_once`, `promise<int>` and `promise<void>`, `async` (on a thread, deferred, with an exception), a broken promise, a promise set twice, `shared_future`, thread ids and `hardware_concurrency`, joining no thread, and `detach` |
| `objcxx_mixed` | (freemac 1.203, Ferry 0.30.0) Objective-C++ under ARC: an object whose C++ ivars (a class, a `vector` and a `map` holding `NSString`s) are built and destroyed by `.cxx_construct` and `.cxx_destruct`, `NSString`s in a `vector`, a block capturing a C++ object (copied once on the stack and again on the heap, all destroyed), an `NSException` through a C++ frame running its destructor, a C++ exception through `@finally`, `@catch (NSException *)` letting a C++ exception through, `catch (...)` taking an `NSException` and rethrowing it, `@catch (...)` taking a C++ exception and rethrowing it with `@throw`, and a plain `@try` with `@finally` |
| `cxx_missing` | (freemac 1.203, Ferry 0.30.0) a C++ program without this system's libc++ (`FERRY_LIBCXX` naming a file that isn't there) stopping with exit status 127 and naming the packages libc++1 and libc++abi1 |
| `cxx_not_loaded` | (freemac 1.203, Ferry 0.30.0) an Objective-C program with no C++ never loading libc++ |
| `tlv_threads` | (freemac 1.204, Ferry 0.31.0) C `__thread` and `_Thread_local` variables, with first values and without, an array, a pointer to a global, a variable aligned to 64 bytes and a static one: eight threads each start from the template and keep their own copy while all eight change theirs at once, and the main thread's copy stays as it was; the thunk keeps every general register the compiler relies on and all sixteen vector registers, on a thread's first use and after it (checked from assembly); a function in the image's thread-local init section runs once; `dispatch_apply` on the global queue counts on each worker thread's own copy; and 32 threads that each fill a 4 MB thread-local array, half ending with `pthread_exit`, leave no storage behind |
| `tlv_threads_chained` | (freemac 1.204, Ferry 0.31.0) the same program as `tlv_threads`, linked with chained fixups |
| `tlv_dylib` | (freemac 1.204, Ferry 0.31.0) thread-local variables in a Mac library the program links through `@rpath`: the program reaches the library's variables directly, by their exported names, and through the library's own calls, and gets the same variable each way; six threads each start from the library's template and count on their own copies beside the program's own variable |
| `tlv_dlopen` | (freemac 1.204, Ferry 0.31.0) thread-local variables in a Mac library opened with `dlopen` while the program runs: a thread started before the library was opened, four threads started after it and the main thread each get their own copies; `dlsym` of a thread-local variable gives the calling thread's copy, and a write through it is seen by the library; destructors registered with `_tlv_atexit` and `__cxa_thread_atexit` run as each thread ends, the last registered first and still able to read the thread's variables, and the main thread's run when `main` returns, before the program's `atexit` function |
| `tlv_objc` | (freemac 1.204, Ferry 0.31.0) Objective-C `__thread` variables (an `int`, an unretained `NSString`, a static `NSInteger` and a `double`) on eight `NSThread`s started with a target and selector, with a block, detached and with `performSelectorInBackground:`: each sees the first values and keeps its own, one leaves with `+[NSThread exit]`, a destructor registered on each runs as it ends, and the main thread keeps its own values |
| `cxx_thread_local` | (freemac 1.204, Ferry 0.31.0) C++ `thread_local` objects across eight `std::thread`s: objects with constructors and destructors at namespace scope, as a static class member and inside a function, a `std::vector` and a `std::string`; each thread builds them on first use and destroys them in reverse order when it ends, a destructor reads another `thread_local` that is still there, and the main thread's objects are destroyed when `main` returns, before the program's static objects (skipped without libc++, like the other C++ tests) |
| `libsystem_sockets` | (freemac 1.205, Ferry 0.32.0) BSD sockets with the Mac layouts: `sa_len`, AF_INET6 30, the Mac `msghdr`, `cmsghdr`, `addrinfo`, `ifaddrs` and `fd_set`; TCP over 127.0.0.1, UDP with IP_PKTINFO and IP_RECVTTL, Unix sockets with SCM_RIGHTS and LOCAL_PEERPID, Mac socket options (SO_NOSIGPIPE, SO_NREAD, TCP_KEEPALIVE), Mac errno and EAI_ values, select and poll, getaddrinfo, getnameinfo, gethostbyname, inet_pton, and getifaddrs with an AF_LINK entry for the loopback; ::1 when the host has IPv6 |
| `libsystem_kqueue` | (freemac 1.205, Ferry 0.32.0) kqueue, kevent and kevent64 on epoll: EVFILT_READ and WRITE on pipes, sockets and files with EV_EOF, EV_CLEAR, EV_ONESHOT, EV_DISPATCH and EV_DISABLE; EVFILT_TIMER (one-shot, repeating, absolute); EVFILT_SIGNAL counting signals without changing the program's disposition; EVFILT_PROC NOTE_EXIT with the status while waitpid still reaps; EVFILT_USER from another thread; change-list errors as EV_ERROR results |
| `dispatch_sources` | (freemac 1.205, Ferry 0.32.0) libdispatch READ, WRITE, SIGNAL and PROC sources on real descriptors, signals and processes: data counts, suspend and resume, cancel handlers, a source on the main queue, and NULL for signal 0 |
| `corefoundation_socket` | (freemac 1.205, Ferry 0.32.0) CFRunLoopSource version 0 (schedule, perform, cancel, signal) and CFSocket with a run loop source: a TCP listener with the accept callback, a client with the connect and data callbacks, an echo, a refused connection, datagrams, the read callback re-enabled automatically and the write callback once |
| `foundation_streams` | (freemac 1.205, Ferry 0.32.0) NSInputStream and NSOutputStream over data, files and memory with delegate events; a bound pair; socket streams from getStreamsToHostWithName and CFStreamCreatePairWithSocketToHost with delegates, a dispatch queue and blocking use; a refused connection (ECONNREFUSED 61); a native socket; and TLS through the system's OpenSSL against a local server: an untrusted server fails with -9807, without validation the page arrives, and the peer trust holds the server's certificate |
| `foundation_netservice` | (freemac 1.205, Ferry 0.32.0) NSNetService TXT records made and read as RFC 6763 says; publish, resolve and search say "will" and then fail in the run loop with NSNetServicesUnknownError (-72000), as on a Mac where Bonjour can't be reached |
| `appkit_print_info` | (freemac 1.206, Ferry 0.33.0) `NSPrintInfo`: the shared print info's defaults (the paper this system's locale uses, the margins, scaling, pagination and centring), paper sizes and names, orientation turning the paper, the dictionary behind the properties, a copy that doesn't share changes, archiving with `NSCoding`, the print panel and page layout answering from `FERRY_PRINT_ANSWER` and `FERRY_PAGE_LAYOUT_ANSWER` with no display, and the printing calls a document now answers to |
| `appkit_print_view` | (freemac 1.206, Ferry 0.33.0) a tall view printed to a PDF file: laid out on several pages of the print info's paper, each page drawn by the view's own `drawRect:` (not to the screen, with the print operation current), and the file read back with Poppler (the number of pages, their size and the text on each); the same view on A4 in landscape at half size with a header and footer; a print operation run for a window, finishing after the call returns; and a print job that is cancelled |
| `appkit_print_pagination` | (freemac 1.206, Ferry 0.33.0) a view wider and taller than the page printed with automatic pagination (tiled row by row from the top), fit pagination (shrunk onto one page) and clip pagination (one page, cut off); a view that isn't flipped; a view that moves each page's bottom edge with `adjustPageHeightNew:top:bottom:limit:` so that a band isn't cut; a view that knows its own pages (`knowsPageRange:` and `rectForPage:`); and a range of pages printed in reverse order, with each page's rect, its place on the paper and the text on it |
| `appkit_print_text` | (freemac 1.206, Ferry 0.33.0) a text view printed across pages: eighty numbered lines on US Letter, every line printed once, whole and in order, each page ending at the edge of a line, and the selection not printed; the same text at a larger size on A5, fitted to the page's width, through the view's `print:` action with the panel answered; and rich text with a bold run, all of whose words print |
| `appkit_print_pdfdata` | (freemac 1.206, Ferry 0.33.0) `dataWithPDFInsideRect:` making one page the size of the rect, holding the view's drawing and its subviews' inside the rect and nothing outside it; `PDFOperationWithView:insideRect:toData:` and `toPath:` never showing the print panel, even when one is asked for; `writePDFInsideRect:toPasteboard:`; a window's `dataWithPDFInsideRect:` drawing its content view; and `dataWithEPSInsideRect:` giving Encapsulated PostScript |
| `appkit_print_document` | (freemac 1.206, Ferry 0.33.0) an `NSDocument` subclass making its print operation in `printOperationWithSettings:error:` from its own print info; `printDocumentWithSettings:showPrintPanel:delegate:didPrintSelector:contextInfo:` running it with the settings given (saving to a file) and calling the delegate back; Print… (`printDocument:`) through the print panel, answered from the environment, and cancelled; Page Setup… (`runPageLayout:`) changing the document's own print info only, after asking `shouldChangePrintInfo:`, refused and cancelled; and the print info kept when it is archived |
| `appkit_fonts` | (freemac 1.206, Ferry 0.33.0) one shared `NSFontManager`, which a program's own `alloc` gives too; the installed families and their members, from fontconfig; fonts made by family, traits and weight, and a Mac family name (Menlo) matched; conversions to and from bold and italic, to another size, family and face, and heavier and lighter; the Bold and Italic menu items (`addFontTrait:`) turning the trait on and off in a text view's selection through `changeFont:`, and the items' checks following the selected font; Bigger (`modifyFont:`); typing after Bold; and the font panel, answered from `FERRY_FONT_ANSWER` with no display, changing only what was chosen |
| `appkit_window_print` | (freemac 1.206, Ferry 0.33.0) printing on a display: Page Setup as GTK's page setup dialog in a sheet on the window, keeping the paper; the print dialog as GTK's print dialog in a sheet, printing to the file the answer names (GTK's Print to File), and the PDF's pages read back; the dialog cancelled; and the font panel (GTK's font chooser) shown and closed. It needs Weston and is skipped without it |
| `appkit_notify_un` | (freemac 1.207, Ferry 0.34.0) UNUserNotificationCenter, on a private session bus with a stand-in notification server: authorization granted and the settings all authorized; two categories with actions, one with a text input action and a custom dismiss action; a notification with no trigger sent at once with its title as the summary, its subtitle and body as the body (markup escaped), the app's name, its desktop entry and sound, and the actions as buttons; the delegate hearing a named action (which brings the app forward), an inline reply with its text, a dismissal the category asked for, and the default action; a notification swiped away with no category leaving the delivered list without a response; a time-interval trigger pending and then firing half a second later; a calendar trigger firing two seconds on; a repeating daily trigger's next date; removing pending and delivered requests (which sends CloseNotification); the same identifier replacing the notification on screen; the badge from a notification and from `setBadgeCount:`; and, with the app in front, `willPresentNotification:` choosing to show nothing and then a banner without a sound |
| `appkit_notify_ns` | (freemac 1.207, Ferry 0.34.0) NSUserNotificationCenter against the same stand-in: the defaults of a new notification; the action and other buttons, a reply, more actions, the other button closing the notification without telling the delegate, and a click on the notification itself, each reaching `didActivateNotification:` with its activation type, response and action; `didDeliverNotification:` after each delivery; scheduling half a second on and removing a scheduled one; removing a delivered one (CloseNotification); the same identifier replacing the one on screen; and `shouldPresentNotification:` deciding while the app is in front |
| `appkit_notify_dock` | (freemac 1.207, Ferry 0.34.0) the Dock tile, seen by a stand-in Dock as freemac's Dock reads it: com.canonical.Unity.LauncherEntry Update signals for the badge label (a number shown, a label that isn't a number sent as words (`x-freemac-badge-label`, with a count of 1) and taken away again with an empty label, `showsApplicationBadge`), for critical and informational attention requests (cancelled, ended after a second, ended when the app becomes active, and refused while it is active), and sent again when the Dock says it started; the delegate's `applicationDockMenu:` served as a dbusmenu menu (the Update's "quicklist"), read with its submenu and clicked; the tile's size and owner, and a content view drawn by `display` |
| `appkit_notify_none` | (freemac 1.207, Ferry 0.34.0) a session bus with no notification server: every call still answers (authorization, adding requests, delivering, the delegate's `didDeliverNotification:`), nothing is shown, the badge and attention still reach the Dock, and the program carries on |
| `appkit_notify_none message` | (freemac 1.207, Ferry 0.34.0) with `FERRY_VERBOSE` set, Ferry says once that no notification server is running |
| `appkit_notify_nobus` | (freemac 1.207, Ferry 0.34.0) the same program with no session bus at all gives the same answers, and with `FERRY_VERBOSE` set Ferry says once that there is no session bus |
| `coredata_model` | (freemac 1.209, Ferry 0.35.0) A model built in code, used with an in-memory store: attribute types, default values, optional and transient attributes, a transformable attribute, and a subentity. It covers `@dynamic` accessors for objects and scalars, KVC, KVO and the to-many mutable proxies, and primitive values. Inverses stay in step as to-one, to-many and ordered relationships change. The nullify, cascade, deny and no-action delete rules, `changedValues`, `committedValuesForKeys:` and the object's flags are checked. Validation gives the documented error codes (1570, 1660, 1670, 1610 and 1620, and 1560 with the detailed errors), and the deny rule refuses a save with 1600 |
| `coredata_stores` | (freemac 1.209, Ferry 0.35.0) The SQLite store (through this system's sqlite3) and the binary store, each saved and then read again by a second coordinator. The check covers every attribute type, to-one, to-many and ordered relationships, a subentity, faults and object IDs with their URI representations. The in-memory store is checked the same way, short of reopening it. Store metadata is read and set, including on a closed file. `NSPersistentContainer` is checked with a store description and with its default store in Application Support. A file that isn't a store and an unknown store type give 134000, and a save with no store gives 134060 |
| `coredata_fetch` | (freemac 1.209, Ferry 0.35.0) The same fetches from an SQLite store and from an in-memory one, which must answer alike. They cover predicates that the SQLite store puts in SQL (comparisons, strings, `BETWEEN`, `IN`, nil, to-one relationships, `SELF`, `AND`, `OR` and `NOT`) and ones it leaves to the context (key paths through relationships, `ANY`, case-insensitive and diacritic-insensitive comparisons, and a block). Sorting, limits and offsets are checked, with and without subentities. Results come as objects, object IDs, dictionaries (with `propertiesToFetch` and distinct results) and counts, and `countForFetchRequest:` is checked. Unsaved changes are included or left out, and objects come as faults or filled in. The batch size and prefetching are accepted |
| `coredata_undo` | (freemac 1.209, Ferry 0.35.0) An attribute change, an insert, a delete with its cascade and nullify, and a relationship change are undone and redone through the context's `NSUndoManager`, with undo groups closed by the run loop and an explicit group. It also checks changes made with undo registration turned off, `rollback`, `reset`, refreshing an object (merging its changes or not), and a context without an undo manager |
| `coredata_contexts` | (freemac 1.209, Ferry 0.35.0) Contexts together on an SQLite store. It checks the will-save, did-save and objects-did-change notifications and their keys, and `obtainPermanentIDsForObjects:`. A child context saves into its parent, and the parent saves to the store. Private-queue contexts work on their own threads with `performBlock:` and `performBlockAndWait:`, four at once, each saving 25 objects. A did-save notification is merged with `mergeChangesFromContextDidSaveNotification:`, and `automaticallyMergesChangesFromParent` is checked. The five merge policies are each tried when two contexts change the same object |
| `coredata_frc` | (freemac 1.209, Ferry 0.35.0) `NSFetchedResultsController` sections from a key path, with their names, index titles and objects, and index paths both ways. The delegate's callbacks come in order as objects are inserted, updated, moved (by a change to the sort key or to the section) and deleted, and as sections come and go. A controller without a delegate keeps the results it fetched. A request with no sort descriptors raises |
| `coredata_batch` | (freemac 1.209, Ferry 0.35.0) `NSBatchUpdateRequest` on an SQLite store with a predicate and its three result types. Objects in a context don't change until they are refreshed, or until the IDs are merged with `mergeChangesFromRemoteContextSave:intoContexts:`. `NSBatchDeleteRequest` is checked by fetch request and by object IDs, with the cascade and nullify rules applied to the rows and the deny rule refusing (1600). Both requests are refused on an in-memory store (134091) |
| `coredata_migration` | (freemac 1.209, Ferry 0.35.0) Lightweight migration of an SQLite store and of a binary store to a model that adds optional attributes (one with a default value, which the old rows are given) and a new entity, and removes an attribute. The new model is refused without the migration options (134100). With them, it is still refused for a new required attribute with no default value (134110) and for an attribute whose type changed (134190). The store's metadata matches the new model afterwards, and the old model is refused on the migrated store |
| `coredata_models` | (freemac 1.209, Ferry 0.35.0) A model's XML source (a `.xcdatamodeld` folder with two versions and its `.xccurrentversion`) read by `mergedModelFromBundles:`, by `initWithContentsOfURL:` and by `NSPersistentContainer` from the main bundle, then used. It covers attribute types and defaults, length limits, inheritance, inverse relationships, a transformable attribute and a fetch request template. A compiled model (`.momd` or `.mom`) isn't read: each way of asking for one answers nil, and loading the stores of a container without a model fails with 134070 |
| `coredata_models message` | (freemac 1.209, Ferry 0.35.0) The test's stderr says exactly once that compiled models aren't supported yet, though it asks for one four times |
| `coredata_array_controller` | (freemac 1.209, Ferry 0.35.0) `NSArrayController` in entity mode, with no display: an entity name and a managed object context. The content is fetched on the run loop's next turn when the controller prepares its content, by `fetch:` with a fetch predicate, and at once by `fetchWithRequest:merge:error:` (merging or replacing). `add:` inserts a new object of the entity into the context and selects it, and `remove:` deletes the selection from the context. Objects inserted into or deleted from the context by other code are followed, including a subentity's and not another entity's. `NSObjectController` in entity mode makes its new object in the context and fetches its content |
| `appkit_gradients` | (freemac 1.210, Ferry 0.36.0) `NSGradient` and `NSShadow`, with no display. A gradient's stops are made from two colours, from an array, from colours and locations given out of order (sorted, and held to 0 to 1) and from an archive, and nil comes back for no colours or a nil colour. Interpolated colours are checked at and between the stops and outside them. Drawing into a bitmap is checked pixel by pixel: along a line with and without the areas before and after it, in a rectangle at 0, 90, 180 and 45 degrees, in a path with nothing drawn outside it, between two circles, and outward from a rectangle's centre and from a point moved towards a corner. A relative position outside -1 to 1 raises `NSInvalidArgumentException`, and a gradient of one colour fills with that colour. A shadow's defaults (no offset, no blur, black at one third), copies and equality, a blur below 0 held at 0, an archive read back, and `set` with and without a colour, with a rectangle filled under a drop shadow and its shadow checked below and to the right of it (freemac 1.213). The shadow attribute's name is `NSShadow`, and a dictionary of text attributes with a shadow in it keeps the shadow, the way Spectacle, KeyCastr and Sequel Pro make one, and text drawn with it inks more pixels than without (freemac 1.213) |
| `appkit_gradients message` | (freemac 1.210, Ferry 0.36.0; changed in freemac 1.213, Ferry 0.39.0) The test's stderr says nothing about shadows, though two shadows are set and drawn |
| `appkit_split_controller` | (freemac 1.210, Ferry 0.36.0) `NSSplitViewController` and `NSSplitViewItem`, with no display. A controller with no nib has its split view as its view, side by side with thin dividers, and is its delegate. A child view controller added the general way gets an item, and removing it takes its pane away. The item kinds' settings are checked (plain, sidebar, content list and inspector). A controller laid out like MacPass's document window has its own plain view holding the split view, with a sidebar, a content pane and a collapsed inspector added in `viewDidLoad`. The test checks the panes' first thicknesses (the sidebar at its preferred fraction held to its minimum, the room going to the lowest holding priority) and growing and shrinking the window, with the change going to the lowest holding priority within each item's limits. Dividers dragged by the mouse stop at the items' minimum and maximum thicknesses, and an inspector dragged past half its minimum collapses, which its item's `collapsed` reports to an observer. Opening it again by code gives back its thickness. `toggleSidebar:` collapses and opens the sidebar, the menu item is titled Show Sidebar or Hide Sidebar, and it is disabled with no sidebar. `toggleInspector:` does nothing when no item has the inspector's kind. Removing an item and putting it back first are checked too. A new split view after loading raises `NSInternalInconsistencyException`, an item with no view controller raises `NSInvalidArgumentException`, and so does changing an installed item's view controller |
| `appkit_tab_controller` | (freemac 1.210, Ferry 0.36.0) `NSTabViewController`, with no display. The defaults are checked (segmented control on top, cross-fade and slide forward, a tab view with no tabs of its own). Tabs are added as items and as child view controllers, and a tab's view is loaded only when the tab is first shown. The controller's view is as big as the first tab's view, with the segmented control centred at the top or the bottom and the tab view filling the rest, and with no control the tab view fills the view. Choosing a segment, setting `selectedTabViewItemIndex` and selecting through the tab view each change the selection once for an observer, and so does removing the selected tab. An index out of range raises `NSRangeException`, a tab with no view controller raises `NSInvalidArgumentException`, and a new tab view after loading raises `NSInternalInconsistencyException`. A subclass that overrides `tabView:didSelectTabViewItem:` and calls super, as MacPass's preferences do, hears of each choice. In the toolbar style, put in a window, the controller makes the window's toolbar, showing icons and labels, with one item for each tab, named by the tab's identifier or by its place, and the selected one marked. Choosing an item selects its tab, a new tab adds an item, the selected tab's title becomes the controller's title, and a window with a toolbar of the app's own keeps it |
| `foundation_expressions` | (freemac 1.211, Ferry 0.37.0) `NSExpression` in each of its forms (a constant, `SELF`, a key path, a variable with and without a context, a function, a function sent to a target, an aggregate, union, intersect and minus sets, a subquery, `ANYKEY`, a block and a conditional), with their types and descriptions; format strings with arithmetic and its precedence, `**` to the right, unary minus, hexadecimal, binary and octal numbers, `%K` and `%@`, and argument arrays; the built-in functions (`sum:`, `count:`, `min:`, `max:`, `average:`, `median:`, `mode:`, `stddev:`, the arithmetic, `sqrt:`, `log:`, `ln:`, `exp:`, `raise:toPower:`, `ceiling:`, `floor:`, `trunc:`, `abs:`, `modulus:by:`, the bitwise functions and shifts, `uppercase:`, `lowercase:`, `length:`, `random`, `now`), indexes (`FIRST`, `LAST`, `SIZE` and a number), `FUNCTION`, `TERNARY`, `CAST` and `SUBQUERY` with `.@count`; `NSComparisonPredicate` built in code (with options and a custom selector) and as the parser makes it, with its modifier and expressions; arithmetic, functions and subqueries inside predicates; `MATCHES` with and without `[c]` and `[d]`, a bad pattern raising, and filtering with it; `predicateWithSubstitutionVariables:` and `evaluateWithObject:substitutionVariables:`, a missing variable, an unknown function and a bad format raising; equality, hashing and copies of expressions; and a predicate archived and read back |
| `foundation_decimals` | (freemac 1.211, Ferry 0.37.0) `NSDecimalNumber` arithmetic in base 10 (0.1 + 0.2 is 0.3), division to 38 or 39 digits, powers, powers of ten, numbers with more digits than fit, exponents, trailing zeros, text after a number and text that isn't one, a locale's decimal separator both ways, the mantissa initializer, zero, one, the largest and smallest numbers, numbers from doubles and integers, and the scalar values; the four rounding modes on halves and negatives at a scale, a negative scale and no scale; `NSDecimalAdd`, `NSDecimalSubtract`, `NSDecimalMultiply`, `NSDecimalDivide`, `NSDecimalPower`, `NSDecimalMultiplyByPowerOf10`, `NSDecimalCompare`, `NSDecimalRound`, `NSDecimalNormalize`, `NSDecimalCopy` and `NSDecimalCompact` with their error results (loss of precision, underflow, overflow, divide by zero); the overflow, underflow, divide by zero and exactness exceptions, a quiet handler, and `setDefaultBehavior:`; equality, comparison, hashing and sorting with `NSNumber` both ways, `decimalValue` of an `NSNumber`, and `@sum` of decimal numbers; `scanDecimal:`; `NSNumberFormatter` writing a decimal number's digits exactly and `generatesDecimalNumbers`; keyed archiving of a decimal number and a handler with secure coding; and `NSJSONSerialization` writing decimal numbers and refusing NaN |
| `coredata_aggregates` | (freemac 1.211, Ferry 0.37.0) A decimal attribute kept exactly in an SQLite, a binary and an in-memory store, read back as `NSDecimalNumber`; `NSExpressionDescription`s in `propertiesToFetch` with `sum:`, `count:`, `min:`, `max:`, `average:` and arithmetic on an aggregate, over all objects, over the objects a predicate picks and over none; `propertiesToGroupBy` with a nil group, `havingPredicate` by key and by variable, the groups sorted, limited and offset, a fetched property outside the grouping raising, expressions evaluated for each object (arithmetic, a string function and `SELF` as an object ID), and grouping alone; `MATCHES` in fetches and counts, alone, with `[c]`, with `NOT` and inside `AND`; decimal comparisons and sorting; an SQLite store whose decimal column is REAL, as Ferry 0.35.0 made it, changed to text on opening and written exactly afterwards; and a binary store that kept decimal numbers as doubles |
| `appkit_collections` | (freemac 1.212, Ferry 0.38.0) `NSCollectionView` of the item-based kind, with no display. A data source gives two sections, and items of a registered class are made with `makeItemWithIdentifier:forIndexPath:`; items that scroll out of sight are given back and reused, and the test counts how many were made and how many reused. Header and footer views are registered and made the same way. The flow layout's item size, spacing, section insets and header and footer sizes are checked in both scroll directions, with a delegate giving its own sizes, pinned headers and a collapsed section shown as one line. The grid layout's rows and columns, margins and limits are checked too. `indexPathForItemAtPoint:`, `itemAtIndexPath:`, `visibleItems` and `scrollToItemsAtIndexPaths:scrollPosition:` find and show items. Selection by code calls no delegate methods; selection by clicks, shift and command clicks and the arrow keys calls the delegate's should, did and highlight methods, with empty and multiple selection allowed or not. Items and sections are inserted, deleted, moved and reloaded, alone and inside `performBatchUpdates:completionHandler:`, and the selection and the items in sight follow them |
| `appkit_collections_legacy` | (freemac 1.212, Ferry 0.38.0) `NSCollectionView` of the older kind, with no display. A content array and an item prototype made in code, whose class makes its own view in `loadView`, give one copy of the prototype for each object. The grid comes from the prototype's size, `maxNumberOfRows`, `maxNumberOfColumns`, `minItemSize` and `maxItemSize`, and is checked with `frameForItemAtIndex:` and `frameForItemAtIndex:withNumberOfItems:`. When the content changes, the items of objects that stay are kept. `content` and `selectionIndexes` are bound to an `NSArrayController` and followed both ways, a click and a command click select, and an observer of `selectionIndexes` hears each change. The background colours are drawn into a bitmap, one colour and then two colours in rows |
| `appkit_collections_nib` | (freemac 1.212, Ferry 0.38.0) A collection view of the older kind read from a keyed nib and from the same nib in the `NIBArchive` form, with no display. Its settings come from the nib (selectable, multiple selection, columns, the smallest item size and the background colour). Its item prototype, of the app's own class by a class swapper, is copied for each content object with a view, field and button of its own. The copies' outlets point into their own views, each field is bound to its item's `representedObject.name` and changes when the object does, and each button's action goes to File's Owner |
| `appkit_rulers` | (freemac 1.212, Ferry 0.38.0) `NSRulerView` and `NSRulerMarker` on a scroll view, with no display. `hasVerticalRuler`, `hasHorizontalRuler` and `rulersVisible` make and show the rulers, and the content view is moved over to make room for them, also when `ruleThickness` or `reservedThicknessForMarkers` changes. The default drawing is checked in a bitmap (the background, the edge next to the content and the inch marks). A unit registered with `registerUnitWithName:abbreviation:unitToPointsConversionFactor:stepUpCycle:stepDownCycle:` can be chosen, and an unknown one raises `NSInvalidArgumentException`. A marker is added and drawn, dragged by the mouse with the client's should, will and did calls (the client moving it to a multiple of 5), dragged off and kept by the client, and dragged off and removed. A click away from the markers goes to the client's `rulerView:handleMouseDown:`, `trackMarker:withMouseEvent:` adds a marker with the client's say, and setting a new client view tells the old one and clears the markers. A ruler class of the program's own, set with `+setRulerViewClass:`, draws line numbers in `drawHashMarksAndLabelsInRect:` from the clip view's bounds, as Sequel Pro's line-number ruler does, and is checked in a bitmap before and after scrolling |
| `graphics_shadows` | (freemac 1.213, Ferry 0.39.0) Shadows drawn by Core Graphics, checked pixel by pixel in bitmap contexts. A filled rectangle with an offset and no blur casts the default shadow (black at one third) to its right and below it, and nothing above or to the left. A shadow set with no colour draws none, and one set before a save is gone after the restore. A shadow in a colour of its own, half transparent, blends with what is under it. The offset is in base space whatever the current transform. A blurred shadow grows lighter away from the shape's edge, the same on every side, and leaves the inside of a hollow shape white. Strokes, images, gradients and lines of text cast shadows too, a gradient drawn in a clip has no room for one, and a transparency layer casts one shadow for everything in it. An alpha-only context gets its shadow in alpha |
| `appkit_tracking` | (freemac 1.213, Ferry 0.39.0) `NSTrackingArea`, tracking rectangles, cursor rectangles and `NSCursor`, with no display, driven by mouse events sent to a window. An area's options, owner and user info are kept, and a copy is equal but not the same object. Going into an area sends `mouseEntered:` and `mouseMoved:` to its owner, even when the window takes no mouse-moved events, and going out sends `mouseExited:`. An event made by hand with `enterExitEventWithType:` carries its tracking number and user data, and an owner that isn't a view gets the area in its events. With views inside and beside each other, exits come before entries. An area is live only as its options say: in the key window, while its view is first responder, or always. An area assumed to have the mouse in it is told it left on the first move outside. An area in the visible rect follows the view as it grows, and a hidden view's area is never entered. While a button is held, an area not enabled during drags waits for the button to come up. `updateTrackingAreas` is sent once the view is put in a window, after its frame or its superview's bounds change, and not when nothing changed. A tracking rectangle has its tag in its events and isn't listed by `trackingAreas`. Cursors are pushed and popped, an image cursor keeps its hot spot, an area with cursor updates sets the I-beam and the arrow comes back on the way out, and cursor rectangles set their cursor, can be turned off and on, and go away when discarded. An area removed while the mouse is in it sends nothing more |
| `appkit_animation` | (freemac 1.213, Ferry 0.39.0) `NSAnimation` and `NSViewAnimation`, with no display. The defaults, the four curves at a quarter, half and the end, progress held to 1, progress marks in order and each sent once, a mark removed, the delegate's own value for a progress, an archive, a copy and a duration below 0 (`NSInvalidArgumentException`). A blocking animation asks its delegate whether it may start, passes each mark to the delegate and the notification, ends, and returns only after its duration with more than three frames drawn. One that its delegate won't let start doesn't run. A non-blocking one returns at once, can be stopped part way and started again from there, and starts over once it has ended. One animation starts another at a mark and stops a third. A view animation moves and resizes a box between its frames, fades a view out (hidden at the end, its alpha given back) and in, hides a view given an empty end frame, and moves and resizes a window. The animator proxy inside an `NSAnimationContext` group, with a completion handler, and outside a group, leaves the values set by the end |
| `foundation_distnote_alone` | (freemac 1.213, Ferry 0.39.0) `NSDistributedNotificationCenter` with no session bus, working within the program. Nothing is delivered before the run loop turns. Observers by name and by object, a block observer given user info with words and a date, and removal. While the center is suspended, the four suspension behaviours (drop, coalesce, hold and deliver at once) and a post to be delivered at once. An object that isn't a string raises `NSInvalidArgumentException`, and the local type gives the same center |
| `foundation_distnote_alone quiet` | (freemac 1.213, Ferry 0.39.0) With no session bus, the test's stderr is empty |
| `foundation_distnote` | (freemac 1.213, Ferry 0.39.0) The same checks on a private session bus (`dbus-run-session`, skipped without it), and then the test starts itself again as a second program with `NSTask`. The second program says it is ready, its notification reaches an observer of the name, and the first answers with an object and user info that the second checks and sends back. The second program exits 0 |
| `appkit_running` | (freemac 1.213, Ferry 0.39.0) `NSRunningApplication` and NSWorkspace's running applications, with no display. The current application is the same object each time, with our process, a name, no bundle identifier (the test isn't in a bundle), our program, a launch date in the last minute, and finished launching. It is found by its process and in the workspace's list, and it is frontmost only once it is active. The test then makes an .app from its own program, starts it with `NSTask`, and finds it by its bundle identifier and by its process, with its name, bundle, program and launch date. It can't be hidden or activated from here, `terminate` ends it with SIGTERM and `forceTerminate` ends a second copy with SIGKILL, and none is left running after |
| `foundation_charset` | (freemac 1.213, Ferry 0.39.0) `NSMutableCharacterSet` and the further parts of `NSCharacterSet`. Ranges and strings added and removed, a union with the whitespace, an intersection and inversion. A string with an emoji gives a set with a member in plane 1, and a range in plane 1 has none in plane 0. The control, uppercase, lowercase, capitalized, non-base, decomposable, illegal and symbol sets are checked on a few characters, and the class's own makers give mutable sets that change without changing the shared ones. A bitmap is 8192 bytes for the first plane and 8193 more for each further plane with a member, and is read back from data and from a file. Supersets, equality between a set from a string and one from a range, mutable and immutable copies, inverted sets (an older set inverted holds the characters past the first plane), and trimming with a mutable set. The URL sets percent encode a string for a query, a path, a user and a host, decoding gives the string back, and bad escapes give nil |
| `appkit_attachment` | (freemac 1.213, Ferry 0.39.0) `NSTextAttachment`, with no display. An attachment's string is one U+FFFC under `NSAttachmentAttributeName`, and a line with one is wider by the image's width. Its image is drawn inline into bitmaps, upright in unflipped and flipped contexts, with its bottom on the baseline, and at the bounds it is given, 4 points below the baseline. An image is read from an attachment's PNG data, and a file wrapper's contents are its contents. A cell that draws itself is drawn at its size, a plain `NSTextAttachmentCell` takes its image's size, and an `NSTextView` draws the image in its text. An attachment is archived and read back |
| `appkit_swapped_init` | (freemac 1.327, Ferry 0.145.0) An app that swaps NSTextField's `-initWithFrame:` for its own at start-up, as wxWidgets does: text fields (and secure text fields, which are text fields) run the app's method, while buttons, tables, outline views and sliders made afterwards don't; and the `+load` of a class with no instance methods runs |
| `stdio_buffer` | (freemac 1.328, Ferry 0.146.0) A Mac program that writes into stdout's buffer itself, as the fmt library does: one `putc_unlocked` makes the buffer, the byte is taken back, text is copied in and `_p` and `_w` moved by hand. Its lines come out in order with `printf`, `putchar`, `putc`, `fputc`, `putc_unlocked`, `puts` and `fputs`; stdout is line-buffered and stderr unbuffered; a file's bytes are written out before `ftell` and at `fclose`; `setvbuf` with `_IONBF` after the buffer was made sends bytes straight out; and a last line with no newline comes out at exit |
| `login_env` | (freemac 1.328, Ferry 0.146.0) A program started with USER and LOGNAME unset gets both, set to the signed-in user's name, as launchd does on a Mac |
| `exit_threads` | (freemac 1.328, Ferry 0.146.0) Eight threads call `exit` at the same moment: the program ends with their status and its exit handler runs once (run three times) |
| `libc_xournalpp` | (freemac 1.329, Ferry 0.147.0) `mkostemp` closes on exec and `mkostemps` keeps its suffix; `nftw` walks a folder with a file, a subfolder and a link, with a Mac's entry kinds and depths, and with `FTW_DEPTH` gives folders after their contents; `lchmod` on a link succeeds; the file system table and network services are read; `initstate` and `setstate` repeat a random sequence; Mach-O headers, load commands and symbols are byte-swapped; and `_NSGetMachExecuteHeader` gives the program's own header |
| `libc_qt` keys | (freemac 1.329, Ferry 0.147.0) Collation keys sort as GLib reads them (a byte length at offset 8, then bytes compared with `strcmp`) and as `UCCompareCollationKeys` compares them |
| `darktable_calls` unflipped | (freemac 1.329, Ferry 0.147.0) An unflipped view like GTK 3.24.51's, whose IOSurface's first rows are blue: the window shows blue at the top |
| `libffi_closures` | (freemac 1.330, Ferry 0.148.0) libffi through its Mac name: a closure is allocated, a cif and closure prepared, and the cif, function and user data sit at 24, 32 and 40 as a Mac's libffi keeps them; calling through the closure's code reaches the function with its argument and user data, twice, and the closure is freed |
| `toolkit_env` | (freemac 1.330, Ferry 0.148.0) `GTK_PATH` and `GDK_PIXBUF_MODULE_FILE` set, read back, replaced and unset by a program with `setenv`, `putenv` and `unsetenv`, with `EINVAL` for an empty name or one with `=`; `XDG_DATA_DIRS` set and read back by the program while this system's own programs keep theirs (freemac 1.350); and a plain variable set the same way still reaches a child started with `system` |
| `appkit_window_min_size` | (freemac 1.331, Ferry 0.149.0) With no display, a window with no minimum size takes a 100 by 30 frame; given a minimum content size of 344 by 202, a frame set to 100 by 30, to 500 by 30 or to nothing is raised to that minimum in each direction, keeping its top edge (its origin moves down by what it grew), and a larger frame is taken as set |
| `appkit_modal_mouse_up` | (freemac 1.332, Ferry 0.150.0) In a modal session, the release of a left or right button for another window reaches that window, and its presses and keys don't; the modal window gets its own press |
| `coreaudio_auhal` | (freemac 1.335, Ferry 0.153.0, added to) An output unit stopped, uninitialized and disposed of, then, after 40 other units have come and gone, stopped, uninitialized, asked a property and disposed of again: each call fails with an error, and a new unit still works |
| `appkit_modal_popup` | (freemac 1.338, Ferry 0.156.0) During a modal session for a wizard, a menu at pop-up menu level and a titled window ordered front: front to back, the menu, the wizard, the other window, the main window; the menu, which works when modal, gets its press, release and, once key, its key; the other window gets nothing; a key typed while the wizard is key goes to the wizard |
| `graphics_null_context` | (freemac 1.338, Ferry 0.156.0) Core Graphics calls given no context (save, translate, fill, stroke, clip) do nothing; its transform is the identity, its clip null, a point converts unchanged, a copy of its path is none |
| `appkit_display_image` | (freemac 1.338, Ferry 0.156.0) Without the say to record the screen, a picture of the main display, of a corner of it, and of a rectangle half off it is black and opaque at the size asked for in pixels (cut to the display); one off it, or of a display that isn't there, is none |
| `libsystem_dnssd` | (freemac 1.338, Ferry 0.156.0) `DNSServiceBrowse`, `DNSServiceResolve`, `DNSServiceRegister`, `DNSServiceGetAddrInfo`, `DNSServiceCreateConnection` and `DNSServiceQueryRecord` answer -65563 (the service isn't running) and set the reference to none; `DNSServiceRefSockFD` gives -1 |
| `security_cdsa` | (freemac 1.338, Ferry 0.156.0, added to) A system authority's trust settings in the system domain: empty, which means trusted for everything; in the user's domain: none (-25300) |
| `coreaudio_pulse` | (freemac 1.338, Ferry 0.156.0, added to) Recording from a sink's monitor while the sink is suspended: the callbacks go on with silence, and stopping takes under a second |
| `appkit_x11_popup_focus` | (freemac 1.339, Ferry 0.157.0) On an X display with no window manager, where the focus follows the pointer: with the pointer in a key window, a window that can't become key opening over it under the pointer leaves the window key and isn't key itself; once it closes the window is still key; the pointer on the desktop takes the key away |
| `appkit_qt_popups` (window off the screen) | (freemac 1.340, Ferry 0.158.0) A titled window set to run past the right and bottom of the screen's visible area before it is first shown comes up inside it, its size and its top kept |
| `appkit_qt_popups` (zoom before shown) | (freemac 1.340, Ferry 0.158.0) A resizable window zoomed before it is ordered front comes up filling the screen's visible area and says it is zoomed; zoomed again, it has its old frame back and isn't |
| `mach_notices` | (freemac 1.345, Ferry 0.163.0) Notices for ports shared between two processes: a receive right that came from another process, which kept a send right, gets no no-senders notice while that process lives and gets it, from the kernel (a zero audit token), once the process ends; the other process's port becomes a dead name with a dead-name notice that carries a reference of its own; a dead name sent in a message arrives as `MACH_PORT_DEAD`, and moving it leaves one reference |
| `appkit_settings_panes` | (freemac 1.348, Ferry 0.166.0) A settings pane laid out by Auto Layout as MacDown's are: a regular checkbox's alignment insets are 2 at the top and bottom and a small one's 3, so checkboxes 6 apart by their constraints are 20 apart by their frames; a regular pop-up's insets are 2, 3, 3 and 3, its frame 25 tall, and a label held to its middle sits on the middle of its bezel; a label held by its middle to a pop-up and by its baseline to a checkbox keeps its height over five layouts; a titled box decoded from a nib whose constraint to its content view measures from the box's top has that view reach up over the title, and one whose constraint measures from under the title keeps it there, the checkbox in each drawn where the nib has it; a clip view decoded from a nib with flags 2 doesn't draw its background and one with flags 6 does; setting a window's content view tells the view controllers that their views will and did disappear and appear, and nothing when it is the same view |
| `appkit_text_undo` | (freemac 1.348, Ferry 0.166.0) A text view that allows undo, in a document's window: the window's undo manager is the document's; text set by the program isn't undoable; typing five letters one event at a time and deleting two back is one Typing step, undone and redone whole; typing after moving the insertion point is a step of its own; Cut is its own step; the document is edited after each change and unedited once all are undone; a text view that doesn't allow undo registers nothing; a delegate's `undoManagerForTextView:` gets the changes in place of the window's |
| `appkit_qt_text` | (freemac 1.349, Ferry 0.167.0) What Qt 5 needs for its menu and its copied text: `setMenu:` on the application sets its main menu and `menu` reads it back; an item holding only UTF-16 text (little-endian, with a byte-order mark, and big-endian as the external type) or only Mac Roman answers `stringForType:` and `dataForType:` for the plain string type, an item with a string of its own keeps it, and one with a picture has none; text promised through the Pasteboard Manager in Mac Roman and UTF-16, as Qt does, lists the plain string type and is kept when read |
| `cxx_wide_locale` | (freemac 1.349, Ferry 0.167.0) `std::ctype<wchar_t>` asked with the Mac's class masks, in the "C" locale and in C.UTF-8: one character's classes, a range's masks, `scan_is` and `scan_not`, `std::isspace` and `std::isalpha` with a locale; a `std::wistringstream` read word by word and number, `ignore` up to the end of a line, and a comment line skipped with `ignore` (skipped without libc++, like the other C++ tests) |
| `appkit_jogl_calls` | (freemac 1.347, Ferry 0.165.0) The older calls JOGL makes: the main display's current mode as a dictionary with its width, height, 32 bits a pixel and a refresh rate read as a whole number, the same dictionary when asked again, one mode available, the best mode for its own size found exactly, switching to it working and to another size not; `NSAddImage` loading OpenGL, `glGetString` defined in it and looked up there, a name it hasn't not, and no image for a library that isn't there; a view that moves posts `NSViewGlobalFrameDidChangeNotification` once |
| `appkit_java_menu` | (freemac 1.347, Ferry 0.165.0) An app whose `NSApplication` answers `usingDefaultNib`, as Java's does, gets the usual application menu when it asks for a nib with no path: About first, Settings with tag 42, the app's Services menu, Quit last on Cmd-Q; a plain app gets nothing, and a second ask leaves the menu alone |
| `appkit_x11_order_front` | (freemac 1.347, Ferry 0.165.0; needs Xvfb) `-orderFront:` on a shown window while another is key brings it forward and leaves the keys where they were; a dialog and its owner that bring each other forward, as Java's do, don't take the keys from each other; `-makeKeyAndOrderFront:` still moves them |
| `opengl_cgl` (legacy is 2.1) | (freemac 1.347, Ferry 0.165.0, added to) A legacy context reports OpenGL 2.1 and shading language 1.20, as a Mac's does, and asking for the version as numbers gives `GL_INVALID_ENUM` and writes nothing |
| `libsystem_wings` | (freemac 1.346, Ferry 0.164.0) What Erlang asks of libSystem: `sysconf(_SC_IOV_MAX)` above zero; `posix2time` and `time2posix` giving the time back; `SIGCHLD` set to ignore reads back as ignored, and a child the program forked itself is reaped (`waitpid` then fails with `ECHILD`); `system` still returns the exit status of a child; with `SIGCHLD` back to its default, a child is waited for as usual; `OpenCL.framework` opens |
| `libsystem_brave` | (freemac 1.345, Ferry 0.163.0) `getmntinfo_r_np` (the mounts, the root among them, and `EINVAL` for a null pointer) and `_dirhelper`, whose three folders match `confstr` with `_CS_DARWIN_USER_DIR`, `_CS_DARWIN_USER_TEMP_DIR` and `_CS_DARWIN_USER_CACHE_DIR` and end in a slash; another folder and too small a buffer give `NULL` |
| `appkit_brave` | (freemac 1.345, Ferry 0.163.0) What Brave asks of AppKit: `NSThemeFrame` and `NSNextStepFrame` as views, and a class built on one; `NSGlassEffectView` and `NSGlassEffectContainerView` with their content, corner radius and spacing; a bitmap's colour space as an object (RGB and grey); `_NSServiceEntry` and `_NSServicesMenuUpdater` with the methods Chromium swaps, filling an empty Services menu; a menu item chosen by its index; the app's delegate told of the launch once and of an `NSApplicationWillTerminateNotification` the app posts itself |
| `mach_ports` (dead-name references) | (freemac 1.345, Ferry 0.163.0, added to) A dead name with a dead-name notice has three references, the notice's among them, and goes after three deallocations |
| `pthread_handle` | (freemac 1.344, Ferry 0.162.0) A thread's `pthread_t` as a Mac program uses it: it starts with a Mac's signature; cleanup handlers pushed by writing through `pthread_self()`, as a Mac's macros do, mixed with Ferry's own, run newest first at `pthread_exit`, and one pushed and popped that way leaves thread-local storage and `errno` as they were; the handle is the same from `pthread_self` and `pthread_create`, and `pthread_join`, `pthread_kill`, `pthread_threadid_np`, `pthread_getname_np`, `pthread_get_stacksize_np` and the Mach port calls take it |
| `appkit_qt_cocoa` | (freemac 1.344, Ferry 0.162.0) A window shown with no first responder chosen makes the first view in its content that takes one first responder, the top one of two; an initial first responder, or one the program chose before, wins; with nothing to take it the window keeps it. A slider made in code has an `NSSliderCell` holding its range and value, whose bar and knob rectangles sit inside the slider with the knob where the value puts it, and which draws an accent-filled bar and a white knob into the current graphics context; a cell the program set is kept |
| `foundation_defaults_command` | (freemac 1.343, Ferry 0.161.0) A program that runs `/usr/bin/defaults`, through `NSTask` or `fork` and `execv`, gets Ferry's own: the global `AppleLocale` and `AppleLanguages` follow `LANG`; a missing key fails with no output; a global setting and an app's own setting written with it are seen through `NSUserDefaults`; settings an app saved read back in the Mac's format, with their type, and a deleted one is gone; `domains` lists the apps' domains |
| `appkit_childwindows` (title bar above the screen) | (freemac 1.343, Ferry 0.161.0, added to) A titled child window ordered front with its top above the screen comes down onto it and keeps its height |
| `graphics_cgfont_cairo` | (freemac 1.342, Ferry 0.160.0) The font calls Cairo's Quartz backend looks up: a character's glyph, the same as Core Text's, and none for a character the font hasn't; the font's box; a glyph's outline as a path at a given size, as tall as its box and on the baseline; and a bitmap context that smooths its text |
| `appkit_x11_tracking_rect` | (freemac 1.342, Ferry 0.160.0) On the tests' X display, a program that reads its events from the queue itself, as GTK does, gets a tracking rectangle's entered and exited events there, with its user data, ahead of the move that crossed it, and when the pointer leaves the window from inside it; sent on, they reach the rectangle's owner with its tag; a removed rectangle gives none. A tracking area over the same rectangle that asks for entered and exited events gets them queued the same way, with the area and its user info, and sent on they reach the area's owner; an entered event the program makes with the area's tracking number names that area, and one with another number names none (freemac 1.350) |
| `foundation_framework_bundles` | (freemac 1.353, Ferry 0.171.0) `NSBundle bundleWithPath:` on /System/Library/Frameworks/OpenGL.framework, which has no folder here, gives a bundle named OpenGL.framework that loads and finds `CGLEnable`, and the same bundle again; `bundleWithIdentifier:` with `com.apple.opengl`; `CFBundleGetFunctionPointerForName` finds `CGLGetCurrentContext`; a framework Ferry hasn't, by path or identifier, gives none |
| `foundation_zettlr_calls` | (freemac 1.354, Ferry 0.172.0) `canonicalLanguageIdentifierFromString:` gives en-US for en_US and en-us, zh-Hans-CN, de, and pt-BR with the variant left out; `vm_allocate`, `mach_vm_allocate` and `mach_vm_map` each reserve a terabyte, and its first and last bytes can be written and read back |
| `libsystem_beekeeper` | (freemac 1.356, Ferry 0.174.0) `__math_errhandling` answers 2 (MATH_ERREXCEPT); ports whose receive rights go with a message, or a no-senders notice to themselves, still waiting keep no descriptors, 300 times over, and neither do ports whose message was read first |
| `appkit_joplin_calls` | (freemac 1.355, Ferry 0.173.0) `NSApplication` keeps the Windows, Services and Help menus it is given after the program lets them go, gives them back by title, lets the Services menu go when it is given another, and lets each go when it is given nil |
| `libsystem_joplin` | (freemac 1.355, Ferry 0.173.0) A non-blocking connect to a closed loopback port, waited for with kqueue, gives a write event with EOF and the refused error, then `SO_ERROR` gives ECONNREFUSED once and 0 after; waited for with poll, the same |
| `libsystem_sysctl` (swap figures) | (freemac 1.353, Ferry 0.171.0, added to) `vm.swapusage` gives 32 bytes, its used and available bytes add up to the total, and its page size is the system's |
| `foundation_dispatch` (work that keeps queuing more) | (freemac 1.352, Ferry 0.170.0, added to) Work on the main queue that queues the next piece of work each time it runs, as a display link does, keeps running while the run loop runs, a timer due meanwhile still fires, and the loop comes back by the date it was given |
| `appkit_x11_clipboard_keep` | (freemac 1.351, Ferry 0.169.0) On the tests' X display, with a stand-in `wl-copy`: a PNG on the general pasteboard with no text goes on the system clipboard as an image and, as the program exits, is handed to `wl-copy` as `image/png`; copied text is handed on as text; a program that copied nothing hands on nothing |
| `rpath_chain` | (freemac 1.351, Ferry 0.169.0) An `@rpath` library found only through the run path of a library further up the chain that loaded it: the program links the top library, whose run path names the folder of the leaf that the middle library needs, and the middle library's own run path leads nowhere |
| `free_static` | (freemac 1.351, Ferry 0.169.0) `free` given a static buffer, a block inside a zeroed one, a static object and a constant string leaves each alone and unchanged, and malloc still works after |
| `libsystem_sdl` | (freemac 1.341, Ferry 0.159.0) Complex multiplication and division in double, float and long double give the right answers through the compiler's helpers; `~/Library/Preferences` is a folder an app can make its own folder in |
| `coreaudio_queue` | (freemac 1.341, Ferry 0.159.0, added to) A queue made with a run loop keeps that loop waiting: running it for a tenth of a second times out instead of returning at once, and once the queue is disposed the loop has nothing to wait for |
| `appkit_window_min_size` | (freemac 1.341, Ferry 0.159.0, added to) `oneShot` and `mouseConfinementRect` keep what they are set to |
| `mac_thread_block` | (freemac 1.337, Ferry 0.155.0, added to) A key with a destructor whose value a thread set: the value is in the thread block's slot for the key, and when the thread ends the destructor gets the value with the slot, and `pthread_getspecific`, already cleared |
| `appkit_window_min_size` | (freemac 1.337, Ferry 0.155.0, added to) A borderless window with a 200 by 3000 minimum size takes the 200 by 400 frame it is set to |
| `appkit_controls` | (freemac 1.337, Ferry 0.155.0, added to) `separatorItem` asked of a subclass of `NSMenuItem` gives a separator of that subclass, whose own methods answer |
| `libsystem_dlsym` | (freemac 1.337, Ferry 0.155.0, added to) The test's bundle as a module: an object file image made from its file, linked privately, its function found with `NSLookupSymbolInModule` and run, its name, unlinked and the image destroyed; a library that isn't a bundle refused as inappropriate and a missing file as unreadable; `get_etext`, `get_edata` and `get_end` in order |
| `mach_ports` | (freemac 1.336, Ferry 0.154.0, added to) The task port's send right taken up by one and back down by one, as Chromium 87 does before it hands the port over, and its receive right refused |
| `qtwebengine_env` | (freemac 1.336, Ferry 0.154.0, added to) A bundle laid out as OpenShot's is, with no QtWebEngineCore framework, a `QtWebEngineProcess` next to its program and a shell script as its program: the script's program runs with the sandbox off and pages drawn in software |
| `appkit_bitmap_pixels` | (freemac 1.336, Ferry 0.154.0) `NSBitmapImageRep`'s `getPixel:atX:y:` and `setPixel:atX:y:` on 8-bit RGBA (a pixel written through `bitmapData` read back, a pixel set and read back by sample, by colour and by byte, a point outside left alone), 16-bit grey (white, half and an untouched pixel, and the white pixel's colour) and 1-bit grey (the bits set at both ends of a row) |
| `appkit_table_dragging` | (freemac 1.336, Ferry 0.154.0, added to) The older `dragImage:at:offset:event:pasteboard:source:slideBack:` drag coming back only after the drop, with the moves and the release already waiting in the queue, as Qt 5 counts on |
| `cxx_big_frame` | (freemac 1.334, Ferry 0.152.0) A C++ exception thrown through a function with a 64 KB frame that probes the stack with `___chkstk_darwin`, whose compact unwind encoding points one byte past the size; it is caught three times and the callee-saved registers are kept |
| `appkit_juce_calls` | (freemac 1.333, Ferry 0.151.0) Windows listed front to back, a pop-up menu level above the rest and a window brought forward ahead of the one before it; the window under a point is the menu over it; ligatures off give one glyph per character |
| `foundation_surge_calls` | (freemac 1.333, Ferry 0.151.0) vDSP element-wise calls and an out-of-place FFT, Unicode to Mac Roman, an interval timer that fires, MIDI 2.0 event lists that share a packet at one time, audio work groups and the page size |
| `appkit_qt_style` shared button | (freemac 1.332, Ferry 0.150.0) One NSButton drawn as Qt 5.15.12 draws its push buttons: plain white, coloured with Return as its key, grey while pressed and white again; drawn as a selected tab (push on/off, on) it is coloured, and drawn as a plain push button after that, white |
| `foundation_applescript` | (freemac 1.213, Ferry 0.39.0; runs scripts since freemac 1.326, Ferry 0.144.0) `NSAppleScript` through Ferry's own AppleScript: a script compiles and runs and answers what it came to as text, one that comes to nothing answers the null descriptor, one that fails answers nil with an error dictionary (the script's own message and number, a brief message, the program's name and where in the source), and one that won't read doesn't compile (-2741). A copy keeps the source, a script read from a file runs, a file that isn't there gives nil with error -43, and `/usr/bin/osascript` started with `NSTask` runs too |
| `foundation_applescript quiet` | (freemac 1.326, Ferry 0.144.0) Nothing the scripts do leaves a word on the program's own standard error |
| `launch_osascript` | (freemac 1.326, Ferry 0.144.0) Ferry's `osascript`, run by a Mac program (by plain name and by path) and by hand, with stand-ins for what it runs: the language (text, numbers, lists, records, handlers, `try`, text item delimiters), syntax and execution errors in osascript's form, `do shell script` with administrator privileges through pkexec, notifications, the clipboard and the volume, `display dialog`, `display alert` and `choose from list` through freemac-script-dialog (a Cancel button cancels with -128), and System Events against a stand-in Wayfire: the frontmost process, every process where background only is false and its bundle identifiers, and keystrokes, which an app the user hasn't allowed may not send (1002) until the user allows it |
| `webkit_linked` | (freemac 1.214, Ferry 0.40.0) Ferry's `WebKit.framework` with no display, in a home of its own. The classes and their defaults, which need neither WebKitGTK nor a display: a `WKWebViewConfiguration` with its preferences, user content controller, website data store (the default one, persistent) and process pool, and a copy that shares them; `WKPreferences`, non-persistent data stores (each its own) and the data types; `WKUserScript`, `WKContentWorld` (the page's world is one object, a named world is the same object each time), `WKSnapshotConfiguration` and `handlesURLScheme:`; the constants; `WebPreferences`' standard values and `WebUndefined`. Then web views made where they can't be shown: a `WKWebView` whose loads give nil, whose script and snapshot give `WKErrorDomain` errors and whose data store still removes data, and an older `WebView` whose script gives an empty string, both put in a window and drawn; stderr says once that web views need a display and will stay empty, and the program goes on. Run with the argument `classes` under `LD_DEBUG=libs`, it shows that WebKitGTK is opened only by programs that make a web view |
| `webkit_missing` | (freemac 1.214, Ferry 0.40.0) The same program as `webkit_linked`, run as if WebKitGTK weren't installed (`FERRY_WEBKITGTK` names a library that isn't there): the same output, and stderr says once that web views need WebKitGTK (libwebkit2gtk-4.1), which isn't installed |
| `webkit_wkwebview` | (freemac 1.214, Ferry 0.40.0) `WKWebView` with this system's WebKitGTK, on an X display of the tests' own (Xvfb), in a home of its own, loading only strings, data and local files. The configuration's defaults, user scripts at the start and the end of the document, a second message handler of the same name (which raises) and a data store given in the configuration. An HTML string, data and a file are loaded, with the navigation delegate's calls in order (the action and its type, start, the response and whether it can be shown, commit and finish, each with the navigation its load gave) and the title, URL, loading and progress after each; key-value observing of the same properties. A message from the page to a script message handler, with its body as Foundation objects, its web view and its frame. `evaluateJavaScript:completionHandler:` giving numbers, strings, booleans, arrays, dictionaries, null, undefined and dates, an unsupported result and an exception as `WKErrorDomain` errors, and a value kept apart in a content world of its own. A link clicked in the page, back, forward and reload, the back-forward list and its items, a request for a file, a file that isn't there (`NSURLErrorDomain` -1100) and a navigation the delegate cancels; `goForward` with nothing ahead; a removed handler gone from the page; data removed from a store; and `takeSnapshotWithConfiguration:completionHandler:` giving an image of the size asked for with the page's colour in it |
| `webkit_ui` | (freemac 1.214, Ferry 0.40.0) `WKUIDelegate` with this system's WebKitGTK, on the tests' own X display. A page's `alert`, `confirm` (answered later, yes and no) and `prompt` (answered with text and cancelled) reach the delegate and give the page its answers. A window the page opens with `window.open` is asked for with `webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:`; the web view made with the configuration given shows the page, with the opener's data store, and `window.close()` reaches `webViewDidClose:`. A delegate that gives nil, and no UI delegate at all, give the page what a Mac gives it: no dialog, `false`, `null` and no window |
| `webkit_legacy` | (freemac 1.214, Ferry 0.40.0) The older `WebView` with this system's WebKitGTK, on the tests' own X display. `WebPreferences`, standard and by identifier, with their change notifications; `canShowMIMETypeAsHTML:`, the group name and the main frame. An HTML string, a file, a link clicked, back, a main frame URL set, a load the policy delegate ignores and a file that isn't there, with the frame load, policy and UI delegates' calls in order (the policy for the navigation and for the type, start, commit, the window object cleared, the title, finish and failure) and the progress notifications. `WebDataSource` with its request, response, data and title. `stringByEvaluatingJavaScriptFromString:`, also from inside a frame load delegate's call. `WebScriptObject`: the window object, values of each kind, `valueForKey:`, `callWebScriptMethod:withArguments:`, `webScriptValueAtIndex:`, setting and removing values, `evaluateWebScript:` and exceptions giving `WebUndefined`. A new window asked of the policy delegate with `decidePolicyForNewWindowAction:` (freemac 1.217, Ferry 0.42.0), then with `webView:createWebViewWithRequest:` and shown with `webViewShow:`; no UI delegate; the text size and the user agent |
| `webkit_embed` | (freemac 1.214, Ferry 0.40.0) The GTK web view inside AppKit's window, with this system's WebKitGTK, on the tests' own X display. Where the GTK view is placed (from the window's top left) and how large the page says it is: over its `WKWebView` and the same size, clipped to what its superview shows, following the view when it is moved, made smaller, hidden and shown (and when its superview is), and when the window is made larger and the view's autoresizing follows. The first responder gives the GTK view the keyboard, and another view takes it away. The page stays when the window is ordered out and in, when the window is closed, and when the view is put in a new window and then a third; and GTK prints no warnings or criticals throughout |
| `appkit_hotkeys` | (freemac 1.215, Ferry 0.41.0) Global hotkeys, against a stand-in Wayfire with Strata's calls (`tests/tools/fake_wayfire.py`), in a home and runtime folder of the test's own and with no display. Two Carbon event handlers on the application target, the newest called first. Command-Option-Left, Shift-Command-V and F5 are registered with `RegisterEventHotKey` and reach Strata as Linux key numbers with their modifiers. The same combination again answers `eventHotKeyExistsErr`, and A alone and Shift-A answer `eventHotKeyInvalidErr`. Each press the stand-in sends reaches the handlers as `kEventHotKeyPressed` and then `kEventHotKeyReleased`, with its `EventHotKeyID` from `GetEventParameter` (by its type and by `typeWildCard`). A handler that answers `eventNotHandledErr` lets the next one have the event, and one that calls `CallNextEventHandler` gets the next one's answer. A global key-down monitor sees each press with its Mac key code, characters and modifiers, and a key nobody registered is sent to nobody. After `UnregisterEventHotKey` and `RemoveEventHandler`, the press goes nowhere and the removed handler isn't called, and a removed monitor sees nothing more. A local monitor sees the app's own key events in `sendEvent:` and keeps the one it answers nil for from going further |
| `appkit_hotkeys quiet` | (freemac 1.215, Ferry 0.41.0) With Strata there, the test's stderr is empty |
| `appkit_hotkeys_plain` | (freemac 1.215, Ferry 0.41.0) The same program against a Wayfire without Strata's calls: the hotkey is accepted with a reference and unregistered, and never pressed, as before |
| `appkit_accessibility` | (freemac 1.215, Ferry 0.41.0) The Accessibility API as Spectacle and ShiftIt use it, against the stand-in Wayfire (two displays: a built-in 1280x800 one with a 28-point bar at the top, and a 1920x1080 one to its left; four windows of two apps, one a dialog, and a panel), with no display. Before the user's say the process isn't trusted and calls answer `kAXErrorAPIDisabled`. `AXIsProcessTrustedWithOptions` with the prompt option asks once, through a stand-in for `freemac-allow-control` (`tests/appkit/fake_asker.sh`, freemac's own program answering Allow), and the process is then trusted. The system-wide element's focused application has the focused window's process and its title, and its focused UI element is the same window. The app's focused window and its three windows have their titles, subroles (a dialog for the one with a parent) and places from the main display's top left, one at a negative x on the other display. Position is settable and title isn't. Spectacle's left half of the main display's visible frame (size, position, size) goes to Wayfire as configure-view calls and reads back, and a window put on the main display from the other one is moved there with its output. Another app's window is minimized (set-minimized) and raised (focus-view), and its app is then the focused one. An unknown attribute answers `kAXErrorAttributeUnsupported`, a position given as a size `kAXErrorIllegalArgument`; a size isn't read as a point, a rectangle goes into an `AXValue` and back, and the type ids match. `NSScreen` lists both displays, the main one first, with frames and visible frames from Wayfire's outputs and work areas in a Mac's coordinates. The user's answer is kept in `~/.config/freemac/window-control.json` under the app's name, and once it is turned off there the process isn't trusted and a move answers `kAXErrorAPIDisabled` |
| `webkit_dom` | (freemac 1.217, Ferry 0.42.0) The older `WebView`'s DOM classes with this system's WebKitGTK, on the tests' own X display, with a page from a string. The document (`DOMHTMLDocument`, the main frame's and `mainFrameDocument`), its root, head, body, doctype, title and URL; one object for each node, also when a script gives it. Elements of the classes their tags have (`DOMHTMLHeadingElement`, `DOMHTMLParagraphElement`, `DOMHTMLLIElement`, `DOMHTMLAnchorElement` and others), text nodes, attributes and `DOMNamedNodeMap`; `getElementById:`, `getElementsByTagName:` and `querySelectorAll:` giving `DOMNodeList`, `querySelector:`, `getElementsByClassName:`, `webkitMatchesSelector:` and the links as `DOMHTMLCollection`. Making elements and text nodes, `appendChild:`, `insertBefore:refChild:`, `removeChild:`, `setAttribute:value:`, `className`, `innerHTML`, `outerHTML`, the title and an element's style. `offsetTop`, `clientHeight`, `scrollHeight` and `scrollTop` set on a scrolling box; `scrollIntoView:`, with the frame view's clip view at the page's new place at once. A bad selector and a node put into its own child raise `DOMException`; a plain object from a script is a `WebScriptObject`; after a new page, the old page's nodes give nothing and the new ones are new objects |
| `webkit_frames` | (freemac 1.217, Ferry 0.42.0) The older `WebView`'s frame views, subframes, resource load delegate, user style sheet and new windows, with this system's WebKitGTK, on the tests' own X display, loading only local files and strings. The main frame's `WebFrameView`, its `WebHTMLView` document view (flipped, a `WebDocumentView` and `WebDocumentText`) in a scroll view: as tall as a tall page, its clip view following the page when a script scrolls it (with `NSViewBoundsDidChangeNotification`), the page following `scrollPoint:` on the document view and `scrollToPoint:` on the clip view, both stopping at the end, and the document view twice as tall at a text size multiplier of 2. A page with a file frame and a `srcdoc` frame: each frame's policy, start, commit, title and finish told to the frame load and policy delegates for the right frame; `childFrames`, names, `findFrameNamed:` (also `_top` and `_parent`), each frame's document, data source, title, window, frame element and its `contentFrame`, and a subframe's frame view. The resource load delegate told of the page, its frames, style sheet and script (identifier, request, response and end) and of a missing image (`NSURLErrorDomain` -1100). A link clicked in a subframe and a subframe loaded by the program, each told for its own frame. A user style sheet from a file applied to the page, and not once turned off. `window.open`: the policy delegate's `decidePolicyForNewWindowAction:` first, then the new view, which shows the page, and the opener gets the new window |
| `foundation_encodings` | (freemac 1.219, Ferry 0.43.0) String encodings. More than twenty offered (UTF-8, Latin-1 and Shift JIS among them), with their names; the default C string encoding is UTF-8. A string with an accent, a dash and a euro sign in UTF-8, in Latin-1 strictly (nil) and lossily (`?`), in Windows-1252, Mac Roman and ASCII; UTF-16 with its byte-order mark, both byte orders, UTF-32 big-endian with a character past the Basic Multilingual Plane, Shift JIS, and the non-lossy ASCII escapes (`\351`, `€`). `canBeConvertedToEncoding:`, byte counts. Back from Latin-1, Mac Roman, Windows-1252 (curly quotes and the euro sign), UTF-16 with a byte-order mark and big-endian, Shift JIS, the non-lossy escapes and EUC-KR; bad UTF-8 gives nil. `getCString:maxLength:encoding:` that fits and one that doesn't, `cStringUsingEncoding:` in Latin-1 and NULL for ASCII, `getBytes:maxLength:usedLength:encoding:options:range:remainingRange:` stopping inside the range. Files read with `usedEncoding:`: UTF-8, UTF-16 by its byte-order mark, and Windows-1252 for bytes that aren't UTF-8; Latin-1 bytes read strictly as UTF-8 fail with Cocoa error 261. Core Foundation's IANA names and Windows code pages both ways, an unknown name, encoding names, the NS and CF numbers both ways, the system encoding (Mac Roman), `CFStringIsEncodingAvailable`, `CFStringCreateWithBytes`, `CFStringGetBytes` (whole, into a short buffer, and lossy with `?`), and the external representation in UTF-16 and back |
| `foundation_text` | (freemac 1.219, Ferry 0.43.0) Lines and paragraphs in a string with `\n`, `\r\n`, `\r` and U+2028: `getLineStart:end:contentsEnd:forRange:`, `lineRangeForRange:` (also at the end), `paragraphRangeForRange:`, `getParagraphStart:end:contentsEnd:forRange:`, U+2028 ending a line but not a paragraph. `enumerateSubstringsInRange:options:usingBlock:` by lines, paragraphs, lines backwards, words (with an apostrophe and a decimal number), sentences and composed characters, each with its substring and enclosing ranges; stopping after two words; `NSStringEnumerationSubstringNotRequired` giving nil. Composed character sequences with a combining accent and a surrogate pair, also from inside the pair and for a range. The four normalization forms (with a ligature and a circled digit) and `CFStringNormalize`. `rangeOfCharacterFromSet:` forwards, backwards, anchored (not found), anchored backwards and in a range. `stringByAddingPercentEscapesUsingEncoding:`, `stringByReplacingPercentEscapesUsingEncoding:` (nil for a bad escape), `CFURLCreateStringByAddingPercentEscapes` with extra characters to escape and `CFURLCreateStringByReplacingPercentEscapes` leaving one escaped |
| `foundation_cfmore` | (freemac 1.219, Ferry 0.43.0) Core Foundation from C. An array with no callbacks holding numbers: counts, `CFArrayContainsValue`, first and last index, sorting, `CFArrayBSearchValues` (found, between, past the end), `CFArrayApplyFunction`, `CFArrayReplaceValues`, inserting, exchanging, removing and `CFArrayRemoveAllValues`. Arrays with `kCFTypeArrayCallBacks`: an equal string found, sorting with `CFStringCompare`, `CFStringCreateByCombiningStrings`, `CFArrayAppendArray`, `CFEqual`, the type ID and `CFArrayGetValues`. A dictionary of C strings with key callbacks of its own (retain copies, release frees, its own equality and hash) over forty keys: `CFDictionaryGetValueIfPresent`, `CFDictionaryAddValue` not replacing, `CFDictionaryReplaceValue` not adding, `CFDictionaryGetCountOfValue`, `CFDictionaryApplyFunction`, and the keys freed on removal and emptying. The CFType dictionary created, mutably copied, listed with `CFDictionaryGetKeysAndValues` and copied again. UUIDs from a string, to bytes and back, constant UUIDs kept, a fresh one. File URLs in the POSIX, HFS and Windows path styles, extension, last component, parent; a web URL's host, query, fragment and port; the file system representation. The bundle keys, the Core Foundation version, the byte-order calls |
| `foundation_fileaccess` | (freemac 1.219, Ferry 0.43.0) In a home of the test's own. `enumeratorAtPath:` over a small tree, with each item's level and a file's attributes, and `skipDescendants`; `enumeratorAtURL:includingPropertiesForKeys:options:errorHandler:` skipping hidden files and package contents, and only the top level; a missing folder told to the error handler. `displayNameAtPath:` (an app without `.app`) and `componentsToDisplayForPath:`. `setAttributes:ofItemAtPath:error:` with permissions and a modification date, read back with the owner; a hard link (two links, one file number) and a symbolic link by URL. URL resource values: size, directory, name, package, hidden, symbolic link, parent, several at once; reachability of a file, a missing file (Cocoa error 260) and a web URL (262); `filePathURL`, `fileURLWithPathComponents:`. `writeToURL:options:error:`. `trashItemAtURL:resultingItemURL:error:` into the freedesktop.org trash with its `.trashinfo`, and a second item of the same name. Bundle resources by URL. An `NSFileCoordinator` with a presenter: a write makes it let go and tells it of the change, its own coordinator's write isn't told to it, a read, and removing the presenter |
| `foundation_asserts` | (freemac 1.219, Ferry 0.43.0) `NSAssert1` passing and failing (`NSInternalInconsistencyException` with the formatted message), `NSParameterAssert` (`NSInvalidArgumentException`, "Invalid parameter not satisfying: arg != nil"), an assertion in a class method, `NSCAssert2` and `NSCParameterAssert` in C functions. The current handler is one per thread, kept in the thread dictionary under `NSAssertionHandlerKey`, and a subclass put there is used instead (and needn't raise). `NSGarbageCollector` has no collector, `NSMakeCollectable` gives the same object, `NSAllocateCollectable` and `NSReallocateCollectable` give memory |
| `foundation_asserts messages` | (freemac 1.219, Ferry 0.43.0) The test's stderr has the five "*** Assertion failure in" lines, one for each assertion that failed with the standard handler |
| `appkit_childwindows` | (freemac 1.219, Ferry 0.43.0) With no display. Two child windows added above and below a parent (adding one again keeps it once); moving the parent moves them by as much, resizing in place doesn't; ordering the parent out hides them and ordering it in brings them back; a removed child stays where it is; `setParentWindow:` moves a child to another parent; closing that parent lets the child go. An `NSPanel` hides on deactivation and an `NSWindow` doesn't: deactivating the app hides the panel, activating brings it back, and one set not to hide stays. A floating panel's level. `ignoresMouseEvents`, `excludedFromWindowsMenu`, `collectionBehavior`, `animationBehavior` and a status-level window read back; the dock, pop-up menu and screen saver levels; flushing disabled twice and enabled twice; `NSDisableScreenUpdates`; `convertBaseToScreen:` and back |
| `appkit_affine` | (freemac 1.219, Ferry 0.43.0) With no display. `NSAffineTransform`: the identity; translate then scale (the scale applies to points first); a 90° rotation; appending and prepending a rotation; the inverse undoing a transform and a flat one left as it is; `transformSize:` without the translation; keyed archiving (secure) and copies; a struct set. `transformBezierPath:` leaving the original, `transformUsingAffineTransform:` rotating a path in place; `elementAtIndex:associatedPoints:` over a rectangle and a closed curve, and past the end (`NSRangeException`); `appendBezierPathWithPoints:count:`; `appendBezierPathWithArcFromPoint:toPoint:radius:` rounding a corner, and with no current point (`NSGenericException`). `concat` and `set` drawing into a bitmap |
| `foundation_loginitems` | (freemac 1.219, Ferry 0.43.0) Run as an app (`LoginTest.app`) with a login helper inside it, in a home of its own. The session's login items: empty at first, the app inserted last and another app first (with "hide at launch"), the seed moving on and an observer told; both read back in order with names and resolved URLs; their autostart entries in `~/.config/autostart` (the name, `Exec` running this ferry with the quoted app, starting at login, hide at launch); the property read back; found again with the same ID; inserting the app again first moves it; an app that has moved doesn't resolve (`fnfErr`, also through `LSSharedFileListItemCopyResolvedURL`); an entry switched off with `Hidden=true` drops out; removing (and removing again: `fnfErr`). Recent documents kept in memory and seen by a second list, then removed. `SMLoginItemSetEnabled` turning the helper on (an entry not listed in Dials, and not among the shared file list's items), an unknown helper refused, and off twice |
| `libcrypto loaded only when encrypting` | (freemac 1.200, Ferry 0.27.0) A program using only CommonCrypto's digests doesn't load this system's OpenSSL; one using AES does |
| `appkit_carbon` | The Carbon, Accessibility and SystemConfiguration answers, and the smaller AppKit and Foundation pieces |
| `appkit_scrolling` | (before this report, same branch) scroll views, scrollers, text views, RTF and HTML, progress indicators, boxes |
| `appkit_panes` | (freemac 1.155) tab views and split views: layout, selection, the delegates, dragging, collapsing, holding priorities, autosaved positions, both built from a nib |
| `appkit_statusbar` | (freemac 1.157) menu bar items, on a private session bus: their StatusNotifierItem properties and pictures, the dbusmenu layout of one item's menu (labels, ticks, a dimmed item, a submenu read on its own), clicks on menu items and on an item without a menu, hiding an item, and Quit |
| `appkit_tables` | (freemac 1.159) table and outline views: a cell-based table in a scroll view with its header tiled above it (geometry, drawing through its cells, a check box column), selection by click, shift- and command-click, double click and the arrow keys with the delegate's say, sorting by clicks on the header, columns resized by dragging the header's dividers and by each autoresizing style, rows inserted and removed; a view-based table making only the rows in sight and reusing their views; an outline view opened and closed by code, chevron clicks and the arrow keys, with items and rows mapped both ways; and both loaded from a nib with a prototype cell view |
| `appkit_controls` | (freemac 1.164) pop-up buttons, segmented controls, search fields, stack views and toolbars: a pop-up list's menu opened over the button with the chosen item lined up, chosen by click and click, by press, drag and release, by the arrow keys, Return, Space and typing, closed by Escape or a click outside, disabled items passed over, an item's own action, the menu's delegate and the will-pop-up notification, and full keyboard access; a pull-down list; segmented controls in each tracking mode, with disabled segments, drags off a segment, tags, a segment's menu, the keys and every distribution; search fields searching after a pause, at once or only on Return, cleared by Escape and the clear button, with recent searches kept, saved and shown in the search menu; stack views in rows and columns (gravity areas, every distribution and alignment, insets, custom spacing, hidden and detached views, views dropped for want of room by visibility priority, nested stacks); toolbars from a delegate (the window's frame growing by the strip in each display and size mode, items placed with a flexible space, validation, clicks, a selectable item, items added and removed, the overflow menu, the saved configuration); and all of them loaded from a nib |
| `appkit_documents` | (freemac 1.167) the document classes, alerts and the workspace, in `DocApp.app` from `make_nibs.py` (four document types in its Info.plist, the File and Edit menus and the app's own `NSDocumentController` subclass in its main nib, a document window nib): a note named on the command line opened at launch; the types, classes and extensions; New ("Untitled", "Untitled 2"); edits through the undo manager moving the change count and the window's edited dot, Undo and Redo from the Edit menu; the File menu's validation; Save and Save As through the Save panel shown as a sheet, saved safely beside the file; Revert in a sheet; closing with unsaved changes (Cancel, Don't Save and Save, by Escape, Command-D and Return); Open through the Open panel, a file already open, a type the app can't open and a file it can't read; a package read and written as a file wrapper; a class with only the Mac OS X 10.3 calls; the Recent Documents list in the defaults and the Open Recent menu, opened from and cleared; alerts run modally in a nested loop (Return, Escape, Command-D, a click), their layouts with an accessory view and the suppression check box, the old return codes, `FERRY_ALERT_ANSWER`, `presentError:`; sheets (queued, the window's close refused while one is up, the old `beginSheet:modalForWindow:...` call); the workspace opening addresses, files and folders through a stand-in `gio`, icons, apps by identifier and name, types; and quitting with two unsaved documents (the review alert, each document's sheet, `NSTerminateLater`). Pictures of an alert, a sheet and an edited window go to `FERRY_DOCUMENTS_PNG` |
| `foundation_invocation` | (freemac 1.170, Ferry 0.14.0) `NSMethodSignature` from type encodings (sizes, alignments, frame length, `NSGetSizeAndAlignment`, bad encodings raising); `NSInvocation` calling methods that take and return integers of every width, pointers, objects, `float`, `double`, `long double`, C strings, small and large structs (`NSRect`, `NSRange`, structs mixing integers and floats, one in two vector registers, a struct passed on the stack), `SEL` and blocks, with more arguments than registers; `getReturnValue:`, `setReturnValue:`, `retainArguments` (objects, blocks and C strings kept), `invoke` and `invokeWithTarget:`, a nil target; exceptions thrown through `invoke` and through forwarding; an `NSProxy` that logs and re-sends every kind of call to its target; an `NSObject` subclass catching messages with `methodSignatureForSelector:` and `forwardInvocation:` (instance and class methods, `forwardingTargetForSelector:` going first); `NSUndoManager`'s `prepareWithInvocationTarget:` with groups, nested groups, redo, registration turned off and `removeAllActionsWithTarget:`; and a message nobody implements still stopping the program with the Mac's message (`foundation_invocation message`) |
| `foundation_invocation_O0` | (freemac 1.170) the same program unoptimized and linked with chained fixups |
| `foundation_json` | (freemac 1.170) `NSJSONSerialization` reading objects, arrays, every escape, surrogate pairs, integers, large integers and doubles, `true`, `false` and `null`; the mutability options and fragments; UTF-16 and UTF-32 input; mistakes as errors in the Cocoa domain (3840) with their line, column and index; nesting too deep; writing compactly, pretty-printed and with sorted keys, slashes escaped or not, fragments; `isValidJSONObject:`; what raises (other classes, infinite numbers, non-string keys, a bad top level) |
| `foundation_dates` | (freemac 1.170) `NSTimeZone` from the system's time zone database (offsets, abbreviations, daylight saving time, the next change, a year past the database's list, local mean time), from offsets and abbreviations, `$TZ` as the system zone; `NSLocale` identifiers and their parts; `NSDateFormatter` writing every pattern letter of Unicode date patterns, in four zones, and the standard styles; reading ISO 8601, RFC 2822 and other strings with offsets, zone names and abbreviations, abutting fields, two-digit years, missing fields, day of year, eras, strict and lenient; part of a string, errors; templates; changed symbols and copies |
| `foundation_calendar` | (freemac 1.173, Ferry 0.15.0) `NSCalendar` (Gregorian and ISO 8601) and `NSDateComponents`: every component of dates in New York, Paris and Tokyo, before 1970 and before the common era; week numbers and week-based years (en_US, en_GB and ISO 8601 weeks, week 53); dates from components, with a skipped and a repeated local time, values that carry, the components' own zone, week dates, the fourth Thursday and the last Monday of a month, a day of the year; copies, equality and `isValidDateInCalendar:`; adding months and years at month ends and leap days, days across a daylight saving change against 24 hours, mixed signs, wrapping; differences in years to seconds, weeks, backwards and between components; starts of days (New York, and Havana where midnight is skipped), the span of a day, week, month, year and hour; ranges and ordinals of units; today, yesterday and tomorrow, the weekend, comparing to a unit; the next date matching components (a time, a 31st, 29 February, Friday the 13th, a skipped time with each option, backwards), enumerating dates and setting a unit |
| `foundation_numbers` | (freemac 1.173, Ferry 0.15.0) `NSNumberFormatter` in every style (no style, decimal, percent, currency, accounting, ISO code, plural, scientific, spell-out, ordinal) with their patterns and digits; fraction, integer and significant digits; all seven rounding modes on halves and negatives, 2.675 and 1.005 rounded as decimals, a rounding increment; grouping sizes, separators, multipliers, padding in each position, prefixes and suffixes; patterns with exponents, quotes, negative parts and a zero part; NaN, infinities, negative zero, the zero and nil symbols; euros, pounds, yen, rupees, francs and an unknown code; locales' currencies and the currency keyword; reading strictly and leniently (grouping, exponents, affixes, percent, accounting, limits, integers only, symbols), errors and part of a string; copies; `NSByteCountFormatter` in its four count styles and with its options |
| `foundation_iso8601` | (freemac 1.173, Ferry 0.15.0) `NSISO8601DateFormatter` writing with each option in four zones (fractional seconds, the basic format, week and ordinal dates, a time alone, before 1970) and reading strings of the same shape only (offsets in each form, fractional seconds only with that option, no zone read in the formatter's, week and ordinal dates, a time alone); `NSDateFormatter`'s relative formatting ("Yesterday", "Today", "Tomorrow", with a time, read back) and its calendar; `NSDateComponentsFormatter` in its six styles, padded, without dropping zeros, with days, a limit of units, fractional hours, years and months on the calendar, the approximation and time remaining phrases |
| `appkit_editing` | (freemac 1.178, Ferry 0.16.0) editing cells in place: in a cell-based table, a double click on an editable cell of a selected row, Return on the row and `editColumn:row:withEvent:select:` (with and without selecting the text) start it, `editedRow` and `editedColumn` follow it; the data source gets the typed string, the delegate is asked `tableView:shouldEditTableColumn:row:` and `control:textShouldEndEditing:` (keeping the editing going once) and hears `controlTextDidBeginEditing:` and `controlTextDidEndEditing:` from the table with the `NSTextMovement` (Return, Tab, Shift-Tab, Escape, a click elsewhere); Tab and Shift-Tab across columns and rows, past a column that isn't editable, selecting the new row, and stopping after the last cell; Escape keeping the old value; a refused cell and a column that isn't editable sending the double action instead; the exception for a row that isn't selected; `reloadData` giving the editing up, a data source that reloads as it takes the value, `abortEditing`; in a view-based table, clicks on an editable field going to the table until it's edited, the cell's own text field edited and its action sent (found with `rowForView:`), Escape, Tab to the next row's field; in an outline view, an item the delegate keeps and one edited, the value going back by item |
| `appkit_autosave` | (freemac 1.178, Ferry 0.16.0) `NSDocument` autosaving, in a home of its own: a class that autosaves in place autosaved by the timer `autosavingDelay` after a change (nothing before it, nothing without a change) and by `autosaveWithImplicitCancellability:completionHandler:` and `autosaveDocumentWithDelegate:...`, over its own file with `NSAutosaveInPlaceOperation`, staying edited (and its window too) with no unautosaved changes, `autosavingIsImplicitlyCancellable` during the write; the file as last saved kept aside in Autosave Information and put back by Revert To > Last Saved Version (the File menu's Revert to Saved item becoming Revert To, with Last Saved Version and a dimmed Browse All Versions); Save making it clean and dropping the copy; closing without asking, after an autosave; an untitled document autosaved into Autosave Information (`autosavedContentsFileURL`, the same file each time), still asking, its file removed on closing; a class that doesn't autosave in place not autosaved, its Revert item unchanged, `NSChangeAutosaved` and `NSChangeCleared`; a delay of 0; quitting with two such documents (no review alert, each autosaved and closed) |

**What isn't done yet (and why).**

- **No real app is usable yet.** Tab, split, table and outline views, menu
  bar items, pop-up buttons, segmented controls, search fields, stack views
  and toolbars have come in since these apps were tried (1.155 to 1.164),
  and the document classes, `NSAlert` and `NSWorkspace` in 1.167; what they
  stop at now is still to be checked. The Sparkle updaters' checks of the
  Mac's version file and code signatures are still missing.
  `docs/ferry-compat.md` has the list.
- **Documents: autosaving without versions** (1.167, autosaving from
  freemac 1.178). Only a class whose `autosavesInPlace` answers YES is
  autosaved; others are saved only when the user saves them, as on Mac OS
  X 10.6 (a Mac autosaves those elsewhere for crash recovery). There is one
  version kept aside, the file as last saved, for Revert To > Last Saved
  Version; it lives in `~/.local/share/Autosave Information` (freemac's
  place for the Mac's Library) only while the document is open, and is
  gone after a save or a close. `preservesVersions` is ignored and Browse
  All Versions is disabled. `autosavesDrafts` is honoured only in that an
  untitled document still asks on closing; an autosave is done on the main
  thread and never cancelled, whatever `autosavingIsImplicitlyCancellable`
  says. Untitled documents' autosaved files aren't offered again after a
  crash. The File menu's Revert to Saved item turns into Revert To with
  its menu the first time it is validated for such a document, and stays
  so. Whether an autosave keeps the "Edited" title exactly as a Mac does,
  and the names of the files in Autosave Information, weren't compared
  with a real Mac. Renaming, moving and locking from the title bar are
  disabled. Print… and Page Setup… work from freemac 1.206. (`NSUndoManager`'s
  `prepareWithInvocationTarget:` works from freemac 1.170, so undo
  registered that way is kept, as the selector and block forms were.)
- **`NSInvocation` and forwarding: x86-64 only, and a few edge cases**
  (freemac 1.170). Arguments and results are laid out by Ferry's own
  reading of the x86-64 System V calling convention. A `long double`
  inside a struct that is returned in memory, `_Complex` types other than
  `long double`, and vector types (`__m128` and the like, which type
  encodings can't describe) aren't covered by the tests. When a forwarded
  message's caller and `methodSignatureForSelector:` disagree on whether
  the result comes back in memory, Ferry prints a warning and carries on
  as the signature says (or stops, if no memory was given).
- **JSON: no JSON5** (freemac 1.170). `NSJSONReadingJSON5Allowed` is
  accepted and plain JSON is still read; JSON5's comments, single quotes
  and unquoted keys are mistakes. `TopLevelDictionaryAssumed` has no
  effect. Error messages are Ferry's own words in Apple's style.
- **Dates: English and Gregorian only** (freemac 1.170). `NSLocale`
  knows identifiers and their parts, but every locale writes and reads
  dates in English (United States): its month and day names and its
  standard styles (with a plain space before AM and PM, where newer Macs
  put a narrow one). Since (1.173) there are `NSCalendar`,
  `NSDateComponents`, `NSISO8601DateFormatter` and relative formatting
  (see the next items). Time zone
  names (`zzzz`, `vvvv`) come from a table of the common zones, and others
  are written as GMT offsets. Fields a string leaves out come from
  `defaultDate`, or else from 1 January 2000 at midnight. `dateFormatFromTemplate:` handles
  the usual templates by rule, not from the Unicode locale data.
- **Calendars: Gregorian and ISO 8601 only** (freemac 1.173). Other
  identifiers (Buddhist, Hebrew, Japanese and the rest) give nil. The
  Gregorian calendar is proleptic: dates before 15 October 1582 are
  Gregorian too, where a Mac switches to the Julian calendar. A local time
  the clocks pass twice is the first of the two, and one they skip is moved
  forward by the jump; ICU's documented default for a repeated time is the
  later one, so this may differ on a Mac (not checked on one). The first
  weekday and minimum days of the first week come from a subset of CLDR's
  week data (Sunday first in the United States and the other countries CLDR
  lists so, Saturday or Friday in a few, Monday elsewhere; four days in the
  first week for most of Europe, one elsewhere); the weekend is always
  Saturday and Sunday. The quarter is worked out, where older Macs returned
  0. `dateBySettingUnit:` looks forward, as Apple documents, keeping the
  smaller units; the range of weeks in a year counts the weeks of the
  calendar year's own week-based year. Leap months (`isLeapMonth`) never
  happen. None of these was compared with a real Mac.
- **Numbers: English (United States) only** (freemac 1.173). Every
  locale writes and reads numbers with a point and commas; a locale's
  country only picks the default currency, from a table of about 60
  countries (a language alone, "en", has none). Currency symbols, digits
  and plural names come from a table of 31 currencies; an unknown code is
  written as itself. Doubles are rounded as the shortest decimal that
  reads back as the same double (2.675 to two places is 2.68). Scientific
  style shows every significant digit until fraction digits are set;
  negative numbers that round to zero show "-0", and the infinities are
  "+∞" and "-∞", as ICU writes them. Reading is strict unless lenient:
  the affixes must be there and the whole string must be a number, though
  grouping may be anywhere (ICU's default). Spelling out covers whole
  numbers up to the quintillions and digits after "point"; spell-out
  strings aren't read back. Partial string validation only checks the
  characters. These choices weren't compared with a real Mac.
- **ISO 8601 and relative dates** (freemac 1.173). Week dates are
  written as the standard writes them ("2024-W27-4"); with the week option
  the month option is ignored. Fractional seconds are milliseconds, cut,
  not rounded. Relative formatting joins the day to the time with " at "
  ("Today at 3:05 PM") for every date style, as newer CLDR data does; older
  Macs used ", " for the short and medium styles. A calendar set on a date
  formatter is kept but its fields are still Gregorian.
- **Durations and sizes** (freemac 1.173). `NSDateComponentsFormatter`
  writes English units in the six styles; positional days are written
  "1d" before the clock, `maximumUnitCount` cuts rather than rounds, and
  `collapsesLargestUnit` and reading strings aren't done.
  `NSByteCountFormatter` counts files in thousands and memory in 1,024s
  (still written KB), with Apple's adaptive digits (none for KB, one for
  MB, two above). Neither was compared with a real Mac.
- **Editing in tables: text cells only** (freemac 1.178). Only text
  cells (an `NSTextFieldCell`, or an editable `NSTextField` in a cell view)
  are edited in place, by Ferry's own text field rather than a shared field
  editor (`currentEditor` and `fieldEditor:forObject:` aren't involved, so
  the delegate's `fieldEditor` argument is nil). A click on a selected
  row's cell doesn't start editing after a pause, as a Mac's does; a
  double click or Return does. From freemac 1.184 a column cell's
  formatter is applied, so a cell-based data source gets the value the
  formatter reads; without one it gets the string as typed. Return on a table edits the
  selected row's first editable cell and only falls back to the double
  action when there is none. Tab stops after the last editable cell and
  Shift-Tab before the first, leaving the table first responder, and
  cell-based editing posts `controlTextDidEndEditing:` only when the text
  was changed. These choices weren't compared with a real Mac.
- **Alerts and sheets are drawn inside Ferry** (1.167): a sheet hangs
  inside its window; one taller or wider than the window gets a window of
  its own, set modal for its parent. The alert's help button asks the
  delegate and otherwise does nothing (no Help Books).
- **The workspace opens things only through the desktop's launcher**
  (1.167): `gio open`, else `xdg-open`, with the address as its one
  argument and no shell; another Mac app is never launched, and an app
  named for `openFile:withApplication:` is not used. The sleep, wake,
  launch and mount notifications exist but nothing posts them.
- **Install scripts run as the person, not root**, inside their home
  folder: a script that writes to `/Library` or the Mac's system folders
  fails, and so does the install. Absolute links in a payload
  point at the Mac's paths, outside Ferry's folder.
- **Disk images need 7-Zip** (`7zip` or `p7zip-full`, now a recommended
  package); without it the Installer says so. Encrypted images aren't
  handled.
- **Key-value observing: arrays and sets, not ordered sets** (freemac
  (1.184), sets from freemac 1.188). The hidden subclass wraps setters
  taking objects, integers, `BOOL`, `float`, `double`, points, sizes,
  rects and ranges, the indexed array accessors and the set accessors
  (`add<Key>Object:`, `remove<Key>Object:`, `add<Key>:`, `remove<Key>:`,
  `intersect<Key>:`); a setter taking another struct or a `long double`
  isn't wrapped (its class has to announce the change).
  `mutableOrderedSetValueForKey:` and ordered sets aren't done. The
  collection operators are read in key paths, but a key path isn't
  observed past a plain array or set (an array controller's
  `arrangedObjects` is followed). `@sum` and `@avg` give an `NSNumber` (an integer when every value is one), and an `NSDecimalNumber` worked out in base 10 when one of the values is a decimal number (from freemac 1.211, Ferry 0.37.0); whether a Mac gives an `NSDecimalNumber` for plain numbers too, and how it prints, wasn't checked, and the
  custom operators some code defines (`_<key>ForKeyPath:`) aren't asked.
  The subclass's name, `NSKVONotifying_` and the class's, follows what is
  described publicly; `observationInfo` returns Ferry's own record, and
  setting it does nothing. Observers aren't retained, as on a Mac, and
  removing one that isn't registered raises `NSRangeException`, as on a
  Mac (from freemac 1.188; before, it was ignored); its reason follows
  the wording Apple's documentation quotes, not compared with a Mac's.
  Not compared with a real Mac: the order of nested notifications and of
  several dependent keys.
- **Predicates and expressions** (freemac 1.188). `NSPredicate` reads
  comparisons (`==`, `!=`, `<`, `<=`, `>`, `>=`, `BETWEEN`, `IN`,
  `CONTAINS`, `BEGINSWITH`, `ENDSWITH`, `LIKE`, with `[c]`, `[d]` and
  `[cd]`), `ANY`, `SOME`, `ALL` and `NONE`, `AND`, `OR` and `NOT`,
  `TRUEPREDICATE` and `FALSEPREDICATE`, the format arguments `%@`, `%K`,
  `%d`, `%i`, `%u`, `%f` and `%s` (with `l`, `ll` and `q`), argument
  arrays, `$variables` and blocks, and `NSCompoundPredicate`. `[d]` folds
  the accents of Latin letters only. From freemac 1.211 (Ferry 0.37.0), `MATCHES` (regular expressions through `NSRegularExpression`), function expressions, `SUBQUERY`, `TERNARY`, `CAST`, arithmetic, and `NSExpression` and `NSComparisonPredicate` as public classes are there. Predicates are archived as their format strings, under Ferry's own keys, so an archive a Mac made isn't read. `predicateFormat` writes Apple's documented forms
  (strings in double quotes, `NOT` before a comparison without
  parentheses); not compared character for character with a Mac.
- **Bindings: controllers, tables and outlines** (freemac 1.184,
  `NSArrayController` and table bindings from freemac 1.188,
  `NSTreeController`, `NSDictionaryController`, outline views and per-row
  column bindings from freemac 1.190, controllers from nibs, cell views'
  bindings and validation from freemac 1.191). Text views, images, date
  pickers and segmented controls have no bindings of their own (a binding
  to a property of the same name is set by key-value coding, one way). A
  view-based table or outline from a nib whose content is bound and whose
  delegate makes no views makes each cell view from the prototype nib
  named by its column's identifier; a table with neither prototypes nor a
  delegate that makes views still draws cells. `contentArrayForMultipleSelection`,
  `NSInsertsNullPlaceholder` and editors registered with a controller
  (`commitEditing` always says YES) aren't done. Validation happens only
  with `NSValidatesImmediately`: without it a value is written as typed,
  and nothing validates it later (a Mac validates pending edits when they
  are committed). A refused value is presented as an alert through
  `presentError:` on the view's responder chain, not as a sheet on its
  window, and there is no "Discard Change" button to recover with; a
  value refused while typing continuously is skipped quietly.
  `NSHandlesContentAsCompoundValue` covers adding and removing objects
  (a new array is set whole); a change to one element's own keys isn't
  written back as a new array. `NSDeletesObjectsOnRemove` asks each
  removed object's `managedObjectContext` to `deleteObject:` it, on the
  array controller only, not the tree controller. In Core Data's entity
  mode (freemac 1.209, Ferry 0.35.0), `remove:` deletes the removed
  objects from the controller's context whether or not that option is
  given.
  `infoForBinding:`'s options are only those given, not every option with
  its default, and `optionDescriptionsForBinding:` is empty. A key the
  observed object lacks leaves the view as it is unless
  `NSRaisesForNotApplicableKeysBindingOption` is given (YES raises, NO
  shows "Not Applicable"); a Mac raises by default. A text field shows
  the no-selection, multiple-values, not-applicable and null placeholders
  greyed, as its placeholder. The bindings a class exposes follow Apple's
  Cocoa Bindings Reference, not a list read from a Mac.
- **NSArrayController: written from the documentation, not compared
  with a Mac** (freemac 1.188). What a Mac would settle: the order in
  which observers of the selection and of `arrangedObjects` hear of a
  change (Ferry: the selection's around the arranged objects'); where
  `insert:` puts the new object with nothing selected (Ferry: the top);
  where an object inserted at an arranged index goes in a sorted
  controller's content array (Ferry: before the arranged object it is put
  before); which object is selected when the selected ones are removed
  (Ferry: the one now where the first removed one was); and that an empty
  selection set by hand stays empty even with `avoidsEmptySelection`
  (Ferry selects something only when content arrives or the selected
  objects go). Automatic rearranging happens at once, not at the end of
  the event loop's turn. An unbound content that isn't mutable is
  replaced by a mutable copy when objects are added or removed. The nib
  keys of its checkboxes (`NSAvoidsEmptySelection`,
  `NSPreservesSelection`, `NSSelectsInsertedObjects`,
  `NSClearsFilterPredicateOnInsertion`,
  `NSAutomaticallyRearrangesObjects`) are a guess, untested against
  Interface Builder's output; the nibs tried were written by Ferry's own
  archiver with those keys (see `appkit_nib_controllers`). `NSObjectController`'s `add:` and `remove:` now also wait for the
  run loop's next turn, as Apple documents.
- **NSTreeController and NSDictionaryController: written from the
  documentation, not compared with a Mac** (freemac 1.190). What a Mac
  would settle: a node with no `leafKeyPath` and no `countKeyPath` is a
  leaf when it has no children (Ferry), and with `countKeyPath` set no
  children can be added (Ferry: `canAddChild` is NO); where `add:` and
  `insert:` put the new object (Ferry: after the selected node's last
  sibling, and where the selected node is; at the top level with nothing
  selected) and that `addChild:` and `insertChild:` do nothing unless
  exactly one node that isn't a leaf is selected; that inserted objects
  are sorted into place at once; which node is selected after a removal
  (Ferry: the one now where the first removed one was, else its parent);
  which is selected when every selected node goes and
  `preservesSelection` is on (Ferry: the old index paths if they still
  lead somewhere, else the first node with `avoidsEmptySelection`); that
  a node the controller selects is shown in a bound outline with its
  parents opened, and that closing a row deselects its hidden children in
  the controller too; the order in which observers hear of a change; and
  `NSIndexPath`'s description (Ferry: `{length = 2, path = 1 - 4}`). An
  object with no children key (a dictionary without one) counts as having
  none, and a child added to it is set as a new array under the key. The
  dictionary controller sorts its pairs by key with `compare:`, names new
  keys `key`, `key1`, ... after `initialKey`, and writes a bound dictionary
  back as a new copy. The nib keys of the tree controller's key paths
  (`NSTreeContentChildrenKey`, `NSTreeContentCountKey`,
  `NSTreeContentLeafKey`) are a guess, and the dictionary controller's
  have no documented name at all; the nibs tried were Ferry's own. `NSIndexPath` isn't archived, and `NSTreeNode`'s
  `representedObject` can't be changed after it is made.
- **Controllers from nibs, cell views' bindings and validation: written
  from the documentation, not compared with a Mac** (freemac 1.191).
  Apple doesn't document the keys of a compiled nib, so every controller
  key Ferry reads is a guess after Interface Builder's attribute names:
  `NSObjectClassName`, `NSEditable`, `NSAutomaticallyPreparesContent`,
  `NSDeclaredKeys`, `NSEntityName`, `NSAlwaysUsesMultipleValuesMarker`, the
  array controller's selection keys above, the tree controller's
  `NSTreeContent...Key`s, and the dictionary controller's `NSInitialKey`,
  `NSInitialValue`, `NSIncludedKeys`, `NSExcludedKeys`,
  `NSLocalizedKeyDictionary` and `NSLocalizedKeyTable`. The binding
  connector's keys (`NSBinding`, `NSKeyPath`, `NSOptions`, and `NSLabel`
  as "binding: key path") and the table's prototype nibs under
  `NSTableViewArchivedReusableViewsKey` follow public descriptions of the
  format. No nib saved by Interface Builder was loaded: the tests' nibs
  were written by Ferry's own keyed archiver. What a Mac would settle:
  that a view-based outline bound to a tree controller gives its cell
  views the node's represented object, not the `NSTreeNode` (Ferry: the
  represented object); that a table with prototypes and bound content but
  a delegate that doesn't make views makes them from the prototypes by
  the column's identifier, with the delegate as owner; the defaults of
  `NSConditionallySetsEnabled` (Ferry: YES, but NO for a text field,
  which is made uneditable instead through `NSConditionallySetsEditable`,
  YES) and which conditions count (Ferry: no selection, multiple values
  when they can't be edited, not applicable when the raise option is
  given, and an observed controller that isn't editable); that the
  option NO for `NSRaisesForNotApplicableKeys` shows "Not Applicable";
  that a value a validation method changes is shown at once, even while
  editing goes on; and whether a controller's selection validates against
  each selected object, stopping at the first that refuses (Ferry).
- **Formatters: text fields, cells and table cells** (freemac 1.184).
  A text field edits its own text (there is no field editor), so
  `isPartialStringValid:proposedSelectedRange:...` (the newer form) isn't
  asked, only the older one; a refused partial string with a replacement
  puts the caret at its end. Attributed strings from a formatter
  (`attributedStringForObjectValue:withDefaultAttributes:`) aren't used.
  A Ferry control made in code has no cell (nib controls do), so its
  formatter is the control's alone. When a formatter refuses the text, a
  Ferry window's `makeFirstResponder:` returns NO and keeps the field
  first responder, as on a Mac; whether a Mac beeps exactly once there
  wasn't checked.
- **Sliders: linear and drawn Ferry's way** (freemac 1.184). A
  circular slider is drawn and tracked as a linear one, and the knob is
  always round. The nib keys of `NSSliderCell` are those described
  publicly, not checked against Interface Builder's output.
- **Foundation for tools, regular expressions, XML and operations** (freemac 1.194, Ferry 0.21.0).
  - **NSTask**: `standardInput`, `standardOutput` and `standardError` take
    an `NSPipe`, an `NSFileHandle` or nil (inherit). A child gets its own
    process group only as the shell gives it, and there is no
    `startsNewProcessGroup`. `qualityOfService` is kept and not used.
    Programs are found as given: a launch path is not searched for in
    `PATH`, as on a Mac. A Mac program inside an app bundle is run through
    Ferry; any other file is run by this system as it is, so a script's `#!`
    line names this system's interpreter.
  - **NSFileHandle**: `acceptConnectionInBackgroundAndNotify` (sockets) is
    missing. `writeabilityHandler` is called once, soon after it is set,
    and not again each time the descriptor can take more. The
    `...ForModes:` forms accept the modes but are served in every mode.
    `fileHandleWithStandardInput` and the others are single objects that
    never close their descriptors.
  - **NSRegularExpression**: `NSDataDetector` and the other
    `NSTextCheckingResult` kinds (dates, links, addresses, spelling) are
    missing; only regular-expression results are made.
    `NSMatchingReportProgress` doesn't call the block during long searches.
    `NSMatchingWithoutAnchoringBounds` and `NSMatchingWithTransparentBounds`
    are passed to ICU and not tested.
  - **NSScanner**: `scanDecimal:` reads an `NSDecimal` (from freemac 1.211, Ferry 0.37.0). A localized
    scanner uses its locale's decimal separator and nothing else, so
    grouping separators such as `1,000` stop a number.
  - **NSXMLParser**: `parser:foundElementDeclarationWithName:model:`,
    `parser:foundAttributeDeclarationWithAttributeName:...` and
    `parser:resolveExternalEntityName:systemID:` are never called, and
    `foundIgnorableWhitespace:` only comes when libxml2 reports it (with no
    DTD it doesn't). `initWithStream:` is missing (there is no
    `NSInputStream`), and `initWithContentsOfURL:` reads files, not the
    network. With `shouldResolveExternalEntities` set, external entities
    and DTDs are loaded from files only, never over the network, and
    `allowedExternalEntityURLs` and `externalEntityResolvingPolicy` are
    kept but not enforced. Parsing stops at the first error, so
    `parser:validationErrorOccurred:` never comes. `NSXMLDocument` (the
    tree, with XPath) is still missing; several apps want it.
  - **NSOperationQueue**: every queue's operations run on the one thread,
    so `maxConcurrentOperationCount` only limits operations that finish
    later (that override `-start`), and a block operation's blocks run one
    after another in the order they were added. `underlyingQueue`,
    `qualityOfService` and `threadPriority` are kept but not used.
    `progress` counts finished operations once its `totalUnitCount` is
    set. A completion block runs on the main queue soon after its
    operation finishes, not on another thread.
    `NSInvocationOperation`'s `result` for a structure return is an
    `NSData` of its bytes, as Ferry has no `+[NSValue
    valueWithBytes:objCType:]` yet.
  - **Locks**: with one thread, `NSRecursiveLock` always succeeds, and an
    `NSLock` taken twice without anything left to unlock it prints the
    deadlock note and carries on. There is no `NSThread`, and
    `NSDistributedLock` is missing.
  - **NSCache**: nothing evicts but the limits; there is no memory
    pressure signal. `discardContentIfPossible` isn't called on eviction.
  - **NSProgress**: there's no publishing (`publish`, `addSubscriberForFileURL:`),
    no `NSProgressReporting` adoption by Ferry's own classes, and no
    `estimatedTimeRemaining` or `throughput` worked out by itself. A file
    progress's descriptions are the plain ones ("50% completed", "1 of 2"),
    not sizes in bytes.
- **Foundation pieces written from the documentation, not compared with a Mac** (freemac 1.194, Ferry 0.21.0). What a Mac would settle:

  - **NSTask**: the error codes and messages for a launch that fails
    (Ferry: `NSCocoaErrorDomain` 4 for a missing file, 257 otherwise, with
    `NSFilePathErrorKey`; `launch` raises `NSInvalidArgumentException`
    "launch path not accessible"); whether `terminationHandler` runs before
    or after `NSTaskDidTerminateNotification` is posted (Ferry: before);
    the `terminationStatus` of a child killed by a signal (Ferry: the
    signal number, with `NSTaskTerminationReasonUncaughtSignal`); and the
    exception text of `NSFileHandle` errors (Ferry: `*** -[NSConcreteFileHandle
    readDataOfLength:]: <strerror>`).
  - **NSRegularExpression**: the characters `escapedPatternForString:`
    escapes (Ferry: `\ * ? + [ ] ( ) { } ^ $ | . /`); that `rangeWithName:`
    raises `NSInvalidArgumentException` for a name the pattern lacks; which
    flags the last `NSMatchingReportCompletion` call carries; that a
    `$` followed by more digits than there are groups takes the longest
    number that names a group; the error for a bad pattern
    (`NSCocoaErrorDomain` 2048 with the pattern under `NSInvalidValue`).
  - **NSScanner**: that a failed scan leaves the location where it was even
    after skipping white space; that `scanString:intoString:` gives the
    scanned text (in the scanned string's case) rather than the argument;
    that `scanUnsignedLongLong:` refuses a minus sign; what the integer
    scans give on overflow (Ferry: the largest or smallest value, the
    location past all the digits); hexadecimal scans with a `0x` and no
    digit after it (Ferry: the `0` is scanned).
  - **NSXMLParser**: that with namespaces off `namespaceURI` and
    `qualifiedName` are nil (not empty strings); the attribute keys with
    namespaces on (Ferry: the qualified name, `x:id`, and the `xmlns`
    attributes left out); the order of `didEndMappingPrefix:` calls; that
    CDATA goes to `foundCharacters:` when the delegate lacks `foundCDATA:`
    (Ferry: it goes nowhere); the `userInfo` keys of a parse error (Ferry:
    `NSXMLParserErrorLineNumber`, `NSXMLParserErrorColumn`,
    `NSXMLParserErrorMessage`); that empty data gives error 4 and the
    delegate hears of it; that `abortParsing` calls
    `parser:parseErrorOccurred:` with code 512; that
    `parserDidEndDocument:` doesn't come after an error.
  - **NSOperation**: the exceptions for starting an operation twice, one
    that isn't ready, or adding one that is finished or already queued
    (Ferry: `NSInvalidArgumentException`, with Ferry's own wording); that
    a cancelled operation is ready even with unfinished dependencies; that
    `completionBlock` is set to nil once it has run; that
    `+currentQueue` outside any operation is the main queue; the order in
    which equal-priority operations of a suspended queue start once it is
    resumed (Ferry: the order they were added); that a barrier also
    holds back operations of higher priority added after it.
  - **NSCache**: that the delegate hears of an object that is removed or
    replaced, not only evicted; that `setObject:forKey:` with nil removes
    the key (a Mac may raise); which object goes first when the cost limit
    is passed (Ferry: the least recently used, which can be the one just
    added if it alone is over the limit); that `name` starts as "".
  - **NSProgress**: what `isFinished`, `isIndeterminate` and
    `fractionCompleted` say for a total of 0 (Ferry: not finished, not
    indeterminate, 0; 1 once something is completed); that only the first
    progress made while another is current becomes its child; the exact
    `localizedDescription` (Ferry: "N% completed", rounded to the nearest
    percent, and "" when indeterminate) and `localizedAdditionalDescription`
    (Ferry: "2 of 10"); which key-value notifications a change sends and in
    what order (Ferry: `fractionCompleted` for the progress and every
    ancestor, inner first, around the change of the unit count; and once
    more when a child is attached).
- **Steppers, date pickers, combo boxes, colour wells, popovers, path
  controls, sounds and token fields: what is left** (freemac 1.195, Ferry
  0.22.0).
  - `NSPopover`: detaching into a window (`detachableWindowForPopover:`),
    animation (`animates` is kept and ignored), and the appearance options;
    the bubble has a soft edge in place of a shadow, as it had before Ferry drew shadows.
  - `NSPathControl`: dragging files on and off, the "Choose…" item and its
    open panel (`NSPathControlDelegate`'s open-panel methods are never
    called), and editing the path.
  - `NSTokenField`: the completion list (`completionsForSubstring:` is never
    asked), tokens wrapping onto more lines, editing a token again, copying
    and pasting tokens as tokens, and tokens' menus.
  - `NSDatePicker`: the clock face is drawn but can't be set by dragging its
    hands; time zones read from nibs (Ferry can't decode `NSTimeZone` yet,
    so a nib's time zone is left out and the picker uses the default one).
  - `NSComboBox`: the list is drawn inside the window, so a long list can't
    reach past it (the same limit as pop-up buttons' menus).
  - `NSColorPanel`: a basic panel. On a display it opens GTK's colour
    chooser; it has no modes, swatches, opacity slider or eyedropper, and
    `setColor:` on the panel answers no well.
  - `NSSound`: seeking (`currentTime` is read only), changing the volume of
    a sound already playing, `playbackDeviceIdentifier`, and formats other
    than what the player takes (the duration is read only from WAV files).
  - `NSProgressIndicator` wasn't changed here; `NSProgress` isn't there.
- **Those controls: written from the documentation, not compared with a
  Mac** (freemac 1.195, Ferry 0.22.0). They were written from Apple's
  published documentation and general knowledge of how the controls behave:
  - `NSStepper`: the defaults (0 to 59 by 1, autorepeat and wrapping on),
    and that wrapping goes from the maximum to the minimum, not past it.
  - `NSLevelIndicator`: the default maximum of 2, the colours at the warning
    and critical values, and how a click between two stars rounds.
  - `NSColorWell` and `NSColorPanel`: that a second click on an active well
    lets go of the panel, that closing the panel lets go of every well, and
    that the panel's `setColor:` reaches no well.
  - `NSDatePicker`: that stepping a part wraps without carrying into the
    next (the 31st up goes to the 1st of the same month), that typing moves
    on to the next part once a part is full, that a two-digit year is taken
    as 20xx, and that setting a limit brings the date within it at once.
  - `NSComboBox`: that the arrow keys step through the items while the list
    is closed, that choosing sends the action, that completion keeps the
    case of what was typed, and the order of the notifications.
  - `NSPopover`: that a click outside a transient popover goes on to what
    was clicked as well as closing it, and where the bubble goes when there
    is no room on either side.
  - `NSPathControl`: "Computer" as the root's name, the pop-up menu's order
    (the last component first), and which components are cut first when the
    path is long.
  - `NSSound`: that `stop` tells the delegate the sound didn't finish, and
    that a named sound is kept and handed out again by `soundNamed:`.
  - `NSTokenField`: that `stringValue` joins the tokens with ", ".
  - The nib keys these classes read (`NSIncrement`, `NSAutorepeat`,
    `NSValueWraps`, `NSIndicatorStyle`, `NSDatePickerElements`,
    `NSPopUpListData`, `NSUsesDataSource`, `NSPathStyle`, `NSTokenStyle`,
    `NSBehavior`, `NSContentViewController` and the rest) are the names
    published descriptions of the format give; a nib that names something
    differently loads with the default.
  - How each control looks next to the real one: they are drawn by Ferry's
    own code in freemac's look, not compared side by side.
- **Loading URLs: what is left** (freemac 1.196, Ferry 0.23.0).
  - **Delegate queues.** With no delegate queue given, a session makes a
    serial `NSOperationQueue` of its own, as on a Mac.
    `sendAsynchronousRequest:queue:` with a nil queue uses the main dispatch
    queue.
  - **Redirects are followed silently.** `URLSession:task:willPerformHTTPRed
    irection:newRequest:completionHandler:` and
    `connection:willSendRequest:redirectResponse:` aren't asked.
    `currentRequest` stays the original request, though the response's URL
    is the final one.
  - **Authentication challenges aren't sent to the delegate.** This covers
    both server trust and HTTP auth. TLS is checked against this system's CA
    certificates by libcurl, and a failure gives -1200 or -1202.
  - No cookies (`NSHTTPCookieStorage`, `HTTPShouldHandleCookies` is stored
    but not used).
  - No URL cache (`NSURLCache`, cache policies are stored but not used).
  - No `connectionProxyDictionary`, since only the environment's proxies are
    used.
  - No background sessions.
  - No resume data (`cancelByProducingResumeData:` gives nil).
  - No stream tasks, `HTTPBodyStream`, upload from a stream,
    `NSURLSessionTaskMetrics`, `NSURLSessionWebSocketTask`, `NSURLProtocol`,
    data URLs or ftp. The schemes are http and https only. File URLs go
    through Foundation's usual file reading.
  - The `NSURLSessionResponseBecomeDownload` and `BecomeStream` dispositions
    are treated as Allow.
  - `HTTPMaximumConnectionsPerHost` and `allowsCellularAccess` are stored
    but not used. libcurl's own connection limits apply.
  - **Progress happens only while the program runs its run loop or waits in
    dispatch.** A program that sleeps or busy-waits without doing either
    sees no progress. With one thread there is no network thread to move the
    transfers along.
  - **Mac programs that link libcurl themselves**
    (`/usr/lib/libcurl.4.dylib`) aren't served. Only Foundation's own use of
    libcurl is.
  - `NSURLSession` with a delegate retains it until it is invalidated, as on
    a Mac. Nothing in Ferry warns about a session that is never invalidated.
- **Loading URLs: written from the documentation, not compared with a Mac**
  (freemac 1.196, Ferry 0.23.0).
  - The wording of the `localizedDescription` of each URL error ("Could not
    connect to the server.", "The request timed out.", "bad URL", and so
    on). It follows wording that is publicly quoted. It wasn't compared with
    a Mac for every code.
  - The default `User-Agent`. A Mac sends `<app>/<version> CFNetwork/...
    Darwin/...`, and Ferry sends `... Ferry (freemac)`.
  - **The case of names in `allHeaderFields`.** Ferry keeps the server's
    case. Newer Macs may change the case of some names.
  - **Which timeout wins when the request and the configuration both set
    one.** Ferry uses the request's unless it is the default 60 seconds.
  - The Content-Type added to a body without one: libcurl's
    `application/x-www-form-urlencoded`. A Mac is thought to do the same for
    `NSURLConnection`, but this wasn't checked for `NSURLSession`.
  - Whether a task made with a completion handler also sends
    `didCompleteWithError:` to the session's delegate. Ferry calls only the
    handler.
  - `suggestedFilename` falling back to "Unknown".
  - The text of `NSCocoaErrorDomain` 256 from
    `dataWithContentsOfURL:options:error:` ("The file “X” couldn’t be
    opened.", with X the URL's last component or host).
  - A body on a GET request is dropped. A Mac may also drop it, or may send
    it.
  - The order of `didReceiveData:` chunks against `didSendBodyData:` for an
    upload with a large response.

- **NSXMLDocument and its tree** (freemac 1.197, Ferry 0.24.0).
  - **Missing**: `objectsForXQuery:error:` and
    `objectsForXQuery:constants:error:`, XSLT
    (`objectByApplyingXSLT:arguments:error:` and the others),
    `validateAndReturnError:` (a document is only validated as it is
    read, with `NSXMLDocumentValidate`), and NSCoding for the nodes.
  - **HTML**: `NSXMLDocumentTidyHTML` is refused with an error, and
    `documentContentKind` (HTML, XHTML, text) and `MIMEType` are kept but
    change nothing in what is written.
    `NSXMLDocumentIncludeContentTypeDeclaration` is ignored.
  - **Options read but not kept**: libxml2's tree doesn't record how the
    text was written, so `NSXMLNodePreserveEntities`,
    `NSXMLNodePreserveCharacterReferences`, `NSXMLNodePreservePrefixes`,
    `NSXMLNodePreserveEmptyElements`, `NSXMLNodePreserveQuotes` and
    `NSXMLNodePromoteSignificantWhitespace` have no effect on parsing;
    entities are always written out as their text, empty elements as
    `<a></a>` (unless `NSXMLNodeCompactEmptyElement` is given when
    writing) and attributes in double quotes. Attributes and namespaces
    always keep the order they were read or added in.
  - **Entities**: external entities and an external DTD are only read
    with `NSXMLNodeLoadExternalEntitiesAlways` (or
    `NSXMLDocumentValidate`), and then only from files, never the
    network; `NSXMLNodeLoadExternalEntitiesSameOriginOnly` loads nothing.
    A reference to an entity that wasn't read is dropped from the text.
  - **URLs**: `initWithContentsOfURL:options:error:` (and `NSXMLDTD`'s)
    read files only; any other URL gives `NSCocoaErrorDomain` 262.
  - **XPath**: a result that isn't a set of nodes (`count(...)`,
    `string(...)`) is an error rather than an answer; there is no XQuery
    to give it.
  - **DTDs**: only as far as reading a document needs. Notation
    declarations in a document's DTD aren't read (libxml2 keeps them
    apart from the others); `NSXMLDTD`'s `initWithData:options:error:`
    reads the declarations as a document's internal subset would, so a
    DTD file with conditional sections or parameter entities used between
    declarations may be refused. Declarations aren't checked or used once
    the document has been read.
  - **Encodings for `XMLData`**: UTF-8, UTF-16 (little-endian, with a byte
    order mark), ISO-8859-1 and US-ASCII; a document whose
    `characterEncoding` names another encoding is written in UTF-8 under
    that name.
  - **XInclude**: `NSXMLDocumentXInclude` is passed to libxml2 and not tested.
- **Strings in one-byte encodings** (freemac 1.197, Ferry 0.24.0).
  `dataUsingEncoding:` with ASCII or ISO Latin 1 now gives one byte a
  character, and nil (or `?` with `allowLossyConversion:YES`) for a
  character the encoding lacks; before, it gave UTF-8. Other encodings
  but UTF-16 are still written as UTF-8.
- **NSXMLDocument and its tree** (freemac 1.197, Ferry 0.24.0). Chosen
  from the documentation, without a Mac to check:
  - **Writing**: no line break after the XML declaration or between a
    document's top-level nodes unless pretty printing, and none at the
    end; pretty printing indents by four spaces, puts each child of an
    element that holds no text on its own line and leaves an element with
    text (mixed content) on one line; empty elements as `<a></a>` by
    default; `>` written as `&gt;`, a carriage return as `&#13;`, and in
    attributes `"`, a line break and a tab as `&quot;`, `&#10;` and
    `&#9;`; `]]>` inside CDATA split into two sections. The XML
    declaration is written only when the document has a version, an
    encoding or is standalone, with version "1.0" if none was set, and
    `standalone="yes"` only (never `"no"`). `description` is `XMLString`.
  - **Reading**: whitespace-only text is dropped where an element has
    other children (elements, comments, processing instructions) and kept
    where it is the element's only content; without
    `NSXMLNodePreserveCDATA` a CDATA section becomes text and joins the
    text next to it; an entity's text joins the text around it.
    `version` is nil when there was no XML declaration, and
    `characterEncoding` is the encoding the declaration names (nil when
    it names none). `NSXMLDocumentTidyXML` is libxml2's recovery mode.
  - **Errors**: `NSXMLParserErrorDomain` with libxml2's codes (76 for a
    mismatched tag, 534 and the like for an invalid document, 1207 for a
    bad XPath expression), error 4 for an empty string or empty data,
    `NSLocalizedDescriptionKey` as "Line N: libxml2's message", and
    `NSXMLParserErrorLineNumber`, `NSXMLParserErrorColumn` and
    `NSXMLParserErrorMessage` in `userInfo`; a non-node XPath result is
    code 1.
  - **Trees**: `children`, `attributes` and `namespaces` are nil (not
    empty arrays) when there are none; `addAttribute:` and
    `addNamespace:` ignore a node whose name (prefix) the element already
    has; `setRootElement:` replaces the old root element where it was and
    keeps the document's comments and processing instructions (nil removes
    it); `setStringValue:` on an element replaces its children with one
    text node (none for an empty string) and does nothing on a document;
    adding a node that has a parent raises
    `NSInternalInconsistencyException`, a node of the wrong kind
    `NSInvalidArgumentException` (with Ferry's own wording);
    `setVersion:` refuses anything but "1.0" and "1.1";
    `-[NSXMLNode initWithKind:]` gives an `NSXMLElement`, `NSXMLDocument`,
    `NSXMLDTD` or `NSXMLDTDNode` for those kinds.
  - **Names and namespaces**: `prefix` is the empty string when there is
    none; an element made without a URI takes the one its prefix (or the
    default namespace) has where it is in the tree; `resolveNamespaceForName:`
    for a name without a prefix answers the default namespace;
    `predefinedNamespaceForPrefix:` knows `xml`, `xs`, `xsi` and `fn`.
  - **Places**: `level` counts ancestors (a document's root element is at
    level 1); `XPath` gives every step a position (`/catalog[1]/book[2]`,
    `text()[1]`, `@id`, `namespace::p`), with no leading `/` for a node
    outside a document.
  - **XPath**: prefixes in an expression are those declared anywhere in
    the tree, those in scope where the search starts taking precedence;
    names without a prefix match only elements in no namespace (XPath
    1.0, as libxml2 does it); a namespace node in a result that no element
    declares (the `xml` one) is a new node with no parent.
  - **Values**: an object value is written as XML Schema writes it: a
    boolean `NSNumber` as `true`/`false`, an `NSDate` as
    `1971-01-01T00:00:00Z` (UTC), `NSData` as upper-case hexadecimal;
    `setStringValue:resolvingEntities:` knows the five predefined entities
    and character references.
  - **Canonical XML**: C14N 1.0 (inclusive); an element's canonical form
    carries the namespaces in scope from its ancestors.
  - **DTD nodes**: an element or attribute declaration's `stringValue` is
    the rest of the declaration after its name (`(#PCDATA)`,
    `CDATA "plain"`), an entity's is its replacement text; a declaration
    is written as libxml2 read it until it is changed, then as Ferry
    writes it.

- **Core Animation, not done yet** (freemac 1.198, Ferry 0.25.0).
  - Shadows are drawn from freemac 1.253 (Ferry 0.76.0); see "Layer
    shadows" below.
  - Masks are drawn from freemac 1.254 (Ferry 0.77.0); see "Layer masks"
    below. A `compositingFilter` that is a blend mode is drawn from freemac
    1.256 (Ferry 0.79.0); see "Layer blend modes" below. Other filters
    (`filters`, `backgroundFilters`, a compositing filter that isn't a
    blend mode) are kept but not drawn.
  - CATransition keeps its type, subtype and timing, but nothing is drawn
    for it: the change shows at once.
  - `contentsRect`, `contentsCenter` and `contentsScale` are drawn from
    freemac 1.255 (Ferry 0.78.0); see "Parts of a layer's image" below.
  - Only the 2D part of a layer's transform is drawn. Perspective and
    rotations about x or y are kept and animate, but the drawing is flat.
  - A keyframe animation's `rotationMode` is ignored.
  - A change of `contents` doesn't crossfade, and `hidden` doesn't animate:
    both change at once, as `masksToBounds` does.
  - The conic gradient type is drawn as an axial gradient.
  - There's no `CAConstraintLayoutManager`, `CAScrollLayer`,
    `CAReplicatorLayer`, `CATiledLayer`, `CAEmitterLayer`, `CAMetalLayer`
    or `CAOpenGLLayer`. `CADisplayLink` isn't there either.
  - A view's layer isn't made a sublayer of its superview's layer. Each
    view draws its own layer tree, so a view's `superlayer` is nil and
    `zPosition` doesn't reorder views.
  - The animator proxy animates numbers, points, sizes and rects only.
    Colours set through it change at once. Only views have `animator`, not
    windows, constraints or other objects.
  - `layerContentsRedrawPolicy` and `canDrawSubviewsIntoLayer` are kept but
    change nothing.
  - Hit-testing ignores where an animation of a view's layer shows it.
- **Core Animation, not compared with a Mac** (freemac 1.198, Ferry 0.25.0).
  - A spring animation's `settlingDuration` (1.28 s for the defaults) and
    the values it passes through.
  - When an implicit animation first runs. Here a layer animates its changes
    once it has been drawn on screen, or once the transaction it was made in
    is committed.
  - Where the contents gravities put an image in flipped spaces.
  - Where a text layer's lines land, and its default font (Helvetica).
  - How autoresizing shares a change of size between the margins and the
    width or height when several are flexible.
  - `contentsAreFlipped` for a view's layer.
  - The animator's default timing: the default timing function is used here
    when the context doesn't set one.
  - Whether a nested NSAnimationContext group starts from the outer group's
    duration. Here each group starts at a quarter of a second.
  - Where an animation of a flipped view's layer position shows the view.

- **Redirects, authentication, cookies and the URL cache, not done yet** (freemac 1.199, Ferry 0.26.0).
  - Proxy authentication (407) is not answered: a proxy's challenge isn't
    passed to the delegate, and `NSURLProtectionSpace`'s proxy spaces are
    only objects to store credentials under.
  - NTLM, Negotiate (Kerberos) and client certificates are not offered: a
    401 that asks only for them comes back as it is. Digest is MD5 and
    MD5-sess with `qop=auth` only (not SHA-256, not `auth-int`).
  - Credentials are kept in memory for as long as the program runs: there
    is no keychain, so `NSURLCredentialPersistencePermanent` and
    `...Synchronizable` last no longer than `...ForSession`.
  - `NSURLProtectionSpace`'s `serverTrust` is Ferry's own object that names
    the server; there is no Security framework, so nothing can look inside
    it (no `SecTrustEvaluate`, no certificate chain). A delegate can only
    accept it (`credentialForTrust:`), refuse it or leave it to libcurl's
    own check against the system's certificate authorities. Accepting it
    turns libcurl's check off for that host and port for the rest of that
    task. The question is asked once per task and host, before connecting.
  - The shared cookie storage saves to one file per program and reads it
    once; two programs, or two copies of one, don't see each other's
    changes while running. `sharedCookieStorageForGroupContainerIdentifier:`
    returns the shared storage. SameSite is kept but not acted on.
  - The URL cache keeps one entry per URL (no `Vary`), stores only GET
    responses with a 2xx status other than 206, and never serves part of a
    response. The disk store is one property list per entry, trimmed oldest
    first; its size is counted by reading the folder.
  - Cookies, credentials and the cache are not used for `file:` URLs, and
    `data:` URLs never touch them.
  - Background sessions, WebSockets and resume data are still not done.
- **Redirects, authentication, cookies and the URL cache, not compared with a Mac** (freemac 1.199, Ferry 0.26.0).
  - The constants' string values (`NSURLAuthenticationMethodHTTPBasic` and
    the others are their own names, `NSURLProtectionSpaceHTTPProxy` is
    "http", the cookie property keys are "Name", "Value", "Domain" and so
    on, HttpOnly is kept under "HttpOnly"), and which keys a cookie's
    `properties` holds.
  - The default path of a cookie made from properties without one ("/", or
    the origin URL's directory) and from a `Set-Cookie` field (RFC 6265's
    default path); a cookie with `Max-Age=0` read from a field comes back
    already expired rather than left out.
  - Whether `NSHTTPCookieAcceptPolicyOnlyFromMainDocumentDomain` accepts
    cookies when a request has no main document URL (Ferry accepts them, as
    session requests rarely have one), and how a request's own `Cookie`
    field combines with the storage's (Ferry sends the request's alone).
  - The shared URL cache's sizes (512 KB in memory, 10 MB on disk) and
    where its files go (`~/.cache/<program>/URLCache`, or a relative
    `diskPath` under `~/.cache/<program>`); the cookie file's place and
    format (`~/.config/ferry/cookies/<program>.plist`, an XML property
    list).
  - Freshness without `max-age` or `Expires`: a tenth of the time since
    `Last-Modified`, as RFC 9111 suggests. Which fields of a 304 replace
    the stored ones (all but the length, type and encoding).
  - The error codes and texts chosen: -1008 for
    `NSURLRequestReturnCacheDataDontLoad` with nothing stored, -1012 for a
    connection whose challenge is cancelled (a session's is -999), -1015
    for bad base64 in a data URL, -1000 for a data URL without a comma, and
    the descriptions of -1008, -1012 and -1015.
  - NSURLConnection's first `connection:willSendRequest:redirectResponse:`
    (with no response): returning nil ends the connection with no further
    message.
  - Default handling's choice of credential: the URL's user and password
    first, then the storage's default credential for the space, or its only
    one, each tried once. When a delegate's credential is kept (persistence
    other than None), it becomes the space's default if there was none.
  - Whether a redirect to another host keeps a request's own
    `Authorization` field (Ferry copies the request's fields to the new
    request; its own credentials go only to the space they were given for).
  - The order of the delegate's messages around a 304 and around
    `willCacheResponse:` (it comes after the last data and before the task
    completes), and whether a task with a completion handler is asked
    about redirects and challenges (Ferry asks the session's delegate).
  - A `data:` URL's response: a plain `NSURLResponse`, text/plain and
    US-ASCII when no type is given, no encoding name when a type is given
    without a charset.

- **Security and CommonCrypto** (freemac 1.200, Ferry 0.27.0).
  - The keychain keeps generic and internet passwords only. Certificates,
    keys and identities are never found (`errSecItemNotFound`) and can't be
    added (`errSecUnimplemented`); there is no `SecKey`, `SecIdentity`,
    `SecAccessControl` or import and export (`SecItemImport`, PKCS#12).
  - The keychain file's encryption only keeps a secret from being read by
    accident (a glance at the file, a backup listing, a search). The key is
    in the same folder, so anyone who can read the user's files, every
    program the user runs included, can read every secret. There is no
    lock with the user's login password, no prompt before another app
    reads an item, and access groups are only attributes that are matched:
    any program can read any item.
  - Nothing is synchronized: `kSecAttrSynchronizable` is kept and matched
    and nothing more. `kSecAttrAccessible` is kept and has no effect.
    `SecKeychainSetUserInteractionAllowed` is remembered and changes
    nothing; Ferry never asks.
  - The older keychain calls are the password ones (add, find, change,
    delete, free) and `SecKeychainCopyDefault`; there are no keychain
    files of their own (`SecKeychainCreate`, `SecKeychainOpen`), no search
    objects and no `SecKeychainItemCopyContent` or `...CopyAttributesAndData`.
  - `NSURLCredentialStorage` still keeps credentials in memory only; it
    doesn't use the keychain yet.
  - Code signing reads no signature at all. Every piece of code reads as
    unsigned except for the running program's check of itself, which
    passes. Requirements are checked only for their shape (quotes and
    brackets), not parsed. There are no hosting calls, no
    `SecTaskCopyValueForEntitlement` and no Gatekeeper (`SecAssessment`).
  - Trust is checked by OpenSSL against this system's authorities: no
    revocation (OCSP, CRLs), no certificate transparency, no Mac trust
    settings, no network fetch of missing intermediates, and none of the
    Mac's own rules (certificate lifetimes, policy constraints). Only the
    SSL and basic X.509 policies exist; `SecTrustSetNetworkFetchAllowed`,
    `SecTrustCopyKey`, `SecTrustCopyExceptions` and the like are missing.
  - A server trust from `NSURLSession` fetches its certificates over a
    second, direct connection the first time it is asked about, never
    through a proxy: behind a proxy that is the only way out, it has no
    certificates and is not trusted.
  - CommonCrypto has AES only, in ECB, CBC and CTR (big-endian counter)
    modes: no CFB, OFB, XTS or GCM, no DES, 3DES, CAST, RC4 or Blowfish
    (`kCCUnimplemented`), no `CCCryptorCreateFromData`, no
    `CCKeyDerivationHMac`, and no `CC_MD2` or `CC_MD4`. AES needs this system's OpenSSL (libcrypto 3
    or 1.1): without it AES calls fail (`kCCUnimplemented`) and
    certificates can't be read; the digests, HMAC, PBKDF2 and random bytes
    are Ferry's own and always work.
  - Two other ways to read the version are not served yet. `sysctl` and
    `sysctlbyname` are missing, so a program that reads
    `kern.osproductversion` or `kern.osrelease` that way stops. And
    `@available` (`__builtin_available`) is compiled into the app as a call
    to the compiler's runtime, which looks the version up through `dlsym`;
    Ferry has no `dlsym` for Mac programs yet.
- **Security and CommonCrypto** (freemac 1.200, Ferry 0.27.0).
  - The constants' string values: the attribute keys that the older calls
    also name are their four-letter tags ("acct", "svce", "srvr"...), the
    protocols and authentication types are the older calls' codes
    ("htps", "dflt"...), and every other key and value (`kSecClass`,
    `kSecReturnData`, `kSecMatchLimitAll`, `kSecCodeInfoIdentifier`,
    `kSecAttrAccessibleWhenUnlocked`...) is its own name.
  - What `SecItemCopyMatching` returns when no `kSecReturn...` key is given
    (Ferry: `errSecSuccess` and no result, a check that an item exists),
    whether a query may ask for data with `kSecMatchLimitAll` (Ferry allows
    it), and whether a key Ferry doesn't know is refused (Ferry ignores it,
    and says so once with `FERRY_VERBOSE`).
  - Which attributes come back: Ferry returns those given when the item was
    made plus the class, the two dates and `sync`; a Mac also fills in
    defaults (an empty account, the app's access group, the accessibility).
    Uniqueness treats a missing account, service, server, path and the like
    as empty and a missing port as 0.
  - Which status comes back for an attribute of the other class
    (`errSecNoSuchAttr`), a value of the wrong type (`errSecParam`), a class
    Ferry doesn't keep (find and delete `errSecItemNotFound`, add
    `errSecUnimplemented`), deleting an item reference twice
    (`errSecInvalidItemRef`), and a secret that fails its check
    (`errSecDecode`). The texts of `SecCopyErrorMessageString` are Ferry's
    wording of the documented descriptions.
  - The older calls: the label given to a new item (the service or server
    name), what a `NULL` or empty name matches (anything), and which
    attribute tags `SecKeychainItemModifyAttributesAndData` takes.
  - Code signing: the status for a path with nothing there
    (`errSecCSStaticCodeNotFound`), for an unknown guest process
    (`errSecCSNoSuchCode`), for a requirement whose text is malformed
    (`errSecCSReqInvalid`), and the keys a Mac puts in an unsigned
    program's signing information (Ferry: main executable and Info.plist).
  - Trust: the result for a trusted chain (`kSecTrustResultUnspecified`)
    and for each failure (`kSecTrustResultRecoverableTrustFailure`), which
    OpenSSL failure maps to which status (dates, host name, everything else
    `errSecNotTrusted`), the error texts, and what
    `SecTrustGetCertificateCount` counts before evaluating (Ferry
    evaluates first).
  - CommonCrypto: `CCCalibratePBKDF`'s timing, and the status and moved
    length for every mistake, which follow the manual pages.
  - The version Ferry presents, macOS 14.7 (build 23H124, Darwin 23.6.0),
    is a choice: recent enough for apps that require macOS 11 to 14, and
    the build number is the one of a released 14.7. A real Mac's version
    file has more keys (`iOSSupportVersion`, `ProductCopyright`).

- **System queries and loading code** (freemac 1.201, Ferry 0.28.0).
  - `sysctl` serves only the names listed in the test row and the
    `hw.optional` features (`sse` to `avx512vl`, `aes`, `fma`, `bmi1`/`bmi2`
    and the others named in `src/sysctl.c`); nothing can be set (`EPERM`).
    Names such as `kern.uuid`, `hw.cpufamily`, `machdep.cpu.features`,
    `vm.swapusage`, `kern.osvariant_status` and the `net` tree answer
    `ENOENT`. `hw.cpufrequency` answers `ENOENT` where Linux has no cpufreq.
  - `KERN_PROC` answers only `KERN_PROC_PID`; listing processes
    (`KERN_PROC_ALL`, by group, terminal or user) answers `ENOTSUP`.
    `KERN_PROCARGS2` answers only for the program's own process (`EINVAL`
    for others). In `kinfo_proc`, the scheduling and memory fields
    (`p_wchan`, `p_wmesg`, `p_estcpu`, `p_pctcpu`, `e_vm`, `e_login` and the
    like) are zero; `p_comm` is the Mac program's name for this process and
    Linux's name for others.
  - `proc_pidinfo`, `proc_listpids` and the other libproc calls are not
    there; only `proc_pidpath` and `proc_name`.
  - Mach: `host_statistics64` and `host_statistics` answer only
    `HOST_VM_INFO64`, `HOST_VM_INFO` and `HOST_CPU_LOAD_INFO`, `host_info`
    only `HOST_BASIC_INFO`, `task_info` only `MACH_TASK_BASIC_INFO` for the
    program's own task (not `TASK_BASIC_INFO`, `TASK_VM_INFO` or thread
    times). The memory figures come from `/proc/meminfo` and `/proc/vmstat`;
    the compressor fields and purgeable counts are zero.
  - `getattrlist` and `fgetattrlist` serve the common attributes, the
    folder's link count, entry count and mount status, and the file's sizes
    (the resource fork's are zero), link count, block size and device type.
    Volume and fork attributes,
    `getattrlistbulk`, `getattrlistat` and `setattrlist` are not done. The
    Finder information is 32 zero bytes, the backup time zero, and the
    creation time is the modification time where the file system keeps no
    birth time.
  - Libraries and bundles loaded with `dlopen` are never unloaded:
    `dlclose` only counts, `RTLD_NODELETE` changes nothing and the
    remove-image callbacks never run. A load that fails part way leaves its
    memory mapped (it is taken off the list of images).
  - `RTLD_LOCAL` hides an image only from `dlsym`'s special handles; a
    library loaded later that binds by flat lookup (`-undefined
    dynamic_lookup`) can still find its names.
  - Only the system frameworks Ferry provides open by their
    `/System/Library/Frameworks` paths; others fail with a `dlerror` that
    says Ferry doesn't provide the framework yet. Linux libraries can't be
    opened by their own paths (the Mac names of the libraries Ferry passes
    to Linux's, such as `/usr/lib/libz.1.dylib`, do open).
  - `dladdr` on a libSystem call gives `/usr/lib/libSystem.B.dylib` as the
    file but the base of this system's C library or of Ferry, not a Mach-O
    header.
  - `dlerror` is kept per thread, but this isn't tested across threads
    (Ferry's SDK has no `pthread.h` for a test to start one).
  - `NSBundle`: `unload` returns NO, `allBundles` and `allFrameworks` are
    not there, `NSBundleDidLoadNotification` is not posted,
    `bundleWithIdentifier:` finds only bundles already made, and
    `bundleForClass:` gives the main bundle for classes of Ferry's own
    frameworks (which have no Info.plist), so AppKit's classes don't
    find an AppKit bundle. `CFBundleUnloadExecutable` does nothing.
- **System queries and loading code** (freemac 1.201, Ferry 0.28.0).
  - `sysctl.proc_translated` answers 0, as asked; a real Intel Mac may
    answer `ENOENT` instead.
  - `kern.version` (and `uname`'s version, now the same string) reads
    "Darwin Kernel Version 23.6.0: Ferry on Linux <release>;
    root:ferry/RELEASE_X86_64"; only its start follows a Mac's form. The
    numbers given to names that have no fixed number in the man page
    (`kern.osproductversion`, `hw.physicalcpu`, `machdep.cpu.*`,
    `hw.optional.*`, `sysctl.proc_translated`) are Ferry's own, from 100
    up; a Mac picks its own when it starts.
  - `hw.model` is `Macmini8,1`, chosen for an Intel Mac that runs 14.7.
    `hw.pagesize` and `hw.memsize` are 64-bit and may also be read into 4
    bytes when the value fits.
  - The layout of `struct kinfo_proc` (648 bytes, `p_flag` at 32, `p_pid`
    at 40, `p_comm` at 243, `e_ppid` at 560) is rebuilt from the documented
    field names and types, not checked against a Mac. A pid that doesn't
    exist gives success with a length of 0.
  - `proc_pidpath` with a buffer under `PROC_PIDPATHINFO_SIZE` returns 0
    with `EINVAL`; for this process it gives the program's path with links
    resolved.
  - `getattrlist` without `FSOPT_REPORT_FULLSIZE` puts the length of what
    fit in the buffer's first word; a buffer under 4 bytes is `ERANGE`;
    `ATTR_CMN_USERACCESS` comes from `access()`.
  - `dlerror`'s wording ("dlopen(path, 0x0002): tried: 'path' (no such
    file)", "dlsym(RTLD_DEFAULT, name): symbol not found", "invalid
    handle"), `dladdr`'s choice between symbols at one address (the
    external one), `RTLD_NEXT` and `RTLD_SELF` searching libSystem after
    the images, and opening an image again with `RTLD_GLOBAL` after
    `RTLD_LOCAL` making it global.
  - `_availability_version_check` with a platform other than macOS (an
    iOS version asked of macOS) answers false; 14.7.1 is not available on
    14.7.
  - `NSBundle`: `loadAndReturnError:` gives `NSCocoaErrorDomain` 4 for a
    missing program and 3587 when `dlopen` fails, with `dlerror`'s text as
    the description; with no `NSPrincipalClass`, `principalClass` is the
    first class in the program's class list; `description` ends "(loaded)"
    or "(not yet loaded)"; a bundle with no `CFBundleExecutable` uses its
    folder's name for the program, when that file is there.

- **Threads** (freemac 1.202, Ferry 0.29.0).
  - `NSBlockOperation` runs its blocks one after another, in the order
    they were added; a Mac may run them at the same time.
  - A file handle's `writeabilityHandler` is called once, not each time
    the descriptor can take more.
  - A file handle's background reads (`readInBackgroundAndNotify` and the
    like) are served by the main run loop only, and their notifications
    are posted on the main thread, whichever thread asked.
  - Dispatch sources for files and Mach ports still never fire (timer
    and data sources do, and from freemac 1.205 read, write, signal and
    process sources do too).
  - `NSDistributedLock` is missing.
  - `callStackSymbols` is empty, for a thread and for an exception.
  - Threads' priorities and qualities of service are kept and read back,
    but don't change how this system schedules them.
  - AppKit isn't made safe to use off the main thread. The first time a
    view is marked for display, a view is added or a window is drawn or
    ordered front from another thread, Ferry says so once on stderr.
  - `pthread_cancel` isn't provided; `pthread_setcancelstate`,
    `pthread_setcanceltype` and `pthread_testcancel` are accepted and do
    nothing.
- **Threads** (freemac 1.202, Ferry 0.29.0).
  - The wording of the message an `NSLock` prints when a thread locks it
    twice, or unlocks it without holding it.
  - Where a Mac hangs for ever (a lock taken twice by the same thread,
    `dispatch_sync` onto its own queue, or the main thread waiting for
    something nothing can do), Ferry stops the program with a message.
  - Which thread `NSTaskDidTerminateNotification` is posted on (here the
    run loop of the thread that launched the task), and which thread an
    operation's `completionBlock` runs on (here a worker thread).
  - The default number of operations an `NSOperationQueue` runs at once
    (64 here) and the width of the global queues' worker pool.
  - `+[NSOperationQueue currentQueue]` on a thread that isn't running an
    operation: nil here, unless it is the main thread.
  - The name of the thread that moves URL transfers, and that a session's
    delegate queue is a background queue unless the app gives one.
  - A task's state just after `cancel`: canceling, or already completed
    when the session's queue has run the completion handler in the
    meantime (the `foundation_urlsession` test now accepts either).
  - Which thread `NSHTTPCookieManagerCookiesChangedNotification` is posted
    on when a response sets cookies (here the network thread), and the
    same for `NSURLCredentialStorageChangedNotification` when a credential
    a delegate gave is kept.
  - The default stack size of a new `NSThread` (1 MiB here) and the
    smallest one `pthread_attr_setstacksize` accepts.

- **C++ programs, not done yet** (freemac 1.203, Ferry 0.30.0).
  - A Mac `operator new` or `operator delete` that the program defines
    replaces the one its own code calls, but not the one this system's
    libc++ calls from inside the library.
  - `std::ctype<wchar_t>` keeps this system's class bits. Wide character
    classes asked through `is` on that facet may differ from a Mac's.
  - Wide file streams (`wifstream`, `wofstream`) keep this system's
    layout. A Mac program that opens one may crash.
  - `seekoff` and `seekpos` overridden in a Mac program's own stream
    buffer, and called by this system's library, get Linux's calling form.
    The same goes for seeking on the standard streams' own buffers.
  - Error codes from this system's library (`filesystem`, and the
    `system_error`s it throws) carry Linux error numbers. They match a
    Mac's only up to 34 (`ERANGE`); `ENOTEMPTY` and `EAGAIN`, for example,
    don't. Ferry's own thread calls give Mac numbers, but their messages
    come from this system's `strerror`.
  - `notify_all_at_thread_exit` and `set_value_at_thread_exit` are not
    provided.
  - Ferry writes the unwind tables of all Mac images when C++ first loads.
    A program with very many functions takes longer to start and to
    throw. The unwinder looks up dynamic tables one by one.
  - An exceptional `future<void>::get` keeps one reference to the
    exception too many, so it is never freed.
  - The Mac-layout corrections assume that a Mac's libc++ lays out its
    classes as LLVM libc++ 18 does, the version they were tested on.

- **C++ programs, not compared with a Mac** (freemac 1.203, Ferry 0.30.0).
  - The tests' output was written from the C++ standard, not from a Mac
    run. These are the lines a Mac might print differently:
    - `std::terminate`'s message for an uncaught exception;
    - the text of `what()` for library errors;
    - `hardware_concurrency`;
    - the order of `unordered_map` iteration, which the tests don't print.
  - The classes a Mac's `ctype<char>` gives the characters above 127 in
    the "C" locale.
  - Whether a Mac runs `@finally` and C++ destructors in the same order
    when an `NSException` and a C++ exception meet in one frame.
  - Stream positions after `seekg` and `tellp` on a `stringstream` opened
    for both reading and writing.

- **Thread-local variables, not done yet** (freemac 1.204, Ferry 0.31.0).
  - The first 128 images with thread-local variables are reached the quick
    way. A program with more than that still works, but each use of a
    variable in a later image takes the slow way, which saves and restores
    every register.
  - The thread that calls `exit`, and the main thread when `main` returns,
    runs its thread-local destructors but keeps its storage until the
    program ends, because static destructors may still reach it.
  - Ferry keeps a small table of each thread's copies in this system's own
    thread storage, which takes about 1 KB from every thread's stack. A
    program that asks for a very small stack has that much less.
  - A library that `dlopen` fails to load part way through keeps the key
    Ferry gave it. A program can have 512 images with thread-local
    variables in all, as many as Ferry loads.
  - `dladdr` on the address of a thread's copy of a variable names nothing,
    because the copies are on the heap and in no image.

- **Thread-local variables, not compared with a Mac** (freemac 1.204, Ferry 0.31.0).
  - When the functions in an image's thread-local init section
    (`S_THREAD_LOCAL_INIT_FUNCTION_POINTERS`) run. The format's description
    only says they initialise thread-local values, and clang doesn't emit
    them. Ferry runs them once, when the image is set up, on the thread
    that loads it, before the image's C and C++ initialisers. The
    `tlv_threads` test prints that another thread doesn't see what they
    set.
  - What `dlsym` gives for the name of a thread-local variable. Ferry gives
    the address of the calling thread's copy, not the descriptor.
  - Whether the destructors of threads still running when the program
    exits are run. Ferry doesn't run them.
  - The order of a destructor registered while another one runs. Ferry
    runs the new one next, before the ones registered earlier.
  - What a destructor gets when it reaches a variable after the thread's
    storage was freed, which can only happen from a later destructor of
    this system's thread-specific data. Ferry makes a fresh copy from the
    template and frees it again.
  - The order between thread-local destructors and a thread's other
    end-of-thread work (pthread key destructors and an `NSThread`'s
    autorelease pool), which here follows this system's C library.
  - The tests' output was written from the C and C++ standards, not from a
    Mac run.

- **Sockets and streams, not done yet** (freemac 1.205, Ferry 0.32.0).
  - Bonjour: NSNetService and NSNetServiceBrowser don't use Avahi, so publishing, resolving and searching always fail with NSNetServicesUnknownError (-72000). Only TXT records work.
  - kevent accepts EVFILT_VNODE, EVFILT_EXCEPT, EVFILT_FS, EVFILT_VM and EVFILT_MACHPORT but never reports them.
  - libdispatch has no dispatch_io, and no VNODE or MACH_RECV/MACH_SEND sources.
  - TLS settings on a socket stream count only before it opens; an open stream can't be upgraded to TLS. There are no TLS server streams (kCFStreamSSLIsServer fails with -50) and no client certificates (kCFStreamSSLCertificates is ignored).
  - The SOCKS and proxy properties of streams are ignored, so streams always connect straight to the host.
  - CFRunLoopSource version 1 (Mach ports) isn't offered.
  - CFReadStreamGetBuffer works only for streams over data.
  - Run loop modes are ignored by sockets and streams: they fire in any mode of the loops they are scheduled on.
  - IPv6 (::1) was not tried here, because the sandbox has no IPv6 loopback; the test checks it only where the host has one.

- **Sockets and streams, not compared with a Mac** (freemac 1.205, Ferry 0.32.0).
  - The string values of the kCFStream and NSStream property keys, and of NSNetServicesErrorCode and NSNetServicesErrorDomain.
  - The TLS error codes: Ferry gives -9807 for every certificate trust failure and -9806 for any other failed handshake.
  - The error for a host name that can't be looked up (kCFErrorDomainCFNetwork code 2 with kCFGetAddrInfoFailureKey).
  - When a socket stream's status moves from opening to open, and when the end and has-space events come.
  - A stream into a fixed buffer returning 0 and being at its end once the buffer is full.
  - CFSocketConnectToAddress with a timeout of 0 waiting without a limit.
  - CFSocket's default flags (131: the read callback re-enabled automatically, close on invalidate).
  - The key order in TXT records made by NSNetService, "key=" for an empty value, and the order of NSNetService's failure events.
  - kqueue: the data field of EVFILT_WRITE (Ferry reports Linux's send buffer size, which Linux doubles, less what is queued), kevent failing with EINVAL for an unknown filter rather than reporting it as an EV_ERROR result, and the data counts of signal events.

- **Printing and fonts, not done yet** (freemac 1.206, Ferry 0.33.0).
  - Accessory views and controllers in the print panel, the page layout
    and the font panel aren't shown. Ferry prints a one-time warning when
    an app adds one.
  - There is no progress panel. `showsProgressPanel` is kept but changes
    nothing, and pages are drawn on the main thread whatever
    `canSpawnSeparateThread` says.
  - Printing to a real printer hands the finished PDF to GTK's print job
    when the print dialog chose the printer, and otherwise to `lp`. This
    system has no `lp` or `lpstat`, so `NSPrinter` lists no printers and a
    job sent to a printer without the dialog fails with "AppKit (Ferry):
    printing failed: …".
  - Every printer's imageable area is the whole sheet; a printer's own
    margins aren't read. `printerTypes` is empty, and `NSPrinter`'s device
    description says only that it is a printer.
  - `pagesAcross`, `pagesDown`, printing only the selection and the
    "Selection" range in the print dialog aren't supported.
  - When the print dialog is given several page ranges, they are joined
    into one range, from the first page to the last.
  - `dataWithEPSInsideRect:` and `EPSOperationWithView:...` make one page
    only.
  - With no display, the print panel and Page Setup answer Cancel unless
    `FERRY_PRINT_ANSWER` or `FERRY_PAGE_LAYOUT_ANSWER` gives an answer, and
    Ferry prints a one-time warning. On a display, only those two dialogs
    can answer themselves for the tests; the font panel can't.
  - `printOperationWithSettings:error:` in `NSDocument` itself fails with
    `NSFeatureUnsupportedError`, as Apple documents. A document class that
    prints must make its own operation, as on a Mac.
  - The font panel is GTK's font chooser. It has no font collections, no
    Styles panel (`orderFrontStylesPanel:` prints a one-time warning), no
    live preview in the text, and no colour, underline or shadow controls.
  - Changes of fonts and of the print info aren't registered with the undo
    manager.

- **Printing and fonts, not compared with a Mac** (freemac 1.206, Ferry 0.33.0).
  - The shared print info's paper comes from the locale (`LC_ALL`, then
    `LC_PAPER`, then `LANG`). The C locale and the countries that use US
    Letter give US Letter, and any other gives A4. A Mac takes it from the
    chosen printer and the region settings.
  - The defaults that Apple's documentation doesn't spell out: margins of
    72 points on the left and right and 90 points at the top and bottom,
    horizontal and vertical centring on, horizontal pagination Clip and
    vertical pagination Auto.
  - When a page is centred. Ferry centres the view only in a direction
    where it fits on one page, and puts it at the top left otherwise.
  - Fit pagination only shrinks a view; a view smaller than the page isn't
    enlarged.
  - The header and footer's layout: the job title and the date at the top,
    and "Page n of m" at the bottom, in the system font at 10 points.
  - A print operation works on a copy of the print info it is given, so
    the panel's changes reach `[op printInfo]` and not the caller's object.
  - `NSWindow`'s `print:` and `dataWithPDFInsideRect:` print the content
    view, without the title bar.
  - `NSTextView` doesn't draw the selection or the insertion point
    whenever it draws to something other than the screen. That includes
    `cacheDisplayInRect:toBitmapImageRep:`, not only printing.
  - `addFontTrait:` takes the trait off when the selected font already has
    it, so Bold and Italic toggle as the menu items' checks say.
  - Bigger and Smaller change the size by one point.
  - The font that a family name with no installed match gives. Mac names
    such as Menlo or Helvetica go to the matching kind of system font, and
    any other unknown family gives nil.
  - The text that Poppler reads back from Ferry's PDFs, which the tests
    print, and whether a Mac's PDFs would give the same line breaks.
  - `usesFontPanel` is YES for a new text view, and a text view tells the
    font manager about its selection's font only while it is the first
    responder.

- **Notifications and the Dock, not done yet** (freemac 1.207, Ferry 0.34.0).
  - Notifications are kept only while the program runs. A scheduled notification or a pending request whose time comes after the program has quit is never shown, and a click on a notification after the program has quit doesn't start it again.
  - Attachments (UNNotificationAttachment) and NSUserNotification's contentImage are kept but not shown, since the freedesktop.org specification has no way to send a picture beside the app's icon that every server reads.
  - A badge label of "0" shows no badge, where a Mac shows "0". Labels longer than eight characters are cut with "…" in freemac's Dock.
  - Docks other than freemac's can't show words in a badge, so for a label that isn't a number they show a count of 1.
  - A tile's contentView is drawn by display, but the picture only becomes the windows' icon, which X11 window managers show. No dock is sent it.
  - A change to applicationIconImage isn't sent to the Dock.
  - NSWindow's dockTile (the tile of a minimised window) isn't there.
  - NSUserNotification and NSUserNotificationCenter are in Ferry's AppKit file, so a program that links only Foundation finds no such classes.
  - freemac's notification server, Beacon, has no inline reply, so there a reply button and a text input action are shown as plain buttons and the response's text is empty.
  - Critical alerts, time-sensitive interruption levels, provisional authorization, notification content and service extensions, remote (push) notifications, and secure coding of the UN classes aren't there. The settings always say authorized, with every setting enabled.

- **Notifications and the Dock, not compared with a Mac** (freemac 1.207, Ferry 0.34.0).
  - The string values of UNNotificationDefaultActionIdentifier, UNNotificationDismissActionIdentifier, UNErrorDomain and NSUserNotificationDefaultSoundName, which were taken from Apple's documentation and not read on a Mac.
  - Which notifications stay in the delivered lists: here a notification leaves them when it is clicked, answered or dismissed, and stays when its time on screen runs out.
  - When `didDeliverNotification:` is called (here once the current turn of the run loop is over), and that it is called for a notification that wasn't presented.
  - The presentation options used when the app isn't in front (here banner, list, sound and badge), and that `willPresentNotification:` and `shouldPresentNotification:` are asked only while the app is active.
  - The exception raised for a time-interval trigger of 0 or less, or under 60 seconds when it repeats (here NSInternalInconsistencyException).
  - A request with no trigger never appearing in the pending list, and an error for a request whose trigger has no next date.
  - The defaults of a new NSUserNotification (an action button titled "Show", an other button titled "Close", no sound) and when its buttons are shown: here only when their titles were set or the app's Info.plist asks for alerts.
  - That an informational attention request ends after one second, and the ids that `requestUserAttention:` returns.

- **Core Data, not done yet** (freemac 1.209, Ferry 0.35.0).
  - Compiled models (`.mom` and `.momd`) aren't read, because their format
    isn't published. Asking for one, through `mergedModelFromBundles:`,
    `initWithContentsOfURL:` or an `NSPersistentContainer` named for one,
    answers nil and says so once on stderr. A model built in code, or the
    model's XML source (`.xcdatamodeld` or `.xcdatamodel`) in the app's
    resources, works. Most apps ship only the compiled model, so most apps
    that use Core Data stop here for now.
  - The SQLite store uses Ferry's own table layout. A store file written by
    a Mac's Core Data isn't read, and a Mac won't read one of Ferry's.
  - The XML store type isn't there. Adding one fails with
    `NSPersistentStoreInvalidTypeError` (134000). Store classes of an app's
    own (`registerStoreClass:forStoreType:`, `NSIncrementalStore` and
    `NSAtomicStore`) aren't supported, and registering one says so once on
    stderr.
  - Only lightweight migration is done. Entities and attributes can be
    added and removed, and a new non-optional attribute needs a default
    value. A renamed property (`renamingIdentifier`) counts as removed and
    added, and its values are lost. A changed type or a changed
    relationship is refused. Mapping models, `NSMigrationManager` and
    `NSEntityMigrationPolicy` aren't there.
  - `NSExpressionDescription`s in `propertiesToFetch`, aggregate functions, `propertiesToGroupBy` and `havingPredicate` are worked out in memory, not in SQL, on the objects the fetch's predicate picks (from freemac 1.211, Ferry 0.37.0). `MATCHES` in a fetch is evaluated in memory too.
  - The SQLite store puts only part of a predicate into SQL. Case-insensitive
    and diacritic-insensitive comparisons, key paths through relationships,
    `ANY`, `ALL` and blocks are evaluated in memory, on rows read from the
    store. A limit and an offset are applied in SQL only when the whole
    predicate went into SQL and every sort is on a number or a date.
  - `fetchBatchSize`, `relationshipKeyPathsForPrefetching` and
    `usesLazyFetching` are kept but change nothing. A fetch gives the
    whole array, and related objects are read when first used.
  - Decimal attributes are kept exactly, as text, in the SQLite and binary stores (from freemac 1.211, Ferry 0.37.0). Comparisons and sorts on them are done in memory, not in SQL. A store that kept them as doubles is read as before, and an SQLite store's column is changed to text when it is opened for writing.
  - Uniqueness constraints are read from the model but not enforced.
    Fetched properties, derived attributes, `allowsExternalBinaryDataStorage`
    (the data is kept in the row), persistent history tracking, query
    generations, CloudKit (`NSPersistentCloudKitContainer`),
    `NSBatchInsertRequest`, `NSAsynchronousFetchRequest` and Spotlight
    indexing aren't there.
  - A batch update can't change relationships. It fails with
    `NSPersistentStoreOperationError` (134070).
  - A save that spans several stores is applied store by store, not as
    one transaction.
  - `NSFetchedResultsController` accepts a cache name but caches nothing on
    disk. Without a delegate it doesn't follow changes, as Apple documents.
  - Version hashes are Ferry's own (SHA-256 over each entity's shape). They
    are only ever compared with hashes Ferry made.
  - Entity mode in AppKit is on `NSObjectController` and `NSArrayController`
    only, not on `NSTreeController`. `fetch:` takes effect on the run
    loop's next turn, and `fetchWithRequest:merge:error:` takes effect at
    once.

- **Core Data, not compared with a Mac** (freemac 1.209, Ferry 0.35.0).
  - The string values of the notification names and their user-info keys.
    Examples are `NSManagedObjectContextObjectsDidChangeNotification`,
    `NSInsertedObjectsKey`, the store option keys and `NSStoreTypeKey`.
  - Which error code each failure gives where Apple's documentation doesn't
    say. Examples are 134000 for a file that isn't a store, 134060 for a
    save with no store, 134070 for a container with no model and for a batch
    update of a relationship, 134100, 134110 and 134190 for the migration
    failures, 134091 for a batch request on a store that can't do it, and
    1560 with `NSDetailedErrorsKey` for several validation errors at once.
  - When the objects-did-change notification is posted. Ferry posts it from
    `processPendingChanges`, which runs on the run loop's next turn, before
    a save and before a fetch. A did-save notification lists only the sets
    that aren't empty.
  - The order of `NSFetchedResultsController`'s callbacks within one change,
    and what counts as a move and what as an update. Ferry reports a move
    only when the object's place among the objects in both results changed,
    or when its section changed.
  - The order of fetch results that have no sort descriptors, and where nil
    sorts (Ferry puts it first).
  - What each merge policy leaves in the store, attribute by attribute. With
    the overwrite policy, Ferry writes every attribute of the saving
    context's object, so a value that only the other context changed is
    overwritten too.
  - A batch delete applying the delete rules to the rows (deny, cascade and
    nullify), and the IDs it reports including the cascaded rows.
  - The undo groups: one for each turn of the run loop, with no action names
    of Ferry's own.
  - The form of `description` for objects and object IDs, and the form of
    an object ID's URI: `x-coredata://<store UUID>/<entity>/p<n>`, and
    `x-coredata:///<entity>/t<UUID>` for a temporary one.
  - `NSPersistentContainer`'s default directory. Apple says Application
    Support, which in Ferry is `$XDG_DATA_HOME` (or `~/.local/share`). The
    store's file name there is `<name>.sqlite`.
  - The array controller in entity mode. Ferry fetches when it is given a
    context and prepares its content, and adds objects of its entity that
    another part of the app inserts into the context, if they match the
    fetch predicate. `remove:` deletes from the context, but
    `removeObjects:` called directly doesn't, unless the content binding has
    `NSDeletesObjectsOnRemove`.

- **Gradients, shadows and two view controllers, not done yet** (freemac 1.210, Ferry 0.36.0).
  - Shadows are drawn from freemac 1.213 (Ferry 0.39.0): `set` passes its settings to Core Graphics, which draws them under what is drawn next, and a shadow in text attributes is drawn under its run. They aren't drawn in PDF contexts, so a printed page has none.
  - `NSGradient` blends in RGB only. The colour space given to `initWithColors:atLocations:colorSpace:` is ignored, and `colorSpace` answers nil. Each colour is read as red, green, blue and alpha.
  - `NSSplitViewController` lays its panes out by itself, not with Auto Layout. Holding priorities decide which pane takes a change of size, and panes at the same priority share it equally. A new pane makes the panes with a preferred fraction go back to it.
  - Sidebars and inspectors never float over the content, and collapsing and opening a pane isn't animated. `minimumThicknessForInlineSidebars`, `isSpringLoaded`, `canCollapseFromWindowResize`, `allowsFullHeightLayout`, `automaticallyAdjustsSafeAreaInsets`, `titlebarSeparatorStyle` and `automaticMaximumThickness` are kept but change nothing.
  - `NSTabViewController` changes tabs at once. The transition options are kept, but nothing is animated.
  - In the toolbar style, the controller's toolbar is put on the window only when the window has none of its own, and the window isn't resized to fit each tab's view. The unspecified style is drawn with no control at all.
  - The keys that the controllers and items are read from in a nib are a guess: `NSSplitViewItems`, `NSViewController`, `NSCollapsed`, `NSCanCollapse`, `NSHoldingPriority`, `NSTabStyle`, `NSCanPropagateSelectedChildViewControllerTitle` and `NSTabViewItems`. The shadow's keys (`NSShadowHoriz`, `NSShadowVert`, `NSShadowBlurRadius`, `NSShadowColor`) and the gradient's (`NSColors`, `NSLocations`) are a guess too. No nib saved by Interface Builder was tried.
  - None of the nine apps was run again, because their release builds couldn't be downloaded in this round.

- **Gradients, shadows and two view controllers, not compared with a Mac** (freemac 1.210, Ferry 0.36.0).
  - The value of `NSShadowAttributeName`, which Ferry makes `NSShadow`, after Apple's documentation of the attribute's raw value.
  - How a gradient in a rectangle at an angle lines up: here the gradient runs along a line through the rectangle's centre at that angle, just long enough that its ends touch the rectangle's corners. The circle that `drawInRect:relativeCenterPosition:` ends on is the smallest one around the moved centre that covers the whole rectangle.
  - The blend between stops, done here in sRGB, and the colour returned by `interpolatedColorAtLocation:`, which here is an sRGB colour.
  - A new shadow's colour (here black with an alpha of one third) and what `set` does with no colour (here it turns shadows off, so what is drawn next has none).
  - The thicknesses that the item kinds start with: here a sidebar can collapse, holds at 260 and is 150 to 400 points thick at 15 percent of the room, a content list is at least 200, and an inspector can collapse, holds at 260 and is 200 to 400. A plain item holds at 250, as Apple documents.
  - The first thickness of a pane with no preferred fraction: here its view's own thickness, held to its limits, or an equal share when its view has none.
  - Collapsing by dragging: here a pane that can collapse does so when its divider is dragged more than halfway from where the pane's limit stops it towards the pane's far edge, as `NSSplitView` does in Ferry.
  - The menu titles that `validateUserInterfaceItem:` gives `toggleSidebar:` and `toggleInspector:` (Show Sidebar, Hide Sidebar, Show Inspector and Hide Inspector), and the exceptions raised for a new split view or tab view after loading and for changing an installed item's view controller.
  - When observers of `selectedTabViewItemIndex` hear of a change: here once for each new selection, once when the first tab is added, and once when a tab is removed.
  - Where the segmented control sits: here centred, 8 points from the top or bottom edge, with the tab view filling the rest. The controller's view is as big as the first tab's view, or 480 by 270 points when there is none.
  - The toolbar's identifiers for tabs that have no string identifier (here `NSTabViewController.tab.` and the tab's place), and its display mode (icons and labels).

- **Expressions and decimal numbers, not done yet** (freemac 1.211, Ferry 0.37.0).
  - `distanceToLocation:fromLocation:` raises `NSInvalidArgumentException`, because Ferry has no Core Location.
  - `allowEvaluation` is accepted on an expression and does nothing, since Ferry doesn't keep expressions from being evaluated after they are read from an archive.
  - Predicates and expressions are archived as their format strings, under Ferry's own keys. An archive a Mac made of a predicate isn't read, and a block predicate or a block expression can't be archived (archiving one raises). A constant that a format string can't write (an object other than a string, number, date, nil or a collection of those) doesn't come back as itself.
  - A format string takes an `NSExpression` passed with `%@` as a constant value, not as a part of the expression.
  - `[NSDecimalNumber numberWithInt:]` and the other `NSNumber` class methods give a plain `NSNumber`, not an `NSDecimalNumber`. The initializers (`initWithInt:`, `initWithInteger:`, `initWithDouble:`, `initWithBool:`) give an `NSDecimalNumber`.
  - `NSJSONSerialization` reads numbers as integers and doubles, never as `NSDecimalNumber`, so a long decimal in a JSON file loses digits when it is read.
  - `@sum` and `@avg` work in base 10 only when at least one of the values is an `NSDecimalNumber`; with plain numbers they add doubles as before.
  - In Core Data, aggregates, grouping and having predicates are worked out in memory on the objects the fetch's predicate picks, not in SQL. A large store is read whole for them.
  - The SQLite store doesn't put comparisons or sorts on decimal attributes into SQL, as before; they are done in memory, now in base 10.
  - `MATCHES` in a fetch is always evaluated in memory, never in SQL.
  - A having predicate is evaluated on each group's dictionary, by key or as a variable (`count > 1` or `$count > 1`); an expression description's expression passed in the having predicate's format isn't matched to that description.
  - An aggregate is only recognized when its argument is read from each object (a key path, `SELF` or a function of those). An aggregate over a to-many key path (`sum:(items.price)`) isn't grouped.
  - Derived attributes are still not done.

- **Expressions and decimal numbers, not compared with a Mac** (freemac 1.211, Ferry 0.37.0).
  - How `NSExpression` and `NSComparisonPredicate` describe themselves: arithmetic written back infix with its parentheses, functions as `name:(arguments)`, `FUNCTION`, `TERNARY`, `CAST` (and a date as a `CAST` of its reference date seconds), `SUBQUERY`, `BLOCK` and the options `[c]`, `[d]`, `[cd]` and `[n]`. Numbers in hexadecimal, octal or binary are written back in decimal.
  - Which exceptions and reasons the expressions raise (a variable with no binding, an unknown function, the wrong number of arguments, a bad pattern for `MATCHES`). The reasons are Ferry's own words.
  - `stddev:` is the population standard deviation (it divides by the count). `mode:` gives an array of the most frequent values. `median:` of an even count is the mean of the middle two. `average:` and `sum:` give an `NSDecimalNumber` when one of the values is one.
  - Whether `MATCHES` without `[c]` lets `.` match a line break (here it doesn't, which is ICU's default), and how `[d]` is applied (the accents are folded from both the string and the pattern before matching).
  - How many digits a decimal division keeps. Here a result keeps as many as fit in the 128 bit mantissa, which is 38 or 39 digits (1/3 has 39 threes and 2/3 has 38 sixes ending in 7). The exponent runs from 128 below to 127 above.
  - What `NSDecimalString` writes for a number with a large exponent (here all its digits and zeros, never an exponent), and for "not a number" (`NaN`).
  - What `decimalValue` gives for a double. Here it is the shortest decimal that reads back as the same double, so `@0.1` gives 0.1.
  - The hash of a decimal number (here the hash of an `NSNumber` holding the same double), its `objCType` (here `d`), and what `NSNumberFormatter` does with one beyond writing its digits exactly.
  - The keys a decimal number and a handler are archived under (Ferry's own: `NS.decimal`, a string, for the number).
  - What a Core Data fetch with aggregates gives for an empty group (here `count:` gives 0 and the others give nothing), what a nil group by value looks like (here the key is left out of the dictionary), and the order of groups when no sort descriptors are given (here the order the first object of each group was found in).
  - The result types of expression descriptions: here an `NSDecimalAttributeType` result is an `NSDecimalNumber`, the integer types are truncated, and an undefined result type keeps the value as it is.
  - The exception raised for a fetched property that is neither grouped nor an aggregate (here `NSInvalidArgumentException`).
  - A decimal attribute's column type and text in Ferry's SQLite store are Ferry's own (the table layout already is).

- **Collection views and rulers, not done yet** (freemac 1.212, Ferry 0.38.0).
  - Nothing in a collection view is animated. `performBatchUpdates:completionHandler:` applies its changes at once, and the completion handler is called straight after with YES.
  - Items can't be dragged to or from a collection view. The dragging methods of `NSCollectionViewDelegate` are declared but never called.
  - Decoration views can be registered, but no layout of Ferry's asks for one, so none is drawn.
  - A collapsed section (`toggleSectionCollapse:`) is shown as one line of its first items with the rest hidden. It doesn't scroll sideways inside its line.
  - The grid layout lays all the sections out as one grid, in order, and stretches items across the room in width only.
  - `NSCollectionViewCompositionalLayout`, diffable data sources, `NSCollectionViewTransitionLayout` and prefetching aren't there.
  - A prototype item made in code is copied by making a new item of the same class. Its view is made by its own `loadView` or nib, or, when its class has neither, as a new empty view of the same class and frame, without the subviews, which Ferry says once.
  - The keys that a collection view and its layouts are read from in a nib are a guess: `NSSelectable`, `NSAllowsMultipleSelection`, `NSAllowsEmptySelection`, `NSBackgroundColors`, `NSMaxNumberOfGridRows`, `NSMaxNumberOfGridColumns`, `NSMinGridSize`, `NSMaxGridSize` and `NSCollectionViewLayout`. The layouts' own settings aren't read from a nib, and no nib saved by Interface Builder was tried.
  - A ruler's accessory view is laid out, but a ruler's own settings aren't read from a nib, and neither are a scroll view's `hasVerticalRuler`, `hasHorizontalRuler` and `rulersVisible`. Apps that set them in code, as Sequel Pro does, aren't affected.
  - The ruler's labels are drawn in the system font at 9 points, with no way to change them other than overriding `drawHashMarksAndLabelsInRect:`.
  - None of the apps was run again.

- **Collection views and rulers, not compared with a Mac** (freemac 1.212, Ferry 0.38.0).
  - The flow layout's defaults (items 50 by 50 points, 10 points between items and between lines, no insets and no headers or footers), and how it fills a line: a full line is spread out to fill the width, the last line of a section starts at the leading edge, and items smaller than the line are centred across it.
  - How the grid layout sizes its items when only one of the row and column limits is set: here, with only a row limit, the items run across in rows.
  - Which delegate calls a click, a shift click, a command click and the arrow keys make, and in what order: here `shouldSelect` or `shouldDeselect`, then the highlight calls on mouse down, and the `did` calls when the mouse goes up. Selection by code makes no delegate calls, as Apple documents.
  - Which item the arrow keys move to: here the nearest item in that direction by the layout's frames, going on to the next or the previous item at the end of a line.
  - What happens when a data source's counts don't agree with the inserts and deletes: here the collection view follows the data source and prints one warning, where a Mac raises.
  - What the older kind of collection view answers for `numberOfSections` (one) and for index paths, and that changing `content` keeps the items of objects that are still there, matched by identity.
  - The ruler's defaults (a rule 16 points thick, 15 points for markers, inches), the factors and cycles of the four built-in units (72, 28.35, 1 and 12 points), and how the marks are spaced (a labelled mark at least 40 points apart, and smaller marks down the step-down cycle while they stay at least 5 points apart).
  - How the ruler is drawn: a very light grey background, a grey line on the edge next to the content, and the labels next to their marks.
  - How far a removable marker has to be dragged off the ruler to be removed (here more than 8 points), and that a dragged marker stays where the client's `willMoveMarker:toLocation:` puts it.

- **Tracking areas, shadows, animations and other programs, not done yet** (freemac 1.213, Ferry 0.39.0).
  - Areas are checked by geometry against every view shown in the window, so an area under another view is still entered. Only an area with the visible rect option is cut to the part of its view that shows; any other area counts in full, even where a scroll view's clip hides it.
  - `NSCursor` sets GTK's named cursors, which the desktop's cursor theme draws, so the arrow, I-beam and hands look like this system's and not a Mac's. With no display, cursors are only kept.
  - Shadows are drawn in bitmap and window contexts but not in PDF contexts, so a printed page has none. The blur is three box blurs, close to a Gaussian but not the same.
  - Layer shadows (`CALayer`'s `shadowOpacity` and the rest) are drawn from freemac 1.253.
  - `NSAnimationNonblockingThreaded` runs like the non-blocking mode, on the run loop of the thread that started it, and not on a thread of its own.
  - The animator proxy and `NSAnimationContext` set values at the end of the group, with no frames between, as before. `NSViewAnimation` fades windows and views by their alpha values.
  - `NSDistributedNotificationCenter` reaches only Ferry programs, over the D-Bus session bus. The notifications a Mac's system posts (such as the change between light and dark appearance) never come. User info that isn't a property list is dropped, as Apple says it must be one. `NSDistributedNotificationPostToAllSessions` posts on this session's bus only.
  - `NSRunningApplication` lists only the Ferry programs of the same user, read from /proc. Programs this system runs without Ferry aren't listed. Another program can't be hidden, unhidden or activated, `isHidden` is always NO, and the frontmost application is this one while it is active and none otherwise. Its properties aren't observable by key-value observing, and NSWorkspace posts no launch or termination notifications for other programs.
  - `NSCharacterSet` has no archive (`NSCoding`) yet. The older sets that NSString.m makes (letters, digits, whitespace and the rest) are still the simple tests they were, and not Unicode's categories.
  - `NSTextAttachment` draws an image or a cell but no placeholder icon for a file with no image, can't be dragged out of a text view, and isn't read from or written to RTFD.
  - `NSAppleScript` compiles and runs nothing: there is no AppleScript here and no Mac applications for Apple events to reach. `NSAppleEventDescriptor` isn't there either. (Since freemac 1.326 scripts run through Ferry's own AppleScript; see "AppleScript" below.)
  - None of the apps was run again, because their release builds couldn't be downloaded in this round.
- **Tracking areas, shadows, animations and other programs, not compared with a Mac** (freemac 1.213, Ferry 0.39.0).
  - The order of events when the mouse moves from one area into another in the same move: here every exit is sent before any entry, the innermost exit first and the outermost entry first.
  - When `updateTrackingAreas` is sent: here once the run loop next turns, or at the next mouse event, after a view's frame or bounds change or the view is put in a window, to that view and the views inside it.
  - Whether `mouseMoved:` reaches an area's owner while the window doesn't take mouse-moved events: here it does.
  - What an area that is live only in the active app does in a key window of an app that isn't active: here the key window counts.
  - The size of a blurred shadow's edge: here the blur is close to a Gaussian whose standard deviation is half the blur radius, and its offset is in base space with a positive height moving it up.
  - The timing of a blocking animation's frames and the number of frames drawn at a frame rate of 0, which here means 60 frames a second.
  - The exact curves: here ease in and out is (1 minus the cosine of pi times t) over 2, ease in is 1 minus the cosine of pi times t over 2, and ease out is the sine of pi times t over 2.
  - What a view faded out ends with: here it is hidden and its alpha is given back as it was before.
  - Whether a distributed notification reaches the program that posted it: here it does.
  - The launch date of another program, read here from the kernel's start time of its process, and `executableArchitecture`, which here is always x86-64.
  - The members of the predefined sets made from Unicode's categories, which here come from this system's ICU version, and the URL sets, which here follow RFC 3986: the user and password sets hold the unreserved characters and the sub-delimiters, the host set adds the colon and square brackets, the path set adds the colon, the at sign and the slash but not the semicolon, and the query and fragment sets add the question mark too.
  - How a line with an attachment is measured: here the line keeps its font's ascent and descent and grows to hold the attachment's bounds.
  - The error number (-1750) and the messages in `NSAppleScript`'s error dictionary.

- **WebKit, not done yet** (freemac 1.214, Ferry 0.40.0).
  - Web views need this system's WebKitGTK (libwebkit2gtk-4.1) and a display. Without either, a web view stays empty, its loads give nil and its scripts and snapshots give errors, and Ferry says so once on stderr.
  - The embedding was tried on X11 (Xvfb) only. It is built from GTK's own containers, which work the same on Wayland, but no Wayland compositor was there to try it on.
  - Typing into a page was not tried, since there was no way to send key events to the test display. The web view takes the keyboard when it is the first responder, and key presses then go to GTK's view, except those with Command, which stay with AppKit's menus.
  - A request is loaded as a GET: its method, headers and body are dropped, and Ferry says so once.
  - `loadFileURL:allowingReadAccessToURL:` ignores the read access URL. The page can read the files that WebKitGTK lets a file page read.
  - Downloads aren't there. A navigation the delegate turns into a download is cancelled, and Ferry says so once.
  - `WKHTTPCookieStore`, `WKURLSchemeHandler`, `callAsyncJavaScript:`, `createPDFWithConfiguration:`, web archives, finding text, authentication challenges and `WKDownload` aren't there.
  - `WKWindowFeatures` gives nil for every feature.
  - A script message's `webView` is the first web view that uses the controller.
  - In the older `WebView`, a window opened by `window.open` gives the page null when the UI delegate's new view wasn't made inside `webView:createWebViewWithRequest:` (it is still shown and loaded). `decidePolicyForNewWindowAction:` is sent first (from freemac 1.217, Ferry 0.42.0).
  - In the older `WebView`, `webView:didClearWindowObject:forFrame:` is sent when the load is committed, and the title can come after `webView:didFinishLoadForFrame:`. Subframes are reported from freemac 1.217 (Ferry 0.42.0), with the limits listed under "WebKit's frames and DOM, not done yet".
  - `WebScriptObject`'s exceptions (`throwException:` and `setException:`) aren't there. A program's own Objective-C object given to a page arrives as its description. The DOM classes, `WebFrameView`, the resource load delegate and user style sheets came in freemac 1.217 (Ferry 0.42.0).
  - The placement of a web view in a window that is ordered out is brought up to date only when the window is shown again.
  - None of the apps was run again.
- **WebKit, not compared with a Mac** (freemac 1.214, Ferry 0.40.0).
  - The order of the navigation delegate's calls, and which navigation each gives: here a link clicked in the page gives a navigation that no load gave, and back, forward and reload give the navigations their calls gave.
  - The `WKNavigationType` given for loads by code (here `WKNavigationTypeOther`), for a link (here `WKNavigationTypeLinkActivated`), for back and forward and for reload.
  - The error codes: here an unsupported result is `WKErrorJavaScriptResultTypeIsUnsupported` (5), an exception is `WKErrorJavaScriptExceptionOccurred` (4) with its message, line and column under the documented keys, and a missing file is `NSURLErrorFileDoesNotExist` (-1100).
  - How results come back from `evaluateJavaScript:completionHandler:`: here dates are `NSDate`, `undefined` is nil and `null` is `NSNull`.
  - What a page gets with no UI delegate: here no dialog, `confirm` gives false, `prompt` gives null and `window.open` gives null.
  - In the older `WebView`, what `stringByEvaluatingJavaScriptFromString:` gives for values that aren't strings (here numbers and booleans as text, and an empty string for objects, undefined, null and errors), and the order of the frame load delegate's calls.
  - `WebPreferences`' standard values: Times at 16 points, Courier at 13, ISO-8859-1, JavaScript and images on.
  - The user agent Ferry gives (WebKitGTK's own, with the configuration's application name after it).
  - How a snapshot is sized when the configuration gives a width.

- **Global hotkeys and other apps' windows, not done yet** (freemac 1.215, Ferry 0.41.0).
  - Hotkeys are pressed only on freemac's own desktop, where Strata (strata-shell) binds them. On another Wayland desktop, or a Wayfire without Strata, they are accepted but never pressed, as before.
  - Each hotkey needs Command, Option or Control, or is a function key. A Mac lets an app register a plain key or Shift with a key as a hotkey; here that answers `eventHotKeyInvalidErr`, so that no app can collect what is typed.
  - The key's release is sent at once after its press, since Strata hears the combination and not the key going up. Key repeat isn't sent.
  - A combination that Wayfire or Strata already binds (such as Strata's own Command shortcuts) may reach them first, and one registered by another program answers `eventHotKeyExistsErr`, as on a Mac.
  - The Carbon Event Manager has only what hotkeys need: handlers on the application, dispatcher and monitor targets, and the hot-key events. No other Carbon events are sent, and a window's target is accepted but sent nothing.
  - Global event monitors (`addGlobalMonitorForEventsMatchingMask:`) see only the app's own registered hotkeys as key-down and key-up events, never other keys, mouse events or other apps' events. Reading other apps' key presses in general, as KeyCastr does, stays out of reach.
  - The Accessibility API reaches windows as Wayfire sees them: an app, its windows and their titles, places and sizes, minimized, full screen, focused and raised. What is inside a window (buttons, text, menus) isn't there, `AXUIElementCopyElementAtPosition` finds nothing, and there are no observers (`AXObserver`) or notifications.
  - An app's windows are matched by process through Strata's `strata/view-pids`; with a Wayfire without Strata, by the app id that the system-wide element's focused window gives.
  - A window's place is the one Wayfire has; a window just moved reads as where it was put for a second, until the app has drawn it there.
  - The user's answer is a choice, not a sandbox: any program of the user's can reach Wayfire's socket. It stops Mac apps under Ferry from moving windows until the user allows them, as a Mac does.
  - The question is asked once per process, with freemac's own dialog (`freemac-allow-control`), and the app learns the answer by asking again, as on a Mac. With no display, nothing is asked.
  - `[NSScreen mainScreen]` is the main display (the one the desktop's Displays settings chose, or the built-in one), not the screen with the key window.
  - Not checked in a real Wayfire here: this machine has no DRM device for a headless Wayfire, so Strata's `strata/hotkeys` calls were built but only exercised through the stand-in, which follows the same rules.
  - None of the apps (Spectacle, ShiftIt, Flycut) was run again.
- **Global hotkeys and other apps' windows, not compared with a Mac** (freemac 1.215, Ferry 0.41.0).
  - The order a hot-key event goes through the handlers: here the event dispatcher target's handlers first, then the hotkey's target's, then the application's, each target's newest first, until one answers anything but `eventNotHandledErr`.
  - Whether a global monitor sees a registered hotkey's press at all: here it does, as a key-down and a key-up event with the Mac key code, its characters and the modifiers.
  - The event time of a hot-key event: here the system's uptime when the press arrived.
  - Which window is an app's focused window when none of its windows is focused: here the one most recently focused.
  - A window's subrole: here `AXDialog` for a window with a parent and `AXStandardWindow` otherwise.
  - Which display a window goes to when it is moved across: here the one holding the middle of its new frame, then the one holding its top left, then the one it was on.
  - The application element's title: here the app id that Wayfire knows, or this program's own name for itself.
  - The visible frame: here the output's work area from Wayfire, which leaves out freemac's menu bar and Dock where they reserve room.

- **WebKit's frames and DOM, not done yet** (freemac 1.217, Ferry 0.42.0).
  - The DOM classes stand for the page's values and each call waits for the page (at most 10 seconds), as `stringByEvaluatingJavaScriptFromString:` does. Events (`DOMEventTarget`, `addEventListener:listener:useCapture:`), ranges and the selection as DOM objects (`DOMRange`), `DOMImplementation`, XPath and the CSS classes other than `DOMCSSStyleDeclaration` aren't there.
  - A string the page gives as null or undefined comes back as an empty string. `DOMHTMLDocument`'s `width` and `height` are its root element's scroll size.
  - A frame of another origin than the main frame's has no `DOMDocument` and its frame view has no size. Pages from files may reach each other's frames, as in a Mac's `WebView`.
  - A subframe's loads are told from a script of Ferry's in each frame, in a world of its own. A subframe's failed loads and server redirects aren't told, and its `webView:didClearWindowObject:forFrame:` comes when the agent's message does, after the frame's first scripts may have run.
  - A navigation is put down to a subframe when it is a link clicked in that frame, a load the program asked of that frame, or the URL of that frame's element; any other navigation of a subframe that a script starts is put down to the main frame.
  - The resource load delegate's calls for a subframe's resources give the main frame's data source. A request changed in `webView:resource:willSendRequest:redirectResponse:fromDataSource:` is sent as it was, and Ferry says so once; `didReceiveContentLength:` comes only where WebKitGTK still reports the data as it comes.
  - The user style sheet is read when it is set and when the preferences change, and it applies from the next page loaded; changes to its file afterwards aren't followed.
  - A policy delegate that answers `decidePolicyForNewWindowAction:` later is taken as having said no, and Ferry says so once. A new window's page reaches the page that opened it only when the UI delegate makes the new `WebView` inside `webView:createWebViewWithRequest:`; a view made otherwise is loaded, and the page gets null.
  - `WebFrameView` prints its document view without the page, and Ferry says so once. `allowsScrolling` set to NO hides the page's overflow.
  - `WKHTTPCookieStore`, downloads (`WKDownload` and the policy listener's `download`) and requests' methods, headers and bodies are still left out.
  - None of the apps was run again.
- **WebKit's frames and DOM, not compared with a Mac** (freemac 1.217, Ferry 0.42.0).
  - Which DOM class a node gets when its tag has no class of its own (here `DOMHTMLElement` for an HTML element and `DOMElement` for others), and which lists are `DOMNodeList` (here the results of `getElementsByTagName:`, `getElementsByClassName:`, `querySelectorAll:` and `childNodes`) and which `DOMHTMLCollection`.
  - Empty strings for what the page gives as null, and the DOM exceptions' names and reasons (here `DOMException`, with the page's message).
  - The order of the frame load delegate's calls between frames: here a subframe's calls come when its frame's messages arrive, all before the main frame's `webView:didFinishLoadForFrame:`.
  - The resource load delegate: which resources are told (here also `about:srcdoc` frames), the default identifiers (here numbers), and the data source given for a subframe's resources.
  - The frame view's sizes: the page's CSS pixels times the text size multiplier, rounded.
  - That pages from files may reach other files' frames in a `WebView` (here WebKitGTK's `allow-file-access-from-file-urls` is on in the older `WebView`).
  - That the policy delegate is asked about a new window before the UI delegate makes its view.

- **The calls the nine apps make next, not done yet** (freemac 1.219, Ferry 0.43.0).
  - About seventy-five encodings are offered, through ICU where Ferry doesn't convert them itself. NeXTSTEP, Symbol and the other old Mac script encodings that ICU doesn't have aren't available. A lossy conversion puts `?` for each character that doesn't fit, where a Mac often puts the nearest one (`e` for `é` in ASCII).
  - `initWithBytes:length:encoding:`, `initWithData:encoding:` and the other calls that take an encoding now give nil for bytes that aren't valid in it, as on a Mac; `initWithUTF8String:` still takes bad UTF-8 and puts U+FFFD for it.
  - Without ICU, words and sentences are split at spaces and at `.`, `!` and `?`, and composed characters by combining marks and surrogate pairs only. `NSStringEnumerationLocalized` is ignored.
  - Core Foundation's allocators are ignored: the `NoCopy` calls copy the bytes and never free the caller's. `CFSet` and `CFBag` with callbacks of their own aren't there. HFS paths name the one volume `Ferry`.
  - Directory enumerators give each folder's items sorted by name, not in the file system's order. `NSDirectoryEnumerationIncludesDirectoriesPostOrder` is ignored.
  - `setAttributes:ofItemAtPath:error:` sets permissions, the owner and group, and the modification date; the creation date, hidden extension and immutable flag are accepted and left as they are. `setResourceValue:forKey:error:` sets only the modification date.
  - The trash is the home folder's freedesktop.org trash, for files on any disk; a second item of a name already there gets " 2", " 3" and so on.
  - `NSFileCoordinator` coordinates only between the presenters of one program, and runs each accessor at once on the calling thread. `NSDocument` isn't a file presenter yet. `NSFileVersion` isn't there.
  - Child windows move with their parent in the window's frame, but on Wayland the compositor places every window, so a child is only kept above its parent (as a transient window), not moved on the screen. `ignoresMouseEvents` drops the window's clicks rather than letting them through to the window below. Collection behaviour, animation behaviour, `disableFlushWindow` and `NSDisableScreenUpdates` are kept and change nothing. A level above the normal one keeps the window above others; levels aren't ordered among themselves.
  - `NSBezierPath`'s `setAssociatedPoints:atIndex:`, `bezierPathByFlatteningPath` and `bezierPathByReversingPath`, and paths from glyphs, aren't there. A quadratic piece of a path is reported as the equivalent cubic one; nothing in the tests makes one.
  - The session's login items are the only shared file list kept on disk. The global login items (which would need root here), recent items and favourites last as long as the program does. Observers are called at once, not from the run loop. Items have no icons, and `LSSharedFileListItemResolve` gives no `FSRef`.
  - A login item's entry names the ferry program that wrote it, so it stops working if Ferry moves. `SMJobBless`, `SMJobSubmit` and the other launchd calls aren't there, and a helper is found only in the app's `Contents/Library/LoginItems`.
  - The login item calls are served through CoreServices, Carbon, Cocoa and ServiceManagement; a program that links only ApplicationServices for them won't find them, since that framework is served from Core Graphics' file.
  - Table and outline views' `setDropItem:dropChildIndex:` and `setDraggingSourceOperationMask:forLocal:`, `NSArchiver` and `NSUnarchiver`, `CGWindowListCopyWindowInfo` and posting `CGEvent`s, which the survey also found, aren't done.
  - None of the apps was run again.
- **The calls the nine apps make next, not compared with a Mac** (freemac 1.219, Ferry 0.43.0).
  - The list of available encodings, its order and the encodings' names.
  - UTF-16 without a byte-order mark read as little-endian, `dataUsingEncoding:` with `NSUTF16StringEncoding` putting a byte-order mark first, and finding a file's encoding in the order byte-order mark, UTF-8, then Windows-1252.
  - The enclosing ranges of words and sentences (here up to the next word or sentence), which come from ICU's break rules.
  - `stringByAddingPercentEscapesUsingEncoding:` leaving `%` and `#` as they are.
  - `CFStringGetBytes` into a buffer too short: here as many whole characters as fit.
  - `kCFCoreFoundationVersionNumber` (here 2000.0) and the HFS volume name.
  - The Cocoa errors for an unreachable URL (260 for a missing file, 262 for a URL that isn't a file).
  - The message of a failed `NSCAssert` (here with the function's full signature, from `__PRETTY_FUNCTION__`).
  - That a child window moves by the parent's change of origin when the parent moves or resizes, and that an `NSPanel` hides on deactivation unless told not to.
  - Where an item inserted before the first or after another goes when the list changed meanwhile, and items' IDs (here numbers from 1, the same for the same entry while the program runs).

Drag and drop within an app: dragging selected table rows or outline items,
or anything a view starts with `beginDraggingSessionWithItems:event:source:`
or the older `dragImage:…`, moves to the view under the pointer in any of
the app's windows, which proposes, shows and takes the drop as on a Mac. A
table shows the proposed drop as a ring around a row or a line between
rows. Nothing is drawn under the pointer, and drags don't leave the app. (freemac 1.220, Ferry 0.44.0)

- **Building the nine apps again, not compared with a Mac** (freemac 1.221, Ferry 0.45.0).
  - `UCKeyTranslate`'s characters for dead keys and Option combinations (here no key is a dead key and Option types what the key types without it), and `LMGetKbdType` (here 40).
  - `NSArchiver`'s format: Ferry writes its own property list (`archiverData` begins `bplist`), so archives made on a Mac can't be read and ones made here can't be read on a Mac.
  - Which accents `NSDiacriticInsensitiveSearch` folds (here Latin letters with accents, cedillas and strokes) and which widths `NSWidthInsensitiveSearch` folds (here the fullwidth ASCII forms).
  - The order of an `NSMapTable`'s or `NSHashTable`'s objects when enumerated.
  - The run loop's ordered performs, which run in every mode, and the modes themselves, which change nothing but `currentMode`.
  - When the file manager asks its delegate: here once for the item it was given, not for each item inside a folder.
  - `editedRange` after several edits between `beginEditing` and `endEditing` (here the union of the edits' ranges, moved as later edits change the length before them).
  - The focus ring's width and colour (here a glow 3 points wide in the focus colour), and `NSFocusRingAbove`, which draws the ring below the shape like `NSFocusRingBelow`.
  - The colours of the older system colours (`windowFrameColor`, `controlShadowColor` and the rest), from Ferry's own light palette, and `NSAppKitVersionNumber` (here 2487).
  - A text field as its own field editor: `currentEditor` answers the field, which takes `selectedRange` and `setSelectedRange:`, and `fieldEditor:forObject:` answers nil.
  - `hitTestForEvent:inRect:ofView:` (here content for any point inside, editable text for an editable or selectable text cell, tracking for an enabled button cell).
  - When a shading's function is called: here 256 times when the shading is made, not while it is drawn, so a function whose answers change later draws its first answers.
  - `NSMenuDidBeginTrackingNotification` and `NSMenuDidEndTrackingNotification` for menus that open over a window; a status item's menu, which is the desktop's, posts neither.

- **Modules, Auto Layout, FSEvents, Quick Look and JavaScriptCore, not compared with a Mac** (freemac 1.222, Ferry 0.46.0).
  - Auto Layout's answers when constraints are ambiguous. Ferry keeps each view where and as big as it was, below every constraint, so the frames can differ from a Mac's. It also differs on which of two conflicting constraints of the same priority is left out (here the one added later) and on the wording of the note about it.
  - The layout's timing: here it runs when a window displays after anything changed, and when an app asks. Views that translate their autoresizing mask into constraints are left to autoresizing.
  - The accessibility values views and windows answer of themselves (role, frame, parent, children and title), and everything else an app hasn't set: there's no screen reader, so nothing is posted and no one asks.
  - Which installed face a font descriptor's traits find, and the weight, width and slant traits a font answers (from its face's name).
  - FSEvents' latency and coalescing: here events for the same path within the latency become one, with their flags combined. Event ids count from 1 for each program, not across the system. A stream started in the past gets only the history-done event. Renames come as two events with Renamed set, without the Mac's pairing of their ids. `ItemFinderInfoMod`, `ItemChangeOwner` and `ItemXattrMod` are never set (any attribute change sets `ItemInodeMetaMod`).
  - The Quick Look panel's look (here a 520 by 440 utility panel with a 48-point icon, the name and size over the preview), which files it previews as pictures or text (text is the first 64 KB of a file that reads as UTF-8), and that it shows no generator's previews.
  - `NSRuleEditor`'s look (pop-ups, labels and 22-point − and + buttons in rows 25 points high, nested rows indented 16 points) and its animation, which here doesn't happen.
  - JavaScriptCore's engine and its version are this system's (WebKitGTK's), so messages, `Error` stacks and newer language features follow it. An object wrapped for a script stays alive as long as its context, and a context as long as any of its values. `JSManagedValue` holds its value weakly, kept alive by managed references and an owner (since 1.229). A `BOOL` or `char` a block or method returns reaches the script as a boolean. Blocks and exported methods reach a script as functions; JavaScript functions aren't turned into blocks, as on a Mac.

- **Linking and running the apps, not compared with a Mac** (freemac 1.223, Ferry 0.47.0).
  - What `ferry-ibtool` makes of a xib: the keys and flags of the nib it writes are Ferry's own, read only by Ferry's AppKit. An element it doesn't know is made as a plain view of its class, with no settings, and outlets to objects it didn't make are left out with a warning. Fonts, colours and images are named as the xib names them, and an asset catalogue's images aren't compiled.
  - Apple events reach only the app's own handlers. Scripting Bridge finds only apps Launch Services knows, and answers nil, 0 or an empty list to all of an app's properties and commands, telling its delegate that each event failed.
  - Authorization never grants a right, and nothing runs with privileges. A process activity, a power assertion and sudden termination are kept and listed back to the program, but this system isn't asked to stay awake.
  - `os_log` and `asl` messages go to syslog. `os_log` mirrors them to standard error when `OS_ACTIVITY_DT_MODE` is set, and `asl` to a client's own files. Debug messages are dropped, and the log can't be searched.
  - `NSURLDownload` names a file it may not overwrite by adding "-2" and up before the extension, and can't resume a download. NSWorkspace names a duplicate "name copy", then "name copy 2", and posts its notification after each operation, done or not.
  - `statfs` reports the kind of file system by this system's name for it (ext4, btrfs), and its flags as far as this system's mount options say.
  - A uniform type the table doesn't know gets a dynamic identifier of Ferry's own form, which conforms to public.data.

- **Shortcuts, asset catalogues and KeyCastr, not compared with a Mac** (freemac 1.224, Ferry 0.48.0).
  - Asset catalogues:
    - `ferry-actool` reads only the `mac` and `universal` idioms and the `any` and `dark` appearances.
    - Ferry draws in the light appearance, so an asset's dark variant is used only when it has no other.
    - Image stacks, symbol sets and the other kinds are left out with a note.
    - The app icon's `.icns` holds each size's PNG, and Ferry shows the largest.
  - `frontmostApplication`, when another app is in front, is the app whose window Wayfire has focused. That is a Ferry program found by its process, or another program named by its window's app id. Its name is the app id's last part.
  - `NSXPCConnection` never connects. A proxy's error handler is called on a background queue (at once for a synchronous proxy), then the invalidation handler, once. Each call through the proxy returns zero.
  - launchd's job calls and authorization rights are always refused, with the Mac's error codes. Content rule lists are never compiled, so nothing in a web view is blocked. Markdown isn't read into attributed strings.
  - Bookmarks:
    - A bookmark holds only the file's path, in a property list of Ferry's own.
    - It resolves while the file is at that path.
    - It is never stale.
    - Security scopes always start.
  - Window frames are saved under the Mac's "NSWindow Frame" keys in Ferry's own preferences. A window that can't be resized keeps its size.
  - A nine-part image's edges and middle are stretched, not tiled. Tab stops are kept and read back, but text is drawn with the system's own tab stops.
  - JSON with one comma before a closing bracket or brace is read, as ShortcutRecorder's files need.
  - The input source for each layout is one object for the program's life.

- **MacPass and MacDown, not compared with a Mac** (freemac 1.225, Ferry 0.49.0).
  - Core Image:
    - A `CIImage` is a Core Graphics image with an extent.
    - Of the filters, only the affine transform does anything. The QR code generator gives an empty image, since no QR encoder is written.
    - A `CIDetector` finds nothing.
  - Security:
    - `SecKeyCreateRandomKey` fails with `errSecUnimplemented`, so MacPass doesn't offer Touch ID.
    - `SecAccessControl` keeps its protection and flags and does nothing with them.
  - A context menu opens as Ferry's in-window menu, as a pop-up button's does. `popUpContextMenu:` and `popUpMenuPositioningItem:` return once it closes, as on a Mac.
  - Case mapping:
    - `uppercaseString`, `lowercaseString` and `capitalizedString` use this system's ICU, so one character can become two (`ß` becomes `SS`, `ﬁ` becomes `FI`).
    - `capitalizedString` takes a word to be a run between white space.
  - String transforms: XML hex references, fullwidth to halfwidth and the removal of marks are served. A transform that changes script returns nil, as one a Mac doesn't know does.
  - `ferry-ibtool` and the older xib format:
    - Each object is carried into the nib with the keys it has in the xib.
    - Outlet, action and binding connections are made, and other kinds are named on standard error.
    - A window is shown at load unless its `visibleAtLaunch` is NO.
  - A frame's `javaScriptContext` runs its scripts in the page. What comes back is copied as JSON carries it, so numbers, strings, arrays and plain objects come back, but functions and nodes don't.
  - MacPass's window opens at the size its nib gives, which cuts off its inspector. Its path control is a plain one.

From freemac 1.226 a window's alpha value reaches its window on screen:
a window at alpha 0 stays off screen until its alpha rises, so an app
that fades a window in, as Sequel Pro does, isn't seen before it is
drawn. Setting a view's frame to the frame it already has posts no frame
notification, as on a Mac.

- **Swift and SwiftUI, not compared with a Mac** (freemac 1.227, Ferry 0.51.0).
  - SwiftUI's views are Ferry's AppKit controls:
    - A `Stepper` is a two-part segmented control (minus and plus) beside its label.
    - A `Slider` doesn't show its label.
    - `Image(systemName:)` is a text symbol, where Ferry has one for the name.
    - A `GroupBox` is a lightly shaded box with its title above.
    - A `MenuBarExtra` is a status item with a menu. With the window style, its content opens in a window.
  - Layout:
    - Sizes follow SwiftUI's rules as Ferry has written them, and a window grows to fit its content.
    - A `ScrollView` is at most 400 points tall when nothing else sets its height.
    - Lazy stacks and grids make all their views at once.
    - Shapes, `GeometryReader`, `overlay`, `offset` and animations aren't there yet.
  - Accepted but not acted on yet: gestures (`onTapGesture`, `gesture`), `onHover`, `@FocusState` and `focused`, `contentShape`, and the accessibility labels.
  - Swift code:
    - `@MainActor`, `async` and `Task` don't compile, because Swift's concurrency library isn't built for Ferry. Ferry's SwiftUI works out its views on the main thread.
    - `Date`, `URL`, `Data` and `UserDefaults` are the NS classes under Swift's names, so code that needs them to be values (copying, `==`, `Codable`) doesn't compile.
    - There is no Dispatch overlay, so `DispatchQueue` doesn't compile.

From freemac 1.228 the constraints in an app's xibs reach its nibs, and
a window holds its content's size only at
`NSLayoutPriorityWindowSizeStayPut`: stronger constraints make it grow or
shrink, keeping its top left corner, so Sparkle's prompt opens at the
size of its content, and MacPass's panes fill its window.
Toolbars in xibs are made, with their items, as MacDown's is. Windows are
sent `-update` once after each event, as on a Mac, not on every turn of
the run loop. A pattern colour as a window's background draws its image,
as Flycut's bezel does, and `.icns` files with only JPEG 2000 pictures are
read when OpenJPEG is installed.

From freemac 1.229 every element in the apps' xibs is made as its own
class, with its attributes: text views keep their text, fonts and
colours, matrices their cells, web views their preferences, and fields
their formatters. Under X a window is placed as a Mac places it: where
its xib's initial position puts it on the screen it opens on, centred,
or cascaded for a document, with a titled window's top kept on the
screen, and a move the user makes is saved under the window's autosave
name. Under Wayland the compositor still places windows. A split view
controller shares out its panes once it is in a window, so MacPass's
inspector opens at the width of its nib. A block reaches JavaScript as a
function, and `JSManagedValue` holds its object weakly, so its value is
nil once the collector has taken the object, unless a managed reference
or its owner keeps it.

- **Swift and SwiftUI, not compared with a Mac** (freemac 1.230, Ferry 0.54.0).
  - A popover shown from a menu bar item (TomatoBar's) opens in a borderless window of its own, at the top of the screen under where the item was clicked. It was written before Ferry placed windows itself under X in 1.229 and hasn't been checked with that since; under Wayland the desktop decides where it finally shows.
  - A segmented `Picker` is an `NSSegmentedControl`; other pickers are pop-up buttons.
  - Shapes are drawn with `NSBezierPath`; `GeometryReader` works its content out again when its size changes.
  - An `alert` is an `NSAlert` sheet on its window, with a button for each action; a `sheet` is a window sheet.
  - Swift's concurrency library, Dispatch, Combine and Foundation's value types (`Date`, `Data`, `URL`, `UUID`, `JSONEncoder`) are in, so the "Swift code" limits of 1.227 no longer hold. Still missing: `@Observable` and the Observation module, `NavigationSplitView`, toolbar items, drag and drop in SwiftUI, animations and `offset`.

A popover shown from a menu bar item (TomatoBar's) opens with its arrow at the foot of the menu bar, under where the item was clicked, as on a Mac. Under X the work area may not leave Topline's menu bar out, so Ferry leaves its 24 points out itself (freemac 1.231). Events a popover's views pass back up stop at the popover, as they would at a window. The standard About panel shows the app's icon, name, version, credits and copyright in a small panel of its own. `NSSwitch` is drawn as a pill with a white knob, filled with the accent colour when on. In SwiftUI, plain buttons are their label's views with a transparent button over them, the switch toggle style shows an `NSSwitch`, steppers have arrows, and a segmented picker and a button whose label fills its width stretch across the window.

From freemac 1.232 Itsycal, a menu-bar calendar, runs: its status item
opens the month with today ringed and the days with events marked, and
the agenda under it lists the coming days' events and reminders. Mac apps
read and change the events in Tide's calendar and the reminders in
Nudge's lists through EventKit, once the user has said yes to the alert
that asks for access; the answer is kept for each app. A view
controller's preferred content size and its `viewDidLayout` work as on a
Mac, so views that size themselves after layout show at their size.

From freemac 1.236 every Mac app that has run under Ferry is built
again from its source by a script in `ferry/apps/`, and each was run
again after the layout pass came in. A stack view sizes a view held by
its own width and height constraints to them, as on a Mac, and is as
wide as the widest view in it that has a width of its own, so MacPass's
welcome window shows its icon at 128 points with its title and buttons
under it. A grid view leaves hidden a view the app hid itself when it
shows that view's row, so Itsycal's agenda shows its video-call button
only for an event with a meeting link.

FFmpeg 8.0.1 and 6.1.1 build as Intel Mac libraries and tools with
`ferry/apps/ffmpeg.sh`, for OBS and VLC, and run under Ferry: `ffmpeg` and
`ffprobe` decode H.264, VP9, Theora and VP8 video and AAC, Opus, Vorbis and
MP3 audio to the same frame MD5s as this system's own FFmpeg, encode, mux
and filter, and a test player built against the libraries decodes on four
threads. A plugin host test checks the `dlopen` path big plugin-based apps
take, and libSystem gains `posix_spawn` with its file actions and
attributes, `glob` and `fnmatch` with the Mac's numbers,
`mach_wait_until`, terminal settings in a Mac's `struct termios`, and a
`backtrace` that names every Mac frame.

From freemac 1.234 Mac apps play and record sound. Each output and input
of the desktop's sound server is a Core Audio device under its own name,
the server's defaults are the Mac's default devices, and an app follows
them when they change. An app can set the default devices and their
volume and mute, as the desktop's own sound settings can. With no sound
server, an app sees one device that plays to nowhere and carries on.

OpenGL, Core Video and IOSurface (freemac 1.235, Ferry 0.59.0) are the shared video-output layer for VLC and OBS. OpenGL.framework is CGL on this system's EGL, with every `gl` call passed to its libOpenGL or libGL, opened only when a program draws, so systems without OpenGL still run everything else. A context draws offscreen; its flush reads the frame back and the view or layer it draws into paints it, so `NSOpenGLView`, `NSOpenGLContext` with `setView:` from a thread of the program's own, and `CAOpenGLLayer` show in ordinary windows. Core Video has display links at the display's rate (shared with `CADisplayLink`), pixel buffers and pools on IOSurfaces, attachments and OpenGL texture caches. The copies cost about 5.5 ms of CPU per 1080p frame on llvmpipe.

Auto Layout is about 70 times faster on big windows. Ferry's solver now keeps the work it has done when it tries a constraint in or out, and goes again only over what that changes, so a window with hundreds of views and constraints lays out in a tenth of a second rather than several seconds, with every view where it was.

Screen recording is a permission of its own. The first time a Mac app asks to record the screen (OBS Studio, a screenshot tool), freemac asks "Allow “App” to record this computer's screen?" with the same dialog as for controlling other windows, and keeps the answer in `~/.config/freemac/screen-recording.json`, apart from the window-control answers. Until the user says yes the app gets no pictures of the screen or of other apps' windows. Under X11 the app then reads the screen, other apps' windows and the pointer; on freemac's own Wayfire desktop capture needs the ScreenCast portal, which isn't wired up yet.

Recording the screen now works on freemac's own Wayfire desktop. After freemac's own "Allow “App” to record this computer's screen?" question, the desktop's screen-sharing dialog asks which display or window to share; that choice can be remembered, so the dialog doesn't come back each time the same app records the same thing. OBS Studio and screenshot tools then see the displays and windows as they do under X11, with the pointer drawn as they ask. This has been tried against a stand-in for the desktop's sharing service, not yet on a running freemac desktop.

**What's next.** Freemac 1.219 added the calls a search of the nine apps' source found missing. Running the nine apps again to see where they stop now
that the views every app's nibs use are in (`NSSplitView` and `NSTabView`
came in freemac 1.155, see `appkit_panes`; `NSStatusBar` in 1.157, see
`appkit_statusbar`; `NSTableView` and `NSOutlineView` in 1.159, see
`appkit_tables`; `NSPopUpButton`, `NSSegmentedControl`, `NSSearchField`,
`NSStackView` and `NSToolbar` in 1.164, see `appkit_controls`; the
document classes, `NSAlert` and `NSWorkspace` in 1.167, see
`appkit_documents`; `NSInvocation`, forwarding, `NSJSONSerialization` and
`NSDateFormatter` in (1.170), see `foundation_invocation`,
`foundation_json` and `foundation_dates`; `NSCalendar`, `NSNumberFormatter`,
`NSISO8601DateFormatter` and the components and byte count formatters in
(1.173), see `foundation_calendar`, `foundation_numbers` and
`foundation_iso8601`; editing in tables' cells and autosaving in (1.178),
see `appkit_editing` and `appkit_autosave`; automatic key-value observing,
two-way bindings, `NSObjectController`, `NSSlider` and formatters in
(1.184), see `foundation_kvo_auto`, `appkit_binding_controls` and
`appkit_formatters`; `NSArrayController`, bindings on tables and their
columns, set mutations, collection operators and `NSPredicate` in
(1.188), see `appkit_array_controller` and
`foundation_kvc_collections`; `NSTreeController`, `NSTreeNode`,
`NSIndexPath`, bindings on outline views, per-row column bindings and
`NSDictionaryController` in (1.190), see `appkit_tree_controller`;
controllers loaded from a nib, bindings in view-based tables' cell views
and validation through bindings in (1.191), see `appkit_nib_controllers`
and `appkit_binding_validation`; `NSGradient`, `NSShadow`,
`NSSplitViewController` and `NSTabViewController` in 1.210, see
`appkit_gradients`, `appkit_split_controller` and
`appkit_tab_controller`), then validating pending edits when they
are committed (editors registered with a controller), other calendars,
locales' own number and date data, and document versions.

## The app's own menus in the menu bar (freemac 1.244, Ferry 0.67.0)

A Mac app's main menu (`NSApp.mainMenu`) is shown in freemac's menu bar,
Topline, the way GTK apps' menus are: `appkit/AMainMenuBar.m` publishes it
on the session bus as GIO menu models (`org.gtk.Menus` at
`/org/ferry/menus/appmenu` and `/org/ferry/menus/menubar`, with the actions
as `org.gtk.Actions` at `/org/ferry`), and each window, once GTK has it,
tells the compositor where they are through GDK's gtk_shell1 note, which
Strata keeps and Topline asks for.

- The first menu is the application menu. Services, Hide, Hide Others,
  Show All and Quit are left out, because Topline adds them to every app;
  Topline's Quit activates `app.quit`, which sends `terminate:`.
- Every other menu follows, with separators as sections. Items Topline's own
  menus already have are left out: Minimize, Zoom, Bring All to Front, the
  window list and the tab items in Window, Emoji & Symbols and Start
  Dictation in Edit. A menu with nothing left isn't shown. Topline puts the
  app's remaining Window items in its own Window menu and its Help items
  under Help's search field.
- Each item is the action `app.N`; its key equivalent is shown with it
  (Command as Control, which Strata turns ⌘ into, so Topline draws ⌘),
  while the keys themselves still reach the app's windows as before.
  Shortcuts with Control aren't shown.
- Mac menus are validated as they open, which Topline does itself, so the
  menus are validated every half second while the app is in front, and the
  delegates' `menuNeedsUpdate:` is asked when it comes to the front and
  after an item is chosen. A change in enabled state is sent as that; a
  change in the items (added, renamed, hidden, a tick coming or going)
  sends the menus again.
- Choosing an item validates it again and sends its action through
  `ASendMenuItemAction`, with the notifications a Mac posts.
- Nothing is published for an accessory or background app, outside a
  Wayland session, without a session bus, or with `FERRY_NO_MENU_BAR` set.

Checked by hand in a headless Wayland session with a private bus: the
menus, shortcuts, ticks and dimmed items read as Topline reads them, an item
chosen over the bus runs its action, and `app.quit` ends the app.

## Light and dark (freemac 1.245, Ferry 0.68.0)

A Mac app is in freemac's appearance: `NSApp.effectiveAppearance` is
DarkAqua while `org.gnome.desktop.interface`'s `color-scheme` is
`prefer-dark` (Dials > Appearance > Dark, or Auto after sunset) and Aqua
otherwise. `appkit/AppKitMore.m` reads the key through GSettings when the
app starts and watches it from GLib's main context, which the run loop
turns. `FERRY_APPEARANCE=dark` or `light` sets it instead.

- An app stays light, as on a Mac, when its Info.plist has
  `NSRequiresAquaSystemAppearance` or its program was linked against an SDK
  before 10.14's (its `LC_BUILD_VERSION` or `LC_VERSION_MIN_MACOSX`). An
  appearance the app, a window or a view sets is used for it.
- `NSAppearance.currentAppearance` is the app's unless something set it;
  drawing a view or window with an appearance of its own sets it for that
  drawing.
- The system colours (`NSGraphics.m`) are catalog colours in the System
  list with a light and a dark set of components, read in the appearance
  drawing is in when a component, `CGColor`, `set` or a colour space is
  asked for. `colorWithName:dynamicProvider:` asks the provider once for
  light and once for dark. `colorWithAlphaComponent:` on one keeps both.
- When it changes: KVO on `effectiveAppearance` (the app and its windows),
  `viewDidChangeEffectiveAppearance` and a redraw for every view,
  `NSSystemColorsDidChangeNotification`,
  `AppleInterfaceThemeChangedNotification` to the app's own observers of
  the distributed centre, and `AppleInterfaceStyle` (Dark, or not there) in
  the defaults' new global domain, which follows the desktop whatever the
  app chose.

Checked by `appkit_appearance`, and by hand with a private session bus and
dconf: a running app hears both changes and its colours follow.

## Known limits (for every milestone)

- **Apple silicon (arm64)-only apps** would need a CPU translator. Ferry runs
  x86-64 programs and the x86-64 slice of universal ones.
- **Mac App Store apps** are encrypted (FairPlay) and won't run.
- **Large frameworks** were out of scope until M1 to M7 were solid. Since then Ferry has its own Metal, SwiftUI and parts of AVFoundation, each still missing pieces. WebKit is in, drawn by this system's WebKitGTK (from Ferry 0.40.0).
- **Swift apps** run: Ferry serves Swift's runtime (from Ferry 0.51.0, freemac 1.227). It was missing from the downloadable freemac image from 1.261 until 1.316, so in that time Swift apps only worked in tests; 1.316 is the first download with it (see "Swift's runtime in the download").

## Plan for M2 onwards (sketch)

Foundation and AppKit are big, and writing them in C would be painful. The
plan is to write them in Objective-C, compiled with `ferry-cc` into Mach-O
dylibs (`Foundation.framework/Foundation` and so on, our own code) that
Ferry's loader loads like a Mac library, running on the M1 runtime. That
needs the loader to learn dylibs (`MH_DYLIB`, export tries, dependent
libraries), which is the first task of M2. Drawing (M3) and windows (M4)
then call into Linux libraries (Cairo, Pango, Wayland/GTK) through a small
bridge in the `ferry` binary.

## Log

- 2026-11-20: read Ferry, `make check` 10/10 green, wrote this plan, started M1.
- 2026-11-20: M1 done: Objective-C runtime and blocks, `make check` 18/18.
- 2026-11-20: M1 merged (#25). M2 done: dylib loading, Foundation and CoreFoundation basics, `make check` 31/31.
- 2026-11-20: M2 merged (#28). M3 done: Core Graphics and Core Text on Cairo, Pango and HarfBuzz, NSAttributedString, `make check` 38/38.
- 2026-11-20: M3 merged (#33). M4 done: AppKit on GTK 3 (Wayland or X11), windows, views, events, controls, `make check` 41/41.
- 2026-11-20: M4 merged (#35). M5 done: keyed archives, nib loading, `NSApplicationMain` with a main nib, `make check` 43/43.
- 2026-11-22: M5 merged (#37). M6 done: real apps tried (docs/ferry-compat.md), NIBArchive nibs, missing frameworks tolerated, Grand Central Dispatch, pre-10.6 libraries, `make check` 48/48.
- 2026-11-23: M6 merged (#136). M7 done: NSImage, catchable exceptions, window and view controllers, clipboard, Open/Save panels, drag and drop, dock icons, backing scale; Flycut's crash fixed, `make check` 60/60.
- 2026-11-23: M7 merged (#171). More apps and installers: Ferry's Installer (.pkg, .dmg), scroll and text views, key-value observing, ICU, Carbon and Accessibility answers; ShiftIt runs into its event loop; MacPorts, XQuartz and Sequel Pro install, `make check` 67/67.
- 2026-11-24: Ferry 0.14.0 (freemac 1.170): `NSInvocation`, `NSMethodSignature`, `NSProxy` and message forwarding, `prepareWithInvocationTarget:`, `NSJSONSerialization`, `NSTimeZone`, `NSLocale` and `NSDateFormatter`, `make check` 74/74.
- 2026-11-24: Ferry 0.15.0 (freemac 1.173): `NSCalendar` (Gregorian and ISO 8601), `NSDateComponents`, `NSNumberFormatter`, `NSByteCountFormatter`, `NSISO8601DateFormatter`, `NSDateComponentsFormatter`, relative date formatting, locales' currencies, `make check` 77/77.
- 2026-11-24: Ferry 0.16.0 (freemac 1.178): editing text cells in place in table and outline views (double click, Return, Tab and Shift-Tab, Escape, `editColumn:row:withEvent:select:`, the data source's and delegate's calls, the text field's action), `NSDocument` autosaving in place with its timer, Revert To > Last Saved Version and closing without asking, `make check` 79/79.
- 2026-11-24: Ferry 0.17.0 (freemac 1.184): automatic key-value observing through a hidden `NSKVONotifying_` subclass, dependent keys, the observing options and `mutableArrayValueForKey:`'s change kinds; two-way bindings on text fields, buttons, pop-up buttons and the new `NSSlider` (with the null placeholder, `NSNegateBoolean`, `NSIsNil`, `NSIsNotNil` and `NSContinuouslyUpdatesValue`), `NSObjectController`, `NSUserDefaultsController`'s `values.*` and binding connectors in nibs; formatters on controls, cells and table cells being edited, `make check` 82/82.
- 2026-11-24: Ferry 0.18.0 (freemac 1.188): `NSArrayController` (content and `contentArray`/`contentSet` bindings, `arrangedObjects` sorted and filtered, the selection with `NSMultipleValuesMarker`, adding, inserting and removing, the selection options, automatic rearranging, observing `arrangedObjects.key`); table columns bound to `arrangedObjects.key` with the table's `content`, `selectionIndexes` and `sortDescriptors` bindings, edited cells written back and column titles sorting through the controller; `mutableSetValueForKey:` and the set mutation kinds, the collection operators in key paths, removing an observer that isn't registered raising, and an `NSPredicate` subset, `make check` 84/84.
- 2026-11-24: Ferry 0.19.0 (freemac 1.190): `NSTreeController` (children, count and leaf key paths, `arrangedObjects` as a tree of `NSTreeNode`s, `selectionIndexPaths` and `selectedObjects`, sorting, inserting, removing and moving at index paths, `add:`, `insert:`, `addChild:`, `insertChild:` and `remove:`), `NSTreeNode` and `NSIndexPath`; outline views bound to a tree controller (`content`, `selectionIndexPaths`, `sortDescriptors` and columns bound to `arrangedObjects.key`, edited cells written back); per-row `editable` and `enabled` column bindings, and no write back when the controller isn't editable; `NSDictionaryController`, `make check` 85/85.
- 2026-11-24: Ferry 0.20.0 (freemac 1.191): `NSArrayController`, `NSTreeController`, `NSObjectController` and `NSDictionaryController` loaded from keyed nib archives with their settings and the binding connectors that join them, so a nib that binds a table or an outline to a controller works with no code; view-based tables and outlines from a nib making their cell views from the table's prototypes, with controls in a cell view bound to `objectValue.key` both ways; `NSValidatesImmediately` (`validateValue:forKeyPath:error:` and `validate<Key>:error:` before a bound value is written, a refused value presented and the control put back), `NSRaisesForNotApplicableKeys`, `NSConditionallySetsEnabled` and `...Editable` on controls, `NSAllowsEditingMultipleValuesSelection`, `NSDeletesObjectsOnRemove`, `NSSelectsAllWhenSettingContent` and `NSHandlesContentAsCompoundValue`, `make check` 87/87.
- 2026-11-24: Ferry 0.21.0 (freemac 1.194): `NSTask`, `NSPipe` and `NSFileHandle`, `NSRegularExpression` on ICU, `NSScanner`, `NSXMLParser` on libxml2, `NSOperationQueue` and its operations, the locks, `NSCache` and `NSProgress`; ICU and libxml2 reached through a new core call, `ferry_twin_symbol`, only when first used; the desktop's notice for an app Ferry can't run now says "Ferry can't run this app yet" and keeps the app's output in `~/.cache/freemac/ferry/<app>.log` (1.193), `make check` 93/93.
- 2026-11-24: Ferry 0.22.0 (freemac 1.195): `NSStepper`, `NSLevelIndicator`, `NSColorWell` with a basic `NSColorPanel`, `NSDatePicker` (text with a stepper, or a calendar and a clock), `NSComboBox`, `NSPopover` (and view controllers presented as popovers), `NSPathControl`, `NSSound` (through `pw-play`, `paplay` or `aplay`) and `NSTokenField`, each with its cell and read from nibs, `make check` 94/94.
- 2026-11-24: Ferry 0.23.0 (freemac 1.196): loading http and https URLs through this system's libcurl, opened only when a program first loads one: `NSURLSession` (data, upload and download tasks, handlers and delegates, a serial operation queue of its own when none is given), `NSURLConnection`, `NSURLRequest`, `NSHTTPURLResponse`, `NSURLErrorDomain` and `NSData`'s and `NSString`'s `...ContentsOfURL:` for web addresses; a new core call, `ferry_network_symbol`, `make check` 97/97.
- 2026-11-24: Ferry 0.24.0 (freemac 1.197): `NSXMLDocument`, `NSXMLNode`, `NSXMLElement`, `NSXMLDTD` and `NSXMLDTDNode` on libxml2 (a tree of objects that can be walked, changed, searched with XPath and written out again, pretty printed or canonical); `dataUsingEncoding:` with ASCII and ISO Latin 1 converting for real, and `dataUsingEncoding:allowLossyConversion:`, `make check` 98/98.
- 2026-11-24: Ferry 0.25.0 (freemac 1.198): QuartzCore.framework with Core Animation basics (layers, shape, gradient and text layers, transactions, implicit and explicit animations, springs and groups), layer-backed and layer-hosting NSViews, NSAnimationContext and the views' animator, `make check` 101/101.
- 2026-11-24: Ferry 0.26.0 (freemac 1.199): redirects decided by the delegate, HTTP Basic and Digest authentication, server trust, `NSHTTPCookieStorage` saved to disk, `NSURLCache` in memory and on disk, and `data:` URLs, `make check` 107/107.
- 2026-11-24: Ferry 0.27.0 (freemac 1.200): Security.framework (keychain passwords, code-signing answers, certificate trust), CommonCrypto (digests, HMAC, PBKDF2, AES), and one macOS version (14.7) everywhere an app asks, `make check` 117/117.
- 2026-11-24: Ferry 0.28.0 (freemac 1.201): `sysctl`, `dlopen`/`dlsym` and loading code after start-up, `@available` checks, `getattrlist`, the Mach host and task statistics, and NSBundle plug-ins that really load, `make check` 121/121.
- 2026-11-24: Ferry 0.29.0 (freemac 1.202): real threads: NSThread, per-thread run loops and autorelease pools, real locks and `@synchronized`, pthreads, libdispatch on a worker pool, concurrent NSOperationQueue, a thread-safe runtime, and URL loading on a network thread of its own, `make check` 125/125.
- 2026-11-24: Ferry 0.30.0 (freemac 1.203): C++ and Objective-C++ programs on this system's LLVM libc++ and libc++abi, loaded only when a program needs them: the standard library, exceptions across images and mixed with Objective-C's, and C++ threads on a Mac's layouts, `make check` 131/131.
- 2026-11-24: Ferry 0.31.0 (freemac 1.204): Mac thread-local variables (`__thread`, `_Thread_local`, C++ `thread_local`) through Ferry's own `_tlv_bootstrap` and `_tlv_atexit`, per thread and per image, in libraries opened with `dlopen` too, with destructors at thread exit, `make check` 138/138.
- 2026-11-24: Ferry 0.32.0 (freemac 1.205): BSD sockets with the Mac's layouts, kqueue and kevent on epoll, dispatch read, write, signal and process sources, CFSocket and run loop sources, CFStream and NSStream with TLS checked by SecTrust, and NSNetService's TXT records (no Bonjour yet), `make check` 144/144.
- 2026-11-24: Ferry 0.33.0 (freemac 1.206): printing (NSPrintInfo, NSPrintOperation, pagination, PDF output, GTK's print and page setup dialogs), NSDocument's Print… and Page Setup…, and NSFontManager with the font panel (Bold and Italic in text views), `make check` 151/151.
- 2026-11-24: Ferry 0.34.0 (freemac 1.207): UNUserNotificationCenter and NSUserNotificationCenter through the freedesktop notification server, with actions, replies and delegates; NSDockTile badges, attention requests and the Dock menu through LauncherEntry, `make check` 157/157.
- 2026-11-24: freemac 1.208 (Ferry 0.34.0): freemac's Dock shows badge labels that aren't numbers as words and the app's `applicationDockMenu:` in its right-click menu, below its windows; `make check` 157/157.
- 2026-11-24: Ferry 0.35.0 (freemac 1.209): Core Data, with models built in code or read from their Xcode source, managed objects, main-queue, private-queue and child contexts with undo and merging, fetch requests, the fetched results controller, SQLite, binary and in-memory stores with lightweight migration and batch requests, and NSArrayController in entity mode, `make check` 168/168.
- 2026-11-24: Ferry 0.36.0 (freemac 1.210): `NSGradient` and `NSShadow` (kept, not yet drawn), `NSSplitViewController` with `NSSplitViewItem` sidebars and inspectors, and `NSTabViewController` with a segmented control or the window's toolbar, which MacPass's windows are built on, `make check` 172/172.
- 2026-11-24: Ferry 0.37.0 (freemac 1.211): `NSExpression` and `NSComparisonPredicate` as public classes, with every documented form, the built-in functions, `MATCHES` and substitution variables; `NSDecimalNumber` and the `NSDecimal` functions in base 10; and in Core Data, exact decimal attributes, expression descriptions with aggregates, `propertiesToGroupBy` and `havingPredicate`, `make check` 175/175.
- 2026-11-24: Ferry 0.38.0 (freemac 1.212): `NSCollectionView` of both kinds, with the flow and grid layouts, selection, batch updates and prototypes copied from nibs, and `NSRulerView` and `NSRulerMarker` on scroll views, `make check` 179/179.
- 2026-11-24: Ferry 0.39.0 (freemac 1.213): `NSTrackingArea`, tracking and cursor rectangles and `NSCursor`; shadows drawn by Core Graphics, so `NSShadow` and the shadow text attribute show; `NSAnimation` and `NSViewAnimation`; `NSDistributedNotificationCenter` between Ferry programs on the session bus; `NSRunningApplication`; `NSMutableCharacterSet` and percent encoding; `NSTextAttachment`; and `NSAppleScript`, which runs nothing, `make check` 190/190.
- 2026-11-24: Ferry 0.40.0 (freemac 1.214): `WebKit.framework` on this system's WebKitGTK, loaded on first use: `WKWebView` with its configuration, data stores, scripts, message handlers, navigation and UI delegates and snapshots, and the older `WebView` with `WebFrame`, `WebDataSource` and `WebScriptObject`, placed over their views in AppKit's windows, `make check` 200/200.
- 2026-11-24: Ferry 0.41.0 (freemac 1.215): global hotkeys through Strata (`RegisterEventHotKey`, Carbon event handlers, global and local key monitors), enough of the Accessibility API for window managers to move and resize other apps' windows through Wayfire's IPC once the user allows them, and `NSScreen` from Wayfire's outputs, `make check` 204/204.
- 2026-11-24: Ferry 0.42.0 (freemac 1.217): the older `WebView`'s `WebFrameView` and document view with scrolling, over forty DOM classes kept in step with the page, subframes and their loads, the resource load delegate, user style sheets and new windows through the policy delegate, `make check` 206/206.
- 2026-11-25: Ferry 0.43.0 (freemac 1.219): what the nine apps call next: child windows and panels that hide with their app, login items as autostart entries (`LSSharedFileList`, `SMLoginItemSetEnabled`), directory enumerators, resource values, the trash and `NSFileCoordinator`, some seventy-five string encodings, text by line, word and sentence, Core Foundation collections with callbacks, `NSAssert` and `NSAffineTransform`, the older `WebView` no longer loses its page reports on a busy computer, `make check` 219/219.
- 2026-11-25: Ferry 0.44.0 (freemac 1.220): Quartz Window Services and posted keys behind Control Other Windows, table and outline drag and drop within the app, `CFSet` and `CFBag` with callbacks, `NSDocument` as a file presenter, and a window controller's window no longer released twice, `make check` 223/223.
- 2026-11-25: Ferry 0.45.0 (freemac 1.221): the nine apps' source compiled against Ferry's SDK and what stopped it added: the headers and BSD names every app includes first, keyboard layouts, file references, `NSArchiver` and coding without keys, `NSMapTable` and its kin, shadings, `NSScriptCommand`, and Foundation's and AppKit's older and smaller names, 418 of the apps' 637 files compiling, `make check` 231/231.
- 2026-11-25: Ferry 0.46.0 (freemac 1.222): `@import` modules; Auto Layout with a solver; the accessibility names and methods; `NSFontDescriptor`; FSEvents on inotify; Quick Look's panel and previews with `Quartz/Quartz.h`; `NSRuleEditor`; and JavaScriptCore's C and Objective-C APIs on this system's JavaScriptCore, 383 of the apps' 608 files compiling (369 before, counted the same way), `make check` 244/244.
- 2026-11-25: Ferry 0.47.0 (freemac 1.223): Flycut, Spectacle and ShiftIt link and run, with their status items, menus and windows; `ferry-ibtool` compiles document-format xibs; Apple events, Launch Services, CloudKit with no account, Scripting Bridge, uniform type identifiers, authorization, signature checks with Security transforms and what Sparkle calls; kqueue's vnode filter and `O_EVTONLY`; Foundation brings in Core Services; 428 of the apps' 627 files compiling (395 before, counted the same way), `make check` 256/256.
- 2026-11-25: Ferry 0.48.0 (freemac 1.224): global shortcuts answered (Spectacle's 18 move and size the focused window, Flycut's opens its bezel); `ferry-actool` compiles asset catalogues, so Spectacle's status item shows its picture; KeyCastr links and runs with ShortcutRecorder, Sparkle 2 and its plug-ins; CoreFoundation's notification centers, `NSXPCConnection` that never connects, bookmarks, `renamex_np`, `O_NOFOLLOW_ANY`, tab stops, three- and nine-part images and the rest of what they call; MacDown's hoedown, LibYAML and GBCli built as frameworks; 445 of the apps' 627 files compiling (435 before, counted the same way), `make check` 260/260.
- 2026-11-25: Ferry 0.49.0 (freemac 1.225): MacPass links and runs with KissXML, TransformerKit, KeePassKit, HNHUi and Sparkle built from their source, and opens, unlocks and shows a KeePass database; MacDown links and runs with its nine libraries, renders Markdown in its preview and opens its preferences; `ferry-ibtool` reads the older xib format; nib class swappers hand their place over; `NSGridView`, a small Core Image, key-value coding through indexed accessors, `NSURLComponents`, Apple event descriptors, string transforms, full case mapping, `UTType`, Security transforms' encoders, DOM ranges and a frame's JavaScriptCore context; 543 of the apps' 627 files compiling (496 before, counted the same way, with MacPass's dependencies checked out), `make check` 262/262.
- 2026-11-25: Ferry 0.50.0 (freemac 1.226): Sequel Pro links and runs, with SPMySQL built against MariaDB Connector/C built from its source, and shows its connection window, whose Connect reaches the client library; `NSColorList`, `NSMatrix`, `NSSpellChecker`, `NSPICTImageRep`, the rest of `NSCell`, a window's alpha shown, `NSCalendarDate`, `NSConnection` within one program, CFXML's entities, the DriverServices clock, the older keychain calls, the web view's history, thread cancellation and libbz2 on Mac files; 582 of the apps' 627 files compiling (543 before, counted the same way), `make check` 266/266.
- 2026-11-25: Ferry 0.51.0 (freemac 1.227): Swift programs run. Swift's runtime and standard library (swift-6.1.3-RELEASE) are built for a Mac by `swift/build-runtime.sh` and served by Ferry. `sdk/ferry-swiftc` builds Swift with the SDK's module map and API notes, with bridging headers and generated `-Swift.h` headers. There are overlays for ObjectiveC, CoreGraphics and Foundation, and a first SwiftUI of Ferry's own, drawn with AppKit (stacks, grids, lists, forms, the controls, state, observable objects, windows, settings, menu bar extras, `NSHostingView` and `NSViewRepresentable`). Objective-C and Swift call each other in one program. TomatoBar, Spaceman, Maccy, Ice and the Swift in Gas Mask and Hex Fiend were surveyed; none links yet. `make check` 270/270, with eight Swift tests that skip without a toolchain.
- 2026-11-25: Ferry 0.52.0 (freemac 1.228): the seven apps' windows laid out and drawn as on a Mac: a xib's constraints and toolbars in compiled nibs, a window's size giving way to its content's constraints, stack and split views with constraints, `-update` once after each event, pattern backgrounds, the help button, `displayedWhenStopped` read the right way and JPEG 2000 icons through OpenJPEG; MacPass's panes fill its window, MacDown shows its toolbar, KeyCastr its Sparkle window at its content's size and its icon, Flycut its bezel, `make check` 267/267.
- 2026-11-2X: Ferry 0.53.0 (freemac 1.229): every element in the seven apps' xibs made as its own class, with its attributes (text and web views, matrices, level indicators, date pickers, path controls, collection views, rule editors, Quartz Composer views, formatters, 136 elements in all); windows placed under X as on a Mac, by a xib's initial position, centred or cascaded, with moves saved under the autosave name; MacPass's inspector at the width of its nib; alerts kept on the screen; blocks as JavaScript functions and a weak `JSManagedValue`; `webkit_dom` waits for its title change; `make check` 277/277.
- 2026-11-25: Ferry 0.54.0 (freemac 1.230): TomatoBar links and runs, with SwiftState, LaunchAtLogin and KeyboardShortcuts built from their source; its menu bar item opens its popover, and Start starts its timer. Swift gets Dispatch, the concurrency library (`async`, `Task`, `@MainActor`), Combine, Foundation's value types with `JSONEncoder`, an AppKit overlay with AppKit's nested names, run loop observers, `SMAppService`, `Logger` and `AVAudioPlayer`. SwiftUI gets shapes, overlays and backgrounds by alignment, `GeometryReader`, alerts, sheets, segmented pickers and `task`. A menu bar item's popover opens in a window of its own. Hex Fiend's Swift compiles. `make check` 284/284, the Swift tests among them.
- 2026-11-2X: Ferry 0.55.0 (freemac 1.231): TomatoBar is built by a recipe in the repo (`ferry/apps/tomatobar.sh`, with `apps/recipe.sh` for others), from its source and its three packages at pinned commits; its popover opens under its menu bar item, with a wide default Start button, a segmented picker, steppers with arrows, switches and plain About and Quit rows; About shows the standard About panel; its end-of-interval notification and its sounds work; a click on a label in a popover no longer loops; `NSSwitch`, SwiftUI's plain button style, keyboard shortcuts, `controlSize` and the switch toggle style; `make check` 288/288, the Swift tests among them.
- 2026-11-25: Ferry 0.56.0 (freemac 1.232): Itsycal, the ninth app, links and runs, with MASShortcut and Sparkle built from source; its window shows the month with today ringed and events marked and the agenda of the coming days; EventKit on Tide's calendar and Nudge's reminders files, with access asked per app; a layout pass before a window draws with `viewWillLayout` and `viewDidLayout`, `preferredContentSize` as constraints, a safe-area guide following its insets, and the solver letting go of a zero size against a weaker wish; `NSPredicateEditor`; Core Audio's default devices through AudioToolbox; Gas Mask stopped at its Growl framework; `make check` 291/291.
- 2026-11-25: Ferry 0.57.0 (freemac 1.233): FFmpeg 8.0.1 (for OBS) and 6.1.1 (for VLC) built as Mac dylibs and tools by `ferry/apps/ffmpeg.sh`, with `fetch_release` in `apps/recipe.sh`; `ffmpeg` and `ffprobe` under Ferry decode the H.264, VP9, Theora and VP8 test clips to the same frame MD5s as a Linux FFmpeg; `posix_spawn` and `posix_spawnp` with file actions and attributes, Mac children through Ferry; `glob`, `fnmatch` and `mach_wait_until`; `backtrace` through Mac code's frames, each named; `tcgetattr`, `tcsetattr` and the rest of termios in the Mac's layout, and `posix_openpt`; `getrusage` in the Mac's units; a plugin host test (`plugins`), `libsystem_media`, `libsystem_backtrace`, `libsystem_termios`, and `ffmpeg_decode` when `FERRY_FFMPEG` is set; `make check` 295/295, 296/296 with `FERRY_FFMPEG`.
- 2026-11-25: Ferry 0.58.0 (freemac 1.234): Mac apps play and record sound: Core Audio's HAL on the sound server through libpulse, with each sink and source a device, devices that come and go, default devices, volume and mute, IO procs and listeners, and a null device when there is no server; Audio Toolbox's HALOutput and DefaultOutput units (render callbacks, input through `AudioUnitRender`), audio queues for output and input, PCM audio converters and channel layouts, the calls VLC's sound out and OBS's audio capture use; five new tests.
- 2026-11-25: Ferry 0.59.0 (freemac 1.235): OpenGL, Core Video and IOSurface for VLC's and OBS's video output: CGL on this system's EGL with legacy, 3.2 and 4.1 core profiles, `NSOpenGLPixelFormat`, `NSOpenGLContext` and `NSOpenGLView`, `CAOpenGLLayer` drawn from any thread and asynchronously, `CVDisplayLink` at the display's rate, `CVPixelBuffer` and its pool on IOSurfaces with 420v, 420f, y420 and BGRA among the formats, attachments, OpenGL texture caches and `CGLTexImageIOSurface2D`; drawing is read back and painted into the window; `make check` 308/308.
- 2026-11-25: Ferry 0.60.0 (freemac 1.236): every Mac app that has run under Ferry rebuilt by a recipe in `ferry/apps/` (Flycut, Spectacle, ShiftIt, KeyCastr, MacPass, MacDown, Itsycal and TomatoBar; Sequel Pro's still to come), the Objective-C ones from their Xcode projects by Ferry's own `apps/xcode.py`, with Sparkle 1 and 2 built from source; each run again after 1.232's layout pass, with screenshots in `docs/screenshots/ferry-apps/`; a stack view's views held to their own size constraints and its width across from its widest view (MacPass's welcome window); a grid view leaving hidden the views an app hid (Itsycal's video-call button); `appkit_polish` and `appkit_newer_apps` extended.
- 2026-11-25: Ferry 0.61.0 (freemac 1.237): a faster Auto Layout solver, sparse and forward-only, going again only over the rows an inequality's change reaches, with stack views' fitting sizes worked out once a layout; a 245-view window lays out in 0.1 s (7.2 s before), its biggest solve in 7.5 ms (1.95 s before), every frame the same; `appkit_layout_bench`; `make check` 311/311.
- 2026-11-26: Ferry 0.62.0 (freemac 1.238): Mac apps record the screen, for OBS Studio's mac-capture plugin: ScreenCaptureKit (shareable content, content filters for a display, a window or some apps, streams in 'BGRA', 'l10r', '420v' and '420f' as Core Media sample buffers on IOSurfaces with their frame info, configuration and filter changes while running, the computer's sound from the sound server's monitor, single pictures), Core Media sample buffers, format descriptions and block buffers, CGDisplayStream and display modes, and the window list with other apps' windows and pictures, all read from the X server with MIT-SHM, XComposite and XFixes and asked of the user once as a screen-recording permission; Wayland's ScreenCast portal still to come; VLC's Preferences window opens and its subtitles show, with iconv and stand-in fonts; Qt 6 windows draw on screen and a bare-name dlopen goes through @rpath, so OBS 33 starts as far as OpenGL; three new capture tests and appkit_qt_layers; `make check` 330/330 (libcurl skipped without its headers).
- 2026-11-26: Ferry 0.63.0 (freemac 1.239): OBS Studio 33 opens its main window with its preview at 30 frames a second; search paths answer the local and system domains (`/Applications`, `/usr/local/share`, `/var/cache`, `/usr/share`) after the user's own; `make check` 330/330.
- 2026-11-26: Ferry 0.64.0 (freemac 1.240): screen capture on Wayland, freemac's Wayfire desktop included: the xdg-desktop-portal ScreenCast portal (a session per stream, the portal's dialog, monitors and windows, the pointer as metadata or drawn in, restore tokens kept per app) and the PipeWire stream it opens, read in shared memory in BGRx, BGRA, RGBx or RGBA into the same IOSurface frames as under X11; displays and windows from Wayfire's IPC, or wl_output elsewhere; the portal chosen when Wayland's portal answers, X11 otherwise; one new test with a private PipeWire and a fake portal.
- 2026-11-26: Ferry 0.65.0 (freemac 1.241): Ferry is on the freemac ISO and in Software Update, with libc++, 7-Zip and libcurl; buttons made in code draw through their cells (OBS's Qt 6 Mac style); OBS records the screen and its sound in Ferry's test setup.
- 2026-11-26: Ferry 0.66.0 (freemac 1.242): NSString upper, lower and capitalized case in a given locale, through ICU (OBS Studio 33 asks at startup); OBS finishes its tour and records the microphone in Ferry's test setup.
- 2026-11-26: Ferry 0.67.0 (freemac 1.244): a Mac app's main menu is in freemac's menu bar, published as GTK menus on the session bus, validated while the app is in front; its Window and Help items join Topline's own.
- 2026-11-26: Ferry 0.68.0 (freemac 1.245): Mac apps follow freemac's light and dark mode, live; the system colours have dark values and are drawn in the appearance drawing is in; `make check` 340/340.

## Qt's pop-up menus and lists (freemac 1.246, Ferry 0.69.0)

What OBS Studio 33's Qt asks of a Mac for its menus and drop-down lists,
checked by opening OBS from its download in a fresh account, adding a
macOS Screen Capture source, picking the display and recording.

- A window whose `canBecomeKeyWindow` is NO (Qt's pop-up menus and
  tooltips are such panels) is made with GTK's accept-focus and
  focus-on-map off and skip-taskbar and skip-pager on, and with the
  pop-up-menu type hint at `NSPopUpMenuWindowLevel` and above. Qt closes
  every pop-up when its key window resigns, so the key window resigns a
  turn after GTK's focus-out, and not at all when focus is in one of the
  app's keyless windows or came back.
- A window has a title bar only when its style mask has
  `NSWindowStyleMaskTitled`; a borderless panel or a pop-up has none.
- `-[NSPopUpButtonCell performClickWithFrame:inView:]` opens the menu and
  returns only once it has closed, the chosen item selected and its action
  sent, as on a Mac. Qt's non-editable `QComboBox` opens its native list
  with a cell of its own this way and reads the choice straight after.
  `attachPopUpWithFrame:inView:` and a pop-up button's own click still
  open the menu without waiting.
- `-[NSNumber pointerValue]` gives the number's value, as a Mac's does;
  OBS reads `NSScreenNumber` this way.
- The waits for a pop-up menu wake every tenth of a second, so a menu
  closed by a timer or a notification ends them without another event.

`tests/appkit/qt_popups.m` checks the cell's wait with a menu chosen from
and one closed, a keyless window never becoming key, and a number's
pointer value.

A titled window, as it is first put on screen, is kept with its title
bar on screen, as a Mac constrains it (freemac 1.247, Ferry 0.70.0): one
whose top is above the screen's visible top comes down, and a resizable
one taller than the screen's visible part is made that tall (no less
than its minimum size); a fixed-size window keeps its size. Sheets,
child windows and full-screen windows are left where they are. OBS
asks for a 960-point main window the first time it opens on a
900-point screen. The same test checks a tall resizable window and a
fixed-size one.

## A Mac's Fonts folders (freemac 1.248, Ferry 0.71.0)

A Mac keeps fonts flat in the Fonts folder of each Library, and programs
list such a folder and open each file in it with FreeType: OBS Studio's
Text (FreeType 2) source does, with the Library folders
`NSSearchPathForDirectoriesInDomains` gives. This system keeps fonts in
folders of their own under `~/.local/share/fonts` (and `~/.fonts`),
`/usr/local/share/fonts` and `/usr/share/fonts`.

- Each domain's Fonts folder, `<Library>/Fonts` for the Library folder
  Ferry gives (`~/.local/share`, `/usr/local/share`, `/usr/share`) and
  the Mac's own `~/Library/Fonts`, `/Library/Fonts` and
  `/System/Library/Fonts`, is a folder of links to every font file in that
  domain's fonts folder and the folders in it, named as the file is
  (`.ttf`, `.otf`, `.ttc`, `.otc`, `.pfb`, `.pfa`, `.dfont`, `.woff`,
  `.woff2`); of two files with one name, the first in name order.
- Ferry keeps the links in `~/.cache/freemac/ferry/Fonts`, made aside and
  moved in whole the first time a program looks in a Fonts folder, and
  made again when the fonts there changed. `open`, `openat`, `fopen`,
  `stat`, `lstat`, `fstatat`, `access` and `opendir` take a path into a
  Fonts folder there; `lstat` follows the link, so a font is a file to the
  program, as on a Mac. A real Fonts folder is left as it is.
- OBS's default Text font is Helvetica, which isn't here; a font picked
  with its Select font window is used.

`tests/foundation/mac_fonts.m` lists, opens, stats and reads fonts in a
test's own fonts folder through the Library's Fonts folder and
`~/Library/Fonts`.

## Alignment rects in Auto Layout (freemac 1.250, Ferry 0.73.0)

A Mac's Auto Layout places a view's alignment rect, its frame less its
`alignmentRectInsets`, and a nib's constraints are written against them:
Interface Builder spaces push buttons by their bezels, not by the taller
frames they are drawn in.

- The solver's unknowns for a view are its alignment rect. Where a view
  is now, its intrinsic size and the frame it is given all go through its
  insets: the frame set is the one round the alignment rect solved for.
  Only a view with no subviews of its own is taken by its alignment rect,
  so that what is inside a view is placed against its frame.
- A regular rounded push button (bordered, not image-only, not a check box
  or radio button) has insets of 5 points at the top and bottom and 6 at
  the sides, its 22-point bezel inside a 32-point frame, as Ferry draws
  it. Other controls have none yet.
- `intrinsicContentSize` is the alignment rect's size, as on a Mac, for an
  app's own class. Ferry's own `NSButton` gives the frame it wants (as
  `sizeToFit`, stack views, grid views and alerts use it), so the solver
  takes off its insets.

`tests/appkit/alignment_rects.m` checks a button spaced 8 points below a
label and two buttons 12 points apart by their bezels, with 32-point
frames, and an app's own view with insets.

## Rules of one priority (freemac 1.251, Ferry 0.74.0)

Ferry's solver holds inequalities one at a time while the answer breaks
them. Among the broken ones at the highest priority any has, it now takes
the one broken furthest, the first in order on a tie, rather than simply
the first. A Mac's solver keeps the total error down, so a rule broken far
is the one it keeps; taking the first could leave a big one broken that the
rounds which let rules go cannot get back. `tests/appkit/equal_priority.m`
checks minimum widths of 50 and 100 in either order, the same with a
maximum of 90, and sliders each as tall as the first.

## An accessory view in Open and Save panels (freemac 1.252, Ferry 0.75.0)

Ferry's Open and Save panels are the system's file chooser, GTK's or the
desktop's own through its portal, which can't hold an app's view. So an
accessory view is offered as the chooser's choices instead:

- each enabled, visible pop-up menu that isn't a pull-down list, with the
  items that can be chosen (no separators, disabled or hidden items),
  named by the label on its left on the same line, its colon dropped, or
  "Format" when there is no label and only one menu;
- each enabled, visible check box, named by its title.

When the chooser closes with a file, every choice that changed goes back
into its control as a click would: the item is chosen or the box ticked,
the control's bindings are told and its action is sent. Only then is the
file checked and taken, so a Format menu's action that sets
`allowedFileTypes` decides the extension: a name with an extension of a
type allowed when the panel opened gets the new type's in its place. Other
controls in an accessory view (text fields, radio groups, sliders) aren't
offered. With no display, `FERRY_PANEL_CHOICES` gives the choices, one
`Label=Option` line each, a check box by `true` or `false`.

## Layer shadows (freemac 1.253, Ferry 0.76.0)

A layer with a `shadowOpacity` above 0 casts a shadow in its
`shadowColor` at that opacity, moved by `shadowOffset` (in the space it is
placed in, so a negative height moves it down on a Mac's unflipped layers)
and blurred by `shadowRadius`, taken as a Gaussian's radius (Core
Graphics's blur of twice that), all scaled as the layer is drawn.

- With no `shadowPath`, the layer is drawn as one, its background,
  contents, sublayers and border, and that casts the shadow: a layer with
  nothing of its own casts its sublayers' shapes.
- With a `shadowPath`, the path's shadow is drawn under the layer, all of
  it, and the layer is drawn over it with no shadow of its own.
- The layer's `opacity` fades its shadow with it.

`tests/quartzcore/layer_shadows.m` checks each of these pixel by pixel.

## Layer masks (freemac 1.254, Ferry 0.77.0)

A layer with a `mask` now shows only where its mask layer is opaque, and as
far as it is: a mask that is half opaque shows the layer at half strength, and
the mask's colours don't count. The mask is placed in the layer's own space by
its frame and drawn as any layer is, so a shape layer masks by its path (a
round avatar, a faded edge) and a mask's sublayers count too. Everything the
layer draws is masked together: its background, contents, sublayers and
border. The layer's shadow is cast by what the mask leaves, as on a Mac. The
test `quartzcore_layer_masks` checks this pixel by pixel.

## Parts of a layer's image (freemac 1.255, Ferry 0.78.0)

A layer's `contentsRect` now picks the part of its image that is drawn, as
sprite sheets and film strips use it, and `contentsCenter` stretches the image
in nine parts, as buttons, bubbles and panels drawn from one small picture
use it: the corners outside the centre keep their size (shrunk alike when the
layer is too small for them), the edges stretch one way and the centre both.
Both are in the layer's unit space, where y = 0 is the image's bottom, or its
top when the layer is drawn flipped. `contentsScale` sets how many pixels of
the image make a point, for the corners and for the gravities that keep the
image's size. The test `quartzcore_layer_contents_parts` checks this pixel by
pixel.

## Layer blend modes (freemac 1.256, Ferry 0.79.0)

A layer whose `compositingFilter` is a blend mode is now put down over what is
under it with that mode, as on a Mac: Core Animation's own names
(`multiplyBlendMode`, `screenBlendMode`, `plusL`, `plusD` and the rest) or a
Core Image filter's (`CIMultiplyBlendMode`, `CIAdditionCompositing`,
`CISourceAtopCompositing` and the rest), given as the name or as the filter.
Everything the layer draws is blended as one, at the layer's opacity. A
compositing filter that isn't a blend mode is drawn normally, with a note
once on stderr. The test `quartzcore_layer_blend_modes` checks this.

AppKit's notes on stderr that are whole sentences (no session bus for the
app's menus or menu bar items, a status item's menu opening on the next click)
are now said as they are, without "isn't supported yet" added after them.


## Cameras (freemac 1.257, Ferry 0.80.0)

A Mac app sees the PC's webcams through AVFoundation. Ferry finds each camera
(V4L2 video capture devices under /dev/video*) and lists it as an
AVCaptureDevice of type External with its name, maker, model and a unique ID
that stays the same between runs. Its formats list each size the camera sends
in each pixel format (YUYV, UYVY, NV12, I420 and Motion JPEG) with the frame
rates it offers, and `activeFormat` and `activeVideoMinFrameDuration` choose
what it sends. `AVCaptureDeviceDiscoverySession` finds cameras by device type,
and cameras plugged in or taken out while the app runs post
`AVCaptureDeviceWasConnectedNotification` and
`AVCaptureDeviceWasDisconnectedNotification`.

An `AVCaptureSession` with an `AVCaptureDeviceInput` and an
`AVCaptureVideoDataOutput` hands the app a sample buffer for each picture on
the app's queue, with the camera's own time stamps. The picture comes in the
pixel format the output's `videoSettings` ask for (`420v`, `420f`, `yuvs`,
`2vuy` or `32BGRA`), or the camera's own when they ask for none, in an
IOSurface-backed pixel buffer that carries its colour attachments. Session
presets (`High`, `640x480`, `1280x720` and the rest) pick the nearest format.
Motion JPEG is decoded with libturbojpeg, and handed over as 32BGRA.

A session starts only when the user allowed the camera for the app in Dials,
Privacy & Security, Camera (asking once if they haven't said); otherwise it
posts a runtime error with `AVErrorApplicationIsNotAuthorizedToUseDevice`. A
camera another app is using makes the session try again each second.
CoreMediaIO's system object keeps the "allow screen capture devices" switch
that OBS's camera plugin sets as it starts; it lists no devices of its own.

With `FERRY_CAMERA_TEST=1`, Ferry adds a test camera that sends red on its
left and blue on its right, with a white square moving across. The test
`appkit_avcapture_camera` reads it the way OBS Studio's camera source does.
Microphones, still photos, movie file outputs and preview layers aren't here.

## Camera details for OBS (freemac 1.258, Ferry 0.81.0)

A camera's video effects (`portraitEffectActive`, `centerStageActive`,
`studioLightActive`, `canPerformReactionEffects`,
`backgroundReplacementActive` and the class switches such as
`reactionEffectGesturesEnabled`) are all off. `CMTimeConvertScale` converts
exactly and rounds by the method given (half away from zero by default,
toward or away from zero, or toward either infinity), marking a rounded time
as rounded. Core Media names the older and professional codec types (DV,
DVCPRO HD, ProRes, Cinepak, Sorenson, MPEG-1 and 2 and the rest), and
`NSDictionary` sorts its keys by value with a comparator block. Where Ferry
was built without this system's OpenGL headers, the OpenGL module still
builds, with CGL's calls but no GL calls, so `@import CoreVideo;` and
`@import AppKit;` work there too.

## Letting go of a camera session (freemac 1.259, Ferry 0.82.0)

A running `AVCaptureSession` that its app lets go of stops, as on a Mac:
its capture thread doesn't keep it, and pictures already queued for an
output's delegate are dropped once the session has stopped, so an app that
frees its delegate's state along with the session (OBS's Legacy camera
source does) isn't handed a picture afterwards. `NSNotificationCenter` lets
go of a notification as soon as it has been posted rather than leaving it to
the posting thread's autorelease pool, so posting doesn't keep the object a
notification is about alive. `NSNotification` has
`initWithName:object:userInfo:`.

## Storyboards and Swift apps built on a Mac (freemac 1.260, Ferry 0.83.0)

An app whose Info.plist names `NSMainStoryboardFile` starts from its
compiled storyboard (`Name.storyboardc`, a folder with an Info.plist and a
nib for each scene): the main menu is loaded with the app as File's Owner,
then the initial controller is made and shown. `NSStoryboard` makes
controllers by their storyboard identifier, and a view controller from a
storyboard loads its view from its own nib, with itself as the outside
object the nib names. Swift code built on a Mac calls Dispatch, `os_log`,
Foundation's value types (`Locale`, `TimeZone`, `URLComponents`,
`Notification`) and CoreFoundation in the shapes Apple's overlays give
them; Ferry's overlays now have those shapes too, written from Apple's
documentation. Objective-C code built on a Mac logs through
`_os_log_impl`, with its values packed as clang's open-source
`__builtin_os_log_format` packs them. Rectangle 0.87 starts from its
official download and shows its first window. Its pictures are in an asset
catalog (Assets.car), which Ferry doesn't read yet, and its update checker
(Sparkle) needs libcompression, which Ferry doesn't have yet.

## Swift in the package (freemac 1.261, Ferry 0.84.0)

Ferry's package carries Swift's runtime and standard library and Ferry's
Swift modules (Foundation, AppKit, Dispatch, os, CoreGraphics,
CoreFoundation, Combine, SwiftUI) in /usr/lib/ferry/frameworks/swift, where
Ferry finds them for an app that links /usr/lib/swift. The release builds
them with `packaging/build-swift.sh`, which fetches a swift.org toolchain and
the open-source Swift project's source at the same release (6.1.3) and runs
`swift/build-runtime.sh` and `swift/build-modules.sh`. A package built
without them still runs everything but apps written in Swift.

Note (2026-12-04): this didn't reach the downloads until 1.316. The
release's Swift step failed and the releases from 1.261 to 1.314 went out
without Swift's runtime; see "Swift's runtime in the download".

## IINA and what it needed (freemac 1.262, Ferry 0.85.0)

IINA 1.3.5, from its official download, opens a video and plays it. What it
uses that Ferry didn't have:

- **Swift's Foundation additions.** `Data` and `DataProtocol` come from the
  open-source swift-foundation project unchanged; `CharacterSet`,
  `IndexSet`, `IndexPath`, `URLRequest`, `AffineTransform`, `CocoaError`,
  `URLError`, `LocalizedError` and the string methods are Ferry's own. The
  Mac's `DispatchQueue(label:)` and `sync` are in the Dispatch overlay.
- **Key-value observing a Swift object.** The subclass that observing makes
  copies the Swift class's metadata, so a Swift method called through it
  finds its table. Swift's metadata setup can move a class's instance
  variables after Ferry has placed them; Ferry puts them back.
- **VideoToolbox** is served from AppKit's file. There are no hardware
  decoders or encoders: making a session fails with the error a missing
  codec gives, and FFmpeg decodes in software.
- **Picture in picture.** `PIPViewController` (a private framework on a Mac)
  moves a view into a small window that floats in the screen's lower right
  corner, keeping the shape the app asks for; the window's close button asks
  the app's delegate, which takes the view back.
- **ColorSync** finds no display profiles, so a player draws in sRGB.
  **IOKit** power sources describe this system's batteries from
  /sys/class/power_supply.
- **Archives.** Swift's own storage behind a bridged array, dictionary, set
  or string is archived as `NSArray`, `NSDictionary`, `NSSet` or `NSString`,
  as on a Mac, and an archive naming one is read as that class.

Not there yet: IINA's images from its asset catalog (some buttons are
blank), gesture recognizers don't fire, and picture in picture's window has
no play and pause buttons.

## Tests on pull requests, and four failing tests (2026-11-30)

`.github/workflows/ferry-tests.yml` builds Ferry and runs `make check` on
every pull request that touches `ferry/` (and on pushes to Main), on
GitHub's Ubuntu 24.04 runner, with the packages the tests use installed
first. The Swift tests are skipped there (a Swift toolchain takes about 45
minutes to build; the release does that) and so is `ffmpeg_decode`, which
needs FFmpeg built by `apps/ffmpeg.sh`. A failing run keeps the tests'
`.got`, `.err` and `.diff` files as an artifact. Before this, nothing ran
the tests on a pull request.

On a cloud machine with only clang, lld and llvm, Main at freemac 1.290
gave 389 passed and 4 failed. What each was:

- `libsystem_dotnet` (its "unwinder walks" line) and `unwind_backtrace`:
  `unw_getcontext` and the rest are served from LLVM's libunwind, which
  comes with this system's libc++ (libc++1, libc++abi1). freemac and
  Ferry's package bring it; that machine didn't have it. Both tests now
  print "skip" without it, as the C++ tests already did.
- `installer links`: the Installer opens disk images with 7-Zip, which
  wasn't installed. It now skips without `7z` or `7zz`.
- `appkit_window_watching`: a fault in the test, not in Ferry. It asked
  for Accessibility and then waited for the stand-in asker's answer with
  `-[NSRunLoop runUntilDate:]` in a loop of fifty tenths of a second. With
  no timer or source on it yet, a run loop returns from that at once, as
  a Mac's does (Ferry's has since 1.230), so the loop took no time at all
  and the answer, written a moment later by a Python program, came too
  late: "trusted 0" and every call after it refused. It only passed where
  something else happened to keep the main run loop busy. It now waits
  with `usleep`, as `appkit_accessibility` does.

Installing the workflow's packages also brought in the tests that had
always been skipped in the cloud. One of them, `screencapture_portal`,
failed: its private WirePlumber quit at once, because its Bluetooth
monitors load a logind module and WirePlumber 0.4 stops when logind can't
be reached (a container without systemd), so nothing linked Ferry's
stream to the test's producer. Ferry was fine. `portal_test.sh` now turns
Bluetooth off in the test's own WirePlumber settings.

With the workflow's packages installed, a clean build on that machine
runs 422 tests, all passing; only the Swift tests and `ffmpeg_decode` are
skipped.

The workflow's first run on GitHub's runner gave 410 passed and 16
failed, for three reasons:

- **Fonts.** Text is measured by its font, and fourteen AppKit and WebKit
  tests expect the sizes, wraps and font lists of the fonts freemac's test
  machine has (Inter, DejaVu core without its extra faces, Liberation and
  a few more). The runner has many others. The workflow now installs that
  set and takes the runner's other fonts away (Ferry reads
  `/usr/share/fonts` itself, so fontconfig alone can't be told), and
  installs the icon themes the system symbols are drawn from.
- **A socket path too long.** `appkit_open_running` put its runtime folder
  inside the build folder; on the runner the socket's path came to 110
  bytes, past the 107 a socket address holds. It now uses a short folder
  in /tmp, as a user's `/run/user/N` is.
- **A real bug, seen only as a user.** The runner runs the tests as a
  user, the cloud machines as root. kqueue's `EVFILT_VNODE` on a file
  opened with `O_EVTONLY` that the user can't read failed with `EACCES`:
  inotify watches only a file one may read, while a Mac's `O_EVTONLY` needs
  no read permission. Ferry now watches the file's folder for that name
  instead (`src/kqueue.c`); `libsystem_kqueue_vnode` failed as a user
  before and passes now, as a user and as root.

The second run, after those fixes (the run still going when #388 merged),
gave 414 passed and 12 failed, all still about how text and symbols look:

- **Two font settings of the test machine's own.** Besides its fonts, the
  test machine has two fontconfig files no package installs: one makes
  Inter the plain sans-serif (and stands it in for `system-ui`,
  `-apple-system`, SF Pro and the like), the other draws text without
  hinting and without colour fringes. Without them the runner chose
  another sans-serif and hinted it, so widths and wraps moved by a pixel
  or two, and a ruler's label left a coloured fringe where a test reads
  the background. The workflow now writes the same two files. (freemac
  itself also prefers Inter, in `build/overlay/etc/fonts/local.conf`.)
- **SVG icons.** System symbols without a drawing of Ferry's own come from
  Adwaita's symbolic icons, which are SVG files; GTK loads them through
  gdk-pixbuf's SVG loader, in `librsvg2-common`, which the runner lacked,
  so `appkit_toolbar_symbols` got the stand-in. The workflow installs it
  (and `ubuntu-mono`, the other icon theme the test machine has).

## Apps update themselves (freemac 1.289, Ferry 0.112.0)

Many Mac apps update themselves with Sparkle, an open source updater. Under Ferry it now works end to end: Hammerspoon 1.0, from its official download, finds version 1.1.1 when asked to check, downloads it, shows Ready to Install, and on Install and Relaunch replaces itself and starts version 1.1.1. What it needed:

- **Helpers started on demand.** Sparkle installs through two helper programs that it submits as launchd jobs with `SMJobSubmit`, each offering a named service. Ferry starts a job's program when the first connection to its service name is made, and `NSXPCConnection` and `NSXPCListener` carry messages, replies and errors between the processes by that name. `SMJobRemove` ends the job.
- **ditto.** Sparkle unpacks the download with `/usr/bin/ditto -x -k`, the zip on standard input. Ferry has its own ditto for unpacking and copying; an entry whose name would land outside the destination is left out.
- **Starting the new copy.** Opening a Mac app's folder, or launching it by its path, starts that app under Ferry rather than opening it as a folder, and an observer of `NSRunningApplication`'s `isTerminated` hears when the old copy quits.
- **Code signatures.** Sparkle checks that the update is signed the same way as the app it replaces. Ferry now reads a program's signature and checks it the way Apple's public documentation describes: each page of code against its hash, the Info.plist, sealed resources and entitlements, and the CMS signature with this system's OpenSSL. Requirements are compiled from their text and evaluated. Only a certificate chain that ends at Apple's root certificate authority counts as Apple's; nothing else is trusted for code. A program's check of its own signature still passes, as before.

Sparkle's release notes were blank on the test machine, which can't reach the web page they come from; they are still to be seen on a PC with internet access.

## Drawing through a mask, and TextMate again (freemac 1.290, Ferry 0.113.0)

- **Clipping to a mask image.** `CGContextClipToMask` now clips to the picture itself, not only to its rectangle: a grey image lets paint through where it is light, an image mask where its samples are 0, and an image with alpha where it is opaque. The mask follows the CTM, two masks together let paint through only where both do, and restoring the graphics state takes the mask away. TextMate's fold arrows in its gutter, drawn by tinting a picture through it, had come out as grey squares and now show as arrows.
- **TextMate opens again.** The web view added in 1.287 lacked three class methods TextMate calls as it starts (marking a URL scheme as local, and reading a URL and its title from the pasteboard), so its official 2.0.23 download stopped at launch. They are in now.

## Thunderbird (freemac 1.448, Ferry 0.263.0)

Thunderbird 162, the mail program, runs from its official Mac disk image. Before, it ended when it asked for the mail password.

<img src="screenshots/ferry-thunderbird.png" alt="Thunderbird running through Ferry: the Inbox of a test account with one message from Ada Example, the message open in the reading pane, and the Today pane on the right" width="600">

- **Mail.** An account's new mail is fetched after its password is typed, a message opens in the reading pane, and a reply written in the compose window is sent. This was done with POP3 and SMTP on a test server without encryption.
- **Address book and calendar.** A contact is added and is still there after a restart. In the calendar, a new event is saved and shown in the week.
- **Menus.** File, Edit, View, Go, Message, Events and Tasks, Tools, Window and Help are in the desktop's menu bar.
- **Passwords in Mozilla apps.** Typing into a password prompt or field no longer ends Thunderbird. Firefox uses the same code.
- **Not tried.** IMAP, encrypted connections to a real mail provider, sign-in through a provider's web page (OAuth), OpenPGP, attachments, chat, feeds and add-ons.

## VLC (freemac 1.447, Ferry 0.262.0)

VLC 3.0.21, the media player, runs from its official Intel Mac disk image.

<img src="screenshots/ferry-vlc.png" alt="VLC running through Ferry: a test-pattern film playing in its window, with the play controls, the position slider at 12 seconds and the volume slider below" width="600">

- **Playing.** A film opened from the Open File panel or by name plays with its picture and its sound, which goes to the system's sound server. Pause, the position and volume sliders, the playlist and Preferences work.
- **Sliders that act while you drag.** A click or a drag on VLC's position slider now moves the film. In apps built with a recent Xcode, a slider set to act while it is dragged acted only when the mouse was let go; VLC's did nothing at all.
- **Converting.** Without a window: `ferry VLC.app/Contents/MacOS/VLC -I dummy in.mp4 --sout '#transcode{vcodec=h264,acodec=mp4a}:std{access=file,mux=mp4,dst=out.mp4}' vlc://quit` wrote an MP4 and ended.
- **Menus.** File, Edit, View, Playback, Audio, Video, Subtitles, Window and Help are in the desktop's menu bar.
- **Installed apps keep their dates.** An app the Installer copies from a disk image now has the dates of the original files, as a copy made on a Mac has. VLC checks them: before, it read all 300 of its plugins again at every start and printed a line about each.
- **Not as root.** VLC refuses to run for the root user, on a Mac as here. Run it as an ordinary user.
- **Not tried.** Discs, network streams, capture devices, subtitles, the audio and video effects, full screen, and films larger than 640 by 360.

## GIMP and Kdenlive (freemac 1.446, Ferry 0.261.0)

GIMP 3.0.8, the image editor, and Kdenlive 26.12, the video editor, run from their official Intel Mac disk images. GIMP needed no change. Kdenlive ended before it showed a window.

<img src="screenshots/ferry-gimp.png" alt="GIMP 3 running through Ferry: a white image with a black brush stroke, the toolbox and tool options on the left, and the brushes and layers panels on the right" width="600">

- **GIMP: painting and files.** The welcome dialog, New Image, a paintbrush stroke with the mouse, undo and redo, Export As to PNG with the PNG plug-in's own dialog, Save to .xcf, a file opened by name, and the question about unsaved changes on quit.
- **GIMP: scripts.** Both of its script languages run without a window: `ferry GIMP.app/Contents/MacOS/gimp-console -i --batch-interpreter=plug-in-script-fu-eval -b '…'` (an image inverted, scaled and saved as PNG) and the same with `python-fu-eval` (an image rotated and saved as JPEG).
- **GIMP: menus.** Its menus, File to Help, are in the desktop's menu bar.
- **GIMP: a warning you can ignore.** Each plug-in prints "Loading IM context type 'quartz' failed" as it starts. It is about the Mac's input methods for typing, and the plug-ins work.

<img src="screenshots/ferry-kdenlive.png" alt="Kdenlive running through Ferry: a test-pattern clip in the project bin, the same clip on the timeline, and a frame of it in the project monitor" width="600">

- **Kdenlive: editing.** The Quick Setup welcome, the main window, a clip added by name with its thumbnail, the clip dragged from the bin to the timeline, the frame under the playhead in the project monitor, playback with the play button, and Save to a .kdenlive project that opens again.
- **Kdenlive: rendering.** Render to File made an MP4 (H.264 and AAC) from the timeline, and so does the command line: `ferry kdenlive.app/Contents/MacOS/kdenlive --render project.kdenlive out.mp4`. Both end when the file is written.
- **Kdenlive: installing.** Its disk image is compressed in a way some Linux archive tools can't read. Ferry's Installer reads it.
- **Qt windows drawn with Metal.** A Qt app that uses OpenGL for some windows and Metal for others (Kdenlive's welcome is one of the others) now gets both. Metal windows are drawn by Ferry's software renderer.
- **Quitting Qt helpers.** A Qt program with one event loop inside another now ends when it quits. In 1.445 it could stay behind, idle, with no window: Kdenlive's render helper did after each render.
- **Not tried.** In GIMP: a pressure tablet, filters with a preview, text layers and printing. In Kdenlive: sound, effects and transitions, titles, proxy clips, and long or high-resolution projects, which will be slow because the monitors are drawn in software.

## Krita (freemac 1.445, Ferry 0.260.0)

Krita 5.3.5, the painting app, now runs from its official Mac disk image. Before, it ended as it started.

<img src="screenshots/ferry-krita.png" alt="Krita 5.3 running through Ferry: a white canvas with two black brush strokes, the toolbox on the left, and the colour selector, layers and brush presets on the right" width="600">

- **Painting.** The start page, New Image with its templates and sizes, the canvas with brush strokes from the mouse, undo and redo, the toolbox, and the colour, layers and brush preset panels.
- **Files.** Save and Save As to a .kra file, that file opened again by name, and export from the command line: `ferry krita.app/Contents/MacOS/krita --export --export-filename out.png drawing.kra`.
- **Menus.** File, Edit, View, Image, Layer, Select, Filter, Tools, Settings, Window and Help are in the desktop's menu bar.
- **Dialogs in Qt apps.** A dialog or menu that a Qt app waits on now uses the processor only while it has something to do. Since 1.396 such a wait could spin, and in Krita the dialog never appeared.
- **Windows without a title.** A window whose app gives it no title, like Krita's start page, is listed under the app's name rather than "Unnamed Window".
- **Save panels fit the screen.** A panel whose format list has a very long entry (Krita's "All supported formats" names every extension) no longer opens wider than the screen.
- **A typed extension.** With the format list on "Krita document", a name typed as `picture.png` is saved as `picture.png.kra`. Pick PNG in the list to save a PNG.
- **Not tried.** A pressure tablet, filters, animation, the Python scripter and plugins, G'MIC, and the resource manager.

## LibreOffice (freemac 1.444, Ferry 0.259.0)

LibreOffice 26.2, the office suite, now runs from its official Intel Mac disk image. Before, it printed a line about a tool called regview and ended.

<img src="screenshots/ferry-libreoffice.png" alt="LibreOffice Writer running through Ferry: a Word document open with one plain line and one bold line, a misspelt word underlined in red, the toolbars above, the sidebar's buttons on the right and the word count in the status bar" width="600">

- **Writer, Calc and Impress.** The Start Center, a new text document with typing, bold and the spelling underline, a spreadsheet whose `=SUM` adds up, and Impress's template picker. Cmd+S opens the Mac save panel with LibreOffice's own file type menu in it.
- **Opening documents.** A document named on the command line opens in its window, and a second `soffice` hands what it was asked for to the one already running.
- **Converting without a window.** `ferry LibreOffice.app/Contents/MacOS/soffice --headless --convert-to pdf report.odt` writes the PDF; the same goes for docx, xlsx and txt.
- **Its colours.** The toolbars, sidebar and the grey round the page are the colours LibreOffice reads from the system. That it reads them right matters to other apps too: any app that draws a borderless box one pixel big to read a colour now gets that colour.
- **Other apps.** An app whose `Info.plist` is bigger than 64 KB now runs the program it names, and a C++ exception thrown in an app that carries a library with an odd unwind table (Firebird's client) is caught where the app catches it.
- **The update notice.** LibreOffice's own "update available" balloon appears, as on a Mac. Its update would be the Mac disk image; install that with Ferry as you did the first.
- **Not tried.** Printing, Base, Draw, Math, macros and Python scripts, a slide show, and signing in to a remote file service.

## Inkscape (freemac 1.443, Ferry 0.258.0)

Inkscape 1.4, the vector drawing app, now runs from its official Intel Mac disk image. Before, it stopped as it started, because it uses the Mac's own libxslt and Ferry had none.

<img src="screenshots/ferry-inkscape.png" alt="Inkscape 1.4 running through Ferry: a drawing with a black rectangle and a red ellipse on the canvas, the tool column on the left, the Fill and Stroke panel on the right and the colour palette along the bottom" width="600">

- **Drawing.** The welcome screen with its three tabs, a new document, the rectangle, ellipse and text tools, colours from the palette, the Fill and Stroke panel, undo and redo.
- **Files.** Save and Save As with GTK's file chooser, a drawing opened by name at launch, and export from the command line to PNG, PDF, XAML and FXG. The last uses one of Inkscape's XSLT extensions, as does opening an Adobe Illustrator SVG.
- **Menus.** File, Edit, View, Layer, Object, Path, Text, Filters, Extensions and Help are in the desktop's menu bar.
- **Its first window is small.** Inkscape asks GTK to maximize its window before showing it, which GTK for the Mac doesn't do, on a Mac either. Maximize it or drag it bigger once; Inkscape remembers the size in the drawing.
- **A typed file name gets no .svg.** In Save As, Inkscape 1.4 adds the extension only when the file type is changed. That is Inkscape's doing, not Ferry's.
- **Resizing a window.** A window resized by the user is laid out again at once, in Inkscape and in every app built on GTK for the Mac, and its place on the screen is kept right. Before, the old layout stayed in a corner of the window until the next click.
- **Not tried.** Printing, the Extensions menu's Python extensions from the window, the Export dialog, pressure tablets and the online image import.

## Roblox starts (freemac 1.441, Ferry 0.257.0)

Roblox's Mac app now opens to its start screen. Before, a notice said it couldn't open because Ferry lacked `pthread_cpu_number_np`.

<img src="screenshots/ferry-roblox.png" alt="Roblox's Mac app running through Ferry: its start screen with the Roblox logo over a collage of experiences, and the Create Account and Sign In buttons" width="560">

- **How far it gets.** The window, the start screen, and the Sign In and Create Account forms, which take the mouse and the keyboard. Roblox checks for its updates and talks to its servers as on a Mac.
- **Not tried yet.** Signing in and joining an experience. Roblox has anti-cheat software that decides for itself where the game may run; whether it accepts Ferry isn't known, and Ferry does nothing to get round it. If it refuses, Roblox will say so.
- **Graphics.** Roblox draws with OpenGL here. On a computer without a graphics card's driver that is slow.
- **Other apps with their own memory allocator.** What Roblox needed (a library that takes the place of `malloc` for the whole app, the way macOS lets it) now works for any app built that way.

## Wireshark (freemac 1.440, Ferry 0.256.0)

Wireshark, the network analyzer, now runs from its Mac download. Before, it stopped as it started.

<img src="screenshots/ferry-wireshark.png" alt="Wireshark running through Ferry after a capture on the loopback interface: the display filter http leaves a GET request and its 200 OK reply in the packet list, with the packet's layers and bytes shown below" width="560">

- **Capture files.** Open a capture, filter it, follow a conversation and save it, as on a Mac.
- **Capturing.** Wireshark lists your network interfaces and captures from them when your user is allowed to capture packets on this system (root is). When it isn't, Wireshark says you don't have permission, as it does on a Mac; its "installing ChmodBPF" link is for Macs and doesn't change that here.
- **Its tools.** tshark, capinfos, dumpcap and the others inside the app run from a terminal through Ferry.
- **Dialogs stay on screen.** A dialog taller than the window it belongs to no longer opens with its title bar above the top of the screen. That holds for other apps too.

## Blender, the whole app (freemac 1.439, Ferry 0.255.0)

Blender's own app, the Intel download from blender.org, now opens with its window and editors. Before, only its Python module ran.

<img src="screenshots/ferry-blender-app.png" alt="Blender 4.5 running through Ferry: its main window with the default cube selected in the 3D viewport, the outliner and object properties on the right and the timeline along the bottom" width="560">

- **What you can do.** Look round the scene, pick and move objects, edit a mesh, play the animation, render a still with F12 and save your file.
- **It is slow.** Ferry draws Metal on the processor, so the viewport manages a few frames a second and a simple EEVEE render takes minutes. The first start takes about a minute and a half longer while Blender's shaders are built; later starts reuse them.
- **The alert at the start.** Blender says the graphics card has limited support. Choose Continue Anyway.
- **Sound.** Blender's sound goes through OpenAL Soft (the `libopenal1` package), which the freemac image now includes.

## Room between paragraphs (freemac 1.438, Ferry 0.254.0)

Apps that leave room between their paragraphs, as many notes and writing apps do, now show it. Before, paragraphs sat as close together as the lines inside them.

<img src="screenshots/ferry-paragraph-spacing.png" alt="Three moments of a small AppKit notes window running through Ferry with three short paragraphs: Tight with no room between them, Spaced with a little room, and Roomy with more room between each paragraph" width="560">

- **Labels.** A label whose text asks for room between paragraphs grows to fit it.
- **Text views.** Text in a text view is spaced the same way.
- **Drawn text.** Text an app measures or draws itself, or lays out with Core Text, gets the same room.

## Along their own curves (freemac 1.437, Ferry 0.253.0)

Apps that animate with a timing curve of their own now move the way they were made to, so a view can start slowly and rush to its place, or dash off and settle gently. Before, every such move used the same gentle ease in and out.

<img src="screenshots/ferry-swiftui-timing-curves.png" alt="Three moments of a small SwiftUI window running through Ferry with three dots crossing their tracks over the same three seconds: the linear dot moves steadily, the slow-start dot lags far behind it and then catches up, and the fast-start dot is nearly across from the start" width="560">

- **Curves.** A move made with its own timing curve follows that curve.
- **Side by side.** Changes started together each keep their own animation.
- **Endless ones.** Code waiting for an animation that repeats for ever is not run early.

## Room between lines (freemac 1.436, Ferry 0.252.0)

Apps that ask for more room between the lines of their text now get it, in SwiftUI views and in ordinary labels. Before, every text kept the font's own close spacing.

<img src="screenshots/ferry-swiftui-line-spacing.png" alt="Three moments of a small SwiftUI notes window running through Ferry: a three-line note with its lines close, then with Roomy chosen and the lines further apart, then with Airy chosen and the lines further apart still" width="560">

- **SwiftUI.** Text set with a line spacing shows it, and changes when the app changes it.
- **Labels.** A label whose text asks for room between its lines grows to fit it.
- **Drawn text.** Text an app measures or draws itself is spaced the same way.

## Windows of their own (freemac 1.435, Ferry 0.251.0)

SwiftUI apps that open a note or a document in a window of its own now do it through Ferry, and a chosen row in a list can be deleted with the Delete key. Before, apps that open windows this way could not start.

<img src="screenshots/ferry-swiftui-value-windows.png" alt="Three moments of a small SwiftUI notes app running through Ferry: its list of three notes with Trip plans chosen; the Trip plans note open in a window of its own; then the list with two notes after Old ideas was chosen and the Delete key pressed" width="560">

- **A window for each one.** Opening a note gives it its own window, and opening it again brings that window forward.
- **Closed by name.** The app can close a note's window when the note is gone.
- **Delete key.** With a row chosen in a list, the Delete key removes it, as on a Mac.

## Dials and dark (freemac 1.434, Ferry 0.250.0)

SwiftUI apps that show values as gauges, switch their windows between light and dark, or draw an underline under the chosen tab now do it through Ferry. Before, apps that used any of these could not start.

<img src="screenshots/ferry-swiftui-gauges.png" alt="Three moments of a small SwiftUI window running through Ferry, a monitor with tabs named Usage, Disks and Network: dark, with rings showing 42 and 68 filled part of the way round, an open ring with a dot at 61 degrees and a disk bar; then with the underline moved under Disks; then in light after the Dark box is unticked" width="560">

- **Gauges.** A value shows as a bar, a ring that fills part of the way round, or an open ring with a dot.
- **Light and dark.** A window turns dark or light when the app asks, and the app's views draw to match.
- **Things that follow.** A line can sit under whichever tab is chosen and moves when another is picked.

## Kept and shown (freemac 1.433, Ferry 0.249.0)

SwiftUI apps that keep their data with SwiftData, set up the way Xcode's own new-app template does, now start through Ferry and show their lists. Adding, removing or changing an item shows at once. Before, these apps could not start.

<img src="screenshots/ferry-swiftui-swiftdata.png" alt="Three moments of a small SwiftUI window running through Ferry titled Shopping list: first empty with the words Nothing on the list yet, then with Bread, then with Bread, Apples, Milk and Coffee beans, and a line at the bottom counting the items kept with SwiftData" width="560">

- **The app's data.** A window gets the place its data is kept, and every view in it can read and change it.
- **Lists that keep up.** A list of saved items shows new ones as they are added and drops deleted ones.
- **One place.** Asking for the same data again gets the same items, not a second empty copy.

## One page at a time (freemac 1.432, Ferry 0.248.0)

SwiftUI apps that move from page to page now do it through Ferry. A list of recipes opens a recipe, a recipe opens one of its steps, and Back goes back a page each time. Before, apps that open pages this way could not start, and their links did nothing.

<img src="screenshots/ferry-swiftui-value-links.png" alt="Three moments of a small SwiftUI window running through Ferry: a list of recipes with their cooking times, then the Pancakes page with its three steps and a Back button, then the page for step 2 with a Back button" width="560">

- **Pages by value.** A link names what to show, and the app says which page shows it.
- **Back.** Each page has a Back button that returns to the page before.
- **The app's own path.** Apps that keep track of the pages open can open and close them themselves.
- **Nothing lost.** The first page keeps what was typed or counted while other pages are open.

## Sonoma odds and ends (freemac 1.431, Ferry 0.247.0)

More SwiftUI apps made for macOS 14 now start. An inspector opens at the side of the window and closes again, and a badge can pop in with a transition the app wrote itself, growing as it fades in. Before, apps that used an inspector, their own transitions, visual or scroll effects or haptic feedback could not start through Ferry.

<img src="screenshots/ferry-swiftui-inspector.png" alt="Three moments of a small SwiftUI window running through Ferry with a list of notes: first with no inspector, then with an inspector column at the right showing the chosen note, then with a small Saved badge growing and fading in under the list" width="560">

- **Inspectors.** A column at the side of the window, as wide as the app asks, shown and hidden with a button.
- **Transitions of an app's own.** A view comes in and goes out with the fade, size and movement the app describes.
- **Visual and scroll effects.** Effects worked out from a view's size, and views in a scrolling row drawn as they look in full view.
- **Quietly taken.** Haptic feedback, snapping a scroll to pages and a few other touches a PC has no use for no longer stop an app.

## Step by step (freemac 1.430, Ferry 0.246.0)

Newer SwiftUI apps that animate in steps now start and move. A heart can beat by stepping through its phases, an icon can bounce and wiggle along keyframes, and bars can rise and fall with the snappy and bouncy springs that many apps use since macOS 14. Before, apps that used any of these could not start through Ferry.

<img src="screenshots/ferry-swiftui-keyframes.png" alt="Three moments of a small SwiftUI window running through Ferry titled Step by step: a red circle labelled Phases changing size and colour, a blue rounded square labelled Keyframes tilting and bouncing, and three green bars labelled Snappy rising and falling one after another" width="560">

- **Phases.** A view steps through its phases over and over, or once each time something changes, with an animation for each step.
- **Keyframes.** A value moves through keyframes, part by part: at an even pace, along a smooth curve, with a spring or at once.
- **Springs.** Smooth, snappy and bouncy springs, and springs by duration and bounce.
- **Smoother together.** A change in one part of a window no longer stops another part that is still moving.

## Same view, new place (freemac 1.429, Ferry 0.245.0)

SwiftUI apps that move a view from one place to another now do it smoothly. The highlight behind a chosen tab slides over to the next tab, and a small card opens into a big one, growing from where it was. Before, the card jumped to its new place at once and the highlight stayed behind the first tab.

<img src="screenshots/ferry-swiftui-matched.png" alt="Three moments of a small SwiftUI window running through Ferry titled Same view, new place: a blue highlight behind the Photos tab and a small orange card; the highlight half way, behind Albums, and the card larger; the highlight behind Shared and the card at full width" width="560">

- **Moving views.** A view that takes another's place comes from where and how big that one was, redrawn at each size on the way.
- **Following.** A highlight or underline marked to follow another view takes that view's frame and moves with it.
- **Without an animation.** The views go straight to their new place.

## Over and over (freemac 1.428, Ferry 0.244.0)

SwiftUI apps that show they are busy now keep moving. A spinner turns while an app syncs, a record dot pulses and typing dots bounce one after another, for as long as the app wants. Before, these stood still, because an animation that repeats ran once or not at all.

<img src="screenshots/ferry-swiftui-repeating.png" alt="Three moments of a small SwiftUI window running through Ferry titled Repeating animations: a blue spinner beside Syncing your notes, a red dot beside Recording that is faint, then half red, then full red, and three grey dots beside Sam is typing that rise and fall one after another" width="560">

- **Repeating.** Animations that repeat a number of times or forever, going round again or back and forth.
- **Spinners.** A view turned by a whole turn is drawn turning, so loading spinners spin.
- **Stopping.** When an app sets the value back without an animation, the view stops and settles where it belongs.

## Coming and going (freemac 1.427, Ferry 0.243.0)

SwiftUI apps that show and hide views with a transition now do it smoothly. A row added to a list can slide in from the side, a banner can drop in from the top, a card that is deleted can shrink and fade, and a message can fade in and out. A view on its way out stays on screen while the views around it close up, then goes. Before, views appeared and disappeared at once.

<img src="screenshots/ferry-swiftui-transitions.png" alt="Three moments of a small SwiftUI window running through Ferry titled Coming and going: a green Saved banner dropping in from the top while a Pay the bills row slides in from the right; the first row, Buy milk, shrinking away while the rows below move up; and a Book the dentist row sliding in under three others" width="560">

- **Transitions.** Fade, grow from a point, slide in from an edge, move by an offset, push, and any of these together, or one way in and another way out.
- **Leaving gracefully.** A view going out can't be clicked while it goes, and is removed once its transition ends.
- **Their own timing.** A transition with an animation of its own animates even when the app doesn't ask for one.

## Smooth changes (freemac 1.426, Ferry 0.242.0)

SwiftUI apps that animate their changes now move smoothly. When an app opens a panel, grows a card, fades a badge or shows a new row with an animation, Ferry draws the views going from where they were to where they end up, along the animation's curve, instead of jumping there at once. Views that appear fade in. Before, every change happened in a single step.

<img src="screenshots/ferry-swiftui-animations.png" alt="Three moments of a small SwiftUI window running through Ferry titled Smooth changes: closed, with a small blue Card, a green square and a short orange bar; half way, with the card wider and further right, the green square paler, the bar longer and a faint Saved caption; and open, with the card wide at the right, the square almost clear, the bar full width and Saved in black" width="560">

- **Curves.** Linear, ease in, ease out, ease in and out and springs, with their delays and speeds.
- **Animated by value.** A view with .animation(_:value:) animates whenever its value changes, and nil turns animation off where an app asks for that.
- **Changes of mind.** A change made while a view is still on its way turns it round from where it is, and rounded corners move with the view they round.
- **Done on time.** withAnimation's completion runs once the change has finished.

## Colour effects and blur (freemac 1.425, Ferry 0.241.0)

SwiftUI apps that change how a view's colours look now show it changed. A view can be drawn in grey, with stronger or weaker colours, lighter or darker, with more or less contrast, tinted with a colour, with its colours turned round the colour wheel or inverted, and blurred. Mac apps often grey out a disabled button this way, or blur what lies behind a sheet. Before, Ferry drew all of these as they were, and an app that used contrast, colour inversion or a light-to-clear mask didn't start at all.

<img src="screenshots/ferry-swiftui-filters.png" alt="A small SwiftUI window running through Ferry titled Filters: eight cards with an orange star on a blue and pink gradient, drawn plain, in grey, brighter, with their colours turned, inverted, with more contrast, tinted green and blurred, then a greyed-out Turn on button and a slider" width="340">

- **Colour effects.** Grey, saturation, brightness, contrast, a tint, a turn of the colours and inversion, alone or one after another.
- **Blur.** A blurred view's edges spread softly outside it, and a slider tied to the blur draws each new amount.
- **Turning off.** A view whose effect goes back to nothing, such as a button greyed out only while disabled, is drawn as it is again.

## Turned views (freemac 1.424, Ferry 0.240.0)

SwiftUI apps that turn a view, such as a disclosure arrow that turns as a row opens, a tilted badge or a dial tied to a slider, now show it turned. The view is drawn turned around its centre or the point the app chose, the views around it stay where they were, and a click reaches it where it shows. Mac apps built with AppKit get the same when they turn a view with frameCenterRotation. Symbols that Ferry draws from the desktop's icon theme, such as arrows, now point the right way: before, they were drawn upside down. Before, every turned view was drawn upright.

<img src="screenshots/ferry-swiftui-rotation.png" alt="A small SwiftUI window running through Ferry titled Turned views: an open Details row with its arrow turned down, a yellow Tilted label turned slightly, a Tap 1 button turned almost on its side, a blue arrow turned about its foot, and a slider" width="340">

- **Turned about an anchor.** A view turns around its centre, or around a corner or edge the app picks.
- **Nothing else moves.** The views around a turned one are laid out as if it were upright, as on a Mac.
- **Clicks.** A turned button takes clicks where it is drawn, not where it would be upright.
- **Turning back.** A view turned by a slider or a tap is drawn at each new angle, and upright again at 0.

## Shadows (freemac 1.423, Ferry 0.239.0)

Cards, buttons and pictures that a SwiftUI app lifts with a shadow now show it. The shadow falls where the app puts it, blurred as much as it asks, and follows rounded corners. Text on a card doesn't get a shadow of its own, so the card looks as it does on a Mac. A shadow that grows, shrinks or is turned off is drawn again or cleared. Mac apps built with AppKit get the same: a view given a shadow now casts it, with or without a layer. Before, all of these were drawn flat.

<img src="screenshots/ferry-swiftui-shadows.png" alt="A small SwiftUI window running through Ferry titled Shadows: a white Notes card with a soft shadow, a blue rounded square with a shadow below it, the word Glow in orange with an orange glow, and a white card holding a Put down button lifted on a larger shadow" width="340">

- **Lifted cards.** A card's shadow follows its rounded corners.
- **Offsets.** A shadow moved down or sideways is drawn there, outside the view.
- **Glows.** A coloured shadow with no offset draws a glow around text or shapes.
- **Changing shadows.** A button that lifts when pressed gets its bigger shadow, and the old one is cleared.

## Views drawn larger or smaller (freemac 1.422, Ferry 0.238.0)

SwiftUI apps that make a view bigger or smaller, such as a button that grows, a zoomed preview or a card picked out from the rest, now show it that way. The view is drawn to scale around its centre or the corner the app chose, its text, pictures and rounded corners grow or shrink with it, and the views around it stay where they were. A click anywhere on a grown view reaches it. Before, Ferry drew every such view at its own size.

<img src="screenshots/ferry-swiftui-scale.png" alt="A small SwiftUI window running through Ferry titled Scaled views: three cards with a star, the middle one drawn one and a half times as large and the right one smaller, a slider set to its highest, a large Pick me button under it, and the line Picked at 2.0x" width="340">

- **To scale.** A view drawn twice as large has text twice as large, and a rounded card keeps its rounded corners at the new size.
- **Nothing else moves.** The views around a scaled one are laid out as if it were its own size, as on a Mac.
- **Clicks.** The whole of a grown view takes clicks, and a shrunk one only its smaller part.
- **Growing and shrinking.** A view whose scale changes, such as one tied to a slider, is drawn at each new size, and at its own size again at a scale of one.

## Press and hold, and gestures made of two (freemac 1.421, Ferry 0.237.0)

More SwiftUI apps now load and answer the mouse. An app that asks for a press held for a moment, a card picked up by holding it and then dragged, a tap told where it landed, or two gestures joined into one, now works. Before, an app that used most of these didn't start at all, because Ferry lacked them.

<img src="screenshots/ferry-swiftui-hold-drag.png" alt="A small SwiftUI pinboard running through Ferry: a hint line reading Hold a card, then drag it, an orange card reading Moving Groceries being dragged across the board, and a teal Dentist card" width="340">

- **Press and hold.** A press held for its time acts; one let go too soon or moved away doesn't. The app is told as the press starts and stops, so it can show it.
- **Hold, then drag.** A drag that follows a held press starts only once the press is held.
- **A gesture's own state.** A value that follows a gesture while it is under way goes back by itself when the gesture ends, so a card drawn lifted settles when it is let go.
- **Gestures made of two.** Two gestures that happen together, one after the other, or one instead of the other, work, and so do taps told where they landed.
- **Pinch and turn.** A Mac trackpad's pinch and turn, which a PC's mouse doesn't make, are accepted, so an app that offers them loads and its other gestures work.

## Dragging, double clicks and placed views (freemac 1.420, Ferry 0.236.0)

SwiftUI apps can now be worked with the mouse the way they are on a Mac. A note on a board, a slider made by the app itself or a window's handle follows the mouse when dragged, and a view that waits for a double click acts on the second click, not the first. Views an app places at a point of their own, with .position, now go there. Before, a drag did nothing, a double click acted on the first click, and placed views piled up in the corner.

<img src="screenshots/ferry-swiftui-gestures.png" alt="A small SwiftUI board running through Ferry: a grey hint line reading Drag the note, double-click the star, a yellow Buy milk note dragged up and to the right, and a blue star in the corner with Stars: 3 under it" width="340">

- **Drags.** A drag starts once the mouse has moved a little, or at once where the app asks for that, and the app is told where the mouse is as it moves and when it is let go, measured as the app's view sees it. A button inside a view that can be dragged still takes its own click.
- **Double clicks.** A tap that needs two clicks waits for the second, and the first does nothing.
- **Placed views.** A view placed at a point is drawn with its centre there, and only the view itself, not the room around it, takes the mouse.
- **Extra gestures.** A tap or drag added alongside the views' own, or ahead of them, now works as any other.
- **Pictures.** A tap on a picture, such as a star or an icon, now reaches the app. Before, the picture kept the click.

## Typefaces and tints (freemac 1.419, Ferry 0.235.0)

SwiftUI apps can now pick their own typeface and colour their main buttons. A heading set in Georgia or another named face is drawn in that face, or in the closest one the system has, instead of the system font. Text in the serif design is drawn in a serif. A prominent button, such as an app's Save button, is filled with the accent colour, or with the colour the app tints it, and its words are white, as on a Mac. Before, it was drawn like any other button.

<img src="screenshots/ferry-swiftui-fonts-tints.png" alt="A small SwiftUI recipe card running through Ferry: a Lemon Tart heading in a serif face, an italic serif subtitle, a fixed-width baking line, an orange dot beside a saved count, and three buttons: an orange Save, a red Remove and a plain Share" width="340">

- **Faces by name.** A face the system has is used as it is. A well-known face it lacks is drawn in one like it: Georgia in a serif, Courier in a fixed-width face. A face the app brings in its bundle works too. A name nothing matches falls back to the system font, as on a Mac.
- **Tints.** tint() and accentColor() set on a view or a group of views colour the prominent buttons inside, and anything drawn in the tint colour.
- **AppKit too.** An AppKit button given a bezel colour is redrawn in it at once, with white words over a dark colour.

## Styled text (freemac 1.418, Ferry 0.234.0)

Text in SwiftUI apps now looks the way the app asks for. Words marked up with Markdown, such as "Press **Return** to *start*", show in bold and italic instead of with their asterisks, and code, struck-through words and links get their own look. A line through a finished item on a to-do list, an underline, spaced-out letters and raised text are drawn too. Before, all of these showed as plain text.

<img src="screenshots/ferry-swiftui-styled-text.png" alt="A small SwiftUI to-do app running through Ferry: a bold Today title, a grey line with bold and italic words, four checkboxes whose two ticked items are struck through in grey, a version line with a bold number and an orange italic word, a blue link beside struck-through words, and an underlined, spaced-out SALE" width="340">

- **Markdown in the app's own words.** Bold, italic, code, strikethrough and links in a text's own words are drawn as such, as on a Mac. A name or other value put into the text is shown as it is, and an underscore inside a word, as in file_name_here, stays a letter.
- **Texts joined together.** Two texts joined into one, such as "Version " and a bold "2.1", each keep their own look.
- **On the views around them too.** Italic, underline, strikethrough and spacing set on a group of views apply to the texts inside it. Bold keeps the size the text was given.

## Checkbox captions that wrap (freemac 1.417, Ferry 0.233.0)

A checkbox in a SwiftUI app whose caption is longer than its pane has room for now wraps the caption onto a second line under itself, as on a Mac. Before, the caption ran on past the edge of the window, cut off, and the pane grew wide enough to push other views in it, such as a switch beside its label, off to the side too.

<img src="screenshots/ferry-swiftui-checkbox-wrap.png" alt="A small SwiftUI settings pane running through Ferry: four checkboxes under Timer, two of them with long captions that wrap onto a second line, the box beside the first line" width="260">

- **Wrapped when it must be.** A caption that fits stays on one line; one that doesn't wraps at the spaces between its words, with the box beside its first line. `.fixedSize()` keeps a caption on one line, however long.
- **AppKit too.** A checkbox or radio button in an AppKit window set to wrap its words wraps its title the same way when its frame is tall enough for a second line.

## Scrolling from the keyboard (freemac 1.416, Ferry 0.232.0)

Page Up, Page Down, Home and End now scroll a scroll view, in AppKit and SwiftUI apps alike, when the view with the keyboard's focus doesn't use those keys itself. Before, they did nothing there, so a long settings pane, a picture or a form could only be moved with the mouse.

<img src="screenshots/ferry-swiftui-scroll-keys.png" alt="A small SwiftUI test app running through Ferry: a Notifications list of apps with checkboxes, moved two pages down with the Page Down key, so Home to Dictionary show and the focused Calendar checkbox at the top is out of view" width="380">

- **A page at a time.** Page Down and Page Up move by the height of the scroll view, keeping a little of the last page in view so the eye can follow. Home and End go to the top and the bottom.
- **Only keys left over.** A text view or a list that uses these keys itself, to move its cursor or its selection, still gets them first. A key with Shift, Control, Option or Command held is not taken.
- **Focus stays.** A focused control scrolled out of sight keeps the focus, as on a Mac, so the keys go on working and typing still reaches it.

## Jumping to a row in SwiftUI scroll views (freemac 1.415, Ferry 0.231.0)

SwiftUI apps move their scroll views with `ScrollViewReader`: a chat or a log shows its newest line, a list shows the row just picked, a Back to top button goes to the top. Ferry handed apps a reader that did nothing, so those jumps never happened. They work now.

<img src="screenshots/ferry-swiftui-scroll-to.png" alt="A small SwiftUI test app running through Ferry: a log of 60 steps with First, Step 30 and Latest buttons above it; Step 30 was pressed, so the log has jumped to step 30, highlighted in the middle of the list" width="420">

- **By identity.** A row is found by its `ForEach` element's id or by an `.id(...)` given to it, inside the nearest scroll view around it.
- **Anchors.** With an anchor such as `.top`, `.center` or `.bottom`, that point of the row lines up with the same point of the scroll view, as far as the scroll view can go. With no anchor, the scroll view moves only as far as it must for the row to show, and not at all when it already shows.

## Scroll views that scroll sideways (freemac 1.414, Ferry 0.230.0)

SwiftUI scroll views made to go sideways, `ScrollView(.horizontal)`, now scroll left and right. Before, Ferry treated every scroll view as one that goes up and down, so a row of items wider than the window was squeezed into it or cut off at its right edge. Apps use these for rows of pictures, colours, tags and tabs.

<img src="screenshots/ferry-swiftui-scroll-sideways.png" alt="A small SwiftUI test app running through Ferry: a row of colour swatches from Orange to Teal, scrolled part of the way along with the mouse wheel, the Red swatch out of view to the left" width="520">

- **Sideways.** A touchpad's swipe left or right moves the row, no further than either end. A row that only goes sideways is as tall as what is in it, as on a Mac.
- **A mouse's wheel.** Most PC mice only turn up and down. Over a row that only goes sideways, with nothing under the pointer that goes up and down, the wheel moves the row instead, so mouse users can reach the end of it too.
- **Both ways.** A scroll view made to go both ways, `ScrollView([.horizontal, .vertical])`, gets its content at its full width and height and scrolls in both.

## Scroll views in SwiftUI apps (freemac 1.413, Ferry 0.229.0)

SwiftUI's scroll views, lists and grouped forms now scroll with the mouse wheel or a touchpad. Before, Ferry laid them out at their full length and never moved them, so whatever ran past the bottom of the window was out of reach. CodeEdit's list of themes is now there to the end, with its Import button.

<img src="screenshots/ferry-codeedit-settings-themes-scrolled.png" alt="CodeEdit's settings window running through Ferry on its Themes page, scrolled to the end of its list: light and dark themes from High Contrast (Light) to Solarized (Dark), each with its colours, and the Import button below them" width="600">

- **Scrolling.** A turn of the wheel over a scroll view moves what is in it, three lines a notch, or by as much as a touchpad moves. It goes no further than either end. With one scroll view inside another, the inner one moves first, and the outer one once the inner one can go no further that way.
- **Edges.** What scrolls out of view is cut off at the scroll view's edges, so it no longer draws over a header or a toolbar above it. Rows wholly out of view are hidden, and a click where a row doesn't show goes to whatever is there instead.
- **Hovering.** When rows move under a still pointer, the row now under it lights up and the one that moved away doesn't stay lit, as on a Mac. This works for scrolling in AppKit apps too.
- **Wheel events an app makes.** An app can build a wheel event and turn it into an NSEvent, as some mouse tools do. That now gives a scroll event, in lines or points.

Pages longer than the window scroll since 1.413, and rows wider than their view scroll sideways since 1.414.

## Settings windows in SwiftUI apps (freemac 1.412, Ferry 0.228.0)

CodeEdit's Settings… item crashed it, and most of the items in its menus were missing. Both now work: Cmd-comma opens its settings window, and the sidebar there picks each page.

<img src="screenshots/ferry-codeedit-settings-general.png" alt="CodeEdit's settings window running through Ferry on its General page: a sidebar of pages from General to Language Servers on the left, and settings for appearance, file icons, tab bars, issues, saving and the window on the right" width="600">

<img src="screenshots/ferry-codeedit-settings-text-editing.png" alt="CodeEdit's settings window on its Text Editing page, chosen in the sidebar: indent and tab widths, line wrapping, the gutter and minimap, the font, its size and weight, line height and bracket highlighting" width="600">

- **Commands in a group.** A SwiftUI app lists its menu commands in code, and can wrap some in a group or put them behind an if. CodeEdit puts nearly all of its commands in a group, and its Source Control menu behind an if. Ferry only read commands listed one after another, so these were dropped. Groups, ifs and ifs with an else are now read like any other list.
- **Finding a window by its name.** A window a SwiftUI app opens for one of its scenes carries that scene's id as its identifier, and an app can look for it among its windows by that. CodeEdit opens its settings and then does just that, stopping if none is found; Ferry's windows had no identifier, so it stopped. They now carry it. The app menu is also named from the app's bundle, as on a Mac (CodeEdit, not the CodeEditApp its code calls itself).
- **Sidebars of links.** A settings sidebar is often a list of links to values, each a page, and a click makes that value the list's selection. Ferry drew the links but forgot their values, so a click did nothing. Each link is now a row the list can choose, shaded when it is chosen.
- **Room for the page.** CodeEdit puts an invisible item 10 points wide with no height of its own in the window's toolbar. Ferry let it stretch, so it took half the window and the pages started halfway down. A toolbar is now only as tall as its items need. A window that grows to fit what it shows stops at the screen's size and moves up to stay on it: CodeEdit's list of themes had made the window taller than the screen. Pages longer than the window scroll since 1.413.

`FERRY_SWIFTUI_SCENES=1` prints what Ferry made of a SwiftUI app's scenes and their command groups, and with `FERRY_KEY_TRACE=1` a key shortcut nothing took also prints how many menus the main menu has.

## Gestures in Mac apps (freemac 1.411, Ferry 0.227.0)

A Mac app can ask to hear about a click, a double click, a long press or a drag on a view by attaching a gesture recognizer to it, instead of handling the mouse itself. IINA uses them in its player window. Ferry had the classes, so these apps opened, but the recognizers never fired. They now follow the mouse.

- **Clicks, presses and drags.** A click recognizer fires when the button comes up after the number of clicks it waits for, and gives up if the mouse moves away first. A press recognizer fires once the button has been held for its time, and gives up if the mouse wanders too far or comes up too soon. A pan recognizer starts once the mouse has moved, and reports how far it has gone and how fast. Each can be set to the left, right or other buttons, and an app can write its own kind.
- **Who gets the press.** A recognizer watches presses on its view and on the views inside it. Once one has started, the rest of the press is its own and the view under the mouse gets no more of it, as on a Mac. A recognizer can ask to hold the mouse down back from the view until it gives up, so a view under a double-click recognizer doesn't act on the first click.
- **The app's say.** An app's delegate can keep a recognizer from trying or from starting, and an app can turn one off, which cancels it if it is under way. The app's action hears each step: begun, changed, ended or cancelled.

## Movies in Mac apps (freemac 1.410, Ferry 0.226.0)

HandBrake's preview window has a Live Preview button that encodes a few seconds of the video with the chosen settings and plays them back. It plays through AVFoundation's player, which Ferry didn't have, so nothing happened. It now plays: pause and play, the time bar, rewind, the end of the clip and the Tracks menu all work.

<img src="screenshots/ferry-handbrake-live-preview.png" alt="HandBrake running through Ferry with its preview window playing a clip of a test pattern; the player's controls show a pause button, 00:02.800 played and 00:02.219 left, and a Tracks menu" width="700">

- **The player.** A Mac app opens a movie as an asset, wraps it in a player item and hands that to a player, which draws into a player layer. Ferry now has those classes and the calls apps use with them: loading an asset's duration and tracks in the background, the item's status and size, seeking with a handler that says whether the seek finished, play and pause, the volume, observers called as the time goes by or at chosen times, and the notice that the movie reached its end. An app that watches these values with key-value observing hears each change.
- **Decoding on the Linux side.** The movie is opened and decoded by GStreamer, as other Linux players do. Frames come back as pictures for the layer, sized and placed by its gravity, and the sound goes to the PC's speakers. What plays depends on the GStreamer plugins installed: on a plain install that is WebM (VP8 or VP9 video with Vorbis or Opus sound). HandBrake previews in the format chosen for the encode, so its preview plays when that is WebM. H.264 and AAC need GStreamer's libav plugins. A file that can't be played fails with an error the app shows, as on a Mac.
- **Tracks with no language.** A track whose file names no language reports und, the code for an undetermined one, as on a Mac. HandBrake had crashed looking up the name of a missing language.
- **Light on dark.** HandBrake's picture controls (Live Preview, Crop, Scale To Screen) sit on a dark panel it gives a dark appearance. Ferry drew controls light on dark only in a HUD window, so these buttons came out white with white titles. Controls in any view with a dark appearance, chosen by the app, its window or a view around them, are now drawn light on dark, which also fixes push buttons in an app set to dark.

<img src="screenshots/ferry-handbrake-picture-controls.png" alt="HandBrake's preview window with its picture controls showing: Source and Output 640 by 360, a slider, and grey Live Preview, Scale To Screen and Crop buttons with light titles" width="500">

## Stats's setup window (freemac 1.409, Ferry 0.225.0)

The first time Stats runs, it opens a setup window: a welcome page, a choice of which readings to show in the menu bar, start at login, how often to look for updates, and a last page. Through Ferry the window was empty, with the Previous and Next buttons at the top. It now looks as it should, page by page.

<img src="screenshots/ferry-stats-setup-welcome.png" alt="Stats's setup window running through Ferry: Welcome to Stats, the Stats icon and a line of thanks in the middle, and Previous and Next buttons at the bottom" width="500">

<img src="screenshots/ferry-stats-setup-presets.png" alt="Stats's setup window on its Select preset page: Default chosen, with Basic, Recommended and Extended below it, each with a preview of its menu bar readings" width="500">

- **Room for a view with no size of its own.** Stats builds the window as a column: a holder for the page, which has no size of its own, above a footer 60 points tall. A Mac gives the holder the room the footer leaves. Ferry left it at no height, so the page had nowhere to show and the footer sat at the top. Such a view now takes the room left over, and a grid view in a row is as wide as the row, placing its content by its own settings (Stats centres its welcome page that way).
- **A column's own height.** The footer, a row of two buttons, is held 60 points tall. A row inside a column now keeps a size it is held to, instead of only its buttons' height.
- **App icons at their size.** The welcome page shows the app's icon, from its asset catalogue. An icon's set holds pictures from 16 to 512 points; Stats's also keeps its 1024-pixel picture at 1x. Ferry took that as the icon's size, which made the page 1024 points wide. The icon is now as big as its biggest picture at 2x.
- **Picture buttons with titles.** The last page has a row of small picture buttons whose titles only name them. A button too small for both its picture and its title now shows the picture whole and cuts off the title, as on a Mac, instead of a sliver of each.

<img src="screenshots/ferry-stats-setup-done.png" alt="Stats's last setup page: The configuration is completed, a short message, a row of five small round picture buttons, and Previous and Finish" width="500">

## Documents opened from the desktop (freemac 1.408, Ferry 0.224.0)

Double-clicking a document on the desktop, or choosing an app with Open With, now opens it in a Mac app the way a Mac's Finder does: the app is asked to open the file, rather than finding the file's name on its command line.

<img src="screenshots/ferry-blockbench-opened.png" alt="Blockbench running through Ferry with robot.bbmodel opened from the desktop: a blue cube on a red one in the 3D view, and body and head listed in the outliner" width="560">

- **An open request, not words.** Some apps read their command line themselves and tell AppKit to leave it alone, as Electron apps do, so a file named there never opened: Blockbench showed its start screen instead of the model. The desktop now hands the files over in an open request, which reaches the app however it treats its command line. A program the app starts doesn't open them again. An app whose program is a script still gets the files as words.
- **Electron apps from the desktop.** The desktop starts a Mac app by its program's path, inside the app. Ferry now sets such an app up as the app it is, as it does when started by the app's own path. Before, an Electron app opened from the desktop went without its switches for running with no Mac sandbox and drawing in software, and stopped at once.
- **`ferry --open`**, the Mac's `open`, sends files the same way.

## Feed icons in NetNewsWire's articles (freemac 1.407, Ferry 0.223.0)

NetNewsWire puts the feed's icon at the top right of each article. Through Ferry it showed a broken picture there. Two gaps, which other apps share, plus two more found along the way.

<img src="screenshots/ferry-netnewswire-header.png" alt="NetNewsWire running through Ferry: a test feed called freemac notes selected in the sidebar, its two articles in the timeline, and the article Ferry runs Mac apps open, with the feed's globe icon at the top right of the article, beside the feed's name" width="560">

- **TIFF pictures in web views.** A program can serve pages and pictures to its web view itself, over a URL scheme of its own. NetNewsWire serves the feed icon so, as TIFF bytes, the usual way to get an AppKit image's bytes. A Mac's WebKit shows TIFF; WebKitGTK doesn't, so Ferry now hands such a picture to it as PNG.
- **Views laid out before they're drawn into a picture.** A program can draw a view into a picture with cacheDisplayInRect:toBitmapImageRep:. The view is now laid out first, as a window's views are before they draw. NetNewsWire's icon view places its image in its layout, so the picture came out empty.
- **FERRY_SCHEME_TRACE=1** prints what each answer over a program's own scheme holds: its size, its type and its first bytes.
- **Tall text boxes start at the top.** NetNewsWire's New Feed sheet has an address box a few lines tall. While the address was typed it sat in the box's middle, then jumped to the top. A box with room for more than a line now shows its text from the top either way, as on a Mac; a box one line tall keeps its line in the middle.

<img src="screenshots/ferry-netnewswire-new-feed.png" alt="NetNewsWire's New Feed sheet running through Ferry, with an address typed into the tall URL box, the text at the top of the box level with its label, and the Name and Folder fields and the Cancel and Add buttons below" width="500">

- **JavaScript that waits.** WKWebView's `callAsyncJavaScript:arguments:inFrame:inContentWorld:completionHandler:` runs a piece of JavaScript as an async function. The arguments arrive as named values (strings, numbers, dates, arrays, dictionaries and null), a promise it returns is waited for, and a throw or a rejection comes back as an error. It can run in the page's world or in one of the program's own.

## Standard menus for SwiftUI apps (freemac 1.406, Ferry 0.222.0)

A SwiftUI app's main menu is now laid out as SwiftUI lays out a Mac app's. Before, it had the app menu and the app's own menus only.

- **The standard menus.** The app menu, File, Edit, View, the app's own menus, Window and Help, each with the items a Mac puts there: About, Hide, Hide Others, Show All and Quit; New Window (for an app with a window group) and Close; Undo, Redo, Cut, Copy, Paste, Delete and Select All; Enter Full Screen; Minimize, Zoom and Bring All to Front; and the app's Help. A Format menu shows when the app adds to it. Their keys work as on a Mac, and in freemac's menu bar Topline shows them.
- **The app's command groups in their places.** An app adds to these menus with CommandGroup, before the standard items in a place, after them or instead of them. Ferry dropped those groups before. CodeEdit puts its Settings… there, in place of the app menu's own, so it was in no menu and Cmd-comma did nothing.
- **Sidebar and toolbar commands.** SidebarCommands adds Show Sidebar to View, and ToolbarCommands Show Toolbar and Customize Toolbar….

## Two-line titles and pop-ups that keep their height (freemac 1.405, Ferry 0.221.0)

Two gaps in Hex Fiend's settings window, which other apps share.

<img src="screenshots/ferry-hexfiend-settings.png" alt="Hex Fiend's settings window running through Ferry: General, Binary Templates and Comparison sections, each pop-up at its own height, and the last checkbox's title on two lines, Skip one-byte matches between, then different bytes" width="300">

- **Titles on more than one line.** A button title can have a line break in it. It is now drawn a line at a time, one under the other, and the button is as wide as its widest line and as tall as its lines. Hex Fiend's last checkbox was drawn as one long line, cut off at the edge of the window.
- **Pop-ups keep their height.** A pop-up button keeps to its height unless a nib or the app says otherwise, as on a Mac. A window whose controls need a little less room than it has now becomes smaller to fit them; before, the one control in it that would give stretched. Hex Fiend's last pop-up was twice its height.

## Room to wrap (freemac 1.404, Ferry 0.220.0)

Three small gaps in apps that already worked, each about how much room a view is given.

<img src="screenshots/ferry-textmate-projects.png" alt="TextMate's Projects settings running through Ferry: the file browser options, the document tab options, and the Exclude, Include and Non-text file patterns, each in a field as wide as the pane" width="420">

- **Widths held by constraints, in a grid.** A view with no natural width, such as an editable text field, can be held to a width by a constraint on itself or by one tying its width to another view's. A grid view now places it at that width rather than at the width its frame happened to have. TextMate's Exclude, Include and Non-text pattern fields were a quarter of their width.
- **Labels in a stack.** A wrapping label in a stack of views one above the other, with no width chosen for it, is as wide as its text up to the stack's width, and wraps there. GitUp's commit message wrapped after two words in Quick View.
- **Selected labels keep their lines.** A label that can be selected but not edited drew as a single line while it was selected. TextMate's notes in its Terminal settings did.

## Find in TextMate, and layout that settles (freemac 1.403, Ferry 0.219.0)

TextMate's Find window, which the compatibility list had as untried, now works: Find, Replace All, and Find All with each match listed under its file. Its Preferences panes all open. The fixes reach other apps too.

<img src="screenshots/ferry-textmate-find.png" alt="TextMate running through Ferry: a C file with line numbers 1 to 7 and search marks beside the lines that match, and the Find window with count in its Find field and its three matches listed under demo.c, with Found 3 results for count below them" width="420">

- **Layout that settles.** When the constraints of a window are solved, the views they move can tell others, and a view whose natural size depends on another may change its size while the solve is still running. That change was lost until something else asked for a new layout. Now the constraints are solved again, up to twice more, as on a Mac. TextMate's line numbers, which follow the height of the text beside them, showed only the first line until a click.
- **Find window.** Toggle buttons with attributed alternate titles (shown while the toggle is on), fields in a grid that size only their height (they take their cell's width), and a status button whose new title widens it in its stack view.
- **Find All.** An outline item is asked whether it can be opened at the moment it is opened, not only when it was added. TextMate adds each file before the matches found in it. A label now draws the runs of an attributed value, so each match shows in bold.
- **Escape.** In a text field, Escape presses a button whose key is Escape; if there is none, it goes on up the responder chain, and a panel with a close button closes. TextMate's Find window closes with it.
- **Cells that measure first.** `calcDrawInfo:` on cells and `calcSize` on controls, which Vienna's tab bar calls; Vienna closed at launch without them.

## Labels on one line and more to share with (freemac 1.402, Ferry 0.218.0)

Two problems Transmission showed, which other apps share.

<img src="screenshots/ferry-transmission-add.png" alt="Transmission's Add Torrent window running through Ferry, with Download to, Group and Priority each on one line beside their controls" width="420">

- **Labels stay on one line.** Ferry's interface font is a little wider than a Mac's, and an app's window leaves a label no more room than a Mac needs. A label set to wrap could then break over two lines in a space made for one: Transmission's "Download to:" did, and "Group:" lost its colon to a line it had no room to show. Now a wrapping label whose frame holds one line, and whose text is at most about a tenth too long for it, stays on one line, narrowed a little to fit. A label far too long, or one with room for more lines, wraps as before.
- **Copy and Set Desktop Picture.** The Share menu offers two services that need no other program: Copy puts the shared items on the clipboard, and Set Desktop Picture, for one picture file, makes it the desktop picture. Email is still there wherever a mail app can be opened. Transmission's Share button had shown "Nothing to share with" where none could; it now offers Copy for the torrent file.

## Menu badges, the text cursor view, help and funopen (freemac 1.401, Ferry 0.217.0)

Smaller pieces that apps written for newer macOS versions, and older C code, look for.

<img src="screenshots/ferry-menu-badges.png" alt="A pull-down menu drawn by Ferry with badges at the right of its items: Inbox with 5 new, Software Update with 3 updates and Warnings with 1 alert, and Preferences with its shortcut; above it, a text cursor drawn by NSTextInsertionIndicator after Hello, freemac" width="420">

- **Menu item badges (`NSMenuItemBadge`).** A count or a short text at a menu item's right, such as "3 updates", "5 new" or "1 alert", or any text an app gives. The in-window menus show it where they show a shortcut, and make room for it.
- **The text cursor as a view (`NSTextInsertionIndicator`).** Text views written for macOS 14 and later make one and move it to where the typing goes. It draws as a rounded bar in the cursor colour, or the colour the app sets; it shows while its window is the key window, or always or never as the app asks. With the class missing such a text view had no cursor.
- **Help.** There is no help viewer here, so the Help menu's help item, and an app that opens a page of its help, show what a Mac shows for an app with no help book: a message that help isn't available for it. Before, the item did nothing. Context help set on views is kept, and context help mode can be turned on and off.
- **SwiftUI's `ShareLink`.** Pressed, it now opens a menu of the sharing services that take its item (Email, where a mail app can be opened) with Copy at the end, rather than only copying the item.
- **`funopen`.** A stream whose reads, writes, seeks and close are the program's own functions, which C code uses to read and write compressed files or memory through stdio; `fropen` and `fwopen` too.

## A column browser, network shares and sharing (freemac 1.400, Ferry 0.216.0)

Three pieces of AppKit and its neighbours that apps had found missing, among them Double Commander, which asked for all three when it started.

<img src="screenshots/ferry-nsbrowser.png" alt="A column browser drawn by Ferry's NSBrowser: Documents chosen in the first column, Projects in the second, plan.md chosen in the third, with folder and file icons, arrows beside the folders and the chosen path shown below" width="600">

- **The column browser (`NSBrowser`).** The Finder-style browser in columns: choosing a folder opens its contents in the next column and scrolls to it, choosing a file ends the path there. It takes its contents from a delegate in any of the ways apps give them: as items in a tree, as a number of rows with each cell filled in as it is shown, or by filling in a whole column at once. The arrow keys move up and down a column and left and right between them, a double click sends the double-click action, and the path can be read or set as text with its separator (`/Documents/Projects/plan.md`) or as index paths. Columns can have titles; reloading a column keeps what was chosen in it. A browser in an app's nib file reads its settings from there.
- **Network shares (`NetFS`).** Apps that connect to a server ask NetFS to mount it. Ferry mounts smb (and cifs), nfs, ftp, sftp and WebDAV shares through this system's own GIO, as the Files app does, answering its questions for the user name and password it was given, and hands back the folder the share is under. A share that is already mounted is found rather than mounted twice. Errors come back as the numbers apps expect: a wrong password, a server that can't be reached, or a kind of share that isn't supported (AFP). A request can be made in the background and cancelled.
- **Sharing (`NSSharingService` and the Share picker).** The Share button and menu apps put in their toolbars and menus. On freemac the one service is Email: it opens the user's mail app with a new message through `xdg-email`, with text and links in its body and files, and pictures saved as PNG, attached. It is offered only when a mail app can be opened that way. The picker shows the services as a menu, the app's own services among them, and tells the app which was chosen; the toolbar's Share item and the standard Share menu item work the same way.
- **Tests.** appkit_browser goes through choosing, paths, the keys, clicks, reloading and titles; foundation_netfs mounts through a stand-in for GIO, so no network is used; appkit_sharing sends through a stand-in for the mail app.

## CodeEdit with a project and its terminal (freemac 1.399, Ferry 0.215.0)

CodeEdit 0.3.6 now opens a project folder from its official download, not only a single file. Named at launch, the folder opens in a project window: its files in the navigator on the left, a file opened by a click in a tab (another click moves to another file) with a jump bar above it, the editor with line numbers, syntax colours and a minimap, and the line and column of the cursor at the bottom. Edits save with Ctrl+S. The terminal at the bottom of the window starts a shell in the project's folder, and running `python3 hello.py` there printed what the edited file says. It was run with no network.

<img src="screenshots/ferry-codeedit-project.png" alt="CodeEdit running through Ferry with a project folder: the file tree with README.md and hello.py, README.md open in a tab with its line numbers, and the cursor's line and column in the status bar" width="600">

<img src="screenshots/ferry-codeedit-terminal.png" alt="CodeEdit's built-in terminal under the editor, where python3 hello.py printed Hello, freemac! and edited in CodeEdit" width="600">

- **The editor's height.** CodeEdit sets its tab bar and jump bar on the editor with `safeAreaInset`. Ferry stacked the two, so each took half the pane. A bar set this way now takes its own height and leaves the content the rest; content that ignores the safe area on that edge, as CodeEdit's editor does, runs on under the bar.
- **Text under the tab bar.** The editor's scroll view is given a top inset as tall as the bars over it. Ferry's clip view had no content insets, so the first lines sat under the tab bar. It now starts the document below the inset and can still scroll to its end; the line numbers, which float beside the text, move with it.
- **Opening the terminal.** The terminal is a pane that appears in a split view. Ferry kept a split view's panes by their place, so the new pane took the old content pane's place and showed it again. Views in a list or split view are now kept by what they are, as SwiftUI does.
- **A blank terminal.** SwiftTerm reads its shell through a dispatch I/O stream channel. Ferry's channel waited for the whole length asked for before handing anything over, so the shell ran but nothing it printed showed. A stream read now hands over each piece as it arrives.
- **Moving between files.** CodeEdit makes its editor anew for each file by giving it the file as its `.id`. Ferry ignored a change of id, so choosing README.md showed hello.py's text still. A new id now starts the view afresh. Going back to hello.py then crashed: the file's text storage still named the closed editor as its delegate, which Ferry held as a plain pointer. A text storage's delegate is weak now, as on a Mac. The line and column at the bottom stayed on the first file's cursor too, as `onReceive` kept listening to the first publisher it was given; it now follows the one it is handed.
- **Not tried.** Its settings window (its menu couldn't be used on the test display), extensions, which need ExtensionKit, source control, and Clone Git Repository, which is online. The terminal's row in the list beside it shows as an edit field.

## SwiftBar (freemac 1.398, Ferry 0.214.0)

SwiftBar 2.1.1 works from its official Mac download. It runs the scripts in a plugin folder you choose and shows what they print as menu bar items: the first line in the menu bar, the lines after `---` as its menu, `--` for a submenu, and settings after a `|` such as `bash=` for a command a click runs. A script's file name says how often it runs (`clock.5s.sh` every 5 seconds). It is written in Swift, its menus in AppKit and its settings in SwiftUI. On freemac its items show in the menu bar beside the clock, as other apps' do, and their menus open from there. It was run with no network, and its update check was answered Don't Check.

<img src="screenshots/ferry-swiftbar.png" alt="SwiftBar running through Ferry: a clock script's time in the menu bar with its menu open, showing today's day, a Café list item, a Disk submenu, when it last updated and SwiftBar's own submenu" width="480">

<img src="screenshots/ferry-swiftbar-plugins.png" alt="SwiftBar's settings on its Code Plugins pane, the clock plugin chosen, with its name, description, author, version and schedule" width="600">

- **Starting.** SwiftBar asks for `Date.now` and makes a timer publisher for each plugin directly, with a tolerance; Ferry had neither, so it stopped at launch.
- **"Updated 5 seconds ago".** Each menu ends with how long ago its script ran, written by `RelativeDateTimeFormatter`, which Ferry lacked, so the line read only "Updated". It is in now, with its full, short, abbreviated and spelled-out styles and the named forms such as "yesterday".
- **Its settings.** The Code Plugins pane is a split view of SwiftUI views. The chosen plugin is marked with a list row background, which Ferry ignored; the folder button showed a character standing for a folder rather than the symbol; and its labels, which grow with their rows, were squeezed until "About Plugin" wrapped a letter at a time. All three are fixed, and its toolbar and help button have symbols of their own.
- **Shortcut Plugins.** This pane, a table of plugins made from Shortcuts, closed the app: it uses a sortable table column titled with a string, a confirmation dialog titled with a string and `colorMultiply`, none of which Ferry had. All three are in, and the pane shows its table with Name sorted and its Delete and Add buttons; the Advanced and About panes show too.
- **Not tried.** Adding a shortcut plugin (Shortcuts is a Mac app), streamable and ephemeral plugins, and the plugin repository, which is online. The colour a script gives a menu line isn't shown, as Linux menus have no colours.

## MacVim (freemac 1.397, Ferry 0.213.0)

MacVim release 184, the Mac version of the Vim text editor (Vim 9.2), works from its official Mac download. Its editing worked from freemac 1.270; this time its settings, panels and tab buttons were tried too. It is an AppKit app in Objective-C. Each window's Vim runs as a separate process that talks to the app over Distributed Objects, and the app draws the text with Core Text. A file named at launch opens in its window; typing, saving with :w, syntax colours, tabs with their close and new tab buttons, splits and mouse clicks all work, and accented letters type as they should. Command-comma opens its settings window, whose toolbar switches between its General, Appearance, Input and Advanced panes. Command-O opens a file through the Open panel, :set guifont=* opens the font panel, and Command-Q asks first when tabs are open, then quits. It was run with no network, with its update checks off.

<img src="screenshots/ferry-macvim.png" alt="MacVim release 184 running through Ferry: two tabs, the second split side by side, hello.py in syntax colours on the left and notes2.txt on the right, each with a status line" width="600">

<img src="screenshots/ferry-macvim-settings.png" alt="MacVim's settings window on its Appearance pane: dark mode set to Automatic, window appearance check boxes, a tab colours menu, full screen, font and command line options" width="480">

- **Tab buttons.** MacVim draws each tab's close button and the new tab button as an image whose handler draws the symbol and then fills over it with SourceAtop, which tints only what is already there. The handler drew straight onto the page under the image, so the fill tinted everything and each button was a black square. A handler now draws on a layer of its own, as on a Mac.
- **The settings window.** MacVim's settings controller loads a nib that holds only its panes and makes its own panel in windowDidLoad. Ferry sent windowDidLoad only when the nib connected a window, so nothing showed; now a nib that loads is followed by windowDidLoad either way.
- **Font panel.** Vim's :set guifont=* sends Show Fonts to no one in particular, and nothing in the app answers it. It now reaches the font manager, so the panel opens, and the font picked there goes to Vim.
- **Not tried.** Full screen, printing, and the Input and Advanced settings in use.

## Freeplane (freemac 1.396, Ferry 0.212.0)

Freeplane 1.13.5, the mind-mapping app, works from its official Mac download. It is written in Java and carries its own Java runtime (OpenJDK 21), whose Mac toolkit draws its Swing windows on AppKit; its parts load as OSGi bundles. It opens with a template picker, then a map with one node in the middle. Tab adds a child to the chosen node and Return a sibling, and typing names it; the outline of the map runs down the left. Command-S saves the map as a .mm file through Swing's Save dialog in the Mac look, and Command-O opens one again. At its next start it opens the map it had open. It was run with no network, with its update check and bug reports turned off.

<img src="screenshots/ferry-freeplane.png" alt="Freeplane 1.13.5 running through Ferry: the map Plans with the root New Mindmap, the branches Groceries and Work, and Finish report and Call the café under Work, with its toolbars above and the map's outline on the left" width="600">

<img src="screenshots/ferry-freeplane-save.png" alt="Freeplane's Save dialog, drawn by Swing in the Mac look, naming the map in the home folder with Maps (*.mm) as the format" width="600">

- **Java's start.** Java's toolkit queues its start on the main run loop, and one of its blocks sends [NSApp run] again. Ferry ran the queued blocks as one batch, so the ones after that block waited for a loop that never returned; now each block is taken off the queue just before it runs, and run sent while the app runs returns at once, as on a Mac.
- **Font names.** Java keeps a table of fonts by name and later looks a font up by a name that only an earlier list held. Each PostScript name is now one kept string, from the font list and from Core Text alike, so that lookup works rather than spinning for ever.
- **Cursors.** Java asks NSCursor for its wait, move, corner-resize and drag cursors by name before it shows one, and a missing one stopped whatever showed it: Freeplane's wait cursor kept it from opening any map. NSCursor now has them all.
- **Not tried.** Scripting, export, printing, and its AI add-on, which needs the network and was left off on purpose.

## Synfig Studio (freemac 1.395, Ferry 0.211.0)

Synfig Studio 1.4.5, the 2D animation program, works from its official Mac download. It is written in C++ with GTK 3, which draws its windows through Quartz and sets its text with Pango on Core Text. The tools sit in a box on the left, the canvas in the middle, the layers and their parameters on the right and below, and the timeline at the bottom. In animation mode, a red frame round the canvas, moving a shape at another frame adds a waypoint, and the frames between move smoothly. File > Preview plays the animation in its own window, and File > Render writes it out, as an animated GIF here. It was run with no network.

<img src="screenshots/ferry-synfig.png" alt="Synfig Studio 1.4.5 running through Ferry: a white circle on the checked canvas at frame 30, its Circle layer chosen, its parameters below with the origin animated, and two waypoints on the timeline at frames 0 and 48" width="600">

<img src="screenshots/ferry-synfig-preview.png" alt="Synfig's preview window playing the animation, the white circle on grey, with play controls and a Fit zoom menu below" width="600">

- **A launcher that runs a script.** Synfig's launcher runs a shell script with system(3), and the script sets GTK's paths before it starts the real program. The shell now gets the program's own settings, and a Mac program it starts gets the app's values back, with the script's own winning where it set one.
- **Fonts kept apart.** The script also points fontconfig at the app's own settings. Those stay with the app now; they reached the fonts Ferry draws with too, and every menu came out in a serif face.
- **Right side up.** GTK asks how big one point is in device space and divides by it. Through a flipped transform that came back negative, so every window drew upside down, off its edge, and showed blank. A size now stays positive.
- **Letters, not boxes.** Pango asks a font descriptor which characters its font has, and drew everything else as a box. Descriptors list them now. Asked for a family alone, they give its Regular face, and a family's faces list lightest first, which keeps Pango off Inter Thin.
- **Invisible marks.** GTK puts a left-to-right mark in every time it shows. Marks like it now count as in every font and take no glyph, as on a Mac, so the file dialog's times read 02:25, not 02 :25 with a box.
- **Locale.** Synfig's C++ library needs the en_US.UTF-8 locale, which freemac generates; without it Synfig stops at start with a runtime error.

## Tux Paint (freemac 1.394, Ferry 0.210.0)

Tux Paint 0.9.35, the drawing program for children, works from its official Mac download. It is written in C with SDL 2, draws its text with Pango, and loads its magic tools as plug-in libraries. Its tools run down the left: paint, stamps, lines, shapes, text, fill and magic; colours run along the bottom, and Tux the penguin gives tips under the canvas. Save puts the drawing in its own folder, and the Open screen shows each saved drawing as a thumbnail to open again or export to Pictures. It was run with no network.

<img src="screenshots/ferry-tuxpaint.png" alt="Tux Paint 0.9.35 running through Ferry: a black zigzag, the words Café÷ñ in purple, a box painted blue, filled yellow and dark blue, and a penguin stamp, with Tux saying the image has been saved" width="600">

<img src="screenshots/ferry-tuxpaint-open.png" alt="Tux Paint's Open screen with a thumbnail of the saved drawing and its Open, Slides, Template, Export, Erase and Back buttons" width="600">

- **Characters past ASCII.** A Mac program reads the C library's table for ASCII, but asks the library about any wider character: is it a letter, a digit, printable. Ferry answered no for all of them. Tux Paint looks for a locale where ÷ prints, so it warned at start that it found none, and its text tool dropped every accented letter. Ferry now asks the locale, and changes case past ASCII too, so é, ñ and ÷ type as they should.
- **Printing.** With no printer set up, Tux Paint says that none is available, which is right.

## OpenBoard (freemac 1.393, Ferry 0.209.0)

OpenBoard 1.7.7, the interactive whiteboard for schools, works from its official Mac download. It is a Qt 6 app written in C++. Its board fills the screen; the pens, highlighter, eraser, shapes and text sit in a palette at the bottom, colours and line widths along the top, and the page list on the left shows each page as a thumbnail. Documents mode lists the lessons, and a lesson exports as a PDF. Its hints open as a web page drawn by Qt WebEngine. It was run with no network, and its update check was unticked in Preferences.

<img src="screenshots/ferry-openboard.png" alt="OpenBoard 1.7.7 running through Ferry: a house drawn in blue with a red door and window, a black sun and a black line for the ground, and the page list open on the left with the page's thumbnail" width="600">

<img src="screenshots/ferry-openboard-hints.png" alt="OpenBoard's Hints and tips page, Welcome to OpenBoard, open over the board with its Visible next time box" width="600">

- **Windows four times faster.** Qt draws each window as one picture over the whole window, and its shader asks the 2x2 quad of pixels for the texture's level, though the picture has only one. A function that waits for its quad ran every pixel on its own small stack, switching between them. A function whose only exchange is for a texture's level now runs its pixels one after another, and draws a quad again with its pixels waiting for each other only if a sample did need its level. A plain 8-bit texture of one level is read directly, to the same colours, and a large picture is shared out between workers even when it is only two triangles. Pen strokes now follow the hand.
- **Older file calls.** OpenBoard's start removes and copies folders with the NSFileManager calls that take a handler. They work now, and tell the handler of each file and of anything that went wrong.
- **Script errors.** OpenBoard runs a script as it quits and shows the first value of a script error as an alert. The message now comes first, as on a Mac, where the number had come first and crashed it. Ferry's osascript also understands `application process "X" exists`, reads scripts about the menus of other apps and refuses them with an error when they are reached, and ends `killall 'System Events'` without running it.
- **A window that stops resizing.** When a window was made non-resizable, it kept the size it had asked for when it was made. OpenBoard's board grew wider than the screen the first time a menu opened. It now keeps the size it has.

## Sigil (freemac 1.392, Ferry 0.208.0)

Sigil 2.8.6, the e-book editor, works from its official Mac download. It is a Qt 6 app written in C++. Its Book Browser lists a book's chapters, styles and pictures; a chapter opens in its code view, and the preview beside it, drawn by Qt WebEngine, follows each change as it is typed. ⌘S saves the book as an EPUB through the save dialog, and the well-formed check reports what is wrong, or that nothing is. Its checks and plugins run on the Python 3 it carries in its bundle. It was run with no network.

<img src="screenshots/ferry-sigil.png" alt="Sigil 2.8.6 running through Ferry: the Book Browser with the book's Text, Styles and other folders, Section0001.xhtml open in the code view with its tags coloured, and the preview showing the heading Ferry Tales and the line Once upon a time, a Mac app sailed to a PC" width="600">

<img src="screenshots/ferry-sigil-prefs.png" alt="Sigil's Preferences dialog open over its main window, which still shows the book, with Courier New as the code font and Arial for special characters" width="600">

- **Watching the whole disk.** Qt's file dialog watches / for changes. Ferry used to add a watch to every folder on the disk before it returned, so the save dialog froze. It now watches the first few hundred folders at once and the rest in the background, a few hundred at a time, skips /proc and other mounts that aren't real files, and stops at a limit.
- **The view handling a key.** Return in Qt's file dialog closes the dialog, and Qt freed the dialog's view while that view was still handling the key. Sigil crashed a moment later. A window now keeps the view alive until it has finished with a key, a key-up, a modifier change, a mouse move or a scroll.
- **Drawings shown when they are done.** While a dialog is open, Qt draws its other windows in step with the app: it commits the drawing, waits for it to be scheduled, and presents the drawable by hand. Ferry marks a command buffer scheduled before drawing it, so the picture was taken from a blank texture and Sigil's window went black behind every dialog. A drawable presented by hand now waits for what was committed before it.
- **Courier New, Arial and Times New Roman.** Every Mac has these, and Sigil asks for Courier New for its code view. They are now listed under those names, standing for the monospaced, sans-serif and serif fonts freemac has.

## OpenToonz (freemac 1.391, Ferry 0.207.0)

OpenToonz 1.7.1, the 2D animation studio, works from its official Mac installer package. It is a Qt 5 app written in C++, with OpenGL viewers. Its startup dialog makes a new scene; the brush draws in the viewer, the fill tool fills a shape, and a second frame takes its own drawing. ⌘S saves the scene and its drawings. The Animation room shows the Xsheet, the Function Editor and the Stage Schematic, with the camera labelled in the viewer. It was run with no network, as an ordinary user with the app in their own Applications folder.

<img src="screenshots/ferry-opentoonz.png" alt="OpenToonz 1.7.1 running through Ferry: the Animation room, with a filled black ball on frame 2 of the scene bounce, the Xsheet with level A on frames 1 and 2, the Function Editor, and the Stage Schematic linking the table, column 1 and Camera1" width="600">

- **Install scripts by the names a package gives them.** A package can name its install scripts in its own description, and OpenToonz's calls its postinstall `pkg-script.sh`. The Installer now reads those names, so the script runs and unpacks the studio's shared files.
- **A Mac's `tar` for install scripts.** The script unpacks a bzip2 archive with `tar xzvf`, which a Mac's tar allows because it works out the compression itself. Install scripts now get a `tar` that does the same and doesn't try to give files their packager's owners.
- **Apps in ~/Applications.** freemac installs apps in a person's own Applications folder, but OpenToonz looks for its shared files at /Applications/OpenToonz. A path under /Applications now reaches ~/Applications when that's where the app's folder is: for opening, making, renaming and removing files and folders, changing their modes, and C++ file streams. An install script that names /Applications works on the folder the apps went to.
- **Cameras, scanners and GLUT.** OpenToonz's capture code links ImageCaptureCore and TWAIN; Ferry's device browser and TWAIN manager find no devices, so the program goes on without them. GLUT's stroke fonts, which OpenToonz labels its cameras and pegbars with, are drawn in Ferry's own lettering.

## Lite XL (freemac 1.390, Ferry 0.206.0)

Lite XL 2.1.8, the text editor, works from its official Mac disk image. It is written in C and Lua and draws its whole window itself; SDL 3, which it carries through SDL's compatibility layer for SDL 2 apps, shows each frame through Metal. A folder named when it starts opens as its project, with the folder's files in a tree at its side. A file opens from the tree, takes typing and saves with ⌘S, and ⌘F finds text in it. ⇧⌘P opens its command palette, which narrows its commands as you type. It was run with no network.

<img src="screenshots/ferry-lite-xl.png" alt="Lite XL 2.1.8 running through Ferry: a notes folder in its tree, hello.lua open with its Lua code coloured, and the command palette listing Doc commands with their shortcuts" width="600">

- **Older precompiled shaders.** SDL ships its Metal shaders already compiled, by an older Metal compiler than most apps use. That compiler describes a fragment shader's colour without the blending index newer ones add, and Ferry took the next word for that index and sent the colour to a second, unused output. Every drawing came out black. Ferry now reads the index only when it is there.
- **Files named at launch, for a late delegate.** SDL finishes launching the app before it sets its own delegate, so the folder Lite XL was started with went to the document system, which answered that a folder can't be opened as a document. Ferry now holds those files until the delegate is set and hands them over then, before the app's first frame, which is when Lite XL opens a folder as its project.

## Pika (freemac 1.389, Ferry 0.205.0)

Pika 2.1.1, the colour picker, works from its official Mac disk image. It is a SwiftUI app built for macOS 14 with the macOS 15 SDK. It shows a foreground and a background colour, each with a readout in the format chosen from its toolbar (Hex, RGB, HSB, HSL or LAB) and the colour space beside it. A hex value can be typed into a readout, and its ⋯ menu copies a colour in another format. Its settings are kept with the Defaults library, and its animated background is drawn by a Metal compute shader. It was run with no network, with its update checks turned off.

<img src="screenshots/ferry-pika.png" alt="Pika 2.1.1 running through Ferry: its toolbar with Hex, sRGB, Swap, View and a ⋯ button, a foreground colour of 1e90ff named Pool Water, and a background colour of 000000" width="600">

- **Settings that are property wrappers made of others.** Pika reads each setting through a wrapper that holds a `@StateObject` of its own, which watches the setting with key-value observing. Ferry hooked up a view's own `@State` and `@StateObject` values but not ones inside another wrapper, so the watcher never told the view to redraw and the toolbar kept showing Hex after the format changed. Ferry now hooks up wrappers inside wrappers too, each with its own key.
- **Menus with their own label.** A plain-style `Menu` whose label is a stack of views now shows that label, with the pull-down button drawing nothing over it, and its items are only the ones the app listed.
- **Clicks through clear overlays.** `Color.clear` and a stroked outline drawn over a button no longer catch the click; a Mac lets it through to the button below.
- **Pull-down widths.** A pull-down button is as wide as its title, not its widest item, as on a Mac. Pika's toolbar of pull-downs had been wider than the window and covered its title.
- **Shapes laid out as macOS 14 apps expect.** Apps built for macOS 14 build a stroked shape or a stroke border in their own code and store it as a single piece; Ferry's types now keep that one piece, so the app and Ferry read the same bytes.
- **Fading.** A view with an opacity below one is drawn on its own and laid on at that opacity, so its pictures and subviews fade with it; Pika's "Copied" note showed its icon after it had faded out. Text in a clear colour, kept only for its size, stays clear.
- **Title-bar accessories in the window.** Views an app puts in the title bar belong to the window, so an app that turns their frames into window coordinates places its popovers right.
- **Metal kernels writing to textures.** A compute kernel can now write texels to a texture, which Pika's background uses.

## Qucs-S (freemac 1.388, Ferry 0.204.0)

Qucs-S 26.2.0, the circuit simulator, works from its official Mac disk image. It is a Qt 6 app. Schematics are drawn from its component list, and pressing Simulate hands the circuit to qucsator_rf, the simulator in its bundle, which Ferry runs as a child process; the results then plot in diagrams on the page. Its filter and line design tools are small apps inside its bundle, which Ferry starts from its Tools menu, and a filter they make pastes into the schematic through the clipboard. It was run with no network.

<img src="screenshots/ferry-qucs-s.png" alt="Qucs-S 26.2.0 running through Ferry: a sixth-order active low-pass filter drawn with three op-amps, and a diagram beside it plotting the gain and phase that qucsator_rf worked out from 1 Hz to 10 kHz" width="600">

- **The colour panel ends its modal run.** Qt shows its colour dialog on a Mac by borrowing the system colour panel, adding its own OK and Cancel buttons, and running the panel modally until one of them is pressed. Ferry's panel used to pick the colour and hide itself without pressing that OK button, so the modal run never ended and Qucs-S stopped responding after a graph colour was chosen. Choosing a colour now presses the panel's default button, closes the panel with the will-close notice, and ends the run; cancelling asks the panel's delegate whether to close, as on a Mac.

## Blockbench (freemac 1.387, Ferry 0.203.0)

Blockbench 5.2.4, the 3D model editor, works from its official Mac disk image. It is an Electron app whose model view and paint view are drawn with WebGL. Its start screen makes a new model or reopens a recent one. In Edit mode, shapes are added from the Outliner and moved, turned and sized in the 3D view with the mouse. Paint mode makes a texture for the model and paints it with the brush, and the texture sheet beside the view shows each stroke. The model saves as a .bbmodel, the texture as a PNG, and File > Export writes other formats such as STL. It was run with no network, with its automatic updates and plugin updates turned off in its settings.

<img src="screenshots/ferry-blockbench.png" alt="Blockbench 5.2.4 running through Ferry: a model with a painted texture reopened in Edit mode, the Outliner on the right and the 3D view in the middle" width="600">

<img src="screenshots/ferry-blockbench-paint.png" alt="Blockbench in Paint mode, with the texture sheet on the left and red strokes painted on the model in the 3D view" width="600">

- **WebGL in software.** With no graphics card to use, Ferry starts Electron apps with the GPU turned off. Older Chromium then drew WebGL in software by itself; Chromium in Electron 35 and newer only does so when asked, so Blockbench could not make a WebGL context and showed no model view. Ferry now asks it to, for Electron apps only, which show their own pages. Web browsers built on Chromium are not given that switch, since its software drawing isn't hardened against hostile web pages.

## Hugin (freemac 1.386, Ferry 0.202.0)

Hugin 2019.2, the panorama stitcher, works from its official Mac disk image, whose Hugin folder goes in Applications. It is a wxWidgets app, and does the real work with Mac command-line helpers in its bundle, which Ferry runs as child processes. Load images adds photos, Align finds control points between them with cpfind and lines them up with the optimizer, and the fast preview draws the result with OpenGL. Create panorama saves the project and hands it to PTBatcherGUI, a second app in the same folder, which stitches it with nona and blends the seams with enblend into a TIFF. It was run with no network.

<img src="screenshots/ferry-hugin.png" alt="Hugin 2019.2 running through Ferry: two overlapping photos aligned into one panorama in the fast preview, with its grid, and the overview globe on the left" width="600">

<img src="screenshots/ferry-hugin-stitch.png" alt="PTBatcherGUI, Hugin's batch stitcher, over Hugin's main window, its status line reading Batch successfully completed" width="600">

- **Thread settings.** The OpenMP runtime in Mac apps asks sysconf for the least stack a thread may have before it starts its threads. Ferry did not answer that question, the runtime read the error as a size too big to give and stopped Hugin as it drew its preview. Ferry now answers it, and the questions about the most threads and keys and whether threads are there, from this system's own values.
- **Helpers and apps found by name.** Hugin finds its helpers with CFBundleCopyAuxiliaryExecutableURL, which Ferry now has, and finds PTBatcherGUI by its identifier with LSFindApplicationForInfo. That now looks where NSWorkspace looks, and NSWorkspace also looks beside the program and in folders of apps inside Applications, such as Hugin's and Utilities.
- **Linear algebra.** Hugin's optimizer multiplies and factors matrices with Accelerate's BLAS and LAPACK. Ferry takes them from this system's libblas and liblapack.
- **Smaller things.** A pattern kept and let go with CFRetain and CFRelease, as wxWidgets does for a pen; and ~/Library/Preferences where Foundation's Library folder is, where wxWidgets keeps its settings.

## RawTherapee (freemac 1.385, Ferry 0.201.0)

RawTherapee 5.13, the raw photo editor, works from its official Mac download. It is a GTK 3 app built for the Mac. Its file browser shows a folder of photos as thumbnails, with metadata filters at the side. A double click opens a photo in the Editor, with its histogram, navigator and history, and the tools on the right. Changing exposure, contrast, saturation or black redraws the photo straight away and adds a line to the history. The save button writes the result as a JPEG, TIFF or PNG through its save dialog, with the processing profile beside it. It was run with no network. Like on a Mac, it belongs in Applications: its launcher looks for some of its files at /Applications/RawTherapee.app.

<img src="screenshots/ferry-rawtherapee.png" alt="RawTherapee 5.13 running through Ferry: its file browser showing three photos as thumbnails, the places and folders on the left, and the metadata filters on the right" width="600">

<img src="screenshots/ferry-rawtherapee-editor.png" alt="RawTherapee's Editor with a photo open, the histogram, navigator and history on the left, and the Exposure tool on the right with black at 300, contrast at 40 and saturation at 70" width="600">

- **A launcher's toolkit settings.** RawTherapee's bundle starts with a launcher that sets GTK_PATH, GDK_PIXBUF_MODULE_FILE, XDG_DATA_DIRS and the like to the bundle's own folders, then runs the real program with execv. Ferry keeps a Mac program's toolkit settings apart from this system's environment, so that this system's own programs, like a file dialog, don't load the app's modules; but it then handed the real program this system's values too, and RawTherapee could not find the loader for its SVG icons, so its toolbar was a row of black squares. A Mac program started with execv or execvp now gets the settings the program before it made, carried across under names of Ferry's own that it takes back at start, while this system's programs still get their own.

## PeaZip (freemac 1.384, Ferry 0.200.0)

PeaZip 10.7.0, the archive manager, works from its official Mac disk image. It is written in Free Pascal with the Lazarus widgets for Cocoa, and does its archive work with the copy of 7-Zip in its bundle, which Ferry runs as an ordinary Linux helper. Its main window browses the file system. Opening a zip lists what is in it, with each file's size, packed size, date and method, and a double click goes into a folder. Extract here unpacks the archive next to it, and Add makes a new archive from a folder through its create-archive screen, where the type, level and output can be set. It was run with no network; PeaZip has no update check of its own.

<img src="screenshots/ferry-peazip.png" alt="PeaZip 10.7.0 running through Ferry: a zip archive opened, its folders in the sidebar and its files listed with size, packed size, date and method, under a toolbar of Add, Convert, Extract, Test and Delete from archive" width="600">

<img src="screenshots/ferry-peazip-add.png" alt="PeaZip's create-archive screen with a folder listed, the output file, ZIP chosen as the type and Fast as the level, and OK and Cancel" width="600">

- **Principal class.** On a Mac an app whose Info.plist names no principal class has none, and Lazarus then uses its own application class. Ferry gave the first class in the program, a helper for the menu bar's status item, and PeaZip stopped at start; the app's own bundle now has none, while a plug-in still falls back to its first class.
- **A window's content.** Lazarus makes every window's content a scroll view, with a document that is to grow with the window. Ferry left the document at its first size, so PeaZip's dialogs were cut off at the right and their buttons clipped; the document of a scroll view that is a window's whole content now grows with it. Lazarus's own scrolling panels size their documents themselves, and resizing those too sent its layout round in circles, so they are left as they are.
- **Double clicks on names.** In a table of views, the second click of a double click on a selected row's name now goes to the table, which opens the row, as on a Mac. PeaZip's folders started a rename instead of opening.
- **A collection view set up twice.** Lazarus makes its icon view, registers the class of its items and sets its layout, then sends it -initWithFrame: again. The second set-up threw all of that away and no item could be made; what is already set up now stays.

## OpenSCAD (freemac 1.383, Ferry 0.199.0)

OpenSCAD 2021.01, the 3D modeller where shapes are written as code, works from its official Mac disk image. It opens with its welcome window, where an example can be picked from the Basics and opened. Its main window holds a code editor, the 3D view drawn with OpenGL, a console and the customizer. Typing in the editor brings up its list of completions, which filters as you type. F5 previews the model in the 3D view and F6 renders it exactly with CGAL, listing the solid's vertices, edges and facets in the console. Cmd+S saves the .scad file, and F7 exports the rendered solid as an STL file through the save dialog. It was run with no network, and its question about checking for updates was answered "Don't Check".

<img src="screenshots/ferry-openscad-welcome.png" alt="OpenSCAD 2021.01 running through Ferry: its welcome window, with New, Open and Help, an empty list of recent files, and the examples grouped as Basics, Functions, Advanced, Parametric and Old" width="600">

<img src="screenshots/ferry-openscad.png" alt="OpenSCAD with difference of a cube and a cylinder typed into the editor, the block with a round hole through it in the 3D view, and the console showing the rendered solid's figures" width="600">

- **Window depth.** Qt 5 still asks a window for its depth limit and sets a dynamic one, older calls a Mac keeps. OpenSCAD stopped at start, asking for one; a window now keeps its depth limit, 0 meaning the default, as on a Mac.
- **Cursor updates.** On a Mac a tracking area's cursor update goes to the view under the pointer, which passes it up the responder chain, not to the area's owner. Qt 5 makes a helper the owner of its views' areas, and the helper sends a cursor update to itself again, without end, which a Mac never asks it to do. The welcome window froze the moment the pointer came into it; cursor updates now go where a Mac sends them.
- **Keys and pop-ups.** A pop-up that can't be key, like the editor's list of completions, is now shown and raised without being focused, and keys always go to the key window, as on a Mac. With no window manager, the list took every key after the first, and when it closed the main window lost key, so Qt ignored the app's shortcuts.
- **Function keys in menus.** A menu item whose key equivalent is a function key with no modifier, like Preview on F5, now takes that key, as on a Mac, even when the code editor has the keyboard.

## SolveSpace (freemac 1.382, Ferry 0.198.0)

SolveSpace 3.1, the parametric 3D CAD app, works from its official Mac disk image. It opens two windows: the 3D view, drawn with OpenGL, and the property browser, which it draws as text of its own. Pressing R and clicking twice sketches a rectangle, and SolveSpace adds its horizontal and vertical constraints and counts what is left free; C sketches a circle. Shift+X extrudes the sketch into a solid, and F3 turns the view to the nearest isometric one, shaded. Ctrl+S saves the part as a .slvs file through the save dialog, which offers the name "untitled", and the part opens again from that file with its groups. It was run with no network.

<img src="screenshots/ferry-solvespace-sketch.png" alt="SolveSpace 3.1 running through Ferry: a rectangle sketched in the XY plane, H and V marking its constraints, with the toolbar on the left and the property browser listing the references and the sketch with 4 degrees of freedom" width="600">

<img src="screenshots/ferry-solvespace.png" alt="SolveSpace with a circle extruded into a smoothly shaded cylinder in the isometric view, and the property browser showing the extrude group's settings with a see-through scroller" width="600">

- **Timers that send an invocation.** SolveSpace runs its timers through NSTimer with an NSInvocation, and stopped at start as that call was missing. A timer now sends its invocation when it fires, once or over and over, and a timer can also be made from a fire date and a block.
- **"untitled" in the save panel.** SolveSpace gives the panel the file's name with the chosen format's extension. For a new part the name is empty, and on a Mac an empty path takes no extension, so the name stays empty and SolveSpace puts "untitled" in its place. Ferry gave ".slvs"; it now behaves as the Mac does.
- **See-through scrollers.** The property browser has an overlay scroller with a light knob. An overlay scroller now draws no track, only its knob, see-through and light or dark as the app asks, so the browser no longer has a white bar down its side.

## ImHex (freemac 1.381, Ferry 0.197.0)

ImHex 1.38.1, the hex editor, works from its official Mac disk image. Its whole window is drawn by Dear ImGui on GLFW with OpenGL 3, so the hex view, panels and menus are all its own drawing; its features come as plugins. On first start it shows a welcome tour and asks whether it may contact its server, which was refused. File > Open File opens a file through the open dialog. A PNG picture opened this way is recognised as a PNG, and ImHex's own PNG pattern reads it: the hex view colours each part of the file, the pattern data lists the signature and chunks, and selecting a byte shows it in the data inspector as every size of number, as a float and as a double. It was run with no network, and its update checks, online features and plugin store were not used.

<img src="screenshots/ferry-imhex.png" alt="ImHex 1.38.1 running through Ferry: the bytes of picture.png coloured by what each part is, the PNG pattern's source on the right, and the pattern's result, struct Png of 48275 bytes, below" width="600">

<img src="screenshots/ferry-imhex-inspector.png" alt="ImHex with the byte at 0x16 selected: the data inspector lists it as binary, 8 to 64 bit integers, half float, float and double, and the pattern tree is open at the PNG's signature and chunks" width="600">

- **A menu bar made at the right moment.** GLFW makes its menu bar while the app finishes launching, and it starts the app's run loop only once the app says it has finished. Ferry said it had finished from the start, so the run loop started before the menu bar existed, and ImHex crashed when it went to add its menus. An app now says it has finished launching only after it has, as on a Mac.
- **fmtcheck.** ImHex finds a file's type with libmagic, which checks each description's format against the one it expects with fmtcheck. It was missing; it is there now.
- **128-bit numbers.** ImHex reads values up to 128 bits wide, and the compiler turns their conversions to and from floating point into calls to its runtime. Those calls are there now.
- **What else it asks for.** Lower and upper case in a given locale, the unwind tables of a loaded library for its own libunwind, which file an address belongs to, writing to its own memory and walking its own memory regions. These are all there now.

## ONLYOFFICE (freemac 1.380, Ferry 0.196.0)

ONLYOFFICE Desktop Editors 9.4, the office suite, works from its official Mac disk image. Its editors are web pages drawn by Chromium's embedded framework, and its window, tabs and start page are its own Objective-C. The start page makes a new document, spreadsheet or presentation, and each opens in a tab of its own. A document typed in it saves as .docx through the save dialog and opens again; a spreadsheet works out its formulas and saves as .xlsx, and saves again over the same file; a presentation saves as .pptx. Clicking a tab brings its document forward. It was run with no network, with its update checks and usage reports turned off, and its cloud, sign-in and plugin features were not used.

<img src="screenshots/ferry-onlyoffice.png" alt="ONLYOFFICE 9.4 running through Ferry: a document reading Hello from freemac, typed in its editor, with the Home ribbon of fonts, styles and paragraph tools above and the document's tab at the top" width="600">

<img src="screenshots/ferry-onlyoffice-sheet.png" alt="ONLYOFFICE's spreadsheet: 12 boxes times 30 cups per box gives 360 cups in all, worked out by a formula, in its own tab beside the document" width="600">

- **Two tools Chromium asks about the machine.** Chromium runs /usr/bin/profiles and /usr/sbin/system_profiler as it starts, to learn whether the machine is managed by an organisation. They were missing, and the failed start left ONLYOFFICE waiting for a child process that was never coming. Ferry now answers for both: the machine isn't enrolled and has no profiles.
- **Tabs that switch.** ONLYOFFICE's tabs are buttons with cells of its own making, and it waits for a click to turn the cell on. Such a button now turns its cell on and off when clicked, as a Mac's does, so a click brings that document forward.
- **Clean tab titles.** A tab's close button had drawn the word "Button" squeezed into it, over the file's name. A button now takes its title from the cell it is given, and a title too wide for its button stays inside it.
- **Saving spreadsheets.** The spreadsheet writes numbers with gcvt, which was missing, so .xlsx files said they couldn't be saved. gcvt, ecvt and fcvt are there now.
- **Saving over a file.** ONLYOFFICE writes a file through a helper process it forks. When that helper finished, it ran a library's exit handler that waits for a thread the fork didn't copy, so saving over an existing file stayed at "Saving" for good. A child forked from a program with many threads now leaves straight away, as a Mac program's child does.
- **What else it asks for.** Its own path through /proc/self/exe, its bundle's localised details, the list of font files, and the frame and colour properties of a bitmap. These are all there now.

## Sloth (freemac 1.379, Ferry 0.195.0)

Sloth 3.6, which lists the files, folders and network sockets each running program has open, works from its official download, a zip with the app inside. It runs the Mac's lsof and reads what it says. The window lists every process with the files it has open; the boxes at the top choose which kinds of file are shown, and typing in the search field narrows the list to the matching files and processes. Get Info on a file shows its size, which programs use it, the disk it is on, its permissions, its type and what the file command says of it. It was run with no network, with its update checks turned off, and Kill Process, Show in Finder and its donation and GitHub links were not used.

<img src="screenshots/ferry-sloth.png" alt="Sloth 3.6 running through Ferry: the processes that have libX11 open, Sloth itself with its own icon and two X servers, each with the library's path under it, and the file-kind boxes and search field above" width="600">

<img src="screenshots/ferry-sloth-info.png" alt="Sloth's Get Info panel for libc.so.6: a 2 MB file used by one program, on Macintosh HD (EXT4) at /dev/vda, with its permissions, its type public.data and the file command's description of an x86-64 shared library" width="600">

- **lsof where a Mac keeps it.** Sloth looks for /usr/sbin/lsof and said "System corrupt: No binary at path /usr/sbin/lsof". A Mac program that asks for that path now finds it, and when it runs it, Ferry runs this system's lsof and passes its answer on as a Mac's lsof would give it. This system's lsof lists each thread of a program as a program of its own, so Sloth listed itself many times over; threads are left out now. A file's device is given as a Mac gives device numbers, and files lsof may not look at are left out. lsof now comes with Ferry on the ISO.
- **Which disk a file is on.** Sloth matches each file's device number to the disks getfsstat lists, and Get Info said "???? ((null))". A disk's id is now the device number its files have, as on a Mac, so Get Info names the disk, here Macintosh HD.
- **A program's own name.** Every Mac program ran under the name "ferry", so ps, top and Sloth showed "ferry". A Mac program's process now goes by its own name.
- **What else Sloth asks for.** User and group names from their numbers, a file's type through the Spotlight item calls, whether a sheet keeps the app from quitting, and the images it draws for documents, apps, bookmarks and links. These are all there now.

## TeXstudio (freemac 1.378, Ferry 0.194.0)

TeXstudio 4.9.10, the LaTeX editor, works from its official Mac download, a zip with the app inside. It is a Qt 6 app, built for macOS 15 on Intel. On first start it says no LaTeX is installed, which is so here, and OK carries on. File > New opens a document; LaTeX typed into it is coloured as it goes, \begin is closed for you, and the Structure panel lists its sections. File > Save As writes it as a .tex file through the GTK save dialog, and File > Open reads it back. The tabs down the left side open its panels, among them the maths symbols, drawn as LaTeX sets them. It was run with no network, and the MacTeX link in its first notice was not followed. Compiling and the PDF viewer weren't tried, as there is no LaTeX here.

<img src="screenshots/ferry-texstudio.png" alt="TeXstudio 4.9.10 running through Ferry: hello.tex open, its documentclass, begin and section commands in colour, the section Hello from freemac listed in the Structure panel, and the toolbar's own icons above" width="600">

<img src="screenshots/ferry-texstudio-symbols.png" alt="TeXstudio's Symbols panel: operators, big operators, integrals and function names such as sin, cos and lim" width="600">

- **Waiting on an address.** Apps built for macOS 15 can wait on their threads with os_sync_wait_on_address and wake them with os_sync_wake_by_address_any and _all. Ferry has these now, on Linux's futex, with their timeouts and deadlines.
- **Icons by name.** Qt 6 asks the Mac's symbols for every icon name an app gives, its own ("compile", "bookmark1", "viewlog") among them, and draws the app's own picture where the Mac has none. Ferry drew its dashed stand-in for each, so TeXstudio's toolbar and side tabs were rows of empty boxes. A dotless name that is none of the Mac's symbols now gives nil, as on a Mac, so Qt draws the app's own icons. The names Qt gives the desktop's themed icons, such as "document.on.clipboard" for paste, draw the theme's picture.

## OpenRocket (freemac 1.378, Ferry 0.194.0)

OpenRocket 24.12, the model rocket designer and flight simulator, works from its official Mac disk image. It is a Java app with its own Java runtime inside, started by an install4j launcher. File > Open example opens one of its example designs, with its parts in a tree and the rocket drawn from the side. The Flight simulations tab runs the simulations and lists each one's apogee, speed and flight time, and Plot / export draws the flight as a chart of altitude, speed and acceleration against time. View Type > 3D Finished draws the rocket in 3D with its paint and decals through OpenGL, and dragging turns it. It was run with no network, and its release-note links, Help menu and update and bug reports were not used.

<img src="screenshots/ferry-openrocket.png" alt="OpenRocket 24.12 running through Ferry: the simple model rocket example in its 3D Finished view, a black nose cone, a white body with an orange band and four grey fins, with the parts tree and the add-component buttons above" width="600">

<img src="screenshots/ferry-openrocket-plot.png" alt="OpenRocket's plot of a simulated flight: altitude rising to about 317 metres and falling back, with the vertical speed and acceleration, against time" width="600">

- **A library no run path reaches.** The 3D views said "Unable to load 3d libraries". JOGL unpacks its native libraries to /tmp and loads them from there; one of them links the Java runtime's libjawt through @rpath and has no run paths of its own. dyld finds it in the runtime's lib folder, next to the libraries already loaded through @rpath. Ferry now looks there too, beside each library it loaded through @rpath and one folder above it, where their own run paths point.
- **What Java's runtime asks of the system.** It reads the number formatter's other symbols and a locale's calendar by Core Foundation's names, asks what kind of item each file is for its file dialogs, resolves aliases with mount flags, disconnects datagram sockets with disconnectx, and asks a bundle for its architectures. These are all there now, for every Java app.

## Veusz (freemac 1.377, Ferry 0.193.0)

Veusz 4.2.1, the app for scientific plots, works from its official Mac disk image. It is a Python 3.13 app on Qt 6, packed with PyInstaller. Insert > Add function draws a function, Data > Create makes datasets from a range and an expression with error bars, and Insert > Add xy plots them as points with their error bars. File > Save As writes a .vsz document through the GTK save dialog, File > Open reads it back, and File > Export writes the plot as PDF or PNG. The print dialog lists Print to File, as there are no printers here. The app menu has About, Preferences and Quit. It was run with no network, with its update check and usage feedback turned off.

<img src="screenshots/ferry-veusz.png" alt="Veusz 4.2.1 running through Ferry: a red sine curve and blue points with error bars on one graph, with the Editing, Properties and Formatting panels on the left and the Data panel listing xs and ys on the right" width="600">

<img src="screenshots/ferry-veusz-export.png" alt="The same plot as Veusz exported it to a PNG file through Ferry" width="360">

Veusz needed no change to Ferry, but Qt looked for calls Ferry didn't have, and they're there now for every Qt app:

- **Pictures through providers.** Qt's HEIF and JPEG 2000 image plugins read pictures from a data provider that hands its bytes over in order, write them through a data consumer, and ask a source for its main image. Ferry now has both kinds of provider and the consumer, so a Qt app can open a .heic picture with the HEIF reader this system has.
- **Proxy settings by name.** Qt's network code reads every proxy setting by SystemConfiguration's names. They are all there, and the hosts no_proxy names are listed to be reached directly.
- **What a printer is.** Qt's print support asks each printer where it is, what make it is, whether it's ready and what files it takes. Every printer here is a local one that's ready and takes PDF.
- **Wide colour spaces.** Qt 6 names the extended linear Display P3 and HDR colour spaces. They are drawn as sRGB, as the other wide spaces are.

## Meld (freemac 1.376, Ferry 0.192.0)

Meld 3.22.3, the app for comparing and merging files and folders, works from its official Mac disk image. It is a Python app on GTK 3, built for the Mac, with its own Python 3.10 inside, and it draws its own header bar with the window's buttons in it, so it has no menu bar of its own beyond the app menu. Two files opened from the command line are shown side by side, with changed lines in blue, added lines in green and curved links between them. The arrows copy a change from one side to the other, and Ctrl+S saves it. New Comparison > Folder picks two folders with GTK's folder choosers and lists their files with the ones that differ, are new or are missing marked in colour. The maximize button fills the screen and gives the window back its size. It was run with no network.

<img src="screenshots/ferry-meld.png" alt="Meld 3.22.3 running through Ferry: two shopping lists side by side, the changed line bread against brown bread in blue, eggs on the left and coffee on the right in green, with arrows and curved links between the two sides" width="600">

<img src="screenshots/ferry-meld-folders.png" alt="Meld comparing two folders, older and newer: about.html crossed out on the left and green on the right, index.html in blue on both, and old.txt green on the left and crossed out on the right" width="600">

- **The maximize button.** GTK gives a window that draws its own header bar no title bar: it is borderless and can be miniaturized, and its maximize button asks the window to zoom. Ferry zoomed only windows that can be resized, so the button did nothing. A window with no title bar now zooms when it asks, and goes back on a second press. A titled window that can't be resized still stays as it is.
- **Locales the computer hasn't made.** A Mac takes any language and region as a locale, such as en_US.UTF-8. Here glibc takes only the locales the computer has made, and a fresh system may have none but C, so Meld's Python stayed in the C locale. setlocale and newlocale now fall back to the same language in UTF-8 if the computer has it and to C.UTF-8 if not, so text is still handled as UTF-8, and setlocale gives back the name the program asked for.
- **The locale after a window shows.** Ferry draws windows with GTK, which set every locale category from LANG as it started. A program that kept the C locale, or set its own, had it changed under it, and GTK warned "Locale not supported by C library" when LANG named a locale the computer lacks. GTK now leaves the locale to the program.

## Avogadro 2 (freemac 1.375, Ferry 0.191.0)

Avogadro 2 1.101.0, the molecule editor and viewer, works from its official Mac disk image with no change to Ferry. It is a Qt app that draws molecules with OpenGL and ships Open Babel for chemistry. Atoms drawn with the pencil get their hydrogens added, Build > Insert > SMILES puts in a molecule from its formula (caffeine here), and Extensions > Optimize Geometry settles it into shape. The Navigate tool turns it with the mouse, Display Types turn ball and stick and atom labels on and off, and the atom table under Analyze > Properties lists every atom with its charge and position. The molecule saves as .cjson and opens again, and File > Export > Graphics writes the view as a PNG. It was run with no network and its online parts (Download by Name, Fetch from PDB, plugin downloads and the name lookup in Molecule Properties) were not used.

<img src="screenshots/ferry-avogadro.png" alt="Avogadro 2 1.101.0 running through Ferry: caffeine and ethane drawn as balls and sticks with each atom labelled C, H, N or O, turned at an angle, with the Navigate, Display Types and View Configuration panels on the left" width="600">

<img src="screenshots/ferry-avogadro-atoms.png" alt="Avogadro's Atom Properties table: one row per atom with its element, valence, formal charge, MMFF94 partial charge, X, Y and Z position and colour" width="600">

- **The Molecule Properties window** opens very small and has to be made bigger by hand. It is the one window that leaves its size to Qt, and the reason is not known yet.

## Gephi (freemac 1.375, Ferry 0.191.0)

Gephi 0.11.1, the app for exploring network graphs, works from its official Mac disk image. It is a Java app on the NetBeans platform: a small launcher starts a shell script, which starts the Java 17 that Gephi ships with, all three Mac programs. Its graph view draws with OpenGL through JOGL, and its Preview draws with Java's own 2D drawing. The Les Misérables sample opens from the welcome window and its 77 characters are drawn as coloured circles joined by their 254 links. ForceAtlas 2 moves them while it runs and stops at Stop, Data Laboratory lists the nodes with their attributes, and the Preview draws the graph with its labels and exports it as a PDF. The larger US Airports sample (235 nodes, 1,297 edges) opens and zooms with the scroll wheel. It was run with no network, so its update and plugin checks found nothing, and its Donate button was never used.

<img src="screenshots/ferry-gephi.png" alt="Gephi 0.11.1 running through Ferry: the Les Misérables sample in the Overview's graph view, coloured circles of different sizes joined by thin coloured lines, the Appearance and Layout panels on the left, and Context showing 77 nodes and 254 edges with the Filters panel on the right" width="600">

<img src="screenshots/ferry-gephi-data.png" alt="Gephi's Data Laboratory: the node table with Id, Label, Interval and Modularity Class columns, listing Valjean, Gavroche, Marius, Javert and the other characters, and the column tools below" width="600">

- **NSOpenGLLayer.** JOGL draws Gephi's graph in a layer of its own, a subclass of AppKit's NSOpenGLLayer, which Ferry lacked, so Gephi stopped as it opened. The layer is now there. It answers Core Animation's OpenGL layer by asking its subclass for a pixel format and a context as AppKit objects, keeps them, and draws through them.
- **A context letting go of its view.** JOGL's own OpenGL context class lets go of its view in setView:nil by calling clearDrawable. Ferry's clearDrawable called setView:nil, so the two called each other until the stack ran out. They now share the work and neither calls the other.
- **The proxy settings.** NetBeans programs read the system's proxy settings starting with whether proxies are found automatically. That key was missing, so Gephi showed a red error badge on every start. It is there now and says no, which is what this system does, and Gephi goes on to read http_proxy as it would on a Mac with no proxy set.
- **Libraries that lead back to each other.** NSOpenGLLayer lives in AppKit and is built on QuartzCore's CAOpenGLLayer, and QuartzCore leads back to AppKit. A program that loaded QuartzCore first had AppKit's classes set up before QuartzCore's fixups were done, and stopped. Ferry now applies the fixups of every library a program brings in before it sets up any classes, as a Mac does.

## Pencil2D (freemac 1.374, Ferry 0.190.0)

Pencil2D 0.7.2, the 2D hand-drawn animation app, works from its official Mac disk image. It is a Qt 5 app with dockable panels for tools, options, colours and the timeline, and it ships its own ffmpeg for exporting movies. Strokes drawn with the pencil show on the canvas, a keyframe added later in the timeline holds a second drawing, and Play runs the animation, on a loop when Loop is on. File > Export > Movie writes an H.264 movie through the bundled ffmpeg, a second Mac program; its frames were checked with ffprobe. A project saved as .pclx opens again from Open Recent. It was run with no network and its update check was never used.

<img src="screenshots/ferry-pencil2d.png" alt="Pencil2D 0.7.2 running through Ferry: an X drawn with the pencil on the white canvas, the Tools, Options and Onion Skins panels on the left, the colour wheel, colour inspector and palette on the right, and the timeline below with keyframes at frames 1 and 4 and Loop turned on" width="600">

<img src="screenshots/ferry-pencil2d-export.png" alt="Pencil2D's Export Movie dialog: an .mp4 file name, the camera layer, an 800 by 600 resolution and frames 1 to 4" width="600">

- **Mouse-move merging.** At the start of each stroke Pencil2D turns off the merging of mouse moves, with Carbon's SetMouseCoalescingEnabled, so that every point of the stroke reaches it, and turns it back on at the end. Ferry lacked the call, so the first stroke closed the app. Ferry hands an app every move the display server sends, so the switch is now remembered and reported, and strokes draw.
- **Pencil2D 0.7.0** opens with its side panels taking the whole width of the window and no room for the canvas until a panel edge is dragged. 0.7.2 changed its tool panel to fit the space it has, and opens with the canvas showing.

## MusicBrainz Picard (freemac 1.373, Ferry 0.189.0)

MusicBrainz Picard 3.0.6, the music tagger, works from its official Mac download. It is a Python app built with PyQt 6, so its windows are Qt 6's with the Mac style, and it uses PyObjC to tell the system what its player is playing. Its disk image installs with `ferry`, and its first-start note and setup ask the usual questions. A folder of MP3 and FLAC files opens from its folder panel or the command line; their tags are read and the files clustered by album. A title edited in the tag table is saved to the file after Picard asks to overwrite it. Its player plays the selected files through Qt Multimedia, and Tools > Generate AcoustID Fingerprints runs the fpcalc it ships with, a second Mac program, whose fingerprint shows in the file list. Its Options window, with its long page tree and tri-state check boxes, works too. Its update and plugin checks were turned off and it was run with no network, so nothing was looked up on MusicBrainz.

<img src="screenshots/ferry-picard.png" alt="MusicBrainz Picard 3.0.6 running through Ferry: two test files, Evening Tone and Sunrise Tone by Test Band, under Unclustered Files with a down arrow beside it, Sunrise Tone's tags in the table below, and its player at 0:04 of 0:08 playing Test Band - Sunrise Tone" width="600">

<img src="screenshots/ferry-picard-options.png" alt="Picard's Options window on its Fingerprinting page: Use AcoustID chosen, and a green bar saying fpcalc version 1.6.2, the calculator it ships with, run through Ferry; the page tree on the left with its open arrows" width="600">

- **Disclosure triangles.** Qt 6's Mac style draws a tree's branch arrows by asking AppKit for a button cell with the disclosure bezel. Ferry drew any bordered cell as a push button, so Picard's trees and its Options page list had white rounded buttons where the arrows go. A disclosure cell now draws a small grey triangle, pointing right when closed and down when open.
- **AVFAudio.** Since macOS 11, AVFoundation's audio classes live in a framework of their own, AVFAudio, and PyObjC's AVFoundation and MediaPlayer wrappers load it first by its path. It wasn't there, so Picard's player stopped as soon as it set up Now Playing. AVFAudio is now answered by Ferry's AppKit, where its classes already were.
- **MediaPlayer's names.** PyObjC's MediaPlayer wrapper reads every item and Now Playing name the framework exports when it loads, and stopped at the first one Ferry lacked, the composer. The rest are there now.

## Install scripts (freemac 1.372, Ferry 0.188.0)

Ferry's Installer now runs the install scripts a package carries, so Spyder's official .pkg installs on its own: its conda installer, which 1.371 ran by hand, now runs as the package's own postinstall. Each part of a package may have a preinstall script, run before its files are copied, and a postinstall, run after. They run as you, never as root, with the same four arguments and installer variables a Mac gives them. Their environment is kept small and Mac-like (OSTYPE says darwin, and uname, sw_vers, osascript, open, launchctl and defaults answer through Ferry), so a script that checks which system it is on takes its Mac branch and leaves the computer's own files alone. What they print goes to a log in `~/.local/share/ferry/install-logs`, and an app a script makes in your Applications folder shows up in the summary. A script that fails, or runs longer than the package allows (ten minutes unless it says otherwise), stops the install with a message that names the log. The Destination page has a switch, on by default, to skip a package's scripts, and `--no-scripts` does the same on the command line.

<img src="screenshots/ferry-installer-scripts.png" alt="Ferry's Installer on Spyder 6.1.9's package, at Destination: it will be installed for you alone, apps in ~/Applications and the rest in Ferry's own folder, 246.5 MB, a note that the package has install scripts which run as you before and after its files are copied, and a ticked switch Run the package's install scripts" width="600">

- **bzip2 PackageInfo.** conda's package builder compresses some parts' PackageInfo with bzip2, so the Installer had read no install location for them and placed them at the top of the disk. It reads bzip2 now.
- **sh scripts on a Linux disk.** A Mac's /bin/sh is bash, and Spyder's launcher uses bash's `pushd` and `&>`. Where /bin/sh is dash, Ferry now runs a script that starts `#!/bin/sh` with bash in its sh mode.

## Spyder (freemac 1.371, Ferry 0.187.0)

Spyder 6.1.9, the scientific Python editor, works from its official Mac download. Its .pkg is a conda installer: it carries its own Python and packages and sets them up with a script. That step was run by hand through Ferry in 1.371; since 1.372 the Installer runs it. The editor, the IPython console, running a script with F5 (numpy's result printed in the console and a matplotlib plot in the Plots pane) and code completion all work. The console's kernel is a second Python process that Spyder talks to over ZeroMQ, and completion comes from a third, the Python language server. Its update check was turned off and it was run with no network; its in-app donation appeal was left closed.

- **PyObjC's closures.** PyObjC 12 asks libffi's `ffi_closure_alloc` for room for a closure using the size from the header it was built with, 48 bytes, but the libffi 3.4.6 shipped beside it fills in 56. Every closure wrote past its block, and the heap was broken before Spyder's window opened. Ferry now gives that call at least 64 bytes.
- **Names in any case.** A Mac's disk ignores the case of names, and apps come to rely on it: Qt WebEngine looked for its ICU data in a `resources` folder where the framework has `Resources`, failed, and stopped the app. When open, fopen, stat, access, realpath, opendir or their relatives find nothing, Ferry now looks, folder by folder, for a name that differs only in case, and a new file goes into the folder found that way. Folder listings are kept while the folder is unchanged. FERRY_CASE_SENSITIVE=1 turns it off.
- **kqueues and fork.** A Mac's kqueue isn't passed on to a child by fork, but the Linux epoll behind Ferry's kqueue is shared with it. Python's subprocess closes the descriptors it doesn't need in the child, and each close took that descriptor out of the parent's kqueue too, so the IPython kernel's ZeroMQ sockets went quiet and Spyder waited for a kernel that never answered. A child now drops the kqueues it was handed without touching the parent's.
- **Frameworks inside others.** CoreServices is part of Ferry's Foundation. PyObjC finds it by its identifier and then makes the bundle again from its folder; that second bundle is now the same one, with SearchKit's calls in it. SearchKit also gained term ids, its older searches over a group of indexes (ranked, boolean, all words, prioritized, and documents like some examples) and summaries.
- **An app's own collections.** PyObjC's arrays and dictionaries subclass NSArray and NSDictionary and set themselves up after `[super init]`. Ferry's `-init` called the designated initializer, which PyObjC answers from a Python list not yet there. For an app's own subclass, `-init` now leaves the setting up to it, as a Mac's does.
- **Semaphore limits.** sysconf answers for POSIX semaphores, which Python's multiprocessing asks about.

## Upscayl (freemac 1.370, Ferry 0.186.0)

Upscayl 2.15.0, the AI image upscaler, works from its official Mac download. Its welcome steps, the open panel with its image filter, an upscale with its standard model, the slider that compares the original with the result, and the folder panel for choosing where results go all work, and the app quits cleanly. The upscale runs in its own program, upscayl-bin, through Vulkan, which on a Mac is MoltenVK over Metal; Ferry runs that Metal on the processor, so a 48x48 picture took about a minute to become 192x192. Its first-start choices for automatic updates and usage statistics were left off and it was run with no network, so its welcome video stays empty.

- **Font fallback for Chromium.** Chromium asks `+[NSFont findFontLike:forString:withRange:inLanguage:]`, a method a Mac's AppKit has but doesn't declare, for a font that can draw a stretch of text. Ferry answers with Core Text's fallback for that text (`CTFontCreateForString`), which gives back the same font when it already covers the text.
- **`allObjects` on an array.** Electron's open panel collects each filter's file types in an ordered set, keeps its array, and then asks that array for `allObjects`. A Mac's arrays answer that; Ferry's raised an unrecognized selector, so Upscayl stopped when Select Image was pressed. Arrays now return a copy of themselves, and an ordered set's `unionSet:` and `minusSet:` walk whatever collection they are given.
- **A report for an unrecognized selector.** Electron replaces the handler for abort, so FERRY_CRASH_REPORT printed nothing when the exception ended the app. Ferry now prints the calling frames and the code addresses on the stack before it aborts, which is how the line in Electron that asked for `allObjects` was found.

## Arduino IDE (freemac 1.369, Ferry 0.185.0)

Arduino IDE 2.3.6 works from its official Mac download. The editor, its Preferences, Save As, the Boards Manager and the board picker all work, and Verify builds a sketch: Blink, for a Raspberry Pi Pico, compiles, links and becomes a .uf2 file using the board package's own Mac programs (the Arm compiler, the package's Python and picotool), each of which Ferry runs. The Serial Monitor opens and says, as it should, that no board is connected.

- **Stream buffers in a program without symbol names.** A Mac's `mbstate_t` is 128 bytes, so a C++ stream position (`std::streampos`) is 136 bytes there and is returned through memory; here it is 16 bytes and comes back in two registers. Ferry already converts between the two when this system's libc++ calls a stream buffer's `seekoff` or `seekpos` that the program holds itself, finding those by name. picotool is shipped without names, so its copy of the file buffer's `seekoff` was called this system's way and crashed when it seeked to the end of a file. Ferry now also finds them by the C++ ABI's layout: every class's type information names its base class's, so the classes descending from `basic_streambuf` are those whose chain of bases reaches the type information this system's libc++ has for it, and each such class's virtual table holds `seekoff` and `seekpos` at fixed places after the destructors, `imbue` and `setbuf`. A test builds a program with hidden visibility and its local symbols stripped, with a stream buffer of its own, a file and a string buffer, and seeks in each.

Arduino's download site isn't reachable from the test machine, so the files the app fetches on first start (its board and library lists and its discovery, serial monitor and ctags tools) were put in place beforehand from Arduino's GitHub releases; offline with none of them, the app waits at its splash screen, as it would on a Mac. Arduino's ctags is published there only as a 32-bit build, which no current Mac runs, so a 64-bit one was built from Arduino's source with Ferry's SDK. Uploading to a real board, the Library Manager's search (its list wasn't available offline) and the Serial Plotter, which opens only once a board's port is connected, weren't tried.

## Ghostty (freemac 1.368, Ferry 0.184.0)

Ghostty, the terminal, works from its official Mac download. Its window opens with a login shell; the prompt, colours, bold and underlined text show, typing reaches the shell, and the app quits when the shell exits. Its core, libghostty, is written in Zig; the app around it is Swift with AppKit and SwiftUI, and it draws the terminal with Metal, which Ferry runs on the processor. The build tried was its official "tip" build from its GitHub releases, as the test machine can't reach the site its stable release is on.

- **Constant samplers in a precompiled shader library.** A shader can declare its sampler in its own code (`constexpr sampler s(coord::pixel, filter::nearest)`), and the library a Mac's compiler makes keeps that as a 64-bit state. Ferry had read every one as linear filtering over normalized coordinates. Comparing the states in Ghostty's, Zed's and Java's own libraries with the settings their (open) shader sources give shows which bits carry the address modes, the two filters and coordinates in pixels, and ferry-airc now reads them. Ghostty samples its glyphs in pixels, so before this its text, and even its cursor, never showed.
- **Layout when a view resizes.** A view whose class lays out its own subviews (overrides `layout`) is laid out again when its size changes and when it joins a window, as on a Mac. Ghostty's terminal sits in a scroll view that sizes its parts there, and had stayed at no size at all.
- **A closed window's occlusion.** A window that closes before its occlusion notice goes out sends none, since its delegate may already be gone; Ghostty's window controller was, and the app crashed when its shell exited.
- **Font weights in a descriptor.** `CTFontCreateCopyWithAttributes` takes the weight a descriptor asks for, from a variable font's weight axis or from its weight trait. Core Text's calls for copying a descriptor with a variation or an OpenType feature are in.
- **SwiftUI and Combine.** `focusedValue` with a value that may be nil and `FocusedValue`'s content, as Ghostty's views read it; `onMoveCommand`; `accessibilityAdjustableAction`; `RadialGradient` and `AngularGradient`; Combine's `scan`, `timeout`, `values` (a publisher as an async sequence) and the full `handleEvents`.
- **Smaller things.** Expansion tool tips on any control (Ghostty sets them on a button), and a scroll view's document cursor.

It was run with no network and with its update checks turned off. Drawing in software takes about a tenth of a second for each frame of a full window, so scrolling a lot of output is slower than on a Mac. Its quick terminal, tabs, splits and settings weren't tried.

## Clipy (freemac 1.367, Ferry 0.183.0)

Clipy 1.4.2, the clipboard manager, works from its official Mac download. It lives in the menu bar: what you copy goes into its History menu, grouped ten to a submenu, and choosing an item puts it back on the clipboard. Its snippet editor makes folders and snippets, and its Settings window shows each of its eight panes (General, Menu, Type, Exclude, Shortcuts, Updates, Beta and Donate), the window growing and shrinking to each. It is written in Swift, with SwiftUI for its settings, Point-Free's SQLiteData over GRDB for its history, and sindresorhus's Settings package for the settings window.

- **SQLite's uuid functions.** Clipy's tables take `uuid()` as their keys' default. A Mac's SQLite has `uuid()`, `uuid_str()` and `uuid_blob()` built in; most Linux copies leave them out, so Ferry adds the three to every database a program opens when the system's SQLite lacks them. SQLite's snapshot calls, which GRDB's database pools use and most Linux copies aren't built with, answer as a Mac's own SQLite does for a database not in WAL mode, and the program carries on without one.
- **Dispatch blocks.** `dispatch_block_create` wraps a block so it can be cancelled before it runs, waited for, and followed by a notification; `dispatch_block_perform`, `dispatch_block_cancel`, `dispatch_block_testcancel`, `dispatch_block_wait` and `dispatch_block_notify` work on it.
- **Combine's AnySubscriber**, laid out as a Mac's is, since a Mac app builds one with its own code and calls its box's methods itself.
- **Suites of preferences** added to and taken from an app's (`CFPreferencesAddSuitePreferencesToApp`); Clipy takes one away as it starts.
- **Strings files in UTF-16.** A property list in XML written as UTF-16, with a byte-order mark or without one, is read. Clipy's `.strings` files are, and its menus had shown their raw keys.
- **Pictures in a nib.** An image a nib carries itself is read from its archived representations, a bitmap sized by its TIFF resolution, so Clipy's Add Folder button shows its picture.
- **SwiftUI in a settings window.** A TextField showing a value through a formatter; a Grid whose long descriptions wrap to the width it is given; a ScrollView under `.fixedSize(horizontal: false, vertical: true)` as tall as its content rather than 400 points; a Picker whose choices are pictures alone shows them in its pop-up; and a hosting view that is a window's content hugs its own height, so the window shrinks when a shorter pane is chosen.
- **Dates.** `Date.FormatStyle` gains its weekday, era, quarter, week, day of the year, fractions of a second and time zone, as the Updates pane shows when it last checked.
- **Symbols.** The file menu, test tube and cup and saucer symbols of Clipy's settings toolbar are drawn.
- **Smaller things.** `CGMutablePath`'s Swift calls, Carbon's input source keys, Spotlight's update keys, and `PropertyListSerialization` by its Swift names for programs built against Ferry's SDK.

It was run with no network, and with its update checks, crash reports and usage logs turned off. Its global keyboard shortcut (Command-Shift-V) is kept but never pressed, since Ferry can't watch keys pressed in other apps yet. A long checkbox label in the Menu pane runs past the window's edge.

## Vienna (freemac 1.366, Ferry 0.182.0)

Vienna 3.10.8, the RSS and Atom reader, works from its official Mac download. It starts with its folder list, smart folders and default subscriptions. Subscribing to a feed (here a test feed read from a local file) lists its articles, and clicking one shows it in the article pane, drawn by WebKit. Searching all articles fills Search Results, the filter bar narrows a folder's list, Command-Option-Shift-U marks an article unread again and the folder's unread count follows, and Command-Q quits.

- **Swift view controllers and their nibs.** A view controller written in Swift, or nested in another class, looks for the nib named after its own class, as on a Mac, and only when such a nib exists; Vienna's tabs had asked for nibs that weren't there.
- **Unarchiving with classes named.** Keyed unarchiving that names the classes it allows reads arrays and dictionaries, and predicates and sort descriptors read from an archive answer `allowEvaluation`. Vienna keeps its smart folders and column settings this way.
- **Pop-up buttons and cells.** A pop-up button made from a subclass keeps that subclass's cell class, and its menu's selected item is found when first asked rather than when made. A cell can dim its image when disabled.
- **Layout.** A constraint with a multiplier other than 1 between views in different branches is placed against their nearest common view. Format strings with a single predicate and no brackets, and with one view, are read. A stack view resists being made smaller only down to what its views need, not to its size in the nib.
- **The address bar.** A text field that can be edited, or that has a border and clips its text, has no width of its own, as on a Mac. Vienna's read-only address bar had taken the width of a long link and pushed the article pane past the window's edge, hiding the filter bar.
- **Tab buttons.** MMTabBarView's buttons ask their control to update and select its own cell; `updateCell:` no longer asks the control for its cell again, which had looped in Qt's sliders.
- **Column pictures.** A table column headed by a picture alone draws it centred, as Vienna's read, flag and attachment columns are. The circle badge, flag and paperclip symbols are drawn.
- **Web views and the find bar.** Web views made from one configuration share a data store, a scroll view can hold a find bar, and the body text style gives the system font at its body size.

It was run with no network and with its update checks turned off, so online feeds weren't tried. Its default subscriptions show a warning sign because they couldn't be reached. The unread dot is black rather than blue, and the Last Update column is clipped at the window's edge.

## GitUp (freemac 1.365, Ferry 0.181.0)

GitUp 1.5.0, the Git client, works from its official Mac download. It opens a repository folder and draws its whole history as a map, with branch names and HEAD, and the map follows changes as they happen. Clicking a commit shows its author and date, the space bar opens Quick View with the commit's full diff, and double-clicking checks it out. The commit view lists changed files with their diffs; Stage All, a message and Commit make a commit. The commit menu has GitUp's own one-key shortcuts, and Create Branch makes a branch and checks it out.

- **A folder as a document.** GitUp's document type is a folder kind rather than a file extension. Ferry now matches a folder to a type by its kind, so the repository opens instead of "Can't open files of this kind."
- **C library calls.** `iconv` knows UTF-8-MAC, the Mac's name for the UTF-8 its file names use, and closing an `iconv` that was never opened does nothing, as on a Mac. `regcomp_l` is there. Small `malloc` blocks read as zero, as the Mac's do; GitUp's map builder read a pointer from a new block before writing one and crashed.
- **Layout.** A stack view keeps a replaced view's place, as GitUp swaps a placeholder for its map. With fill distribution, spare room goes to the views that can stretch. Layout guides kept in a nib (the safe area and the margins) are read and pinned to their view.
- **A string's C string.** Asking a mutable string for its UTF-8 again no longer frees the copy handed out before, and a change hands the old copy to the autorelease pool instead of freeing it, as on a Mac. Clearing new heap blocks showed this up in a date formatter's round trip.
- **Views that appear.** A view controller is told its view will and did appear when the view joins a shown window, and disappear when it leaves. GitUp loads its map only then.
- **A document view that sizes itself.** When a clip view changes size it tells its document view, if that view sizes itself to the room it has. GitUp's map had kept the size from its nib.
- **Keys and buttons from nibs.** A nib keeps a menu item's modifiers only when there are some, so an item without them takes the key alone: Quick View is the space bar, not Command-space. A connection made on a button's cell now reaches the button too; GitUp's Commit button is connected that way and did nothing.
- **Layers and images.** On a Mac every view in a window has a layer, so a view that draws through `updateLayer` gets one even without asking. GitUp's help bar is yellow and its section headers dark again. A framework's nibs, the cell nibs inside its tables included, find the framework's own images, so GitUpKit's file and gear icons show.

It was run with no network and with its update checks turned off, so fetch, pull and push weren't tried. A commit message in Quick View wraps after a few words instead of using the panel's width.

## MacPass (freemac 1.364, Ferry 0.180.0)

MacPass 0.8.2, the KeePass password manager, works from its official Mac download. Earlier releases only built it from source to look at its windows; this time it was used as a password manager. A new database is made with a master password and saved as a KeePass 2 (`.kdbx`) file. Entries take a title, username and password, and the password generator fills one in. The database locks and unlocks, opens again at the lock screen at the next start, and a wrong password says so. Search finds entries as you type, Cmd-Shift-C and Cmd-Option-C copy an entry's username and password, the eye button shows the password, and Cmd-Q quits.

- **A new document's type.** MacPass's document class doesn't set a type itself when it makes a new database. Ferry now gives an untitled document the type it was made for, as a Mac does, so its Save panel offers KeePass 2 rather than the first format in the list, KeePass 1.
- **A missing last document.** Ferry left out of the Open Recent list a file that is no longer there, and opening one gives the usual "no such file" error. MacPass had opened an empty window for its deleted test database; it now shows its welcome window.
- **Fields that are turned off.** A disabled text field no longer takes the typing, and one that is disabled while typed in stops being typed in. Swapping a window's content view ends the typing in the view taken out. MacPass's password sheet and its lock screen both rely on this.
- **A popover too big for its window** is shown in a borderless window of its own beside the button, as on a Mac, rather than cut off at the window's edge. A view controller presented as a popover now knows who presented it, so Use Password and Cancel close the generator.
- **A password field that shows its text.** HNHUi's password field swaps its cell between a secure cell and a plain one for the eye button. Ferry decided bullets by the field's class; it now asks the cell, so the password shows and can be copied while the eye is on. `echosBullets` is there too.
- **Labels that grow with their text.** A label placed by constraints is laid out again when its text changes length. MacPass's "wrong password" message had been cut to the width of the text in its nib.
- **Smaller things.** Tab views take the selected-index, identifier and label bindings. Stack views read MacPass's spelling of their distribution key and their hugging and clipping settings. An image view that ignores `setImage:` still shows the value it is given.

It was run with no network and with its update checks turned off. Its Autotype and browser features weren't used.

## JabRef (freemac 1.363, Ferry 0.179.0)

JabRef 5.15, the open-source reference manager for BibTeX libraries, works from its official Mac download. 1.288 made a library, added an article and saved it; this time its library work was used in full. A new library takes entries from the toolbar, each field typed in the entry editor, and citation keys are generated for them. The search box narrows the list as it is typed. Cmd-S and Save As write the `.bib` file through the Save panel, the Open panel shows `.bib` files only, and the last library opens again at the next start. The BibTeX source tab shows and edits an entry's text. A group made with Add group takes entries dragged onto it from the list, and Cmd-Q quits.

- **Entries dropped on a group.** JavaFX sends a drag of its own format under a dynamic type made from that format's MIME type, and its views register the MIME type kind as a whole. Ferry compared the two names as they were and refused the drop. A view that registered the MIME type kind now takes any dynamic type made from a MIME type, and the filename extension kind any made from an extension.
- **One list of formats when saving.** JavaFX puts its own Format pop-up under the Save panel too. Like the Open panel since 1.362, such a panel now shows only the app's list.

It was run with no network. Its web search, related articles and citation relations reach the internet and weren't tried.

## PDFsam (freemac 1.362, Ferry 0.178.0)

PDFsam Basic 5.4.1, the open-source tool to split, merge and rotate PDF files, works from its official Mac download. 1.288 only opened its tools; this time each main tool was used. It brings its own Java 21 runtime with JavaFX 23, which draws its windows with OpenGL through Prism and finds its fonts through Core Text. Its Merge tool joins two PDFs picked in the Open panel into one, its Split tool cuts one after a given page into a folder picked in the folder chooser, and its Rotate tool turns every page of a file by 90 degrees, asking in its own dialog what to do with files of the same name. Its settings are kept after Cmd-Q and a restart.

- **Regular text, not black.** JavaFX picks a family's regular face as the first face in the list of available fonts that is upright and not bold. Ferry listed faces in file-name order, where Inter Black comes before Inter Regular, so every label drew in Black. Each family's faces now start with its plain face: upright before italic, then the weight nearest Regular. Families keep their order.
- **One list of formats.** JavaFX's file chooser puts its own Format pop-up under the Open panel and changes the allowed types to match what is picked in it. Ferry showed GTK's list of formats as well. Such a panel is now filtered by the allowed types alone, so only the app's list shows, and the files shown follow it.

It was run with no network, and its update checks and statistics were turned off first. Pressing Shift or Control while clicking files in the Open panel picks only one of them on the test machine; this is how GTK behaves under the test harness's simulated input, and files can be added one at a time.

## Natron (freemac 1.361, Ferry 0.177.0)

Natron 2.5.0, the open-source compositor for visual effects, works from its official Mac download. It is the first app here built with Qt 4 (4.8), which still reaches into Carbon for its look, its keys and its mouse, and it loads its effects as OpenFX plug-in bundles. A Read node opens a picture through Natron's own file dialog and shows it in the OpenGL viewer, a Blur node from the Filter menu blurs it as its size is typed in, and a Write node renders the result to a PNG file. The project saves with Cmd-S, opens again after a restart with every node and setting as it was, Natron offers to restore its autosave after an unclean exit, and Cmd-Q quits.

- **Older calls.** About 40 calls Qt 4 and Natron's libraries make were added: ATS font activation from memory or a file, Pascal strings, the XML property list calls, alias and Launch Services lookups, a print session's destination, a context's composite operation, Multiprocessing Services' processor counts, and libSystem's link calls from a directory's descriptor, `lockf`, `ctermid_r`, the thread-id system call and the compiler's helpers for whole powers and 128-bit division.
- **Plug-ins load.** A named locale's `std::ctype<char>` now keeps the locale it was made for in Ferry's copy of it, which its `tolower` reads. Natron lowered each plug-in's name with it and crashed.
- **The OpenGL viewer.** Qt 4 asks for a 32-bit depth buffer. A Mac gives the closest format there is unless the program sets the minimum policy, and Ferry now does too; Qt gave up on its OpenGL views before. Qt 4 also finds OpenGL's calls through the OpenGL framework's bundle, which now loads, as its program is served from the Mac path.
- **Qt 4's look.** HITheme now draws sliders and scroll bars and answers which part of one a point is over, and draws menus, menu items, pop-up arrows, text boxes measured and truncated with Core Text, and window frames. Its structures are packed to two bytes, as Carbon's are.
- **Keys and the mouse.** Qt 4 reads a key's code, characters and modifiers, and a click's buttons, from the event's Carbon form (`eventRef`). Each key and mouse event now has one, so typing gives every letter, not only "a", and Natron's drop-down lists, which open only when a press says the button is held, open.
- **The app's own pop-ups stay open.** Ferry's menu bar, as it refreshed, told the app a menu was about to open, and Qt 4 closes its pop-ups when it hears that. It isn't told while one of the app's own pop-ups shows, as on a Mac, where no menu of the menu bar opens then.

It was run with no network. Its text draws dimmer than on a Mac, which may be its own dark style, and its menus show a thin white line at the top and bottom.

## AppFlowy (freemac 1.360, Ferry 0.176.0)

AppFlowy 0.15.1, the open-source workspace for notes, documents and tables, works from its official Mac download. It is a Flutter app, like LocalSend (1.277), and keeps its data in a Rust core it reaches through Dart's foreign function calls. In its local mode it opens with no account. Pages are made from the sidebar, text takes Markdown shortcuts and the slash menu, and an inline grid holds text, select and checkbox columns. Export > Markdown asks where to save through the Save panel and writes a zip with the grid as CSV. Settings switches the whole app to dark, notes are kept after a restart, and Cmd-Q quits.

- **Window buttons.** `standardWindowButton:` now gives a titled window its close, minimise and zoom buttons, in a title bar view at the top of the window, each sending its action to the window. AppFlowy moves them itself as it starts, and stopped at once when there were none.
- **Code copied in place.** `vm_remap` with a fixed address now puts the copy at that address, and keeps the source's protection, so copied code can run. Dart makes the stubs that let C call back into Dart this way, and the pages that show a PDF ran out of memory without it.
- **The file picker's dialogs.** The Flutter file picker shows its Save and Open panels through `osascript`, after asking `which osascript`. Ferry now answers `which` for the Mac tools it stands in for, `choose file name` shows a save panel with the name and folder asked for (Documents when none is), and the path it answers, which the picker turns into one under `/Volumes/Macintosh HD`, reaches the file, as on a Mac.
- **Command keys reach the menus.** A Flutter app takes every key first and hands back the ones it doesn't use. A Command key handed back now goes to the app's menus, so Cmd-Q quits AppFlowy.

It was run with no network, so its update check found nothing. Its cloud sync, sharing and AI need an AppFlowy account and weren't tried.

## DB Browser for SQLite (freemac 1.359)

DB Browser for SQLite 3.13.1, the SQLite editor built with Qt 5, works from its official Mac download with no change to Ferry. A new database is made through the Save panel, a table is made with its Create Table dialog, and rows typed into Browse Data are saved to the file with Write Changes. A cell can be changed in its Edit Database Cell dock, and a column's filter narrows the rows. Its SQL editor highlights and completes as you type, the results show in a grid, and its Plot dock draws them. A table exports to CSV and a CSV file imports as a new table, the file reopens from Recent Files, and its menus work from the menu bar. Cmd-Q asks whether to keep its SQL tabs, as on a Mac. Its update check and remote features were turned off in its settings, and it was run with no network.

## Bruno (freemac 1.357, Ferry 0.175.0)

Bruno 4.4.0, the API client built on Electron, works from its official Mac download. A collection is a folder of plain YAML files: a new one made in Documents, a GET request to a local test server sent and its JSON answer shown, a test script run against the answer and passed, the request saved to its file, and after Cmd-Q and a restart the collection and the request are as they were. Its keyboard hints (⌘ + ↩ to send) draw as on a Mac.

- **The variable list agrees with `getenv`.** Ferry keeps the toolkit variables a Mac program sets, such as `XDG_DATA_DIRS`, apart from this system's, so the system's own GTK still finds its icons. The list a program reads through `_NSGetEnviron` still named this system's `XDG_DATA_DIRS`, though `getenv` gave the program no value for it. Node.js copies the list for each worker thread it starts and asks for every name on it; one name with no value made the copy fail, and the worker started with no environment at all. Bruno's main process stops over that as it starts. The list is now the system's list with the program's own toolkit values in place of the system's, made again when either changes, and a program it starts still gets this system's toolkit variables.
- **A web font's files are each their own.** A web page's font often comes as several files that share one family name, one for each alphabet, and Ferry loaded a font made from such a file again by its family name, so it drew from whichever file of that name came first, or from an installed font of the same name. Bruno's pages, which carry Inter split that way, drew ⌘, ↩ and Cyrillic letters blank, and a font listed after Inter (Arial, Helvetica Neue) drew from Inter's Latin file. Each face of a program's font file is now also listed under a name of its own, which fonts made from that file are loaded by; they still show the file's own family name, and only fonts a program registers take over that name. This touches every Electron app whose pages use split web fonts.
- **Crash reports name this system's library.** A crash in a library of this system now names the library, not "ferry", next to the address.

Its update downloads and usage statistics were turned off in its settings, it was run with no network, and the paid version's buttons ("Try Bruno Ultimate") and Git sync weren't used.

## Notesnook (freemac 1.357, Ferry 0.175.0)

Notesnook 3.4.14, the private note-taking app, works from its official Mac download. It is built on Electron and keeps its notes in SQLite. With "Use offline" it opens with no account; notes are typed and saved as they are typed, a tag is added, search finds a note by a word in it, and a note's context menu pins it, links it to a new notebook and exports it as Markdown through the Save panel. Settings opens with Cmd-, and its Appearance page switches it to dark mode. After Cmd-Q and a restart the notes, notebook and theme are as they were.

- **A menu item's subtitle.** `NSMenuItem` now keeps a subtitle, the second line macOS 14.4 added under an item's title. Electron sets it for each context menu item, and Notesnook quit the moment a note was right-clicked.
- **A look inside a menu's loop enters the loop.** A look for an event that waits for nothing, made inside another run of the loop as a menu's is, now tells the loop's observers it entered and left, as a Mac's does. Chromium keeps a record for each run it sees entered and expects one whenever its work runs; its work ran while the menu was open with none, and Notesnook stopped as its context menu appeared.
- **Fonts added under the Pango lock.** A program's own font is now added to the font configuration, and the font list rebuilt, while no other thread is loading or laying out text. Notesnook's page loads its web fonts on several threads at once, and one of them found the font list half rebuilt and crashed.

Its automatic updates were turned off in its settings, and it was run with no network. Not tried: its account, sync and the encrypted vault, which need its servers; reminders; attachments.

## Logseq (freemac 1.357)

Logseq 2.0.4, the outliner and knowledge base built on Electron and ClojureScript, works from its official Mac download with no change to Ferry. Its journal takes notes, a page link makes a page with its linked references, search finds it, the graph view draws the pages, `t t` switches to its dark theme, a page exports as text and HTML, and the graph exports as a zip of Markdown files through the Save panel. Notes are kept after a restart, and Cmd-Q quits. Its automatic updates and usage data were turned off in its settings, and it was run with no network; its own sync needs an account and wasn't tried.

## Beekeeper Studio (freemac 1.356, Ferry 0.174.0)

Beekeeper Studio 6.3.5, the database manager, works from its official Mac download. It is built on Electron 39 and reaches SQLite through a native Node module. Its demo database opens with its tables in the sidebar; a table's rows show in a grid, and a cell changed there is saved to the file. Queries run in its editor, a table is exported to CSV, and View > Appearance switches it to dark mode. A new SQLite database is made through the Save panel and saved as a connection, and a table created there with a query is in the file. After a restart its connections and theme are as they were, and Cmd-Q asks before closing an unsaved query tab.

- **`__math_errhandling`.** A Mac's math library reports errors through the floating-point exception flags and leaves errno alone, and Chromium in Electron 39 asks which as it starts. Ferry had no such call, so Beekeeper Studio stopped before its first window. It now answers 2, MATH_ERREXCEPT, as on a Mac.
- **Ports freed with their messages.** A message waiting on a port keeps the port alive. When the port's receive right went, Ferry threw its waiting messages away but kept the port, with the eventfd every Ferry port has. Chromium's page process left one of these behind with each key typed in Beekeeper Studio's query editor, until it could make no more and crashed with "resource shortage". The port now goes with its messages; a no-senders notice a port asked to have sent to itself was the same case.

Its update checks for the app, its plugins and its themes were turned off in its settings, and it was run with no network. Exporting several tables at once and its other paid features show an upgrade panel, as on a Mac, and weren't tried. Not tried: server databases such as Postgres or MySQL, SSH tunnels and backups.

## Joplin (freemac 1.355, Ferry 0.173.0)

Joplin 3.7.24, the note-taking app, works from its official Mac download. It is built on Electron and keeps its notes in SQLite. It opens on its Welcome notebook, a new note is typed in and saved as it is typed, a new notebook takes a note of its own, and search finds a note by a word in it. File > Export all > HTML writes every note to a folder chosen in its folder panel, its Options keep what is changed there, and Cmd-Q quits it.

- **A refused connection's error kept.** A program that starts a non-blocking connect waits for the socket to become writable, then reads `getsockopt(SO_ERROR)` to learn whether the connection was made. A Mac keeps the socket's error until that read; Linux forgets it once anything reads it, and Ferry read it to fill in kqueue's write event. libuv, under Node, then read 0 and took a refused connection for a made one. Joplin looks for a free port by connecting to each in turn as it starts, so it found every port "in use" and stopped. Ferry now keeps the error, by socket, until the program reads it itself, after kqueue or poll.
- **The menus the application is given, kept.** `NSApplication` now keeps its Windows, Services and Help menus, as it keeps its main menu, and lets the old one go when it is given another. Electron builds a new menu bar whenever an app's menus change, lets go of the old menus, and asks for the Services menu as it looks through the new ones for an item. Ferry had held on to none of them, so it handed back a menu that was gone, and Joplin quit as soon as anything was typed into a note.

Joplin's update check was turned off in its Options, and it was run with no network: it looks for its plugin repository and its geolocation as it starts and does without them. It doesn't send crash reports unless that is ticked. Not tried: syncing, encryption, images and attachments, plugins from its repository and the Web Clipper.

## Zettlr (freemac 1.354, Ferry 0.172.0)

Zettlr 4.11.0, the Markdown editor for notes and academic writing, works from its official Mac download. It is built on Electron and carries its own pandoc for exports. A folder opens as a workspace with File > Open workspace…, a note is edited and saved with Cmd-S, and File > Export… writes it as HTML. Its Settings open with Cmd-, and keep what is changed there, and once a spelling language is ticked, misspelt words are underlined as you type.

- **Large memory reservations.** The pandoc that Zettlr carries is written in Haskell, whose runtime reserves a terabyte of address space as it starts and uses only what it touches. Ferry asked Linux to set memory aside for all of it, which Linux refused, so pandoc stopped with "memory allocation failed" and every export failed. `vm_allocate`, `mach_vm_allocate` and `mach_vm_map` now reserve fresh memory without setting it aside, as on a Mac, where pages are found when they are first touched.
- **Language identifiers.** `NSLocale canonicalLanguageIdentifierFromString:` now gives a language tag, such as en-US for en_us or zh-Hans-CN for zh_hans_CN. Chromium asks for it when an Electron app lists its spelling languages, so Zettlr's main process stopped on an unknown method as soon as its Settings window opened.

Zettlr runs pandoc through the shell. The shell hands a Mac program to Ferry through binfmt_misc, which freemac sets up; on a system without it, the system's own pandoc, if there is one, runs instead. Its update check was turned off in its settings, and it was run with no network. Not tried: citations, PDF export (it needs a LaTeX setup), Zettelkasten links and its graph view.

## Pixelorama (freemac 1.353, Ferry 0.171.0)

Pixelorama 1.2.4, the pixel-art and animation editor, works from its official Mac download. It is written in GDScript on the Godot engine and draws with OpenGL. Its splash window and New dialog open, the pencil draws on the canvas, and a second layer and a second frame are added. Cmd-S saves the project through its own Save dialog, and it opens again from File > Recent projects. Cmd-E opens its Export dialog, which writes each frame as a PNG. Its menus are native Mac menus, and Edit > Preferences opens its settings.

- **System frameworks by path.** On a Mac every system framework has its folder under /System/Library/Frameworks, and Godot finds OpenGL by asking `NSBundle` for `/System/Library/Frameworks/OpenGL.framework`, then loading the bundle's executable. That folder isn't here, so Ferry gave no bundle, and Pixelorama said it could not start OpenGL and stopped. `bundleWithPath:` given a framework there that has no folder now gives a bundle for Ferry's own framework of that name: the path is the one asked for, the executable is the library Ferry hands out for that framework, and the same bundle comes back each time.
- **Frameworks by identifier before they load.** `bundleWithIdentifier:` with a system framework's identifier, such as `com.apple.opengl`, now finds Ferry's framework of that name in Ferry's frameworks folder even when nothing has loaded it yet.
- **Swap figures.** `sysctlbyname("vm.swapusage")` answers with the swap space's total, available and used bytes and the page size, read from Linux, laid out as the documented `xsw_usage` structure. Godot reads it for its memory figures and printed an error at every start.

Pixelorama has no update check, and it was run with no network. Its colour picker says screen recording is missing until it is allowed, as on a Mac. Cmd-Q does nothing while its splash window is open: Godot hands menu shortcuts to the app, and its open dialog takes them. Not tried: tilemaps, 3D layers, extensions, importing a sprite sheet and video export, which needs FFmpeg.

## MuseScore Studio (freemac 1.352, Ferry 0.170.0)

MuseScore Studio 4.7.8, the music notation app, works from its official Mac download. It is written in C++ with Qt 6, its windows drawn with QML. Its first-start steps run, a new score is set up for flute, notes are typed in from the keyboard, and it plays them back with its own sound while the cursor moves along the score. Cmd-S saves through its Save panel, and the score opens again. File > Export writes a PDF, and the View menu opens the Mixer and its other panels.

- **The main queue a batch at a time.** Each turn of the main run loop now runs only the main-queue work that was waiting as the turn began; work it queues runs in a later turn, as a Mac's run loop serves the main queue. MuseScore's display link queues a frame on the main queue while each frame waits for the screen, so Ferry kept running frames, never let GTK hear that the window had grown, and the window stopped drawing after the first zoom or resize.
- **Timers between batches.** A turn that ran main-queue work lets the next turn fire due timers and read the window system's events before it runs more, without waiting while work is still queued. Work that keeps queuing more, like a display link's, no longer holds timers back.
- **Menus that turn on as they open.** On a Mac a menu's delegate hears `menuNeedsUpdate:` and `menuWillOpen:` as the menu opens, then its items are checked, and Qt apps turn their items on and off only then. Topline opens the menus itself, so Ferry now tells the delegates that the menus opened and closed when the app comes to the front, every two seconds while it stays there, and just before an item is chosen. Before, nearly all of MuseScore's menu items stayed greyed out, and choosing Export or Mixer did nothing.

Its update check was turned off in its Settings, and it was run with no network. It looks for its Learn videos and MuseSounds as it starts, and its crash reporter is set to send crash reports by itself. Not tried: MuseSounds and Muse Hub, saving to the cloud, publishing, MIDI keyboards, printing and parts.

## Flameshot (freemac 1.351, Ferry 0.169.0)

Flameshot 15.0.0, the screenshot tool, works from its official Mac download. It is written in C++ with Qt 6. Its background process starts with its menu-bar icon. `flameshot gui` dims the whole screen; an area dragged out is marked up with its arrow, rectangle and text tools, saved as a PNG through its Save panel, or copied with Ctrl-C to paste into another app. `flameshot config` opens its Configuration window, with its General, Interface, Filename Editor and Shortcuts tabs.

- **Run paths up the chain.** A library named through `@rpath` is now looked for in the run paths of the library that needs it, then in those of each library up the chain that caused it to load, then in the program's, as dyld does. Flameshot's libbrotlidec needs libbrotlicommon and has no run path of its own. QtGui, which loaded it through libfreetype, names the app's Frameworks folder, where both are, but Ferry looked only at libbrotlidec's run paths and the program's, and Flameshot stopped before its first window.
- **A keyboard layout's own tables.** The layout data a keyboard input source gives (`kTISPropertyUnicodeKeyLayoutData`) is now real 'uchr' tables, laid out as UnicodeUtilities.h describes them: a header for one keyboard type, a table that picks a character table for each set of modifiers, and four character tables of 128 keys (plain, Shift, Caps Lock and Control) for the English (US) layout. UCKeyTranslate still reads them. QHotkey, which Flameshot uses for its shortcuts, reads the tables itself to find which key types a character, and found none, so every shortcut failed to set up.
- **Freeing static storage.** `free` given a block in a program's own static storage, not the heap, now leaves it alone, as a Mac's does when no malloc zone owns the block: Ferry notes the address range of each Mac image it maps. Qt deletes every clipboard converter it was given as it cleans up, and Flameshot gives it a static one, so Flameshot stopped the moment a capture was copied.
- **A copied picture, after the app quits.** A picture on the general pasteboard with no text (PNG, TIFF or JPEG) goes on the system clipboard as an image. Whatever an app still owns on the clipboard as it exits, picture or text, is handed to `wl-copy`, which serves it on in the background, as freemac's own screenshot tool does; with no Wayland, it is offered to the X clipboard manager, if one runs. Flameshot's capture process copies and quits straight after, as on a Mac, where the pasteboard outlives the app; before, a copied capture had nothing to paste, and a copied picture had also put empty text on the clipboard in its place.

Flameshot's update check is off in its settings file, and it was run with no network. It asks for screen recording, which was allowed for it. Its global shortcut isn't taken yet, as Ferry doesn't give Mac apps global shortcuts, so `flameshot gui` was started from the command line. Not tried: pinning a capture, uploading (it needs the network), the launcher and a delayed capture.

## Rnote (freemac 1.350, Ferry 0.168.0)

Rnote 0.14.2, the app for handwritten notes and sketches, works from its official Mac download. It is written in Rust with GTK 4 on GTK's own Mac backend and libadwaita. A new document is drawn on with the pen in its colours and widths, and Undo and Redo, Save with its Save panel, opening the file again and Quit work from the keyboard. Its main menu opens and its items work: the dark colour scheme, Settings with its switches, and Export Document, which writes a PDF to a file chosen in its Save panel.

- **Shortcuts on Control.** Apps on GTK's Mac backend take the Mac's Command key as GTK's Meta, and some ported from Linux bind their shortcuts to Control there too: Rnote's undo is Control-Z on a Mac. Here the Ctrl key is Command, so Ctrl-Z reached Rnote as Command-Z and did nothing. Ferry now asks the app's GTK which actions a key starts: a key that one of the app's own Control shortcuts names, and none of its Meta ones, reaches it with Control. Undo, redo, save and quit then work with Ctrl, as they do on Linux; Ctrl with any other key is still Command.
- **The data folders kept apart.** Rnote names only its own bundle's data folders for its GTK. That reached this system's GTK too, which draws the Save panel, and left it with neither its MIME database nor its icons: it could no longer tell that its own icons were SVG files, and Rnote stopped as its Save panel opened. `XDG_DATA_DIRS` is now one of the variables a Mac program keeps to itself, as `GTK_PATH` has been since 1.330.
- **Pop-up menus that hear the pointer come in.** GTK 4 takes a click in one of its pop-up menus for a click outside it unless it heard the pointer come into the pop-up, from the entered event of the tracking area its view adds, which it reads from the queue itself. Ferry told an area's owner directly and queued nothing, so every item of Rnote's main menu closed the menu and did nothing. A tracking area that asks for entered and exited events now gets them queued ahead of the move that caused them, carrying the area and its user info, as on a Mac; sent on, they reach the area's owner as before. An entered event a program makes itself names its area by the area's tracking number, as GTK 4 makes one for a window it shows under the pointer.
- **Where a panel opens.** An Open or Save panel the program gives no folder opens where the user last chose a file in that app, or else in Documents, as on a Mac. It had opened in the folder the program was started from, which for an app opened from the desktop is no folder of the user's.

Rnote has no update check, and it was run with no network. On a test display with no compositor, the shadow around its pop-up menus is drawn grey; on the desktop it is see-through. Not tried: the text and selection tools, image import, PNG and SVG export, printing, and a pen with pressure.

## Sioyek (freemac 1.349, Ferry 0.167.0)

Sioyek 2.0, the PDF reader for papers and books, works from its official Mac download. It opens a PDF given to it and one picked in its Open panel, pages through it, zooms and fits it to the window, switches to its dark mode, searches it and steps through the results, filters its command palette as it is typed, sets bookmarks, and jumps from its table of contents. Text selected with the mouse goes to the clipboard with Cmd-C, Cmd-Q quits it, and the next start opens the file at the page it was left on.

- **Wide characters with the Mac's masks.** A Mac program asks `std::ctype<wchar_t>` whether a character is a space, a letter or a digit with the Mac's numbers for those classes, and this system's libc++ numbers them differently, so a wide stream found no spaces and read a whole line as one word. Sioyek reads its settings that way and rejected every line. The facets a program now gets turn the masks both ways, for one character, a range and a scan, in the "C" locale and named ones.
- **A wide stream's `ignore`.** A wide stream's `ignore`, `overflow` and `pbackfail` take a `wint_t`, an `int` on a Mac and unsigned here, so their names differ by one letter. Ferry finds them under the Mac's names, and the SDK lists those so a program builds against them. Sioyek had stopped at start-up.
- **Qt's application menu.** Qt gives an app the application menu (About, Hide, Quit with Cmd-Q) with `setMenu:` on the application, which on a Mac is its main menu. Ferry kept it apart, so a Qt app with no menu bar of its own had none, and Cmd-Q reached Sioyek as the letter q.
- **Copied text from Qt 5.** Qt 5 writes copied text through the Pasteboard Manager as UTF-16 and Mac Roman, often as promises it keeps when they are read, and never as UTF-8. AppKit's plain string type now reads any of those forms, and the desktop's clipboard gets the text. Text copied in Sioyek had reached the clipboard empty.

Sioyek's update check is off in its settings file, and it was run with no network. On a test display with no window manager its window comes up 500 by 500, as Qt asks the desktop to maximize it; on the desktop it fills the screen. Not tried: highlights, portals, Synctex, its second window, printing, and its paper downloads, which need the web.

## MacDown (freemac 1.348, Ferry 0.166.0)

MacDown 0.7.2, the Markdown editor, works from its official Mac download. It opens a file, colours the Markdown as it is typed and keeps the preview beside it up to date, saves, opens a file again from Open Recent, exports the page as HTML with its styles or as a PDF, and undoes a run of typing with Cmd-Z. Cmd-Q with unsaved changes saves them first, as a Mac does for an app that autosaves. All five of its settings panes lay out as on a Mac.

- **Checkboxes and pop-ups under Auto Layout.** A Mac lines a checkbox up by the 14 points in the middle of its 18-point frame (12 for a small one), and a pop-up by its bezel, 2 points in from the top of its 25-point frame and 3 from the bottom. Ferry had lined up the whole frame of a checkbox and given pop-ups a push button's insets, so the checkboxes in MacDown's Markdown settings were drawn over each other and its Rendering settings overlapped.
- **Titled boxes from a nib.** A box's content view can be measured by its constraints from the top of the box or from under its title. Ferry now reads which from the frames the nib keeps, so the Markdown settings' boxes and the Editor settings' boxes both come out as drawn.
- **A label held two ways.** A label held by its middle to a pop-up and by its baseline to a checkbox grew a little taller at every layout, and MacDown's Editor settings stretched until they ran off the window. It keeps its height now.
- **Panes that appear.** Setting a window's content view now tells the view controllers of the old and new views that they disappear and appear. MacDown's settings fill their lists of fonts and themes when they appear, and some had come up empty.
- **Printing web pages.** The older `WebView`'s print operation, and `WKWebView`'s, now have WebKitGTK print the page into a PDF that AppKit's printing draws page by page. MacDown's Export to PDF had written an empty file.
- **The editor's own colours.** A compiled nib keeps whether a clip view draws its background in its flags, and Ferry had always drawn it. MacDown paints its editor theme on a layer behind a clip view that doesn't, so its dark theme came out as dark text colours on white. The clip view now reads the flag, and its scroll view follows it.
- **Undo in text views.** Ferry's text views had no undo. Now a text view that allows undo gives each change to its undo manager, the delegate's or else the window's, which in a document window is the document's: a run of typing, and deleting back over it, is one Typing step, Cut and Paste are steps of their own, and moving the insertion point starts a new one. A document counts each step as an edit. MacDown's document never knew it was edited, so it quit without saving what was typed; now it saves it.

MacDown's Sparkle update check stays off, and it was run with no network. Not tried: printing to a printer, MathJax, its own themes, and installing its `macdown` command.

## Processing (freemac 1.347, Ferry 0.165.0)

Processing 4.5.8, the creative-coding tool, works from its official Mac download. Its welcome window, drawn by Compose and Skia, lists example sketches; its Swing editor colours the code as it is typed; and each sketch runs in a Java virtual machine of its own, drawn with Java2D or, for 3D, with OpenGL through JOGL. A 2D sketch follows the mouse, a lit 3D cube turns, the MoveEye example's camera follows the mouse, an SVG example draws its picture, and a sketch saved through the save panel opens again from My Sketches. Cmd-Q with unsaved changes asks whether to save them, and Don't Save quits.

- **The older display-mode calls.** JOGL asks for the screen's refresh rate with `CGDisplayCurrentMode`, which describes the mode as a dictionary, and a 3D sketch crashed when Ferry hadn't it. It and `CGDisplayAvailableModes`, `CGDisplayBestModeForParameters` and `CGDisplaySwitchToMode` are in now, built on the display's one mode.
- **Finding OpenGL's calls.** JOGL looks its OpenGL calls up with `NSAddImage` and `NSIsSymbolNameDefinedInImage`, calls from before `dlopen` came to the Mac. Both are in, and the SDK declares the whole family.
- **OpenGL 2.1 in a legacy context.** On a Mac the legacy profile is OpenGL 2.1, and JOGL won't make a legacy context it is told is newer. Mesa's compatibility profile is 4.5 or so, so every 3D sketch stopped with "profiles not available". A legacy context now reports 2.1 and shading language 1.20, as on a Mac, while the calls are still Mesa's.
- **`NSViewGlobalFrameDidChangeNotification`**, posted when a view moves or changes size, which JOGL listens for to keep its drawing the size of the window.
- **A Java app's menu.** Java's AWT loads its default menu from the system's Java framework, which isn't here, so Processing had no menu bar and Cmd-Q, Cmd-R and its other shortcuts did nothing. Ferry now gives a Java app the usual application menu (About, Settings, Services, Hide, Hide Others, Show All and Quit), and AWT adds the app's own menus after it.
- **Bringing a window forward.** On a Mac `-orderFront:` brings a window forward and leaves the keys where they are; Ferry's also focused it. Java brings a dialog's owner forward when the dialog becomes main, and the dialog forward when its owner becomes key, so the two took the focus from each other without end and Processing's "save changes?" box opened blank. An already shown window is now only raised while another of the app's windows has the keys; `-makeKeyAndOrderFront:` still focuses it. Every Java app's owned dialogs draw now.

Processing downloads its list of libraries, modes and tools every time it starts, and has no setting to stop it, so on the test machine it was run with no network; its update check is off in its preferences. Not tried: the managers for libraries, modes and tools, exporting a sketch as an app, the debugger, and P2D sketches with shaders.

## Wings 3D (freemac 1.346, Ferry 0.164.0)

Wings 3D 2.3, the 3D modeller, works from its official Mac download. It starts, builds the light for its shaded view, makes a cube from its right-click menu, picks a face and extrudes it, saves the model through the save panel and opens it again, switches between its shaded and flat views and its cameras, and asks to save before Cmd-Q quits it. It is the first app tried that runs on the Erlang virtual machine, which starts from a shell script in the app, and the first to use OpenCL.

- **Erlang's limits and clocks.** Erlang's socket module asks how many buffers one write may take, and stopped the virtual machine at start-up when that came back as -1; `sysconf` now answers it and the other limits Erlang reads. `posix2time` and `time2posix` give the time back unchanged, as a Mac's time zones count no leap seconds.
- **OpenCL.** A Mac has `OpenCL.framework`, and Ferry opens the standard OpenCL loader in its place, which freemac ships with PoCL to run the work on the processor. Wings builds the light for its shaded view with it; the first time, on a machine with no graphics card, that takes a few minutes behind its splash.
- **Children when `SIGCHLD` is ignored.** Erlang ignores `SIGCHLD`, as many servers do. On Linux that reaps every child the moment it ends, so PoCL's compiler, which waits for the linker it starts, found no child and Wings stopped. On a Mac a program that ignores `SIGCHLD` still finds its children reaped, so Ferry now reaps them itself, and only the ones the program forked or spawned; a library that starts a child of its own and waits for it finds it as on Linux. Reading `SIGCHLD` back still says it is ignored.

Wings' pop-up menus draw on a see-through window over the whole screen; on the desktop that window is clear, but on a test display with no compositor it shows grey. Not tried: subdivision, UV mapping, rendering, plug-ins and exporting to other formats.

## Brave (freemac 1.345, Ferry 0.163.0)

Brave 1.100.62 (Chromium 158), the web browser, works from its official Mac download. It opens a local page, runs its JavaScript, takes typing in a page and in the address bar, opens new tabs and windows, shows its Settings, and quits with Cmd-Q and opens again. Only local pages were tried, as freemac's rules for this work keep it off the web; its update checks, statistics and crash reports are switched off as it starts, and its crash report prompt was always answered Block.

- **Chromium's own ports.** Chromium's processes talk over Mach ports they pass to each other, and its channels ask for a no-senders notice on a port before the other side has written. Ferry sent that notice at once, as nobody in this process held a send right, and each channel closed as it opened, so the page process never drew. A receive right that came from another process now gets no notice while a process that was told of the port is alive, and gets it, from the kernel, when that process ends. The port of a process that ends becomes a dead name with its notice, the notice holding a reference of its own as on a Mac, and a dead name can still be sent in a message, arriving as `MACH_PORT_DEAD`.
- **Started as a Chromium browser.** Ferry finds a Chromium browser by the page helper in its framework's Helpers folder and starts it as it starts an Electron app: without the Mac app sandbox, which Ferry doesn't have, and with its pages drawn by the graphics card. Brave shows a bar saying it runs with an unsupported flag, `--no-sandbox`, for that reason.
- **Window frames and glass.** Brave builds its title bar on subclasses of `NSThemeFrame` and `NSNextStepFrame` and its frame's backdrop on macOS 26's `NSGlassEffectView`; all three are now there. A bitmap gives its colour space as an object, and the private Services classes Chromium swaps methods on exist, with an empty Services menu.
- **Quitting.** Brave matches Cmd-Q itself and then asks its menu to perform the item, which Ferry's menus couldn't. Its quit then closed every window and kept running, because Chromium posts `NSApplicationWillTerminateNotification` itself once its last window has closed, and its delegate ends the run on hearing it; Ferry told the delegate only of the notifications it posted. On a Mac the delegate hears them through the notification center, as it now does here. `CFRunLoopRunInMode` also runs in the mode it is given and tells the run loop's observers it entered and left, which Chromium counts to know how deeply its loops are nested.
- **Smaller pieces.** `getmntinfo_r_np`, `_dirhelper` and `confstr`'s per-user folders; and `backtrace` looks up the thread's stack once, as Chromium takes a backtrace for every task it posts and the lookup read the whole memory map on the main thread.

The window's close, minimise and zoom buttons aren't drawn, as Brave draws its own title bar over the frame Ferry gives it. Not tried: web sites, sign-in, sync, extensions, Brave's wallet, VPN and Tor windows, downloads, printing, video and sound.

## mGBA (freemac 1.344, Ferry 0.162.0)

mGBA 0.10.5, the Game Boy Advance emulator, works from its official Mac download. It opens a game, runs it at full speed with its picture drawn through OpenGL and its sound through SDL, and takes the arrow keys as the console's buttons. The game tried was a small one written for this test, as no real game can be in the repository: colour bars, a box the arrow keys move, and a 440 Hz tone.

- **A thread's own `pthread_t`.** On a Mac, `pthread_t` points at the thread's structure, and the `pthread_cleanup_push` and `pthread_cleanup_pop` macros a Mac program is built with write the thread's list of cleanup handlers into it. Qt's threads do this as each begins. Ferry handed Mac programs this system's own thread block, whose second word is the table of the thread's thread-local storage, so every Qt thread wrote a stack address over it. Nothing noticed until a library loaded later used thread-local storage from such a thread: Mesa's LLVM, as mGBA's video thread first drew, crashed there. A Mac program now gets a handle of its own for each thread, kept in Ferry's thread-local storage, with a Mac's signature and the same list of cleanup handlers Ferry's own macros keep, so `pthread_exit` runs both kinds. Every call that takes or gives a `pthread_t` turns one into the other.
- **The first responder when a window is shown.** A Mac window shown with no first responder chosen starts at the first view of its content that takes one, which is why a dialog's first text field has the caret. Ferry only did this when the program named an initial first responder. Qt never makes its own view first responder and counts on this, so mGBA's key presses stopped at the window and the game never saw them.
- **Sliders' cells.** A slider made in code had no cell. Qt 5 draws every `QSlider` on a Mac by setting up an `NSSlider` and asking its cell to draw the bar and the knob, so mGBA's volume sliders, and any Qt 5 app's, were blank. A slider now makes its cell when asked, holding its range and value.
- **Open panels filtered by their delegate.** Qt's file dialogs don't give the panel a list of file types. They put their own Format list under it and answer `panel:shouldEnableURL:` for each file, which on a Mac greys out the rest. Ferry's panel didn't ask, so mGBA's Load ROM listed every file in the folder. It now asks the delegate about each file and lists only those it allows, with folders always listed. The Format list under the panel shows as the chooser's own list, and a format picked there now reaches the program while the panel is still up, so the files are asked about again at once rather than when the panel closes.

## Gramps (freemac 1.343, Ferry 0.161.0)

Gramps 6.0.8, the family tree app, works from its official Mac download. It imports a tree, lists its people, edits a person, draws pedigree and fan charts, and makes reports as PDFs, with Graphviz charts drawn by the copy of Graphviz it brings.

- **The `defaults` command.** Gramps finds the user's language by running `defaults read -g AppleLocale`, as many Mac programs written in Python and shell do, and warned on every start that it couldn't. Ferry now has a `defaults` of its own, a Mac program built with its SDK, and a Mac program that runs `/usr/bin/defaults` gets it however it starts it. It reads, writes, deletes, imports and exports settings in the same files `NSUserDefaults` keeps, prints them in the Mac's format, and `defaults write -g` sets a setting for every app. The global domain gives `AppleLocale` and `AppleLanguages` from the system's language.
- **Dialogs off the top.** Windows that would come up with their title bar above the screen were brought down onto it, but child windows were left where the app put them. GTK makes its dialogs children of the window they belong to, so Gramps' Edit Person came up with its title bar out of reach. Titled child windows now come down too.
- **Graphviz charts.** Gramps runs `dot` from its bundle through the shell. That works where Ferry is registered to run Mac programs, as freemac and the .deb set up.

## FontForge (freemac 1.342, Ferry 0.160.0)

FontForge 20230101, the font editor, works from its official Mac download. A new font's glyph opens from the font view and takes a drawn outline, Generate Fonts writes an OpenType font, and the font saves as a .sfd and opens again. FontForge brings its own GTK 3, whose Mac backend draws with Cairo over Core Graphics and reads events straight from AppKit's queue, so it reaches parts of Ferry other apps don't.

- **Text.** Cairo's Quartz backend looks up a set of Core Graphics font calls as it starts and makes no fonts at all if any is missing; Ferry lacked four of them, so every label and menu drew as empty boxes. `CGFontGetGlyphsForUnichars`, `CGFontGetFontBBox`, `CGFontGetGlyphPath` and `CGContextGetAllowsFontSmoothing` are in now, and Pango's text draws.
- **Clicks on lists over dialogs.** GTK learns which of its windows has the pointer only from the entered and exited events of a tracking rectangle on each window's view, and it takes them, like every other event, from the queue. Ferry made them only inside `sendEvent:`, which GTK never calls for a move, so it kept sending clicks to the window the pointer had been in before. Picking OpenType from the format list in Generate Fonts, where the list hangs over the dialog, closed the list instead. Tracking rectangles now get their entered and exited events in the queue, ahead of the move that crossed them, as on a Mac; sent on, they still reach the rectangle's owner.

## DOSBox Staging (freemac 1.341, Ferry 0.159.0)

DOSBox Staging 0.83.1, the DOS emulator, works from its official Mac download. It is the first app tried from a download that is built on SDL 2, which many games and emulators use. Its DOS prompt takes commands, a folder of the Mac's mounts as drive C, a program draws in VGA graphics, the PC speaker sounds, and Alt+Return takes it to full screen and back.

- **Preferences.** SDL keeps an app's settings in `~/Library/Preferences`, and DOSBox quit at once when it couldn't make its folder there. That folder is now made with the user's other settings, in `~/.config/ferry/preferences`, and `FSFindFolder` gives it too.
- **Complex numbers.** The compiler turns multiplying and dividing complex numbers into calls to helpers, `__muldc3` and `__divdc3` among them, which DOSBox's sound filters use. Ferry now has them, for double, float and long double.
- **Window settings.** SDL sets `oneShot` and `mouseConfinementRect` on every window it makes, and Ferry's `NSWindow` didn't answer to them. They now keep what they are set to; the pointer isn't held inside the rectangle.
- **The audio thread.** SDL's audio thread makes its queue with that thread's run loop and then runs the loop a tenth of a second at a time. On a Mac the queue puts a source on the loop, so the loop waits. Ferry's queue put nothing there, so the loop returned at once and the thread took a whole core. The queue now adds a source to the loop it is given and takes it off when it goes.

Its OpenGL window, keyboard, full screen and sound needed nothing more. Without a graphics card, Mesa draws its CRT shader in software, which takes about two cores at 70 frames a second; picking a plainer shader in its settings costs less.

## Tiled (freemac 1.340, Ferry 0.158.0)

Tiled 1.12.2, the map editor for games, works from its official Mac download (its Qt 6.11 build). A new map takes a tileset made from a picture, is painted with the bucket fill and the stamp brush, saves as a .tmx, reopens, and exports as a PNG.

- **Windows that start off the screen.** Qt's native menu bar needs the main window to exist, so Qt makes it while the window is still small, centred at that size, and then grows it from that top-left corner when it is shown, expecting the window manager to place it. Tiled's 1200 by 700 window came up with a third of it past the right and bottom of a 1440 by 900 screen. The first time a window comes on screen, one that runs off the screen's right or bottom edge now comes back inside, its left and top edges staying on screen.
- **Tracing.** `FERRY_WINDOW_TRACE=2` prints each frame change's call stack with names, which showed where Qt made the window.
- **Zoom before a window is shown.** LibreCAD 2.2.1.6, the 2D CAD app, calls Qt's `showMaximized()` on its first start, and Qt zooms the window before it orders it front. `zoom:` only toggled a flag then, and asked GTK to maximize a window that didn't exist yet, so the window came up at Qt's default size. Zoom now works as on a Mac whether or not the window is on screen: it grows the window to the visible screen, as the delegate's `windowWillUseStandardFrame:defaultFrame:` would have it and no bigger than its maximum size, asks `windowShouldZoom:toFrame:` first, and a second zoom puts the window back where it was (or zooms it again if it was moved or resized since). On Wayland, where the compositor places windows, it is asked to maximize the window, now or when the window is made.

Tiled's open and save panels, its single running copy (a second launch hands its file to the first), its File menu and its image export needed nothing more. Its update check and news feed, both on by default, were turned off in its settings before the first start, so the test machine didn't reach the internet.

LibreCAD 2.2.1.6 works from its official Mac download with that fix: its first-start dialog, then lines and a circle drawn from its command line, a drawing saved as DXF through the save panel and opened again through the open panel, and its print preview exported as a PDF.

Shotcut 26.11.15 and KeePassXC 2.8.0, newer than the releases tried before, work as they ship: Shotcut opens, edits and exports a video with a text filter and reopens its project, and KeePassXC makes, saves, locks and unlocks a database with an entry holding a generated password.

## Avidemux (freemac 1.339, Ferry 0.157.0)

Avidemux 2.8.1, the video editor, now works from its official Mac download (its Qt 6 build). A video opens and plays, its encoder and file type are picked from its lists, a filter is added and previewed, and the video saves as a re-encoded MP4.

- **Drop-down lists.** Qt draws a combo box's list in a pop-up window of its own, and closes its pop-ups when the window under them loses key. Where the keyboard focus follows the pointer, as on an X display with no window manager, the list opened under the click and took the focus from Avidemux's window before it could say it had, so Ferry took key from the window and the list closed the moment it opened. A pop-up that can't become key and holds the pointer now leaves the key window key, as on a Mac, where a menu never takes the keys. When the focus then leaves the pop-up, Ferry asks again whether the key window still has it.

Avidemux's encoders (x264 among them), its MP4 muxer, its filters and their preview ran with nothing more from Ferry. Not tried: cutting with the A and B markers, other encoders, encoding the audio, subtitles, and its scripting and batch jobs. Sound wasn't heard, since the test machine had no sound server it could reach.

## Mumble (freemac 1.338, Ferry 0.156.0)

Mumble 1.5.735, the voice chat app, now works from its official Mac download. Its audio wizard picks the microphone and speakers, shows the microphone's level as you speak and finishes; its certificate wizard makes a certificate; and its server list keeps servers you add.

- **Menus over a dialog.** While a window runs modal, Ferry brought it back to the front whenever another window was ordered front, pop-up menus included, so the device lists in Mumble's wizard opened under the wizard. A window at a higher level than the modal window, like a menu, now stays above it, as on a Mac. Qt's pop-ups are windows of their own that say they work when modal; the modal session now gives them their clicks, and their keys when they are the key window, instead of dropping them.
- **A quiet microphone.** Ferry read from the sound server until the samples it asked for came. When a microphone stopped sending, as one does when the server suspends it, the read waited forever, and so did Mumble when its wizard finished and stopped recording. Ferry now reads with a time limit and fills what didn't come with silence, so recording goes on and stops at once.
- **Bonjour.** Mumble looks for servers on the local network with Bonjour and quit when the browse call wasn't there. Bonjour's calls now answer that its service isn't running, as on a Mac without it, and Mumble lists the servers you add.
- **Certificates.** Qt asks the system for each authority's trust settings before trusting it. Ferry refused, so Qt trusted none of them. A system authority now has empty settings, which on a Mac means trusted for everything.
- **Settings.** Mumble's Settings window crashed as it opened. Qt takes a picture of the screen to draw a page, and `CGDisplayCreateImage` gave none, so Qt drew into a missing context. That call now gives a picture, blank unless the user has let the app record the screen, as on a Mac. Core Graphics calls given no context also do nothing now, with a note on stderr, instead of crashing. The Audio Input page shows the microphone's level as you speak.

Not tried: connecting to a server, which the test machine couldn't reach, push-to-talk keys, the overlay itself and positional audio. The Overlay page's installation note is cut off at the bottom.

## GnuCash (freemac 1.337, Ferry 0.155.0)

GnuCash 5.10, the accounting app, now works from its official Mac download. A book set up with its assistant takes transactions, saves as SQLite or XML and opens again, and its Balance Sheet and pie charts draw in its web view.

- **Its database driver.** GnuCash saves to SQLite through libdbi, which loads its drivers with `NSCreateObjectFileImageFromFile` and `NSLinkModule`, calls that macOS still has though they are long deprecated. Ferry now links a bundle from its file this way (an image in memory still fails cleanly, as Tcl expects), and gives the old `get_etext`, `get_edata` and `get_end`, which the Boehm collector under GnuCash's Scheme links.
- **Reports.** WebKit's allocator keeps a cache per thread in the thread block and expects a key's slot to be empty by the time the key's destructor runs, as on a Mac. Ferry's copy of the value was left in the slot, so the cache was used after it was freed and GnuCash crashed as a report's threads ended. The slot is now cleared first.
- **Pop-up lists.** GTK closes a pop-up list on a long press. Ferry gave each event the time it was read, so a quick click that waited while the list was built looked long, and the list closed at once. A button event now carries the time it happened. A borderless window that can't be resized, as GTK makes its pop-ups, also takes the frame it is given rather than its minimum size, so the long list of currencies fits the screen and scrolls.
- **Menus.** GTK's Mac menu code asks its own `NSMenuItem` subclass for separators and calls its methods on them; `separatorItem` now makes an item of the class it is asked of. With `FERRY_MENU_BUS=1`, an app's menus are offered on the session bus in an X11 session too, so a tool or a test can read and use them.

Not tried: online banking (AqBanking), importing bank files, scheduled transactions, business features and printing.

## OpenShot (freemac 1.336, Ferry 0.154.0)

OpenShot 3.3.0, the video editor, now works from its official Mac download. A video imports with its thumbnail, goes on the timeline from the menu or by dragging it there, plays in the preview with sound, saves as a project and exports to an MP4 file.

- **Starting.** OpenShot's bundle runs a shell script that starts its Python program, and it has no QtWebEngineCore framework: its web engine process sits next to the program instead. Ferry now gives such a bundle the same Qt WebEngine settings as one with the framework (the sandbox off, pages drawn in software), and runs the script with them so the programs it starts have them too.
- **The timeline.** OpenShot draws its timeline as a web page. Chromium 87, inside Qt 5, adds one to its task port's send right before it hands the port to its browser process. Ferry refused that, so the browser process saw a bad handle and shut every page down. Ferry now lets a program add to and take from the send rights of its own task and threads, which never run out.
- **Colours.** Qt reads colours from images with `NSBitmapImageRep`'s `getPixel:atX:y:`, which Ferry didn't have. It now reads and writes a pixel's samples in the layout the program gave the image, 8 or 16 bits, or fewer packed into a byte.
- **Dragging a clip.** Qt 5 starts a drag with `dragImage:at:offset:event:pasteboard:source:slideBack:` and expects the call to come back only once the drop is over, as on a Mac. Ferry's came back at once, so Qt forgot the drag and the timeline refused the clip. The call now handles the mouse until the drop.

Not tried: effects, transitions, titles (they need Blender or Inkscape) and hardware encoding. With an unsaved project to recover, OpenShot recovered it rather than open the project named on its command line.

## Hydrogen (freemac 1.335, Ferry 0.153.0)

Hydrogen 1.2.4, the drum machine, now works from its official Mac download. A beat programmed in its pattern editor plays at the right tempo, the song saves and opens again, and it exports to a FLAC file that holds the beat.

- **Exporting a song.** To export, Hydrogen stops its Core Audio driver, which stops and disposes of its output unit, and then deletes the driver, whose destructor does the same again. A Mac refuses calls on a unit that is gone, but Ferry read the unit's freed memory and Hydrogen crashed. Ferry now keeps a list of the units that are open and refuses calls on any other with an error. A disposed unit's memory is also kept for a while, so that a new unit can't take its address while the app still holds the old one.

Hydrogen also asks the output device for its input latency when it starts, which a device with no input doesn't have, so it logs "Couldn't get device latency", as it does on a Mac. Not tried: MIDI input from a real keyboard, JACK, the sample editor and LADSPA effects.

## Cardinal (freemac 1.334, Ferry 0.152.0)

Cardinal 24.12, the modular synthesizer built from VCV Rack, now works from its official Mac download, the first app built with DPF and pugl, the toolkits behind many open-source audio plug-ins. Its default patch runs at about 30 frames a second, cables drag between modules, a VCO plays at the right pitch, and a patch can be saved and opened again.

- **The audio device's format.** RtAudio asks the output device itself for its physical format, which a Mac answers with its first stream's. Ferry only answered on the stream, so Cardinal stopped with an audio error. A device now answers the stream format questions for its first stream in the scope asked, and takes a new format the same way.
- **Right-clicks.** Ferry gave a right-click button number 2, the middle button's, so pugl never saw one and module menus never opened. The right button is now 1 and the middle 2, as on a Mac.
- **Errors from a large function.** A C++ error raised inside a function with a frame of a page or more made the app quit instead of showing it. Such functions probe the stack before they grow it, and the unwinding information the compiler gives them points one byte past their frame size, so Ferry read a size of billions. Ferry now reads the size from the function's own first instructions.
- **Saving a patch.** Cardinal packs a patch with libarchive, which asks `copyfile` whether each file has extended attributes, giving no second file name. Ferry refused that question, so every save failed with "Could not check extended attributes". `COPYFILE_CHECK` now answers it.

Not tried: MIDI from a real keyboard, audio input, and its remote and Carla modules. Its AU, VST2, VST3 and CLAP plug-ins need a host app.

## Surge XT (freemac 1.333, Ferry 0.151.0)

Surge XT 1.3.4, the software synthesizer, now works from its official Mac download, the first app built with JUCE, the C++ toolkit many audio apps and plug-ins use. Its whole synth window draws, its main menu and submenus work, and its on-screen keyboard plays notes to the sound output at the right pitch, stopping when the key is let go.

- **Missing calls.** Surge XT stopped at launch on calls Ferry didn't have: vDSP's element-wise calls in single and double precision and its out-of-place FFT, the Unicode to text converter, interval timers (`setitimer`), MIDI 2.0 event lists, audio work groups, `NSPageSize` and `NSWindowWillMoveNotification`.
- **The window under the pointer is the one in front.** JUCE asks which window is under the pointer to decide whether it is over a pop-up menu. Ferry listed the key window first, so a menu over the main window looked like it was outside itself: hovering did nothing and a click closed it. Windows are now listed front to back, by level and then by the order they came forward.
- **No more missing letters.** JUCE lays text out with ligatures turned off and then takes one glyph for each character. Ferry ignored that setting, so "fi" and "ti" became one glyph and every letter after them moved over by one, which left gaps like "Confirm atch oading". Ligatures now follow `kCTLigatureAttributeName`.

Not tried: the patch library, the tuning editor and MIDI from a real keyboard. Its AU and VST3 plug-ins need a host app.

## Scribus (freemac 1.332, Ferry 0.150.0)

Scribus 1.6.6, the desktop publishing app, now works from its official Mac download: a new document, a text frame with typed text, a polygon, saving the .sla and opening it again, an image frame and its Get Image dialog with a preview, fitting the image to its frame from the frame's right-click menu, and exporting the page with its image as a PDF, with the question before the old PDF is replaced. Scribus is written in C++ with Qt 5.15.12. What it needed:

- **A mouse button's release reaches its window during a modal dialog.** Scribus opens its Get Image dialog on the second press of a double-click on an image frame. The button's release came while the dialog ran modal, and Ferry kept every mouse event for another window from it, so Qt never heard the button go up. After the dialog closed, Qt took the next right click for a drag with both buttons and showed no menu. A modal dialog now lets through the release of a button, to the window that had the press, and still keeps that window's presses, moves and keys from it.
- **Only the default button is blue.** Qt 5.15.12 draws every push button and every tab with one shared NSButton. A selected tab sets it to push on/off and turns it on; a push button then sets its key equivalent, Return for the default one and nothing for the others, and leaves the state as the tab left it. Ferry filled any rounded button that was on with the accent colour, the way Qt 5.15.2 marks its default button (freemac 1.308), so in dialogs with tabs, such as Save as PDF, every button was blue. A button whose key equivalent was set after its state now takes its colour from the key equivalent alone.

Not tried: master pages, colour management, scripting and printing.

## MeshLab (freemac 1.331, Ferry 0.149.0)

MeshLab 2025.07, the editor for 3D meshes and scans, now works from its official Mac download: its usage-statistics question, its Open Options dialog, opening an STL mesh, turning it in 3D, smoothing it with a filter, saving it in place, saving it as PLY and OBJ through Export Mesh As and the Save panel's Format menu, and importing the saved PLY back as a second layer. MeshLab is written in C++ with Qt 5.15 and draws its meshes with OpenGL. What it needed:

- **Windows no smaller than their minimum size.** Qt gives a dialog its minimum size and then sets its frame, at first to 100 by 30 points. Ferry holds a window's drawing area at its minimum size, so the window stayed big while Ferry took the small frame as set, and Qt laid the dialog out in a corner: MeshLab's Open Options dialog showed one corner of its controls on an empty window. A frame set smaller than the window's minimum is now raised to it, growing down from the top edge asked for, so the window, its frame and Qt's layout agree.
- **The right file in the replace question.** A Save panel's Format menu gives the file its new extension when the panel closes (freemac 1.252). GTK's file chooser asks whether to replace a file before that, of the name still in the box, so picking PLY for vase.stl asked whether to replace vase.stl and then wrote vase.ply. A Save panel with choices under it now answers that question itself: when the format gives the file another name, no question if no file has that name, and if one does, the new name goes into the box for GTK to ask about when Save is pressed again.

Not tried: MeshLab's many other filters, painting, measuring, aligning scans and rendering snapshots. Once a mesh is open, its main window grows and can run past the bottom of a small screen.

## Gaphor (freemac 1.330, Ferry 0.148.0)

Gaphor 3.3.2, the UML and systems modeling app, now works from its official Mac download: its welcome window, the UML example, opening a diagram, adding a class, saving the model through the Save panel, and after a restart finding the model under Recently Opened and opening it again through Open Model…. Gaphor is written in Python and draws itself with GTK 4 on GTK's own macOS backend, through PyGObject, with PyObjC for the few Mac calls it makes. After Pinta, it is the second GTK 4 app under Ferry, and the first to reach GTK from Python. What it needed:

- **libffi's closures where a Mac keeps them.** Every GTK callback Gaphor's Python makes goes through a libffi closure. A Mac's libffi keeps its cif, function and user data 8 bytes nearer the start of a closure than this system's does, and the Mac-built GObject Introspection in Gaphor's bundle reads them there. Ferry now hands such a program each closure 8 bytes in, so the fields line up, whether it reaches libffi by its name or through `dlsym`.
- **The program's toolkit settings kept apart.** Gaphor points its own GTK at the image loaders and modules inside its bundle with `GTK_PATH`, `GDK_PIXBUF_MODULE_FILE` and a few more. Ferry draws Open and Save panels with this system's GTK in the same program, which read the same settings, loaded the Mac modules and stopped. What a program sets for these few settings it now reads back, and this system's libraries go on seeing their own.
- **Panels that leave the app's own loop running.** GTK's macOS backend fetches events from inside its own poll, and ignores the run loop while it does. Ferry had shown a sheet's Open or Save panel and waited for it right there, so Gaphor's own loop stopped and its windows froze behind the panel. A panel begun as a sheet now just shows and answers its handler when the user closes it; `runModal` turns the run loop in a modal mode until then. A name the app refuses, or a folder chosen in a Save panel, keeps the panel up, as before.
- **Windows that stay drawn.** GTK's macOS backend splits a window into tiles and, when the layout of its tiles changes (a toast appearing and going away does it), makes new empty tiles that it then fills only where something changed. The rest of Gaphor's window went blank after a save. When the tiles change, Ferry now has GTK fill them all from the frame it already drew.
- **Small things PyObjC and Gaphor look for.** Core Foundation's `__NSCFType` class (and its older name `NSCFType`), which PyObjC builds its CF wrappers on; the user's languages under `AppleLanguages` in the global defaults, which Gaphor reads as it starts; and Apple Color Emoji among the fonts, standing for this system's emoji font.

Not tried: SysML, C4 and Gaphor's other model kinds, code generation, and exporting diagrams as pictures. Two small help icons in its property editor show as boxes.

## Xournal++ (freemac 1.329, Ferry 0.147.0)

Xournal++ 1.3.5, for handwritten notes and marking up PDFs, now works from its official Mac download: its notebook page, writing with the pen, the highlighter and the text tool, saving a .xopp file through GTK's save dialog, opening a PDF, marking it up and exporting the result as a new PDF. It is written in C++ with GTK 3 on GTK's Mac (Quartz) backend, draws with cairo and reads PDFs with poppler. What it needed:

- **Upright windows from an unflipped view.** GTK 3.24.51 draws each window into an IOSurface and hands it to its view's layer, and its view is not flipped. Ferry had drawn an IOSurface the way an OpenGL picture comes out, bottom row first, so every Xournal++ window was upside down. An IOSurface now shows upright, as an image does, in a flipped view and an unflipped one alike; a layer turned upside down by its own transform still turns its contents with it, as Qt's and OpenGL's layers need.
- **Sort keys GLib can read.** GTK's file chooser sorts names with GLib's `g_utf8_collate_key`, which on a Mac asks Core Services for a collation key and reads it in a set shape: the collator's options, then the length in bytes of what follows, then bytes that sort as the text does. Ferry's keys were a list of numbers with no such start, so GLib read a length in the billions and stopped the app the moment Save was pressed. Ferry's keys now have that shape, and comparing two keys gives the same order as comparing their texts; Qt, which compares keys with `UCCompareCollationKeys`, sorts as before.
- **Fonts for cairo.** cairo's Mac font code asks Core Text for each glyph's offset when text is set vertically, a font's fallback list and a glyph's name, and Core Graphics for a font from an old Carbon font reference. Ferry now answers all four (no Carbon fonts exist on freemac, so that one gives none, as a Mac does for a reference it doesn't know).
- **The C library and Mach-O.** Calls the libraries in its bundle make: `mkostemp` and `mkostemps`, `nftw` (with a Mac's numbering of its options and entry kinds, and a Mac `stat` for each entry), the file system table (`getfsent` and the rest), `getservent`, `initstate` and `setstate`, `lchmod` (which leaves a symbolic link's mode alone, as Linux has none to change), Mach-O's byte swappers for headers, load commands, segments and symbols, and `_NSGetMachExecuteHeader`. Launch Services answers which apps open a kind of file (none registered yet) for GTK's app chooser.

Not tried: recording audio with a page, its Lua plug-ins, LaTeX formulas (they need a TeX installation), and a pen tablet's pressure. Xournal++ 1.3.8's Mac download looks up its PDF library through a search path the app never sets, so Ferry, which follows a Mac's loader rules, can't find it; 1.3.5 was used.

## UltiMaker Cura and Stellarium (freemac 1.328, Ferry 0.146.0)

UltiMaker Cura 5.11.0, the 3D-printer slicer, now works from its official download: its setup wizard (the agreement, finding a printer by typing its name, its machine settings and the release notes), the Prepare page with its 3D build plate, opening an STL file, slicing it, the layer preview with its print time and filament, and saving the G-code. Cura is written in Python with PyQt 6 and draws its whole interface with Qt Quick (Shotcut uses Qt Quick only for some of its panels); it slices with CuraEngine, a C++ program it starts and talks to over a socket. Four things stood in its way, all in CuraEngine or under it:

- **Writing into a stream's buffer.** On a Mac a program can write straight into a `FILE`'s buffer, and the fmt library CuraEngine prints with does: one `putc_unlocked` makes the buffer, then fmt copies its text in and moves the stream's pointer and count itself. Ferry's streams had no buffer, so fmt wrote to address −1 and CuraEngine crashed before its first line. A Mac program's streams now get a buffer of their own, line-buffered as a Mac's stdout is when written byte by byte: what it holds is written out at a newline, when it fills, before any other output to that stream (`printf`, `puts`, `fwrite` and the rest), before reading stdin, at `fflush` and at exit. stderr stays unbuffered.
- **USER and LOGNAME.** launchd starts every Mac program with the signed-in user's name in USER and LOGNAME. Some ways of starting programs here leave them out, and CuraEngine, which hides the user's name in the paths it logs by replacing every place the name appears, replaced an empty name everywhere and used up all the memory. Ferry now sets both from the user's account when they are missing.
- **Several threads exiting at once.** When CuraEngine meets a setting it can't read, each of its worker threads calls `exit`. On a Mac the first ends the program; here every call ran the program's exit handlers at the same time and the program crashed. Ferry now lets the first `exit` end the program while the others wait, so the handlers run once.
- **A registry entry's path.** Cura's USB printing plug-in looks up `IORegistryEntryGetPath` in IOKit when it loads, and stopped loading without it. Ferry's IOKit now answers it (`IOService:/` for the platform device), with `IORegistryEntryGetNameInPlane` and `IORegistryEntryGetLocationInPlane`.

Not tried: signing in to UltiMaker's account, the Marketplace, and network or USB printers.

Stellarium 26.3, the planetarium, needed no change: its sky with stars, atmosphere and ground, search (Saturn with its rings and moons), the location window and its map, settings and its scripts all work from its official download.

## OrcaSlicer (freemac 1.327, Ferry 0.145.0)

OrcaSlicer 2.5.3, the 3D-printer slicer, now works from its official download: its setup wizard (printer, filaments, the offline Stealth Mode), the Prepare page with its 3D build plate, importing a model, slicing it, the Preview with the sliced layers and their times and filament, and exporting the G-code file. It is written in C++ with wxWidgets, draws its plate with OpenGL and its home page and wizard as web pages. Five things stood in its way:

- **`+load` on a class with no instance methods.** Ferry looked for a class's own `+load` in the wrong list, so a class whose only methods are class methods never had its `+load` run. It is the metaclass's list now.
- **Swapping a control's initializer.** wxWidgets swaps NSTextField's `-initWithFrame:` for its own at start-up to change how text fields draw. On a Mac NSTextField has its own, so only text fields are changed; in Ferry it had none, the swap landed on NSControl's, and every control, table and outline view then ran wxWidgets' method, which stopped OrcaSlicer as it made its first outline view. Each of AppKit's control classes now has its own `-initWithFrame:`, which calls its superclass's.
- **The title bar's controller.** OrcaSlicer colours its window's title by asking the frame view for its title bar's view controller and looking through that view for the text field with the title. Ferry's frame view now answers with a controller whose view holds the title; the title bar itself is still the desktop's.
- **OpenGL beside a web view.** Ferry drew OpenGL on Mesa's surfaceless display, which is one for the whole process. WebKitGTK initializes and then terminates that same display when it makes its first web view, which ended every OpenGL context Ferry had made, so OrcaSlicer's plate stayed blank ("couldn't make a drawable (EGL error 0x3001)"). Ferry now takes a display of its own, a device's: the graphics card's where there is one, the software renderer's otherwise; the surfaceless display and then the default one are still tried after it.
- **An app's own fonts.** A Mac makes the fonts in the folder an app's Info.plist names with `ATSApplicationFontsPath` the app's own as it starts. Ferry now does too, when the app makes its NSApplication, so OrcaSlicer's interface is drawn in the HarmonyOS Sans it brings rather than a stand-in.

Not tried: its Device page with a real printer, Orca Cloud and the Bambu network plug-in, and STEP files. Its text tool's list of Mac system fonts (Times New Roman, Helvetica and the like) finds none, as those fonts aren't on freemac.

## AppleScript (freemac 1.326, Ferry 0.144.0)

Mac apps run AppleScript for small jobs: Espanso's "Add to PATH" step runs `osascript` to link its command into /usr/local/bin with an administrator's password, and checks for its own copies through System Events; KeyCastr and Spectacle run scripts with `NSAppleScript`. Ferry now has its own AppleScript, written from Apple's AppleScript Language Guide and the osascript manual page, with no Apple code:

- **`osascript`.** A Mac program that runs `osascript` or `/usr/bin/osascript`, with `posix_spawn`, `exec` or `NSTask`, gets Ferry's (`ferry --osascript`). It takes `-e` lines, a script file or standard input, the script's own arguments for its `on run argv` handler, and `-s h`, `-s s` and `-s o`. It prints the result as osascript does, and an error as `start:end: execution error: message (number)`, or `syntax error` with -2741 for a script that won't read, and exits with 1. A compiled script (.scpt) and languages other than AppleScript are refused with a message.
- **The language.** Text, numbers, lists, records, dates and `missing value`; `set`, `copy`, `if`, `repeat` in all its forms, `try`, `on error`, `error`, handlers with positional parameters, `property`, `tell`; the operators, coercions with `as`, text item delimiters, `item`, `character`, `word` and `paragraph` elements, `count` and `offset of`.
- **What a script does on the computer.** `do shell script` runs `/bin/sh`, with the Mac's habits (its output's last newline dropped, line feeds as returns, an error on a non-zero exit), and `with administrator privileges` goes through pkexec, so freemac asks for an administrator's password (with the script's prompt); cancelling is error -128. `display notification` shows a notification under the app's name, `the clipboard` reads and sets the clipboard, `set volume` and `output volume` go to the sound system, `say`, `beep`, `open location`, `path to` the usual folders, and `delay`.
- **Dialogs.** `display dialog` (with `default answer`, `buttons`, `giving up after`, a hidden answer), `display alert`, `choose from list`, `choose file` and `choose folder` are shown by freemac's own `freemac-script-dialog`, which looks like freemac's alerts. A button named Cancel cancels with -128, as on a Mac.
- **Apps.** `tell application` to activate, launch, quit or ask an app whether it's running, its name, version and bundle identifier; Mac app names that freemac answers with its own apps (Finder, TextEdit, Terminal, System Settings, Calendar, Contacts, Reminders, Notes, Preview) reach those.
- **System Events.** The frontmost process, every process (with `whose frontmost is true`, `where background only is false`, `whose name is`), their names and bundle identifiers, setting an app frontmost, and `keystroke`, `key code`, `key down` and `key up` with modifiers, pressed through Strata. Pressing keys in other apps is controlling the computer, so the app whose script asks must be allowed in Privacy & Security, as for the Accessibility API; until it is, the script gets error 1002 and freemac asks the user.
- **`NSAppleScript`.** Compiling reads the script without running it and running hands it to the same AppleScript; the result comes back as text in an `NSAppleEventDescriptor`, and an error as Apple's error dictionary, with the script's own message and number and where in the source it happened.

Not done yet: scripts can't send Apple events to Mac apps (`tell application "Rectangle"` reaches only the app's name, state and bundle identifier, not its own scripting terms), so scriptable apps' dictionaries aren't there. `run script`, `considering` with its attributes, script objects, and `using terms from` an app's dictionary are read but not honoured. Clicking menus and buttons through System Events (UI scripting) answers -1719. Results come back to `NSAppleScript` as text only, not as numbers, lists or records.

## Espanso and keys for apps that watch typing (freemac 1.325, Ferry 0.143.0)

Espanso 2.4.1, the text expander, from its official Mac download. After its first-run wizard and the Accessibility check, it watches what you type in any app: type `:espanso` in Quill and it is replaced with "Hi there!", `:date` with today's date, and Backspace straight after an expansion puts back what you typed. What it needed:

- **Keys typed in other apps, for an app you allowed.** On a Mac, an app with Accessibility permission may watch every key with a global event monitor (`addGlobalMonitorForEventsMatchingMask:handler:`) or an event tap on keys. Wayland lets no app see another's keys, so Ferry asks Strata, as it does for scroll taps: an allowed app with a global monitor or a tap on keys is registered (`strata/key-tap/register`), and each key pressed or let go in an app's window comes to it with its modifiers, as an `NSEvent` and a `CGEvent`. A tap only watches: the key goes on to the window as before.
- **Keys that are never handed over.** None typed into a field marked for a password or a PIN (GTK, Qt and Firefox mark them), none while any app has secure input on, and none while the lock screen, a login or password prompt or the desktop's own panels have the keyboard. Keys freemac's shortcuts or an app's hotkeys took aren't handed over either. Ferry asks only for an app you have allowed in Privacy & Security, and lets go when the app removes its monitor or tap or quits.
- **Secure input.** `EnableSecureEventInput` and `DisableSecureEventInput` tell Strata, so while a Mac app has secure input on, no app watching keys sees anything.
- **An app's own keys.** Espanso types an expansion by posting keys (`CGEventPost`). Those keys came back to it as typing, a moment later, and it expanded them again, without end. Ferry now drops the echo of a key the app posted itself.
- **launchctl.** Espanso registers itself to start at login by writing a property list to ~/Library/LaunchAgents and running `launchctl load`. Ferry's own `launchctl` takes `load`, `unload`, `list`, `start`, `stop`, `remove` and their newer forms (`bootstrap`, `bootout`, `kickstart`, `enable`, `disable`, `print`). A job loaded with `RunAtLoad` starts at once, with its arguments, environment and output files, and gets an entry that starts it again at each login; `unload -w` stops it and turns it off.

Not done yet: Espanso's "Add to PATH" step runs AppleScript, which Ferry didn't have, so the `espanso` command wasn't put on the PATH for you; it is since 1.326. Its search bar and forms weren't tried. Keyboard layouts other than US were only tried in Ferry's tests.

## LosslessCut (freemac 1.324, Ferry 0.142.0)

LosslessCut 3.70, the lossless video and audio cutter, from its official Intel Mac download. Given a video, it shows it, plays it, lets you mark a segment with I and O, and exports the segment without re-encoding, through the ffmpeg and ffprobe programs it carries, which run through Ferry like any other Mac program. What it needed:

- **The app's own arguments first.** Ferry starts an Electron app with Chromium's switches for running without the Mac app sandbox and for drawing in software. It put them before the app's own arguments, and LosslessCut's parser took the file after `--disable-gpu` for that switch's value, so it opened nothing. They now come after the app's arguments, or before a `--` that ends them.

Also in this release: **an app's own environment.** On a Mac, Launch Services starts an app with the variables its Info.plist lists under `LSEnvironment`, and Ferry now does the same (a variable you set yourself is kept). Espanso, the text expander, uses one to tell that it was started as an app, and without it printed its command-line help and quit.

Not done yet: opening a file from its File menu or by dragging it onto the window, its other export modes and its waveform view weren't tried. Like other Electron apps, it is drawn in software.

## Ollama (freemac 1.323, Ferry 0.141.0)

Ollama 0.40, for running AI models on your own computer, from its official Mac download. Its app opens its welcome window, drawn with WebKit, and once you choose to use it locally it starts its server; its copy button puts `ollama` on the clipboard. Its `ollama` command makes a model from a GGUF file, lists it and runs it, and the model answers a prompt. What it needed:

- **errno, the way Go 1.26 reads it.** A program Go 1.26 built for a Mac asks for errno's address once, as each thread starts, and reads it after every call into the system's library. Ferry kept a Mac program's errno up to date only when the program asked for it, so Go saw an old value: a socket that would block read as an error, and Ollama's server stopped as it started. Ferry knows a Go program by the build information Go puts in it, and for such a program each call into the system's library goes through a short stub that brings errno up to date before Go reads it.
- **BLAS's matrix product.** llama.cpp, which runs the models, multiplies its matrices with Accelerate's `cblas_sgemm`, under the name macOS 13.3's new LAPACK gives it, with 64-bit sizes. Ferry's Accelerate now has it under all three names, written from BLAS's definition, with faster loops on processors with AVX2 and FMA and plain ones on older PCs.
- **More of vDSP.** Division, a scale and a shift, the largest value, the sum and the mean square, which llama.cpp's processor code calls.
- **Signals on a library's threads.** A thread that a Linux library such as GTK starts is given the Mac thread block of the thread that started it. When a helper process ended, its signal came to such a thread, Go took it for the main thread and stopped. A thread like that now gets a block of its own as a signal comes to it.

Not done yet: the test machine can't reach Ollama's model library or Hugging Face, so it was tried with a tiny model made on the test machine, whose answers are nonsense by design; the matrix product was checked against plain loops in Ferry's tests. Models run on the processor, not a graphics card, and the app's menu bar item and its chat with a model weren't tried. A model needs memory to match its size, so on a 4 GB PC only small ones fit.

## VSCodium (freemac 1.322, Ferry 0.140.0)

VSCodium 1.143, the open-source build of VS Code on Electron 43, from its official Intel Mac download, opens a folder, edits and saves files, runs a shell in its integrated terminal, and its JSON language server marks mistakes as you type. What it needed:

- **Gestures in the responder chain.** Electron puts its own `swipeWithEvent:` on its window's frame view, swapping it with `NSResponder`'s, and stopped at start when `NSResponder` had none. Trackpad gestures, touches and tablet events now pass along the chain as on a Mac; Ferry sends none of them yet.
- **Whether this is a virtual machine.** Chromium's renderer reads `kern.hv_vmm_present` as it starts and stops if it can't. Ferry answers from the processor's own hypervisor bit.
- **A terminal the way node-pty opens one.** node-pty, behind VS Code's terminal, names, grants and unlocks its pseudo-terminal with ioctls (`TIOCPTYGNAME`, `TIOCPTYGRANT`, `TIOCPTYUNLK`) rather than `ptsname`, `grantpt` and `unlockpt`. Ferry translates them, and the terminal runs bash.
- **`task_name_for_pid`.** Electron's Node processes, which run the language servers, look one up as they start; it wasn't there, so they stopped at once. A process gets its own task, and another's is refused, as on a Mac without the right. Electron logs the refusal for its parent and goes on.

Not done yet: extensions from the marketplace weren't tried, debugging wasn't tried, and Electron draws in software as for Obsidian. On a computer without freemac's Mac app support set up (a test machine), VSCodium can't read the shell's environment, because the shell can't start a Mac program; freemac sets that up.

## Mos and smooth scrolling (freemac 1.321, Ferry 0.139.0)

Mos 3.5.0, from its official download, makes a mouse wheel scroll smoothly in every app, as it does on a Mac. After its first-run window and the Accessibility check, each notch of the wheel becomes a short glide of small scrolls, in Mac apps and in freemac's own apps (it was tried in Quill) alike. What it needed:

- **The wheel, for an app that asks.** On a Mac, Mos's event tap is handed every turn of the wheel before any app sees it, drops it, and posts smooth scrolls of its own. Wayland lets no app see another's input, so Ferry asks Strata. When an app with Accessibility permission makes a tap on scrolling, Ferry registers it with Strata (`strata/scroll-tap/register`), and each turn of a wheel comes to the app as a scroll event in lines, as a Mac's wheel does. Unless the tap only listens, the turn goes no further. Only one app at a time has the wheel, a touchpad's scrolling is left alone, and when the app quits or turns its tap off the wheel scrolls as before.
- **Scrolls an app posts.** `CGEventPost` and `CGEventTapPostEvent` with a scroll event ask Strata (`strata/scroll`) to scroll whatever is under the pointer, through a smooth-scrolling pointer of its own. A scroll in lines is that many notches; a smooth one is in pixels, taken at about seven pixels to a unit, so that a notch moves a few lines of text as on a Mac. Without freemac's compositor a posted scroll is dropped, with a message.
- **Titles that wrap.** Mos's title, a single word in a large font in a wrapping label, came out as "Mo-" and "s". A wrapping label is now never narrower than its widest word, and a word too long for its line is broken without a hyphen.

Not done yet: Mos's menu bar item needs a session bus to show in tests, its per-app exceptions weren't tried, and a notch scrolls a little further in GTK apps than in Qt ones.

## Rectangle's first run and settings (freemac 1.320, Ferry 0.138.0)

Rectangle 0.87, from its official download, now gets through its first run and its settings. After "Authorize Rectangle" comes its welcome window; Recommended saves its Ctrl+Option shortcuts and registers them with the compositor, and its settings window opens on all three of its tabs. With its default shortcuts, Cmd+Option+Left and Right snap the front window to the halves of the screen. What it needed:

- **Push buttons keep their height.** The welcome window's Recommended and Spectacle buttons carry 256-point pictures. A regular push button is a fixed height on a Mac, so its picture is now scaled to fit beside its title, not the other way round.
- **A binding that echoes.** MASShortcut's recorder, bound to the user defaults, hands every value it is set to straight back to the defaults, whose change came back to the recorder, and so on until the stack ran out. A binding no longer sends the view a value while it is still sending it one. A value the view's setter can't take, but its `setValue:forUndefinedKey:` can (MASShortcut's binder), goes there, and a missing value isn't pushed over a property that is already empty.
- **Defaults registered late.** `registerDefaults:` now tells observers of each key whose value it changes, and posts `NSUserDefaultsDidChangeNotification`. Rectangle opens its settings before it registers its default shortcuts, and the recorders showed nothing.
- **Storyboard view controllers wake with their view.** A view controller in a storyboard scene whose view is in its own nib gets `awakeFromNib` when that view loads, as on a Mac. Rectangle's settings controller, woken with its outlets still empty, stopped at an empty Swift outlet.
- **Tab view controllers from Interface Builder.** Their style, transition and title settings are read under the names Interface Builder writes (`NSViewControllerTabStyle` and the like), so Rectangle's tabs are toolbar buttons. In the toolbar style the window takes each tab's size, keeping its top edge, and a window whose title bar ends up above the screen's top comes down when it is shown.
- **Stack views and the standard space.** A stack view gives up none of the length its views need to anything short of required, as its clipping resistance does on a Mac (Rectangle's shortcut list, also asked to be 100 points tall at priority 750, was cut to a third). Interface Builder's "standard" space in a constraint is 20 points from an edge of the view around it and 8 between neighbours; it was 0.
- **A number formatter with no width.** Interface Builder writes a format width of -1 for none. Taken as a width, it padded a number out forever, and the Settings tab, with its gap and Stage Manager boxes, never opened.

## UTM's shared and bridged networks (freemac 1.319, Ferry 0.137.0)

A machine in UTM 5.0.9 set to Shared Network or Bridged Network now starts and is online. On Shared Network a Linux guest gets its address from freemac (192.168.64.x, with freemac as its router and DNS) and reaches the internet through the computer's own connection, Wi-Fi included. On Bridged Network it joins the wired network itself and gets its address from that network's router. What it needed:

- **XPC objects.** QEMU's vmnet code talks in XPC dictionaries. Ferry now has XPC's objects (dictionaries, arrays, strings, numbers, booleans, data, dates, UUIDs and null), with copying, comparing, descriptions and block appliers, from Apple's public `xpc/xpc.h` reference.
- **The vmnet framework.** `vmnet_start_interface` asks freemac's network service for a network, gets back an open tap device and the network's addresses, and reports them to the program's handler on its queue in the keys the public `vmnet.h` names. Reading and writing frames are `readv` and `writev` on that device; a thread watches it and calls the program's event block when frames are waiting. `vmnet_copy_shared_interface_list` lists the wired connections a machine can be bridged onto.
- **freemac-vmnet.** A small service, started by systemd when a program first asks, does what needs administrator rights: it makes the shared network (a bridge with its own DHCP and DNS from dnsmasq, and NAT), a host-only one (no way out), or a macvtap device on a wired connection for bridging, and hands the program the device. It accepts the computer's own people only, refuses Wi-Fi for bridging (Wi-Fi can't carry another machine's address) and removes a bridged machine's device when the program closes it. NetworkManager leaves these devices alone.
- **Entitlements in the signing information.** UTM decides whether it may offer vmnet by reading its QEMU helper's entitlements from `SecCodeCopySigningInformation` with no flags. Ferry gave the entitlements dictionary only when asked for requirement information, so UTM said its build lacked the entitlement. The dictionary now comes with the basic information. Ferry still grants a program no entitlements of its own.

To try it without freemac's service, `FREEMAC_VMNET_SOCKET` names another socket; `tests/vmnet` uses a stand-in that echoes frames.

## Swift's runtime in the download (freemac 1.315, published in 1.316)

Ferry's package was meant to carry Swift's runtime and Ferry's Swift
modules from 1.261 (see "Swift in the package"). The release's Swift step
failed, and the release went on without them, so every release from 1.261
to 1.314 shipped Ferry without Swift's runtime. In that time the Swift
apps in these notes, from Rectangle and IINA to AltTab, AeroSpace, Loop
and UTM, worked only in tests, on machines that had the runtime. What
1.315 changed:

- The release's Swift step installs LLVM's libc++ headers, which the
  runtime's C++ needs, and stops the release when Swift's runtime doesn't
  build.
- Ferry's Swift modules build from clean: CoreFoundation's overlay loads
  Swift's Darwin overlay itself, so MacTypes' Boolean comes in as Bool, as
  on a Mac. Only builds on top of older modules had worked.
- A check on pull requests that touch them builds Swift's runtime and
  every Swift module, and checks that Ferry's package carries them.

GitHub refused to publish 1.315, so 1.316 is the first download with
Swift's runtime in it. Rectangle and Maccy were opened from 1.316's Ferry
package.

## calibre and its e-book viewer (freemac 1.311, Ferry 0.129.0)

calibre 9.19, the e-book manager, runs from its official download. Ferry's Installer copies it out of its disk image (whose parts are LZMA-compressed), its welcome wizard sets up a library, and the library window shows the Quick Start Guide with its cover and details. Its e-book viewer, whose pages are drawn by Chromium inside Qt WebEngine, opens the book from the library's View button, or by itself, and turns its pages with the arrow keys. What it needed:

- **The sandbox's policy call by its older name.** Each Qt WebEngine page process asks the sandbox about itself with `__mac_syscall`, the older name of the call Ferry already answered as `__sandbox_ms`. Ferry didn't know the name, so every page process stopped at once and the viewer said its page process had crashed. Ferry now answers both names the same way: there is no sandbox policy here.
- **A program started by its path inside an app.** Ferry turns Chromium's Mac sandbox off and draws pages in software for a Qt WebEngine app it starts as an app. calibre starts its viewer, and someone at the Terminal starts calibre's tools, by the path of a program inside `calibre.app/Contents/MacOS`. Ferry now finds the app such a program belongs to and treats it the same way.

calibre sends its messages nowhere when it isn't started from a Terminal, so run it in one (`script` gives it one) to read them.

## UTM's VM window and network (freemac 1.311, Ferry 0.129.0)

A machine started in UTM 5.0.9 is now usable from its window: the toolbar along the top shows its icons, typing in the window reaches the machine, and the machine is online through QEMU's own network, which UTM picks when the Mac's shared network isn't there. A Linux guest gets its address (10.0.2.15) by DHCP and reaches the computer it runs on at 10.0.2.2. What it needed:

- **System symbols in nibs.** Interface Builder marks an SF Symbol in a nib with the catalog name "system". Ferry looked the name up among the app's own pictures, didn't find "keyboard" or "opticaldisc" there, and left the buttons empty. A nib's system symbol now comes from Ferry's symbols, as `imageWithSystemSymbolName:` does, and a picture an app names that it doesn't have is tried as a symbol too.

The guest's network and typing needed nothing new beyond 1.310. QEMU's vmnet backends (shared and bridged network) weren't there yet, so UTM fell back to the emulated one; they came in 1.319.

## UTM runs a virtual machine (freemac 1.310, Ferry 0.128.0)

UTM 5.0.9 now starts the machines it makes. Pressing play runs QEMU from UTM's own helper, the machine's UEFI firmware comes up, and Linux from freemac's own live CD boots to its BusyBox shell, drawn in UTM's VM window with its power, pause and restart buttons. What it needed:

- **Where a file's data starts.** QEMU asks where a disk or firmware file's data begins with `lseek` and `SEEK_DATA`. A Mac numbers `SEEK_HOLE` 3 and `SEEK_DATA` 4, the other way round from Linux, and Ferry passed the numbers straight through, so QEMU was told the whole firmware file was a hole and read it as zeros. Ferry now swaps them.
- **MetalKit.** UTM's VM window draws the machine's screen in an `MTKView`. Ferry now has MetalKit: `MTKView` with its device, drawable, render pass, clear colour, depth and multisample textures, its delegate told of size changes and asked to draw on a timer or when the view needs display, and `MTKTextureLoader`, which makes textures from pictures.
- **Copying QEMU's files.** UTM copies the firmware and keymaps into the machine's folder before it starts. `copyfile` now keeps the file's dates, permissions and extended attributes, and folder walks visit a folder again after its contents when asked (post-order) and hand out URLs relative to the folder walked.
- **File and URL details.** A file's `fileResourceIdentifier` stays the same between calls, so UTM sees two paths to one disk as the same; relative file URLs keep their base and give the relative part as their `relativePath`; and an error's `localizedDescription` in Swift is never missing, and gives the message of an app's own `LocalizedError`.
- **Windows from nibs.** A window marked visible in a nib is shown once the nib has finished loading and the app has had its chance to set it up, as on a Mac. NSApplication answers more of the keys apps observe on it, and global hotkey modes are accepted.

Not yet: a machine's shared network (QEMU's vmnet backend), and the VM window opens behind UTM's main window here.

## UTM, virtual machines (freemac 1.309, Ferry 0.127.0)

UTM 5.0.9, from its official download, opens its window, walks through the whole "Create a New Virtual Machine" wizard (Emulate, Linux, the hardware, a boot ISO picked with the file chooser, the disk, a shared folder and the summary) and saves the new machine, which then shows in the list with its details. It is written in SwiftUI and starts QEMU through an XPC helper of its own. What it needed:

- **Availability checks.** Swift's runtime built here answers `#available` with "no", as it does anywhere but Apple's systems. UTM's code asks it directly, so it took the macOS 12 branches while the runtime, reading the same app's types, took the macOS 13 ones, and the two disagreed. Ferry now answers these checks itself, whichever library the app names.
- **Sections and toolbars.** An app's own code puts a SwiftUI `Section` together field by field and checks its size; Ferry's had other fields, and the wizard stopped on its first page. It now has Apple's: a header, the content, a footer and whether it is expanded. Toolbar items showed nowhere, so the wizard had no Continue; they now sit in a row, and in a sheet along the bottom, Cancel before the confirming button as on a Mac.
- **Sheets.** A sheet now gets the environment of the view it is shown from, as on a Mac; UTM's summary page reads the app's data object from it. An alert shown from a sheet draws over the sheet.
- **Long names.** A one-line text given less room than it needs is cut short with "…", so a machine's row fits the sidebar.
- **File handles over XPC.** UTM hands its helper the pipes for QEMU's output. Ferry's XPC connections now send a file handle's descriptor beside the message, as XPC does on a Mac.
- **Smaller pieces.** TipKit (tips and their rules), AppIntents' `AppDependencyManager`, the Standard Suite's scripting classes, IOKit's HID event client, the URL session's expensive and constrained network settings, and `CGRect`'s `integral`, `contains`, `divided` and `infinite`.

Starting a machine runs QEMU, which isn't tried yet.

## LMMS, a music studio (freemac 1.308, Ferry 0.126.0)

LMMS 1.2.2, from its official download, opens its Song Editor, plays a demo song through the sound output, edits a pattern in its piano roll and opens the ZynAddSubFX synth, which draws its own window from a helper program. It is built with Qt 5, FFTW, SDL and PortAudio. What it needed:

- **A library at a path that isn't there.** LMMS's FFTW library names `/usr/local/lib/gcc/10/libgcc_s.1.dylib`, where Homebrew put it on the machine that built LMMS. dyld then looks for the file's own name in `~/lib`, `/usr/local/lib` and `/usr/lib`, and a Mac finds `/usr/lib/libgcc_s.1.dylib`, its unwinder and compiler helpers. Ferry's loader now does the same, and serves `libgcc_s.1.dylib` from its libSystem.
- **The program's name in capitals.** LMMS's Info.plist names its program `LMMS` and the file is `lmms`; a Mac's disk ignores the difference. Ferry looked for an exact match, missed, and started the first program in the folder, ZynAddSubFX's helper, which stopped at once. It now matches without minding capitals first.
- **The Component Manager.** SDL 1.2, PortAudio and LMMS open the sound output with calls older than Audio Components: `FindNextComponent`, `CountComponents`, `OpenAComponent`, `OpenComponent`, `GetComponentInfo` (the name as a Pascal string in a Handle) and `CloseComponent`. They now map onto Ferry's Audio Components.
- **Question boxes.** Qt asks "Do you want to save?" with a question icon, which drew as a blank page; it is a blue circle with a white question mark now. Qt 5.15 marks the default button by turning it on, which left the title white on grey; it now draws blue like any default button.

Playing a song takes about a third of one core on the test machine: half in LMMS's mixer threads, half in redrawing the window about 60 times a second.

## Sequel Ace, a MySQL and MariaDB client (freemac 1.307, Ferry 0.125.0)

Sequel Ace 6.1.0, from its official download, connects to a MySQL or MariaDB server, lists the databases and their tables, shows a table's rows, structure and information, and runs queries typed in its editor, coloured by their syntax, with the results in a table under it. What it needed:

- **Booleans in nibs.** Xcode's NIBArchive nibs keep a yes-or-no number under `NS.boolval`, which Ferry didn't read, so every such option read as no. The connection window's fields bind with "continuously updates value" on; without it a password typed and Connect clicked straight after never reached the app.
- **A table's columns.** `-tableColumns` is now the table's own array, as on a Mac, and shrinks as columns are removed. Sequel Ace empties its results table with "while there are columns, remove the first", which went round forever on the copy Ferry handed out, and the query never finished.
- **Header titles in their own fonts.** A column header given an attributed title draws it with its own fonts and colours. Sequel Ace heads each column with its name and, smaller and grey, its type, and sizes the column to that.
- **A pop-up cell's own press.** "Run Current" is a pop-up button whose cell runs the query when pressed and opens the menu from its arrow. A press on a pop-up button now goes to such a cell's own mouse tracking.
- **The query editor.** `NSTextStorage` answers `words`, `characters`, `paragraphs` and `attributeRuns`; the editor asked for words as it opened and stopped.
- **Strings and cells.** A string class of the app's own that keeps its characters in `-initWithCharactersNoCopy:length:freeWhenDone:` gets them there from `-initWithCharacters:length:` (Sequel Ace's SQL parser opening a table), and a cell's attributed string carries the cell's font, so the table names in the sidebar are sized right and not cut short.
- **Window and split view places.** Split views read from a nib put back their saved sizes once they are in a window, as on a Mac, after the app has set its own limits; and a window that a nib places on a bigger screen than this one keeps its place in proportion to the room there is.
- **Finding the way in apps without symbols.** Crash reports and `FERRY_PROFILE` now name the Objective-C method an address falls in when an app's own symbols were taken out, which is how the hang above was found.

Not yet: editing rows in place, export and import, and connecting over SSH haven't been tried.

## MonitorControl, a display control app in Swift (freemac 1.306, Ferry 0.124.0)

MonitorControl 4.3.3, from its official download, opens its welcome window and its Settings window from the menu bar, with its General, App menu, Keyboard, Displays and About panes. It is built to set an external display's brightness and volume from the keyboard. What it needed:

- **Grid views from Interface Builder.** Settings' panes are laid out with NSGridView, and nibs that Interface Builder writes keep a grid's rows, columns and cells under their own names (`NSGrid_rows`, `NSGrid_cells`, `NSGrid_mergeHead` and the like). Ferry read only the names its own archiver writes, so the panes came out empty and the window opened at 40 by 94 points. Grids now read both, with row and column sizes, spacing, padding, hidden rows, placement and merged cells, and size rows marked "fit the content" to it.
- **Controls and the cells their nib gave them.** A text field or check box decoded from a nib keeps the nib's cell. Values the app set on the control went to Ferry's own cell and not to that one, so the panes showed Interface Builder's placeholder text. They now reach the nib's cell, and what the app sets on the cell reaches the control.
- **Swift cell subclasses.** MonitorControl's slider cell is written in Swift. Ferry now sets up a Swift NSCell subclass the same way through `init`, `initImageCell:`, `initWithCoder:` and copying.
- **The computer in IOKit's registry.** The Displays pane reads the Mac's model from the platform device and stopped when there was none. Ferry now answers `IOPlatformExpertDevice` with this PC's model and maker (from its firmware tables), a serial number and UUID made from its machine id, and the registry root `IOService:/`.
- **More asset catalogs.** Pictures packed with palettes or deep-map compression in an app's `Assets.car` now decode; MonitorControl's welcome pictures use them.

Not yet: setting brightness and volume on a real external display (over DDC) hasn't been tried, since the test machine has none. The display's name reads "Unknown", the About pane cuts the app's name short in Ferry's wider font, and the pane tabs show as a segmented control.

## Loop, a window manager in SwiftUI, and WezTerm (freemac 1.305, Ferry 0.123.0)

Loop 1.4.0, from its official download, opens its settings window: the Theming, Settings and Loop sections in its sidebar, its grid of app icons with "25 Loops left" to unlock, its toggles and sliders, and on the Radial Menu page a live preview of its ring with the chosen direction lit. Loop is built to move and resize other apps' windows from a ring that appears around the pointer while its trigger key is held. What it needed:

- **Plural forms.** Loop's "25 Loops left" comes from a `.stringsdict` table, where a key's text holds `%#@name@` and each name gives the words for one, few, many and the rest. NSBundle now reads these tables beside the `.strings` ones, and string formatting picks the words the count calls for, by the Unicode CLDR's rules for the language the table is in (English, French, Russian, Polish, Czech, Arabic and others), with a `zero` entry used for 0 in every language, as on a Mac. Swift's `String(localized:)` and SwiftUI's `Text` take the same path. Specifiers such as `%lld` are now read whole when a localized string is formatted; Loop's count had come out as "25ld".
- **iCloud's key-value store.** NSUbiquitousKeyValueStore keeps its values on this computer, as a Mac keeps them while signed out of iCloud, so what Loop saves is there next time.
- **Shapes that cut what they hold.** SwiftUI's `clipShape` and `mask` now cut the shapes, colours, gradients and AppKit views inside them to the shape, the band of a stroked shape included, and a view inside several is cut by all of them. Ferry's AppKit draws a view inside clip paths it is given (`_ferryClipPaths`, Ferry's own), measured from the view's top-left corner. Loop's radial menu preview is a dark ring cut from a square, with the chosen direction lit in the ring; it had been a solid square.
- **Pictures and views sized to their space.** `aspectRatio` fits or fills its view to the ratio inside the space offered, a resizable picture takes the space it is given instead of its own size (Loop's 1024-point icons filled the window), an AppKit view hosted in SwiftUI is sized by its `sizeThatFits` and by how hard it resists shrinking, and an overlay or background of several views stacks them. Loop's cards had been split in two.
- **Smaller pieces.** GeometryEffect and ProjectionTransform (Ferry draws the view in its place), `Path.addArc`, `timingCurve` animations, `onMove` on lists, a custom FormStyle, MenuBarExtra with a picture, `mask(alignment:)`, NSPressureConfiguration, live-resize calls that reach the views inside a window, and a window an app makes itself for its SwiftUI content being laid out like one SwiftUI opened.

WezTerm, the GPU terminal written in Rust, opens from its official download, runs a shell and takes typing. It stopped at start because `ttyname_r` wasn't passed through.

Not yet: Loop's real radial menu, on its trigger key, and its moving of other apps' windows haven't been tried, since the test machine has no way to press keys or click. SF Symbols in its sidebar show as boxes.

## Pearcleaner, an app remover in Swift (freemac 1.304, Ferry 0.122.0)

Pearcleaner 5.4.3, from its official download, lists the apps in Applications with their icons and sizes and shows how full the disk is; it is built to find and remove the files an app leaves behind. Its window is all SwiftUI, with custom styles throughout. What it needed:

- **Custom styles.** Pearcleaner draws its own progress bars, text fields and group boxes. ProgressViewStyle, TextFieldStyle and GroupBoxStyle are now real protocols in Ferry's SwiftUI, and a style an app writes is used in place of the built-in look. Its search field, the disk bar and its panels are its own.
- **More SwiftUI.** Toolbars an app can customize (with ids, groups and items shown only on some versions; Ferry still doesn't draw toolbars), date pickers, steppers with increment and decrement actions, sliders that step, `redacted`, `textCase`, `scrollIndicators`, `rotation3DEffect`, `position`, `containerShape`, `border`, `onOpenURL` and `onDrop` with type names.
- **A folder enumerator in a Swift for-in.** Pearcleaner walks each app's folder with `for case let url as URL in enumerator`. Ferry's Swift Foundation let the enumerator write each file's URL into a Swift array, which then released them once too often when it went away; the app crashed scanning its second app. The batch now goes into plain memory, as on a Mac.
- **Volume and Spotlight details.** Whether a volume is ejectable or removable and its name, an app's bundle id, date added and last opened as Spotlight items (MDItemCreate and MDItemCopyAttribute), and the App Store receipt path an app checks (there is never a receipt).
- **getconf's Mac names.** Pearcleaner asks a shell for `getconf DARWIN_USER_CACHE_DIR` to know where apps keep caches. This system's getconf doesn't know the name, so a shell command that asks for it gets a small getconf of Ferry's first on its PATH, which answers the Mac's per-user cache and temporary folders as Ferry's confstr does and passes every other name to the real one.
- **A private bundle call.** `_CFBundleFlushBundleCaches`, which it calls after reading an app's Info.plist; Ferry keeps nothing to flush.

Not yet: choosing an app to see its leftover files hasn't been tried through Ferry (the test machine had no way to click). Pearcleaner's privileged helper, which removes files outside the home folder, can't be installed through Ferry, and its update check fails where GitHub's API turns it away.

## AeroSpace, a tiling window manager in Swift (freemac 1.301, Ferry 0.121.0)

AeroSpace 0.21.3-Beta, from its official download, tiles open windows side by side, keeps them on numbered workspaces and moves them with Option-key shortcuts or its `aerospace` command. It is the second app tested that works with other apps' windows, after AltTab, and the first that moves and resizes them. What it needed:

- **Network's classic sockets.** AeroSpace's server listens on a Unix socket, and the `aerospace` command connects to it. Ferry's Network now has NWListener and NWConnection over TCP and Unix sockets, sending and receiving on the app's own queue.
- **Signposts.** AeroSpace times its work with OSSignposter. Ferry has the Mac's names and shapes; signposts are off, as on a Mac where no tool records them, and an interval ended twice is still caught.
- **Title bar buttons through Accessibility.** AeroSpace closes, minimizes and zooms other apps' windows by pressing their buttons through the Accessibility API. Each window now has those four buttons as elements, pressed through freemac's Wayfire.
- **ImageRenderer and a live menu bar label.** The workspace number in the menu bar is SwiftUI text drawn into a picture. ImageRenderer draws views into a bitmap at any scale, and a MenuBarExtra's label is drawn again when the app's state changes.
- **Full-size menu bar icons.** A Mac app's status item picture is the Mac's whole 22-point bar, margins included. Ferry now says so to the menu bar (`XFreemacMacBar`), which shows it 22 pixels high instead of 16, so the icon is the size of freemac's own.
- **Window events instead of polling.** Accessibility observers asked Wayfire about every window ten times a second. Ferry now keeps one connection to Wayfire's event watch on a thread of its own and asks again only when something changed (or every two seconds), which took AeroSpace's idle cost on a 4 GB PC from 4.5% of the processor to 1.3%.

Not yet: a window whose smallest width is more than its tile's overlaps its neighbour, and each `aerospace` command takes about a second, most of it Swift starting up.

## AltTab, a window switcher in Swift (freemac 1.299, Ferry 0.120.0)

AltTab 11.7.1, from its official download, lists every open window and switches between them with Option+Tab. It is the first app tested that works with other apps' windows. What it needed:

- **The window server's private calls.** AltTab finds windows and brings one forward through SkyLight's private calls, under their CGS and SLS names. They are answered from the public window list, with other apps' windows from freemac's Wayfire once the app is allowed to control other windows, and bringing a window forward focuses it in Wayfire. Ferry's desktop has one Space, so every window is on it.
- **Hotkeys that see the key let go.** A Carbon hotkey now gets its released event too, and the modifier keys' state can be read while it is held, so the switcher shows while Option is down and switches when it is let go. Strata passes on the release of a held hotkey to the app that registered it. `FERRY_HOTKEY_TRACE=1` prints each hotkey as it is registered and pressed.
- **Accessibility observers on many threads.** AltTab adds and removes observers for every app from its own queues. The observers' list is now kept under a lock, and notifications are delivered outside it.
- **Icons off the main thread.** Loading a themed icon from another thread could crash GTK. Icon look-ups are now made under one lock, and threads other than the main one use an icon theme of their own. A Linux app's icon now comes from its desktop file, in a large size.
- **The switcher's look.** A window with no title bar (AltTab's panel) asks the desktop for no frame. An image with cap insets is drawn in nine pieces, the corners at their own size, so AltTab's rounded background is no longer stretched into an oval. A window with a clear background is drawn with a clear background even when it says it is opaque. An overlay scroller is shown only when there is something to scroll. A panel of fixed size is placed where the app puts it.
- **`open`.** Mac programs that start `/usr/bin/open` get Ferry's own: it opens files and addresses with this system's own programs and starts Mac apps by path, name (`-a`) or identifier (`-b`). AltTab starts itself again with it.
- **Smaller pieces.** HEIF pictures through libheif (AltTab's are .heic), text encodings made safely from many threads at once, `CMSampleBuffer.imageBuffer` in Swift, and more of Dispatch, Auto Layout and stack views.

Not yet: AltTab shows each window's app icon instead of a live picture of the window, since freemac's screen recording permission covers an app's own windows only.

## Lighter for 4 GB PCs (freemac 1.297, Ferry 0.119.0)

The first try of freemac on a real laptop, with an i3 and 4 GB of memory, found everything a bit slow and Mac apps most of all. What changed for Mac apps:

- **A view with a layer draws as one rectangle.** A window collects the rectangles its views marked and draws only those. A view with a layer (one that called `setWantsLayer:`, or that AppKit gave one) used to end that and have the whole window drawn, because its layer might reach past its frame. Now its own frame is drawn again like any other view's, unless its layer is turned, scaled or moved by its transform, is animating, casts a shadow, or holds a visible sublayer that reaches outside it; then the window is drawn whole, as before. NetNewsWire's spinning refresh button and its feeds' icons had the window drawn whole three times a second.
- **Only the changed part goes to the screen.** A window drew the changed rectangles into its picture but then told GTK the whole window had changed, so the compositor copied all of it every time. It now passes on each rectangle, and only a window drawn whole is sent whole.
- **App icons without a round trip.** At every start Ferry turned an app's icon into a PNG file in memory, then read it back to give its windows their icon, and wrote the icon file for the Dock and Launchpad again. The window icon is now made straight from the pixels, and the icon file is written only when it is older than the app's Info.plist or its icon file.
- **Code mapped from its file.** The loader maps a Mac program's segments from the file itself where the file system allows running code from it, instead of reading them into memory of their own. That memory is shared and read only as it is used, and the system can drop it when memory runs short.
- **Counting what is drawn.** With `FERRY_DRAW_STATS=1`, Ferry prints once a second how many times its windows were drawn whole and how many rectangles were drawn in part, and how many thousand points each covered.

The image also keeps swap in compressed memory (zram, with zstd, half the memory up to 8 GB) and prefers it to dropping files from memory, so a 4 GB PC slows down far less with several apps open. A PC brought up to date by Software Update, which adds no packages, sets it up with a small generator of freemac's own.

Not changed yet: Ice's SwiftUI window still redraws now and then while idle, as its own Combine publishers announce changes; and the desktop's own helpers, about 25 small programs, take most of the memory used while idle.

## KiCad, the first wxWidgets app (freemac 1.296, Ferry 0.118.0)

KiCad 10.0.8, the open source electronics design suite, runs from its official Mac download. It is built with wxWidgets 3.2, which draws with AppKit's own controls, and its board and schematic canvases and its 3D viewer draw with OpenGL. With the pic_programmer demo project, the project window, the schematic editor, the PCB editor and the 3D viewer all open; the schematic and the board draw, items can be picked, their properties show, the view zooms, and the 3D viewer shows the board with its parts and turns it with the mouse. What it needed:

- **Drawing only what changed when OpenGL is in a window.** Ferry drew a whole window again whenever it held an OpenGL view, so that the view's frame was put back. wxWidgets draws its OpenGL canvas from its parent panel's paint, and KiCad answers that paint with another frame, so its windows were drawn from end to end over and over and KiCad used two whole cores while doing nothing. A window now draws only the rectangles that need it, an OpenGL view puts its frame back as it draws, and a new frame flushed on its own is put on the window without drawing any other view, as on a Mac. KiCad now uses no processor time when idle.
- **Core Printing.** wxWidgets' Mac printing uses the PM calls of Core Printing: a print session, a page format with its paper and orientation, print settings with copies and page ranges, the printer list and the printer's resolutions. KiCad's schematic editor asks for the page format's paper as it opens and stopped without it. Ferry now has these calls, written from Apple's public reference, on top of its NSPrintInfo; a document drawn through them becomes a PDF that is sent to the printer, or saved where the print info says, as NSPrintOperation does.
- **Multisampled OpenGL.** KiCad's 3D viewer asks for 4 samples for smooth edges. On Mesa's software renderer, llvmpipe, a multisampled drawable can't be read back (`glReadPixels` answers "no readbuffer"), so every frame came out black. Ferry now tries each multisampled configuration once, on a thread of its own, and uses one without samples where its frames can't be read back. On graphics drivers that can, the samples are kept.
- **GLU.** KiCad tessellates board outlines and draws holes with GLU. Ferry passes the GLU calls on to the system's libGLU (Mesa's), and the image now includes it.
- **Smaller things.** A pop-up button given an empty title added an empty first item, which wxWidgets does to every choice list when its font changes (the track and via size lists); it now adds none. A wrapping label sized to fit is measured without a width limit, as on a Mac, so KiCad's labels no longer wrap one word to a line. A symbol name that isn't one, such as wxWidgets' own art names, gives no image, so wxWidgets uses its own. When an app sets `NSTreatUnknownArgumentsAsOpen` to NO, as wxWidgets does, the file named on its command line is left for the app to open, so KiCad no longer opened its project twice and found it locked. And the run loop now takes the window system's events in every turn, even one cut short by queued work, as a Mac's does: KiCad's PCB editor queued work without end, and its window was never painted.

Two small gaps remain: the 3D viewer's Presets list shows no selection until one is picked, and tree disclosure triangles in KiCad's panels are drawn as circles.

## qBittorrent, the first Qt 6 app with the Mac look (freemac 1.295, Ferry 0.117.0)

qBittorrent 5.2.3, the open source BitTorrent client, runs from its official Mac download. It is built with Qt 6, with Qt linked into the program itself, and it uses Qt's own Mac style, which draws check boxes, pop-up menus, combo boxes and push buttons by asking AppKit's controls to draw themselves into Qt's picture. OBS Studio, the other Qt app tested, draws most of its controls with a theme of its own, so this was the first time Ferry's controls were drawn that way across a whole app. The legal notice, the main window with its side bar, toolbar and torrent list, Preferences and its pages (behaviour, downloads, connection, speed, BitTorrent, search and RSS), the Add torrent links sheet, the file picker and the add-torrent dialog all open and work. A torrent made for the test, of a file already on the disk, was added, checked piece by piece and shown at 100% and seeding. What it needed:

- **Which way is up.** Qt draws into its own context, with y going down, and passes a button that isn't flipped as the view. Ferry's check box drew its tick by the view's flippedness, so the tick came out upside down, like a caret. Button cells now go by the context they draw into.
- **Pop-up buttons drawn through their cell.** Qt's non-editable combo boxes call `[popUpButton.cell drawBezelWithFrame:inView:]` and draw the title themselves. Ferry's pop-up cell drew a plain white box there, with no arrows; it now draws the same bezel as Ferry's own pop-up buttons, the white rounded rectangle with the coloured arrow box.
- **Editable combo boxes.** Qt asks the combo box's cell for its button's cell under the private key `_buttonCell`, to show it pressed, then has the cell draw the field and the button. Ferry's cell had no such key, so the exception stopped Qt's painting and the add-torrent dialog stayed blank. The cell now lends a button cell and draws the field, the button and its chevron.
- **The default button.** Qt marks its default push button by giving it Return as its key and draws its title in white. Ferry drew every push button's bezel white, so OK had no visible title; the default button's bezel is now filled with the accent colour, as on a Mac.
- **The application checks its own menu items.** On the freemac desktop, where the app's menus are in the menu bar and are checked as they open, Qt's menu loader passes the Hide item on to the application with `[NSApp validateMenuItem:]`, which a Mac's NSApplication answers. Ferry's application had no such method, so qBittorrent stopped as soon as its menus were checked; it didn't show on a bare test screen, which has no menu bar. NSApplication now answers `validateMenuItem:` and `validateUserInterfaceItem:`, with its own items always there to choose.

Qt's single-instance socket lives in the app's preferences folder; with a very long home folder path the socket's path is longer than a Unix socket allows and Qt says so, but with a normal home folder it is short enough.

## Faster when idle (freemac 1.293, Ferry 0.116.0)

Apps that already worked were timed: how long until the first window, and how much processor time they use once they have nothing to do. Most were already quiet. Three weren't, and two of those are fixed in Ferry itself:

| App | Idle before | Idle after | What it was |
| --- | --- | --- | --- |
| Ice (SwiftUI) | 99% | 1% | SwiftUI redrawing without end |
| Hex Fiend | 14% | 0% | its data inspector's table drawing itself again |
| Stats | 132% | (on freemac) | a ping socket Linux refused, tried again at once |

Pinta and Firefox looked busy only because they were measured while still starting; a few seconds later both rest at 1 to 3%.

- **SwiftUI.** Four things kept Ice's window redrawing. Each view's place in the tree was named by its type's full name, which in Ice ran to 74 KB per path; it is now a short token per type. A `GeometryReader` laid out for the first time reported a zero size through its preferences, so the app changed its state, which laid it out again; a preference is now reported only once the reader has been measured. State set to the value it already holds (Ice set a tuple 46 times a second) no longer redraws: equal values are compared with `==`, and plain values byte by byte. And `class_getImageName` resolved a path on every call; it now keeps the answer.
- **Text measured once.** The size of an attributed string at a given width is kept, so layout passes that ask again don't shape the text again.
- **Tables.** A table draws its rows by setting one shared cell to each row's value in turn. A pop-up cell asked its view, the table, to be drawn again whenever its item was chosen, so every drawing asked for another. Getting a cell ready no longer leaves the table marked, and a pop-up cell chosen again changes nothing.
- **Ping sockets.** Stats measures network latency with an ICMP datagram socket, which any program may open on a Mac. Linux allows them only to the groups in `net.ipv4.ping_group_range`, and refused, so Stats tried again at once, all the time. freemac now opens them to every user, as systemd does by default. The test machine doesn't allow changing that setting, so this fix is to be confirmed on a PC.

Finding these took two new tools:

- **`FERRY_PROFILE=START,SECONDS[,FILE]`** samples every thread a thousand times a second of its own processor time, from START seconds after the program begins, for SECONDS seconds, and writes where the samples fell by image and function ("self") and every function on the way there by frame pointers ("total"), to FILE or standard error. Functions in Linux libraries that have no exported name are named from their debugging information with `addr2line` where it is installed.
- **`FERRY_VIEW_DIRTY=1`** prints the first 400 views asked to be drawn again, each with the call stack that asked. `NSThread`'s `callStackSymbols` and `callStackReturnAddresses` now give that real stack, by frame pointers, to apps as well. `FERRY_SWIFTUI_INVALIDATE=2` adds the caller's stack to each SwiftUI invalidation that `=1` logs.

## Syncthing, the first Go program (freemac 1.292, Ferry 0.115.0)

Syncthing 1.30, the open source file sync program, runs from its official Mac download. Its menu bar app is written in Objective-C and Swift, and it starts the Syncthing service, a program written in Go. Go programs don't use most of the C library: they make their own threads and talk to the system through a small set of calls, so they test a different part of Ferry than other apps. The service starts, serves its web page and REST API, and the menu bar app shows its status and folders. Two Syncthing services under Ferry, each with its own identity and one folder shared between them, connected over 127.0.0.1 and copied a 3 MB file from one to the other in six seconds. What it needed:

- **The interface list.** Go's `net.Interfaces` doesn't call `getifaddrs`; it asks the routing sysctl (`CTL_NET`, `PF_ROUTE`, `NET_RT_IFLIST`) for a list of messages, one `RTM_IFINFO` for each interface with its link address and figures, then one `RTM_NEWADDR` for each of its addresses, with the netmask and broadcast address, each address rounded to four bytes, as route(4) describes. Ferry now builds that list from this system's interfaces. Syncthing logged an error listing them before; now it finds them and starts its local discovery on them. The second form of the list, with multicast memberships, answers with nothing, and the routing table itself isn't served.
- **Older HTTPS checks.** Electron 13's Chromium checks a server's certificate with `SecTrustGetResult`, which gives each certificate's evidence (whether it is a root, in the anchors, expired), and with `SecTrustGetCssmResultCode`. Both are in, built on Ferry's own trust evaluation, and `SecTrustSettingsCopyCertificates` gives the system's trusted roots. Kap's update check now gets its answer.
- **Standard toolbar pictures.** Preference windows from older apps name standard pictures such as General, Advanced, Accounts and Network (`NSImageNamePreferencesGeneral` and others) for their toolbar items. They are now drawn from the desktop's icon theme, falling back to its symbolic icons.
- **Space items from a nib.** Interface Builder stores a toolbar's flexible space, space and separator as items of their own classes. Ferry now has those classes, so such a nib decodes.

Syncthing's preferences window has an empty toolbar strip on a Mac too: its nib keeps its items aside for later and places none, so Ferry shows the strip empty. Go's other DNS calls (`res_9_nsearch`, for SRV and TXT records) aren't answered yet; address lookups go through `getaddrinfo` and work.

## Kap records the screen (freemac 1.291, Ferry 0.114.0)

Kap 3.6.0, an open source screen recorder built on Electron 13, runs from its official download. It asks for screen recording permission, shows its cropper bar over the screen, records, stops from its menu bar icon, and opens the recording in its editor, where it can be exported as a GIF or a movie. What it needed:

- **Recording to a movie file.** Kap records with aperture, a small Swift program that uses AVFoundation: an `AVCaptureScreenInput` for the display, or a part of it, into an `AVCaptureMovieFileOutput`. Ferry now has both. Frames come from Ferry's screen capture (X11, or the desktop's ScreenCast portal on Wayland), are encoded as H.264 by this system's FFmpeg, and are written into an MP4 file, which Ferry lays out itself. The recording delegate hears when the file starts and when it is finished.
- **Display calls in a program without AppKit.** Kap's permissions helper links CoreGraphics alone and asks it for the main display. On a Mac those calls are CoreGraphics'; Ferry keeps them with its windows, so when a program that has no AppKit asks for one, Ferry loads them for it.
- **Asking in the app's own name.** Screen recording permission is asked once, in Kap's name, from whichever of its helper programs asks first; the answer is kept for the app and its helpers.
- **Older certificate calls.** Chromium 91, inside Electron 13, still reads certificates with the CDSA calls from before macOS 10.7: a certificate from a `CSSM_DATA`, its subject and issuer as CSSM name structures, and the keychain search list. They are in, built from the X.509 certificate's own fields with this system's OpenSSL, so Kap no longer stops when it checks a certificate. Full CDSA trust evaluation isn't, so Electron 13's own HTTPS requests (Kap's update and plugin checks) still fail; recording and exporting don't need them.
- **The tray icon's clicks.** Electron draws its menu bar icon in a view of its own laid over the item's button, and listens for clicks in that view's `mouseDown:` and `mouseUp:`. A click on the item from the desktop's menu bar now goes to such a view, as on a Mac, instead of to the button's action.
- **See-through windows.** Kap's cropper covers the whole screen with a window that is clear except for its bar. A window that isn't opaque now uses a visual with alpha when the desktop has a compositor, so what is behind it shows through. Without a compositor (as on a bare X server) there is nothing to blend, and such a window is drawn as before.
- **Quieter notes.** Ferry's notes about parts it doesn't have yet only show when it runs on a terminal, or with verbose output. Kap runs a Mac copy of ffmpeg and showed what it printed in its error messages.

## Toolbar buttons and system symbols (freemac 1.289, Ferry 0.112.0)

- **Symbols from the icon theme.** About 250 system symbol names that Ferry has no drawing of are matched to the desktop's own symbolic icons (for example `sun.max` to a sun, `trash` to the trash can) and drawn in the symbol's colour, instead of a dashed square. NetNewsWire's Today and All Unread rows and its toolbar now show their pictures.
- **Textured buttons in a toolbar.** A textured button that is a toolbar item's view is drawn as Ferry draws its own toolbar items, a 28-point rounded box, and a symbol in it is drawn at a toolbar icon's size rather than a line of text's.
- **Fitting size.** A view's own intrinsic size now counts when its fitting size is worked out, as on a Mac, so a button whose width is tied to its height fits its image. NetNewsWire's Reader View button had come out 0 wide and missing.

## Apps drawn with OpenGL: PDFsam, JabRef and Kanri (freemac 1.288, Ferry 0.111.0)

Three apps that draw with OpenGL had only been seen opening blank windows, on a test PC with no OpenGL driver. On a PC that has one, their official downloads work:

- **PDFsam Basic 5.3.2** (Java with JavaFX) opens on its home page of tools, and its Split tool's page opens on a click.
- **JabRef 5.15** (Java with JavaFX and its web view) makes a new library, adds an article whose author and title are typed in, shows the entry's preview drawn by its web view, and saves the library to a `.bib` file with Command-S.
- **Kanri 0.8.2** (a Tauri app, drawn by WebKit) makes a board named in its dialog, opens it and adds a card, and keeps the board after it quits.

What they needed:

- **Threads a Java runtime can pause.** Java's garbage collector pauses every thread that runs Java code, and JabRef's web view runs some on a thread Ferry's dispatch started. Ferry now keeps every such thread where the runtime can find it, so the pause works instead of stopping the app.
- **A request's body from a stream.** `NSURLRequest`'s `HTTPBodyStream`, which Kanri's web side sets; the stream is read whole when the request goes out.
- **`-[NSArray getObjects:]`**, which copies every object of an array into a buffer.

## CotEditor edits and saves text (freemac 1.288, Ferry 0.111.0)

CotEditor 7.2.0, the open source text editor written in Swift for macOS 26, runs from its official download. Its document window opens with the syntax menu in its toolbar, the editor and the status bar with the text's encoding and line endings. Typing goes into the editor, each new line keeping the indentation of the one before, and Command-S opens the save panel and writes the text to the file named there. What it needed:

- **SwiftUI for its windows.** StoreKit's names (CotEditor's tip jar, which finds no products here), Symbols' effects (shown as the symbol's end state), sort orders, custom layouts and the other pieces its views are built from.
- **Split views as CotEditor builds them.** A split view controller whose view holds its split view gets the split view filling it; a pane holding a SwiftUI bar is no taller than the bar's content; and the panes of a split view are laid out across and along it whether or not they use autoresizing masks.
- **A window that stays its size.** A window whose frame was saved with its toolbar in it keeps that frame when the toolbar is put on it again before it shows, its content giving the toolbar room, instead of growing by the toolbar's height at each launch.
- **Text views built from their parts.** A text view made on a text container that already has its layout manager and text storage edits that storage, and follows the container when it is given another layout manager or the manager another storage. A delegate's `textView:shouldChangeTextInRanges:replacementStrings:` is asked before each change, and the user-change ranges and `breakUndoCoalescing` are there.
- **The rest.** A window's `tab` and `tabGroup` (each window is a group of one, as Ferry's windows don't gather into tabs), a document's `continueAsynchronousWorkOnMainThreadUsingBlock:` and its other serialized work, and a save panel that lists each file extension once.

The status bar's counts of lines and characters, and the cursor's location and line, follow the text as it is typed. Not there yet: the navigation bar above the text is empty.

## Newer Swift for newer apps (freemac 1.287, Ferry 0.110.0)

CotEditor, the open source text editor, is built for macOS 26 with Swift 6.2, and its official download asks for more of Swift and its libraries than any app before it. Ferry now has most of what it asks for outside SwiftUI; CotEditor starts, gets through setting itself up, and stops at the SwiftUI it uses for its windows, which is next. What came in:

- **Swift 6.2's Observations.** `Observations { model.value }` is an async sequence of a value read from `@Observable` objects: the first at once, then one each time something it read changes. It is built into Swift's Observation library with Ferry's Swift runtime, and Swift's `Synchronization` library (`Mutex`, `Atomic`) is built alongside it.
- **Network's newer listeners.** `NetworkListener` with `TCP()` listens on a port and hands each connection to a task, which reads with `receive(exactly:)` or `receive(atLeast:atMost:)` and writes with `send`, as macOS 26's Network declares them. A Swift program that uses Network now finds its Swift side too.
- **Combine.** `prepend` and `append` of values, sequences and publishers, `Publishers.Concatenate`, merges of five to eight publishers, and two `filter`s in a row joined into one.
- **Foundation.** `Decimal` with its arithmetic and format style, more format styles and sort comparators, `Locale`'s components, `AttributedString`'s newer parts, and NotificationCenter's typed messages (`UserDefaults.DidChangeMessage` and others), with `notifications(named:)` as an async sequence. Metadata queries, file versions, access intents, user script tasks and scripting's object specifiers are there for apps that ask; a metadata query finds nothing, as there is no Spotlight index or iCloud here.
- **UTType's tags.** `UTType(tag:tagClass:conformingTo:)` finds a type by its file extension or MIME type, and `tags` gives a type's own, with more of the script types CotEditor opens.
- **AppKit's Swift side.** `@ViewLoading` properties, which load a view controller's view before they are read; `NSView.LayoutRegion` and `edgeInsets(for:)`; `NSMenuItem.sectionHeader(title:)`; a storyboard's initial controller as a typed view controller; `NSColor(resource:)`; and layout priorities that add and compare as numbers. `NSDocumentController.shared` is an instance of the app's own subclass when the app asks for it first, as CotEditor's is.
- **Joined buttons.** The buttons in a `ControlGroup` are drawn joined into one control, as Maccy's + and − under its Ignore list are on a Mac.

Not there yet: CotEditor's windows, which are built with SwiftUI pieces Ferry doesn't have yet (tables with sorting, tab views made of tabs, custom layouts, presentation sizing and about four hundred more), and the frameworks it uses beside them (StoreKit for its tip jar, VisionKit and Symbols' effects), which it can run without.

## Ice sits in the menu bar (freemac 1.286, Ferry 0.109.0)

Ice 0.11.12, the open source menu bar organizer written in Swift, runs from its official download. Its icon sits in the menu bar; a right click on it opens Ice's own menu, with Ice Settings, Search Menu Bar Items, Show the Hidden Section, Check for Updates and Quit Ice. Ice Settings opens its window with a sidebar of panes (General, Menu Bar Layout, Menu Bar Appearance, Hotkeys, Advanced, Updates and About), and a click in the sidebar changes the pane. Its switches, its own pop-up buttons and its colour well change Ice's settings, which are there the next time it starts. What it needed:

- **Menu bar items that act as an app says.** An app can have a right click on its item send the item's action, as Ice does to open its menu there, and a menu an app gives its item for one click opens under the item, as on a Mac. The click is the current event while the action runs, so the app can tell a left click from a right one.
- **A window closed and opened again.** Ice closes its Settings window as it starts and shows it again from its menu. A window closed but not released now opens again when it is shown, as on a Mac.
- **Run loops and Swift classes.** A run-loop observer is no longer called again while its own call is running, which kept Ice's start-up going round in circles. A Swift class, whose root isn't NSObject, is asked to resolve a method only when it has a resolver of its own.
- **SwiftUI as Ice builds its settings.** `.labelsHidden()` hides a control's own label, a toggle's, a picker's and LabeledContent's, so a row's label shows once. A `List(selection:)` row chooses its pane when clicked, and a Section header keeps its own font. A `Menu` among views is a pull-down button whose items are its views, an inline picker's choices among them with the chosen one checked. `allowsHitTesting(false)` lets clicks through to what is under a view, and `blendMode(.destinationOver)`, `menuIndicator(.hidden)` and the plain and borderless button styles draw Ice's own pop-up buttons as Ice draws them, with the choice and Ice's own arrows. `_VariadicView` gives each child the id its `.id()` set, as Ice uses to find the chosen choice.
- **More of SwiftUI, Combine and Core Graphics.** `Animatable` and the newer `Shape` requirements, `Image(size:renderer:)` with a `GraphicsContext`, `ImageResource` and `ColorResource` (with DeveloperToolsSupport, where Xcode keeps an asset catalogue's names), shadow and blend shape styles, `dismissWindow` and `sidebarRowSize`; Combine's connectable publishers and `autoconnect`, `map` with a key path, `encode` and merges of three and four publishers; and the window-server calls Ice makes to list windows, answered from the window list.
- **Symbols.** The gear pair, the top-third rectangle, the swatch and paint palettes, the paintbrush and the slider symbols, for Ice's sidebar and panes.

Ice's main job, hiding other apps' menu bar items behind its own, works since freemac 1.317 (Ferry 0.135.0). On a Mac, Ice stretches a divider wider than the screen, which pushes every item left of it off the menu bar, and keeps its own icon and the divider on the right by their preferred position. Ferry tells freemac's menu bar both, and the menu bar hides every item left of a stretched divider, Linux apps' too; a click on Ice's icon shows them again. Its Menu Bar Layout pane still asks for screen recording permission, as a Mac does before it is given.

## Keka extracts and compresses archives (freemac 1.285, Ferry 0.108.0)

Keka 1.6.8, the file archiver, runs from its official download. Opening a zip, 7z or tar.gz archive with it extracts the archive into a folder beside it, named after the archive, with " 2" added when that folder is already there, as on a Mac. Opening a folder with it makes a zip of the folder beside it. Its main window, where you pick the format and the compression method, and its Preferences open as on a Mac. Keka asks once for the folder it may write in and remembers the answer. What it needed:

- **Colour filters.** Keka greys and tints the picture in its progress window with Core Image. `+[CIFilter filterWithName:keysAndValues:]` is there, with CIColorControls (saturation, brightness and contrast) and CIHueAdjust, worked out on the image's pixels as Apple's documentation describes them.
- **A sound by name.** `-[NSBundle pathForSoundResource:]` finds a sound in a bundle by its name, with or without its extension, as Keka looks for the sound it plays when an archive is done.
- **More of the asset catalogue.** Keka's buttons are kept with each row run-length coded: runs of one pixel repeated, and runs of pixels as they are, with rows that are the same sharing their bytes. Its drop picture is kept in bands of rows, each compressed with gzip. Ferry's reader of compiled catalogues now takes both, so the password field's eye, the pause and cancel buttons and the log button show Keka's own pictures.
- **Symbols.** The paintbrush, puzzle piece and heart symbols are drawn, for the Appearance, Extensions and Love panes in Keka's Preferences toolbar.

Not there yet: Keka's Finder extension, which adds Compress and Extract to the file manager's right-click menu on a Mac, isn't loaded; Keka says so and carries on.

## Maccy's popup fits its list (freemac 1.284, Ferry 0.107.0)

Typing in Maccy's search now shrinks its popup to the items left, with no blank space under them, and clearing the search grows it back. Maccy measures its list with a `GeometryReader` and, after a short pause, reads the size from the proxy it was given. Ferry's proxy held the size from before the list was laid out again; it now reads the reader's size as it is at that moment, as on a Mac.

## Settings panes (freemac 1.283, Ferry 0.106.0)

Maccy's Preferences window, built with SwiftUI and the open source Settings package many Mac apps use, now looks as it does on a Mac, and all five of its panes open: General, Storage, Appearance, Ignore and Advanced. What it needed:

- **Custom alignment guides.** A settings pane is a VStack lined up on a guide of the app's own (`HorizontalAlignment(SomeID.self)`), and each label sets that guide at its trailing edge with `.alignmentGuide`. Ferry now carries such a guide through stacks, padding and frames, so the labels' colons line up and the controls start together.
- **Baselines.** A row in an `HStack(alignment: .firstTextBaseline)` lines its label up with the first line of text beside it, whether that is a text, a text field, a picker or a checkbox, and `.lastBaseline` with the last.
- **Text that wraps.** A text wraps to the width its row has left once the fixed parts are placed, so a long help line stays inside the window. `.lineLimit(1)` keeps a text on one line and `.fixedSize()` keeps its whole width. A frame given a width narrower than the text in it is as tall as the text wraps to, so a pane asked for its size with nothing proposed, as Maccy's Advanced pane is, shows all of itself.
- **Switching panes.** Swift code subscripts a dictionary through its Objective-C names (`__swift_objectForKeyedSubscript:`), and the Settings package swaps panes with `transitionFromViewController:toViewController:options:completionHandler:`; both are there.
- **The window stays on screen.** A window that can't be resized keeps its own size when a saved frame is put back. A window already on screen when that happens now keeps its title bar on screen, as one being put on screen does, so a Preferences window last closed on a short pane and opened on a tall one no longer has its top above the screen.
- **Buttons and symbols.** The buttons in a `ControlGroup` share the width it is given, and `Button("", systemImage: "plus")` shows its symbol, as Maccy's add and remove buttons need. The toolbar's drive and palette symbols are drawn, and a symbol asked for with ".component" after its name finds the symbol.
- **No hex boxes.** A string with a character from plane 16's private use area, where an app may put a symbol from its own font, draws nothing there rather than a box of hex digits.

Not there yet: the ControlGroup's buttons are drawn as two buttons rather than joined. (Maccy's popup shrinking came in 1.284.)

## Maccy keeps a clipboard history (freemac 1.282, Ferry 0.105.0)

Maccy 2.8.0, the open source clipboard manager written in Swift, runs from its official download. It sits in the menu bar; its popup lists what was copied, newest first, with a preview of the chosen item and a footer of Clear, Preferences, About and Quit. Typing filters the list as you go, Return copies the chosen item back to the clipboard and closes the popup, and the history is still there the next time Maccy starts. Preferences opens with its General pane. What it needed:

- **Observation.** Swift's `Observation` library is built from Swift's open source release (Apache 2.0) with Ferry's Swift runtime. SwiftUI runs each view's body while it watches what the body reads of an `@Observable` object, and brings the window up to date when any of it changes. `@Bindable`, `Environment(Model.self)` and `.environment(model)` hand those objects around as on a Mac.
- **SwiftData.** Ferry has a SwiftData of its own, written from Apple's documentation: `@Model` classes, a model container and its context, `FetchDescriptor` with `#Predicate` and sort descriptors, relationships that keep their other side up to date, and deletes that cascade. Models are saved to a file beside the store the app names, with ".ferry-store" added, so a store copied from a Mac is never written over. `Predicate` itself comes from swift-foundation (Apache 2.0).
- **App Intents.** Maccy offers its history to Shortcuts. Nothing runs intents under Ferry, but the types an app declares them with are there, so the app starts and its intents are ready for something to ask for them.
- **Newer SwiftUI.** `onKeyPress`, `onExitCommand`, the two-value `onChange`, `TabView`, `onGeometryChange`, `ScenePhase`, `UnevenRoundedRectangle` and the newer task, drag and drop and attributed-string pieces, as macOS 14 to 26's SDKs declare them.
- **Typing goes where the app says.** `@FocusState` puts the typing in the search field as the popup opens, and the field's binding changes with each key, so the list filters as you type. A tap gesture around the rows no longer takes the clicks meant for the field and the buttons inside it, and an app's key monitors see the key being sent as the current event, which is how Maccy hears Return.
- **Layout and drawing.** A Picker over a `ForEach` takes each row's id as its choice, as Maccy's search mode picker does. A Spacer inside a frame inside an HStack spreads the row, so the footer lines up and the window no longer grows each time Maccy starts. Text whose opacity is 0 draws nothing, as Maccy's hidden shortcut labels need.

Not there yet (1.283 lined up the labels and drew the missing symbols, and 1.284 made the popup shrink to fit a search): opening Preferences shows "Unable to Check For Updates": Ferry reports code it didn't make as unsigned, so Sparkle, Maccy's updater, refuses to update. That is kept on purpose, so that nothing installs an update Ferry can't verify.

## Regex and tables (freemac 1.281, Ferry 0.104.0)

The rest of what CodeEdit's download looks for in Swift and SwiftUI, beyond the editor that 1.280 brought up. These are parts many Swift apps use:

- **Swift's regular expressions.** `_StringProcessing`, `_RegexParser` and `RegexBuilder` are built from Swift's open source release (Apache 2.0) alongside Ferry's Swift runtime, so a Mac app that matches text with a regex finds them, and so does a program built with Ferry's SDK. Literals such as `#/(?<major>\d+)\.(?<minor>\d+)/#`, `Regex` from a string, `matches`, `replacing`, `split`, `wholeMatch`, case-insensitive matching, and patterns written as Swift code with `Capture`, `TryCapture`, `Optionally` and `ChoiceOf` all work.
- **Tables.** SwiftUI's `Table` draws its column titles over its rows, one column for each `TableColumn`, and a click selects a row, with a single or a multiple selection. The types are declared as on a Mac, so an app that builds its columns in its own code lays them out the way Ferry reads them.
- **A Stepper that formats its value.** `Stepper("Font size", value: $size, format: .number)` shows "Font size 12".
- **macOS 14's SwiftUI.** `StrokeShapeView`, what an outlined shape is made of in an app built with the macOS 14 SDK; the `Transition` protocol and `AnyTransition` made from one; the popover that `popover(isPresented:)` is made from; the accessory bar button style; and `scrollClipDisabled`, `focusEffectDisabled` and `toolbar(removing:)`.
- **Lines as they come.** `FileHandle.bytes` reads a file or a pipe without holding up the task, and `.lines` splits any async sequence of bytes into lines, as CodeEdit reads git's output and its terminal's.

Not there yet: SF Symbols' effects, such as an icon that bounces, which need a Symbols framework of their own.

## CodeEdit edits code (freemac 1.280, Ferry 0.103.0)

CodeEdit 0.3.6, the open source code editor written in Swift and SwiftUI, runs from its official download. Its welcome window opens with its buttons and recent files; Create New File opens the save panel, and the file it makes opens in an editor window with line numbers, a minimap and the find bar. Typed Swift takes its colours as it goes (keywords blue, strings red, types teal), Return indents the next line inside braces, a closing brace steps back out, and Ctrl+S saves the file. What it needed:

- **Sleeps that end.** Swift's concurrency library marks a deadline on the continuous clock by setting the top bit of the time it hands Dispatch. Ferry's dispatch took any such value for a wall-clock time and waited for a moment decades off, so `Task.sleep(for:)` never returned. CodeEdit's syntax highlighter sleeps briefly before each query; its tasks timed out, were cancelled and started again, over and over, until it crashed. Continuous-clock deadlines now count from the monotonic clock.
- **Dispatch as a Mac-built app calls it.** `DispatchData`, I/O channels reading and writing files, a process's exit as a dispatch source, and a queue as a Combine scheduler, on the Mac's own classes; and `NSLock.withLock`.
- **Edits made while an edit is processed.** CodeEdit colours text from inside the text storage's delegate, as it is told of the edit. Ferry's text storage took those colour changes as a new edit and told the delegate again, which coloured again, until the stack ran out. They now join the edit being processed, as on a Mac.
- **Views that keep their size.** CodeEdit asks for its minimap to take 17% of the editor's width at a low priority. Ferry's layout let that pull the editor itself narrower; a view that nothing outside it is tied to now keeps the size it was given.
- **No return arrows.** Text laid out as one line, as an editor lays out each of its lines, no longer draws a symbol for the line's end.
- **And smaller pieces:** `ViewThatFits`, a view controller with no view of its own getting an empty one, scroll views' floating subviews, a file's content type from its resource values, ExtensionKit and QuickLookUI as modules, and layout anchors by their Mac names for Swift programs built with Ferry's SDK.

Not there yet: the editor window has no title bar, the project navigator and opening a folder are untried, and Regex and SwiftUI tables, which other parts of CodeEdit use, were still missing pieces (they came in 1.281). Typing spaces of one's own after the automatic indentation and then a closing brace can crash CodeEdit; that comes from CodeEdit's text view, which moves the cursor the wrong way when it shrinks the spaces (the same code runs on a Mac).

## TomatoBar from its official download (freemac 1.279, Ferry 0.102.0)

TomatoBar 3.6.1, the Pomodoro timer, now runs from its official release, as a user would download it, and not only built from its source by `ferry/apps/tomatobar.sh`. Its menu bar item opens its panel; the arrows beside each interval change it and it stays changed; the Intervals, Settings and Sounds tabs switch, with the chosen one marked; its switches turn; and Start runs the countdown, shown in the menu bar beside its icon and on the button. It is the first SwiftUI app from a real Mac download to run under Ferry. An app built against a Mac's SwiftUI puts some of SwiftUI's types together itself, in its own code, so Ferry's have to be laid out the same way. What it needed:

- **SwiftUI's property wrappers, laid out as on a Mac.** A Binding holds its transaction, the place its value lives and the value read last; a Transaction is one reference; `@AppStorage` is a single reference that an app passes in a register. Ferry's were larger or shaped otherwise, so TomatoBar wrote past the room it had made for them. A setting changed through `@AppStorage` now redraws the views that show it.
- **The rest of the signatures a Mac's SwiftUI has.** Slider and Stepper with their labels and editing callbacks, a Picker titled by a localized key, the primitive button styles, `help` with a string, a key or a Text, `controlSize` in the environment, pinned scrollable views, and how an if-else in a view builder stores its two sides.
- **Tags.** An app built for a Mac tags each choice twice, as itself and as an optional, so that a picker whose selection is either can find it. Ferry's picker now matches the two, so the chosen tab is marked from the start.
- **Objects in borrowed memory.** Swift's runtime builds the boxes it passes values in as objects inside memory of its own, with `objc_constructInstance`, so they have none of the room Ferry's runtime keeps before each object for its retain count. Retaining one changed the 16 bytes before it, which might belong to anything. After a tab switch those bytes were an entry in the list of things following TomatoBar's timer, and Start crashed telling them. Such objects now keep their count in a table beside them.

Not there yet: the Settings tab's longer labels are cut short, and TomatoBar's global shortcut can't be recorded, as Ferry has no system-wide hotkeys for it yet.

## NetNewsWire reads feeds (freemac 1.278, Ferry 0.101.0)

NetNewsWire 6.1.10, the RSS reader, installs from its official download and opens its window with its sidebar: the smart feeds, and the feeds it starts with, each with its icon. Its + button opens the New Feed sheet, which takes a feed's address; the feed it adds shows its unread count, its articles are listed in the timeline, and a click on one shows it in the article view, which is a web view. NetNewsWire is written almost all in Swift, with its windows in storyboards, so it leant on Ferry's Swift overlays more than any app before it. What it needed:

- **CryptoKit.** NetNewsWire names the files it keeps by their MD5, through Apple's CryptoKit, which is a Swift framework through and through. Ferry now builds its own CryptoKit library with the hash functions (MD5 and SHA-1 under `Insecure`, SHA-256, SHA-384 and SHA-512, on CommonCrypto) and serves it for `CryptoKit.framework`.
- **Storyboard windows.** A window controller made from a storyboard never heard `windowDidLoad` or performed its window's segues, so its content was never set and the window opened at the storyboard's small size. Both now happen when the controller is made, as on a Mac.
- **Swift strings.** NetNewsWire's code finds text inside Substrings and turns the ranges into NSRanges and back. Ferry's overlay measured them in a copy of the string, whose indices were another string's, and Swift stopped the app. The ranges now keep the Substring's own indices. Its feed parser also hands an NSArray where it says it gives an NSSet, which a Set now bridges from, and it calls NSSet's block methods.
- **More of Swift's Mac overlays.** PropertyListEncoder and Decoder, Scanner, OSAllocatedUnfairLock, a file's dispatch source, OSLog by subsystem and category, and Swift classes whose metadata is set up when they are first used.
- **Its pictures and sheets.** The app's own feed icon is a picture in its asset catalogue kept whole, without the bands Ferry expected, and the New Feed sheet was drawn under the web view beside it. Both now show.
- **The timeline.** The line under the timeline's header is a separator box, which grew to fill the pane until it was given a point's thickness, as on a Mac. NetNewsWire sizes its article rows by a label of three lines, and the label's fitting size now stops at its maximum number of lines, so each row is its proper height.
- **The rest.** NSUserActivity's persistent identifier and the deletion of saved activities, a responder's restorable state (which Ferry doesn't keep), a window's identifier and an app group's container.

Not there yet: the toolbar's buttons show placeholder symbols, as Ferry has no SF Symbols; the article view's feed icon is a question mark; feeds on the open web weren't tried, as the test machine can't reach them (the feed added was served from the machine itself); and its Spotlight, Share and AppleScript parts carry on without those frameworks.

## LocalSend, the first Flutter app (freemac 1.277, Ferry 0.100.0)

LocalSend 1.17.0, the app for sending files to devices on the same network, installs from its official Mac download and opens its window. It finds the network and announces itself, its Receive, Send and Settings pages open with their icons, and its Text button opens a box that takes typing. LocalSend is written in Dart with Flutter, so it is the first Flutter app under Ferry. Flutter draws its whole window itself, with Metal, into IOSurfaces it shows as a layer's contents; its Dart runtime checks the processor before anything else; and its icons come from a font it carries as data. What it needed:

- **The processor, as Dart reads it.** Dart's runtime asks sysctl for `machdep.cpu.features` and its neighbours and stops if they aren't there. Ferry now gives the feature lists in a Mac's words (FPU, SSE2, AVX1.0 and the rest) from the processor's own CPUID bits, with its family, model and stepping.
- **A relative path through @rpath.** LocalSend's Dart code opens its Rust library as `rhttp.framework/rhttp`. A Mac's dyld looks for a relative path with a folder in it under the program's rpaths when it isn't found from the current folder, and Ferry now does too.
- **Drawing that reaches the screen.** A Metal texture made on an IOSurface was a copy, so Flutter's drawing never reached the surface and the window stayed black. The texture now draws straight into the surface's memory.
- **Fonts on every thread.** Pango's default font map is each thread's own. Flutter adds its icon font on its own thread, so the map every font is loaded from never saw it, and each icon drew as a box. A font added from data or a file now goes into the font map Ferry loads every font from.
- **Clicks where they're made.** On a Mac a view's backing coordinates are its own, scaled to pixels with y running up, so a point in a flipped view comes out with a negative y. Flutter negates it; Ferry gave the window's coordinates, so every click landed above the window. Ferry now gives them as a Mac does.
- **The window.** Flutter's window_manager plugin overrides `orderWindow:relativeTo:` and hides the window from there while the app starts; Ferry now sends `orderFront:` and `orderOut:` through it as a Mac does, and `setIsVisible:` doesn't go round again. The window it shows again goes where its frame was set while it was hidden. NSApp reports its occlusion state and announces changes, which Flutter waits for before drawing.
- **The rest.** A menu bar icon in an asset catalog kept as bare LZVN, NSTextContent's content type (which Flutter sets on its text input view), and Swift's Mac overlays its plugins call: NWPathMonitor and NWPath over Ferry's Network, UTType as a Swift value, NSDictionary and NSArray from literals, `DispatchGroup.notify`, CGMutablePath's Swift methods, a Logger's `logObject`, `NSApplicationMain` for `@NSApplicationMain` apps, KVO's key-path calls and security-scoped URLs.

Not there yet: sending to another device hasn't been tried (the test machine has no second device on its network), LocalSend's window has no title bar buttons because it asks for a hidden title bar, and its plugins for Photos, StoreKit and Wi-Fi names carry on without those frameworks.

## Pinta paints (freemac 1.276, Ferry 0.99.0)

Pinta 3.1.2, the paint program, installs from its official Intel Mac disk image and opens its window with its toolbox, palette, canvas, Layers and History panels. The paintbrush draws, a click on the palette changes the colour, the rectangle and ellipse tools draw shapes, the text tool takes typing on the canvas, and each step appears in History. Pinta is written in C# and runs on .NET 8, with its user interface in GTK 4 and libadwaita, all shipped inside the app. That made it the first .NET app and the first GTK 4 app under Ferry. What it needed:

- **Two views of the same memory.** .NET's code allocator keeps compiled code mapped twice: once to run and once to write, through `vm_remap` without a copy. Ferry's `vm_remap` only made copies, so the runtime crashed as soon as it compiled anything. Now the pages move into a shared memory file the first time they are remapped, and the second view maps the same file, so a write through either is seen in both.
- **Sending a stopped thread elsewhere.** To collect garbage, .NET stops each thread, reads its registers and, when a thread isn't at a safe point, sends it to one by changing its instruction pointer with `thread_set_state`. A thread Ferry stops waits in a signal handler; when its registers are set, it now leaves the handler by jumping straight to them, with its floating-point state and signal mask put back. `thread_abort_safely`, `thread_get_register_pointer_values` (which makes every thread's writes visible, as .NET expects), `task_for_pid` for the process itself and swapping a thread's exception ports are there too.
- **Small libSystem matters.** A named semaphore that doesn't exist gives `SEM_FAILED`, which is -1 on a Mac, not NULL (.NET's debugger startup checks it so). libunwind's own calls (`unw_getcontext`, `unw_init_local`, `unw_step` and the rest), which a Mac's libSystem has, are served from LLVM's libunwind, also to `dlsym`. And `/usr/lib/libicucore.dylib`, the name .NET's globalization opens ICU by, is this system's ICU.
- **GTK 4's window contents.** GTK 4 draws each window into an IOSurface and shows it through a layer it hosts in a flipped view: the layer is geometry-flipped and holds tiles, each showing part of the surface. A layer a view hosts now keeps its own geometry, so a flipped view no longer turns it over a second time. An IOSurface as a layer's contents is now treated as a texture, its first row at the layer's lowest y, as on a Mac: GTK's OpenGL drawing leaves surfaces bottom row first and turns its tiles over to match, while Qt's backing store fills them top row first in a flipped layer; both come out upright.
- **The rest.** `preservesContentDuringLiveResize` on windows and views, `preventWindowOrdering`, colours read from and written to the pasteboard, a layer's `contentsOpaque`, and `-[NSData initWithBytesNoCopy:length:deallocator:]`.

Not there yet: Pinta's menus (in the app menu on a Mac) and its dialogs haven't been tried, a popover near the bottom of the screen opens past its edge, and .NET's Apple cryptography library warns that CryptoKit is missing (Pinta doesn't use it).

## Transmission shares files (freemac 1.275, Ferry 0.98.0)

Transmission 4.0.6, the BitTorrent app, installs from its official disk image. Opening a .torrent file shows the Add Torrent window with the torrent's files and where they go; adding it lists it in the main window with its progress and peers. Its pause and resume buttons work, and Verify Local Data checks a file that is already on disk, after which the torrent seeds. What it needed:

- **Symbols.** Transmission's toolbar, status bar and inspector ask for SF Symbols by name. Ferry draws its own stand-ins for each (pause and resume circles, the up and down arrows, a globe, a network, a lock, two people, a speedometer, an antenna, a tag, a key, a display, a cloud and others), and a name it doesn't know now gets a dashed square rather than no image, so a toolbar button never falls back to the word "Button". A toolbar item's image is also given to the button that is its view.
- **Standard images.** The rest of the NSImageName constants (share, Quick Look, multiple documents, trash, home, bookmarks and the Touch Bar's) exist, and the common ones draw as symbols.
- **Asset catalogs.** A small icon packed into a shared sheet of a compiled asset catalog is cut out counting from the sheet's bottom edge, as its offset is written. Transmission's and HandBrake's small icons came out as other parts of their sheets before.
- **Full-width table cells.** Transmission draws each torrent as one cell across the whole row, which a table view's delegate gives for no column. Ferry asks for it, fills it in and draws it in place of the row's columns. A press on a button inside a cell (the pause and reveal buttons) goes to the cell's own tracking when the cell says that part is trackable, and the selection stays as it was. NSCell now has the standard tracking loop for cells that don't track themselves.
- **Long menus and submenus.** Ferry draws an open menu inside its window, as Wayland doesn't let a program place a window of its own over another. A menu taller than its window now fits it and scrolls, as a Mac's does at a screen's edge: resting on the arrow at either end, the scroll wheel and the arrow keys move it. An item with a submenu opens it beside the item, on the left when the right has no room, by the mouse or by Right Arrow; Left Arrow closes it, and an item chosen in it closes the whole menu.
- **The rest.** NSNotificationQueue (post now, as soon as possible or when idle, coalescing notifications with the same name or sender, as Transmission does to update its list), secure coding for colours, fonts, images, gradients, shadows, paragraph styles, tab stops and cursors (Transmission's settings archive colours securely), `getmntinfo`, and Time Machine's `CSBackupSetItemExcluded`, which succeeds since nothing is backed up.

Not there yet: the Add Torrent window's labels wrap and its Verify Local Data check box overlaps its neighbour, the share menu is empty (there are no sharing services), and the test machine can't reach a tracker or peers, so only seeding a local file has been tried.

## Hammerspoon automates the desktop (freemac 1.274, Ferry 0.97.0)

Hammerspoon 1.0.0 installs from its official zip and runs the Lua config in `~/.hammerspoon/init.lua`. Alerts, timers, the clipboard, its menu bar item, drawing with `hs.canvas` and its console all work; hotkeys move and tile other apps' windows; `hs.window.filter` hears windows open, move and minimise; and `hs.application` lists running apps, brings one to the front and hides one. Hammerspoon works almost entirely on other apps, through accessibility, Carbon's process calls and the window server's private calls, so it needed Ferry to see past its own process:

- **Accessibility observers.** `AXObserverCreate`, `AXObserverAddNotification` and the rest, with the observer's run-loop source. Ferry has no window server to send notifications, so one shared timer on the main run loop looks at each watched app four times a second: its windows (title, place, size, minimised), the focused window and the app in front. What changed is delivered as AXWindowCreated, AXUIElementDestroyed, AXWindowMoved, AXWindowResized, AXTitleChanged, AXWindowMiniaturized and AXWindowDeminiaturized, AXFocusedWindowChanged, AXMainWindowChanged and AXApplicationActivated and Deactivated. A notification registered on an app's element also covers that app's windows, as on a Mac.
- **More accessibility calls.** `AXUIElementCopyMultipleAttributeValues` (an attribute that fails goes in as an error value, or stops the call when asked), parameterized attribute names and values (none yet), action descriptions, the text marker types, and AXHidden on an app: reading it says whether all its windows are minimised, and setting it minimises them, which is how Hammerspoon hides an app.
- **Other apps' process numbers.** `GetProcessForPID`, `GetProcessPID`, `SetFrontProcess` and `ShowHideProcess` now reach other running apps, not only the caller.
- **The Dock.** Hammerspoon's Spaces support looks for the running app called com.apple.dock and reads strings from its bundle. Ferry lists the desktop (the compositor, found by asking its socket who is on the other end) as that app, with a small bundle in the cache folder holding the strings. It is never hidden, activated or quit, so nothing can stop the desktop through it. Spaces calls (`SLSCopyManagedDisplaySpaces` and friends) report one space on each display.
- **Displays.** Gamma tables (`CGGetDisplayTransferByTable` and the rest), display configuration transactions, display modes and brightness.
- **The rest.** `CGSEventIsAppUnresponsive`, `CGEventPostToPSN`, keyboard lock state, `NSHost`, `CFAttributedStringGetTypeID`, `NSAllMapTableKeys` and `NSAllMapTableValues`, replacing a file while keeping its backup, the older bezier path element names, and constants whose names end in Value (`NSAccessibilityPointsUnitValue`) are now read as strings when Ferry doesn't have them, so the app gets their names instead of crashing.

Not there yet: other apps' windows are what the desktop reports, so Hammerspoon can't read their buttons, menus or text, and the accessibility notifications arrive up to a quarter of a second late.

## Firefox draws pages (freemac 1.273, Ferry 0.96.0)

Firefox 161 installs from its official disk image and opens its window. Its tabs, toolbar and pages are drawn by its own engine, WebRender, through OpenGL; pages take clicks and typing, run their scripts and draw on a canvas, and typing an address in the bar goes there. Firefox splits itself into processes as it does on a Mac: the browser, a content process for pages and a GPU process for drawing. What it needed:

- **Another process's task.** Firefox's parent receives each helper's task port and then works on the helper's ports through it: it makes a receive right in the helper, sets its queue limit and takes a send right out of it. A thread in each process now receives on that process's task port and makes those calls for whoever holds it. Thread ports can be sent too, pid_for_task tells which process a task port belongs to, and a message sent to another process is in that process's queue by the time the send returns, as Firefox expects when it then tells the process on its own socket to look.
- **IOSurface drawing reaches the surface.** WebRender draws each tile into a framebuffer whose texture came from CGLTexImageIOSurface2D, then hands the IOSurface to Core Animation as a layer's contents. Ferry's IOSurface textures are copies, so when such a framebuffer is flushed, finished or swapped out, Ferry now reads it back into the surface.
- **A marked backing layer marks its view.** Firefox asks its view's own layer to redisplay, and commits its drawing from the view's updateLayer; as on a Mac, the layer now marks its view.
- **One heap.** Firefox's allocator registers its own malloc zone first, then frees with its own free() blocks that system calls made. While a program's own zone is first, every malloc in the process now comes from it, as on a Mac. Chromium's PartitionAlloc, in every Electron app, is the exception: on a Mac it passes blocks it didn't make on to the zone it displaced, and served from it this system's own libraries left Electron's windows blank, so Electron apps keep this system's malloc.
- **The rest.** KBGetLayoutType (Firefox's helpers stopped without it), madvise with the Mac's own advice numbers (Firefox's JavaScript engine marks code pages MADV_FREE_REUSABLE), vm_copy, os_unfair_lock_lock_with_options, DNS-SD record queries that say the service isn't running, so Firefox uses its own resolver, CFMessagePort, folder enumeration, and a lazy bind that is always taken as a call.

Firefox's helpers ask for the Mac app sandbox, which Ferry doesn't have, so a Gecko app runs them with Gecko's own switches for no sandbox, and Firefox shows "The security sandbox is disabled" under its toolbar. Its crash reporter is left off.

Not there yet: only local pages and Firefox's own pages have been tried (the test machine can't reach the web), and video, sound and printing haven't been tried.

## Alacritty runs a shell (freemac 1.272, Ferry 0.95.0)

Alacritty 0.14.0, the GPU terminal written in Rust, installs from its official disk image, opens its window and starts a shell. Typing goes to the shell, and the output is drawn with OpenGL in a monospace font. Alacritty uses its own copies of winit (windows and events through Cocoa), glutin (OpenGL through CGL) and crossfont (Core Text), so it needed Ferry to behave like a Mac in a few places that other apps never reached:

- **Run-loop timers after the observers.** winit wakes its event loop with a timer that its BeforeWaiting observer pushes back far into the future. A Mac's run loop runs those observers before it handles due timers; Ferry fired due timers first, so the waker fired on every turn, the loop never waited, and the window was never drawn. Ferry now fires a due timer after the turn's observers and the display's events, as a Mac does.
- **Colour size with alpha.** A Mac reports an RGBA8888 pixel format's colour size as 32, counting alpha. glutin subtracts the alpha size from it to find the colour bits, so Ferry's 24 left it asking for 16-bit colour, which no format matched. Ferry now reports 32.
- **A shell where a Mac has one.** Alacritty starts `/bin/zsh -fc "exec -a -bash /bin/bash"`, the way a Mac's login shell is started. When zsh isn't installed, Ferry starts bash, which takes the same options.
- **Mac font families in collections.** Asking Core Text for every face of Menlo now finds the stand-in faces under the Mac family, with Mac style names (Regular, Bold) and PostScript names (Menlo-Regular), so crossfont picks a regular face and its bold.

Not there yet: Alacritty's window has no title-bar tabs, and its IME preedit hasn't been tried.

## Stats in the menu bar (freemac 1.271, Ferry 0.94.0)

Stats 3.1.1, the menu bar system monitor, installs from its official disk image and starts in under a second. Its items show CPU use, memory, disk use and network speeds in the menu bar and update every second; clicking one opens its panel. What it needed:

- **One empty dictionary.** Swift's runtime asks for an empty `NSDictionary` once and keeps it for every error it bridges, without taking a reference. On a Mac that dictionary is a single object that is never freed. Ferry's was an ordinary one, freed after the first error, so the next error's description crashed. `+[NSDictionary dictionary]` now hands out one shared empty dictionary.
- **Swift fields after the superclass's.** When an Objective-C superclass is bigger in Ferry than on a Mac, Ferry moves the subclass's fields along. A Swift subclass also keeps its own record of where its fields start; Ferry now keeps that record in step, so Swift and Objective-C agree where every field is (Stats' disk panel read its strings from the wrong place).
- **Status items with views.** Stats draws its readings as views inside the status item's button. Ferry now draws those views into the item's picture and redraws when one changes. The button also has a window, placed under the item in the menu bar, which apps use to place their panels.
- **Occlusion state.** A Mac's window server sets bit 13 of every window's occlusion state; Stats opens its panel when that state is exactly 8192, a panel that isn't on screen. Ferry now reports it the same way.
- **Compressed data and asset catalogues.** libcompression's buffer calls for LZFSE, LZVN, LZ4, zlib and LZMA, written from public descriptions of the formats; and a reader for compiled asset catalogues (`Assets.car`), so `+[NSImage imageNamed:]`, `+[NSColor colorNamed:]` and `NSDataAsset` find an app's own images and colours.
- **What a monitor reads.** A disk's size and free space, DiskArbitration's disk descriptions, the network interfaces and services through SystemConfiguration, CFHost name lookups, IOReport (no channels, as on most Intel Macs), the sensors list, and the login session.
- Also: units and measurements, the names of languages and regions, the background activity scheduler, Dispatch sources as Swift sees them, and Swift calls for Calendar and timers.

Not there yet: some network details (interface name, local address) show Unknown; Bluetooth, Wi-Fi details and location need frameworks Ferry doesn't have; Stats' widgets use WidgetKit.

## Hex Fiend edits bytes (freemac 1.270, Ferry 0.93.0)

Hex Fiend 2.18.1, the hex editor, installs from its official disk image and opens a file in its document window: line offsets, the bytes in hex, the same bytes as text, a selection that shows in both columns, the data inspector reading the selected bytes as a number, typing new bytes in, and saving. What it needed:

- **Glyphs drawn with advances.** Hex Fiend lays out every byte itself and draws each run with `CGContextShowGlyphsWithAdvances`, from the text position. Ferry now draws those, and `CGContextShowGlyphs`, and moves the text position on past them as Apple's documentation describes.
- **The text matrix.** The text matrix isn't part of the graphics state, so nothing restored it between draws and Hex Fiend's columns drifted off the view. As on a Mac, each view now starts drawing with the identity text matrix, and `-[NSFont set]` sets the context's font, size and text matrix, flipped in a flipped view so glyphs stand upright.
- **Font measurements.** `maximumAdvancement`, `coveredCharacterSet`, and advances and bounding boxes for lists of glyphs.
- **Control characters.** No Mac font draws them, so Core Text no longer offers a stand-in font whose glyphs are boxes naming them. Hex Fiend then shows its own `.` for each, as on a Mac.
- **JSON5.** `NSJSONSerialization` reads JSON5 when asked: comments, unquoted and single-quoted keys, single-quoted strings, hexadecimal numbers, `Infinity` and `NaN`, and a dictionary without its outer braces. Hex Fiend's colour themes are JSON5 files. It still says the themes need macOS 12, so they stay off for now; the editor works without them.
- **Nib identifiers.** Hex Fiend finds the fields of its banners (the "Saving" bar) by the identifier set in Interface Builder, which compiled nibs keep under their own key. Ferry reads it.
- Also: periodic events for scrolling while dragging, `NSColor.textInsertionPointColor`, `NSView.enclosingMenuItem`, `NSSet makeObjectsPerformSelector:`, `NSMutableArray sortUsingFunction:context:`, and the `fcntl` caching hints.

Still missing: Hex Fiend's binary templates use Tcl, which Ferry doesn't provide yet.

**Links in app bundles.** Some apps (Anki) carry links inside their bundle that 7-Zip leaves out when it unpacks the disk image. The Installer now reads the links from the image's listing and makes the missing ones, but only those that stay inside the app.

## kitty runs (freemac 1.269, Ferry 0.92.0)

kitty 0.37, the terminal, installs from its official disk image with the Installer and runs a shell in its window, with typing and 256 colours. What it needed:

- **Disk images packed with LZMA.** kitty's `.dmg` keeps its blocks in LZMA chunks (UDIF chunk type `0x80000008`). The Installer reads the image's `koly` trailer and block tables, unpacks each chunk (zlib, bzip2 or LZMA) into a plain disk image and opens that.
- **`/usr/bin/login`.** kitty starts its shell as `login -f -l -p USER SHELL`. Linux's `login` refuses that, so Ferry runs it itself: only for the current user, setting `HOME`, `SHELL`, `USER` and `LOGNAME`, then running the program named or the user's shell as a login shell.
- **Go programs.** kitty's helper `kitten` is written in Go. Go's runtime finds the environment and the apple strings by walking on past the end of `argv`, so Ferry now lays them out one after another, as a Mac does, with `executable_path=` first among the apple strings.
- **Signal contexts.** Go's and kitty's signal handlers read and change the interrupted registers. A handler installed with `SA_SIGINFO` now gets a Mac `ucontext_t` whose `uc_mcontext` holds the Mac's register layout, and any change is put back when the handler returns. `sigaltstack` takes the Mac's `stack_t`.
- **terminfo.** kitty ships its terminal description in a Mac-style terminfo folder, named by hex digit (`78/xterm-kitty`). When such a folder reaches a program of this system through `TERMINFO`, Ferry gives it a folder of letters in `~/.cache/ferry` that leads to the same files, so bash knows the terminal.
- **Over-released numbers.** On a Mac, small `NSNumber`s are tagged pointers that never get freed, and kitty releases one more time than it retains. Ferry's small numbers are now shared and live for good.
- Also: XPC dates, `faccessat`, `fchmodat`, `sendfile`, `NSWindow`'s miniwindow title, and events posted from another thread.

## Zed edits code (freemac 1.268, Ferry 0.91.0)

Zed 0.170.4, the code editor, from its official download, opens its editor
window and takes typing, with each key showing in about a tenth of a
second. Zed is written in Rust on its own toolkit, GPUI, which uses no
AppKit controls: it draws every pixel with Metal shaders and lays out text
with Core Text glyph runs. It took these:

- **Precompiled shaders.** An app ships its shaders as a `.metallib`, built
  for Apple's GPUs. `ferry-airc` reads the LLVM bitcode inside it and
  builds it again as x86-64 code for Ferry's software renderer, with the
  same reflection Ferry's source compiler gives. A rebuilt library is kept
  in `~/.cache/ferry/metal/`, so it's done once.
- **Faster software Metal.** A shader that takes no derivatives and waits
  at no barrier, which is most of them, now runs its pixels and threads one
  after another, without a small stack for each that lets it wait. Pixel
  writes to ordinary 8-bit textures and the usual "over" blending skip the
  general path. Together that's about twice as fast.
- **Glyph runs.** `CTLineGetGlyphRuns` gives a line's runs, each with its
  glyphs, positions, advances, string range and font.
- **Typing into a view of its own.** As on a Mac, an app can make a view
  first responder even when the view doesn't accept a click, and a view
  that takes text only through `NSTextInputClient` gets it with
  `insertText:replacementRange:`.
- **Rust's event loops.** A kqueue user event that is triggered by adding
  it again keeps the flags it was added with, so mio's waker clears once
  read and an idle Zed sleeps. A copy of a kqueue's descriptor is the same
  kqueue, as tokio expects. `FIOCLEX` and the terminal `ioctl`s are
  passed on.
- **Code made at run time.** Zed's WebAssembly engine registers the unwind
  data of each function it makes (`__register_frame`) and points its
  threads at exception ports of their own. Both are accepted; a fault still
  goes to the program's signal handlers.
- **Process lists.** `proc_listpids`, `proc_pidinfo` and `proc_name` read
  Linux's `/proc`.

For kitty, the terminal, which goes further on a computer with Mesa:
`CTLineGetBoundsWithOptions`, `openpty` and `login_tty` with the Mac's
terminal settings converted, and the private Spaces calls GLFW makes (one
Space, which every window is on).

`FERRY_METAL_TIMES=1` prints how long each Metal command buffer took.
The tests for these found that threadgroup memory never reached a compute
shader compiled from source; it does now.

## FreeCAD opens (freemac 1.267, Ferry 0.90.0)

FreeCAD 1.0.2, from its official download, opens its Start page, opens the
Part Design example, draws it in its 3D view and turns it with the
navigation cube. FreeCAD is a Qt 5 app carrying Python, OpenCASCADE and
Coin3D, and it took these:

- **Loading as dyld does.** Every library a program or a `dlopen` brings in
  is mapped first and linked after, so a library built to find its calls
  wherever they are loaded (FreeCAD's Python modules) finds ones in
  libraries loaded after it. Export tables with empty edges, as
  conda-forge's zlib has, are read, and `RTLD_NEXT` falls back to the
  libraries loaded before the caller, which is how Qt finds OpenGL.
- **The C library.** Printing with a locale (`vsprintf_l` and kin),
  `shm_open`, message catalogs (`catopen`), and `qsort_r`, which on a Mac
  passes its context first.
- **Qt's redraws reach the screen.** Qt paints a window into an IOSurface
  and hands it to the window's layer. It paints the next frame into a
  surface that isn't in use, and skips handing over a surface the layer
  already shows. A surface a layer shows now counts as in use, as it does
  on a Mac once Core Animation has it, so Qt swaps surfaces and every
  redraw shows. Before, a click worked but nothing on screen changed.
- **OpenGL in a Qt window.** When a window holds a 3D view, Qt composes the
  whole window with OpenGL. Each frame now shows without the window being
  asked to draw again, which Qt answered with another frame, round and round.
- **AppKit bits Qt asks for.** Colour space names and pattern colours,
  `needsToDrawRect:` and `getRectsBeingDrawn:count:`, and Image I/O's list
  of image types.

`FERRY_EVENT_TRACE=1` prints where each mouse click goes, which shows
whether a click that seems lost reached the app.

## Obsidian opens (freemac 1.266, Ferry 0.89.0)

Obsidian 1.8.10, from its official download, now opens a working window:
its start page, a new vault from Quick start, the Welcome note and the
graph view, and a note that takes typing and saves it. Chromium runs a page
in one process, draws it in another and shows it in a third, so most of
the work was between processes:

- **Mach ports between processes.** A right sent in a message now reaches
  the other process, messages are forwarded through the port's owner, and
  a reply to a process that has quit fails as it would on a Mac.
  `FERRY_MACH_TRACE=1` prints sends that fail or find a full queue, and
  `FERRY_MACH_TRACE=2` every send between processes.
- **Shared IOSurfaces.** A surface's memory is a Mach memory entry with a
  page describing it, so another process maps the same pixels. A surface
  counts as in use while another process holds it, as Apple's
  `IOSurfaceIsInUse` describes; Chromium's compositor then draws the next
  frame into a free buffer, and the window sees each one.
  `FERRY_IOSURFACE_TRACE=1` follows surfaces between processes.
- **Run loops.** An observer told the run loop is about to sleep may set a
  timer; the run loop now wakes for it, and it always says it woke after it
  slept, which Chromium checks.
- **Core Animation.** A layer that resizes with its superlayer
  (`kCALayerWidthSizable`, `kCALayerHeightSizable`) grows by the whole
  change. It grew by a sixteenth, which put Obsidian's page almost entirely
  below its window.
- **Drawing and text.** Core Graphics fonts and glyphs, mask clipping (to
  its rectangle for now), PDF contexts (not drawn yet), data consumers,
  Core Text character sets, `-[NSString getCharacters:]` and the spell
  checker's typing settings (all off: Ferry corrects nothing as you type).
- **Software drawing.** Ferry starts an Electron app with Chromium's own
  `--disable-gpu`, because Ferry's OpenGL can't yet fill the shared surfaces
  Chromium composites into on the graphics card. WebGL still runs, in
  software. `FERRY_ELECTRON_GPU=1` keeps the graphics card.

Two debugging switches help with apps like this: `FERRY_VIEW_TREE=1` prints
a window's views and layers as it draws them, and `FERRY_KEY_TRACE=1`
prints each key and where it goes.

## Electron apps and what they needed (freemac 1.265, Ferry 0.88.0)

Electron apps carry Chromium and Node.js inside, and many popular Mac apps
are built that way. Obsidian 1.8.10, from its official download, was the
first one tried. Its main process now runs its whole start under Ferry:
Node.js loads the app's code, it builds its menus, and it starts its GPU,
network and page helper processes. On the way it needed:

- **Mach ports.** Chromium carries its messages on Mach ports, even inside
  one process. Ferry now has real ports with send and receive rights, port
  sets and messages that carry rights and memory, and `kevent` and dispatch
  wake on them.
- **Shared memory.** Chromium shares memory through Mach memory entries.
  `mach_make_memory_entry_64` makes one, and `mach_vm_map` maps it; a
  read-only entry refuses a writable map with `KERN_INVALID_RIGHT`, which
  Chromium relies on when it checks a region is read-only.
- **The memory allocator.** PartitionAlloc reorders the malloc zones and
  reads the memory regions with `vm_region_64`; Chromium reads thread-local
  values straight from the thread block, as code built for a Mac does.
- **Core Foundation and System Configuration.** Binary heaps, allocators
  with a context, string tokenizers (words, sentences, lines), character-set
  bitmaps, and the network settings store with its keys and proxy settings.
- **Security.** Identity searches (Ferry keeps no identities), trust
  settings, keychain callbacks, policy properties and requirements as data.
- **Accelerate.** vDSP's vector maths, its biquad filter and the real FFT.
- **AppKit and Core Animation.** The menu, cursor, window, spell-check and
  gesture calls Chromium makes, and transaction commit handlers.
- **No app sandbox.** Electron asks the Mac app sandbox to confine its
  helpers and stops if it can't. Ferry has no such sandbox, so it starts an
  Electron app with Chromium's own `--no-sandbox` switch.

Not there yet: the helpers stop because they can't reach the main app's
Mach rendezvous service. Ferry's ports work inside one process; ports
between processes come next.

## HandBrake and what it needed (freemac 1.264, Ferry 0.87.0)

HandBrake 1.9.2, from its official download, opens a video, shows its
tracks, summary and preview, and encodes it. Its app does no encoding
itself: it hands each job to HandBrakeXPCService, a helper program inside
the app, over XPC. What it needed:

- **XPC services.** `NSXPCConnection initWithServiceName:` finds the
  service in the app's `Contents/XPCServices` (or a framework's) by its
  bundle identifier. The first message starts the service as a child
  process, with a socket between the two; the service's
  `+[NSXPCListener serviceListener]` picks the socket up, asks its delegate
  to accept the connection and runs its main queue. Messages are the
  invocation's selector and arguments, archived with `NSKeyedArchiver`;
  reply blocks are carried across and called back. Synchronous proxies wait
  for their replies. When the service quits, waiting calls get their error
  handler (4097), the interruption handler runs, and the next message
  starts the service again.
- **Compressed sound in Core Audio.** `AudioConverterNew` takes linear PCM
  to AAC, Apple Lossless, FLAC or Opus, and those, MP3, MP2, AC-3 and E-AC-3
  back to PCM. The work is done by the system's FFmpeg (libavcodec, loaded
  when first needed); Ferry's own PCM converter sits in between for sample
  formats and rates. The converter answers what HandBrake asks: the bit
  rates it may choose, the bit rate it chose, the magic cookie (an ES
  descriptor for AAC, the codec's configuration for the others), the
  priming frames and the largest packet. Apple Lossless gives back exactly
  what went in. On a system without FFmpeg, compressed formats are refused
  as before.
- **AppKit.** `NSComboButton`; toolbar item groups, shown as a segmented
  control; a toolbar item's `possibleLabels` and `hidden`; a window's
  `subtitle` and `titlebarSeparatorStyle`; open panels that choose both
  files and folders; more symbols (sidebar.right, stop.circle).
- **Foundation and C.** `NSProgress` publishing (kept in the app); the
  standard user folders made when first asked for; the Mac's `regex_t`,
  whose layout differs from this system's, so Ferry keeps the compiled
  pattern itself; `getfsstat`, `fpclassify`, `copyfile` and attribute
  lists; IOKit's power and volume calls.

Not there yet: HandBrake's software updater (it needs Apple's compression
library), the Delete buttons' images in its queue window, and video
playback in its preview (AVFoundation's player).

## Audacity and what it needed (freemac 1.263, Ferry 0.86.0)

Audacity 3.7.5, from its official download, opens a sound file, plays it
and records. It's built on wxWidgets 3.1 (its Cocoa port) and PortAudio
(its Core Audio host, through the default output audio unit). What it
needed:

- **Drawing only what changed.** A view's `setNeedsDisplay:` and
  `setNeedsDisplayInRect:` now record the part to draw, and the window draws
  again only those rectangles (up to eight, merged where they touch), each
  clipped, from the window background up through every view under it. Until
  now any mark drew the whole window, so Audacity's meters, asking for a
  redraw thirty times a second, kept the main thread busy and its clock and
  playhead never moved. The whole window is still drawn when the window
  itself was marked (a resize, a new backing), when a sheet is shown, when
  OpenGL draws in it, or when a view with a layer changed.
- **lockFocus.** `lockFocus`, `lockFocusIfCanDraw`, `unlockFocus` and
  `+focusView` draw straight into the window's backing, outside
  `drawRect:`, as wxWidgets' client drawing does.
- **Bitmap contexts.** A bitmap context's pixels stay in Ferry's drawing
  surface between drawing calls and are copied back to the app's memory only
  when something reads them (`CGBitmapContextGetData`, making an image from
  it, an image that shares its memory) or the run loop goes round.
- **Core Audio.** Reading an audio unit's property into a buffer smaller
  than the value (PortAudio reads "is running" into one byte) gives what
  fits, as on a Mac. Core MIDI is there with no devices; a system sound
  plays through the desktop's sound player.
- **Odds and ends.** Labels with their own line breaks measure as their
  widest line by all their lines; `sortSubviewsUsingFunction:context:`;
  a modal window stays in front when other windows come forward; image
  masks and bitmaps in other pixel layouts; malloc zones; the Carbon calls
  for standard folders.

To try it without a sound card, `FERRY_AUDIO_INPUT_FILE` names a file of
raw 32-bit float samples that Ferry's null audio device records from, and
`FERRY_AUDIO_OUTPUT_FILE` one it plays into.

Not there yet: Audacity's crash reporter has nowhere to send, and a
selected row in its lists isn't highlighted.

### OBS Studio's own download

OBS Studio 33.0.3 for Intel Macs, as it comes from OBS's site, now opens
past its permissions window to its main window with a scene, the audio
mixer and its controls. Earlier work ran a build of OBS made here; the
official download, built with a newer Xcode, needed four more things:

- **C++ errors.** The system's OpenGL brings in the GNU C++ library, and
  Ferry's libc++ then took its exception machinery, so OBS's own `catch`
  never matched a C++ error and the program ended. Ferry now opens libc++
  with its symbols kept apart (`RTLD_DEEPBIND`).
- **`___chkstk_darwin`,** the stack probe before a large stack frame (Qt,
  FFmpeg, x264), touching each page down from the stack pointer and keeping
  every register.
- **Literal objects.** Newer clang writes `@3` and `@[a, b]` into the
  program as objects of the classes `NSConstantIntegerNumber` (the class,
  the type letters, the value) and `NSConstantArray` (the class, the count,
  a pointer to the objects), and refers to the empty array and the two
  booleans by their storage (`__NSArray0__struct`, `__kCFBooleanTrue`).
  Ferry has those classes, and its booleans live in that storage. The
  layouts were read from the data in OBS's own files.
- **Folders and encoders.** Application Support and the other standard
  folders are made when first asked for, as they always exist on a Mac, and
  `VTCopyVideoEncoderList` gives an empty list, there being no hardware
  encoder, so OBS offers its own.

## Metal on the graphics card (freemac 1.NEXT, step G1)

Dean asked whether Metal apps can draw with the PC's real graphics card.
Until now Ferry's Metal ran everything on the processor: `ferry-mslc` and
`ferry-airc` compile shaders to x86-64 code, and `fw/MTLRaster.c`
rasterizes and runs kernels in software. That works on any PC but is slow
for anything heavy. Nothing in Ubuntu turns Metal shaders into GPU code
(LLVM 18 and 19 there have no SPIR-V back end, and the Khronos translator
only makes OpenCL-style SPIR-V that Vulkan can't use), so the core of the
work is a shader translator of our own.

**The path chosen:** Metal on Vulkan, through Mesa (radv, anv, NVK) or a
vendor's driver. Ferry already turns each shader into LLVM IR on the way
to x86-64 code, so the translator starts from that IR, the one place that
both shader source and precompiled `.metallib` files pass through. It
writes GLSL and lets `glslangValidator` make SPIR-V.

**What step G1 does** (see `metal/README.md`, "On the graphics card"):
compute kernels built from shader source run on the card with
`FERRY_METAL_GPU=1`. Tested in the cloud on Mesa's software Vulkan
(lavapipe, there being no graphics card there): the four kernels in
`tests/metal/gpu.m` (threadgroup memory in the body and from the encoder,
barriers in loops, 8- and 16-bit stores, halves, signed division, vectors,
maths, atomics, `setBytes:`, unaligned buffer offsets, ragged grids) give
the same results on Vulkan as on the processor, and the kernels of the
shader tests translate to valid SPIR-V. It is off by default because it
hasn't been tried on a real card yet, and because a dispatch waits for the
card and lends its buffers each time, which may cost more than it saves for
small kernels.

**Which apps benefit today: none noticeably.** The apps that use Metal
under Ferry (Zed, LocalSend and other Flutter apps, Neovide, Blender's
`bpy` Workbench and EEVEE, Java 2D without OpenGL) spend their time
drawing, and their kernels mostly use textures; both still run on the
processor. Apps that link OpenGL (OBS, VLC, Qt apps) already draw on the
card through this system's OpenGL and don't change.

**The plan from here, one pull request each:**

- **G2. Textures in kernels, and precompiled kernels.** Metal textures as
  Vulkan images (storage images and sampled images with samplers), and
  `.metallib` kernels through `ferry-airc`'s IR (its `air.*` calls mapped
  to GLSL).
- **G3. Drawing.** Vertex and fragment functions translated the same way
  (vertex fetch read from buffers in the shader, varyings, `dfdx`/`dfdy`
  as GLSL derivatives, `discard`), render pipelines with blending, depth
  and stencil state, and render passes with Metal's load and store
  actions. This is the step apps feel.
- **G4. Keeping things on the card.** Buffers and textures that stay on
  the card between command buffers, copied back only when the processor
  reads them (`contents`, `getBytes:`, a blit to a shared buffer), and a
  whole command buffer sent to the card at once, with completion handlers
  called when the card finishes rather than waiting after each dispatch.
- **G5. Frames straight to the screen.** A `CAMetalLayer`'s drawables
  shown on the window's Wayland surface (a Vulkan swapchain, or a dmabuf
  handed to the compositor), so a frame never comes back through the
  processor.
- **G6. On by default** when there is a hardware Vulkan device, with the
  processor kept as the fallback for anything not translated;
  `glslang-tools` (or SPIR-V written directly) on the ISO; a compatibility
  table of which apps draw on the card.

**Limits.** It needs a Vulkan driver for the card: Mesa's for AMD, Intel
and (NVK) newer NVIDIA cards, or NVIDIA's own. In a virtual machine
without the card passed through, Vulkan is software, which is no faster
than Ferry's own renderer. Cloud test machines have no graphics card, so
results on a real card come from Dean's PC. Kernels need 64-bit integers
on the card when they index with them (nearly every card has them).


### Step G3: drawing on the card (freemac 1.NEXT)

G3 came before G2 because drawing is what apps feel, and drawing needed
only the parts of G2 that a fragment function uses: reading and sampling
2D textures.

**What it does** (see `metal/README.md`, "On the graphics card"): with
`FERRY_METAL_GPU=1`, a render pipeline whose vertex and fragment functions
come from shader source draws on the card. `ferry-gpuc` translates both
functions with what the pipeline says about them (the vertex layout, each
varying's interpolation, the color formats); the vertex function fetches
its attributes from the bound buffers itself. Draws into the same
attachments are gathered into one Vulkan rendering pass, which runs when
any other command comes (a clear, a blit, a dispatch, the end of the
command buffer), and its pixels come back into the textures' memory, so the
rest of Metal (blits, `getBytes:`, a `CAMetalLayer`'s drawable) sees them
as before. Textures are sampled the way Ferry samples them on the
processor, with each texel read by `texelFetch`; derivatives come from
Vulkan's quad operations. A draw the card can't do yet goes to the
processor, after what the card drew so far.

**Tested** in the cloud on Mesa's software Vulkan (lavapipe):
`tests/metal/gpudraw.m` draws eight scenes on the processor and on the
card in one run and compares every pixel (blending with a write mask,
scissors, an indexed strip with a restart, instances with a per-instance
attribute, flat values and a depth test, culling by winding, a texture
filtered with repeat and mirrored repeat, mipmaps picked by derivatives,
an A8 texture with border addressing and `read()`, `fwidth`, `dfdx` and
`discard`): all eight are the same, pixel for pixel. The draw, kernel,
layer, queue and IOSurface tests give the same output with the card on.
One difference is known: where blending lands exactly halfway between two
8-bit values, lavapipe rounds down and Ferry rounds up (127 against 128 in
`tests/metal/lanes.m`).

**Which apps benefit: not measured yet.** No app was run with it in this
step, and there is no real graphics card in the cloud. Apps whose shaders
come as source at run time (Skia's Metal back end in Neovide, Blender's
`bpy`) are the ones this step can move to the card; apps that ship
precompiled `.metallib` shaders (Zed, Flutter's Impeller, Java 2D) still
draw on the processor until G2's `.metallib` part. Argument buffers, cube
and 3D textures, stencil, multisampling and texture writes also stay on the
processor for now (the full list is in `metal/README.md`). It stays off by
default: each pass still sends its attachments and textures to the card
and back (G4 keeps them there), so it may not be faster than the
processor until G4 and G5, and it needs trying on Dean's PC first.


### Step G2: precompiled shaders on the card (freemac 1.NEXT)

**What it does:** with `FERRY_METAL_GPU=1`, a kernel, vertex function or
fragment function from a precompiled `.metallib` runs on the card the way
one built from source does. `ferry-airc` already rebuilt a `.metallib`'s
bitcode for the processor by giving each `air.*` built-in a body that calls
Metal.framework's helpers (texture sampling, the quad's values for
derivatives, discard, vertex fetch), the same helpers `ferry-mslc`'s
output calls. It now keeps each module's rewritten IR beside the library
(`LIBRARY.dylib.ir/mN.ll`) and names it in the library's description, so
`ferry-gpuc` translates it like source: clang inlines everything into the
entry point, and the translator reads the result. Two things were new to
the translator: a precompiled shader's constant samplers (and any other
constant table) live in constant globals, which become GLSL constant
arrays; and the default sampler a sampler argument falls back to when
nothing is bound is chosen at translation time, since a bound sampler is
never null on the card.

**Clean-room test library.** No `.metallib` made by Apple's tools is used.
`tests/metal/air/` holds a kernel and four drawing functions written by
hand as LLVM IR with `air.*` calls and `!air.kernel`/`!air.vertex`/
`!air.fragment` descriptions, in the form `ferry-airc` reads; the tests
build them into a `.metallib` with `llvm-as` and LLVM's public bitcode
wrapper (`tests/tools/make_metallib.py`). Only the `MTLB` magic and the
bitcode modules are filled in, since that is all Ferry reads.

**Tested** in the cloud on Mesa's software Vulkan (lavapipe):
`tests/metal/gpuair.m` loads that library, runs the kernel (a loop,
`fract`, `sqrt`, `clamp`, `fmax`) and draws three scenes (a texture with a
sampler argument; a constant sampler at an explicit level plus
`get_width`; `length`, `fwidth`, `smoothstep`, `dfdx` and discard) on the
processor and on the card in one run: all four are the same, and all four
ran on the card.

**Still on the processor:** kernels that use textures (from source or
precompiled; the rest of G2), and precompiled shaders that call an `air.*`
built-in `ferry-airc` doesn't know yet (the same limit as on the
processor). Real apps' `.metallib` files (Zed, Flutter, Java 2D) haven't
been tried on the card yet, since there are none in the tests; it stays
off by default.
