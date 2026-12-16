// SPDX-License-Identifier: GPL-3.0-or-later
//
// scaleEffect (freemac 1.422). A scaled view is drawn larger or smaller
// about its anchor while the views around it stay where they were: its
// frame grows or shrinks and its bounds keep its own size, so what is
// inside it is drawn to scale. A rounded corner inside it is scaled with
// it, a click on its grown part reaches it, a scale inside a scale
// multiplies, and a view whose scale goes back to 1 is drawn at its own
// size again. Before, Ferry drew every scaled view at its own size.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

final class Log { static var lines: [String] = [] }
func log(_ s: String) { Log.lines.append(s) }

struct Panel: View {
    @State private var big = false
    var body: some View {
        VStack(spacing: 10) {
            Text(verbatim: "plain").frame(width: 100, height: 20)
            Text(verbatim: "twice").frame(width: 100, height: 20).scaleEffect(2)
            Text(verbatim: "half").frame(width: 100, height: 20).scaleEffect(0.5, anchor: .topLeading)
            Text(verbatim: "inside").padding(4).background(Color.orange).cornerRadius(6)
                .scaleEffect(1.5).scaleEffect(2)
            Button("grow") { big.toggle(); log(big ? "grown" : "shrunk") }
                .scaleEffect(big ? 2 : 1)
            Text(verbatim: "mirrored").scaleEffect(x: -1, y: 1)
        }
        .frame(width: 300, height: 300)
    }
}

let host = NSHostingView(rootView: Panel())
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 300), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.15)); host.layoutSubtreeIfNeeded()

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
let height = host.bounds.height
func at(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: height - y) }
func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
    let e = NSEvent.mouseEvent(with: type, location: at(x, y), modifierFlags: [], timestamp: 0,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                               clickCount: 1, pressure: 1)!
    window.send(e)
}
// a view's frame from the panel's top left, and the size it draws in
func top(_ v: NSView) -> String {
    let r = v.convert(v.bounds, to: host)
    let y = host.isFlipped ? r.minY : height - r.maxY
    return "\(Int(r.minX)),\(Int(y)) \(Int(r.width))x\(Int(r.height)) drawn in \(Int(v.bounds.width))x\(Int(v.bounds.height))"
}
func field(_ s: String) -> NSView? { all(host).first { ($0 as? NSTextField)?.stringValue == s } }
func button() -> NSButton? { all(host).compactMap { $0 as? NSButton }.first { $0.title == "grow" } }
func step(_ what: String, _ body: () -> Void) {
    Log.lines = []
    body()
    RunLoop.main.run(until: Date().addingTimeInterval(0.1)); host.layoutSubtreeIfNeeded()
    print("\(what): \(Log.lines.isEmpty ? "nothing" : Log.lines.joined(separator: "; "))")
}

for s in ["plain", "twice", "half", "inside", "mirrored"] { print("\(s): \(field(s).map(top) ?? "none")") }
// the orange square behind "inside", scaled three times with its text
if let inside = field("inside") {
    let back = all(host).first { v in !(v is NSControl) && v.frame.contains(inside.frame) && v.frame != host.frame && v.bounds.width < v.frame.width }
    print("orange: \(back.map(top) ?? "none")")
    if let back, let clip = back._ferryClipPaths?.first { let b = clip.bounds; print("its rounded clip: \(Int(b.width))x\(Int(b.height))") }
}
print("button: \(button().map(top) ?? "none")")
let b0 = button()!.convert(button()!.bounds, to: host)
let right = b0.maxX + 10, middle = host.isFlipped ? b0.midY : height - b0.midY
step("click just right of the button") { send(.leftMouseDown, right, middle); send(.leftMouseUp, right, middle) }
step("click the button") { send(.leftMouseDown, b0.midX, middle); send(.leftMouseUp, b0.midX, middle) }
print("button: \(button().map(top) ?? "none")")
step("click its grown part") { send(.leftMouseDown, right, middle); send(.leftMouseUp, right, middle) }
print("button: \(button().map(top) ?? "none")")
