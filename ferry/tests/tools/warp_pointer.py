# SPDX-License-Identifier: GPL-3.0-or-later
# warp_pointer.py X Y: moves the X pointer to X,Y on $DISPLAY's root window
# (for appkit_x11_popup_focus and appkit_x11_tracking_rect).
import ctypes, sys
x11 = ctypes.CDLL('libX11.so.6')
x11.XOpenDisplay.restype = ctypes.c_void_p
x11.XDefaultRootWindow.restype = ctypes.c_ulong
d = ctypes.c_void_p(x11.XOpenDisplay(None))
if not d:
    sys.exit("can't open the display")
root = ctypes.c_ulong(x11.XDefaultRootWindow(d))
x11.XWarpPointer(d, ctypes.c_ulong(0), root, 0, 0, 0, 0, int(sys.argv[1]), int(sys.argv[2]))
x11.XSync(d, 0)
x11.XCloseDisplay(d)
