// SPDX-License-Identifier: GPL-3.0-or-later
//
// More gestures (freemac 1.421). @GestureState follows a drag through
// updating and goes back when it ends; a press held for its time acts,
// one let go too soon or moved away doesn't, and onLongPressGesture is
// told as the press starts and stops; a held press sequenced before a
// drag drags only once held; simultaneously and exclusively combine two
// gestures; a spatial tap is told where it was; map turns a value into
// another; pinches and turns, which a mouse doesn't make, load.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

final class Log { static var lines: [String] = [] }
func log(_ s: String) { Log.lines.append(s) }

struct Pane: View {
    @GestureState private var lift = CGSize.zero
    @GestureState private var holding = false
    @State private var moved = CGSize.zero
    var body: some View {
        VStack(spacing: 10) {
            Rectangle().fill(.blue).frame(width: 100, height: 40)
                .gesture(DragGesture()
                    .updating($lift) { v, state, _ in state = v.translation; log("lifted \(Int(v.translation.width))") }
                    .onEnded { v in moved = v.translation; log("ended") })
            Rectangle().fill(.green).frame(width: 100, height: 40)
                .onLongPressGesture(minimumDuration: 0.3, perform: { log("held") },
                                    onPressingChanged: { log("pressing \($0)") })
            Rectangle().fill(.orange).frame(width: 100, height: 40)
                .gesture(LongPressGesture(minimumDuration: 0.3).sequenced(before: DragGesture(minimumDistance: 0))
                    .updating($holding) { v, state, _ in
                        switch v {
                        case .first(true): log("press")
                        case .second(true, let d): log("drag \(Int(d?.translation.width ?? 0))")
                        default: break
                        }
                        state = true
                    }
                    .onEnded { v in if case .second(true, let d?) = v { log("sequence ended at \(Int(d.translation.width))") } })
            Rectangle().fill(.red).frame(width: 100, height: 40)
                .gesture(TapGesture().simultaneously(with: SpatialTapGesture())
                    .onEnded { v in log("together: tap \(v.first != nil), spot \(v.second.map { "\(Int($0.location.x)),\(Int($0.location.y))" } ?? "none")") })
            Rectangle().fill(.purple).frame(width: 100, height: 40)
                .gesture(TapGesture(count: 2).map { "two" }.exclusively(before: TapGesture().map { "one" })
                    .onEnded { v in
                        if case .first(let s) = v { log("exclusive \(s)") } else if case .second(let s) = v { log("exclusive \(s)") }
                    })
            Rectangle().fill(.gray).frame(width: 100, height: 40)
                .onTapGesture(count: 1) { (p: CGPoint) in log("tapped at \(Int(p.x)),\(Int(p.y))") }
                .gesture(MagnifyGesture().onChanged { _ in log("pinched") }.simultaneously(with: RotateGesture()))
            Text(verbatim: "lift \(Int(lift.width)) holding \(holding) moved \(Int(moved.width))").frame(width: 260)
        }
        .padding(10)
    }
}

let host = NSHostingView(rootView: Pane())
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 360), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
window.setContentSize(host.fittingSize)
host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.15)); host.layoutSubtreeIfNeeded()

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
let height = host.bounds.height
func at(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: height - y) }
func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, clicks: Int = 1) {
    let e = NSEvent.mouseEvent(with: type, location: at(x, y), modifierFlags: [], timestamp: 0,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                               clickCount: clicks, pressure: 1)!
    window.send(e)
}
func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)); host.layoutSubtreeIfNeeded() }
func label() -> String { all(host).compactMap { ($0 as? NSTextField)?.stringValue }.joined(separator: ", ") }
func step(_ what: String, _ body: () -> Void) {
    Log.lines = []
    body()
    wait(0.1)
    print("\(what): \(Log.lines.isEmpty ? "nothing" : Log.lines.joined(separator: "; "))")
}

// rows at y 10, 60, 110, 160, 210, 260 (40 tall, 10 apart), each 100 wide, centred
let x0 = (host.bounds.width - 100) / 2
step("drag with a gesture state") {
    send(.leftMouseDown, x0 + 20, 20); send(.leftMouseDragged, x0 + 40, 22)
    wait(0.1); print("  while dragging: \(label())")
    send(.leftMouseDragged, x0 + 50, 22); send(.leftMouseUp, x0 + 50, 22)
}
print("  after: \(label())")
step("press let go too soon") { send(.leftMouseDown, x0 + 50, 80); wait(0.1); send(.leftMouseUp, x0 + 50, 80) }
step("press held") { send(.leftMouseDown, x0 + 50, 80); wait(0.8); send(.leftMouseUp, x0 + 50, 80) }
step("press moved away") { send(.leftMouseDown, x0 + 50, 80); send(.leftMouseDragged, x0 + 90, 95); wait(0.8); send(.leftMouseUp, x0 + 90, 95) }
step("drag before the hold") { send(.leftMouseDown, x0 + 20, 130); send(.leftMouseDragged, x0 + 25, 130); send(.leftMouseUp, x0 + 25, 130) }
step("hold, then drag") {
    send(.leftMouseDown, x0 + 20, 130); wait(0.8)
    send(.leftMouseDragged, x0 + 50, 130)
    wait(0.1); print("  while dragging: \(label())")
    send(.leftMouseUp, x0 + 50, 130)
}
print("  after: \(label())")
step("tap both together") { send(.leftMouseDown, x0 + 30, 175); send(.leftMouseUp, x0 + 30, 175) }
step("one click on the exclusive pair") { send(.leftMouseDown, x0 + 50, 230); send(.leftMouseUp, x0 + 50, 230) }
step("double click on the exclusive pair") { send(.leftMouseDown, x0 + 50, 230, clicks: 2); send(.leftMouseUp, x0 + 50, 230, clicks: 2) }
step("tap told where") { send(.leftMouseDown, x0 + 12, 290); send(.leftMouseUp, x0 + 12, 290) }
