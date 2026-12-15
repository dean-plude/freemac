// SPDX-License-Identifier: GPL-3.0-or-later
//
// Gestures (freemac 1.420). A drag gesture follows the mouse once it has
// moved its minimum distance, and is told where the mouse is, measured
// from the view's top left, as it moves and when it is let go; with no
// minimum it starts with the press. A double-tap gesture waits for the
// second click. simultaneousGesture and highPriorityGesture work as
// gesture does, and a button under a drag still takes its own click.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

final class Log { static var lines: [String] = [] }
func log(_ s: String) { Log.lines.append(s) }
func pt(_ p: CGPoint) -> String { "\(Int(p.x)),\(Int(p.y))" }

struct Pane: View {
    @State private var offset = CGSize.zero
    var body: some View {
        VStack(spacing: 10) {
            Rectangle().fill(.blue).frame(width: 100, height: 40)
                .gesture(DragGesture()
                    .onChanged { v in log("drag \(pt(v.startLocation)) to \(pt(v.location))") }
                    .onEnded { v in offset = v.translation; log("dropped, moved \(Int(v.translation.width)),\(Int(v.translation.height))") })
            Rectangle().fill(.green).frame(width: 100, height: 40)
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in log("pressed at \(pt(v.location))") })
            Rectangle().fill(.orange).frame(width: 100, height: 40)
                .onTapGesture(count: 2) { log("double tapped") }
            Rectangle().fill(.red).frame(width: 100, height: 40)
                .simultaneousGesture(TapGesture().onEnded { log("tapped alongside") })
            ZStack {
                Rectangle().fill(.gray)
                Button("Inside") { log("button clicked") }
            }
            .frame(width: 100, height: 40)
            .gesture(DragGesture().onEnded { _ in log("dragged around the button") })
            Text(verbatim: "moved \(Int(offset.width))")
        }
        .padding(10)
    }
}

let host = NSHostingView(rootView: Pane())
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 300), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
window.setContentSize(host.fittingSize)
host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.15)); host.layoutSubtreeIfNeeded()

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
let height = host.bounds.height
// a point given from the window's top left, in the window's own coordinates
func at(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: height - y) }
func send(_ type: NSEvent.EventType, _ p: NSPoint, clicks: Int = 1) {
    let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: 0,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                               clickCount: clicks, pressure: 1)!
    window.send(e)
}
func click(_ x: CGFloat, _ y: CGFloat, clicks: Int = 1) {
    send(.leftMouseDown, at(x, y), clicks: clicks); send(.leftMouseUp, at(x, y), clicks: clicks)
}
func step(_ what: String, _ body: () -> Void) {
    Log.lines = []
    body()
    RunLoop.main.run(until: Date().addingTimeInterval(0.1)); host.layoutSubtreeIfNeeded()
    print("\(what): \(Log.lines.isEmpty ? "nothing" : Log.lines.joined(separator: "; "))")
}

// rows at y 10, 60, 110, 160, 210 (40 tall, 10 apart), each 100 wide, centred
let x0 = (host.bounds.width - 100) / 2
step("small move") { send(.leftMouseDown, at(x0 + 20, 20)); send(.leftMouseDragged, at(x0 + 24, 22)); send(.leftMouseUp, at(x0 + 24, 22)) }
step("drag") {
    send(.leftMouseDown, at(x0 + 20, 20))
    send(.leftMouseDragged, at(x0 + 40, 25))
    send(.leftMouseDragged, at(x0 + 60, 30))
    send(.leftMouseUp, at(x0 + 60, 30))
}
print(all(host).compactMap { ($0 as? NSTextField)?.stringValue }.joined(separator: ", "))
step("press with no distance") { click(x0 + 5, 75) }
step("one click on the double tap") { click(x0 + 50, 130) }
step("double click") { click(x0 + 50, 130); send(.leftMouseDown, at(x0 + 50, 130), clicks: 2); send(.leftMouseUp, at(x0 + 50, 130), clicks: 2) }
step("click alongside") { click(x0 + 50, 180) }
step("click the button") { click(x0 + 50, 230) }
step("drag beside the button") {
    send(.leftMouseDown, at(x0 + 3, 213)); send(.leftMouseDragged, at(x0 + 40, 240)); send(.leftMouseUp, at(x0 + 40, 240))
}
