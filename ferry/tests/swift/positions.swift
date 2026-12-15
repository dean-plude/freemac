// SPDX-License-Identifier: GPL-3.0-or-later
//
// .position (freemac 1.420). A view placed with .position takes all the
// room it is given and puts its content's centre at the point; before,
// Ferry left it where its parent laid it out. A drag on such a view is
// measured in that room, as an app moving a note around a board expects,
// and only the view itself takes the drag. A tap on a picture reaches the
// picture's tap gesture (before, the picture kept the click).
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

final class Log { static var lines: [String] = [] }
func log(_ s: String) { Log.lines.append(s) }

struct Board: View {
    @State private var spot = CGPoint(x: 50, y: 30)
    @State private var stars = 0
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.white
            Rectangle().fill(.yellow).frame(width: 40, height: 20)
                .position(spot)
                .gesture(DragGesture().onChanged { v in spot = v.location; log("note at \(Int(v.location.x)),\(Int(v.location.y))") })
            Image(systemName: "star.fill").onTapGesture { stars += 1; log("star") }
                .position(x: 150, y: 30)
            Text(verbatim: "stars \(stars)").position(x: 100, y: 100)
        }
        .frame(width: 200, height: 120)
    }
}

let host = NSHostingView(rootView: Board())
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 120), styleMask: [],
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
// a view's frame from the board's top left
func top(_ v: NSView) -> String {
    let r = v.convert(v.bounds, to: host)
    let y = host.isFlipped ? r.minY : height - r.maxY
    return "\(Int(r.minX)),\(Int(y)) \(Int(r.width))x\(Int(r.height))"
}
func step(_ what: String, _ body: () -> Void) {
    Log.lines = []
    body()
    RunLoop.main.run(until: Date().addingTimeInterval(0.1)); host.layoutSubtreeIfNeeded()
    print("\(what): \(Log.lines.isEmpty ? "nothing" : Log.lines.joined(separator: "; "))")
}
func note() -> String {
    // the yellow rectangle: the one shape view 40 by 20
    all(host).first { $0.frame.width == 40 && $0.frame.height == 20 && !($0 is NSControl) }.map(top) ?? "none"
}

print("note: \(note())")
print("star: \(all(host).first { $0 is NSImageView }.map(top) ?? "none")")
print("text centre: \(all(host).first { $0 is NSTextField }.map { v -> String in let r = v.convert(v.bounds, to: host); let y = host.isFlipped ? r.midY : height - r.midY; return "\(Int(r.midX.rounded())),\(Int(y.rounded()))" } ?? "none")")
step("drag the empty board") { send(.leftMouseDown, 100, 80); send(.leftMouseDragged, 120, 90); send(.leftMouseUp, 120, 90) }
step("drag the note") { send(.leftMouseDown, 50, 30); send(.leftMouseDragged, 70, 50); send(.leftMouseDragged, 90, 60); send(.leftMouseUp, 90, 60) }
print("note: \(note())")
step("click the star") { send(.leftMouseDown, 150, 30); send(.leftMouseUp, 150, 30) }
print("text: \(all(host).compactMap { ($0 as? NSTextField)?.stringValue }.joined(separator: ", "))")
