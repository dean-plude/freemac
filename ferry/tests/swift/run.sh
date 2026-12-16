# SPDX-License-Identifier: GPL-3.0-or-later
#
# Swift programs (freemac 1.227), sourced by tests/run.sh: built with
# sdk/ferry-swiftc against Ferry's Swift runtime and modules, run through
# ./ferry with no display, and compared with NAME.out like the others.
#
#   hello              Swift's standard library: printing, arrays, sorting,
#                      dictionaries
#   foundation         String, Array, Dictionary and numbers to and from
#                      their NS classes, NSString's methods on Swift strings,
#                      a Swift class that is an NSObject, and Swift's own
#                      strings as NSDictionary keys
#   appkit_window      an NSApplication delegate written in Swift, a window,
#                      a button's target and action
#   swiftui_counter    Ferry's SwiftUI: @State, Text, Button, VStack, HStack
#                      and Toggle, its buttons pressed in turn
#   swiftui_app        an ObservableObject, List, ForEach, TextField,
#                      Picker, Settings and a MenuBarExtra
#   swiftui_hosting    NSHostingView (a generic NSView subclass) in an
#                      AppKit program
#   swiftui_grid       GroupBox, LazyVGrid, a Stepper and a Slider with
#                      label views, a Button whose label is several views,
#                      NSLocalizedString, the gesture modifiers, @FocusState
#                      and an NSViewRepresentable with a coordinator
#   dispatch           the Dispatch overlay (freemac 1.230): queues, sync and
#                      async, groups, semaphores, work items, times, and a
#                      timer source ticking on the main queue
#   concurrency        Swift's concurrency library: tasks, actors, task
#                      groups, Task.sleep, cancellation and the main actor
#   values             Foundation's value types (freemac 1.230): Date, Data,
#                      URL and UUID to and from their NS classes, JSONEncoder
#                      and JSONDecoder with Codable, FileHandle's Swift
#                      methods, String.Encoding, DateComponentsFormatter
#   swiftui_tasks      .task and .task(id:), .onReceive, a ViewModifier,
#                      LabeledContent, alignmentGuide, keyboard shortcuts'
#                      localization, the environment's locale and #Preview
#                      (freemac 1.230); the driver waits for views' tasks
#   swiftui_drawing    shapes (a Shape of its own too), an overlay and a
#                      background by alignment, a GeometryReader, an alert
#                      and a sheet, their buttons pressed (freemac 1.230)
#   swiftui_styles     controls by style (freemac 1.231): a large default
#                      button filling its width, plain buttons with
#                      shortcuts, a Stepper's arrows, a switch Toggle and a
#                      segmented Picker, each pressed in turn
#   flutter_plugins    what Flutter's Mac plugins call (freemac 1.277): a
#                      path monitor, UTType, NSDictionary and NSArray from
#                      literals, a group's notify, a CGMutablePath, a
#                      Logger's log
#   netnewswire        what NetNewsWire asks of the overlays and CryptoKit
#                      (freemac 1.278): MD5, SHA-1 and SHA-2 digests,
#                      PropertyListEncoder and Decoder, a Scanner,
#                      OSAllocatedUnfairLock, a file's dispatch source,
#                      words of a string, ranges in a Substring, and a Set
#                      from an NSArray handed where an NSSet was declared
#   codeedit           what CodeEdit asks of the overlays and AppKit (freemac
#                      1.280): Task.sleep(for:) on the continuous clock,
#                      NSLock's withLock, DispatchData, a queue as a Combine
#                      scheduler, a text storage's delegate colouring text
#                      as it is told of an edit, layout anchors by their
#                      Swift names, and a view nothing outside it holds
#                      keeping its width
#   regex              Swift's regular expressions (freemac 1.281): literals,
#                      Regex from a string, matches, replacing, splitting
#                      and the RegexBuilder DSL
#   sonoma             SwiftUI and Foundation as macOS 12 to 14 declare them
#                      (freemac 1.281): Table, Stepper with a format,
#                      StrokeShapeView, Transition, FileHandle.bytes.lines
#   maccy              SwiftUI as Maccy uses it (freemac 1.282): @FocusState
#                      moving the typing, a text field's binding following
#                      each key, a tap gesture that leaves the controls under
#                      it their clicks, a Picker over a ForEach's ids, a
#                      Spacer in a frame in an HStack, @Bindable and an
#                      Observable object's change redrawing the views
#   ice_settings       SwiftUI as Ice's settings window uses it (freemac
#                      1.286): a sidebar List whose rows choose the pane,
#                      a header keeping its font, .labelsHidden() on a
#                      switch and on LabeledContent, and a Menu as a
#                      pull-down whose items are an inline picker's choices
#   coteditor          what CotEditor asks of the overlays and AppKit
#                      (freemac 1.287): Combine's prepend and append, five
#                      publishers merged, UTType's tags, typed notification
#                      messages, a document controller subclass made shared,
#                      @ViewLoading, layout priorities as numbers, Swift
#                      6.2's Observations and a TCP listener answering a
#                      connection over loopback; built for macOS 26
#   aerospace          Network's classic NWListener and NWConnection, as
#                      AeroSpace's server and its command talk (freemac
#                      1.300): a Unix socket's listener, a connection to it,
#                      a request answered and read to its end, and a
#                      connection to nothing failing
#   aerospace_ui       AeroSpace's menu bar label and tracing (freemac
#                      1.301): ImageRenderer drawing a view to a picture,
#                      Image(cgImage:scale:label:) showing it at half size,
#                      and OSSignposter's intervals
#   clipy              what Clipy asks (freemac 1.367): an XML property list
#                      in UTF-16, a date formatted with its weekday, a
#                      TextField showing a number through a formatter, a
#                      Grid's long text wrapping, a ScrollView as tall as its
#                      rows under .fixedSize, a Picker of pictures alone and
#                      its settings toolbar's symbols
#   ghostty            what Ghostty asks (freemac 1.368): radial and angular
#                      gradients, Combine's scan, timeout, values and full
#                      handleEvents, a scroll view's document cursor, a view
#                      laid out when it resizes or joins a window, no
#                      occlusion notice after a window closes, and a font
#                      made bold by its descriptor's weight axis
#   pika               what Pika asks (freemac 1.389): a property wrapper of
#                      the app's own with a @StateObject in it, a Menu
#                      labelled by its own views with plain buttons for
#                      items, clear shapes letting clicks through, a
#                      pull-down as wide as its title, a field being edited
#                      taken for a text, and title-bar accessories
#   swiftbar           what SwiftBar asks (freemac 1.398): a timer publisher
#                      made directly, symbols named without a dot, and
#                      relative dates ("Updated 5 seconds ago")
#   codeedit_ui        what CodeEdit's window asks (freemac 1.399): bars set
#                      on top of or beside content with safeAreaInset, content
#                      running on under a bar where it ignores the safe area,
#                      ForEach rows keeping their state by id, a new .id
#                      starting a view afresh, and onReceive following the
#                      publisher it is handed now
#   swiftui_menus      a SwiftUI app's main menu (freemac 1.406): the app
#                      menu, File, Edit, View, its own menus, Window and Help
#                      with their standard items, and its CommandGroups in
#                      their places, instead of the app menu's Settings (as
#                      CodeEdit's, opened with Cmd-comma), after New Window
#                      and instead of Help's; commands in a Group or behind
#                      an if, and a window carrying its scene's id (1.412)
#   settings_sidebar   a settings window as CodeEdit's (freemac 1.412): rows
#                      that link to values, chosen with a click, a toolbar
#                      item with no height leaving the pages their room,
#                      and a grouped form
#   scroll_wheel       scroll views that scroll (freemac 1.413): the wheel
#                      moves them to their ends and no further; what scrolls
#                      out is hidden and takes no clicks
#   scroll_sideways    scroll views that scroll sideways (freemac 1.414): a
#                      touchpad's swipe, or a mouse's wheel where nothing
#                      goes up and down, moves a row wider than its view
#   scroll_to          ScrollViewReader (freemac 1.415): its proxy moves a
#                      scroll view to a row by its ForEach id or .id, to an
#                      anchor or only as far as it must
#   scroll_keys        Page Up, Page Down, Home and End (freemac 1.416) from a
#                      focused view scroll the scroll view it is in
#   toggle_wrap        a checkbox's long caption wraps under itself in a
#                      narrow pane (freemac 1.417); .fixedSize keeps one line
#   text_styles        Markdown marks in a text's words, texts joined with +,
#                      italic, underline, strikethrough, kerning and a raised
#                      baseline, on a text or around it (freemac 1.418)
#   custom_fonts       Font.custom draws in the face it names, or the system
#                      font when none matches; the serif design (freemac 1.419)
#   tints              a prominent button filled with the accent colour or
#                      what tint() sets around it (freemac 1.419)
#   gestures           drag gestures follow the mouse, a double tap waits for
#                      its second click, simultaneousGesture (freemac 1.420)
#   positions          .position puts a view's centre at a point of its
#                      room, a drag there is measured in that room, and a
#                      tap on a picture reaches its tap gesture (freemac 1.420)
#   gesture_state      @GestureState and updating, a held press, a press then
#                      a drag, gestures made of two, a tap told where it was
#                      (freemac 1.421)
#   scale_effect       scaleEffect draws a view larger or smaller about its
#                      anchor, its corners and clicks scaled with it, and
#                      back at its own size at a scale of 1 (freemac 1.422)
#   shadows            .shadow draws a shadow under the views inside, none
#                      for text on a card, and none once turned off; AppKit
#                      views without a layer cast their shadow (freemac 1.423)
#   rotation_effect    rotationEffect turns a view about its anchor, clicks
#                      reach it where it shows, AppKit's frameCenterRotation,
#                      CGAffineTransform's helpers, and theme symbols the
#                      right way up (freemac 1.424)
#   color_effects      grayscale, saturation, brightness, contrast,
#                      colorMultiply, hueRotation, colorInvert,
#                      luminanceToAlpha and blur draw their views changed,
#                      and as they are again when turned off (freemac 1.425)
#   animations         withAnimation, .animation(_:value:), opacity, views
#                      that appear, nil animations, delays, turning round and
#                      springs draw changes over time (freemac 1.426)
#   transitions        views come and go by fading, sliding from an edge,
#                      scaling, offsets and asymmetric transitions, and a
#                      leaving view takes no clicks (freemac 1.427)
#   repeating          repeatForever and repeatCount: spinners keep turning,
#                      pulses fade in and out, and setting the value back
#                      without an animation stops them (freemac 1.428)
#   matched_geometry   matchedGeometryEffect: a view taking another's place
#                      comes from where it was, a highlight follows the
#                      chosen tab, and @Namespace keeps its name (freemac 1.429)
#   phases             PhaseAnimator goes round its phases, and
#                      phaseAnimator with a trigger runs them once, while
#                      the other keeps going (freemac 1.430)
#   keyframes          KeyframeAnimator, KeyframeTimeline, linear, cubic,
#                      spring and move keyframes, Spring, UnitCurve and the
#                      .snappy and .bouncy animations (freemac 1.430)
#   sonoma_more        inspector, an app's own Transition body, blurReplace,
#                      visualEffect, scrollTransition and the macOS 14 names
#                      that are taken quietly (freemac 1.431)
#   value_links        NavigationLink(value:) pushing onto a NavigationStack,
#                      navigationDestination(for:), (isPresented:) and (item:),
#                      a path of the app's own, Back (freemac 1.432)
#   swiftdata_views    modelContainer(for:), @Environment(\.modelContext) and
#                      @Query listing SwiftData models that come and go
#                      (freemac 1.433)
#   gauges_anchors     Gauge in its styles and one of the app's own, the colour
#                      scheme a window is drawn in and preferredColorScheme,
#                      anchors read through overlayPreferenceValue, global and
#                      named frames (freemac 1.434)
#   value_windows      WindowGroup(for:): openWindow(value:) opening a window
#                      for each value, the same value again bringing it to
#                      the front, the binding, dismissWindow(value:) (1.435)
#   list_delete        a List row chosen and deleted with the Delete key (.onDelete)
#   line_spacing       room between lines: SwiftUI lineSpacing, a label's paragraph style
#   timing_curve       .timingCurve moves along its own cubic curve; a completion
#                      after repeatForever is never called
#   paragraph_spacing  paragraphSpacing and paragraphSpacingBefore put room
#                      between paragraphs in strings, labels and Core Text
#   mixed              an Objective-C program using a Swift class, through
#                      the header ferry-swiftc writes (-emit-objc-header-path),
#                      the Swift built as a library beside it (@rpath)
#
# They need a swift.org toolchain (FERRY_SWIFT_TOOLCHAIN, or swift-frontend
# on PATH) and Swift's runtime built for Ferry (swift/build-runtime.sh); with
# either missing they are skipped. Ferry's own Swift modules are brought up
# to date first (swift/build-modules.sh does nothing when they are).

swift_tests="swift_hello swift_foundation swift_appkit_window swift_swiftui_counter swift_swiftui_app swift_swiftui_hosting swift_swiftui_grid swift_dispatch swift_concurrency swift_values swift_combine swift_services swift_appkit_names swift_swiftui_tasks swift_swiftui_drawing swift_swiftui_styles swift_flutter_plugins swift_netnewswire swift_codeedit swift_regex swift_sonoma swift_maccy swift_settings_layout swift_clipy swift_ghostty swift_ice_settings swift_coteditor swift_aerospace swift_aerospace_ui swift_pika swift_swiftbar swift_codeedit_ui swift_swiftui_menus swift_settings_sidebar swift_scroll_wheel swift_scroll_sideways swift_scroll_to swift_scroll_keys swift_toggle_wrap swift_text_styles swift_custom_fonts swift_tints swift_gestures swift_positions swift_gesture_state swift_scale_effect swift_shadows swift_rotation_effect swift_color_effects swift_animations swift_transitions swift_repeating swift_matched_geometry swift_phases swift_keyframes swift_sonoma_more swift_value_links swift_swiftdata_views swift_gauges_anchors swift_value_windows swift_list_delete swift_line_spacing swift_timing_curve swift_paragraph_spacing swift_mixed"
swift_tc=${FERRY_SWIFT_TOOLCHAIN:-}
if [ -z "$swift_tc" ] && command -v swift-frontend > /dev/null 2>&1; then
    swift_tc=$(dirname "$(dirname "$(command -v swift-frontend)")")
fi
if [ -z "$swift_tc" ] || [ ! -x "$swift_tc/usr/bin/swift-frontend" ]; then
    echo "skip $swift_tests (need a Swift toolchain: FERRY_SWIFT_TOOLCHAIN, or swift-frontend on PATH)"
elif [ ! -f "$top/frameworks/swift/libswiftCore.dylib" ] || [ ! -f "$top/frameworks/swift/libswift_Concurrency.dylib" ]; then
    echo "skip $swift_tests (need Swift's runtime, with its concurrency library, built for Ferry: swift/build-runtime.sh)"
elif ! FERRY_SWIFT_TOOLCHAIN="$swift_tc" sh "$top/swift/build-modules.sh" > "$build/swift_modules.log" 2>&1; then
    echo "FAIL swift modules (swift/build-modules.sh)"; sed 's/^/    /' "$build/swift_modules.log"
    fail=$((fail + 1))
else
    # swift_one NAME [ENV...]: build tests/swift/NAME.swift, run it with the
    # environment given, and compare with NAME.out
    swift_one() {
        sname=$1; shift
        exe="$build/swift_$sname"
        rm -f "$exe"
        # a test's "// macOS: 26.0" line: the oldest macOS it is built for
        smacos=$(sed -n 's|^// macOS: \([0-9.]*\)$|\1|p' "$here/swift/$sname.swift")
        if ! FERRY_SWIFT_MACOS="${smacos:-14.0}" FERRY_SWIFT_TOOLCHAIN="$swift_tc" "$top/sdk/ferry-swiftc" -o "$exe" "$here/swift/$sname.swift" \
                > "$build/swift_$sname.cc.log" 2>&1 || [ ! -x "$exe" ]; then
            echo "FAIL swift_$sname (did not compile)"; sed 's/^/    /' "$build/swift_$sname.cc.log"
            fail=$((fail + 1)); return
        fi
        rm -rf "$build/home_swift_$sname"; mkdir -p -m 700 "$build/home_swift_$sname/run"
        # a runtime folder of its own, so launchd jobs other programs left
        # on this machine aren't counted
        env -u DISPLAY -u WAYLAND_DISPLAY HOME="$build/home_swift_$sname" TMPDIR="$build/home_swift_$sname" \
            XDG_RUNTIME_DIR="$build/home_swift_$sname/run" \
            XDG_CONFIG_HOME= XDG_DATA_HOME= XDG_CACHE_HOME= "$@" \
            timeout 60 "$top/ferry" "$exe" > "$build/swift_$sname.got" 2> "$build/swift_$sname.err"
        echo "exit=$?" >> "$build/swift_$sname.got"
        if diff -u "$here/swift/$sname.out" "$build/swift_$sname.got" > "$build/swift_$sname.diff"; then
            echo "ok   swift_$sname"; pass=$((pass + 1))
        else
            echo "FAIL swift_$sname"; sed 's/^/    /' "$build/swift_$sname.diff"
            sed 's/^/    stderr: /' "$build/swift_$sname.err"
            fail=$((fail + 1))
        fi
    }
    swift_one hello
    swift_one foundation
    swift_one appkit_window
    swift_one swiftui_counter FERRY_SWIFTUI_CLICK="+,+,+,Doubled,-"
    swift_one swiftui_app "FERRY_SWIFTUI_CLICK=Add,Grid,menu:Add Figs,menu:Settings…"
    swift_one swiftui_hosting
    swift_one swiftui_grid "FERRY_SWIFTUI_CLICK=Long,Start"
    swift_one dispatch
    swift_one concurrency
    swift_one values
    swift_one combine
    swift_one services OS_ACTIVITY_DT_MODE=1 FERRY_SOUND_PLAYER=/bin/true
    swift_one appkit_names
    swift_one swiftui_tasks "FERRY_SWIFTUI_CLICK=Next,Next"
    swift_one swiftui_drawing "FERRY_SWIFTUI_CLICK=Ask,Now,Sheet,Done"
    swift_one swiftui_styles "FERRY_SWIFTUI_CLICK=Start 0,segment:Three,up:1,up:1,down:1,Stop after break,About ⌘ A"
    swift_one flutter_plugins
    swift_one netnewswire
    swift_one codeedit
    swift_one regex
    swift_one sonoma
    swift_one maccy

    # settings_layout: a pane lined up on a guide of its own, labels on the
    # first line of text, and a long text wrapped to the room it has
    swift_one settings_layout

    # clipy: a UTF-16 property list, a date's weekday, a formatter's
    # TextField, a wrapping Grid, a fixedSize ScrollView, a picture Picker
    swift_one clipy

    # ghostty: gradients from a centre, more of Combine, a document cursor,
    # layout on resizing, closed windows' occlusion and a font's weight axis
    swift_one ghostty

    # ice_settings: a sidebar's rows choosing the pane, hidden labels and a
    # Menu whose items are a picker's choices
    swift_one ice_settings
    swift_one coteditor
    swift_one aerospace
    swift_one aerospace_ui
    swift_one utm
    swift_one utm_vm
    swift_one pika
    swift_one swiftbar
    swift_one codeedit_ui
    swift_one swiftui_menus
    swift_one settings_sidebar
    swift_one scroll_wheel
    swift_one scroll_sideways
    swift_one scroll_to
    swift_one scroll_keys
    swift_one toggle_wrap
    swift_one text_styles
    swift_one custom_fonts
    swift_one tints
    swift_one gestures
    swift_one positions
    swift_one gesture_state
    swift_one scale_effect
    swift_one shadows
    swift_one rotation_effect
    swift_one color_effects
    swift_one animations
    swift_one transitions
    swift_one repeating
    swift_one matched_geometry
    swift_one phases
    swift_one keyframes
    swift_one sonoma_more
    swift_one value_links
    swift_one swiftdata_views
    swift_one gauges_anchors
    swift_one value_windows "FERRY_SWIFTUI_CLICK=Open Groceries,Open Groceries,Next,Open Trip plans,Open Groceries,Close Groceries"
    swift_one list_delete "FERRY_SWIFTUI_CLICK=key:delete,Bread,key:delete,Apples,key:delete"
    swift_one line_spacing
    swift_one timing_curve
    swift_one paragraph_spacing

    # mixed: mixed.swift becomes libMixed.dylib and Mixed-Swift.h, which
    # mixed.m imports and links
    rm -rf "$build/swift_mixed.d"; mkdir -p "$build/swift_mixed.d"
    if ! (cd "$build/swift_mixed.d" &&
          FERRY_SWIFT_TOOLCHAIN="$swift_tc" "$top/sdk/ferry-swiftc" -emit-library -module-name Mixed \
              -emit-objc-header-path Mixed-Swift.h "$here/swift/mixed.swift" -o libMixed.dylib &&
          FERRY_MACOS_MIN=14.0 "$top/sdk/ferry-cc" -fobjc-arc -I . -framework Foundation "$here/swift/mixed.m" \
              libMixed.dylib -Xlinker -rpath -Xlinker @executable_path -o mixed) \
            > "$build/swift_mixed.cc.log" 2>&1; then
        echo "FAIL swift_mixed (did not compile)"; sed 's/^/    /' "$build/swift_mixed.cc.log"
        fail=$((fail + 1))
    else
        env -u DISPLAY -u WAYLAND_DISPLAY timeout 60 "$top/ferry" "$build/swift_mixed.d/mixed" \
            > "$build/swift_mixed.got" 2> "$build/swift_mixed.err"
        echo "exit=$?" >> "$build/swift_mixed.got"
        if diff -u "$here/swift/mixed.out" "$build/swift_mixed.got" > "$build/swift_mixed.diff"; then
            echo "ok   swift_mixed"; pass=$((pass + 1))
        else
            echo "FAIL swift_mixed"; sed 's/^/    /' "$build/swift_mixed.diff"
            sed 's/^/    stderr: /' "$build/swift_mixed.err"
            fail=$((fail + 1))
        fi
    fi
fi
