#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Ferry's osascript (src/osascript.c, freemac 1.326), in a home folder of its
# own, with stand-ins for the programs it runs: pkexec (administrator
# privileges), notify-send, wl-copy and wl-paste (the clipboard), wpctl (the
# volume), freemac-script-dialog (display dialog, choose from list), and
# Wayfire with Strata (tests/tools/fake_wayfire.py) for System Events'
# keystrokes, which an app the user hasn't allowed may not send.
#
#   osascript_test.sh FERRY PROGRAM HOME
#
# PROGRAM is launch/osascript.c, a Mac program that runs osascript.
set -u
ferry=$1; exe=$2; home=$3
here=$(cd "$(dirname "$0")/.." && pwd)
rm -rf "$home"; mkdir -p "$home/bin" "$home/config"
bin=$home/bin
cat > "$bin/pkexec" << 'END'
#!/bin/sh
echo "pkexec $*" >> "$HOME/calls.log"
exec "$@"
END
cat > "$bin/notify-send" << 'END'
#!/bin/sh
for a; do printf '[%s] ' "$a"; done >> "$HOME/calls.log"; echo >> "$HOME/calls.log"
END
cat > "$bin/wl-copy" << 'END'
#!/bin/sh
cat > "$HOME/clipboard"
END
cat > "$bin/wl-paste" << 'END'
#!/bin/sh
cat "$HOME/clipboard" 2> /dev/null
END
cat > "$bin/wpctl" << 'END'
#!/bin/sh
echo "wpctl $*" >> "$HOME/calls.log"
[ "$1" = get-volume ] && echo "Volume: 0.40"
exit 0
END
cat > "$bin/dialog" << 'END'
#!/bin/sh
request=$(cat)
echo "dialog $request" >> "$HOME/calls.log"
case $request in
    *'"kind": "list"'*) echo '{"items": ["Two"]}' ;;
    *'"kind": "file"'*) echo '{"paths": ["/tmp/picked.txt"]}' ;;
    *'"kind": "folder"'*) echo '{"paths": ["/tmp"]}' ;;
    *'"kind": "save"'*) echo '{"paths": ["/tmp/Garden plan.md"]}' ;;
    *Quit*) echo '{"cancelled": true}' ;;
    *'"answer"'*) echo '{"button": "OK", "text": "Dean"}' ;;
    *) echo '{"button": "Later"}' ;;
esac
END
chmod +x "$bin"/*
osa() {
    env -u WAYLAND_DISPLAY -u WAYFIRE_SOCKET HOME="$home" XDG_CONFIG_HOME="$home/config" PATH="$bin:$PATH" \
        FERRY_OSA_DIALOG="$bin/dialog" "$ferry" --osascript "$@" 2>&1
    echo "  (exit $?)"
}

echo "== a Mac program runs it"
HOME="$home" PATH="$bin:$PATH" "$ferry" "$exe" 2>&1

echo "== the language"
osa -e 'set total to 0' -e 'repeat with i from 1 to 4' -e 'set total to total + i' -e 'end repeat' \
    -e 'set AppleScript'"'"'s text item delimiters to "-"' -e 'return (total as text) & ": " & ({"a", "b"} as text)'
osa -e 'on twice(x)' -e 'return x * 2' -e 'end twice' -e 'set r to {name:"Espanso", count:twice(21)}' -e 'count of r'
osa -e 'try' -e 'do shell script "echo broke >&2; exit 4"' -e 'on error m number n' -e 'return m & " " & n' -e 'end try'
osa -s s -e '{1, "two", 3.5, true, missing value}'
# OpenBoard's script for the Mac's on-screen keyboard (freemac 1.393): System
# Events is ended to start afresh, and menus it names on a path it doesn't take
osa -e 'do shell script "killall '"'"'System Events'"'"'"' -e 'return "ended"'
osa -e 'if application "No Such Keyboard" is running then' -e 'tell application "System Events"' \
    -e 'tell menu 1 of menu bar item 1 of menu bar 2 of application process "X"' -e 'click menu item (count menu items)' \
    -e 'end tell' -e 'end tell' -e 'end if' -e 'return "not reached"'
osa -e 'tell application "System Events" to count menu items of menu 1 of application process "X"'
osa -e 'text 1 thru 3 of "freemac" & character -1 of "freemac"'
osa -e 'set x to 1 +'
osa -l JavaScript -e '1'

echo "== administrator privileges"
osa -e 'do shell script "mkdir -p \"$HOME/usr-local-bin\" && echo made" with prompt "Espanso wants to add itself to the PATH" with administrator privileges'

echo "== notifications, the clipboard and the volume"
osa -e 'display notification "Your text was expanded" with title "Espanso" subtitle "Ready"'
osa -e 'set the clipboard to "copied"' -e 'the clipboard'
osa -e 'set volume output volume 75' -e 'output volume of (get volume settings)'

echo "== dialogs"
osa -e 'display dialog "Your name?" default answer "" buttons {"Cancel", "OK"} default button "OK"' \
    -e 'text returned of result'
osa -e 'button returned of (display dialog "Update now?" buttons {"Later", "Now"} with icon caution)'
osa -e 'display dialog "Quit?"'
osa -e 'choose from list {"One", "Two", "Three"} with prompt "Pick one"'
osa -e 'POSIX path of (choose file with prompt "A file")'
osa -e 'choose file with prompt "A file"'
# the Flutter file picker's save dialog (freemac 1.360, AppFlowy)
osa -e 'choose file name default name "Garden plan.md" default location "/tmp" with prompt "Export"'
sed 's/"app": "[^"]*"/"app": APP/' "$home/calls.log"
: > "$home/calls.log"

echo "== System Events, with Wayfire"
run=$(mktemp -d /tmp/ferry-osa.XXXXXX) || exit 1
sock="$run/wayfire.socket"
# --unreal-pids: the stand-in's own windows' pids must not name a real
# process here, or System Events lists it among the apps in front
XDG_RUNTIME_DIR="$run" python3 -I "$here/tools/fake_wayfire.py" "$sock" "$home/wayfire.log" --unreal-pids \
    2> "$home/fake.err" &
fake=$!
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do [ -S "$sock" ] && break; sleep 0.1; done
sleep 30 &
sleeper=$!
python3 -I - "$sock" "$sleeper" << 'END'
import json, socket, struct, sys
def call(method, data):
    s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1])
    m = json.dumps({"method": method, "data": data}).encode()
    s.sendall(struct.pack("<I", len(m)) + m)
    n = struct.unpack("<I", s.recv(4))[0]; s.recv(n); s.close()
call("fake/add-view", {"id": 30, "app-id": "sleep", "title": "Sleeping", "pid": int(sys.argv[2]),
                       "geometry": {"x": 0, "y": 0, "width": 100, "height": 100}})
call("window-rules/focus-view", {"id": 30})
END
# a Mac app, in its bundle, whose keystrokes need the user's say
app="$home/Typist.app"
mkdir -p "$app/Contents/MacOS"
cp "$exe" "$app/Contents/MacOS/typist"
cat > "$app/Contents/Info.plist" << 'END'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>org.freemac.test.typist</string>
    <key>CFBundleName</key>
    <string>Typist</string>
</dict>
</plist>
END
typist() {
    env -u WAYLAND_DISPLAY -u WAYFIRE_SOCKET HOME="$home" XDG_CONFIG_HOME= XDG_RUNTIME_DIR="$run" \
        FERRY_WAYFIRE_SOCKET="$sock" FERRY_ACCESS_ASKER="$here/appkit/fake_asker.sh" PATH="$bin:$PATH" \
        "$ferry" "$app/Contents/MacOS/typist" "$@" 2>&1
    echo "  (exit $?)"
}
typist 'tell application "System Events" to name of first process whose frontmost is true'
# Espanso's list of the apps in front: the stand-in sleeper is no app, so it has no bundle identifier
typist 'tell application "System Events"' 'set l to (bundle identifier of every process where background only is false)' \
    'end tell' 'l'
typist 'tell application "System Events" to name of every process whose name is "sleep"'
typist 'tell application "System Events"' 'set a to application process "sleep" exists' \
    'set b to application process "No Such Process" exists' 'end tell' '{a, b}'
typist 'tell application "System Events" to count (every process where background only is true)'
typist 'tell application "System Events" to keystroke "q" using {command down, control down}'
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30; do
    grep -q typist "$home/.config/freemac/window-control.json" 2> /dev/null && break; sleep 0.2
done
cat "$home/asker.log"
typist 'tell application "System Events" to keystroke "q" using {command down, control down}'
typist 'tell application "System Events"' 'keystroke "Hi!"' 'key code 36' 'end tell'
cat "$home/wayfire.log"
kill "$fake" "$sleeper" 2> /dev/null
wait "$fake" 2> /dev/null
rm -rf "$run"
