#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds each test as an Intel Mac program with ferry-cc, runs it through
# ./ferry and compares what it prints (plus its exit status) with NAME.out.
set -u
here=$(cd "$(dirname "$0")" && pwd)
top=$(dirname "$here")
build="$here/build"
mkdir -p "$build"
export FERRY_SDK="$top/sdk"
# ferry-cc's module cache, in the build folder rather than the system's
export FERRY_MODULE_CACHE="$build/module-cache"
pass=0
fail=0
# For the URL loading tests: the test server on 127.0.0.1, reached directly,
# never through a proxy, and a home of the test's own (for cookies and caches).
url_env() {
    env -u http_proxy -u HTTP_PROXY -u https_proxy -u HTTPS_PROXY -u all_proxy -u ALL_PROXY \
        NO_PROXY=127.0.0.1 no_proxy=127.0.0.1 TMPDIR="$build/home_$name" \
        HOME="$build/home_$name" XDG_CONFIG_HOME= XDG_CACHE_HOME= XDG_DATA_HOME= \
        FERRY_TEST_HTTP="127.0.0.1:$http_port" FERRY_TEST_CLOSED_PORT="$closed_port" \
        FERRY_TEST_HTTPS="${tls_port:+127.0.0.1:$tls_port}" "$@"
}

run_one() {
    name=$1; src=$2; expected=$3; shift 3
    exe="$build/$name"
    if ! "$top/sdk/ferry-cc" -O1 -o "$exe" "$src" "$@" 2> "$build/$name.cc.log"; then
        echo "FAIL $name (did not compile)"; sed 's/^/    /' "$build/$name.cc.log"
        fail=$((fail + 1)); return
    fi
    if [ "$name" = hello_unixthread ]; then
        python3 "$here/tools/unixthread.py" "$exe" "$(llvm-nm "$exe" | awk '/ T _old_start$/ {print $1}')"
    fi
    case $name in
        hello*) FERRY_TEST_VALUE=tide "$top/ferry" "$exe" boat > "$build/$name.got" 2> "$build/$name.err" ;;
        system) "$top/ferry" "$exe" -a -b val file > "$build/$name.got" 2> "$build/$name.err" ;;
        appkit_java_system_calls) "$top/ferry" "$exe" "$build/java_system_calls_files" \
            > "$build/$name.got" 2> "$build/$name.err" ;;
        rpath_sibling) "$top/ferry" "$exe" "$build/rpath_sibling_libs/unpacked/libplug_sib.dylib" \
            > "$build/$name.got" 2> "$build/$name.err" ;;
        # a file named at launch, for a delegate set after finishLaunching (freemac 1.390)
        appkit_late_delegate) "$top/ferry" "$exe" "$src" > "$build/$name.got" 2> "$build/$name.err" ;;
        login_env) env -u USER -u LOGNAME "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        # this system's data dirs set, as on the desktop (freemac 1.357)
        # the same test with the case-insensitive lookups turned off (freemac 1.371)
        case_paths_sensitive) FERRY_CASE_SENSITIVE=1 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        toolkit_env) XDG_DATA_DIRS=/usr/local/share:/usr/share "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        # a launcher's toolkit settings reach the program it runs (freemac 1.385)
        exec_toolkit_env) env -u GTK_PATH -u GDK_PIXBUF_MODULE_FILE -u FONTCONFIG_PATH XDG_DATA_DIRS=/usr/local/share:/usr/share \
            FERRY_TEST_FERRY="$top/ferry" "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        exit_threads|fork_exit_threads) timeout 30 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        # a home of its own, whose Library folders Ferry makes (freemac 1.386)
        appkit_hugin_calls)
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            HOME="$build/home_$name" XDG_CONFIG_HOME= XDG_DATA_HOME= XDG_CACHE_HOME= \
                "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        # an app's own folder under /Applications, in ~/Applications (freemac 1.391)
        cxx_home_apps)
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name/Applications/FerryHomeAppsTest"
            echo "kept beside the app" > "$build/home_$name/Applications/FerryHomeAppsTest/data.txt"
            HOME="$build/home_$name" "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err"
            echo "in home: $(ls "$build/home_$name/Applications/FerryHomeAppsTest/made" | tr '\n' ' ' | sed 's/ $//')" \
                >> "$build/$name.got"
            echo "in /Applications: $([ -e /Applications/FerryHomeAppsTest ] && echo there || echo nothing)" \
                >> "$build/$name.got" ;;
        foundation_system)
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            HOME="$build/home_$name" XDG_CONFIG_HOME= XDG_DATA_HOME= XDG_CACHE_HOME= \
                "$top/ferry" "$exe" -Mode fast > "$build/$name.got" 2> "$build/$name.err" ;;
        foundation_defaults_command)
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            HOME="$build/home_$name" XDG_CONFIG_HOME= LANG=fr_FR.UTF-8 LC_ALL= LC_MESSAGES= \
                "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        foundation_dates|foundation_calendar|foundation_numbers|foundation_iso8601|foundation_cflocale|\
        foundation_nibvalues)
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            HOME="$build/home_$name" XDG_CONFIG_HOME= TZ=Europe/Paris TZDIR= LANG=en_US.UTF-8 LC_ALL= LC_MESSAGES= \
                "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        electron_args)
            # an app bundle with an Electron framework, started with a file and with "--"
            app="$build/ElectronArgs.app"
            rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks/Electron Framework.framework"
            cp "$exe" "$app/Contents/MacOS/ElectronArgs"
            { "$top/ferry" "$app" /tmp/a.mp4 && echo "-" &&
                "$top/ferry" "$app" --inspect /tmp/b.mp4 -- --not-a-switch &&
                echo "-" && "$top/ferry" "$app" --disable-gpu &&
                # by its program's path, as the desktop starts it (1.408)
                echo "-" && "$top/ferry" "$app/Contents/MacOS/ElectronArgs" &&
                # a helper app inside it is left as it was
                mkdir -p "$app/Contents/Frameworks/Helper.app/Contents/MacOS" &&
                cp "$exe" "$app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper" &&
                echo "-" && "$top/ferry" "$app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper" --type=gpu; } \
                > "$build/$name.got" 2> "$build/$name.err" ;;
        launch_env)
            # an app whose Info.plist lists variables under LSEnvironment, started
            # with one of them set by hand and then without it
            app="$build/LaunchEnv.app"
            rm -rf "$app"; mkdir -p "$app/Contents/MacOS"
            cp "$exe" "$app/Contents/MacOS/LaunchEnv"
            cp "$here/launch/env.plist" "$app/Contents/Info.plist"
            { FERRY_TEST_KEPT="set by hand" "$top/ferry" "$app" && echo "-" &&
                env -u FERRY_TEST_KEPT "$top/ferry" "$app" | grep KEPT; } > "$build/$name.got" 2> "$build/$name.err" ;;
        launch_big_plist)
            # an Info.plist of 90 KB: document types first, then the program's
            # name and LSEnvironment; the bundle's other program comes first
            # in the folder by name
            app="$build/BigPlist.app"
            rm -rf "$app"; mkdir -p "$app/Contents/MacOS"
            cp "$exe" "$app/Contents/MacOS/soffice"
            cp "$exe" "$app/Contents/MacOS/aatool"
            { printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' '<plist version="1.0">' '<dict>' \
                  '<key>CFBundleDocumentTypes</key>' '<array>'
              i=0
              while [ "$i" -lt 600 ]; do
                  printf '<dict><key>CFBundleTypeName</key><string>Document type %d of an office suite</string>' "$i"
                  printf '<key>CFBundleTypeExtensions</key><array><string>ext%d</string></array></dict>\n' "$i"
                  i=$((i + 1))
              done
              printf '%s\n' '</array>' '<key>CFBundleExecutable</key>' '<string>soffice</string>' \
                  '<key>LSEnvironment</key>' '<dict>' '<key>FERRY_TEST_BIG_PLIST</key>' \
                  '<string>read to the end</string>' '</dict>' '</dict>' '</plist>'; } > "$app/Contents/Info.plist"
            env -u FERRY_TEST_BIG_PLIST "$top/ferry" "$app" > "$build/$name.got" 2> "$build/$name.err" ;;
        launch_launchctl)
            # launchctl run by its plain name, as Espanso runs it: a job loaded,
            # listed, set to start at login, then unloaded and turned off
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name/config"
            HOME="$build/home_$name" XDG_CONFIG_HOME="$build/home_$name/config" \
                FERRY_LAUNCHD_DIR="$build/home_$name/launchd" \
                "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        media_blas_noavx2)
            # the loops a PC without AVX2 and FMA runs
            FERRY_ACCELERATE_NO_AVX2=1 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        foundation_archive*) FERRY_TEST_DATA="$here/foundation" "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        foundation_loop_calls)
            # twice in one home: the key-value store the first run writes, the second reads
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            HOME="$build/home_$name" XDG_CONFIG_HOME= XDG_DATA_HOME= TMPDIR="$build/home_$name" \
                "$top/ferry" "$exe" first > "$build/$name.got" 2> "$build/$name.err" &&
                HOME="$build/home_$name" XDG_CONFIG_HOME= XDG_DATA_HOME= TMPDIR="$build/home_$name" \
                "$top/ferry" "$exe" second >> "$build/$name.got" 2>> "$build/$name.err" ;;
        foundation_urlcookies|foundation_urlcache)
            # twice in one home: what the first run keeps, the second finds
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            url_env "$top/ferry" "$exe" first > "$build/$name.got" 2> "$build/$name.err" &&
                url_env "$top/ferry" "$exe" second >> "$build/$name.got" 2>> "$build/$name.err" ;;
        foundation_fileaccess|foundation_fsrefs|foundation_more_names|foundation_fsevents|foundation_apps_more|\
        foundation_keycastr_calls|libsystem_kitty)
            # the trash and the test's files in a home of its own
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            HOME="$build/home_$name" XDG_CONFIG_HOME= XDG_DATA_HOME= TMPDIR="$build/home_$name" \
                "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        appkit_document_presenter|appkit_quicklook|appkit_apps_more|appkit_keycastr|appkit_textmate|\
        appkit_quicksilver|appkit_netnewswire|appkit_coteditor|appkit_vienna)
            # its files in a home of its own
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            HOME="$build/home_$name" XDG_CONFIG_HOME= XDG_DATA_HOME= TMPDIR="$build/home_$name" \
                env -u WAYLAND_DISPLAY -u DISPLAY "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        foundation_url*)
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            url_env "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        appkit_panes|appkit_tables|appkit_table_dragging|appkit_controls|appkit_binding_controls|appkit_array_controller|appkit_tree_controller|appkit_nib_controllers|appkit_binding_validation|appkit_pdfkit|appkit_heif|appkit_alttab_ui|appkit_qt_cocoa)
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            HOME="$build/home_$name" XDG_CONFIG_HOME= FERRY_TEST_DATA="$here/appkit" env -u WAYLAND_DISPLAY -u DISPLAY \
                "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        appkit_idle_redraw)
            # FERRY_PROFILE, sampling from the start for 0.4 seconds
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            HOME="$build/home_$name" XDG_CONFIG_HOME= FERRY_PROFILE="0,0.4,$build/home_$name/profile.txt" \
                env -u WAYLAND_DISPLAY -u DISPLAY "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        appkit_ibtool|appkit_ibtool_classes|appkit_newer_apps)
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            HOME="$build/home_$name" XDG_CONFIG_HOME= FERRY_TEST_DATA="$build/ibtool" env -u WAYLAND_DISPLAY -u DISPLAY \
                "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        appkit_polish)
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            HOME="$build/home_$name" XDG_CONFIG_HOME= FERRY_TEST_DATA="$build/polish" env -u WAYLAND_DISPLAY -u DISPLAY \
                "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        appkit_more_controls|appkit_avaudioplayer)
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            HOME="$build/home_$name" XDG_CONFIG_HOME= TMPDIR="$build/home_$name" FERRY_TEST_DATA="$here/appkit" \
                FERRY_SOUND_PLAYER="$here/appkit/fake_player.sh" FERRY_FAKE_PLAYER_LOG="$build/home_$name/player.log" \
                TZ=Europe/Paris LANG=en_US.UTF-8 env -u WAYLAND_DISPLAY -u DISPLAY -u FERRY_COLOR_ANSWER \
                "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        appkit_hidpi)
            XDG_RUNTIME_DIR="$xdg" WAYLAND_DISPLAY=ferry-hidpi DISPLAY= \
                "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        appkit_window*)
            XDG_RUNTIME_DIR="$xdg" WAYLAND_DISPLAY=ferry-test DISPLAY= \
                "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        appkit_avcapture_access)
            # a home of its own, asking with freemac's own freemac-allow-control (answering Allow)
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            env -u WAYLAND_DISPLAY -u DISPLAY HOME="$build/home_$name" XDG_CONFIG_HOME= TMPDIR="$build/home_$name" \
                FERRY_ACCESS_ASKER="$here/appkit/fake_asker.sh" "$top/ferry" "$exe" > "$build/$name.got" \
                2> "$build/$name.err" ;;
        appkit_avplayer)
            # movies played with no sound card: their sound goes nowhere
            env -u WAYLAND_DISPLAY -u DISPLAY FERRY_PLAYER_AUDIO=none FERRY_TEST_DATA="$here/appkit" \
                timeout 120 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        appkit_avcapture_camera)
            # Ferry's test camera, with a home of its own whose camera answer is set by the test
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            env -u WAYLAND_DISPLAY -u DISPLAY HOME="$build/home_$name" XDG_CONFIG_HOME= TMPDIR="$build/home_$name" \
                FERRY_CAMERA_TEST=1 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        appkit_bindings|appkit_archiver|appkit_kap_calls|display_companion|appkit_jogl_calls|appkit_java_menu)
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            env -u WAYLAND_DISPLAY -u DISPLAY HOME="$build/home_$name" XDG_CONFIG_HOME= TMPDIR="$build/home_$name" \
                "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        appkit_autosave)
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            env -u WAYLAND_DISPLAY -u DISPLAY -u FERRY_ALERT_ANSWER HOME="$build/home_$name" XDG_CONFIG_HOME= \
                XDG_DATA_HOME= TMPDIR="$build/home_$name" \
                "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        appkit_sharing)
            # email through the stand-in for xdg-email, in a home of its own
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            env -u WAYLAND_DISPLAY -u DISPLAY HOME="$build/home_$name" XDG_CONFIG_HOME= TMPDIR="$build/home_$name" \
                FERRY_SHARE_EMAIL="$here/appkit/fake_email.sh" "$top/ferry" "$exe" > "$build/$name.got" \
                2> "$build/$name.err" ;;
        foundation_netfs)
            # shares mounted by the stand-in for gio, which keeps them in a folder of its own
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name/gio"
            env -u WAYLAND_DISPLAY -u DISPLAY HOME="$build/home_$name" TMPDIR="$build/home_$name" \
                FERRY_NETFS_GIO="$here/foundation/fake_gio.sh" FERRY_FAKE_GIO_DIR="$build/home_$name/gio" \
                "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        eventkit)
            # the calendar and reminders files in a home of its own, and no display to ask on
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            env -u WAYLAND_DISPLAY -u DISPLAY HOME="$build/home_$name" XDG_CONFIG_HOME= XDG_DATA_HOME= \
                TZ=Europe/Paris TZDIR= LANG=en_US.UTF-8 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        appkit_appearance)
            # dark, then light, as Dials > Appearance would have it, in a home of its own
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            { echo "== dark"; HOME="$build/home_$name" XDG_CONFIG_HOME= FERRY_APPEARANCE=dark \
                  env -u WAYLAND_DISPLAY -u DISPLAY "$top/ferry" "$exe" &&
              echo "== light" && HOME="$build/home_$name" XDG_CONFIG_HOME= FERRY_APPEARANCE=light \
                  env -u WAYLAND_DISPLAY -u DISPLAY "$top/ferry" "$exe"; } > "$build/$name.got" 2> "$build/$name.err" ;;
        appkit_*) env -u WAYLAND_DISPLAY -u DISPLAY "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        security_keychain)
            # twice in one home: what the first run keeps, the second finds
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            HOME="$build/home_$name" XDG_DATA_HOME= "$top/ferry" "$exe" first > "$build/$name.got" 2> "$build/$name.err" &&
                HOME="$build/home_$name" XDG_DATA_HOME= "$top/ferry" "$exe" second >> "$build/$name.got" \
                    2>> "$build/$name.err" ;;
        security_older|security_javafx_calls)
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            HOME="$build/home_$name" XDG_DATA_HOME= "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        security_keepassxc_calls)
            # no smart card service: a pcsc-lite that isn't there
            FERRY_PCSC=/nonexistent/libpcsclite.so.1 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        security_code) FERRY_VERBOSE=1 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        foundation_streams)
            # an echo server of its own, and run.sh's TLS server with its certificate
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            url_env env FERRY_TEST_TLS_CERT="$build/tls.der" timeout 60 "$top/ferry" "$exe" > "$build/$name.got" \
                2> "$build/$name.err" ;;
        security_trust|security_securetransport|security_cdsa)
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            url_env env FERRY_TEST_TLS_CERT="$build/tls.der" "$top/ferry" "$exe" > "$build/$name.got" \
                2> "$build/$name.err" ;;
        twins) "$top/ferry" "$exe" < /dev/null > "$build/$name.got" 2>&1 ;;
        # Ferry's notes on what it lacks show on a terminal, or with verbose
        # output, as here (freemac 1.291: not otherwise, since apps show what
        # their helpers print)
        foundation_missing) FERRY_VERBOSE=1 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        libsystem_more|libsystem_apps)
            # its files, and their extended attributes, in a home of its own
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            TMPDIR="$build/home_$name" "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        # its files in a directory of its own; a hang is a failure
        libsystem_kqueue_vnode)
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            TMPDIR="$build/home_$name" timeout 60 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        atomics) "$top/ferry" "$exe" > "$build/$name.got" 2>&1 ;;
        # threads: a hang is a failure, not a stuck run
        tlv_*|cxx_thread_local) timeout 60 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        pthreads|dispatch_concurrent|foundation_threads|foundation_locks|cxx_threads|libsystem_sockets|libsystem_kqueue|libsystem_joplin|libsystem_beekeeper|\
        dispatch_sources|corefoundation_socket|foundation_netservice|foundation_lapce_calls)
            timeout 60 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        # Core Data (freemac 1.209, Ferry 0.35.0): stores in a home of the
        # test's own, no display, and threads, so a hang is a failure
        coredata_*)
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            HOME="$build/home_$name" TMPDIR="$build/home_$name" XDG_CONFIG_HOME= XDG_DATA_HOME= \
                env -u WAYLAND_DISPLAY -u DISPLAY timeout 60 "$top/ferry" "$exe" > "$build/$name.got" \
                2> "$build/$name.err" ;;
        # JavaScriptCore (freemac 1.222, Ferry 0.46.0): with this system's
        # JavaScriptCore, and as if it weren't installed
        javascriptcore_missing)
            FERRY_JAVASCRIPTCORE="$build/none/libjavascriptcoregtk-4.1.so.0" \
                timeout 60 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        javascriptcore_*) timeout 60 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        # Core Audio (freemac 1.234, Ferry 0.58.0): the null device, with
        # the samples it plays and records in files; as if libpulse weren't
        # installed; and run.sh's own PulseAudio
        coreaudio_missing)
            env -u FERRY_AUDIO FERRY_PULSE_LIBRARY="$build/none/libpulse.so.0" \
                timeout 60 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        coreaudio_auhal)
            FERRY_AUDIO=null FERRY_AUDIO_OUTPUT_FILE="$build/$name.played" FERRY_AUDIO_INPUT_FILE="$build/$name.heard" \
                timeout 60 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        coreaudio_pulse)
            env -u FERRY_AUDIO PULSE_SERVER="unix:$pulse_dir/native" HOME="$pulse_dir/home" XDG_RUNTIME_DIR="$pulse_dir" \
                FERRY_TEST_PACTL="$pulse_pactl" timeout 60 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        # MIDI synthesis (freemac 1.NEXT): as if FluidSynth weren't installed,
        # and with the FluidSynth and General MIDI SoundFont found below
        coreaudio_synth_missing)
            FERRY_AUDIO=null FERRY_FLUIDSYNTH_LIBRARY="$build/none/libfluidsynth.so.3" \
                timeout 60 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        coreaudio_synth)
            FERRY_AUDIO=null FERRY_FLUIDSYNTH_LIBRARY="$synth_library" FERRY_SOUNDFONT="$synth_bank" \
                timeout 60 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        # a home whose lib folder holds the library the program names under /opt/gone
        coreaudio_components)
            FERRY_AUDIO=null HOME="$build/components_libs/home" \
                timeout 60 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        openal_twin) ALSOFT_DRIVERS=null timeout 60 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        coreaudio_*) FERRY_AUDIO=null timeout 60 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        # WebKit (freemac 1.214, Ferry 0.40.0): two tests with no display
        # (one as if WebKitGTK weren't installed), and the others on the X
        # display of run.sh's own Xvfb; each in a home of its own
        webkit_linked|webkit_missing|webkit_tauri)
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            missing=; [ "$name" = webkit_missing ] && missing="$build/home_$name/none/libwebkit2gtk-4.1.so.0"
            env -u WAYLAND_DISPLAY -u DISPLAY HOME="$build/home_$name" TMPDIR="$build/home_$name" XDG_CONFIG_HOME= \
                XDG_CACHE_HOME= XDG_DATA_HOME= FERRY_WEBKITGTK="$missing" \
                timeout 60 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        webkit_*)
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"; chmod 700 "$build/home_$name"
            env -u WAYLAND_DISPLAY DISPLAY="$webkit_display" GDK_BACKEND=x11 NO_AT_BRIDGE=1 HOME="$build/home_$name" \
                TMPDIR="$build/home_$name" XDG_RUNTIME_DIR="$build/home_$name" XDG_CONFIG_HOME= XDG_CACHE_HOME= \
                XDG_DATA_HOME= timeout 120 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        # OpenGL and Core Video (freemac 1.235, Ferry 0.59.0): no display,
        # threads, so a hang is a failure; one as if OpenGL weren't installed
        opengl_missing)
            env -u WAYLAND_DISPLAY -u DISPLAY FERRY_EGL="$build/none/libEGL.so.1" \
                timeout 60 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        opengl_*|corevideo_*)
            env -u WAYLAND_DISPLAY -u DISPLAY timeout 60 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        # Metal turned off, as for a program that also draws with OpenGL
        media_frameworks) FERRY_METAL=0 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        # Metal on the graphics card (freemac 1.NEXT): the best Vulkan device
        # here, Mesa's software one included, and each kernel says where it ran
        metal_gpu_vulkan)
            rm -rf "$build/cache_$name"
            env -u WAYLAND_DISPLAY -u DISPLAY XDG_CACHE_HOME="$build/cache_$name" FERRY_METAL_GPU=any \
                FERRY_METAL_GPU_VERBOSE=1 timeout 120 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        # drawing on the card (freemac 1.NEXT, step G3): the program turns
        # FERRY_METAL_GPU on and off itself, and each pipeline says where it drew
        metal_gpudraw)
            rm -rf "$build/cache_$name"
            env -u WAYLAND_DISPLAY -u DISPLAY -u FERRY_METAL_GPU XDG_CACHE_HOME="$build/cache_$name" \
                FERRY_METAL_GPU_VERBOSE=1 timeout 300 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        # a precompiled library's shaders (step G2): the .metallib built
        # from tests/metal/air, the GPU turned on and off by the program
        metal_gpuair)
            rm -rf "$build/cache_$name"
            env -u WAYLAND_DISPLAY -u DISPLAY -u FERRY_METAL_GPU XDG_CACHE_HOME="$build/cache_$name" \
                FERRY_METAL_GPU_VERBOSE=1 timeout 300 "$top/ferry" "$exe" "$build/air.metallib" \
                > "$build/$name.got" 2> "$build/$name.err" ;;
        # Metal: no display, and a shader cache of its own
        metal_*)
            rm -rf "$build/cache_$name"
            env -u WAYLAND_DISPLAY -u DISPLAY XDG_CACHE_HOME="$build/cache_$name" \
                timeout 120 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        cxx_libstdcxx_loaded)
            # GNU libstdc++ already in the process, as this system's OpenGL brings it
            LD_PRELOAD="$(ldconfig -p | sed -n 's|.* => \(/.*libstdc++\.so\.6\)$|\1|p' | head -n 1)" \
                "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        qtwebengine_env)
            app="$build/QtWebApp.app"
            rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks/QtWebEngineCore.framework"
            cp "$exe" "$app/Contents/MacOS/QtWebApp"
            set -- env -u QTWEBENGINE_DISABLE_SANDBOX -u QTWEBENGINE_CHROMIUM_FLAGS "$top/ferry"
            # laid out flat as cx_Freeze lays out OpenShot, its program started by a shell script
            flat="$build/QtWebFlat.app"
            rm -rf "$flat"; mkdir -p "$flat/Contents/MacOS"
            cp "$exe" "$flat/Contents/MacOS/QtWebApp"; : > "$flat/Contents/MacOS/QtWebEngineProcess"
            printf '#!/bin/bash\ncd "$(dirname "$0")"\nexec ./QtWebApp "$@"\n' > "$flat/Contents/MacOS/launch"
            chmod +x "$flat/Contents/MacOS/launch"
            printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>CFBundleExecutable</key><string>launch</string></dict></plist>\n' \
                > "$flat/Contents/Info.plist"
            { "$@" "$app" "as the app" && "$@" "$app/Contents/MacOS/QtWebApp" "by its program" &&
                "$@" "$exe" "a program in no app" && "$@" "$flat" "flat, through a script"; } \
                > "$build/$name.got" 2> "$build/$name.err" ;;
        vmnet)
            # a stand-in for freemac-vmnet on a socket of its own; a hang is a failure
            rm -rf "$build/home_$name"; mkdir -p "$build/home_$name"
            sock="$build/home_$name/vmnet.sock"
            python3 "$here/vmnet/service.py" "$sock" > "$build/home_$name/service.log" 2>&1 &
            svc=$!
            for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do [ -S "$sock" ] && break; sleep 0.2; done
            FREEMAC_VMNET_SOCKET="$sock" timeout 60 "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err"
            status=$?
            kill "$svc" 2> /dev/null; wait "$svc" 2> /dev/null
            (exit $status) ;;
        libsystem_sdl)
            rm -rf "$build/home_libsystem_sdl"; mkdir -p "$build/home_libsystem_sdl"
            HOME="$build/home_libsystem_sdl" XDG_CONFIG_HOME= XDG_DATA_HOME= XDG_CACHE_HOME= \
                "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
        *) "$top/ferry" "$exe" > "$build/$name.got" 2> "$build/$name.err" ;;
    esac
    echo "exit=$?" >> "$build/$name.got"
    if diff -u "$expected" "$build/$name.got" > "$build/$name.diff"; then
        echo "ok   $name"; pass=$((pass + 1))
    else
        echo "FAIL $name"; sed 's/^/    /' "$build/$name.diff"; sed 's/^/    stderr: /' "$build/$name.err"
        fail=$((fail + 1))
    fi
}
for t in hello files errors memory signals system; do
    run_one "$t" "$here/$t.c" "$here/$t.out"
done
# A call Ferry doesn't have is left for the loader to find, as a Mac linker
# would with -undefined dynamic_lookup.
run_one unsupported "$here/unsupported.c" "$here/unsupported.out" -Wl,-undefined,dynamic_lookup
# The same programs linked with chained fixups, the newer Mach-O layout.
for t in hello files; do
    run_one "${t}_chained" "$here/$t.c" "$here/$t.out" -Wl,-fixup_chains
done
# The start-up format of Mac OS X 10.7 and earlier (LC_UNIXTHREAD).
run_one hello_unixthread "$here/unixthread.c" "$here/unixthread.out" -Wl,-headerpad,0x400
run_one twins "$here/twins.c" "$here/twins.out" -lz -lbz2 -licucore -lxml2
# Mac programs that write into stdout's buffer themselves, as the fmt library
# does; a program started without USER and LOGNAME; and threads that all call
# exit at once (UltiMaker Cura's CuraEngine, freemac 1.328)
run_one stdio_buffer "$here/stdio_buffer.c" "$here/stdio_buffer.out"
run_one stdio_funopen "$here/stdio_funopen.c" "$here/stdio_funopen.out"
run_one login_env "$here/login_env.c" "$here/login_env.out"
for k in 1 2 3; do
    run_one exit_threads "$here/exit_threads.c" "$here/exit_threads.out"
done
# exit in a child forked from a process with two threads (freemac 1.380)
run_one fork_exit_threads "$here/fork_exit_threads.c" "$here/fork_exit_threads.out"
run_one pthread_handle "$here/pthread_handle.c" "$here/pthread_handle.out"
# libffi closures, whose cif, function and user data sit where a Mac
# keeps them; and the GTK_PATH and GDK_PIXBUF_MODULE_FILE settings a
# program changes for itself (Gaphor, freemac 1.330)
run_one libffi_closures "$here/libffi_closures.c" "$here/libffi_closures.out"
run_one toolkit_env "$here/toolkit_env.c" "$here/toolkit_env.out"
run_one exec_toolkit_env "$here/exec_toolkit_env.c" "$here/exec_toolkit_env.out"
# The plumbing the nine apps' sources needed first (freemac 1.221, Ferry
# 0.45.0): the SDK's availability, target and BSD headers, zlib's and
# Mach-O's, and malloc zones, basename, extended attributes and scandir.
run_one libsystem_more "$here/libsystem_more.c" "$here/libsystem_more.out" -lz
# What DOSBox Staging, an SDL 2 app, needed (freemac 1.341): complex
# multiplication and division helpers, and ~/Library/Preferences.
run_one libsystem_sdl "$here/libsystem_sdl.c" "$here/libsystem_sdl.out"
# malloc zones as PartitionAlloc reorders them and vm_region_64, for
# Electron apps (freemac 1.265)
run_one libsystem_electron "$here/libsystem_electron.c" "$here/libsystem_electron.out"
# a refused connection's error kept until the program reads it, after kqueue
# or poll, as libuv asks when Joplin looks for a free port (freemac 1.355)
run_one libsystem_joplin "$here/libsystem_joplin.c" "$here/libsystem_joplin.out"
run_one libsystem_beekeeper "$here/libsystem_beekeeper.c" "$here/libsystem_beekeeper.out"
run_one qtwebengine_env "$here/qtwebengine_env.c" "$here/qtwebengine_env.out"
# a thread stopped and its registers read, dyld's record, the cheap clock and a
# 128 GB reservation, as JavaScriptCore in JavaFX's web view asks (freemac 1.NEXT, JabRef)
run_one libsystem_webkit "$here/libsystem_webkit.c" "$here/libsystem_webkit.out"
# .NET's and LuaJIT's unwinding (unw_getcontext and the rest) is served from
# LLVM's libunwind, which comes with this system's libc++ (packages libc++1
# and libc++abi1, which freemac and Ferry's package bring); without it these
# two tests are skipped rather than failed.
have_llvm_unwind() {
    { ldconfig -p 2> /dev/null || /sbin/ldconfig -p 2> /dev/null; } | grep -q 'libunwind\.so\.1 ' &&
        { ldconfig -p 2> /dev/null || /sbin/ldconfig -p 2> /dev/null; } | grep -q 'libc++\.so\.1 '
}
if have_llvm_unwind; then
    run_one libsystem_dotnet "$here/libsystem_dotnet.c" "$here/libsystem_dotnet.out"
else
    echo "skip libsystem_dotnet (needs LLVM's libunwind, from libc++1 and libc++abi1)"
fi
# linking from memory refused cleanly, universal tables, named pipes, err(3) and
# posix_spawn replacing the process, as Tcl and Python's launchers use them (freemac 1.NEXT, Thonny)
run_one libsystem_tk "$here/libsystem_tk.c" "$here/libsystem_tk.out"
# CFNetService under CFNetwork's Mac name: a service record, and a
# registration that reports there is no Bonjour responder (SuperCollider)
run_one foundation_netservices "$here/foundation/netservices.c" "$here/foundation/netservices.out" \
    -framework CoreFoundation -framework CFNetwork
# A program's own malloc zone, first, serves malloc itself (Firefox), but not PartitionAlloc (1.273).
run_one malloc_program_zone "$here/malloc_program_zone.c" "$here/malloc_program_zone.out"
run_one free_static "$here/free_static.c" "$here/free_static.out"
# Mach ports and messages in one process, with kevent's EVFILT_MACHPORT and
# dispatch's mach sources, which Chromium carries its messages on (1.265)
run_one mach_ports "$here/mach_ports.c" "$here/mach_ports.out"
# Mach messages between two processes: rendezvous, a moved receive right,
# a memory entry, a file port and a dead-name notification (1.266)
run_one mach_ipc "$here/mach_ipc.c" "$here/mach_ipc.out"
# Another process's task port and thread port, as Firefox uses its children's (1.273).
run_one mach_task "$here/mach_task.c" "$here/mach_task.out"
# Notices for ports shared between processes: no no-senders notice while
# another process holds a send right, one when it ends, from the kernel; the
# dead-name notice's reference; and a dead name sent in a message (1.345, Brave)
run_one mach_notices "$here/mach_notices.c" "$here/mach_notices.out"
# getmntinfo_r_np and _dirhelper, which Brave calls at start (1.345)
run_one libsystem_brave "$here/libsystem_brave.c" "$here/libsystem_brave.out"
# sysconf(_SC_IOV_MAX), posix2time, a program that ignores SIGCHLD (its own
# children reaped, a library's and system()'s still waited for) and OpenCL, for
# Wings 3D (1.346, system() 1.399)
run_one libsystem_wings "$here/libsystem_wings.c" "$here/libsystem_wings.out"
# libcompression's streams, each algorithm both ways in small pieces (freemac 1.399)
run_one compression_stream "$here/compression_stream.c" "$here/compression_stream.out" -lcompression
# (1.361) links from a directory's descriptor, lockf, ctermid_r and compiler helpers (Natron)
run_one libsystem_natron "$here/libsystem_natron.c" "$here/libsystem_natron.out"
# BLAS and LAPACK from Accelerate's vecLib, and sysconf's thread answers
# that an OpenMP runtime asks for, for Hugin's helper tools (1.386)
run_one libsystem_hugin "$here/libsystem_hugin.c" "$here/libsystem_hugin.out"
# Core Foundation heaps and tokenizers, the dynamic store, Security's
# identities and trust settings, vDSP and symlink paths, which Electron's
# Chromium calls at start (1.265)
run_one electron_args "$here/electron/args.c" "$here/electron/args.out"
# the variables an app's Info.plist lists under LSEnvironment (Espanso, 1.324)
run_one launch_env "$here/launch/env.c" "$here/launch/env.out"
# an app whose Info.plist is bigger than 64 KB runs the program it names
# (LibreOffice's is 74 KB; freemac 1.444)
run_one launch_big_plist "$here/launch/big_plist.c" "$here/launch/big_plist.out"
run_one launch_launchctl "$here/launch/launchctl.c" "$here/launch/launchctl.out"
# osascript (freemac 1.326, Ferry 0.144.0): Ferry's own AppleScript, run by
# a Mac program and by hand (launch/osascript_test.sh): the language,
# administrator privileges through pkexec, notifications, the clipboard, the
# volume, dialogs through freemac-script-dialog, and System Events'
# keystrokes against a stand-in Wayfire, once the user has allowed the app.
if command -v python3 > /dev/null 2>&1; then
    if "$top/sdk/ferry-cc" -O1 -o "$build/launch_osascript" "$here/launch/osascript.c" \
            2> "$build/launch_osascript.cc.log"; then
        sh "$here/launch/osascript_test.sh" "$top/ferry" "$build/launch_osascript" "$build/home_launch_osascript" \
            > "$build/launch_osascript.got" 2> "$build/launch_osascript.err"
        echo "exit=$?" >> "$build/launch_osascript.got"
        if diff -u "$here/launch/osascript.out" "$build/launch_osascript.got" > "$build/launch_osascript.diff"; then
            echo "ok   launch_osascript"; pass=$((pass + 1))
        else
            echo "FAIL launch_osascript"; sed 's/^/    /' "$build/launch_osascript.diff"
            sed 's/^/    stderr: /' "$build/launch_osascript.err"; fail=$((fail + 1))
        fi
    else
        echo "FAIL launch_osascript (did not compile)"; sed 's/^/    /' "$build/launch_osascript.cc.log"
        fail=$((fail + 1))
    fi
fi
run_one electron_calls "$here/electron/calls.m" "$here/electron/calls.out" -fobjc-arc -framework Foundation \
    -framework Security -framework Accelerate -framework SystemConfiguration
# fts, statfs, asl, os_log, O_SYMLINK and the wait macros, for Sparkle and
# the apps (1.223).
run_one libsystem_apps "$here/libsystem_apps.c" "$here/libsystem_apps.out"
run_one libsystem_dnssd "$here/libsystem_dnssd.c" "$here/libsystem_dnssd.out"
# XPC objects (freemac 1.319): dictionaries, arrays and their values, as
# QEMU builds them for vmnet and reads vmnet's answers.
run_one libsystem_xpc "$here/libsystem_xpc.c" "$here/libsystem_xpc.out" -fblocks
# vmnet (freemac 1.319), as UTM's QEMU uses it, against a stand-in for
# freemac's network service for virtual machines.
run_one vmnet "$here/vmnet/vmnet.c" "$here/vmnet/vmnet.out" -fblocks -framework vmnet
# Mach semaphores, pathconf, getpwuid_r, sigwait, statvfs and the rest of
# what VLC's core asks of libSystem (1.232).
run_one libsystem_vlc "$here/libsystem_vlc.c" "$here/libsystem_vlc.out"
# shm_open, the va_list _l printing calls and condition waits that don't
# wake early, for darktable (freemac darktable work)
run_one libsystem_darktable "$here/libsystem_darktable.c" "$here/libsystem_darktable.out"
# uuid(3), the older task_info flavors and vm_page_size, for OBS's libobs
run_one libsystem_obs "$here/libsystem_obs.c" "$here/libsystem_obs.out"
run_one atomics "$here/atomics.c" "$here/atomics.out"
# CoreGraphics' display calls in a program with no AppKit of its own (Kap's
# permissions helper, freemac 1.291): Ferry loads them for it
run_one display_companion "$here/display_companion.c" "$here/display_companion.out" \
    "$here/tools/coregraphics_display.tbd"
run_one chkstk "$here/chkstk.c" "$here/chkstk.out"
# The unwinder on a Mac program's own frames, as LuaJIT's errors walk them (Neovim)
if have_llvm_unwind; then
    run_one unwind_backtrace "$here/unwind_backtrace.c" "$here/unwind_backtrace.out"
else
    echo "skip unwind_backtrace (needs LLVM's libunwind, from libc++1 and libc++abi1)"
fi
run_one half "$here/half.c" "$here/half.out"
# mach_wait_until, posix_spawn, glob and fnmatch, for OBS and VLC, and
# backtrace three calls deep in Mac code (freemac 1.233).
run_one libsystem_media "$here/libsystem_media.c" "$here/libsystem_media.out"
run_one libsystem_backtrace "$here/libsystem_backtrace.c" "$here/libsystem_backtrace.out"
# a terminal's settings in a Mac's struct termios, on a pseudo-terminal (1.233)
run_one libsystem_termios "$here/libsystem_termios.c" "$here/libsystem_termios.out"
# what kitty and its Go helper ask of libSystem: main's argument lists, a
# Mac signal context, sigaltstack, the *at calls, XPC dates, /usr/bin/login
# and terminfo (freemac 1.269)
run_one libsystem_kitty "$here/libsystem_kitty.c" "$here/libsystem_kitty.out"
# a file's flags set back, as Eclipse does saving a file (freemac 1.NEXT, DBeaver)
run_one libsystem_eclipse "$here/libsystem_eclipse.c" "$here/libsystem_eclipse.out"
# a Mac program started through nice, nohup or env, as Shotcut starts its
# encoder (freemac 1.NEXT)
run_one libsystem_wrappers "$here/libsystem_wrappers.c" "$here/libsystem_wrappers.out"
# CommonCrypto (libSystem): digests, HMAC, PBKDF2 and random bytes, and AES
# through this system's OpenSSL, against published test vectors.
run_one commoncrypto_digests "$here/commoncrypto_digests.c" "$here/commoncrypto_digests.out"
run_one commoncrypto_cryptor "$here/commoncrypto_cryptor.c" "$here/commoncrypto_cryptor.out"
# Blocks from plain C, and the Objective-C runtime (M1).
run_one blocks "$here/blocks.c" "$here/blocks.out" -fblocks
# Grand Central Dispatch from plain C (M6).
run_one dispatch "$here/dispatch.c" "$here/dispatch.out" -fblocks
# Real threads: POSIX threads and their locks, and dispatch's queues on
# worker threads, with stress cases.
run_one pthreads "$here/pthreads.c" "$here/pthreads.out"
run_one dispatch_concurrent "$here/dispatch_concurrent.c" "$here/dispatch_concurrent.out" -fblocks
# read, write, signal and process sources on real descriptors, signals and a child
run_one dispatch_sources "$here/dispatch_sources.c" "$here/dispatch_sources.out" -fblocks
# dispatch data and dispatch I/O: channels on a file and dispatch_read on a pipe (QRandomAccessAsyncFile)
run_one dispatch_io "$here/dispatch_io.c" "$here/dispatch_io.out" -fblocks
# dispatch blocks: cancelled, waited for and followed by a notification (freemac 1.367, Clipy)
run_one dispatch_blocks "$here/dispatch_blocks.c" "$here/dispatch_blocks.out" -fblocks
# SQLite's uuid functions where the system's SQLite lacks them, and its snapshot calls (freemac 1.367, Clipy)
run_one sqlite_uuid "$here/sqlite_uuid.c" "$here/sqlite_uuid.out" -lsqlite3
run_one objc_basic "$here/objc_basic.m" "$here/objc_basic.out" -lobjc
run_one objc_arc "$here/objc_arc.m" "$here/objc_arc.out" -fobjc-arc -lobjc
run_one objc_unknown "$here/objc_unknown.m" "$here/objc_unknown.out" -lobjc
run_one objc_basic_chained "$here/objc_basic.m" "$here/objc_basic.out" -lobjc -Wl,-fixup_chains
run_one objc_arc_chained "$here/objc_arc.m" "$here/objc_arc.out" -fobjc-arc -lobjc -Wl,-fixup_chains
# Unoptimized code sends messages differently (no tail calls, more stack).
run_one objc_basic_O0 "$here/objc_basic.m" "$here/objc_basic.out" -O0 -lobjc
# "@import Foundation;" and the rest, with no -framework flags
run_one modules "$here/modules.m" "$here/modules.out" -fobjc-arc
if "$top/sdk/gen-modulemap.sh" "$top/sdk/include" | cmp -s - "$top/sdk/include/module.modulemap"; then
    echo "ok   module.modulemap matches its headers"; pass=$((pass + 1))
else
    echo "FAIL module.modulemap is out of date (run sdk/gen-modulemap.sh sdk/include > sdk/include/module.modulemap)"
    fail=$((fail + 1))
fi
# A program using a Mac library (dylib) of its own, found through @rpath,
# with both relocation formats.
for fmt in classic chained; do
    flags=; [ $fmt = chained ] && flags=-Wl,-fixup_chains
    mkdir -p "$build/lib_$fmt"
    if "$top/sdk/ferry-cc" -O1 -dynamiclib -install_name @rpath/libgreet.dylib $flags \
            -o "$build/lib_$fmt/libgreet.dylib" "$here/dylib/greet.m" -lobjc 2> "$build/greet_$fmt.cc.log"; then
        run_one "dylib_$fmt" "$here/dylib_main.m" "$here/dylib_main.out" -lobjc $flags \
            -L"$build/lib_$fmt" -lgreet -Wl,-rpath,@executable_path/lib_$fmt
    else
        echo "FAIL dylib_$fmt (library did not compile)"; sed 's/^/    /' "$build/greet_$fmt.cc.log"
        fail=$((fail + 1))
    fi
done
# The system's figures (sysctl, kinfo_proc, libproc, the Mach host and task
# calls, getattrlist), checked against uname, sysconf and stat.
run_one libsystem_sysctl "$here/libsystem_sysctl.c" "$here/libsystem_sysctl.out"
# BSD sockets with the Mac's structures, on 127.0.0.1, ::1 and Unix-domain
# sockets; where this system has no IPv6 loopback, the test says so instead.
sockets_out="$here/libsystem_sockets.out"
if ! grep -qs '^00000000000000000000000000000001 ' /proc/net/if_inet6; then
    sed 's/^ipv6 loopback: .*/ipv6 loopback: not available on this system/' "$sockets_out" \
        > "$build/libsystem_sockets.expected"
    sockets_out="$build/libsystem_sockets.expected"
fi
run_one libsystem_sockets "$here/libsystem_sockets.c" "$sockets_out"
# kqueue and kevent: descriptors, timers, signals, processes and user events.
run_one libsystem_kqueue "$here/libsystem_kqueue.c" "$here/libsystem_kqueue.out"
# Names that differ in case from the ones on disk, as on a Mac's disk:
# open, fopen, stat, access, realpath, opendir, openat and a new file.
run_one case_paths "$here/case_paths.c" "$here/case_paths.out"
run_one case_paths_sensitive "$here/case_paths.c" "$here/case_paths_sensitive.out"
# EVFILT_VNODE and O_EVTONLY, for file watchers such as Gas Mask's: a file's
# changes, through inotify, and dispatch vnode sources.
run_one libsystem_kqueue_vnode "$here/libsystem_kqueue_vnode.c" "$here/libsystem_kqueue_vnode.out" -fblocks
# dlopen, dlsym, dladdr and the _dyld calls: a library found through @rpath
# and a bundle opened RTLD_LOCAL, both built here.
mkdir -p "$build/dlfcn_lib"
if "$top/sdk/ferry-cc" -O1 -dynamiclib -install_name @rpath/libplug.dylib -o "$build/dlfcn_lib/libplug.dylib" \
        "$here/dlfcn/plug.c" 2> "$build/dlfcn_lib.cc.log" &&
    "$top/sdk/ferry-cc" -O1 -bundle -undefined dynamic_lookup -o "$build/dlfcn_lib/extra.bundle" \
        "$here/dlfcn/extra.c" 2>> "$build/dlfcn_lib.cc.log"; then
    mkdir -p "$build/dlfcn_lib/Extra.framework" && cp "$build/dlfcn_lib/extra.bundle" "$build/dlfcn_lib/Extra.framework/Extra"
    run_one libsystem_dlsym "$here/libsystem_dlsym.c" "$here/libsystem_dlsym.out" \
        -Wl,-rpath,@executable_path/dlfcn_lib
else
    echo "FAIL libsystem_dlsym (library or bundle did not compile)"; sed 's/^/    /' "$build/dlfcn_lib.cc.log"
    fail=$((fail + 1))
fi
# @available compiled the normal way, answered for macOS 14.7.
run_one libsystem_available "$here/libsystem_available.m" "$here/libsystem_available.out" -framework Foundation
# Waiting on an address the public way, as libc++'s atomic waits do in apps
# built with a recent Xcode (freemac 1.378, TeXstudio 4.9).
run_one libsystem_os_sync "$here/libsystem_os_sync.c" "$here/libsystem_os_sync.out"
# lsof at /usr/sbin, the Mac's device numbers and process names, user and
# group names, and a file's kind, for Sloth (freemac 1.379)
run_one libsystem_sloth "$here/libsystem_sloth.m" "$here/libsystem_sloth.out" -fobjc-arc -framework Cocoa
# Plug-in bundles through NSBundle and CFBundle: one naming its principal
# class, one not, and one whose program is missing.
plugins="$build/plugin_bundles"
rm -rf "$plugins" "$build/plugin_bundles.cc.log"; mkdir -p "$plugins"
plugins_ok=1
for b in Greeter Plain Broken Quiet; do
    mkdir -p "$plugins/$b.bundle/Contents/MacOS"
    principal=; [ $b = Greeter ] && principal='<key>NSPrincipalClass</key><string>Greeter</string>'
    exe=$b; [ $b = Broken ] && exe=Missing
    printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' '<plist version="1.0"><dict>' \
        "<key>CFBundleExecutable</key><string>$exe</string>" \
        "<key>CFBundleIdentifier</key><string>org.freemac.ferry.$(echo $b | tr A-Z a-z)</string>" \
        "<key>CFBundleName</key><string>$b</string>" \
        '<key>CFBundlePackageType</key><string>BNDL</string>' $principal '</dict></plist>' \
        > "$plugins/$b.bundle/Contents/Info.plist"
done
for b in Greeter Plain; do
    src="$here/dlfcn/$(echo $b | tr A-Z a-z).m"
    "$top/sdk/ferry-cc" -O1 -bundle -o "$plugins/$b.bundle/Contents/MacOS/$b" "$src" -framework Foundation \
        2>> "$build/plugin_bundles.cc.log" || plugins_ok=0
done
# Quiet is opened with dlopen, and then found by its identifier
"$top/sdk/ferry-cc" -O1 -bundle -o "$plugins/Quiet.bundle/Contents/MacOS/Quiet" "$here/dlfcn/quiet.c" \
    2>> "$build/plugin_bundles.cc.log" || plugins_ok=0
if [ $plugins_ok = 1 ]; then
    run_one libsystem_plugin "$here/libsystem_plugin.m" "$here/libsystem_plugin.out" -framework Foundation \
        -framework CoreFoundation
else
    echo "FAIL libsystem_plugin (a bundle did not compile)"; sed 's/^/    /' "$build/plugin_bundles.cc.log"
    fail=$((fail + 1))
fi
# A plugin host as VLC and OBS are (freemac 1.233, Ferry 0.57.0): a core
# library the program links, and a folder of plugins opened RTLD_LOCAL that
# all define the same entry point, called back on the core's threads; one
# with its own library through @loader_path, a bundle calling into the
# program, one whose library is gone and one without an entry point.
papp="$build/plugins_app"
rm -rf "$papp" "$build/plugins_app.cc.log"; mkdir -p "$papp/lib" "$papp/deps" "$papp/modules" "$papp/gone"
pcc() { "$top/sdk/ferry-cc" -O1 "$@" 2>> "$build/plugins_app.cc.log"; }
if pcc -dynamiclib -install_name @rpath/libplugcore.dylib -o "$papp/lib/libplugcore.dylib" "$here/plugins/core.c" &&
    pcc -dynamiclib -install_name @rpath/libplugdep.dylib -o "$papp/deps/libplugdep.dylib" "$here/plugins/dep.c" &&
    pcc -dynamiclib -install_name @rpath/libgone.dylib -o "$papp/gone/libgone.dylib" "$here/plugins/broken.c" &&
    pcc -dynamiclib -o "$papp/modules/alpha.dylib" "$here/plugins/plugin_a.c" -L"$papp/lib" -lplugcore &&
    pcc -dynamiclib -o "$papp/modules/beta.dylib" "$here/plugins/plugin_b.c" -L"$papp/lib" -lplugcore \
        -L"$papp/deps" -lplugdep -Wl,-rpath,@loader_path/../deps &&
    pcc -bundle -undefined dynamic_lookup -o "$papp/modules/gamma.so" "$here/plugins/plugin_c.c" &&
    pcc -dynamiclib -DWITH_GONE -o "$papp/modules/broken.dylib" "$here/plugins/broken.c" -L"$papp/gone" -lgone &&
    pcc -dynamiclib -o "$papp/modules/noentry.dylib" "$here/plugins/broken.c"; then
    rm -rf "$papp/gone"
    echo "not a plugin" > "$papp/modules/readme.txt"
    run_one plugins "$here/plugins/host.c" "$here/plugins/host.out" -L"$papp/lib" -lplugcore \
        -Wl,-rpath,@executable_path/plugins_app/lib
else
    echo "FAIL plugins (a library or plugin did not compile)"; sed 's/^/    /' "$build/plugins_app.cc.log"
    fail=$((fail + 1))
fi
# An @rpath library found through the run path of a library further up the
# chain that loaded it (freemac 1.351, Ferry 0.169.0): Flameshot's
# libbrotlidec needs libbrotlicommon and has no run path of its own; QtGui's
# names the folder both are in.
chain="$build/rpath_chain_libs"
rm -rf "$chain" "$build/rpath_chain.cc.log"; mkdir -p "$chain/top" "$chain/mid" "$chain/Frameworks"
ccc() { "$top/sdk/ferry-cc" -O1 "$@" 2>> "$build/rpath_chain.cc.log"; }
if ccc -dynamiclib -install_name @rpath/libleaf.dylib -o "$chain/Frameworks/libleaf.dylib" "$here/rpath_chain/leaf.c" &&
    ccc -dynamiclib -install_name @rpath/libmid.dylib -o "$chain/mid/libmid.dylib" "$here/rpath_chain/mid.c" \
        -L"$chain/Frameworks" -lleaf -Wl,-rpath,@loader_path/nowhere &&
    ccc -dynamiclib -install_name @rpath/libtop.dylib -o "$chain/top/libtop.dylib" "$here/rpath_chain/top.c" \
        -L"$chain/mid" -lmid -Wl,-rpath,@loader_path/../mid -Wl,-rpath,@loader_path/../Frameworks; then
    run_one rpath_chain "$here/rpath_chain/main.c" "$here/rpath_chain/main.out" -L"$chain/top" -ltop \
        -Wl,-rpath,@executable_path/rpath_chain_libs/top
else
    echo "FAIL rpath_chain (a library did not compile)"; sed 's/^/    /' "$build/rpath_chain.cc.log"
    fail=$((fail + 1))
fi
# An @rpath library no run path reaches, found beside a library loaded
# through @rpath or one folder above it (freemac 1.378, Ferry 0.194.0):
# OpenRocket's JOGL unpacks libnativewindow_awt to /tmp, and it links
# @rpath/libjawt.dylib, which sits above the runtime's lib/server/libjvm.
sib="$build/rpath_sibling_libs"
rm -rf "$sib" "$build/rpath_sibling.cc.log"; mkdir -p "$sib/jre/lib/server" "$sib/unpacked"
scc() { "$top/sdk/ferry-cc" -O1 "$@" 2>> "$build/rpath_sibling.cc.log"; }
if scc -dynamiclib -install_name @rpath/libvm_sib.dylib -o "$sib/jre/lib/server/libvm_sib.dylib" \
        "$here/rpath_sibling/vm.c" -Wl,-rpath,@loader_path/. -Wl,-rpath,@loader_path/.. &&
    scc -dynamiclib -install_name @rpath/libawt_sib.dylib -o "$sib/jre/lib/libawt_sib.dylib" "$here/rpath_sibling/awt.c" &&
    scc -dynamiclib -install_name libplug_sib.dylib -o "$sib/unpacked/libplug_sib.dylib" "$here/rpath_sibling/plugin.c" \
        -L"$sib/jre/lib" -lawt_sib; then
    run_one rpath_sibling "$here/rpath_sibling/main.c" "$here/rpath_sibling/main.out" -L"$sib/jre/lib/server" -lvm_sib \
        -Wl,-rpath,@executable_path/rpath_sibling_libs/jre/lib/server
else
    echo "FAIL rpath_sibling (a library did not compile)"; sed 's/^/    /' "$build/rpath_sibling.cc.log"
    fail=$((fail + 1))
fi
# FFmpeg's libraries and tools as Mac programs (freemac 1.233, Ferry
# 0.57.0), when FERRY_FFMPEG names a folder that ferry/apps/ffmpeg.sh made:
# its ffmpeg makes two short files from its own test sources, in codecs
# that decode the same everywhere, and a small player built here decodes
# them through the libraries on four threads. What it prints is kept for
# each release's libavcodec (decode-lavc60.out for 6.1, -lavc62 for 8.0).
ff_major=$(sed -n 's/^#define LIBAVCODEC_VERSION_MAJOR *//p' \
    "${FERRY_FFMPEG:-/nonexistent}/include/libavcodec/version_major.h" 2> /dev/null)
if [ -x "${FERRY_FFMPEG:-/nonexistent}/bin/ffmpeg" ] && [ -f "$here/ffmpeg/decode-lavc$ff_major.out" ]; then
    fm="$build/ffmpeg_media"; rm -rf "$fm"; mkdir -p "$fm"
    gen() { "$top/ferry" "$FERRY_FFMPEG/bin/ffmpeg" -nostdin -hide_banner -loglevel error -y -threads 1 \
                -f lavfi -i "$1" -f lavfi -i "$2" -t 2 -fflags +bitexact -flags:v +bitexact -flags:a +bitexact \
                $3 "$fm/$4" 2>> "$build/ffmpeg_media.log"; }
    if gen testsrc=size=160x120:rate=25 sine=frequency=440:sample_rate=44100 "-c:v ffv1 -c:a flac" a.mkv &&
        gen testsrc=size=176x144:rate=25 sine=frequency=330:sample_rate=48000 "-c:v mpeg4 -q:v 3 -c:a pcm_s16le -ac 2" b.mov; then
        if "$top/sdk/ferry-cc" -O1 -o "$build/ffmpeg_decode" "$here/ffmpeg/decode.c" -I"$FERRY_FFMPEG/include" \
                -L"$FERRY_FFMPEG/lib" -lavformat -lavcodec -lswscale -lswresample -lavutil \
                -Wl,-rpath,"$FERRY_FFMPEG/lib" 2> "$build/ffmpeg_decode.cc.log"; then
            "$top/ferry" "$build/ffmpeg_decode" "$fm/a.mkv" "$fm/b.mov" > "$build/ffmpeg_decode.got" 2> "$build/ffmpeg_decode.err"
            echo "exit=$?" >> "$build/ffmpeg_decode.got"
            if diff -u "$here/ffmpeg/decode-lavc$ff_major.out" "$build/ffmpeg_decode.got" > "$build/ffmpeg_decode.diff"; then
                echo "ok   ffmpeg_decode"; pass=$((pass + 1))
            else
                echo "FAIL ffmpeg_decode"; sed 's/^/    /' "$build/ffmpeg_decode.diff"
                sed 's/^/    stderr: /' "$build/ffmpeg_decode.err"; fail=$((fail + 1))
            fi
        else
            echo "FAIL ffmpeg_decode (did not compile)"; sed 's/^/    /' "$build/ffmpeg_decode.cc.log"; fail=$((fail + 1))
        fi
    else
        echo "FAIL ffmpeg_decode (FFmpeg's ffmpeg couldn't make the test files)"; sed 's/^/    /' "$build/ffmpeg_media.log"
        fail=$((fail + 1))
    fi
else
    echo "skip ffmpeg_decode (set FERRY_FFMPEG to a folder made by apps/ffmpeg.sh, FFmpeg 6.1 or 8.0)"
fi
# Foundation (M2), Ferry's own, loaded as a Mac framework.
for t in strings collections system runloop runloop_observers exception; do
    run_one "foundation_$t" "$here/foundation/$t.m" "$here/foundation/$t.out" -framework Foundation
done
# CoreFoundation from plain C, linked under CoreFoundation's own Mac name.
run_one foundation_corefoundation "$here/foundation/corefoundation.c" "$here/foundation/corefoundation.out" \
    -framework CoreFoundation
# Run loop sources and CFSockets on 127.0.0.1, from plain C.
run_one corefoundation_socket "$here/foundation/cfsocket.c" "$here/foundation/cfsocket.out" -framework CoreFoundation
run_one foundation_constant_literals "$here/foundation/constant_literals.m" "$here/foundation/constant_literals.out" -framework Foundation
# dscacheutil as Gas Mask starts it (freemac 1.317): Ferry's stand-in
run_one foundation_dscacheutil "$here/foundation/dscacheutil.m" "$here/foundation/dscacheutil.out" -fobjc-arc -framework Foundation
# What ONLYOFFICE asks outside its windows (freemac 1.380): profiles and
# system_profiler, gcvt, /proc/self/exe, local info, font files, bitmap properties
run_one foundation_onlyoffice_calls "$here/foundation/onlyoffice_calls.m" "$here/foundation/onlyoffice_calls.out" \
    -fobjc-arc -framework AppKit -framework Foundation -framework CoreText
# The Mac's defaults command, as Gramps runs it (freemac 1.343): Ferry's own
run_one foundation_defaults_command "$here/foundation/defaults_command.m" "$here/foundation/defaults_command.out" \
    -fobjc-arc -framework Foundation
# What kitty's official download asks for before its window: the old dyld
# symbol calls, literal dictionaries and float numbers, HIToolbox's bundle
# and Menlo among the available fonts (freemac kitty work)
run_one foundation_kitty_calls "$here/foundation/kitty_calls.m" "$here/foundation/kitty_calls.out" -framework AppKit \
    -framework Foundation -framework CoreText -framework CoreGraphics
run_one foundation_arc "$here/foundation/arc.m" "$here/foundation/arc.out" -fobjc-arc -framework Foundation
run_one foundation_dispatch "$here/foundation/dispatch.m" "$here/foundation/dispatch.out" -fobjc-arc -framework Foundation
run_one foundation_framework_bundles "$here/foundation/framework_bundles.m" "$here/foundation/framework_bundles.out" -framework Foundation
# The macOS version, the same in the Mac's version file, uname, NSProcessInfo
# and Gestalt, through CoreServices and through Carbon.
run_one foundation_sysversion "$here/foundation/sysversion.m" "$here/foundation/sysversion.out" \
    -framework Foundation -framework CoreServices
run_one foundation_sysversion_carbon "$here/foundation/sysversion.m" "$here/foundation/sysversion.out" \
    -framework Foundation -framework Carbon
# A Mac's Fonts folders: this system's fonts, flat, by name (fonts.c).
run_one foundation_mac_fonts "$here/foundation/mac_fonts.m" "$here/foundation/mac_fonts.out" -framework Foundation
# Security: keychain items in a home of the test's own, kept between two
# runs, and the code-signing answers (said once with FERRY_VERBOSE).
run_one security_keychain "$here/security/keychain.m" "$here/security/keychain.out" -framework Foundation \
    -framework Security
# KeePassXC's calls (freemac 1.NEXT): Local Authentication with no Touch
# ID, kSecUseAuthenticationUIAllow, ptrace(PT_DENY_ATTACH) and PC/SC smart
# cards in the Mac's layout, with no smart card service.
run_one security_keepassxc_calls "$here/security/keepassxc_calls.m" "$here/security/keepassxc_calls.out" -fblocks \
    -framework Foundation -framework Security -framework LocalAuthentication -framework PCSC
# a deep copy of a property list, and passwords read and changed through an item, as JabRef does (freemac 1.NEXT)
run_one security_javafx_calls "$here/security/javafx_calls.m" "$here/security/javafx_calls.out" -fobjc-arc \
    -framework Foundation -framework Security
run_one security_code "$here/security/code.m" "$here/security/code.out" -framework Foundation -framework Security
# Another program's signature read and checked (freemac 1.289): one signed
# ad hoc by the linker, the same with a byte of its code changed, and one
# not signed
swork="$build/security_signature"; rm -rf "$swork"; mkdir -p "$swork"
printf 'int main(void) { return 0; }\n' > "$swork/t.c"
if "$top/sdk/ferry-cc" -O1 -o "$swork/signed" "$swork/t.c" -Wl,-adhoc_codesign 2> "$build/security_signature.cc.log" &&
    "$top/sdk/ferry-cc" -O1 -o "$swork/plain" "$swork/t.c" 2>> "$build/security_signature.cc.log" &&
    cp "$swork/signed" "$swork/damaged" && python3 "$here/security/damage.py" "$swork/damaged" &&
    "$top/sdk/ferry-cc" -O1 -fobjc-arc -o "$swork/check" "$here/security/signature.m" -framework Foundation \
        -framework Security 2>> "$build/security_signature.cc.log"; then
    "$top/ferry" "$swork/check" "$swork/signed" "$swork/damaged" "$swork/plain" > "$build/security_signature.got" \
        2> "$build/security_signature.err"
    echo "exit=$?" >> "$build/security_signature.got"
    if diff -u "$here/security/signature.out" "$build/security_signature.got" > "$build/security_signature.diff"; then
        echo "ok   security_signature"; pass=$((pass + 1))
    else
        echo "FAIL security_signature"; sed 's/^/    /' "$build/security_signature.diff"
        sed 's/^/    stderr: /' "$build/security_signature.err"; fail=$((fail + 1))
    fi
else
    echo "FAIL security_signature (did not compile)"; sed 's/^/    /' "$build/security_signature.cc.log"
    fail=$((fail + 1))
fi
# The older keychain calls Sequel Pro makes (freemac 1.226, Ferry 0.50.0):
# items from attribute lists, searches and access lists, in a home of its
# own.
run_one security_older "$here/security/older.m" "$here/security/older.out" -framework Foundation -framework Security
# the system's certificate authorities and a volume's free space, for OBS
run_one security_obs_calls "$here/security/obs_calls.m" "$here/security/obs_calls.out" -fobjc-arc \
    -framework Foundation -framework Security
# NSThread, cross-thread performs and run loops, and the locks and the
# runtime under real threads.
run_one foundation_threads "$here/foundation/threads.m" "$here/foundation/threads.out" -framework Foundation
run_one foundation_locks "$here/foundation/locks.m" "$here/foundation/locks.out" -framework Foundation
# Thread-local variables (__thread, _Thread_local): eight threads at once,
# the thunk's registers, the image's set-up functions, dispatch's workers
# and storage freed (with both relocation formats), in a library the
# program links and in one opened with dlopen, and with NSThread.
run_one tlv_threads "$here/tlv/threads.c" "$here/tlv/threads.out" -fblocks
run_one tlv_threads_chained "$here/tlv/threads.c" "$here/tlv/threads.out" -fblocks -Wl,-fixup_chains
mkdir -p "$build/tlv_lib" "$build/tlv_plug"
if "$top/sdk/ferry-cc" -O1 -dynamiclib -install_name @rpath/libtlvlib.dylib -o "$build/tlv_lib/libtlvlib.dylib" \
        "$here/tlv/lib.c" 2> "$build/tlv_lib.cc.log" &&
    "$top/sdk/ferry-cc" -O1 -dynamiclib -install_name @rpath/libtlvplug.dylib \
        -o "$build/tlv_plug/libtlvplug.dylib" "$here/tlv/plug.c" 2>> "$build/tlv_lib.cc.log"; then
    run_one tlv_dylib "$here/tlv/dylib_main.c" "$here/tlv/dylib_main.out" -L"$build/tlv_lib" -ltlvlib \
        -Wl,-rpath,@executable_path/tlv_lib
    run_one tlv_dlopen "$here/tlv/dlopen_main.c" "$here/tlv/dlopen_main.out" -Wl,-rpath,@executable_path/tlv_plug
else
    echo "FAIL tlv_dylib, tlv_dlopen (a library did not compile)"; sed 's/^/    /' "$build/tlv_lib.cc.log"
    fail=$((fail + 1))
fi
run_one tlv_objc "$here/tlv/objc.m" "$here/tlv/objc.out" -fobjc-arc -framework Foundation
# dyld interposing (freemac 1.441): a library whose __interpose table takes
# malloc's place, as mimalloc's does in Roblox, and the libSystem calls
# Roblox needed
mkdir -p "$build/interpose_lib"
if "$top/sdk/ferry-cc" -O1 -dynamiclib -install_name @rpath/libgreedy.dylib -o "$build/interpose_lib/libgreedy.dylib" \
        "$here/interpose/greedy.c" 2> "$build/interpose_lib.cc.log"; then
    run_one interpose_malloc "$here/interpose/main.c" "$here/interpose/main.out" -L"$build/interpose_lib" -lgreedy \
        -Wl,-rpath,@executable_path/interpose_lib
    run_one interpose_malloc_chained "$here/interpose/main.c" "$here/interpose/main.out" -L"$build/interpose_lib" \
        -lgreedy -Wl,-rpath,@executable_path/interpose_lib -Wl,-fixup_chains
else
    echo "FAIL interpose_malloc (the library did not compile)"; sed 's/^/    /' "$build/interpose_lib.cc.log"
    fail=$((fail + 1))
fi
run_one roblox_calls "$here/roblox_calls.c" "$here/roblox_calls.out"
# NSNetService and NSNetServiceBrowser without Bonjour: TXT records, and the failures a program hears.
run_one foundation_netservice "$here/foundation/netservice.m" "$here/foundation/netservice.out" -framework Foundation
# Exceptions a program catches (M7), unwound through frame-pointer and
# frameless functions, and through Foundation's frames.
run_one foundation_trycatch "$here/foundation/trycatch.m" "$here/foundation/trycatch.out" -fobjc-arc \
    -framework Foundation
run_one foundation_trycatch_frameless "$here/foundation/trycatch.m" "$here/foundation/trycatch.out" -O2 \
    -fomit-frame-pointer -fobjc-arc -framework Foundation
run_one foundation_trycatch_mrc "$here/foundation/trycatch.m" "$here/foundation/trycatch.out" -O0 \
    -framework Foundation -Wl,-fixup_chains
# C++ and Objective-C++ programs, linked with -lc++ as on a Mac and run on
# this system's LLVM libc++ (src/cxx.c): the library, exceptions (with a
# Mac library of the program's own throwing its own types), threads, and
# the two languages' exceptions and objects mixed. Building them needs
# libc++'s headers (libc++-dev) and running them its libraries (libc++1,
# libc++abi1); without them the tests are skipped.
if [ -s "$top/sdk/lib/libc++.tbd" ] &&
        echo '#include <vector>' | "$top/sdk/ferry-cc" -x c++ -E -o /dev/null - 2> /dev/null; then
    run_one cxx_basics "$here/cxx/basics.cpp" "$here/cxx/basics.out" -std=c++17 -lc++
    run_one cxx_big_frame "$here/cxx/big_frame.cpp" "$here/cxx/big_frame.out" -std=c++17 -lc++
    mkdir -p "$build/cxx_lib"
    if "$top/sdk/ferry-cc" -O1 -std=c++17 -dynamiclib -install_name @rpath/libshapes.dylib \
            -o "$build/cxx_lib/libshapes.dylib" "$here/cxx/shapes.cpp" -lc++ 2> "$build/cxx_lib.cc.log"; then
        run_one cxx_exceptions "$here/cxx/exceptions.cpp" "$here/cxx/exceptions.out" -std=c++17 \
            -L"$build/cxx_lib" -lshapes -Wl,-rpath,@executable_path/cxx_lib -lc++
    else
        echo "FAIL cxx_exceptions (library did not compile)"; sed 's/^/    /' "$build/cxx_lib.cc.log"
        fail=$((fail + 1))
    fi
    run_one cxx_threads "$here/cxx/threads.cpp" "$here/cxx/threads.out" -std=c++17 -lc++
    run_one cxx_home_apps "$here/cxx/home_apps.cpp" "$here/cxx/home_apps.out" -std=c++17 -lc++
    run_one cxx_libstdcxx_loaded "$here/cxx/libstdcxx_loaded.cpp" "$here/cxx/libstdcxx_loaded.out" -std=c++17 -lc++
    run_one cxx_thread_local "$here/cxx/thread_local.cpp" "$here/cxx/thread_local.out" -std=c++17 -lc++
    # (1.349) wide streams and character classes with the Mac's masks (Sioyek)
    run_one cxx_wide_locale "$here/cxx/wide_locale.cpp" "$here/cxx/wide_locale.out" -std=c++17 -lc++
    run_one cxx_narrow_locale "$here/cxx/narrow_locale.cpp" "$here/cxx/narrow_locale.out" -std=c++17 -lc++
    # (1.369) stream buffers of a program without symbol names, found through
    # their type_info (picotool, which Arduino IDE runs to make a .uf2 file)
    run_one cxx_unnamed_streambuf "$here/cxx/unnamed_streambuf.cpp" "$here/cxx/unnamed_streambuf.out" -std=c++17 \
        -fvisibility=hidden -fvisibility-inlines-hidden -Wl,-x -lc++
    # A library whose unwind table ends far past its code doesn't hide the
    # libraries above it from the unwinder (LibreOffice's libfbclient,
    # freemac 1.444): far_end.py makes libquirk such a library
    mkdir -p "$build/far_end_lib"
    if "$top/sdk/ferry-cc" -O1 -std=c++17 -dynamiclib -install_name @loader_path/libquirk.dylib \
            -o "$build/far_end_lib/libquirk.dylib" "$here/cxx/far_end_lib.cpp" -lc++ 2> "$build/far_end_lib.cc.log" &&
        python3 -I "$here/cxx/far_end.py" "$build/far_end_lib/libquirk.dylib" > /dev/null 2>> "$build/far_end_lib.cc.log" &&
        "$top/sdk/ferry-cc" -O1 -std=c++17 -dynamiclib -install_name @loader_path/libouter.dylib \
            -o "$build/far_end_lib/libouter.dylib" "$here/cxx/far_end_outer.cpp" -L"$build/far_end_lib" -lquirk -lc++ \
            2>> "$build/far_end_lib.cc.log"; then
        run_one cxx_far_end "$here/cxx/far_end.cpp" "$here/cxx/far_end.out" -std=c++17 -lc++
    else
        echo "FAIL cxx_far_end (its libraries did not build)"; sed 's/^/    /' "$build/far_end_lib.cc.log"
        fail=$((fail + 1))
    fi
    run_one objcxx_mixed "$here/cxx/objcxx_mixed.mm" "$here/cxx/objcxx_mixed.out" -std=c++17 -fobjc-arc \
        -framework Foundation -lc++
    run_one objcxx_cocoa "$here/cxx/objcxx_cocoa.mm" "$here/cxx/objcxx_cocoa.out" -std=c++17 \
        -framework Cocoa -lc++
    # Without this system's libc++, a C++ program stops and says what to install.
    FERRY_LIBCXX=/nonexistent/libc++.so.1 "$top/ferry" "$build/cxx_basics" > /dev/null 2> "$build/cxx_missing.err"
    status=$?
    if [ "$status" = 127 ] && grep -q "needs this system's libc++ and libc++abi (packages libc++1 and libc++abi1)" \
            "$build/cxx_missing.err"; then
        echo "ok   cxx_missing"; pass=$((pass + 1))
    else
        echo "FAIL cxx_missing (exit $status)"; sed 's/^/    stderr: /' "$build/cxx_missing.err"; fail=$((fail + 1))
    fi
    # A program without C++ never loads it.
    if FERRY_VERBOSE=1 "$top/ferry" "$build/objc_basic" 2>&1 > /dev/null | grep -q "libc++"; then
        echo "FAIL cxx_not_loaded (an Objective-C program loaded libc++)"; fail=$((fail + 1))
    else
        echo "ok   cxx_not_loaded"; pass=$((pass + 1))
    fi
else
    echo "skip cxx_basics, cxx_exceptions, cxx_threads, cxx_thread_local, objcxx_mixed (need LLVM's libc++: libc++-dev, libc++1, libc++abi1)"
fi
# Linked against a system framework Ferry doesn't have (only its .tbd exists).
run_one foundation_missing "$here/foundation/missing.m" "$here/foundation/missing.out" -framework Foundation \
    -F"$here/foundation" -framework Imaginary
run_one foundation_collections_chained "$here/foundation/collections.m" "$here/foundation/collections.out" \
    -framework Foundation -Wl,-fixup_chains
run_one foundation_attributed "$here/foundation/attributed.m" "$here/foundation/attributed.out" -framework Foundation
run_one foundation_kvo "$here/foundation/kvo.m" "$here/foundation/kvo.out" -framework Foundation
# Automatic notification through the hidden subclass, dependent keys, key
# paths, to-many changes and key-value coding's search (Ferry 0.17.0).
run_one foundation_kvo_auto "$here/foundation/kvo_auto.m" "$here/foundation/kvo_auto.out" -framework Foundation
# Set mutations, collection operators, removing an observer that isn't
# registered, and predicates (Ferry 0.18.0).
run_one foundation_kvc_collections "$here/foundation/kvc_collections.m" "$here/foundation/kvc_collections.out" \
    -fobjc-arc -fblocks -framework Foundation
# NSURLProtocol: registered and per-session classes loading a scheme of
# their own, failures, redirects and request properties (freemac 1.NEXT, BibDesk).
run_one foundation_nsurlprotocol "$here/foundation/url_protocol.m" "$here/foundation/url_protocol.out" \
    -fobjc-arc -fblocks -framework Foundation
# SearchKit: indexes in mutable data, ranked searches with AND, OR, NOT,
# wildcards and phrases, written out and opened again (freemac 1.NEXT, BibDesk).
run_one foundation_searchkit "$here/foundation/searchkit.m" "$here/foundation/searchkit.out" \
    -fobjc-arc -fblocks -framework Foundation -framework CoreServices
# NSInvocation, NSMethodSignature, NSProxy and forwarding, and undo through
# prepareWithInvocationTarget: (Ferry 0.14.0), also unoptimized and with
# chained fixups. The program ends on a message nothing implements.
run_one foundation_invocation "$here/foundation/invocation.m" "$here/foundation/invocation.out" -framework Foundation
run_one foundation_invocation_O0 "$here/foundation/invocation.m" "$here/foundation/invocation.out" -O0 \
    -framework Foundation -Wl,-fixup_chains
# JSON reading and writing, and dates: time zones, locales and date
# formatting (Ferry 0.14.0).
run_one foundation_json "$here/foundation/json.m" "$here/foundation/json.out" -framework Foundation
run_one foundation_json5 "$here/foundation/json5.m" "$here/foundation/json5.out" -framework Foundation
run_one foundation_dates "$here/foundation/dates.m" "$here/foundation/dates.out" -framework Foundation
# Calendars and date components, number and byte count formatters, ISO 8601
# dates, relative dates and date components formatters (Ferry 0.15.0).
run_one foundation_calendar "$here/foundation/calendar.m" "$here/foundation/calendar.out" -framework Foundation -fblocks
run_one foundation_numbers "$here/foundation/numbers.m" "$here/foundation/numbers.out" -framework Foundation
run_one foundation_iso8601 "$here/foundation/iso8601.m" "$here/foundation/iso8601.out" -framework Foundation
# Tasks and pipes, regular expressions (ICU), scanners, XML (libxml2: events and trees), operations, locks, caches, progress.
for t in task regex scanner xmlparser xmldocument operation cache; do
    run_one "foundation_$t" "$here/foundation/$t.m" "$here/foundation/$t.out" -fblocks -framework Foundation
done
# Keyed archives (M5), the format of nib files.
run_one foundation_archive "$here/foundation/archive.m" "$here/foundation/archive.out" -framework Foundation
# URL loading through this system's libcurl: NSURLSession, NSURLConnection and
# NSData's and NSString's ...ContentsOfURL:, against a small HTTP server
# started here on 127.0.0.1 (nothing goes past the loopback address).
if command -v python3 > /dev/null 2>&1; then
    rm -f "$build/http.port" "$build/tls.crt" "$build/tls.key"
    # with openssl, a certificate of its own for a TLS port too, which this system doesn't trust
    tls_files=
    if command -v openssl > /dev/null 2>&1 &&
        openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=127.0.0.1 -addext subjectAltName=IP:127.0.0.1 \
            -keyout "$build/tls.key" -out "$build/tls.crt" > "$build/openssl.log" 2>&1; then
        tls_files="$build/tls.crt $build/tls.key"
    fi
    python3 -I "$here/tools/http_server.py" "$build/http.port" $tls_files > "$build/http_server.log" 2>&1 &
    http_pid=$!
    for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do [ -s "$build/http.port" ] && break; sleep 0.25; done
    tls_port=
    read http_port closed_port tls_port < "$build/http.port"
    run_one foundation_urlsession "$here/foundation/urlsession.m" "$here/foundation/urlsession.out" -fobjc-arc \
        -framework Foundation
    run_one foundation_urlconnection "$here/foundation/urlconnection.m" "$here/foundation/urlconnection.out" \
        -framework Foundation
    # redirects, authentication, cookies and caching decided as a Mac does,
    # data: URLs and NSURLDownload (1.223), and a server's certificate as a challenge
    for t in urlredirects urlauth urlcookies urlcache urldata urldownload; do
        run_one "foundation_$t" "$here/foundation/$t.m" "$here/foundation/$t.out" -fobjc-arc -framework Foundation
    done
    if [ -n "$tls_port" ]; then
        run_one foundation_urltrust "$here/foundation/urltrust.m" "$here/foundation/urltrust.out" -fobjc-arc \
            -framework Foundation
        # the same certificate through Security's trust calls, and the challenge's server trust
        openssl x509 -in "$build/tls.crt" -outform DER -out "$build/tls.der"
        run_one security_trust "$here/security/trust.m" "$here/security/trust.out" -framework Foundation \
            -framework Security
        # the older CSSM certificate calls Chromium 91 makes (Kap, freemac 1.291)
        run_one security_cdsa "$here/security/cdsa.m" "$here/security/cdsa.out" -fobjc-arc -framework Foundation \
            -framework Security
        # Secure Transport over a program's own socket functions, blocking and not (freemac 1.NEXT, for Lapce)
        run_one security_securetransport "$here/security/securetransport.m" "$here/security/securetransport.out" \
            -framework Foundation -framework Security
        # NSStream and CFStream: memory, files, a bound pair, TCP to an echo server on 127.0.0.1,
        # and TLS to the test server (CFNetwork's names, linked under CFNetwork's own Mac name)
        run_one foundation_streams "$here/foundation/streams.m" "$here/foundation/streams.out" -framework Foundation \
            -framework CFNetwork -framework Security
    else
        echo "skip foundation_urltrust, security_trust, security_cdsa, security_securetransport and foundation_streams (need openssl, to make the test server a certificate)"
    fi
    kill "$http_pid" 2> /dev/null; wait "$http_pid" 2> /dev/null
else
    echo "skip foundation_urlsession, foundation_urlconnection, foundation_streams and the other URL tests (need python3, for a test server)"
fi
# Core Graphics and Core Text (M3), drawn by this system's Cairo and Pango.
run_one graphics_geometry "$here/graphics/geometry.c" "$here/graphics/geometry.out" \
    -framework CoreGraphics -framework CoreFoundation
run_one graphics_drawing "$here/graphics/drawing.c" "$here/graphics/drawing.out" -framework CoreGraphics
# Core Graphics calls given no context do nothing (freemac 1.338, Mumble's Settings)
run_one graphics_null_context "$here/graphics/null_context.c" "$here/graphics/null_context.out" \
    -framework CoreGraphics
run_one graphics_text "$here/graphics/text.m" "$here/graphics/text.out" \
    -framework CoreText -framework CoreGraphics -framework Foundation
# Font descriptors, traits, names, tables and the family list, as Qt's font
# database uses them on a Mac (for OBS), and a font from data that isn't
# installed (Neovide).
run_one graphics_fontdesc "$here/graphics/fontdesc.m" "$here/graphics/fontdesc.out" -fobjc-arc \
    -framework CoreText -framework CoreGraphics -framework Foundation
# (1.277) a font from data added on one thread, found on another, as Flutter's icon font
run_one graphics_fontthread "$here/graphics/fontthread.m" "$here/graphics/fontthread.out" -fobjc-arc \
    -framework CoreText -framework CoreGraphics -framework Foundation
# (1.238) font descriptors, collections and font files, as VLC's subtitle text finds fonts
run_one graphics_fonts "$here/graphics/fonts.c" "$here/graphics/fonts.out" \
    -framework CoreText -framework CoreFoundation -framework CoreGraphics
# (1.362) each family's plain face first in the list of available fonts, as
# JavaFX picks a family's plain face (PDFsam)
run_one graphics_plain_face_first "$here/graphics/plain_face_first.c" "$here/graphics/plain_face_first.out" \
    -framework CoreText -framework CoreFoundation
# (1.270) glyphs drawn with advances from the text position, as Hex Fiend draws its bytes,
# and no stand-in font for control characters
run_one graphics_glyphadvances "$here/graphics/glyphadvances.c" "$here/graphics/glyphadvances.out" \
    -framework CoreText -framework CoreFoundation -framework CoreGraphics
# (1.342) the font calls Cairo's Quartz backend looks up, as FontForge's GTK draws its text
run_one graphics_cgfont_cairo "$here/graphics/cgfont_cairo.c" "$here/graphics/cgfont_cairo.out" \
    -framework CoreText -framework CoreFoundation -framework CoreGraphics
# The same, linked under ApplicationServices' Mac name, which CoreGraphics' file also serves.
run_one graphics_appservices "$here/graphics/geometry.c" "$here/graphics/geometry.out" \
    -framework ApplicationServices -framework CoreFoundation
run_one graphics_drawing_chained "$here/graphics/drawing.c" "$here/graphics/drawing.out" \
    -framework CoreGraphics -Wl,-fixup_chains
# Core Animation: layers drawn with Core Graphics, and animations stepped by
# the test clock.
run_one quartzcore_layers "$here/quartzcore/layers.m" "$here/quartzcore/layers.out" -fobjc-arc \
    -framework QuartzCore -framework Foundation -framework CoreGraphics
run_one quartzcore_layer_shadows "$here/quartzcore/layer_shadows.m" "$here/quartzcore/layer_shadows.out" -fobjc-arc \
    -framework QuartzCore -framework Foundation -framework CoreGraphics
run_one quartzcore_layer_masks "$here/quartzcore/layer_masks.m" "$here/quartzcore/layer_masks.out" -fobjc-arc \
    -framework QuartzCore -framework Foundation -framework CoreGraphics
run_one quartzcore_layer_contents_parts "$here/quartzcore/layer_contents_parts.m" "$here/quartzcore/layer_contents_parts.out" -fobjc-arc \
    -framework QuartzCore -framework Foundation -framework CoreGraphics
run_one quartzcore_layer_blend_modes "$here/quartzcore/layer_blend_modes.m" "$here/quartzcore/layer_blend_modes.out" -fobjc-arc \
    -framework QuartzCore -framework Foundation -framework CoreGraphics
run_one quartzcore_layer_host "$here/quartzcore/layer_host.m" "$here/quartzcore/layer_host.out" -fobjc-arc \
    -framework QuartzCore -framework Foundation -framework CoreGraphics
run_one quartzcore_animations "$here/quartzcore/animations.m" "$here/quartzcore/animations.out" -fobjc-arc -fblocks \
    -framework QuartzCore -framework Foundation -framework CoreGraphics
# AppKit (M4). First with no display, where windows are drawn off screen,
# linked through Cocoa and through AppKit itself.
run_one appkit_views "$here/appkit/views.m" "$here/appkit/views.out" -fblocks -framework Cocoa
run_one appkit_swapped_init "$here/appkit/swapped_init.m" "$here/appkit/swapped_init.out" -framework Cocoa
run_one appkit_hidden_redraw "$here/appkit/hidden_redraw.m" "$here/appkit/hidden_redraw.out" -framework Cocoa
run_one appkit_browser "$here/appkit/browser.m" "$here/appkit/browser.out" -framework Cocoa
run_one appkit_insertion_indicator "$here/appkit/insertion_indicator.m" "$here/appkit/insertion_indicator.out" -fblocks -framework Cocoa
run_one appkit_menu_badge "$here/appkit/menu_badge.m" "$here/appkit/menu_badge.out" -framework Cocoa
run_one appkit_help_manager "$here/appkit/help_manager.m" "$here/appkit/help_manager.out" -fblocks -framework Cocoa
run_one appkit_sharing "$here/appkit/sharing.m" "$here/appkit/sharing.out" -fblocks -framework Cocoa
run_one appkit_label_fit "$here/appkit/label_fit.m" "$here/appkit/label_fit.out" -framework Cocoa
run_one appkit_intrinsic_again "$here/appkit/intrinsic_again.m" "$here/appkit/intrinsic_again.out" -fobjc-arc -framework Cocoa
run_one appkit_textmate_find "$here/appkit/textmate_find.m" "$here/appkit/textmate_find.out" -fobjc-arc -framework Cocoa
run_one appkit_rich_label "$here/appkit/rich_label.m" "$here/appkit/rich_label.out" -fobjc-arc -framework Cocoa
run_one appkit_stack_wrap_label "$here/appkit/stack_wrap_label.m" "$here/appkit/stack_wrap_label.out" -fobjc-arc -framework Cocoa
# gravity areas: a holder with no size of its own takes the room left
# over, as in Stats's setup window (freemac 1.409)
run_one appkit_stack_gravity "$here/appkit/stack_gravity.m" "$here/appkit/stack_gravity.out" -fobjc-arc -framework Cocoa
run_one appkit_grid_tied_width "$here/appkit/grid_tied_width.m" "$here/appkit/grid_tied_width.out" -fobjc-arc -framework Cocoa
run_one appkit_two_line_title "$here/appkit/two_line_title.m" "$here/appkit/two_line_title.out" -fobjc-arc -framework Cocoa
run_one foundation_netfs "$here/foundation/netfs.m" "$here/foundation/netfs.out" -fblocks -framework Foundation -framework NetFS
run_one appkit_late_delegate "$here/appkit/late_delegate.m" "$here/appkit/late_delegate.out" -fobjc-arc -framework Cocoa
# Idle windows that drew themselves again (freemac 1.293, Hex Fiend): a
# table's pop-up cells; NSThread's call stack; FERRY_PROFILE
run_one appkit_idle_redraw "$here/appkit/idle_redraw.m" "$here/appkit/idle_redraw.out" -fobjc-arc -framework Cocoa
run_one appkit_partial_redraw "$here/appkit/partial_redraw.m" "$here/appkit/partial_redraw.out" -framework Cocoa
run_one appkit_loop_calls "$here/appkit/loop_calls.m" "$here/appkit/loop_calls.out" -framework Cocoa
run_one appkit_swift_cell_init "$here/appkit/swift_cell_init.m" "$here/appkit/swift_cell_init.out" -framework Cocoa
# A grid view as Interface Builder archives it, and the cells of controls
# from a nib, which a program sets through its outlets (freemac 1.306:
# MonitorControl's Settings).
run_one appkit_grid_ib_keys "$here/appkit/grid_ib_keys.m" "$here/appkit/grid_ib_keys.out" -fblocks -framework Cocoa
run_one appkit_nib_cell_outlets "$here/appkit/nib_cell_outlets.m" "$here/appkit/nib_cell_outlets.out" -fblocks \
    -framework Cocoa
# Nib Booleans, a string class's own storage, cell and header titles in
# their fonts, text storage words, a pop-up cell's own press and emptying a
# table's columns (freemac 1.307: Sequel Ace).
run_one appkit_sequel_ace_calls "$here/appkit/sequel_ace_calls.m" "$here/appkit/sequel_ace_calls.out" -fblocks \
    -framework Cocoa
run_one foundation_loop_calls "$here/foundation/loop_calls.m" "$here/foundation/loop_calls.out" -framework Foundation
run_one appkit_handbrake_calls "$here/appkit/handbrake_calls.m" "$here/appkit/handbrake_calls.out" -fblocks -framework Cocoa
# (1.238) no untitled document, and no error, at the launch of an app with
# no document class that uses the document controller for recents (VLC)
run_one appkit_viewer_launch "$here/appkit/viewer_launch.m" "$here/appkit/viewer_launch.out" -framework Cocoa
run_one appkit_toolbar_symbols "$here/appkit/toolbar_symbols.m" "$here/appkit/toolbar_symbols.out" -framework Cocoa
run_one appkit_qt_icon_names "$here/appkit/qt_icon_names.m" "$here/appkit/qt_icon_names.out" -framework Cocoa
# a panel that may not keep the app from quitting, and the images Sloth draws (freemac 1.379)
run_one appkit_sloth_ui "$here/appkit/sloth_ui.m" "$here/appkit/sloth_ui.out" -framework Cocoa
run_one appkit_views_appkit "$here/appkit/views.m" "$here/appkit/views.out" -fblocks \
    -framework AppKit -framework Foundation -framework CoreGraphics -framework CoreText
# Then on a real Wayland display: a headless Weston compositor, when installed.
if command -v weston > /dev/null 2>&1; then
    xdg="$build/xdg"
    rm -rf "$xdg"; mkdir -p "$xdg"; chmod 700 "$xdg"
    XDG_RUNTIME_DIR="$xdg" weston --backend=headless --socket=ferry-test > "$build/weston.log" 2>&1 &
    weston_pid=$!
    for i in 1 2 3 4 5 6 7 8 9 10; do [ -S "$xdg/ferry-test" ] && break; sleep 0.5; done
    run_one appkit_window "$here/appkit/window.m" "$here/appkit/window.out" -framework Cocoa
    # showing a window leaves the program's locale alone (GTK's start-up set it; Meld, 1.376)
    run_one appkit_window_locale "$here/appkit/window_locale.m" "$here/appkit/window_locale.out" -fobjc-arc -framework Cocoa
    # The app's icon for the dock (M7): an app bundle with an icon, on the display
    app="$build/IconApp.app"
    rm -rf "$app" "$build/home_icon"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$build/home_icon"
    cp "$here/appkit/NibApp.app/Contents/Resources/dot.png" "$app/Contents/Resources/"
    printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' '<plist version="1.0"><dict>' \
        '<key>CFBundleExecutable</key><string>IconApp</string>' \
        '<key>CFBundleIdentifier</key><string>org.freemac.ferry.iconapp</string>' \
        '<key>CFBundleName</key><string>Icon App</string>' \
        '<key>CFBundleIconFile</key><string>dot.png</string>' '</dict></plist>' > "$app/Contents/Info.plist"
    if "$top/sdk/ferry-cc" -O1 -fobjc-arc -o "$app/Contents/MacOS/IconApp" "$here/appkit/icon.m" -framework Cocoa \
            2> "$build/appkit_icon.cc.log"; then
        HOME="$build/home_icon" XDG_DATA_HOME= XDG_RUNTIME_DIR="$xdg" WAYLAND_DISPLAY=ferry-test DISPLAY= \
            "$top/ferry" "$app/Contents/MacOS/IconApp" > "$build/appkit_icon.got" 2> "$build/appkit_icon.err"
        echo "exit=$?" >> "$build/appkit_icon.got"
        if diff -u "$here/appkit/icon.out" "$build/appkit_icon.got" > "$build/appkit_icon.diff"; then
            echo "ok   appkit_icon"; pass=$((pass + 1))
        else
            echo "FAIL appkit_icon"; sed 's/^/    /' "$build/appkit_icon.diff"; sed 's/^/    stderr: /' "$build/appkit_icon.err"
            fail=$((fail + 1))
        fi
    else
        echo "FAIL appkit_icon (did not compile)"; sed 's/^/    /' "$build/appkit_icon.cc.log"
        fail=$((fail + 1))
    fi
    kill "$weston_pid" 2> /dev/null; wait "$weston_pid" 2> /dev/null
    # and a screen at scale 2 (M7)
    XDG_RUNTIME_DIR="$xdg" weston --backend=headless --socket=ferry-hidpi --scale=2 > "$build/weston-hidpi.log" 2>&1 &
    weston_pid=$!
    for i in 1 2 3 4 5 6 7 8 9 10; do [ -S "$xdg/ferry-hidpi" ] && break; sleep 0.5; done
    run_one appkit_hidpi "$here/appkit/hidpi.m" "$here/appkit/hidpi.out" -fobjc-arc -framework Cocoa
    kill "$weston_pid" 2> /dev/null; wait "$weston_pid" 2> /dev/null
else
    echo "skip appkit_window, appkit_icon, appkit_hidpi (need weston, for a test display)"
fi
# Cairo is loaded only by programs that draw, and GTK only by AppKit's
# (glibc's LD_DEBUG lists each library loaded).
if LD_DEBUG=libs "$top/ferry" "$build/foundation_strings" 2>&1 >/dev/null | grep -q "libcairo"; then
    echo "FAIL foundation_strings loads Cairo"; fail=$((fail + 1))
elif ! LD_DEBUG=libs "$top/ferry" "$build/graphics_drawing" 2>&1 >/dev/null | grep -q "libcairo"; then
    echo "FAIL graphics_drawing doesn't load Cairo"; fail=$((fail + 1))
elif LD_DEBUG=libs "$top/ferry" "$build/graphics_drawing" 2>&1 >/dev/null | grep -q "libgtk"; then
    echo "FAIL graphics_drawing loads GTK"; fail=$((fail + 1))
else
    echo "ok   Cairo loaded only when drawing, GTK only for AppKit"; pass=$((pass + 1))
fi
# libcurl only by programs that load URLs from the network.
if LD_DEBUG=libs "$top/ferry" "$build/foundation_strings" 2>&1 >/dev/null | grep -q "libcurl"; then
    echo "FAIL foundation_strings loads libcurl"; fail=$((fail + 1))
else
    echo "ok   libcurl loaded only when loading URLs"; pass=$((pass + 1))
fi
# OpenSSL only by programs that encrypt or check certificates: Ferry's own
# digests need none of it.
if LD_DEBUG=libs "$top/ferry" "$build/commoncrypto_digests" 2>&1 >/dev/null | grep -q "libcrypto"; then
    echo "FAIL commoncrypto_digests loads libcrypto"; fail=$((fail + 1))
elif ! LD_DEBUG=libs "$top/ferry" "$build/commoncrypto_cryptor" 2>&1 >/dev/null | grep -q "libcrypto"; then
    echo "FAIL commoncrypto_cryptor doesn't load libcrypto"; fail=$((fail + 1))
else
    echo "ok   libcrypto loaded only when encrypting"; pass=$((pass + 1))
fi
# A program inside a Mac app bundle: Info.plist, resources, localized strings.
app="$build/Hello.app"
rm -rf "$app"; cp -r "$here/foundation/Hello.app" "$app"; mkdir -p "$app/Contents/MacOS"
if "$top/sdk/ferry-cc" -O1 -o "$app/Contents/MacOS/Hello" "$here/foundation/bundle.m" -framework Foundation \
        2> "$build/foundation_bundle.cc.log"; then
    rm -rf "$build/home_bundle"; mkdir -p "$build/home_bundle"
    for lang in C fr_FR.UTF-8; do
        HOME="$build/home_bundle" XDG_CONFIG_HOME= LANG=$lang LC_ALL= LC_MESSAGES= "$top/ferry" "$app/Contents/MacOS/Hello" \
            > "$build/foundation_bundle_$lang.got" 2> "$build/foundation_bundle.err"
        echo "exit=$?" >> "$build/foundation_bundle_$lang.got"
        expected="$here/foundation/bundle.out"; [ $lang = C ] || expected="$here/foundation/bundle_fr.out"
        if diff -u "$expected" "$build/foundation_bundle_$lang.got" > "$build/foundation_bundle.diff"; then
            echo "ok   foundation_bundle ($lang)"; pass=$((pass + 1))
        else
            echo "FAIL foundation_bundle ($lang)"; sed 's/^/    /' "$build/foundation_bundle.diff"
            sed 's/^/    stderr: /' "$build/foundation_bundle.err"; fail=$((fail + 1))
        fi
    done
else
    echo "FAIL foundation_bundle (did not compile)"; sed 's/^/    /' "$build/foundation_bundle.cc.log"
    fail=$((fail + 1))
fi
# Login items (freemac 1.219, Ferry 0.43.0): the program runs as an app
# with a login helper inside it, in a home of its own, and keeps its items
# as autostart entries under that home's ~/.config.
lhome="$build/home_loginitems"
rm -rf "$lhome"; mkdir -p "$lhome/Apps"
app="$lhome/Apps/LoginTest.app"
cp -r "$here/foundation/LoginTest.app" "$app"; mkdir -p "$app/Contents/MacOS"
if "$top/sdk/ferry-cc" -O1 -fobjc-arc -o "$app/Contents/MacOS/loginitems" "$here/foundation/loginitems.m" \
        -framework Foundation -framework CoreServices -framework ServiceManagement 2> "$build/foundation_loginitems.cc.log"
then
    rm -rf "$build/loginitems_run"; mkdir -m 700 "$build/loginitems_run"
    HOME="$lhome" XDG_CONFIG_HOME= XDG_RUNTIME_DIR="$build/loginitems_run" "$top/ferry" "$app/Contents/MacOS/loginitems" > "$build/foundation_loginitems.got" \
        2> "$build/foundation_loginitems.err"
    echo "exit=$?" >> "$build/foundation_loginitems.got"
    if diff -u "$here/foundation/loginitems.out" "$build/foundation_loginitems.got" > "$build/foundation_loginitems.diff"
    then
        echo "ok   foundation_loginitems"; pass=$((pass + 1))
    else
        echo "FAIL foundation_loginitems"; sed 's/^/    /' "$build/foundation_loginitems.diff"
        sed 's/^/    stderr: /' "$build/foundation_loginitems.err"; fail=$((fail + 1))
    fi
else
    echo "FAIL foundation_loginitems (did not compile)"; sed 's/^/    /' "$build/foundation_loginitems.cc.log"
    fail=$((fail + 1))
fi
# ditto as Sparkle runs it (freemac 1.289): Ferry's stand-in unpacking a
# zip from standard input, copying a folder, and refusing -c
dwork="$build/foundation_ditto"; rm -rf "$dwork"; mkdir -p "$dwork/w"
if python3 "$here/foundation/ditto_zip.py" "$dwork/good.zip" "$dwork/bad.zip" 2> "$build/foundation_ditto.cc.log" &&
    "$top/sdk/ferry-cc" -O1 -fobjc-arc -o "$dwork/ditto" "$here/foundation/ditto.m" -framework Foundation \
        2>> "$build/foundation_ditto.cc.log"; then
    timeout 60 "$top/ferry" "$dwork/ditto" "$dwork/good.zip" "$dwork/bad.zip" "$dwork/w" \
        > "$build/foundation_ditto.got" 2> "$build/foundation_ditto.err"
    echo "exit=$?" >> "$build/foundation_ditto.got"
    if diff -u "$here/foundation/ditto.out" "$build/foundation_ditto.got" > "$build/foundation_ditto.diff"; then
        echo "ok   foundation_ditto"; pass=$((pass + 1))
    else
        echo "FAIL foundation_ditto"; sed 's/^/    /' "$build/foundation_ditto.diff"
        sed 's/^/    stderr: /' "$build/foundation_ditto.err"; fail=$((fail + 1))
    fi
else
    echo "FAIL foundation_ditto (did not compile)"; sed 's/^/    /' "$build/foundation_ditto.cc.log"
    fail=$((fail + 1))
fi
# open as AltTab runs it (freemac 1.299): Ferry's stand-in starting a Mac
# app by name, by identifier and by path, with files and arguments
owork="$build/foundation_open"; rm -rf "$owork"; mkdir -p "$owork/home/Applications/Hello.app/Contents/MacOS"
printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' '<plist version="1.0"><dict>' \
    '<key>CFBundleExecutable</key><string>Hello</string>' \
    '<key>CFBundleIdentifier</key><string>org.freemac.test.hello</string>' '</dict></plist>' \
    > "$owork/home/Applications/Hello.app/Contents/Info.plist"
if "$top/sdk/ferry-cc" -O1 -o "$owork/home/Applications/Hello.app/Contents/MacOS/Hello" \
        "$here/foundation/open_hello.c" 2> "$build/foundation_open.cc.log" &&
    "$top/sdk/ferry-cc" -O1 -fobjc-arc -o "$owork/open" "$here/foundation/open.m" -framework Foundation \
        2>> "$build/foundation_open.cc.log"; then
    (cd "$owork/home" && timeout 60 "$top/ferry" "$owork/open" "$owork/home") \
        > "$build/foundation_open.got" 2> "$build/foundation_open.err"
    echo "exit=$?" >> "$build/foundation_open.got"
    if diff -u "$here/foundation/open.out" "$build/foundation_open.got" > "$build/foundation_open.diff"; then
        echo "ok   foundation_open"; pass=$((pass + 1))
    else
        echo "FAIL foundation_open"; sed 's/^/    /' "$build/foundation_open.diff"
        sed 's/^/    stderr: /' "$build/foundation_open.err"; fail=$((fail + 1))
    fi
else
    echo "FAIL foundation_open (did not compile)"; sed 's/^/    /' "$build/foundation_open.cc.log"
    fail=$((fail + 1))
fi
# An app's check of its own signature, from inside its bundle.
app="$build/SelfCheck.app"
rm -rf "$app"; mkdir -p "$app/Contents/MacOS"
printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' '<plist version="1.0"><dict>' \
    '<key>CFBundleExecutable</key><string>SelfCheck</string>' \
    '<key>CFBundleIdentifier</key><string>org.freemac.ferry.selfcheck</string>' '</dict></plist>' \
    > "$app/Contents/Info.plist"
if "$top/sdk/ferry-cc" -O1 -o "$app/Contents/MacOS/SelfCheck" "$here/security/selfcheck.m" -framework Foundation \
        -framework Security 2> "$build/security_selfcheck.cc.log"; then
    "$top/ferry" "$app/Contents/MacOS/SelfCheck" > "$build/security_selfcheck.got" 2> "$build/security_selfcheck.err"
    echo "exit=$?" >> "$build/security_selfcheck.got"
    if diff -u "$here/security/selfcheck.out" "$build/security_selfcheck.got" > "$build/security_selfcheck.diff"; then
        echo "ok   security_selfcheck"; pass=$((pass + 1))
    else
        echo "FAIL security_selfcheck"; sed 's/^/    /' "$build/security_selfcheck.diff"
        sed 's/^/    stderr: /' "$build/security_selfcheck.err"; fail=$((fail + 1))
    fi
else
    echo "FAIL security_selfcheck (did not compile)"; sed 's/^/    /' "$build/security_selfcheck.cc.log"
    fail=$((fail + 1))
fi
# Key paths, value transformers and bindings (M6).
run_one appkit_bindings "$here/appkit/bindings.m" "$here/appkit/bindings.out" -fobjc-arc -framework Cocoa
# An exception left uncaught in the event loop is reported, not fatal (M7).
run_one appkit_scrolling "$here/appkit/scrolling.m" "$here/appkit/scrolling.out" -fobjc-arc -framework Cocoa
# Split views and tab views, built in code and from a nib (after M7).
run_one appkit_panes "$here/appkit/panes.m" "$here/appkit/panes.out" -fobjc-arc -framework Cocoa
run_one appkit_tables "$here/appkit/tables.m" "$here/appkit/tables.out" -fobjc-arc -framework Cocoa
# a source list, as VLC's sidebar is: grey headings that open and close
# with Show and Hide (freemac 1.NEXT)
run_one appkit_sourcelist "$here/appkit/sourcelist.m" "$here/appkit/sourcelist.out" -fobjc-arc -framework Cocoa
# Dragging table rows and outline items within the app, and drops on them
# (freemac 1.220, Ferry 0.44.0).
run_one appkit_table_dragging "$here/appkit/table_dragging.m" "$here/appkit/table_dragging.out" -fobjc-arc \
    -framework Cocoa
# A document as a file presenter (freemac 1.220, Ferry 0.44.0).
run_one appkit_document_presenter "$here/appkit/document_presenter.m" "$here/appkit/document_presenter.out" \
    -fobjc-arc -fblocks -framework Cocoa
# Editing table and outline cells in place (Ferry 0.16.0).
run_one appkit_editing "$here/appkit/editing.m" "$here/appkit/editing.out" -fobjc-arc -framework Cocoa
# the responder held while it handles a key that takes it away (freemac 1.392, Sigil)
run_one appkit_held_responder "$here/appkit/held_responder.m" "$here/appkit/held_responder.out" -framework Cocoa
# Formatters on text fields, cells and edited table cells (Ferry 0.17.0).
run_one appkit_formatters "$here/appkit/formatters.m" "$here/appkit/formatters.out" -fobjc-arc -framework Cocoa
# PDFKit on Poppler: a document's pages, text, outline and notes, and PDFView (freemac 1.NEXT, Skim).
run_one appkit_pdfkit "$here/appkit/pdfkit.m" "$here/appkit/pdfkit.out" -fobjc-arc -fblocks \
    -framework Cocoa -framework PDFKit
# Bindings that follow and write back: controls, NSObjectController,
# NSUserDefaultsController and bindings loaded from a nib (Ferry 0.17.0).
run_one appkit_binding_controls "$here/appkit/binding_controls.m" "$here/appkit/binding_controls.out" -fobjc-arc \
    -framework Cocoa
# NSArrayController, and a table whose columns are bound to it (Ferry 0.18.0).
run_one appkit_array_controller "$here/appkit/array_controller.m" "$here/appkit/array_controller.out" -fobjc-arc \
    -framework Cocoa
# NSTreeController and NSTreeNode, an outline view bound to one, per-row
# editable and enabled column bindings, and NSDictionaryController (Ferry 0.19.0).
run_one appkit_tree_controller "$here/appkit/tree_controller.m" "$here/appkit/tree_controller.out" -fobjc-arc \
    -framework Cocoa
# Controllers loaded from a nib written with the keyed archiver, and
# bindings in view-based tables' and outlines' cell views (Ferry 0.20.0).
run_one appkit_nib_controllers "$here/appkit/nib_controllers.m" "$here/appkit/nib_controllers.out" -fobjc-arc \
    -framework Cocoa
# Validation through bindings, NSRaisesForNotApplicableKeys, conditionally
# set enabled and editable, and the array controller's content options
# (Ferry 0.20.0).
run_one appkit_binding_validation "$here/appkit/binding_validation.m" "$here/appkit/binding_validation.out" \
    -fobjc-arc -framework Cocoa
# NSDocument autosaving, in a home of its own (Ferry 0.16.0).
run_one appkit_autosave "$here/appkit/autosave.m" "$here/appkit/autosave.out" -fobjc-arc -framework Cocoa
# Pop-up buttons, segmented controls, search fields, stack views and
# toolbars, built in code and from a nib (1.161).
run_one appkit_controls "$here/appkit/controls.m" "$here/appkit/controls.out" -fobjc-arc -framework Cocoa
run_one appkit_qt_cocoa "$here/appkit/qt_cocoa.m" "$here/appkit/qt_cocoa.out" -fobjc-arc -framework Cocoa
# A view that types the way Zed's GPUI does: first responder though it
# declines, keys through interpretKeyEvents to insertText:replacementRange:.
run_one appkit_text_input_view "$here/appkit/text_input_view.m" "$here/appkit/text_input_view.out" -fobjc-arc \
    -framework Cocoa
# A nib that ferry-ibtool compiled from a xib, Ferry's own document in the
# format Interface Builder saves (1.223). What the tool says of an element
# it makes as a plain view goes to its log.
rm -rf "$build/ibtool"; mkdir -p "$build/ibtool"
if python3 -I "$top/sdk/ferry-ibtool" --compile "$build/ibtool/IBTool.nib" "$here/appkit/ibtool.xib" \
        2> "$build/ibtool/ibtool.log" && grep -q "<browser> is made as a plain NSBrowser" "$build/ibtool/ibtool.log"; then
    run_one appkit_ibtool "$here/appkit/ibtool.m" "$here/appkit/ibtool.out" -fobjc-arc -framework Cocoa
else
    echo "FAIL appkit_ibtool (ferry-ibtool)"; sed 's/^/    /' "$build/ibtool/ibtool.log"; fail=$((fail + 1))
fi
# The classes the seven apps' xibs use that the tool used to make as plain
# views, each made as its own class with its settings (1.229): the tool
# says nothing of any of them.
if python3 -I "$top/sdk/ferry-ibtool" --compile "$build/ibtool/Classes.nib" "$here/appkit/ibtool_classes.xib" \
        2> "$build/ibtool/classes.log" && ! [ -s "$build/ibtool/classes.log" ]; then
    run_one appkit_ibtool_classes "$here/appkit/ibtool_classes.m" "$here/appkit/ibtool_classes.out" -fobjc-arc \
        -framework Cocoa -framework WebKit -framework Quartz
else
    echo "FAIL appkit_ibtool_classes (ferry-ibtool)"; sed 's/^/    /' "$build/ibtool/classes.log"; fail=$((fail + 1))
fi
# What MacPass's nibs and HNHUi need (freemac 1.225, Ferry 0.49.0): a window
# controller naming its nib by overriding -windowNibName, a table of the
# app's own class that its columns point back at, grid views from a nib and
# in code, Core Image, a text field cell's bezel, a content type's icon and a
# focused view's bitmap, and a nib from a xib in the older format, an archive
# of objects with their keys, which MASPreferences (in MacDown) ships. The
# nibs, compiled from Ferry's own xibs, sit next to the program, in its main
# bundle.
if python3 -I "$top/sdk/ferry-ibtool" --compile "$build/MacPassUI.nib" "$here/appkit/macpass_ui.xib" \
        2> "$build/macpass_ui.ibtool.log" &&
   python3 -I "$top/sdk/ferry-ibtool" --compile "$build/ArchiveFormat.nib" "$here/appkit/archive_format.xib" \
        2>> "$build/macpass_ui.ibtool.log"; then
    run_one appkit_macpass_ui "$here/appkit/macpass_ui.m" "$here/appkit/macpass_ui.out" -fobjc-arc -fblocks \
        -framework Cocoa -framework CoreImage -framework UniformTypeIdentifiers
else
    echo "FAIL appkit_macpass_ui (ferry-ibtool)"; sed 's/^/    /' "$build/macpass_ui.ibtool.log"; fail=$((fail + 1))
fi
# What Keka asks of Core Image and NSSound (freemac 1.285): colour
# filters made with keys and values, and a sound found by name
run_one appkit_keka_bits "$here/appkit/keka_bits.m" "$here/appkit/keka_bits.out" -fobjc-arc \
    -framework Cocoa -framework CoreImage
# A pixel's raw samples read and written in the rep's own layout, as
# Qt 5 reads colours (OpenShot, freemac 1.336)
run_one appkit_bitmap_pixels "$here/appkit/bitmap_pixels.m" "$here/appkit/bitmap_pixels.out" -fobjc-arc \
    -framework Cocoa
# What the seven apps' windows needed in freemac's polish round: windows
# sized by their content's constraints, stack and split views, buttons a
# Mac draws its own way, toolbar items, -update once after each event and
# a pattern background; a toolbar, constraints and progress indicators
# from a nib ferry-ibtool compiled from Ferry's own polish.xib; and an icon
# with only a JPEG 2000 picture, read by this system's OpenJPEG.
rm -rf "$build/polish"; mkdir -p "$build/polish"
cp "$here/appkit/polish-j2k.icns" "$build/polish/"
if python3 -I "$top/sdk/ferry-ibtool" --compile "$build/polish/Polish.nib" "$here/appkit/polish.xib" \
        2> "$build/polish/ibtool.log" && ! [ -s "$build/polish/ibtool.log" ]; then
    run_one appkit_polish "$here/appkit/polish.m" "$here/appkit/polish.out" -fobjc-arc -framework Cocoa
else
    echo "FAIL appkit_polish (ferry-ibtool)"; sed 's/^/    /' "$build/polish/ibtool.log"; fail=$((fail + 1))
fi
# HEIF pictures (freemac 1.299): AltTab's .heic pictures, read by libheif.
run_one appkit_heif "$here/appkit/heif.m" "$here/appkit/heif.out" -fobjc-arc -framework Cocoa
# Pictures through sequential and direct data providers and a data
# consumer (freemac 1.377): Qt's HEIF and JPEG 2000 image plugins.
run_one appkit_image_providers "$here/appkit/image_providers.m" "$here/appkit/image_providers.out" -fobjc-arc -framework Cocoa
# Proxy settings and printer queries Qt makes (freemac 1.377, Veusz).
run_one appkit_qt_system_calls "$here/appkit/qt_system_calls.m" "$here/appkit/qt_system_calls.out" -fobjc-arc -framework Cocoa \
    -framework SystemConfiguration
# What a Java runtime's own libraries ask of the system (freemac 1.378,
# OpenRocket): number symbols, calendars, file kinds, an alias, a socket.
rm -rf "$build/java_system_calls_files"
run_one appkit_java_system_calls "$here/appkit/java_system_calls.m" "$here/appkit/java_system_calls.out" -fobjc-arc \
    -framework Cocoa -framework CoreServices
# AltTab's switcher (freemac 1.299): a rounded box drawn with cap insets, an
# overlay scroller that shows only when needed, a clear panel.
run_one appkit_alttab_ui "$here/appkit/alttab_ui.m" "$here/appkit/alttab_ui.out" -fobjc-arc -framework Cocoa
run_one appkit_more_controls "$here/appkit/more_controls.m" "$here/appkit/more_controls.out" -fobjc-arc \
    -framework Cocoa
run_one appkit_avaudioplayer "$here/appkit/avaudioplayer.m" "$here/appkit/avaudioplayer.out" -fobjc-arc \
    -framework Cocoa -framework AVFoundation
# Microphone and camera access (freemac 1.241): the user's say, as OBS asks for it.
run_one appkit_avcapture_access "$here/appkit/avcapture_access.m" "$here/appkit/avcapture_access.out" -fobjc-arc \
    -framework Foundation -framework AVFoundation
# Cameras (freemac 1.257): Ferry's test camera read the way OBS's camera source reads one.
run_one appkit_avcapture_camera "$here/appkit/avcapture_camera.m" "$here/appkit/avcapture_camera.out" -fobjc-arc
# Movies (freemac 1.410): played through AVFoundation's player by GStreamer,
# as HandBrake's live preview plays its clip; skipped where GStreamer or the
# plugins for a WebM movie (VP8 pictures, Vorbis sound) aren't installed.
gst_need=
for plugin in coreelements playback app typefindfunctions matroska vpx vorbis videoconvertscale audioconvert volume; do
    found=
    for f in /usr/lib/*/gstreamer-1.0/libgst$plugin.so /usr/lib/gstreamer-1.0/libgst$plugin.so; do
        [ -e "$f" ] && found=1
    done
    [ -n "$found" ] || gst_need="$gst_need $plugin"
done
if [ -n "$gst_need" ]; then
    echo "skip appkit_avplayer (need GStreamer's$gst_need)"
else
    run_one appkit_avplayer "$here/appkit/avplayer.m" "$here/appkit/avplayer.out" -fobjc-arc -fblocks
fi
# Cameras and scanners as OpenToonz looks for them (freemac 1.391): ImageCaptureCore's
# browser and the TWAIN manager, with none to find.
run_one appkit_imagecapture "$here/appkit/imagecapture.m" "$here/appkit/imagecapture.out" -fobjc-arc \
    -framework Foundation -framework ImageCaptureCore -framework TWAIN
run_one appkit_carbon "$here/appkit/carbon.m" "$here/appkit/carbon.out" -fobjc-arc -framework Cocoa -framework Carbon \
    -framework SystemConfiguration
# What Flycut calls as it starts: the Process Manager for itself, remote
# notifications that fail, cell clicks, menu item views and search buttons.
run_one appkit_flycut_bits "$here/appkit/flycut_bits.m" "$here/appkit/flycut_bits.out" -fobjc-arc -framework Cocoa \
    -framework Carbon
# What ShiftIt, Spectacle and Sparkle call (1.223): Scripting Bridge, the
# Touch Bar, NSWorkspace's file operations, the Cocoa error codes and
# objc_msgSend with the old prototypes; without ARC, in a home of its own.
run_one appkit_apps_more "$here/appkit/apps_more.m" "$here/appkit/apps_more.out" -fblocks -framework Cocoa \
    -framework ScriptingBridge
# Keyboard layouts (freemac 1.221, Ferry 0.45.0): input sources and
# UCKeyTranslate with the English (US) layout, with no Strata to ask.
run_one appkit_keylayout "$here/appkit/keylayout.m" "$here/appkit/keylayout.out" -fobjc-arc -framework Cocoa \
    -framework Carbon
# NSArchiver and NSUnarchiver, and keyed archives' values without keys
# (freemac 1.221, Ferry 0.45.0).
run_one appkit_archiver "$here/appkit/archiver.m" "$here/appkit/archiver.out" -fobjc-arc -framework Cocoa
# AppKit names the nine apps use: modes, older names, modal sessions, focus
# rings, text storage edits, cell masks, field editors, menus, appearances
# (freemac 1.221, Ferry 0.45.0).
run_one appkit_more_names "$here/appkit/more_names.m" "$here/appkit/more_names.out" -fobjc-arc -framework Cocoa
run_one appkit_modal_mouse_up "$here/appkit/modal_mouse_up.m" "$here/appkit/modal_mouse_up.out" -fobjc-arc -framework Cocoa
run_one appkit_modal_popup "$here/appkit/modal_popup.m" "$here/appkit/modal_popup.out" -fobjc-arc -framework Cocoa
# a window given the appearance and colour it has draws nothing again, and one
# brought forward under a modal window stays under it (Blender, freemac 1.439)
run_one appkit_same_look "$here/appkit/same_look.m" "$here/appkit/same_look.out" -fobjc-arc -framework Cocoa
# a planar bitmap's planes in one block, the second filled from the first's
# end (Blender's one-bit cursors, freemac 1.439)
run_one appkit_planar_block "$here/appkit/planar_block.m" "$here/appkit/planar_block.out" -fobjc-arc -framework Cocoa
# a titled window on screen isn't moved up past the screen's top, and a sheet
# too big for its window is put on the screen (Wireshark's dialogs, freemac 1.440)
run_one appkit_title_on_screen "$here/appkit/title_on_screen.m" "$here/appkit/title_on_screen.out" -fobjc-arc -framework Cocoa
# a picture of a display, blank without the say to record the screen (freemac 1.338)
run_one appkit_display_image "$here/appkit/display_image.m" "$here/appkit/display_image.out" -fobjc-arc -framework Cocoa
# The older display-mode, image and symbol calls JOGL makes, for Processing (freemac 1.347)
run_one appkit_jogl_calls "$here/appkit/jogl_calls.m" "$here/appkit/jogl_calls.out" -fobjc-arc -framework Cocoa
run_one appkit_java_menu "$here/appkit/java_menu.m" "$here/appkit/java_menu.out" -fobjc-arc -framework Cocoa
# Qt's lists: a cell's click tracks its menu until it closes, keyless pop-up
# windows, a number read as a pointer (freemac 1.246, Ferry 0.69.0).
run_one appkit_qt_popups "$here/appkit/qt_popups.m" "$here/appkit/qt_popups.out" -fobjc-arc -framework Cocoa
# a window with its own header bar zooms when it asks (GTK 3, Meld; 1.376)
run_one appkit_gtk_zoom "$here/appkit/gtk_zoom.m" "$here/appkit/gtk_zoom.out" -fobjc-arc -framework Cocoa
# a window the user resizes keeps its top left corner, and the program gets
# an event after windowDidResize: (Inkscape laid out again only at the next
# click; freemac 1.443)
run_one appkit_user_resize "$here/appkit/user_resize.m" "$here/appkit/user_resize.out" -fobjc-arc -framework Cocoa
# Qt 5's event loop: a run inside a run is a loop of its own until its
# stop:, and method_setImplementation with no implementation changes
# nothing (Krita's New Image dialog never came up; freemac 1.445)
run_one appkit_nested_run "$here/appkit/nested_run.m" "$here/appkit/nested_run.out" -fobjc-arc -framework Cocoa
# "continuous" kept on the control, as nibs from Xcode 9 and later have it
# (freemac 1.447, VLC's position slider)
run_one appkit_control_continuous "$here/appkit/control_continuous.m" "$here/appkit/control_continuous.out" \
    -fobjc-arc -framework Cocoa
# the text document and the progress cursor Thunderbird and Firefox ask for
# (freemac 1.448)
run_one appkit_mozilla_calls "$here/appkit/mozilla_calls.m" "$here/appkit/mozilla_calls.out" -framework Cocoa \
    -framework Carbon
# what LibreOffice asks before its first window: a borderless box of one
# pixel is all its fill colour, every font's descriptor says it is enabled,
# a window's deviceDescription, a colour converted for a device (freemac 1.444)
run_one appkit_office_calls "$here/appkit/office_calls.m" "$here/appkit/office_calls.out" -fobjc-arc -framework Cocoa \
    -framework CoreText
# Auto Layout: constraints, anchors, the visual format and the solver
run_one appkit_constraints "$here/appkit/constraints.m" "$here/appkit/constraints.out" -fobjc-arc -framework Cocoa
run_one appkit_alignment_rects "$here/appkit/alignment_rects.m" "$here/appkit/alignment_rects.out" -fobjc-arc -framework Cocoa
# A settings window's panes laid out as MacDown's are: checkboxes and
# pop-ups lined up by their middles, a label held by its middle and its
# baseline, a titled box from a nib whose constraints measure from the box's
# top or from under its title, and panes told they appear and disappear
# (freemac 1.348, Ferry 0.166.0)
run_one appkit_settings_panes "$here/appkit/settings_panes.m" "$here/appkit/settings_panes.out" -fobjc-arc -framework Cocoa
# Undo in a text view: typing given to the document's undo manager, a run of
# it one step, Cut, redo, and the document edited until it is all undone
# (freemac 1.348, Ferry 0.166.0)
run_one appkit_text_undo "$here/appkit/text_undo.m" "$here/appkit/text_undo.out" -fobjc-arc -framework Cocoa
run_one appkit_equal_priority "$here/appkit/equal_priority.m" "$here/appkit/equal_priority.out" -fobjc-arc -framework Cocoa
run_one appkit_layout_bench "$here/appkit/layout_bench.m" "$here/appkit/layout_bench.out" -fobjc-arc -framework Cocoa
# a layout manager laying text out with no text view, as VLC wraps text
run_one appkit_layout_alone "$here/appkit/layout_alone.m" "$here/appkit/layout_alone.out" -fobjc-arc -framework Cocoa
# disclosure triangles and rounded disclosure buttons
run_one appkit_disclosure "$here/appkit/disclosure.m" "$here/appkit/disclosure.out" -fobjc-arc -framework Cocoa
# Gesture recognizers follow mouse presses (freemac 1.411): clicks, double
# clicks, presses and pans, a delegate's no, delaying the press, one an app writes.
run_one appkit_gestures "$here/appkit/gestures.m" "$here/appkit/gestures.out" -fobjc-arc -framework Cocoa
run_one appkit_hud_table "$here/appkit/hud_table.m" "$here/appkit/hud_table.out" -fobjc-arc -framework Cocoa
run_one appkit_error_rows "$here/appkit/error_rows.m" "$here/appkit/error_rows.out" -fobjc-arc -framework Cocoa
run_one appkit_sparkle_prompt "$here/appkit/sparkle_prompt.m" "$here/appkit/sparkle_prompt.out" -fobjc-arc -framework Cocoa
run_one appkit_videotoolbox_vlc "$here/appkit/videotoolbox_vlc.c" "$here/appkit/videotoolbox_vlc.out" -framework QuartzCore -framework VideoToolbox -framework CoreMedia -framework CoreFoundation
run_one appkit_set_frame "$here/appkit/set_frame.m" "$here/appkit/set_frame.out" -fobjc-arc -framework Cocoa
run_one appkit_control_sizes "$here/appkit/control_sizes.m" "$here/appkit/control_sizes.out" -fobjc-arc -framework Cocoa
# What Hammerspoon calls besides window management (freemac 1.274): gamma
# tables, display configuration and modes, NSHost, Foundation's extras, the
# paragraph style's extras, flattened paths, text markers, the desktop picture
run_one appkit_hammerspoon_calls "$here/appkit/hammerspoon_calls.m" "$here/appkit/hammerspoon_calls.out" -fobjc-arc \
    -framework Cocoa -framework ApplicationServices
# What Transmission asks for (freemac 1.275): symbols, standard images, a
# toolbar item's image on its button, NSNotificationQueue, full-width table
# cells and their tracking, secure coding, Time Machine's exclusions,
# getmntinfo, and menus taller than their window, with submenus
run_one appkit_transmission_calls "$here/appkit/transmission_calls.m" "$here/appkit/transmission_calls.out" \
    -fobjc-arc -framework Cocoa -framework CoreServices
# NSAccessibility: the names, the protocol's methods and the older API
run_one appkit_nsaccessibility "$here/appkit/nsaccessibility.m" "$here/appkit/nsaccessibility.out" -fobjc-arc \
    -framework Cocoa -framework ApplicationServices
# Quick Look's panel and view, thumbnails, and QCView, through Quartz
# (freemac 1.222, Ferry 0.46.0), in a home of the test's own
run_one appkit_quicklook "$here/appkit/quicklook.m" "$here/appkit/quicklook.out" -fobjc-arc -framework Cocoa \
    -framework Quartz
# NSRuleEditor's rows, criteria, buttons, predicate and binding, and
# NSTextView's selection by word (freemac 1.222, Ferry 0.46.0)
run_one appkit_rule_editor "$here/appkit/rule_editor.m" "$here/appkit/rule_editor.out" -fobjc-arc -framework Cocoa
run_one appkit_report "$here/appkit/report.m" "$here/appkit/report.out" -fobjc-arc -framework Cocoa
# Layer-backed and layer-hosting views, NSAnimationContext and animator
# proxies, on Core Animation's test clock.
run_one appkit_layers "$here/appkit/layers.m" "$here/appkit/layers.out" -fobjc-arc -fblocks -framework Cocoa \
    -framework QuartzCore
# Pasteboards, and cut, copy and paste in text fields (M7).
run_one appkit_pasteboard "$here/appkit/pasteboard.m" "$here/appkit/pasteboard.out" -fobjc-arc -framework Cocoa
# Open and Save panels, answered from FERRY_PANEL_ANSWER with no display (M7).
run_one appkit_panels "$here/appkit/panels.m" "$here/appkit/panels.out" -fobjc-arc -framework Cocoa
run_one appkit_panel_accessory "$here/appkit/panel_accessory.m" "$here/appkit/panel_accessory.out" -fobjc-arc -framework Cocoa
# Drag and drop into a window: the steps GTK's drop signals take (M7).
run_one appkit_dragging "$here/appkit/dragging.m" "$here/appkit/dragging.out" -fobjc-arc -framework Cocoa
# Menu bar items (after M7): read, opened and clicked over D-Bus as the
# desktop's menu bar does, on a private session bus.
if command -v dbus-run-session > /dev/null && command -v gdbus > /dev/null; then
    if "$top/sdk/ferry-cc" -O1 -fobjc-arc -o "$build/appkit_statusbar" "$here/appkit/statusbar.m" -framework Cocoa \
            2> "$build/appkit_statusbar.cc.log"; then
        env -u WAYLAND_DISPLAY -u DISPLAY -u DBUS_SESSION_BUS_ADDRESS timeout 60 dbus-run-session -- \
            sh "$here/appkit/statusbar.sh" "$top/ferry" "$build/appkit_statusbar" "$build/appkit_statusbar.log" \
            > "$build/appkit_statusbar.got" 2> "$build/appkit_statusbar.err"
        echo "exit=$?" >> "$build/appkit_statusbar.got"
        if diff -u "$here/appkit/statusbar.out" "$build/appkit_statusbar.got" > "$build/appkit_statusbar.diff"; then
            echo "ok   appkit_statusbar"; pass=$((pass + 1))
        else
            echo "FAIL appkit_statusbar"; sed 's/^/    /' "$build/appkit_statusbar.diff"
            sed 's/^/    stderr: /' "$build/appkit_statusbar.log.err"; fail=$((fail + 1))
        fi
    else
        echo "FAIL appkit_statusbar (did not compile)"; sed 's/^/    /' "$build/appkit_statusbar.cc.log"
        fail=$((fail + 1))
    fi
else
    echo "skip appkit_statusbar (needs dbus-run-session and gdbus)"
fi
# An app's asset catalogue (freemac 1.224, Ferry 0.48.0): make_assets.py
# makes one and compiles it with ferry-actool into AssetApp.app, which
# reads back its images, colours, data and app icon; ferry-actool says on
# stderr which kinds it left out
app="$build/AssetApp.app"
rm -rf "$app"; cp -r "$here/appkit/AssetApp.app" "$app"; mkdir -p "$app/Contents/MacOS"
if ! python3 -I "$here/appkit/make_assets.py" "$top/sdk/ferry-actool" "$build/assets_src" "$app" \
        2> "$build/appkit_assets.actool.log" || ! grep -q "Gear.symbolset: symbolset isn't compiled" "$build/appkit_assets.actool.log"; then
    echo "FAIL appkit_assets (ferry-actool)"; sed 's/^/    /' "$build/appkit_assets.actool.log"; fail=$((fail + 1))
elif "$top/sdk/ferry-cc" -O1 -fobjc-arc -o "$app/Contents/MacOS/AssetApp" "$here/appkit/assets.m" -framework Cocoa \
        2> "$build/appkit_assets.cc.log"; then
    env -u WAYLAND_DISPLAY -u DISPLAY "$top/ferry" "$app/Contents/MacOS/AssetApp" \
        > "$build/appkit_assets.got" 2> "$build/appkit_assets.err"
    echo "exit=$?" >> "$build/appkit_assets.got"
    if diff -u "$here/appkit/assets.out" "$build/appkit_assets.got" > "$build/appkit_assets.diff"; then
        echo "ok   appkit_assets"; pass=$((pass + 1))
    else
        echo "FAIL appkit_assets"; sed 's/^/    /' "$build/appkit_assets.diff"; sed 's/^/    stderr: /' "$build/appkit_assets.err"
        fail=$((fail + 1))
    fi
else
    echo "FAIL appkit_assets (did not compile)"; sed 's/^/    /' "$build/appkit_assets.cc.log"
    fail=$((fail + 1))
fi
# A compiled asset catalogue, as Mac apps carry it (freemac 1.285):
# make_car.py writes one with a picture in each way the reader takes them
# (as it is, rows run-length coded, bands of gzip), read back by
# appkit/AAssetCar.m and printed pixel by pixel
if python3 -I "$here/appkit/make_car.py" "$build/assetcar.car" 2> "$build/appkit_assetcar.py.log" &&
   "$top/sdk/ferry-cc" -O1 -I"$top/appkit" -o "$build/assetcar" "$here/appkit/assetcar.c" \
        -x objective-c "$top/appkit/AAssetCar.m" -lcompression 2> "$build/appkit_assetcar.cc.log"; then
    "$top/ferry" "$build/assetcar" "$build/assetcar.car" > "$build/appkit_assetcar.got" 2>&1
    echo "exit=$?" >> "$build/appkit_assetcar.got"
    if diff -u "$here/appkit/assetcar.out" "$build/appkit_assetcar.got" > "$build/appkit_assetcar.diff"; then
        echo "ok   appkit_assetcar"; pass=$((pass + 1))
    else
        echo "FAIL appkit_assetcar"; sed 's/^/    /' "$build/appkit_assetcar.diff"; fail=$((fail + 1))
    fi
else
    echo "FAIL appkit_assetcar (did not build)"; sed 's/^/    /' "$build/appkit_assetcar.py.log" "$build/appkit_assetcar.cc.log"
    fail=$((fail + 1))
fi
# and the same catalogue in an app's Resources, read by NSImage: its app
# icon's set is as big as its biggest picture at 2x (freemac 1.409)
name=appkit_asset_icon
rm -rf "$build/asset_icon.app"
mkdir -p "$build/asset_icon.app/Contents/Resources"
printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>org.freemac.test.asseticon</string></dict></plist>\n' \
    > "$build/asset_icon.app/Contents/Info.plist"
if cp "$build/assetcar.car" "$build/asset_icon.app/Contents/Resources/Assets.car" 2> "$build/$name.cc.log" &&
   "$top/sdk/ferry-cc" -O1 -fobjc-arc -o "$build/asset_icon" "$here/appkit/asset_icon.m" -framework AppKit \
        2>> "$build/$name.cc.log"; then
    env -u DISPLAY -u WAYLAND_DISPLAY "$top/ferry" "$build/asset_icon" "$build/asset_icon.app" > "$build/$name.got" 2> "$build/$name.err"
    echo "exit=$?" >> "$build/$name.got"
    if diff -u "$here/appkit/asset_icon.out" "$build/$name.got" > "$build/$name.diff"; then
        echo "ok   $name"; pass=$((pass + 1))
    else
        echo "FAIL $name"; sed 's/^/    /' "$build/$name.diff"; fail=$((fail + 1))
    fi
else
    echo "FAIL $name (did not build)"; sed 's/^/    /' "$build/$name.cc.log"; fail=$((fail + 1))
fi
# An app started from its main nib (M5), with no display. The nibs come
# from make_nibs.py; what Ferry says about the parts it can't use goes to
# stderr and is checked too.
app="$build/NibApp.app"
rm -rf "$app"; cp -r "$here/appkit/NibApp.app" "$app"; mkdir -p "$app/Contents/MacOS"
if "$top/sdk/ferry-cc" -O1 -fobjc-arc -o "$app/Contents/MacOS/NibApp" "$here/appkit/nib.m" -framework Cocoa \
        2> "$build/appkit_nib.cc.log"; then
    env -u WAYLAND_DISPLAY -u DISPLAY LANG=C LC_ALL= LC_MESSAGES= "$top/ferry" "$app/Contents/MacOS/NibApp" \
        > "$build/appkit_nib.got" 2> "$build/appkit_nib.err"
    echo "exit=$?" >> "$build/appkit_nib.got"
    if ! diff -u "$here/appkit/nib.out" "$build/appkit_nib.got" > "$build/appkit_nib.diff"; then
        echo "FAIL appkit_nib"; sed 's/^/    /' "$build/appkit_nib.diff"; sed 's/^/    stderr: /' "$build/appkit_nib.err"
        fail=$((fail + 1))
    elif ! grep -q "view class NoSuchView" "$build/appkit_nib.err" || ! grep -q '"noSuchOutlet"' "$build/appkit_nib.err"; then
        echo "FAIL appkit_nib (no warning for the missing class or outlet)"; sed 's/^/    stderr: /' "$build/appkit_nib.err"
        fail=$((fail + 1))
    else
        echo "ok   appkit_nib"; pass=$((pass + 1))
    fi
else
    echo "FAIL appkit_nib (did not compile)"; sed 's/^/    /' "$build/appkit_nib.cc.log"
    fail=$((fail + 1))
fi
# Window and view controllers loading their own nibs (M7), from a copy
# of NibApp.app.
app="$build/ControllerApp.app"
rm -rf "$app"; cp -r "$here/appkit/NibApp.app" "$app"; mkdir -p "$app/Contents/MacOS"
if "$top/sdk/ferry-cc" -O1 -fobjc-arc -o "$app/Contents/MacOS/NibApp" "$here/appkit/controllers.m" -framework Cocoa \
        2> "$build/appkit_controllers.cc.log"; then
    env -u WAYLAND_DISPLAY -u DISPLAY "$top/ferry" "$app/Contents/MacOS/NibApp" \
        > "$build/appkit_controllers.got" 2> "$build/appkit_controllers.err"
    echo "exit=$?" >> "$build/appkit_controllers.got"
    if diff -u "$here/appkit/controllers.out" "$build/appkit_controllers.got" > "$build/appkit_controllers.diff"; then
        echo "ok   appkit_controllers"; pass=$((pass + 1))
    else
        echo "FAIL appkit_controllers"; sed 's/^/    /' "$build/appkit_controllers.diff"
        sed 's/^/    stderr: /' "$build/appkit_controllers.err"
        fail=$((fail + 1))
    fi
else
    echo "FAIL appkit_controllers (did not compile)"; sed 's/^/    /' "$build/appkit_controllers.cc.log"
    fail=$((fail + 1))
fi
# Documents, alerts and the workspace (1.167): DocApp.app from make_nibs.py,
# with a note named on the command line, an isolated home and a stand-in
# "gio" first on the PATH that writes down what it was asked to open.
app="$build/DocApp.app"
home="$build/home_documents"
rm -rf "$app" "$home"; cp -r "$here/appkit/DocApp.app" "$app"; mkdir -p "$app/Contents/MacOS" "$home/work" "$home/bin"
printf '%s\n' '#!/bin/sh' 'echo "$*" >> "$HOME/gio.log"' > "$home/bin/gio"; chmod +x "$home/bin/gio"
printf 'launched text' > "$home/work/Launch.note"
if "$top/sdk/ferry-cc" -O1 -fobjc-arc -o "$app/Contents/MacOS/DocApp" "$here/appkit/documents.m" -framework Cocoa \
        2> "$build/appkit_documents.cc.log"; then
    (cd "$home/work" && env -u WAYLAND_DISPLAY -u DISPLAY -u FERRY_ALERT_ANSWER -u FERRY_PANEL_ANSWER HOME="$home" \
        XDG_CONFIG_HOME= XDG_DATA_HOME= TMPDIR="$home" PATH="$home/bin:$PATH" \
        "$top/ferry" "$app/Contents/MacOS/DocApp" Launch.note) > "$build/appkit_documents.got" \
        2> "$build/appkit_documents.err"
    echo "exit=$?" >> "$build/appkit_documents.got"
    if diff -u "$here/appkit/documents.out" "$build/appkit_documents.got" > "$build/appkit_documents.diff"; then
        echo "ok   appkit_documents"; pass=$((pass + 1))
    else
        echo "FAIL appkit_documents"; sed 's/^/    /' "$build/appkit_documents.diff"
        sed 's/^/    stderr: /' "$build/appkit_documents.err"
        fail=$((fail + 1))
    fi
else
    echo "FAIL appkit_documents (did not compile)"; sed 's/^/    /' "$build/appkit_documents.cc.log"
    fail=$((fail + 1))
fi
# Opening files in the copy that's already running (freemac 1.NEXT):
# OpenApp.app asks its own socket from another thread, as the desktop's
# freemac-mac-app would, and the socket is gone once it has quit.
app="$build/OpenApp.app"
home="$build/home_open_running"
# The runtime folder is a short one in /tmp, as a user's /run/user/N is: the
# socket's path has to fit in a socket address (about 107 bytes), and the
# build folder can be deep (GitHub's runner).
run=$(mktemp -d /tmp/ferry-or.XXXXXX)
rm -rf "$app" "$home"; cp -r "$here/appkit/OpenApp.app" "$app"; mkdir -p "$app/Contents/MacOS" "$home/work"
chmod 700 "$run"
for f in First Second Relative; do printf '%s' "$f" > "$home/work/$f.txt"; done
if "$top/sdk/ferry-cc" -O1 -fobjc-arc -o "$app/Contents/MacOS/OpenApp" "$here/appkit/open_running.m" -framework Cocoa \
        2> "$build/appkit_open_running.cc.log"; then
    (cd "$home/work" && env -u WAYLAND_DISPLAY -u DISPLAY HOME="$home" XDG_RUNTIME_DIR="$run" \
        "$top/ferry" "$app/Contents/MacOS/OpenApp") > "$build/appkit_open_running.got" \
        2> "$build/appkit_open_running.err"
    status=$?
    left=no; [ -e "$run/ferry/org.freemac.ferry.openapp.open" ] && left=yes
    rm -rf "$run"
    printf 'socket left behind: %s\nexit=%s\n' "$left" "$status" >> "$build/appkit_open_running.got"
    if diff -u "$here/appkit/open_running.out" "$build/appkit_open_running.got" > "$build/appkit_open_running.diff"; then
        echo "ok   appkit_open_running"; pass=$((pass + 1))
    else
        echo "FAIL appkit_open_running"; sed 's/^/    /' "$build/appkit_open_running.diff"
        sed 's/^/    stderr: /' "$build/appkit_open_running.err"
        fail=$((fail + 1))
    fi
else
    rm -rf "$run"
    echo "FAIL appkit_open_running (did not compile)"; sed 's/^/    /' "$build/appkit_open_running.cc.log"
    fail=$((fail + 1))
fi
# Files the desktop opens an app with come in an open request, as a Mac's
# Finder sends them, even to an app that tells AppKit its command line is
# its own, as Electron does (freemac 1.408): twice, the second time with a
# request meant for another process, which is left alone.
home="$build/home_open_request"
rm -rf "$home"; mkdir -p "$home/work"
for f in Model Texture Word; do printf x > "$home/work/$f.txt"; done
if "$top/sdk/ferry-cc" -O1 -fobjc-arc -o "$build/open_request" "$here/appkit/open_request.m" -framework Cocoa \
        2> "$build/appkit_open_request.cc.log"; then
    nl='
'
    (cd "$home/work" && env -u WAYLAND_DISPLAY -u DISPLAY -u FERRY_OPEN_FILES_PID HOME="$home" \
        FERRY_OPEN_FILES="$home/work/Model.txt$nl$home/work/Texture.txt" "$top/ferry" "$build/open_request" Word.txt
        echo "exit=$?"
        env -u WAYLAND_DISPLAY -u DISPLAY HOME="$home" FERRY_OPEN_FILES="$home/work/Model.txt" FERRY_OPEN_FILES_PID=1 \
            "$top/ferry" "$build/open_request"
        echo "exit=$?") > "$build/appkit_open_request.got" 2> "$build/appkit_open_request.err"
    if diff -u "$here/appkit/open_request.out" "$build/appkit_open_request.got" > "$build/appkit_open_request.diff"; then
        echo "ok   appkit_open_request"; pass=$((pass + 1))
    else
        echo "FAIL appkit_open_request"; sed 's/^/    /' "$build/appkit_open_request.diff"
        sed 's/^/    stderr: /' "$build/appkit_open_request.err"
        fail=$((fail + 1))
    fi
else
    echo "FAIL appkit_open_request (did not compile)"; sed 's/^/    /' "$build/appkit_open_request.cc.log"
    fail=$((fail + 1))
fi
# Images (M7), in an app bundle the test writes its image files into: it
# runs from there, so imageNamed: finds them. No image files are kept here.
app="$build/ImageApp.app"
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
if "$top/sdk/ferry-cc" -O1 -fobjc-arc -o "$app/Contents/MacOS/ImageApp" "$here/appkit/image.m" -framework Cocoa \
        -framework ImageIO 2> "$build/appkit_image.cc.log"; then
    env -u WAYLAND_DISPLAY -u DISPLAY "$top/ferry" "$app/Contents/MacOS/ImageApp" \
        > "$build/appkit_image.got" 2> "$build/appkit_image.err"
    echo "exit=$?" >> "$build/appkit_image.got"
    if diff -u "$here/appkit/image.out" "$build/appkit_image.got" > "$build/appkit_image.diff"; then
        echo "ok   appkit_image"; pass=$((pass + 1))
    else
        echo "FAIL appkit_image"; sed 's/^/    /' "$build/appkit_image.diff"; sed 's/^/    stderr: /' "$build/appkit_image.err"
        fail=$((fail + 1))
    fi
else
    echo "FAIL appkit_image (did not compile)"; sed 's/^/    /' "$build/appkit_image.cc.log"
    fail=$((fail + 1))
fi
# Ferry's Installer: a package made by make_pkg.py (two components, gzip/odc
# and pbzx/newc payloads, a member that climbs out, a link), described and
# installed into test folders; the same package cut short; and a program
# started by its app bundle's folder.
inst="$build/installer"
rm -rf "$inst"; mkdir -p "$inst"
if python3 "$here/tools/make_pkg.py" "$inst/tiny.pkg" && python3 "$here/tools/make_pkg.py" "$inst/fail.pkg" failing; then
    head -c 3000 "$inst/tiny.pkg" > "$inst/cut.pkg"
    (
        cd "$inst"
        "$top/ferry" tiny.pkg --info; echo "exit=$?"
        "$top/ferry" tiny.pkg --install --applications Apps --root root; echo "exit=$?"
        find Apps root | sort
        echo "link: $(readlink Apps/Tiny.app/Contents/Resources)"
        [ -e escaped.txt ] || [ -e ../escaped.txt ] && echo "a member climbed out"
        tail -1 root/usr/local/bin/tiny-tool
        # the tool's install scripts: what they were given, what they printed,
        # one that fails, and an install that leaves them out
        # a script that names /Applications reaches the folder the apps went
        # to where it can't write there; where it can (as root), that isn't
        # tried, and the line reads as it would
        if [ -w /Applications ]; then
            sed 's/^the app by its Mac path: $/the app by its Mac path: found/' root/usr/local/share/tiny/post.txt
        else
            cat root/usr/local/share/tiny/post.txt
        fi
        cat "install-logs/Tiny Test.log"
        [ -e climbed-out ] || [ -e ../climbed-out ] && echo "a script climbed out"
        { "$top/ferry" cut.pkg --install --applications Apps2 --root root2 2>&1; echo "exit=$?"; } | grep -v "%$"
        "$top/ferry" fail.pkg --install --applications Apps3 --root root3 > fail.log 2>&1; echo "exit=$?"
        sed "s|$PWD/||" fail.log
        "$top/ferry" tiny.pkg --install --applications Apps4 --root root4 --no-scripts | grep -c "scripts run"
        [ -e root4/usr/local/share/tiny/post.txt ] || echo "--no-scripts: none ran"
    ) > "$build/installer.got" 2> "$build/installer.err"
    mkdir -p "$build/Bundled.app/Contents/MacOS"
    cp "$build/hello" "$build/Bundled.app/Contents/MacOS/Bundled"
    FERRY_TEST_VALUE=tide "$top/ferry" "$build/Bundled.app" boat >> "$build/installer.got" 2>> "$build/installer.err"
    echo "exit=$?" >> "$build/installer.got"
    if diff -u "$here/installer.out" "$build/installer.got" > "$build/installer.diff"; then
        echo "ok   installer"; pass=$((pass + 1))
    else
        echo "FAIL installer"; sed 's/^/    /' "$build/installer.diff"; sed 's/^/    stderr: /' "$build/installer.err"
        fail=$((fail + 1))
    fi
else
    echo "FAIL installer (make_pkg.py failed)"; fail=$((fail + 1))
fi
# A disk image whose app links into its own Resources with "..", which 7-Zip
# leaves out, and a link that climbs out of the image, which stays out.
# 7-Zip (7z or 7zz, packages 7zip or p7zip-full) opens disk images; without
# it this test is skipped.
links="$build/installer_links"
if ! command -v 7z > /dev/null 2>&1 && ! command -v 7zz > /dev/null 2>&1; then
    echo "skip installer links (needs 7-Zip: 7zip or p7zip-full)"
else
    rm -rf "$links"; mkdir -p "$links/src/Links.app/Contents/MacOS/lib/P" "$links/src/Links.app/Contents/Resources" "$links/home"
    cp "$build/hello" "$links/src/Links.app/Contents/MacOS/Links"
    printf '<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleExecutable</key><string>Links</string></dict></plist>' \
        > "$links/src/Links.app/Contents/Info.plist"
    echo inside > "$links/src/Links.app/Contents/Resources/r.py"
    ln -s ../../../Resources/r.py "$links/src/Links.app/Contents/MacOS/lib/P/i.py"
    ln -s ../../../../../../etc/passwd "$links/src/Links.app/Contents/MacOS/out"
    # each copy keeps the time its original was last changed (freemac 1.447)
    touch -d '2021-03-04 05:06:07 UTC' "$links/src/Links.app/Contents/Resources/r.py" "$links/src/Links.app/Contents/Resources"
    (cd "$links/src" && tar cf ../Links.dmg Links.app)
    HOME="$links/home" XDG_CACHE_HOME= "$top/ferry" "$top/installer/Installer.app" --install --applications "$links/Apps" \
        "$links/Links.dmg" > /dev/null 2>&1
    if [ "$(cat "$links/Apps/Links.app/Contents/MacOS/lib/P/i.py" 2>/dev/null)" = inside ] &&
            [ ! -L "$links/Apps/Links.app/Contents/MacOS/out" ] &&
            [ "$(stat -c %Y "$links/Apps/Links.app/Contents/Resources/r.py" 2>/dev/null)" = 1614834367 ] &&
            [ "$(stat -c %Y "$links/Apps/Links.app/Contents/Resources" 2>/dev/null)" = 1614834367 ]; then
        echo "ok   installer links"; pass=$((pass + 1))
    else
        echo "FAIL installer links"; find "$links/Apps" -type l -printf '    %p -> %l\n'
        stat -c '    %y %n' "$links/Apps/Links.app/Contents/Resources" "$links/Apps/Links.app/Contents/Resources/r.py"
        fail=$((fail + 1))
    fi
fi
# An exception nobody catches ends the program with the Mac's message.
if grep -q "Terminating app due to uncaught exception 'NSRangeException'" "$build/foundation_exception.err" 2>/dev/null; then
    echo "ok   foundation_exception message"; pass=$((pass + 1))
else
    echo "FAIL foundation_exception message"; fail=$((fail + 1))
fi
if grep -q "raised NSInternalInconsistencyException (timer 2 went wrong) and didn't catch it" \
        "$build/appkit_report.err" 2>/dev/null; then
    echo "ok   appkit_report message"; pass=$((pass + 1))
else
    echo "FAIL appkit_report message"; sed 's/^/    stderr: /' "$build/appkit_report.err"; fail=$((fail + 1))
fi
# required constraints that can't all hold are reported once each
if [ "$(grep -c "can't satisfy every required constraint at once; leaving out .*width == 60" \
        "$build/appkit_constraints.err" 2>/dev/null)" = 1 ]; then
    echo "ok   appkit_constraints message"; pass=$((pass + 1))
else
    echo "FAIL appkit_constraints message"; sed 's/^/    stderr: /' "$build/appkit_constraints.err"; fail=$((fail + 1))
fi
# a composition that can't be run is said once
if [ "$(grep -c "running a Quartz Composer composition (QCView) isn't supported yet" \
        "$build/appkit_quicklook.err" 2>/dev/null)" = 1 ]; then
    echo "ok   appkit_quicklook message"; pass=$((pass + 1))
else
    echo "FAIL appkit_quicklook message"; sed 's/^/    stderr: /' "$build/appkit_quicklook.err"; fail=$((fail + 1))
fi
# The missing framework, class and function are each named.
if grep -q "uses Imaginary, which Ferry doesn't provide yet; carrying on" "$build/foundation_missing.err" 2>/dev/null &&
        grep -q "the class MyThing is built on a class Ferry doesn't have yet" "$build/foundation_missing.err" &&
        grep -q "uses 1 Objective-C class Ferry" "$build/foundation_missing.err" &&
        grep -q "uses IMDoSomething, which Ferry doesn't support yet" "$build/foundation_missing.err"; then
    echo "ok   foundation_missing messages"; pass=$((pass + 1))
else
    echo "FAIL foundation_missing messages"; sed 's/^/    stderr: /' "$build/foundation_missing.err"; fail=$((fail + 1))
fi
# An unknown selector must be reported as a Mac reports it.
if grep -q "unrecognized selector sent to instance" "$build/objc_unknown.err" 2>/dev/null; then
    echo "ok   objc_unknown message"; pass=$((pass + 1))
else
    echo "FAIL objc_unknown message"; fail=$((fail + 1))
fi
# ... and so must one through Foundation's forwarding.
if grep -q "\-\[NSObject frobnicate\]: unrecognized selector sent to instance" "$build/foundation_invocation.err" 2>/dev/null; then
    echo "ok   foundation_invocation message"; pass=$((pass + 1))
else
    echo "FAIL foundation_invocation message"; sed 's/^/    stderr: /' "$build/foundation_invocation.err"; fail=$((fail + 1))
fi
# The code-signing answers are each said once with FERRY_VERBOSE, however often asked.
if [ "$(grep -c "own code signature passes" "$build/security_code.err" 2>/dev/null)" = 1 ] &&
    [ "$(grep -c "reads as unsigned (errSecCSUnsigned)" "$build/security_code.err" 2>/dev/null)" = 1 ]; then
    echo "ok   security_code message"; pass=$((pass + 1))
else
    echo "FAIL security_code message"; sed 's/^/    stderr: /' "$build/security_code.err"; fail=$((fail + 1))
fi
# The unsupported program must also say what was missing.
if grep -q "pthread_yield_np" "$build/unsupported.err" 2>/dev/null; then
    echo "ok   unsupported message"; pass=$((pass + 1))
else
    echo "FAIL unsupported message"; fail=$((fail + 1))
fi
# Printing, Page Setup and the font panel (freemac 1.206, Ferry 0.33.0):
# print info, views printed to PDF files and read back with Poppler,
# pagination, a text view across pages, PDF data, a document, and the font
# manager, with no display; then GTK's dialogs on a headless Weston.
run_one appkit_print_info "$here/appkit/print_info.m" "$here/appkit/print_info.out" -fobjc-arc -framework Cocoa
run_one appkit_print_view "$here/appkit/print_view.m" "$here/appkit/print_view.out" -fobjc-arc -framework Cocoa
run_one appkit_print_pagination "$here/appkit/print_pagination.m" "$here/appkit/print_pagination.out" -fobjc-arc \
    -fblocks -framework Cocoa
run_one appkit_print_text "$here/appkit/print_text.m" "$here/appkit/print_text.out" -fobjc-arc -framework Cocoa
run_one appkit_print_pdfdata "$here/appkit/print_pdfdata.m" "$here/appkit/print_pdfdata.out" -fobjc-arc \
    -framework Cocoa
run_one appkit_print_document "$here/appkit/print_document.m" "$here/appkit/print_document.out" -fobjc-arc \
    -framework Cocoa
run_one appkit_fonts "$here/appkit/fonts.m" "$here/appkit/fonts.out" -fobjc-arc -framework Cocoa
# font descriptors and traits, and applyFontTraits:range:
run_one appkit_font_descriptors "$here/appkit/font_descriptors.m" "$here/appkit/font_descriptors.out" -fobjc-arc \
    -framework Cocoa
if command -v weston > /dev/null 2>&1; then
    xdg="$build/xdg"
    rm -rf "$xdg"; mkdir -p "$xdg"; chmod 700 "$xdg"
    XDG_RUNTIME_DIR="$xdg" weston --backend=headless --socket=ferry-test > "$build/weston-print.log" 2>&1 &
    weston_pid=$!
    for i in 1 2 3 4 5 6 7 8 9 10; do [ -S "$xdg/ferry-test" ] && break; sleep 0.5; done
    run_one appkit_window_print "$here/appkit/window_print.m" "$here/appkit/window_print.out" -fobjc-arc -fblocks \
        -framework Cocoa
    kill "$weston_pid" 2> /dev/null; wait "$weston_pid" 2> /dev/null
else
    echo "skip appkit_window_print (needs weston, for a test display)"
fi
# Notifications and the Dock (UNUserNotificationCenter, NSUserNotification,
# NSDockTile), shown through a stand-in freedesktop.org notification server
# and Dock (fake_notify.py, which needs Python's gi bindings) on a private
# session bus with no services of its own.
notify_python=
for p in python3 python3.13 python3.12 python3.11 python3.10; do
    if command -v "$p" > /dev/null &&
            "$p" -c "import gi; gi.require_version('Gio', '2.0'); from gi.repository import Gio" 2> /dev/null; then
        notify_python=$p; break
    fi
done
notify_home="$build/home_notify"; notify_vars=
notify_env() {
    rm -rf "$notify_home"; mkdir -p "$notify_home/share"
    env -u WAYLAND_DISPLAY -u DISPLAY -u DBUS_SESSION_BUS_ADDRESS -u XDG_RUNTIME_DIR HOME="$notify_home" \
        XDG_DATA_HOME= XDG_DATA_DIRS="$notify_home/share" XDG_CONFIG_HOME= "$@"
}
notify_build() {
    "$top/sdk/ferry-cc" -O1 -fobjc-arc -o "$build/appkit_$1" "$here/appkit/$1.m" -framework Cocoa \
        -framework UserNotifications 2> "$build/appkit_$1.cc.log" && return 0
    echo "FAIL appkit_$1 (did not compile)"; sed 's/^/    /' "$build/appkit_$1.cc.log"
    fail=$((fail + 1)); return 1
}
# notify_test NAME [fake_notify.py options...]: tests/appkit/NAME.m, run against the stand-in.
notify_test() {
    name=$1; shift
    notify_build "$name" || return 1
    notify_env $notify_vars timeout 60 dbus-run-session --config-file="$here/appkit/session-bus.conf" -- \
        sh "$here/appkit/notifications.sh" "$notify_python" "$top/ferry" "$build/appkit_$name" \
        "$build/appkit_$name.log" "$@" > "$build/appkit_$name.got" 2> "$build/appkit_$name.err"
    echo "exit=$?" >> "$build/appkit_$name.got"
    if diff -u "$here/appkit/$name.out" "$build/appkit_$name.got" > "$build/appkit_$name.diff"; then
        echo "ok   appkit_$name"; pass=$((pass + 1))
    else
        echo "FAIL appkit_$name"; sed 's/^/    /' "$build/appkit_$name.diff"
        sed 's/^/    stderr: /' "$build/appkit_$name.log.err"; fail=$((fail + 1)); return 1
    fi
}
if [ -n "$notify_python" ] && command -v dbus-run-session > /dev/null; then
    notify_test notify_un --act "Lunch?=action:ACCEPT" --reply "New message=Yes, at noon" --dismiss Ignored \
        --dismiss Dismissed --act "Tap me=default"
    notify_test notify_ns --act "Build finished=action" --reply "Ping=Pong" --act "Choices=more:share" \
        --act "Not now=other" --act "Click me=default"
    notify_test notify_dock --dock --menu-click "New Window"
    notify_test notify_dock_outlet --dock --menu-click "Play"
    # No notification server on the bus: nothing is shown, and Ferry says so once.
    notify_vars=FERRY_VERBOSE=1
    if notify_test notify_none --no-server; then
        if [ "$(grep -c "no notification server is running" "$build/appkit_notify_none.log.err")" = 1 ]; then
            echo "ok   appkit_notify_none message"; pass=$((pass + 1))
        else
            echo "FAIL appkit_notify_none message"; sed 's/^/    stderr: /' "$build/appkit_notify_none.log.err"
            fail=$((fail + 1))
        fi
    fi
else
    echo "skip appkit_notify_un, appkit_notify_ns, appkit_notify_dock, appkit_notify_dock_outlet and appkit_notify_none" \
        "(they need dbus-run-session and a Python with the gi bindings)"
fi
# No session bus at all: the same program carries on, and says so once.
if notify_build notify_none; then
    notify_env FERRY_VERBOSE=1 timeout 60 "$top/ferry" "$build/appkit_notify_none" \
        > "$build/appkit_notify_nobus.got" 2> "$build/appkit_notify_nobus.err"
    echo "app exit=$?" >> "$build/appkit_notify_nobus.got"
    sed '1,/^----$/d; /^exit=/d' "$here/appkit/notify_none.out" > "$build/appkit_notify_nobus.want"
    if ! diff -u "$build/appkit_notify_nobus.want" "$build/appkit_notify_nobus.got" > "$build/appkit_notify_nobus.diff"; then
        echo "FAIL appkit_notify_nobus"; sed 's/^/    /' "$build/appkit_notify_nobus.diff"
        sed 's/^/    stderr: /' "$build/appkit_notify_nobus.err"; fail=$((fail + 1))
    elif [ "$(grep -c "there is no session bus, so nothing is shown" "$build/appkit_notify_nobus.err")" != 1 ]; then
        echo "FAIL appkit_notify_nobus (Ferry didn't say once that there is no session bus)"
        sed 's/^/    stderr: /' "$build/appkit_notify_nobus.err"; fail=$((fail + 1))
    else
        echo "ok   appkit_notify_nobus"; pass=$((pass + 1))
    fi
fi
# Core Data (freemac 1.209, Ferry 0.35.0): the model and validation,
# the SQLite, binary and in-memory stores, fetches, undo and rollback,
# parent and child contexts and threads, the fetched results controller,
# batch requests, lightweight migration, models read from their source, and
# NSArrayController in entity mode; a compiled model is said once on stderr.
for t in model stores fetch undo contexts frc batch migration models; do
    run_one "coredata_$t" "$here/coredata/$t.m" "$here/coredata/$t.out" -fobjc-arc -fblocks -framework Foundation \
        -framework CoreData
done
run_one coredata_array_controller "$here/coredata/array_controller.m" "$here/coredata/array_controller.out" \
    -fobjc-arc -fblocks -framework Cocoa -framework CoreData
if [ "$(grep -c "compiled models (.mom and .momd) aren't supported yet" "$build/coredata_models.err" 2>/dev/null)" = 1 ]
then
    echo "ok   coredata_models message"; pass=$((pass + 1))
else
    echo "FAIL coredata_models message"; sed 's/^/    stderr: /' "$build/coredata_models.err"; fail=$((fail + 1))
fi
# gradients, shadows and the split view and tab view controllers
run_one appkit_gradients "$here/appkit/gradients.m" "$here/appkit/gradients.out" -fobjc-arc -fblocks -framework Cocoa
if [ -f "$build/appkit_gradients.err" ] && [ "$(grep -c "shadow" "$build/appkit_gradients.err")" = 0 ]
then
    echo "ok   appkit_gradients message"; pass=$((pass + 1))
else
    echo "FAIL appkit_gradients message"; sed 's/^/    stderr: /' "$build/appkit_gradients.err"; fail=$((fail + 1))
fi
run_one appkit_split_controller "$here/appkit/split_controller.m" "$here/appkit/split_controller.out" -fobjc-arc -fblocks -framework Cocoa
run_one appkit_coteditor "$here/appkit/coteditor.m" "$here/appkit/coteditor.out" -fobjc-arc -fblocks -framework Cocoa
run_one appkit_tab_controller "$here/appkit/tab_controller.m" "$here/appkit/tab_controller.out" -fobjc-arc -fblocks -framework Cocoa
# NSExpression, NSComparisonPredicate, MATCHES and substitution variables;
# NSDecimalNumber and the NSDecimal functions; and in Core Data, decimal
# attributes kept exactly, expression descriptions with aggregates,
# grouping and having predicates, and MATCHES in fetches (freemac 1.211,
# Ferry 0.37.0).
run_one foundation_expressions "$here/foundation/expressions.m" "$here/foundation/expressions.out" \
    -fobjc-arc -fblocks -framework Foundation
run_one foundation_decimals "$here/foundation/decimals.m" "$here/foundation/decimals.out" \
    -fobjc-arc -fblocks -framework Foundation
run_one coredata_aggregates "$here/coredata/aggregates.m" "$here/coredata/aggregates.out" \
    -fobjc-arc -fblocks -framework Foundation -framework CoreData -lsqlite3
# NSCollectionView, with the item-based API, the flow and grid layouts and
# the older content-array API, and loaded from a nib in both forms; and
# NSRulerView and NSRulerMarker on a scroll view (freemac 1.212, Ferry
# 0.38.0).
run_one appkit_collections "$here/appkit/collections.m" "$here/appkit/collections.out" -fobjc-arc -fblocks -framework Cocoa
run_one appkit_collections_legacy "$here/appkit/collections_legacy.m" "$here/appkit/collections_legacy.out" \
    -fobjc-arc -fblocks -framework Cocoa
export FERRY_TEST_DATA="$here/appkit"
run_one appkit_collections_nib "$here/appkit/collections_nib.m" "$here/appkit/collections_nib.out" -fobjc-arc -fblocks -framework Cocoa
unset FERRY_TEST_DATA
run_one appkit_rulers "$here/appkit/rulers.m" "$here/appkit/rulers.out" -fobjc-arc -fblocks -framework Cocoa
# Shadows drawn by Core Graphics (freemac 1.213, Ferry 0.39.0): shapes,
# strokes, images, gradients, text and transparency layers, in bitmaps.
run_one graphics_shadows "$here/graphics/shadows.m" "$here/graphics/shadows.out" -fobjc-arc -framework CoreText \
    -framework CoreGraphics -framework Foundation
# Functions and shadings (freemac 1.221, Ferry 0.45.0), as Sequel Pro's tab bar
# draws its tabs, in a bitmap.
run_one graphics_shadings "$here/graphics/shadings.c" "$here/graphics/shadings.out" -framework CoreGraphics
# (1.290) clipping to a mask image, as TextMate tints its fold arrows
run_one graphics_clipmask "$here/graphics/clipmask.c" "$here/graphics/clipmask.out" -framework CoreGraphics
# CGLayer, C-callback map tables, NSZone and mergesort (freemac 1.NEXT), as
# BibDesk uses them.
run_one graphics_layers "$here/graphics/layers.m" "$here/graphics/layers.out" -framework CoreGraphics
# Tracking areas, tracking rectangles, cursor rectangles and cursors
# (freemac 1.213, Ferry 0.39.0), by mouse events sent to a window.
run_one appkit_tracking "$here/appkit/tracking.m" "$here/appkit/tracking.out" -fobjc-arc -fblocks -framework Cocoa
# NSAnimation and NSViewAnimation on the run loop, blocking and not, and the
# animator proxy (freemac 1.213, Ferry 0.39.0).
run_one appkit_animation "$here/appkit/animation.m" "$here/appkit/animation.out" -fobjc-arc -fblocks -framework Cocoa
# Distributed notifications (freemac 1.213, Ferry 0.39.0): within one
# program with no session bus, saying nothing on stderr, and between two
# programs on a private session bus.
distnote_env() { env -u DBUS_SESSION_BUS_ADDRESS -u XDG_RUNTIME_DIR -u WAYLAND_DISPLAY -u DISPLAY "$@"; }
distnote_diff() {
    if diff -u "$2" "$build/$1.got" > "$build/$1.diff"; then
        echo "ok   $1"; pass=$((pass + 1))
    else
        echo "FAIL $1"; sed 's/^/    /' "$build/$1.diff"; sed 's/^/    stderr: /' "$build/$1.err"; fail=$((fail + 1))
    fi
}
if "$top/sdk/ferry-cc" -O1 -fobjc-arc -fblocks -o "$build/foundation_distnote" "$here/foundation/distnote.m" \
    -framework Foundation 2> "$build/foundation_distnote.cc.log"; then
    distnote_env timeout 60 "$top/ferry" "$build/foundation_distnote" alone > "$build/foundation_distnote_alone.got" \
        2> "$build/foundation_distnote_alone.err"
    echo "exit=$?" >> "$build/foundation_distnote_alone.got"
    distnote_diff foundation_distnote_alone "$here/foundation/distnote_alone.out"
    if [ ! -s "$build/foundation_distnote_alone.err" ]; then
        echo "ok   foundation_distnote_alone quiet"; pass=$((pass + 1))
    else
        echo "FAIL foundation_distnote_alone quiet"; sed 's/^/    stderr: /' "$build/foundation_distnote_alone.err"
        fail=$((fail + 1))
    fi
    if command -v dbus-run-session > /dev/null; then
        distnote_env timeout 60 dbus-run-session --config-file="$here/appkit/session-bus.conf" -- \
            "$top/ferry" "$build/foundation_distnote" > "$build/foundation_distnote.got" 2> "$build/foundation_distnote.err"
        echo "exit=$?" >> "$build/foundation_distnote.got"
        distnote_diff foundation_distnote "$here/foundation/distnote.out"
    else
        echo "skip foundation_distnote (it needs dbus-run-session)"
    fi
else
    echo "FAIL foundation_distnote (did not compile)"; sed 's/^/    /' "$build/foundation_distnote.cc.log"
    fail=$((fail + 1))
fi
# NSRunningApplication (freemac 1.213, Ferry 0.39.0): the current
# application, and an .app the test makes and starts, found and ended.
run_one appkit_running "$here/appkit/running.m" "$here/appkit/running.out" -fobjc-arc -fblocks -framework Cocoa
# NSMutableCharacterSet, the further NSCharacterSet methods and percent
# encoding (freemac 1.213, Ferry 0.39.0).
run_one foundation_charset "$here/foundation/charset.m" "$here/foundation/charset.out" -fobjc-arc -fblocks \
    -framework Foundation
# NSTextAttachment (freemac 1.213, Ferry 0.39.0): images drawn inline in
# text, into bitmaps and in a text view.
run_one appkit_attachment "$here/appkit/attachment.m" "$here/appkit/attachment.out" -fobjc-arc -fblocks -framework Cocoa
# NSAppleScript (freemac 1.213, Ferry 0.39.0; runs scripts through Ferry's
# own AppleScript since freemac 1.326, Ferry 0.144.0): nothing it runs
# leaves a word on the app's own standard error.
# the file manager's older path calls, with a handler (freemac 1.393, OpenBoard)
run_one foundation_old_file_calls "$here/foundation/old_file_calls.m" "$here/foundation/old_file_calls.out" \
    -fobjc-arc -framework Foundation
run_one foundation_applescript "$here/foundation/applescript.m" "$here/foundation/applescript.out" -fobjc-arc \
    -framework Foundation
if [ -f "$build/foundation_applescript.err" ] && ! grep -q "AppleScript\|osascript" "$build/foundation_applescript.err"
then
    echo "ok   foundation_applescript quiet"; pass=$((pass + 1))
else
    echo "FAIL foundation_applescript quiet"; sed 's/^/    stderr: /' "$build/foundation_applescript.err"; fail=$((fail + 1))
fi
# Freemac 1.219, Ferry 0.43.0: what the nine apps surveyed call next.
# String encodings and text (lines, words, normalization); the rest of Core
# Foundation's arrays, dictionaries, UUIDs and URLs; the file calls
# (enumerators, resource values, the trash, a file coordinator); NSAssert;
# child windows and panels that hide with the app; NSAffineTransform and
# the path elements.
run_one foundation_encodings "$here/foundation/encodings.m" "$here/foundation/encodings.out" -framework Foundation
# Text in an encoding made on many threads at once (freemac 1.299, AltTab).
run_one foundation_encodings_threads "$here/foundation/encodings_threads.m" "$here/foundation/encodings_threads.out" -fblocks -framework Foundation
run_one foundation_text "$here/foundation/text.m" "$here/foundation/text.out" -fblocks -framework Foundation
run_one foundation_cfmore "$here/foundation/cfmore.c" "$here/foundation/cfmore.out" -framework CoreFoundation
# Sets and bags with callbacks of their own, or none (freemac 1.220, Ferry 0.44.0).
run_one foundation_cfset "$here/foundation/cfset.c" "$here/foundation/cfset.out" -framework CoreFoundation
run_one foundation_fileaccess "$here/foundation/fileaccess.m" "$here/foundation/fileaccess.out" -fobjc-arc -fblocks \
    -framework Foundation
# NSMapTable, NSHashTable and NSPointerArray, and Foundation names the
# nine apps use (freemac 1.221, Ferry 0.45.0).
run_one foundation_pointer_tables "$here/foundation/pointer_tables.m" "$here/foundation/pointer_tables.out" \
    -fobjc-arc -framework Foundation
run_one foundation_more_names "$here/foundation/more_names.m" "$here/foundation/more_names.out" -fobjc-arc \
    -framework Foundation
# File references and the trash, CoreServices' File Manager calls (freemac
# 1.221, Ferry 0.45.0), in a home of the test's own.
run_one foundation_fsrefs "$here/foundation/fsrefs.m" "$here/foundation/fsrefs.out" -fobjc-arc -framework Foundation \
    -framework CoreServices
# Folders' changes through FSEvents, heard with inotify (freemac 1.222,
# Ferry 0.46.0), in a home of the test's own.
# Apple events (descriptors, object specifiers, events to the program's own
# handlers) and Launch Services, which Foundation brings in through Core
# Services as on a Mac; CFLocale, CFDate, CFDateFormatter and CFError.
run_one foundation_appleevents "$here/foundation/appleevents.m" "$here/foundation/appleevents.out" -framework Foundation \
    -framework CoreServices
run_one foundation_cflocale "$here/foundation/cflocale.c" "$here/foundation/cflocale.out" -framework CoreFoundation
# Formatters and decimal numbers as a Mac's nibs hold them, old-style
# property list strings, range searches and iCloud with no account.
# CloudKit with no iCloud account, and SecTask's entitlements.
run_one cloudkit "$here/cloudkit.m" "$here/cloudkit.out" -fobjc-arc -fblocks -framework Foundation \
    -framework CloudKit -framework Security
run_one foundation_nibvalues "$here/foundation/nibvalues.m" "$here/foundation/nibvalues.out" -fobjc-arc \
    -framework Foundation
# What Sparkle and the apps carrying it call (1.223): uniform type
# identifiers, process activities, a bundle's localizations, base64's
# options, the File Manager's copy, icon references, IOKit's power
# assertions, a DSA signature checked by verify transforms, an
# authorization that grants nothing and ARC's casts of CF types; in a home
# of the test's own.
run_one foundation_apps_more "$here/foundation/apps_more.m" "$here/foundation/apps_more.out" -fobjc-arc -fblocks \
    -framework Foundation -framework CoreServices -framework IOKit -framework Security
# Foundation calls KeePassKit and the apps' other frameworks make (1.223).
run_one foundation_framework_calls "$here/foundation/framework_calls.m" "$here/foundation/framework_calls.out" \
    -fobjc-arc -fblocks -framework Foundation
# What KeyCastr, its Sparkle and ShortcutRecorder, and MacDown's frameworks
# call (freemac 1.224, Ferry 0.48.0): CoreFoundation's notification
# centers, os_trace, an XPC connection that never connects, data searches,
# bookmarks, plists at URLs, Markdown (not read), launchd's calls (refused),
# the console user, renamex_np, O_NOFOLLOW_ANY and futimes; in a home of
# the test's own.
run_one foundation_keycastr_calls "$here/foundation/keycastr_calls.m" "$here/foundation/keycastr_calls.out" \
    -fobjc-arc -fblocks -framework Foundation -framework ServiceManagement -framework Security \
    -framework SystemConfiguration
# What Zettlr and its pandoc ask of a Mac (freemac 1.354): a canonical
# language identifier and a terabyte of address space reserved at once.
run_one foundation_zettlr_calls "$here/foundation/zettlr_calls.m" "$here/foundation/zettlr_calls.out" \
    -fobjc-arc -framework Foundation
# What the Godot engine's Mac build calls besides (freemac Godot work): a HID
# manager and Force Feedback that find no devices, registry IDs, the
# program's segments, whole-vector math, colour spaces and volume keys.
run_one foundation_godot_calls "$here/foundation/godot_calls.m" "$here/foundation/godot_calls.out" \
    -fobjc-arc -framework Foundation -framework IOKit -framework ForceFeedback -framework CoreGraphics
# What MacPass, MacDown and their frameworks call (freemac 1.225, Ferry
# 0.49.0): the Darwin and ObjectiveC modules, KVC through indexed and set
# accessors, NSValue's bytes, URL components, binary search, an attributed
# string's mutableString, string transforms, full case mapping, mutable CF
# data, Apple event descriptors, uniform types, MD2 and MD4, strptime_l,
# Security's base64 and base32 transforms (RFC 4648's examples), access
# control, and keys that aren't made.
run_one foundation_macpass_calls "$here/foundation/macpass_calls.m" "$here/foundation/macpass_calls.out" \
    -fobjc-arc -fblocks -framework Foundation -framework Security -framework UniformTypeIdentifiers
run_one foundation_fsevents "$here/foundation/fsevents.m" "$here/foundation/fsevents.out" -fobjc-arc -fblocks \
    -framework Foundation -framework CoreServices
run_one foundation_asserts "$here/foundation/asserts.m" "$here/foundation/asserts.out" -fobjc-arc -fblocks \
    -framework Foundation
if [ -f "$build/foundation_asserts.err" ] &&
    [ "$(grep -c '^\*\*\* Assertion failure in ' "$build/foundation_asserts.err")" = 5 ]; then
    echo "ok   foundation_asserts messages"; pass=$((pass + 1))
else
    echo "FAIL foundation_asserts messages"; sed 's/^/    stderr: /' "$build/foundation_asserts.err"; fail=$((fail + 1))
fi
run_one appkit_childwindows "$here/appkit/childwindows.m" "$here/appkit/childwindows.out" -fobjc-arc -fblocks \
    -framework Cocoa
run_one appkit_affine "$here/appkit/affine.m" "$here/appkit/affine.out" -fobjc-arc -fblocks -framework Cocoa
# What KeyCastr and its ShortcutRecorder and Sparkle call in AppKit and
# Carbon (freemac 1.224, Ferry 0.48.0): window frames by name, tab stops, a
# catalogue colour, tool-tip rects, three- and nine-part images, the
# process type and the input source kept as one object; in a home of its own.
run_one appkit_keycastr "$here/appkit/keycastr_appkit.m" "$here/appkit/keycastr_appkit.out" -fobjc-arc -fblocks \
    -framework Cocoa -framework Carbon
# Light and dark (freemac 1.245, Ferry 0.68.0): the app is in freemac's
# appearance, system colours are drawn in the one drawing is in, a colour's
# provider is asked once for each, and an appearance the app sets tells its
# observers, views, defaults and the theme notification's observers.
run_one appkit_appearance "$here/appkit/appearance.m" "$here/appkit/appearance.out" -fobjc-arc -fblocks \
    -framework Cocoa
# a view drawn into a picture is laid out first (freemac 1.407,
# NetNewsWire's article header icon)
run_one appkit_cache_layout "$here/appkit/cache_layout.m" "$here/appkit/cache_layout.out" -fobjc-arc -fblocks \
    -framework Cocoa
# a tall field that wraps keeps its text at the top while typing, a one-line
# field keeps it in the middle (freemac 1.407, NetNewsWire's New Feed box)
run_one appkit_tall_field "$here/appkit/tall_field.m" "$here/appkit/tall_field.out" -fobjc-arc -fblocks \
    -framework Cocoa
# WebKit: WKWebView and the older WebView, shown by this system's WebKitGTK
# (freemac 1.214, Ferry 0.40.0). First what needs neither WebKitGTK nor a
# display: the classes, web views that stay empty with no display, and the
# same as if WebKitGTK weren't installed, each saying so once. Pages come
# only from strings, data and local files, never the network.
webkit_flags="-fobjc-arc -fblocks -framework Cocoa -framework WebKit"
webkit_message() {   # test, what stderr says once
    if [ "$(grep -c "$2" "$build/$1.err" 2>/dev/null)" = 1 ]; then
        echo "ok   $1 message"; pass=$((pass + 1))
    else
        echo "FAIL $1 message"; sed 's/^/    stderr: /' "$build/$1.err"; fail=$((fail + 1))
    fi
}
run_one webkit_linked "$here/webkit/linked.m" "$here/webkit/linked.out" $webkit_flags
webkit_message webkit_linked "^WebKit (Ferry): web views need "
run_one webkit_missing "$here/webkit/linked.m" "$here/webkit/linked.out" $webkit_flags
webkit_message webkit_missing "^WebKit (Ferry): web views need WebKitGTK (libwebkit2gtk-4.1), which isn't installed"
# what a Tauri app's web view asks of WebKit before a page (freemac 1.NEXT)
run_one webkit_tauri "$here/webkit/tauri.m" "$here/webkit/tauri.out" $webkit_flags
# WebKitGTK is opened only by programs that make a web view
if LD_DEBUG=libs env -u DISPLAY -u WAYLAND_DISPLAY "$top/ferry" "$build/webkit_linked" classes 2>&1 >/dev/null |
        grep -q "libwebkit2gtk"; then
    echo "FAIL webkit_linked opens WebKitGTK with no web view"; fail=$((fail + 1))
else
    echo "ok   WebKitGTK opened only for web views"; pass=$((pass + 1))
fi
# Then on an X display of the tests' own (Xvfb, headless): the WebKit tests
# when WebKitGTK is installed, and where windows go under X11.
webkit_found=
for d in /usr/lib/x86_64-linux-gnu /usr/lib64 /usr/lib /usr/local/lib; do
    [ -e "$d/libwebkit2gtk-4.1.so.0" ] && webkit_found=1
done
if command -v Xvfb > /dev/null 2>&1; then
    rm -f "$build/xvfb.display"
    Xvfb -displayfd 3 -screen 0 1280x1024x24 -nolisten tcp 3> "$build/xvfb.display" > "$build/xvfb.log" 2>&1 &
    xvfb_pid=$!
    # (it says its display number once it is ready, which can take more
    # than five seconds on a busy machine: up to thirty)
    i=0
    while [ ! -s "$build/xvfb.display" ] && [ $i -lt 60 ] && kill -0 "$xvfb_pid" 2> /dev/null; do
        sleep 0.5; i=$((i + 1))
    done
    if [ -s "$build/xvfb.display" ]; then
        webkit_display=":$(cat "$build/xvfb.display")"
    else
        echo "FAIL xvfb (the tests' X display didn't start in 30 seconds)"
        sed 's/^/    /' "$build/xvfb.log" | grep -v 'Could not resolve keysym'; fail=$((fail + 1))
        kill "$xvfb_pid" 2> /dev/null; xvfb_pid=
    fi
fi
if [ -n "$webkit_found" ] && [ -n "${xvfb_pid:-}" ]; then
    run_one webkit_wkwebview "$here/webkit/wkwebview.m" "$here/webkit/wkwebview.out" $webkit_flags
    run_one webkit_ui "$here/webkit/ui.m" "$here/webkit/ui.out" $webkit_flags
    run_one webkit_legacy "$here/webkit/legacy.m" "$here/webkit/legacy.out" $webkit_flags
    run_one webkit_embed "$here/webkit/embed.m" "$here/webkit/embed.out" $webkit_flags
    # the older WebView's DOM classes, frame views, subframes, resource load
    # delegate, user style sheet and new windows (freemac 1.217, Ferry 0.42.0)
    run_one webkit_dom "$here/webkit/dom.m" "$here/webkit/dom.out" $webkit_flags
    run_one webkit_frames "$here/webkit/frames.m" "$here/webkit/frames.out" $webkit_flags
    # a program's own scheme serving TIFF pictures, shown as on a Mac
    # (freemac 1.407, NetNewsWire's article header icon)
    run_one webkit_schemes "$here/webkit/schemes.m" "$here/webkit/schemes.out" $webkit_flags
    # callAsyncJavaScript: arguments, awaited promises, thrown errors, worlds
    # (freemac 1.407)
    run_one webkit_async_js "$here/webkit/async_js.m" "$here/webkit/async_js.out" $webkit_flags
    if grep -q "Gtk-CRITICAL\|Gtk-WARNING\|GLib-GObject-CRITICAL" "$build/webkit_embed.err" 2>/dev/null; then
        echo "FAIL webkit_embed warnings from GTK"; sed 's/^/    stderr: /' "$build/webkit_embed.err"; fail=$((fail + 1))
    else
        echo "ok   webkit_embed with no warnings from GTK"; pass=$((pass + 1))
    fi
else
    echo "skip webkit_wkwebview, webkit_ui, webkit_legacy, webkit_embed, webkit_dom, webkit_frames, webkit_schemes, webkit_async_js (need WebKitGTK, libwebkit2gtk-4.1, and Xvfb)"
fi
# Where windows go on an X display with no window manager (1.229): the
# program runs until its windows are up, a picture of the screen is taken
# (ImageMagick's import), and the colours at a few points go to a file the
# program prints.
name=appkit_x11_placement
if [ -n "${xvfb_pid:-}" ] && command -v import > /dev/null 2>&1 && command -v convert > /dev/null 2>&1; then
    d="$build/home_$name"; rm -rf "$d"; mkdir -p "$d"
    if ! python3 -I "$top/sdk/ferry-ibtool" --compile "$d/Placement.nib" "$here/appkit/placement.xib" 2> "$d/ibtool.log"; then
        echo "FAIL $name (ferry-ibtool)"; sed 's/^/    /' "$d/ibtool.log"; fail=$((fail + 1))
    elif ! "$top/sdk/ferry-cc" -O1 -o "$build/$name" "$here/appkit/x11_placement.m" -fobjc-arc -framework Cocoa \
            2> "$build/$name.cc.log"; then
        echo "FAIL $name (did not compile)"; sed 's/^/    /' "$build/$name.cc.log"; fail=$((fail + 1))
    else
        env -u WAYLAND_DISPLAY DISPLAY="$webkit_display" GDK_BACKEND=x11 NO_AT_BRIDGE=1 HOME="$d" \
            XDG_RUNTIME_DIR="$d" XDG_CONFIG_HOME= FERRY_TEST_DATA="$d" \
            timeout 60 "$top/ferry" "$build/$name" > "$build/$name.got" 2> "$build/$name.err" &
        placed_pid=$!
        for i in $(seq 1 200); do grep -q "^shown" "$build/$name.got" 2> /dev/null && break; sleep 0.1; done
        import -display "$webkit_display" -window root "$d/screen.png" 2>> "$build/$name.err"
        for p in "nothing at the top left:5,5" "red:200,674" "blue:640,355" "green:960,900" \
                 "nothing where green was:60,990" "yellow:1140,120"; do
            printf '%s: %s\n' "${p%%:*}" "$(convert "$d/screen.png" -format "%[pixel:p{${p#*:}}]" info: 2>&1)"
        done > "$d/pixels.tmp" && mv "$d/pixels.tmp" "$d/pixels.txt"
        wait "$placed_pid"; echo "exit=$?" >> "$build/$name.got"
        if diff -u "$here/appkit/x11_placement.out" "$build/$name.got" > "$build/$name.diff"; then
            echo "ok   $name"; pass=$((pass + 1))
        else
            echo "FAIL $name"; sed 's/^/    /' "$build/$name.diff"; sed 's/^/    stderr: /' "$build/$name.err"
            fail=$((fail + 1))
        fi
    fi
else
    echo "skip $name (needs Xvfb and ImageMagick's import and convert)"
fi
# A pop-up that opens under the pointer where the focus follows it (an X
# display with no window manager) leaves the key window key (freemac 1.339,
# Ferry 0.157.0), and since 1.383 never takes the focus, so the pointer on
# the desktop leaves it key too: the program runs while this moves the
# pointer, and says when by files.
name=appkit_x11_popup_focus
if [ -n "${xvfb_pid:-}" ] && command -v python3 > /dev/null 2>&1; then
    d="$build/home_$name"; rm -rf "$d"; mkdir -p "$d"
    if ! "$top/sdk/ferry-cc" -O1 -o "$build/$name" "$here/appkit/x11_popup_focus.m" -fobjc-arc -framework Cocoa \
            2> "$build/$name.cc.log"; then
        echo "FAIL $name (did not compile)"; sed 's/^/    /' "$build/$name.cc.log"; fail=$((fail + 1))
    else
        DISPLAY="$webkit_display" python3 -I "$here/tools/warp_pointer.py" 1000 900 2>> "$build/$name.err"
        env -u WAYLAND_DISPLAY DISPLAY="$webkit_display" GDK_BACKEND=x11 NO_AT_BRIDGE=1 HOME="$d" \
            XDG_RUNTIME_DIR="$d" XDG_CONFIG_HOME= FERRY_TEST_DATA="$d" \
            timeout 60 "$top/ferry" "$build/$name" > "$build/$name.got" 2> "$build/$name.err" &
        focus_pid=$!
        sleep 3
        DISPLAY="$webkit_display" python3 -I "$here/tools/warp_pointer.py" 300 250 2>> "$build/$name.err"
        touch "$d/in_window"
        for i in $(seq 1 200); do grep -q "^list closed" "$build/$name.got" 2> /dev/null && break; sleep 0.1; done
        DISPLAY="$webkit_display" python3 -I "$here/tools/warp_pointer.py" 1000 900 2>> "$build/$name.err"
        touch "$d/on_desktop"
        wait "$focus_pid"; echo "exit=$?" >> "$build/$name.got"
        if diff -u "$here/appkit/x11_popup_focus.out" "$build/$name.got" > "$build/$name.diff"; then
            echo "ok   $name"; pass=$((pass + 1))
        else
            echo "FAIL $name"; sed 's/^/    /' "$build/$name.diff"; sed 's/^/    stderr: /' "$build/$name.err"
            fail=$((fail + 1))
        fi
    fi
else
    echo "skip $name (needs Xvfb and python3)"
fi
# -orderFront: brings a window forward without making it key, as on a Mac
# (freemac 1.347, Ferry 0.165.0): Java's dialog and its owner, each
# bringing the other forward, no longer take the keys from each other.
name=appkit_x11_order_front
if [ -n "${xvfb_pid:-}" ] && command -v python3 > /dev/null 2>&1; then
    d="$build/home_$name"; rm -rf "$d"; mkdir -p "$d"
    if ! "$top/sdk/ferry-cc" -O1 -o "$build/$name" "$here/appkit/x11_order_front.m" -fobjc-arc -framework Cocoa \
            2> "$build/$name.cc.log"; then
        echo "FAIL $name (did not compile)"; sed 's/^/    /' "$build/$name.cc.log"; fail=$((fail + 1))
    else
        DISPLAY="$webkit_display" python3 -I "$here/tools/warp_pointer.py" 1000 900 2>> "$build/$name.err"
        env -u WAYLAND_DISPLAY DISPLAY="$webkit_display" GDK_BACKEND=x11 NO_AT_BRIDGE=1 HOME="$d" \
            XDG_RUNTIME_DIR="$d" XDG_CONFIG_HOME= \
            timeout 60 "$top/ferry" "$build/$name" > "$build/$name.got" 2> "$build/$name.err"
        echo "exit=$?" >> "$build/$name.got"
        if diff -u "$here/appkit/x11_order_front.out" "$build/$name.got" > "$build/$name.diff"; then
            echo "ok   $name"; pass=$((pass + 1))
        else
            echo "FAIL $name"; sed 's/^/    /' "$build/$name.diff"; sed 's/^/    stderr: /' "$build/$name.err"
            fail=$((fail + 1))
        fi
    fi
else
    echo "skip $name (needs Xvfb and python3)"
fi
# Tracking rectangles for a program that reads its events from the queue
# itself, as GTK's Mac backend does in FontForge (freemac 1.342, Ferry
# 0.160.0): their entered and exited events are queued ahead of the move
# that crossed them. The program runs while this moves the pointer, and
# says when by files.
name=appkit_x11_tracking_rect
if [ -n "${xvfb_pid:-}" ] && command -v python3 > /dev/null 2>&1; then
    d="$build/home_$name"; rm -rf "$d"; mkdir -p "$d"
    if ! "$top/sdk/ferry-cc" -O1 -o "$build/$name" "$here/appkit/x11_tracking_rect.m" -fobjc-arc -framework Cocoa \
            2> "$build/$name.cc.log"; then
        echo "FAIL $name (did not compile)"; sed 's/^/    /' "$build/$name.cc.log"; fail=$((fail + 1))
    else
        DISPLAY="$webkit_display" python3 -I "$here/tools/warp_pointer.py" 1000 900 2>> "$build/$name.err"
        env -u WAYLAND_DISPLAY DISPLAY="$webkit_display" GDK_BACKEND=x11 NO_AT_BRIDGE=1 HOME="$d" \
            XDG_RUNTIME_DIR="$d" XDG_CONFIG_HOME= FERRY_TEST_DATA="$d" \
            timeout 60 "$top/ferry" "$build/$name" > "$build/$name.got" 2> "$build/$name.err" &
        rect_pid=$!
        for i in $(seq 1 200); do grep -q "^shown" "$build/$name.got" 2> /dev/null && break; sleep 0.1; done
        for step in "200 300 in_rect into the rectangle" "450 150 beside_rect out of it" "210 310 back_in back in" \
                    "1000 900 on_desktop out of the window" "220 320 in_again in again"; do
            set -- $step
            DISPLAY="$webkit_display" python3 -I "$here/tools/warp_pointer.py" "$1" "$2" 2>> "$build/$name.err"
            sleep 0.3
            touch "$d/$3"
            shift 3
            for i in $(seq 1 100); do grep -q "^$*" "$build/$name.got" 2> /dev/null && break; sleep 0.1; done
        done
        wait "$rect_pid"; echo "exit=$?" >> "$build/$name.got"
        if diff -u "$here/appkit/x11_tracking_rect.out" "$build/$name.got" > "$build/$name.diff"; then
            echo "ok   $name"; pass=$((pass + 1))
        else
            echo "FAIL $name"; sed 's/^/    /' "$build/$name.diff"; sed 's/^/    stderr: /' "$build/$name.err"
            fail=$((fail + 1))
        fi
    fi
else
    echo "skip $name (needs Xvfb and python3)"
fi
# What an app copies stays on the clipboard after it quits (freemac 1.351,
# Ferry 0.169.0): a picture goes on the system clipboard as an image, and
# what the app still owns as it exits is handed to wl-copy, here a stand-in
# that writes down its type and the first bytes.
name=appkit_x11_clipboard_keep
if [ -n "${xvfb_pid:-}" ]; then
    d="$build/home_$name"; rm -rf "$d"; mkdir -p "$d/bin"
    printf '%s\n' '#!/bin/sh' \
        '{ echo "wl-copy $*"; head -c 4 | tail -c 3; cat > /dev/null; echo; } >> "$FERRY_TEST_DATA/wl-copy.log"' \
        > "$d/bin/wl-copy"
    chmod +x "$d/bin/wl-copy"
    if ! "$top/sdk/ferry-cc" -O1 -o "$build/$name" "$here/appkit/x11_clipboard_keep.m" -fobjc-arc -framework Cocoa \
            2> "$build/$name.cc.log"; then
        echo "FAIL $name (did not compile)"; sed 's/^/    /' "$build/$name.cc.log"; fail=$((fail + 1))
    else
        : > "$build/$name.got"; : > "$build/$name.err"
        for what in image text none; do
            rm -f "$d/wl-copy.log"
            echo "-- $what" >> "$build/$name.got"
            env PATH="$d/bin:$PATH" WAYLAND_DISPLAY=stand-in DISPLAY="$webkit_display" GDK_BACKEND=x11 NO_AT_BRIDGE=1 \
                HOME="$d" XDG_RUNTIME_DIR="$d" XDG_CONFIG_HOME= FERRY_TEST_DATA="$d" \
                timeout 60 "$top/ferry" "$build/$name" "$what" >> "$build/$name.got" 2>> "$build/$name.err"
            echo "exit=$?" >> "$build/$name.got"
            cat "$d/wl-copy.log" >> "$build/$name.got" 2> /dev/null || echo "wl-copy not run" >> "$build/$name.got"
        done
        if diff -u "$here/appkit/x11_clipboard_keep.out" "$build/$name.got" > "$build/$name.diff"; then
            echo "ok   $name"; pass=$((pass + 1))
        else
            echo "FAIL $name"; sed 's/^/    /' "$build/$name.diff"; sed 's/^/    stderr: /' "$build/$name.err"
            fail=$((fail + 1))
        fi
    fi
else
    echo "skip $name (needs Xvfb)"
fi
if [ -n "${xvfb_pid:-}" ]; then
    kill "$xvfb_pid" 2> /dev/null; wait "$xvfb_pid" 2> /dev/null
fi
# JavaScriptCore (freemac 1.222, Ferry 0.46.0): its C API passed to this
# system's JavaScriptCore (libjavascriptcoregtk-4.1), and the Objective-C
# API on it, as MacDown and Spectacle use them; then the same program as
# if the library weren't installed, which stops at its first call.
jsc_flags="-fobjc-arc -fblocks -framework Foundation -framework JavaScriptCore"
jsc_found=
for d in /usr/lib/x86_64-linux-gnu /usr/lib64 /usr/lib /usr/local/lib; do
    [ -e "$d/libjavascriptcoregtk-4.1.so.0" ] && jsc_found=1
done
if [ -n "$jsc_found" ]; then
    run_one javascriptcore_apis "$here/javascriptcore/jsc.m" "$here/javascriptcore/jsc.out" $jsc_flags
else
    echo "skip javascriptcore_apis (needs JavaScriptCore, libjavascriptcoregtk-4.1)"
fi
run_one javascriptcore_missing "$here/javascriptcore/jsc.m" "$here/javascriptcore/missing.out" $jsc_flags
webkit_message javascriptcore_missing "^ferry: this program runs JavaScript with JavaScriptCore, and this system's JavaScriptCore (libjavascriptcoregtk-4.1) isn't installed$"
# Global hotkeys and the Accessibility API (freemac 1.215, Ferry 0.41.0),
# against a stand-in Wayfire with Strata's calls (tests/tools/
# fake_wayfire.py), each in a home and runtime folder of its own
# (appkit/wayfire_test.sh): RegisterEventHotKey's presses reaching Carbon
# event handlers and global monitors, and, once the stand-in user has
# allowed it (appkit/fake_asker.sh, freemac's own freemac-allow-control
# answering Allow), Spectacle's moves and resizes through configure-view.
# appkit_hotkeys_plain is a Wayfire without Strata: kept, never pressed.
wayfire_test() {
    name=$1; exe=$2; expected=$3; shift 3
    sh "$here/appkit/wayfire_test.sh" "$top/ferry" "$exe" "$build/home_$name" "$@" > "$build/$name.got" \
        2> "$build/$name.err"
    echo "exit=$?" >> "$build/$name.got"
    if diff -u "$expected" "$build/$name.got" > "$build/$name.diff"; then
        echo "ok   $name"; pass=$((pass + 1))
    else
        echo "FAIL $name"; sed 's/^/    /' "$build/$name.diff"; sed 's/^/    stderr: /' "$build/$name.err"
        fail=$((fail + 1))
    fi
}
if command -v python3 > /dev/null 2>&1; then
    if "$top/sdk/ferry-cc" -O1 -fobjc-arc -fblocks -o "$build/appkit_hotkeys" "$here/appkit/hotkeys.m" \
            -framework Cocoa -framework Carbon 2> "$build/appkit_hotkeys.cc.log"; then
        wayfire_test appkit_hotkeys "$build/appkit_hotkeys" "$here/appkit/hotkeys.out"
        if [ -s "$build/appkit_hotkeys.err" ]; then
            echo "FAIL appkit_hotkeys quiet"; sed 's/^/    stderr: /' "$build/appkit_hotkeys.err"; fail=$((fail + 1))
        else
            echo "ok   appkit_hotkeys quiet"; pass=$((pass + 1))
        fi
        wayfire_test appkit_hotkeys_plain "$build/appkit_hotkeys" "$here/appkit/hotkeys_plain.out" --no-strata -- plain
    else
        echo "FAIL appkit_hotkeys (did not compile)"; sed 's/^/    /' "$build/appkit_hotkeys.cc.log"
        fail=$((fail + 1))
    fi
    if "$top/sdk/ferry-cc" -O1 -fobjc-arc -fblocks -o "$build/appkit_accessibility" "$here/appkit/accessibility.m" \
            -framework Cocoa -framework Carbon -framework ApplicationServices 2> "$build/appkit_accessibility.cc.log"
    then
        wayfire_test appkit_accessibility "$build/appkit_accessibility" "$here/appkit/accessibility.out"
    else
        echo "FAIL appkit_accessibility (did not compile)"; sed 's/^/    /' "$build/appkit_accessibility.cc.log"
        fail=$((fail + 1))
    fi
    # Watching other apps' windows as Hammerspoon does (freemac 1.274): the
    # desktop's programs and the Dock as running apps, an AXObserver, hiding
    # through AXHidden, another app forward by its process number, Spaces
    if "$top/sdk/ferry-cc" -O1 -fobjc-arc -fblocks -o "$build/appkit_window_watching" "$here/appkit/window_watching.m" \
            -framework Cocoa -framework Carbon -framework ApplicationServices 2> "$build/appkit_window_watching.cc.log"
    then
        wayfire_test appkit_window_watching "$build/appkit_window_watching" "$here/appkit/window_watching.out"
    else
        echo "FAIL appkit_window_watching (did not compile)"; sed 's/^/    /' "$build/appkit_window_watching.cc.log"
        fail=$((fail + 1))
    fi
    # Quartz window and event services (freemac 1.220, Ferry 0.44.0): the
    # window list, Flycut's Command-V and MacPass's typing as Strata's key
    # presses, all behind the same say as Accessibility
    if "$top/sdk/ferry-cc" -O1 -fobjc-arc -fblocks -o "$build/appkit_cgservices" "$here/appkit/cgservices.m" \
            -framework Cocoa -framework Carbon -framework ApplicationServices 2> "$build/appkit_cgservices.cc.log"
    then
        wayfire_test appkit_cgservices "$build/appkit_cgservices" "$here/appkit/cgservices.out"
    else
        echo "FAIL appkit_cgservices (did not compile)"; sed 's/^/    /' "$build/appkit_cgservices.cc.log"
        fail=$((fail + 1))
    fi
    # An agent app's shortcuts (freemac 1.224, Ferry 0.48.0): AgentApp.app
    # says LSUIElement, so it isn't made active by starting and the
    # frontmost app is the one Wayfire has focused, as Spectacle checks; a
    # hotkey on the dispatcher target; a control's own cell class, as
    # Flycut's ShortcutRecorder needs
    app="$build/AgentApp.app"
    rm -rf "$app"; cp -r "$here/appkit/AgentApp.app" "$app"; mkdir -p "$app/Contents/MacOS"
    if "$top/sdk/ferry-cc" -O1 -fobjc-arc -fblocks -o "$app/Contents/MacOS/AgentApp" "$here/appkit/agent_app.m" \
            -framework Cocoa -framework Carbon 2> "$build/appkit_agent_app.cc.log"; then
        wayfire_test appkit_agent_app "$app/Contents/MacOS/AgentApp" "$here/appkit/agent_app.out"
    else
        echo "FAIL appkit_agent_app (did not compile)"; sed 's/^/    /' "$build/appkit_agent_app.cc.log"
        fail=$((fail + 1))
    fi
else
    echo "skip appkit_hotkeys, appkit_hotkeys_plain, appkit_accessibility, appkit_window_watching, appkit_cgservices, appkit_agent_app (they need python3)"
fi
# What Sequel Pro, SPMySQL and MariaDB Connector/C need (freemac 1.226,
# Ferry 0.50.0): pthread cleanup handlers and cancellation, memset_pattern,
# bzip2 through a FILE, complex numbers, alloca and a log query; the older
# Foundation names (NSCalendarDate, NSConnection in one program, CFXML's
# entities, DriverServices); and the older AppKit and WebKit names (colour
# lists, HFS types, NSMatrix, the spelling checker, history items) with
# more of NSCell.
run_one libsystem_older "$here/libsystem_older.c" "$here/libsystem_older.out" -lbz2
# stat, lstat, fstat, readdir and getfsstat by their plain names, in the older
# Mac layouts Free Pascal programs use (freemac 1.NEXT, Double Commander)
run_one libsystem_pascal "$here/libsystem_pascal.c" "$here/libsystem_pascal.out"
# what .NET 10 asks of libSystem as an Avalonia app starts (freemac 1.NEXT, UVtools)
run_one libsystem_avalonia "$here/libsystem_avalonia.c" "$here/libsystem_avalonia.out" '-Wl,-U,_preadv$NOCANCEL'
run_one foundation_older "$here/foundation/older.m" "$here/foundation/older.out" -framework Foundation \
    -framework CoreServices
run_one appkit_older "$here/appkit/older.m" "$here/appkit/older.out" -framework Cocoa -framework WebKit
# NSConnection between two programs, as MacVim's app and its Vim processes
# talk (freemac 1.NEXT): results, out arguments, structs, exceptions, oneway
# messages, objects by reference and a call back while a call is under way.
run_one foundation_connection "$here/foundation/connection.m" "$here/foundation/connection.out" -framework Foundation
# MacVim's glyph runs, Lab colours, copied menus with their submenus and key
# equivalents, and typed keys reaching insertText:replacementRange: (freemac 1.NEXT)
run_one appkit_macvim "$here/appkit/macvim.m" "$here/appkit/macvim.out" -framework Cocoa -framework CoreText
# What Stats, the menu bar system monitor, needs (freemac 1.271): one shared
# empty dictionary, file system sizes, measurements, language names, network
# interfaces, IOReport with no channels and libcompression; then a status
# item button's window and the occlusion state its panel checks.
# (1.272) Alacritty: winit's waker timer stopped by a BeforeWaiting observer, its zsh shell,
# and Menlo's faces as crossfont finds them
run_one foundation_alacritty_calls "$here/foundation/alacritty_calls.m" "$here/foundation/alacritty_calls.out" \
    -framework Foundation
# (1.NEXT) Lapce: its bundle as a file reference URL, and the main run loop asked whether it waits
run_one foundation_lapce_calls "$here/foundation/lapce_calls.m" "$here/foundation/lapce_calls.out" -fobjc-arc \
    -framework Foundation
run_one graphics_alacritty_fonts "$here/graphics/alacritty_fonts.m" "$here/graphics/alacritty_fonts.out" -fobjc-arc \
    -framework CoreText -framework Foundation
run_one foundation_stats_calls "$here/foundation/stats_calls.m" "$here/foundation/stats_calls.out" \
    -framework Foundation -framework SystemConfiguration -lcompression
run_one appkit_stats_calls "$here/appkit/stats_calls.m" "$here/appkit/stats_calls.out" -framework Cocoa
# Anki's (PyQt6, Qt WebEngine) dyld shared cache lookups, status names, bundle
# folders relative to the bundle, clean apertures, font formats, Times listed
# and printer fonts (freemac 1.NEXT)
run_one appkit_anki "$here/appkit/anki.m" "$here/appkit/anki.out" -framework Cocoa -framework CoreText \
    -framework CoreMedia -framework CoreServices
# Brave's window frame classes, glass views, a bitmap's colour space and the
# Services classes it swaps methods into (freemac 1.345)
run_one appkit_brave "$here/appkit/brave.m" "$here/appkit/brave.out" -framework Cocoa
# What Qt and OBS need of IOSurface, Accelerate (vImage), Metal (no device),
# DiskArbitration (no disks) and Network's path monitor, and a Mac's
# __exp10 and __sinpi, and libcurl (freemac 1.232, Ferry 0.56.0)
if [ -f "$top/sdk/usr/include/curl/curl.h" ]; then
    run_one libcurl "$here/libcurl.c" "$here/libcurl.out" -lcurl
else
    echo "skip libcurl (needs libcurl's headers: libcurl4-openssl-dev or another libcurl -dev)"
fi
# setjmp, wait4 and waitid, the group database and UCCompareText, for Qt's core
run_one libc_qt "$here/libc_qt.c" "$here/libc_qt.out" -framework CoreServices
run_one libc_qt_more "$here/libc_qt_more.c" "$here/libc_qt_more.out"
run_one libc_xournalpp "$here/libc_xournalpp.c" "$here/libc_xournalpp.out"
run_one libc_gitup "$here/libc_gitup.c" "$here/libc_gitup.out"
run_one mac_thread_block "$here/mac_thread_block.c" "$here/mac_thread_block.out" -fblocks
# Accelerate's cblas_sgemm and the vDSP sums llama.cpp calls, and errno for a
# program Go 1.26 built (freemac 1.323, Ollama)
run_one media_blas "$here/media/blas.c" "$here/media/blas.out" -framework Accelerate
run_one media_blas_noavx2 "$here/media/blas.c" "$here/media/blas.out" -framework Accelerate
run_one goerrno "$here/goerrno.c" "$here/goerrno.out"
run_one media_frameworks "$here/media/frameworks.m" "$here/media/frameworks.out" -fobjc-arc -fblocks \
    -framework Foundation -framework IOSurface -framework Accelerate -framework Metal -framework DiskArbitration \
    -framework Network
# a program linking both Metal and OpenGL, as SuperCollider's Qt 6 does, gets
# Metal when there is no OpenGL (freemac 1.NEXT)
run_one metal_both "$here/metal/both.m" "$here/metal/both.out" -fobjc-arc -framework Foundation -framework Metal \
    -framework OpenGL
# Qt's Cocoa plugin asking for the Metal device in such a program, for a
# window drawn with Metal (freemac 1.446, Kdenlive)
mkdir -p "$build/qt_plugin_lib"
if "$top/sdk/ferry-cc" -O1 -dynamiclib -fobjc-arc -o "$build/qt_plugin_lib/libqcocoa.dylib" "$here/metal/qt_plugin_lib.m" \
        -framework Foundation -framework Metal 2> "$build/qt_plugin_lib.cc.log"; then
    run_one metal_qt_plugin "$here/metal/qt_plugin.m" "$here/metal/qt_plugin.out" -fobjc-arc -framework Cocoa \
        -framework Metal -framework OpenGL
else
    echo "FAIL metal_qt_plugin (library did not compile)"; sed 's/^/    /' "$build/qt_plugin_lib.cc.log"
    fail=$((fail + 1))
fi
# what Itsycal and Gas Mask need (freemac 1.232): layout, the predicate
# editor, in code and from a nib the tool compiled (it says nothing of it),
# older cell calls, Core Audio through AudioToolbox, newer names
mkdir -p "$build/ibtool"
if python3 -I "$top/sdk/ferry-ibtool" --compile "$build/ibtool/Predicates.nib" "$here/appkit/predicate_editor.xib" \
        2> "$build/ibtool/predicates.log" && ! [ -s "$build/ibtool/predicates.log" ]; then
    run_one appkit_newer_apps "$here/appkit/newer_apps.m" "$here/appkit/newer_apps.out" -fobjc-arc -fblocks \
        -framework Cocoa -framework QuartzCore -framework AudioToolbox -framework CoreAudio
else
    echo "FAIL appkit_newer_apps (ferry-ibtool)"; sed 's/^/    /' "$build/ibtool/predicates.log"; fail=$((fail + 1))
fi
# EventKit on freemac's calendar and reminders files (freemac 1.232,
# Ferry 0.56.0): access, repeats, saves that keep Tide's and Nudge's lines.
run_one eventkit "$here/eventkit.m" "$here/eventkit.out" -fobjc-arc -fblocks -framework Foundation -framework EventKit
# What VLC's Mac interface calls besides (freemac 1.233, Ferry 0.57.0):
# CoreMedia times, media keys and Now Playing, displays, slider cells, and
# the empty capture devices, address book and I/O Kit registry.
run_one appkit_vlc "$here/appkit/vlc.m" "$here/appkit/vlc.out" -framework Cocoa -framework MediaPlayer \
    -framework CoreMedia -framework AddressBook -framework AVFoundation -framework IOKit -framework CoreServices \
    -framework QuartzCore
# What Qt's Mac platform plugin calls besides, for OBS Studio: the Carbon
# pasteboard with promises, Icon Services drawing, text input contexts,
# screen depths and ICC profiles, key repeat, the window list, Handoff.
run_one appkit_qt_calls "$here/appkit/qt_calls.m" "$here/appkit/qt_calls.out" -fblocks -framework Cocoa \
    -framework ApplicationServices
# (1.349) Qt 5's application menu, and its UTF-16 and Mac Roman text on
# the clipboard (Sioyek)
run_one appkit_qt_text "$here/appkit/qt_text.m" "$here/appkit/qt_text.out" -fblocks -framework Cocoa \
    -framework ApplicationServices
# what VLC's core needs (freemac 1.235): condition waits as cancellation
# points, and CFRunLoopRun on the main thread waiting until it is stopped
run_one vlc_threads "$here/vlc_threads.c" "$here/vlc_threads.out" -fblocks -framework CoreFoundation
# (1.238) setjmp and longjmp in a Mac's jmp_buf, which FreeType uses
run_one setjmp "$here/setjmp.c" "$here/setjmp.out"
# OSByteOrder.h, which a Mac's CoreFoundation brings in (VLC's fonts).
run_one byteorder "$here/byteorder.c" "$here/byteorder.out" -framework CoreFoundation
# a Mac takes any language and region for a locale (Meld; 1.376)
run_one locale_names "$here/locale_names.c" "$here/locale_names.out"
# -lm, -ldl, -lpthread and -lc, as a ported program's build asks for them, link libSystem.
run_one sdk_std_libs "$here/byteorder.c" "$here/byteorder.out" -framework CoreFoundation -lm -ldl -lpthread -lc
# GNU libiconv's calls, linked as on a Mac (freemac 1.238, VLC's subtitles)
run_one iconv "$here/iconv.c" "$here/iconv.out" -liconv
# Cells of the app's own classes in a nib (freemac 1.237): VLC's sliders,
# steppers and segmented controls keep theirs through ferry-ibtool
if python3 -I "$top/sdk/ferry-ibtool" --compile "$build/VLCCells.nib" "$here/appkit/vlc_cells.xib" \
        2> "$build/vlc_cells.log" && python3 -I - "$build/VLCCells.nib" >> "$build/vlc_cells.log" 2>&1 <<'PY'
import plistlib, sys
objects = plistlib.load(open(sys.argv[1], "rb"))["$objects"]
classes = [objects[o["$class"].data]["$classes"] for o in objects if isinstance(o, dict) and "$class" in o]
for name, base in (("TimeSliderCell", "NSSliderCell"), ("CountStepperCell", "NSStepperCell"),
                   ("HUDSegmentedCell", "NSSegmentedCell")):
    if not any(c[0] == name and base in c for c in classes):
        sys.exit("%s isn't kept as a %s" % (name, base))
PY
then
    echo "ok   ibtool_vlc_cells"; pass=$((pass + 1))
else
    echo "FAIL ibtool_vlc_cells"; sed 's/^/    /' "$build/vlc_cells.log"; fail=$((fail + 1))
fi

# Core Audio, Audio Units, Audio Queues and converters (freemac 1.234,
# Ferry 0.58.0), on no sound hardware: the devices and their formats, set
# and heard by listeners, an IO proc and PCM converters; the same with no
# libpulse at all; a HALOutput and a DefaultOutput unit playing sines into
# the null device's file, and a HALOutput unit recording one from it, as
# VLC and OBS do; audio queues playing to and recording from the null
# device's loopback; and, where PulseAudio is installed, a server of the
# test's own with null sinks, played to and recorded from
ca_frameworks="-framework AudioToolbox -framework AudioUnit -framework CoreAudio -framework CoreFoundation"
run_one coreaudio_devices "$here/coreaudio/hal.c" "$here/coreaudio/hal.out" -fblocks $ca_frameworks
run_one coreaudio_missing "$here/coreaudio/hal.c" "$here/coreaudio/hal.out" -fblocks $ca_frameworks
run_one coreaudio_auhal "$here/coreaudio/auhal.c" "$here/coreaudio/auhal.out" -fblocks $ca_frameworks
run_one coreaudio_queue "$here/coreaudio/queue.c" "$here/coreaudio/queue.out" -fblocks $ca_frameworks
# A Core Audio clock, which Blender's sound library keeps for its transport
# (freemac 1.439): set, started, stopped, heard by a listener, and turning
# seconds into beats, SMPTE times and bars; linked against AudioToolbox alone
run_one coreaudio_clock "$here/coreaudio/clock.c" "$here/coreaudio/clock.out" -framework AudioToolbox
# OpenAL, a framework on a Mac, served by this system's OpenAL Soft (freemac
# 1.439, Blender's sound): a tone played to the end on its null device
if [ -s "$top/frameworks/OpenAL.framework/OpenAL.tbd" ]; then
    run_one openal_twin "$here/openal/openal.c" "$here/openal/openal.out" -framework OpenAL
else
    echo "skip openal_twin (needs OpenAL Soft: libopenal1)"
fi
# libpcap, in /usr/lib on a Mac, served by this system's (freemac 1.440,
# Wireshark): interfaces with a Mac's socket addresses, a filter, and a
# capture file written and read back
if [ -s "$top/sdk/lib/libpcap.tbd" ]; then
    run_one pcap_twin "$here/pcap/pcap.c" "$here/pcap/pcap.out" -lpcap
else
    echo "skip pcap_twin (needs libpcap: libpcap0.8t64)"
fi
# libxslt and libexslt, in /usr/lib on a Mac, served by this system's
# (freemac 1.443, Inkscape's XSLT extensions): a stylesheet applied with a
# parameter and EXSLT functions, the result saved to a string and a file
if [ -s "$top/sdk/lib/libxslt.tbd" ] && [ -s "$top/sdk/lib/libexslt.tbd" ]; then
    run_one xslt_twin "$here/xslt/xslt.c" "$here/xslt/xslt.out" -lxslt -lexslt -lxml2
else
    echo "skip xslt_twin (needs libxslt: libxslt1.1)"
fi
# What LMMS needed (freemac 1.308): the Component Manager calls, and two
# libraries named by full paths that aren't there, linked against stand-ins
# that are then taken away: Homebrew's libgcc_s, which is libSystem's here,
# and one that dyld finds in ~/lib under its own file name.
cl="$build/components_libs"
rm -rf "$cl"; mkdir -p "$cl/link" "$cl/home/lib"
if "$top/sdk/ferry-cc" -O1 -dynamiclib -install_name /usr/local/lib/gcc/10/libgcc_s.1.dylib \
        -o "$cl/link/libgcc_s.1.dylib" "$here/coreaudio/components_leaf.c" 2> "$cl/cc.log" &&
    "$top/sdk/ferry-cc" -O1 -dynamiclib -install_name /opt/gone/libferryleaf.dylib \
        -o "$cl/home/lib/libferryleaf.dylib" "$here/coreaudio/components_leaf.c" 2>> "$cl/cc.log"; then
    run_one coreaudio_components "$here/coreaudio/components.c" "$here/coreaudio/components.out" $ca_frameworks \
        -framework CoreServices "$cl/link/libgcc_s.1.dylib" "$cl/home/lib/libferryleaf.dylib"
else
    echo "FAIL coreaudio_components (a library did not compile)"; sed 's/^/    /' "$cl/cc.log"; fail=$((fail + 1))
fi
# An app and its XPC service (freemac 1.264): the service in the app's
# Contents/XPCServices, started by the app's first message to it
app="$build/XPCApp.app"; svc="$app/Contents/XPCServices/Echo.xpc"
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$svc/Contents/MacOS"
printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' '<plist version="1.0"><dict>' \
    '<key>CFBundleExecutable</key><string>XPCApp</string>' \
    '<key>CFBundleIdentifier</key><string>org.freemac.ferry.xpcapp</string>' '</dict></plist>' > "$app/Contents/Info.plist"
printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' '<plist version="1.0"><dict>' \
    '<key>CFBundleExecutable</key><string>Echo</string>' \
    '<key>CFBundleIdentifier</key><string>org.freemac.ferry.echo</string>' \
    '<key>CFBundlePackageType</key><string>XPC!</string>' '</dict></plist>' > "$svc/Contents/Info.plist"
if "$top/sdk/ferry-cc" -O1 -fobjc-arc -o "$app/Contents/MacOS/XPCApp" "$here/xpc/app.m" -framework Foundation \
        2> "$build/xpc_app.cc.log" &&
    "$top/sdk/ferry-cc" -O1 -fobjc-arc -o "$svc/Contents/MacOS/Echo" "$here/xpc/service.m" -framework Foundation \
        2>> "$build/xpc_app.cc.log"; then
    timeout 120 "$top/ferry" "$app/Contents/MacOS/XPCApp" > "$build/xpc_app.got" 2> "$build/xpc_app.err"
    echo "exit=$?" >> "$build/xpc_app.got"
    if diff -u "$here/xpc/app.out" "$build/xpc_app.got" > "$build/xpc_app.diff"; then
        echo "ok   xpc_app"; pass=$((pass + 1))
    else
        echo "FAIL xpc_app"; sed 's/^/    /' "$build/xpc_app.diff"; sed 's/^/    stderr: /' "$build/xpc_app.err"
        fail=$((fail + 1))
    fi
else
    echo "FAIL xpc_app (did not compile)"; sed 's/^/    /' "$build/xpc_app.cc.log"
    fail=$((fail + 1))
fi
# Starting another Mac app and hearing it end (freemac 1.289), as Sparkle
# relaunches an app it updated: Launcher.app starts Child.app, the same
# program, which writes a line to a file and ends
rl="$build/relaunch"; rm -rf "$rl"
for n in Launcher Child; do
    mkdir -p "$rl/$n.app/Contents/MacOS"
    printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' '<plist version="1.0"><dict>' \
        "<key>CFBundleExecutable</key><string>$n</string>" \
        "<key>CFBundleIdentifier</key><string>org.freemac.ferry.relaunch.$n</string>" '</dict></plist>' \
        > "$rl/$n.app/Contents/Info.plist"
done
if "$top/sdk/ferry-cc" -O1 -fobjc-arc -o "$rl/Launcher.app/Contents/MacOS/Launcher" "$here/appkit/relaunch.m" \
        -framework Cocoa 2> "$build/appkit_relaunch.cc.log"; then
    cp "$rl/Launcher.app/Contents/MacOS/Launcher" "$rl/Child.app/Contents/MacOS/Child"
    FERRY_TEST_MARK="$rl/mark" timeout 120 "$top/ferry" "$rl/Launcher.app/Contents/MacOS/Launcher" \
        > "$build/appkit_relaunch.got" 2> "$build/appkit_relaunch.err"
    echo "exit=$?" >> "$build/appkit_relaunch.got"
    if diff -u "$here/appkit/relaunch.out" "$build/appkit_relaunch.got" > "$build/appkit_relaunch.diff"; then
        echo "ok   appkit_relaunch"; pass=$((pass + 1))
    else
        echo "FAIL appkit_relaunch"; sed 's/^/    /' "$build/appkit_relaunch.diff"
        sed 's/^/    stderr: /' "$build/appkit_relaunch.err"; fail=$((fail + 1))
    fi
else
    echo "FAIL appkit_relaunch (did not compile)"; sed 's/^/    /' "$build/appkit_relaunch.cc.log"
    fail=$((fail + 1))
fi
# A launchd job offering a mach service (freemac 1.289): submitted with
# SMJobSubmit and started by the first connection to its name, as Sparkle's
# installer is; its own runtime folder, so no other program's jobs show
mrun="$build/xpc_mach_run"; rm -rf "$mrun"; mkdir -p "$mrun"; chmod 700 "$mrun"
if "$top/sdk/ferry-cc" -O1 -fobjc-arc -o "$build/xpc_mach" "$here/xpc/mach.m" -framework Foundation \
        -framework ServiceManagement 2> "$build/xpc_mach.cc.log"; then
    XDG_RUNTIME_DIR="$mrun" timeout 120 "$top/ferry" "$build/xpc_mach" > "$build/xpc_mach.got" 2> "$build/xpc_mach.err"
    echo "exit=$?" >> "$build/xpc_mach.got"
    if diff -u "$here/xpc/mach.out" "$build/xpc_mach.got" > "$build/xpc_mach.diff"; then
        echo "ok   xpc_mach"; pass=$((pass + 1))
    else
        echo "FAIL xpc_mach"; sed 's/^/    /' "$build/xpc_mach.diff"; sed 's/^/    stderr: /' "$build/xpc_mach.err"
        fail=$((fail + 1))
    fi
else
    echo "FAIL xpc_mach (did not compile)"; sed 's/^/    /' "$build/xpc_mach.cc.log"
    fail=$((fail + 1))
fi
# encoding and decoding with this system's FFmpeg (freemac 1.264)
if ls /lib/x86_64-linux-gnu/libavcodec.so.* /usr/lib/x86_64-linux-gnu/libavcodec.so.* > /dev/null 2>&1; then
    run_one coreaudio_codec "$here/coreaudio/codec.c" "$here/coreaudio/codec.out" -fblocks $ca_frameworks
    run_one coreaudio_queue_compressed "$here/coreaudio/queue_compressed.c" "$here/coreaudio/queue_compressed.out" \
        -fblocks $ca_frameworks
    # audio files read and written (freemac 1.317)
    run_one coreaudio_extfile "$here/coreaudio/extfile.c" "$here/coreaudio/extfile.out" -fblocks $ca_frameworks
else
    echo "skip coreaudio_codec (it needs this system's FFmpeg libraries)"
    echo "skip coreaudio_queue_compressed (it needs this system's FFmpeg libraries)"
    echo "skip coreaudio_extfile (it needs this system's FFmpeg libraries)"
fi
# the synth units and AUGraph, as VLC's MIDI decoder uses them: always as if
# FluidSynth weren't installed, and with this system's FluidSynth and a
# General MIDI SoundFont where it has them (FERRY_TEST_FLUIDSYNTH and
# FERRY_TEST_SOUNDFONT name others)
run_one coreaudio_synth_missing "$here/coreaudio/synth.c" "$here/coreaudio/synth_missing.out" -fblocks $ca_frameworks
synth_library=${FERRY_TEST_FLUIDSYNTH:-}
for lib in /usr/lib/x86_64-linux-gnu/libfluidsynth.so.3 /usr/lib64/libfluidsynth.so.3 /usr/lib/libfluidsynth.so.3; do
    [ -z "$synth_library" ] && [ -f "$lib" ] && synth_library=$lib
done
synth_bank=${FERRY_TEST_SOUNDFONT:-}
for bank in /usr/share/sounds/sf2/FluidR3_GM.sf2 /usr/share/sounds/sf2/default-GM.sf2 /usr/share/soundfonts/default.sf2; do
    [ -z "$synth_bank" ] && [ -f "$bank" ] && synth_bank=$bank
done
if [ -n "$synth_library" ] && [ -n "$synth_bank" ]; then
    run_one coreaudio_synth "$here/coreaudio/synth.c" "$here/coreaudio/synth.out" -fblocks $ca_frameworks
else
    echo "skip coreaudio_synth (it needs FluidSynth's libfluidsynth and a General MIDI SoundFont)"
fi
pulse_bin=${FERRY_TEST_PULSEAUDIO:-$(command -v pulseaudio || true)}
pulse_pactl=${FERRY_TEST_PACTL:-$(command -v pactl || true)}
if [ -n "$pulse_bin" ] && [ -n "$pulse_pactl" ]; then
    pulse_dir="$build/pulse"
    rm -rf "$pulse_dir"; mkdir -p "$pulse_dir/home"; chmod 700 "$pulse_dir"
    HOME="$pulse_dir/home" XDG_RUNTIME_DIR="$pulse_dir" XDG_CONFIG_HOME= "$pulse_bin" -n --daemonize=no \
        --exit-idle-time=-1 --use-pid-file=no --disable-shm=yes \
        -L "module-native-protocol-unix socket=$pulse_dir/native auth-anonymous=1" \
        -L "module-null-sink sink_name=ferry_test_sink" -L "module-null-sink sink_name=ferry_other_sink" \
        > "$pulse_dir/log" 2>&1 &
    pulse_pid=$!
    pulse_up=
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        if PULSE_SERVER="unix:$pulse_dir/native" HOME="$pulse_dir/home" "$pulse_pactl" info > /dev/null 2>&1; then
            pulse_up=1; break
        fi
        sleep 0.5
    done
    if [ -n "$pulse_up" ]; then
        run_one coreaudio_pulse "$here/coreaudio/pulse.c" "$here/coreaudio/pulse.out" -fblocks $ca_frameworks
    else
        echo "skip coreaudio_pulse (PulseAudio didn't start; see $pulse_dir/log)"
    fi
    kill "$pulse_pid" 2> /dev/null; wait "$pulse_pid" 2> /dev/null
else
    echo "skip coreaudio_pulse (it needs PulseAudio's pulseaudio and pactl)"
fi

# OpenGL, Core Video and IOSurface (freemac 1.235, Ferry 0.59.0), as
# VLC's and OBS's video output use them: pixel buffers and display links,
# which need no OpenGL; then, where this system's OpenGL (EGL, Mesa's
# llvmpipe will do) makes contexts, CGL's clear and read back, IOSurface
# textures, an NSOpenGLView's triangle and a core context drawing from a
# thread of its own, a CAOpenGLLayer; and OpenGL as if it weren't installed.
# FERRY_TEST_SHOTS, when set, is a folder for the tests' pictures.
# A view drawn as Qt 6's Cocoa plugin draws one (OBS): its own setLayer:
# and container layer, displayLayer:, and an IOSurface as the contents.
# GTK 3's window view (darktable): a layer for a view that overrides
# wantsLayer, drawn in updateLayer from a CVPixelBuffer; collation without a collator
run_one appkit_darktable_calls "$here/appkit/darktable_calls.m" "$here/appkit/darktable_calls.out" -fobjc-arc \
    -framework Cocoa -framework CoreVideo -framework CoreServices
run_one appkit_qt_layers "$here/appkit/qt_layers.m" "$here/appkit/qt_layers.out" -fobjc-arc -framework Cocoa \
    -framework QuartzCore -framework IOSurface
# GTK 4's macOS backend, as Pinta draws (freemac 1.276).
run_one appkit_gtk_layers "$here/appkit/gtk_layers.m" "$here/appkit/gtk_layers.out" -fobjc-arc -framework Cocoa \
    -framework QuartzCore -framework IOSurface
# Buttons drawn through their cells, as Qt 6's Mac style draws them (OBS).
# what JavaFX's Glass toolkit calls on windows and views (freemac 1.NEXT, JabRef)
run_one appkit_javafx "$here/appkit/javafx.m" "$here/appkit/javafx.out" -fobjc-arc -framework Cocoa
# What Java's own AppKit window code asks of a Mac beyond AppKit (freemac
# 1.NEXT, Logisim-evolution): JavaRuntimeSupport's native controls and
# scroll bars drawn, fonts and menus, and ExceptionHandling
run_one appkit_java_runtime "$here/appkit/java_runtime.m" "$here/appkit/java_runtime.out" -fobjc-arc \
    -framework Cocoa -framework JavaRuntimeSupport -framework ExceptionHandling
# what a Lazarus (Free Pascal) Cocoa program calls besides (freemac 1.NEXT, Double Commander)
run_one appkit_lazarus "$here/appkit/lazarus.m" "$here/appkit/lazarus.out" -fobjc-arc -framework Cocoa \
    -framework CoreImage -framework CoreServices
# what TextMate asks of AppKit, Core Text, CoreFoundation and libSystem besides (freemac 1.NEXT)
run_one appkit_textmate "$here/appkit/textmate.m" "$here/appkit/textmate.out" -fobjc-arc -framework Cocoa \
    -framework CoreText
# what Quicksilver asks of Foundation, AppKit and LaunchServices besides (freemac 1.NEXT)
run_one appkit_quicksilver "$here/appkit/quicksilver.m" "$here/appkit/quicksilver.out" -fobjc-arc -framework Cocoa \
    -framework ApplicationServices
# what NetNewsWire asks of Foundation and AppKit besides (freemac 1.278)
run_one appkit_netnewswire "$here/appkit/netnewswire.m" "$here/appkit/netnewswire.out" -fobjc-arc -fblocks \
    -framework Cocoa
# what Avalonia's Mac backend asks of AppKit and friends besides (freemac 1.NEXT, UVtools)
run_one appkit_avalonia "$here/appkit/avalonia.m" "$here/appkit/avalonia.out" -fobjc-arc -framework Cocoa \
    -framework CoreText
# what Tk's Aqua port asks of AppKit, HITheme, Core Text and Core Graphics (freemac 1.NEXT, Thonny)
run_one appkit_tk "$here/appkit/tk.m" "$here/appkit/tk.out" -fobjc-arc -framework Cocoa
run_one appkit_qt_cells "$here/appkit/qt_cells.m" "$here/appkit/qt_cells.out" -fobjc-arc -fblocks -framework Cocoa
run_one appkit_qt_style "$here/appkit/qt_style.m" "$here/appkit/qt_style.out" -fobjc-arc -fblocks -framework Cocoa
# what Qt 4 asks of Carbon and AppKit besides: key and mouse events' Carbon
# forms, HITheme's tracks, text and menu items, older CF calls (freemac 1.361, Natron)
run_one appkit_qt4_natron "$here/appkit/qt4_natron.m" "$here/appkit/qt4_natron.out" -fobjc-arc -framework Cocoa \
    -framework CoreText
# a frame set smaller than the window's minimum size (MeshLab's dialogs, freemac 1.331)
run_one appkit_window_min_size "$here/appkit/window_min_size.m" "$here/appkit/window_min_size.out" -framework Cocoa
# (1.277) a window as Flutter's window_manager orders it, the app's occlusion state, a text view's content type
run_one appkit_flutter_window "$here/appkit/flutter_window.m" "$here/appkit/flutter_window.out" -fobjc-arc -fblocks \
    -framework Cocoa
# Kap's tray icon, a view over its menu bar item's button, and the rest of
# what Electron 13 asks of AppKit (freemac 1.291)
run_one appkit_kap_calls "$here/appkit/kap_calls.m" "$here/appkit/kap_calls.out" -fobjc-arc -framework Cocoa
# Joplin's Windows, Services and Help menus, kept by the application as its
# main menu is (freemac 1.355)
run_one appkit_joplin_calls "$here/appkit/joplin_calls.m" "$here/appkit/joplin_calls.out" -fobjc-arc -framework Cocoa
run_one appkit_notesnook_calls "$here/appkit/notesnook_calls.m" "$here/appkit/notesnook_calls.out" -fobjc-arc -framework Cocoa
# a window's close, minimise and zoom buttons, which AppFlowy lays out (freemac 1.360)
run_one appkit_window_buttons "$here/appkit/window_buttons.m" "$here/appkit/window_buttons.out" -fobjc-arc -framework Cocoa
# ONLYOFFICE's tabs and title bar (freemac 1.380)
run_one appkit_onlyoffice_tabs "$here/appkit/onlyoffice_tabs.m" "$here/appkit/onlyoffice_tabs.out" -fobjc-arc -framework Cocoa
# What ImHex asks of the system (freemac 1.381): GLFW builds its menu bar as
# the app finishes launching, fmtcheck, 128-bit conversions, ctype helpers,
# unwind tables, the file at an address and writing its own memory.
run_one appkit_imhex_calls "$here/appkit/imhex_calls.m" "$here/appkit/imhex_calls.out" -fobjc-arc -framework Cocoa
# Java's AWT starting (freemac 1.396, Freeplane): blocks that run a loop of
# their own, run sent again, one string per font name, the cursors it asks for
run_one appkit_java_awt_start "$here/appkit/java_awt_start.m" "$here/appkit/java_awt_start.out" \
    -fobjc-arc -framework Cocoa -framework CoreText
# what MacVim asks (freemac 1.397): a tint drawn inside a handler's image,
# a nib with no window for its controller, a matrix's delegate, Show Fonts
run_one appkit_macvim_calls "$here/appkit/macvim_calls.m" "$here/appkit/macvim_calls.out" -fobjc-arc -framework Cocoa
# SwiftBar's +[NSDate now] and relative dates ("Updated 5 seconds ago"), freemac 1.398
run_one foundation_swiftbar_calls "$here/foundation/swiftbar_calls.m" "$here/foundation/swiftbar_calls.out" -fobjc-arc \
    -framework Foundation
# What SolveSpace asks of the system (freemac 1.382): timers that send an
# invocation, an empty path that takes no extension, overlay scrollers.
run_one appkit_solvespace_calls "$here/appkit/solvespace_calls.m" "$here/appkit/solvespace_calls.out" -fobjc-arc -fblocks -framework Cocoa
# What OpenSCAD asks (freemac 1.383): window depth, cursor updates to the view
# under the pointer, function-key menu items, keyless windows keeping key.
run_one appkit_openscad_calls "$here/appkit/openscad_calls.m" "$here/appkit/openscad_calls.out" -fobjc-arc -framework Cocoa
# What PeaZip asks (freemac 1.384): no principal class, a window-content
# scroll document that grows, double clicks on a row's name, collection reinit.
run_one appkit_peazip_calls "$here/appkit/peazip_calls.m" "$here/appkit/peazip_calls.out" -fobjc-arc -framework Cocoa
# What Hugin asks (freemac 1.386): a pattern pen let go with CFRelease, the
# Library's Preferences folder, and helper programs beside the app's own.
run_one appkit_hugin_calls "$here/appkit/hugin_calls.m" "$here/appkit/hugin_calls.out" -framework Cocoa
# KiCad 10's pop-up titles, labels and symbol names, and wxWidgets' Mac
# printing through Core Printing (freemac 1.296)
run_one appkit_kicad_calls "$here/appkit/kicad_calls.m" "$here/appkit/kicad_calls.out" -fobjc-arc -framework Cocoa
# Surge XT 1.3.4, the first JUCE app: windows listed front to back for the
# window under the pointer, ligatures off giving a glyph per character, and
# its vDSP, Unicode converter, interval timer, MIDI event list, work group and
# page size calls (freemac 1.333, Ferry 0.151.0).
run_one appkit_juce_calls "$here/appkit/juce_calls.m" "$here/appkit/juce_calls.out" -fobjc-arc -framework Cocoa \
    -framework CoreText
# MusicBrainz Picard 3.0.6, a PyQt 6 app: the disclosure cell Qt 6 draws a
# tree's arrows with, AVFAudio loaded by its path, and the MediaPlayer names
# PyObjC's wrapper reads (freemac 1.373, Ferry 0.189.0)
run_one appkit_picard_calls "$here/appkit/picard_calls.m" "$here/appkit/picard_calls.out" -fobjc-arc -framework Cocoa
# Pencil2D turns mouse-move merging off while a stroke is drawn (1.374)
run_one appkit_pencil_calls "$here/appkit/pencil_calls.m" "$here/appkit/pencil_calls.out" -fobjc-arc -framework Cocoa -framework Carbon
run_one foundation_surge_calls "$here/foundation/surge_calls.m" "$here/foundation/surge_calls.out" \
    -framework Foundation -framework Accelerate -framework CoreServices -framework CoreMIDI
run_one corevideo_pixelbuffer "$here/corevideo/pixelbuffer.m" "$here/corevideo/pixelbuffer.out" \
    -framework Foundation -framework CoreVideo -framework IOSurface
run_one corevideo_displaylink "$here/corevideo/displaylink.m" "$here/corevideo/displaylink.out" -fblocks \
    -framework Foundation -framework CoreVideo
gl_found=
if [ -f "$top/sdk/usr/include/GL/gl.h" ] &&
        "$top/sdk/ferry-cc" -O1 -o "$build/opengl_probe" "$here/opengl/probe.c" -framework OpenGL \
            2> "$build/opengl_probe.cc.log" &&
        env -u WAYLAND_DISPLAY -u DISPLAY timeout 60 "$top/ferry" "$build/opengl_probe" 2> "$build/opengl_probe.err"
then
    gl_found=1
fi
if [ -n "$gl_found" ]; then
    run_one opengl_cgl "$here/opengl/cgl.m" "$here/opengl/cgl.out" -framework Foundation -framework OpenGL
    run_one opengl_iosurface "$here/opengl/iosurface.m" "$here/opengl/iosurface.out" -framework Foundation \
        -framework CoreVideo -framework IOSurface -framework OpenGL
    run_one opengl_view "$here/opengl/view.m" "$here/opengl/view.out" -framework Cocoa -framework OpenGL
    run_one opengl_kicad_gl "$here/opengl/kicad_gl.m" "$here/opengl/kicad_gl.out" -framework Cocoa -framework OpenGL
    # (1.361) a 32-bit depth buffer asked for, and OpenGL found through its bundle (Natron)
    run_one opengl_qt4_gl "$here/opengl/qt4_gl.m" "$here/opengl/qt4_gl.out" -framework Foundation -framework OpenGL
    run_one opengl_layer "$here/opengl/layer.m" "$here/opengl/layer.out" -framework Cocoa -framework QuartzCore \
        -framework OpenGL
    # NSOpenGLLayer as Gephi's graph view draws through JOGL, and JOGL's
    # context letting go of its view (freemac 1.375)
    run_one opengl_gephi_layer "$here/opengl/gephi_layer.m" "$here/opengl/gephi_layer.out" -framework Cocoa \
        -framework QuartzCore -framework OpenGL -framework CFNetwork
    # GLUT's stroke font, as OpenToonz labels its cameras (freemac 1.391)
    run_one opengl_glut "$here/opengl/glut.m" "$here/opengl/glut.out" -framework Foundation -framework OpenGL \
        -framework GLUT
else
    echo "skip opengl_cgl, opengl_iosurface, opengl_view, opengl_kicad_gl, opengl_qt4_gl, opengl_layer, opengl_gephi_layer, opengl_glut (need OpenGL through EGL, as Mesa's libEGL.so.1 and llvmpipe give, and its headers, from libgl-dev)"
fi
run_one opengl_missing "$here/opengl/missing.m" "$here/opengl/missing.out" -framework Cocoa -framework QuartzCore \
    -framework CoreVideo -framework OpenGL
webkit_message opengl_missing "^ferry: this program draws with OpenGL, and this system's OpenGL (libEGL.so.1, Mesa) isn't installed$"
# Metal command buffers of two queues: one committed after another sees
# what that one wrote, and one waiting for an event isn't held back by it
# (freemac 1.NEXT, Logisim-evolution); no shaders, so no compiler needed
run_one metal_queues "$here/metal/queues.m" "$here/metal/queues.out" -fobjc-arc -fblocks -framework Foundation \
    -framework Metal
# (1.277) a texture on an IOSurface is the surface's memory, as Flutter shows what it draws
run_one metal_iosurface "$here/metal/iosurface.m" "$here/metal/iosurface.out" -fobjc-arc -framework Foundation \
    -framework Metal -framework IOSurface
# Metal: the shader compiler (metal/tests), then a device,
# shaders compiled from source, drawing (a depth test, indexed drawing, a
# sampled texture), a compute kernel and blits, read back; and a
# CAMetalLayer view drawn from the main thread and another, read back
metal_tools() { command -v clang && { command -v ld64.lld || ls /usr/bin/ld64.lld-* /usr/lib/llvm-*/bin/ld64.lld; }; }
if metal_tools > /dev/null 2>&1 && \
        sh "$top/metal/tests/run.sh" > "$build/metal_mslc.log" 2>&1; then
    echo "ok   metal_mslc"; pass=$((pass + 1))
    run_one metal_draw "$here/metal/draw.m" "$here/metal/draw.out" -fobjc-arc -fblocks -framework Foundation \
        -framework Metal
    run_one metal_lanes "$here/metal/lanes.m" "$here/metal/lanes.out" -fobjc-arc -fblocks -framework Foundation \
        -framework Metal
    run_one metal_layer "$here/metal/layer.m" "$here/metal/layer.out" -fobjc-arc -fblocks -framework Cocoa \
        -framework Metal -framework QuartzCore
    # MetalKit's MTKView and MTKTextureLoader, as UTM's VM window uses them (freemac 1.310)
    run_one metal_mtkview "$here/metal/mtkview.m" "$here/metal/mtkview.out" -fobjc-arc -fblocks -framework Cocoa \
        -framework Metal -framework MetalKit -framework QuartzCore
    # Metal on the graphics card (freemac 1.NEXT, step G1): the kernels on
    # the processor; ferry-gpuc and Ferry's Vulkan declarations; then the
    # same kernels on this system's Vulkan, which must print the same and
    # run every one of the four on the card
    run_one metal_gpu "$here/metal/gpu.m" "$here/metal/gpu.out" -fobjc-arc -fblocks -framework Foundation \
        -framework Metal
    # what ferry-airc reads from a precompiled library's constant samplers
    # (freemac 1.368: Ghostty's text is sampled in pixel coordinates)
    if python3 -I "$here/metal/airc_samplers.py" "$top/metal/ferry-airc" > "$build/airc_samplers.txt" 2>&1 &&
            cmp -s "$build/airc_samplers.txt" "$here/metal/airc_samplers.out"; then
        echo "ok   metal_airc_samplers"; pass=$((pass + 1))
    else
        echo "FAIL metal_airc_samplers"; diff "$here/metal/airc_samplers.out" "$build/airc_samplers.txt" | sed 's/^/    /'
        fail=$((fail + 1))
    fi
    # a precompiled library (a .metallib) built here from LLVM IR written
    # by hand (tests/metal/air, llvm-as), its shaders rebuilt by ferry-airc
    # and run on the processor and, where there is Vulkan, on the card
    rm -f "$build/air.metallib"
    if python3 "$here/tools/make_metallib.py" "$build/air.metallib" "$here/metal/air/kernel.ll" \
            "$here/metal/air/draw.ll" > "$build/air.metallib.log" 2>&1; then
        run_one metal_gpuair "$here/metal/gpuair.m" "$here/metal/gpuair.out" -fobjc-arc -fblocks \
            -framework Foundation -framework Metal
    else
        echo "skip metal_gpuair (needs llvm-as, package llvm)"
    fi
    if sh "$top/metal/tests/gpu.sh" > "$build/metal_gpuc.log" 2>&1; then
        echo "ok   metal_gpuc"; pass=$((pass + 1))
    else
        echo "FAIL metal_gpuc"; sed 's/^/    /' "$build/metal_gpuc.log"; fail=$((fail + 1))
    fi
    if command -v glslangValidator > /dev/null 2>&1 && ldconfig -p 2>/dev/null | grep -q 'libvulkan\.so\.1 ' && \
            ls /usr/share/vulkan/icd.d/*.json > /dev/null 2>&1; then
        run_one metal_gpu_vulkan "$here/metal/gpu.m" "$here/metal/gpu.out" -fobjc-arc -fblocks \
            -framework Foundation -framework Metal
        ran=$(grep -c ' ran on ' "$build/metal_gpu_vulkan.err" || true)
        if [ "$ran" = 4 ]; then
            echo "ok   metal_gpu_vulkan_ran ($(sed -n 's/^Metal: Metal runs .* on \(.*\)$/\1/p' "$build/metal_gpu_vulkan.err"))"
            pass=$((pass + 1))
        else
            echo "FAIL metal_gpu_vulkan_ran ($ran of 4 kernels ran on the card)"
            sed 's/^/    stderr: /' "$build/metal_gpu_vulkan.err"; fail=$((fail + 1))
        fi
        # drawing (step G3): each scene drawn on the processor and on the
        # card, compared pixel by pixel; all six pipelines must draw on the card
        run_one metal_gpudraw "$here/metal/gpudraw.m" "$here/metal/gpudraw.out" -fobjc-arc -fblocks \
            -framework Foundation -framework Metal
        drew=$(grep -c ' drew on ' "$build/metal_gpudraw.err" || true)
        if [ "$drew" = 6 ]; then
            echo "ok   metal_gpudraw_drew"; pass=$((pass + 1))
        else
            echo "FAIL metal_gpudraw_drew ($drew of 6 pipelines drew on the card)"
            sed 's/^/    stderr: /' "$build/metal_gpudraw.err"; fail=$((fail + 1))
        fi
        # a precompiled library's shaders (step G2): a kernel and three
        # drawings, compared with the processor; all four must run on the card
        if [ -s "$build/air.metallib" ]; then
            ran=$(grep -c -e ' ran on ' -e ' drew on ' "$build/metal_gpuair.err" || true)
            if [ "$ran" = 4 ]; then
                echo "ok   metal_gpuair_ran"; pass=$((pass + 1))
            else
                echo "FAIL metal_gpuair_ran ($ran of 4 ran on the card)"
                sed 's/^/    stderr: /' "$build/metal_gpuair.err"; fail=$((fail + 1))
            fi
        fi
    else
        echo "skip metal_gpu_vulkan, metal_gpudraw, metal_gpuair_ran (need Vulkan, a Vulkan driver and glslangValidator)"
    fi
elif ! metal_tools > /dev/null 2>&1; then
    echo "skip metal_mslc, metal_draw, metal_lanes, metal_layer, metal_gpu (Metal's shaders need clang and lld)"
else
    echo "FAIL metal_mslc"; sed 's/^/    /' "$build/metal_mslc.log"; fail=$((fail + 1))
fi
# Screen capture (freemac 1.238, Ferry 0.62.0), as OBS Studio's
# mac-capture plugin uses it: Core Media's sample buffers and
# ScreenCaptureKit with no display, then ScreenCaptureKit, CGDisplayStream
# and the window list's pictures on an X display of the test's own
# (screencapture/capture_test.sh), read through XShm and without it, with
# the sound the null audio device plays
run_one screencapture_coremedia "$here/screencapture/coremedia.m" "$here/screencapture/coremedia.out" -fobjc-arc \
    -fblocks -framework Foundation -framework ScreenCaptureKit -framework CoreMedia -framework CoreVideo \
    -framework ApplicationServices
if ! command -v Xvfb > /dev/null 2>&1; then
    echo "skip screencapture_x11, screencapture_x11_noshm (need Xvfb)"
elif ! "$top/sdk/ferry-cc" -O1 -fobjc-arc -fblocks -o "$build/screencapture" "$here/screencapture/capture.m" \
        -framework Cocoa -framework ScreenCaptureKit -framework CoreMedia -framework CoreVideo -framework IOSurface \
        -framework AudioToolbox \
        2> "$build/screencapture.cc.log"; then
    echo "FAIL screencapture (did not compile)"; sed 's/^/    /' "$build/screencapture.cc.log"; fail=$((fail + 1))
else
    for name in screencapture_x11 screencapture_x11_noshm; do
        mode=; [ "$name" = screencapture_x11_noshm ] && mode=no-shm
        sh "$here/screencapture/capture_test.sh" "$top/ferry" "$build/screencapture" "$build/home_$name" $mode \
            > "$build/$name.got" 2> "$build/$name.err"
        echo "exit=$?" >> "$build/$name.got"
        if diff -u "$here/screencapture/capture.out" "$build/$name.got" > "$build/$name.diff"; then
            echo "ok   $name"; pass=$((pass + 1))
        else
            echo "FAIL $name"; sed 's/^/    /' "$build/$name.diff"; sed 's/^/    stderr: /' "$build/$name.err"
            fail=$((fail + 1))
        fi
    done
fi
# Recording the screen to a movie file (freemac 1.291, Ferry 0.114.0), as
# Kap's recorder does, encoded by the system's FFmpeg (libavcodec 59 to 62)
if ! command -v Xvfb > /dev/null 2>&1; then
    echo "skip screencapture_record (needs Xvfb)"
elif ! ldconfig -p 2> /dev/null | grep -qE 'libavcodec\.so\.(59|6[0-2]) '; then
    echo "skip screencapture_record (needs the system's FFmpeg, libavcodec 59 to 62)"
elif ! "$top/sdk/ferry-cc" -O1 -fobjc-arc -fblocks -o "$build/screencapture_record" "$here/screencapture/record.m" \
        -framework Foundation -framework AVFoundation -framework CoreMedia -framework ApplicationServices \
        2> "$build/screencapture_record.cc.log"; then
    echo "FAIL screencapture_record (did not compile)"; sed 's/^/    /' "$build/screencapture_record.cc.log"
    fail=$((fail + 1))
else
    sh "$here/screencapture/record_test.sh" "$top/ferry" "$build/screencapture_record" "$build/home_screencapture_record" \
        > "$build/screencapture_record.got" 2> "$build/screencapture_record.err"
    echo "exit=$?" >> "$build/screencapture_record.got"
    if diff -u "$here/screencapture/record.out" "$build/screencapture_record.got" > "$build/screencapture_record.diff"; then
        echo "ok   screencapture_record"; pass=$((pass + 1))
    else
        echo "FAIL screencapture_record"; sed 's/^/    /' "$build/screencapture_record.diff"
        sed 's/^/    stderr: /' "$build/screencapture_record.err"; fail=$((fail + 1))
    fi
fi
# Screen capture on Wayland (freemac 1.240, Ferry 0.64.0): the ScreenCast
# portal (a fake one on a private session bus) and PipeWire (a private
# daemon, with test producers in the compositor's place), with no X display
# (screencapture/portal_test.sh)
portal_python=
for p in python3 python3.13 python3.12 python3.11; do
    if command -v "$p" > /dev/null 2>&1 && "$p" -c 'from gi.repository import Gio' > /dev/null 2>&1; then
        portal_python=$p; break
    fi
done
portal_need=
for t in pipewire wireplumber dbus-daemon cc pkg-config; do
    command -v "$t" > /dev/null 2>&1 || portal_need="$portal_need $t"
done
[ -z "$portal_need" ] && ! pkg-config --exists libpipewire-0.3 && portal_need=" libpipewire-0.3's headers"
[ -z "$portal_python" ] && portal_need="$portal_need Python's gi"
if [ -n "$portal_need" ]; then
    echo "skip screencapture_portal (need$portal_need)"
elif ! cc -o "$build/pw_producer" "$here/screencapture/pw_producer.c" $(pkg-config --cflags --libs libpipewire-0.3) \
        2> "$build/pw_producer.cc.log" ||
     ! "$top/sdk/ferry-cc" -O1 -fobjc-arc -fblocks -o "$build/screencapture_portal" "$here/screencapture/portal.m" \
        -framework Foundation -framework ScreenCaptureKit -framework CoreMedia -framework CoreVideo \
        -framework ApplicationServices 2>> "$build/pw_producer.cc.log"; then
    echo "FAIL screencapture_portal (did not compile)"; sed 's/^/    /' "$build/pw_producer.cc.log"; fail=$((fail + 1))
else
    name=screencapture_portal
    sh "$here/screencapture/portal_test.sh" "$top/ferry" "$build/screencapture_portal" "$build/pw_producer" \
        "$build/home_$name" "$portal_python" > "$build/$name.got" 2> "$build/$name.err"
    echo "exit=$?" >> "$build/$name.got"
    if diff -u "$here/screencapture/portal.out" "$build/$name.got" > "$build/$name.diff"; then
        echo "ok   $name"; pass=$((pass + 1))
    else
        echo "FAIL $name"; sed 's/^/    /' "$build/$name.diff"; sed 's/^/    stderr: /' "$build/$name.err"
        fail=$((fail + 1))
    fi
fi
# Swift programs, and Ferry's SwiftUI (freemac 1.227); skipped without a
# Swift toolchain or Swift's runtime built for Ferry
. "$here/swift/run.sh"
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
