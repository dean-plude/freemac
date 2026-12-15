// SPDX-License-Identifier: GPL-3.0-or-later
//
// A checkbox given less room than its caption wraps the caption under
// itself, as on a Mac (freemac 1.417), instead of running past the edge of
// its window and pushing the views beside it out too. With room it stays
// on one line; .fixedSize keeps it on one line whatever the room.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

struct Pane: View {
    @State var a = false
    @State var b = true
    @State var c = false
    @State var d = true
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Short", isOn: $a)
            Toggle("A checkbox with a caption that is rather long", isOn: $b)
            Toggle("Start at login with a long caption", isOn: $c).toggleStyle(.switch)
            Toggle("Kept on one line however long it is", isOn: $d).fixedSize()
        }
        .padding(12)
        .frame(width: 240)
    }
}

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
let host = NSHostingView(rootView: Pane())
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 200), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
window.setContentSize(host.fittingSize)
host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.15)); host.layoutSubtreeIfNeeded()

func frame(_ s: String) -> NSRect {
    guard let v = all(host).first(where: { ($0 as? NSButton)?.title == s || ($0 as? NSTextField)?.stringValue == s })
    else { return .zero }
    return v.convert(v.bounds, to: host)
}
func show(_ what: String, _ r: NSRect) { print(what, Int(r.minX), Int(r.minY), Int(r.width), Int(r.height)) }
let room = host.bounds.width - 12
show("short, one line:", frame("Short"))
let long = frame("A checkbox with a caption that is rather long")
show("long, wrapped to two lines:", long)
print("inside the window:", long.maxX <= room)
let sw = all(host).first { $0 is NSSwitch }.map { $0.convert($0.bounds, to: host) } ?? .zero
show("a switch's caption:", frame("Start at login with a long caption"))
print("its switch inside the window:", sw.maxX <= room)
show("fixed size, one line:", frame("Kept on one line however long it is"))
exit(0)
