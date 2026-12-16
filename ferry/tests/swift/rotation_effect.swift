// SPDX-License-Identifier: GPL-3.0-or-later
//
// rotationEffect and turned views (freemac 1.424). A turned view is drawn
// turned about its anchor while the views around it stay where they
// were: its frame and bounds keep its own size, and AppKit's
// frameCenterRotation says the angle it is turned by about its middle. A click
// reaches it where it shows, not where it would be unturned, and a view
// turned back to 0 is upright again. AppKit's own views turn the same
// way with frameCenterRotation, and CGAffineTransform's helpers work
// from Swift. A symbol drawn from the theme keeps its way up. Before,
// Ferry drew every turned view upright, and the theme's arrows upside
// down.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

final class Log { static var lines: [String] = [] }
func log(_ s: String) { Log.lines.append(s) }

struct Panel: View {
    @State private var open = false
    var body: some View {
        VStack(spacing: 20) {
            Text(verbatim: "upright").frame(width: 100, height: 20)
            Color.blue.frame(width: 120, height: 20)
                .onTapGesture { log("bar tapped") }
                .rotationEffect(.degrees(90))
            Text(verbatim: "tilted").frame(width: 60, height: 20).rotationEffect(.degrees(-30))
            Text(verbatim: "corner").frame(width: 60, height: 20).rotationEffect(.degrees(45), anchor: .topLeading)
            Button(open ? "open" : "shut") { open.toggle(); log(open ? "opened" : "shut") }
                .rotationEffect(.degrees(open ? 180 : 0))
        }
        .frame(width: 300, height: 360)
    }
}

let host = NSHostingView(rootView: Panel())
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 360), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.15)); host.layoutSubtreeIfNeeded()

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
let height = host.bounds.height
func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
    let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: height - y), modifierFlags: [], timestamp: 0,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                               clickCount: 1, pressure: 1)!
    window.send(e)
}
func click(_ x: CGFloat, _ y: CGFloat) { send(.leftMouseDown, x, y); send(.leftMouseUp, x, y) }
// a view's frame from the panel's top left, the size it draws in and its angle
func top(_ v: NSView) -> String {
    let r = v.frame
    let y = host.isFlipped ? r.minY : height - r.maxY
    return "\(Int(r.minX.rounded())),\(Int(y.rounded())) \(Int(r.width.rounded()))x\(Int(r.height.rounded()))"
        + " drawn in \(Int(v.bounds.width))x\(Int(v.bounds.height)) turned \(Int(v.frameCenterRotation.rounded()))"
}
func field(_ s: String) -> NSView? { all(host).first { ($0 as? NSTextField)?.stringValue == s } }
func button() -> NSButton? { all(host).compactMap { $0 as? NSButton }.first { $0.title == "open" || $0.title == "shut" } }
func bar() -> NSView? { all(host).first { v in !(v is NSControl) && v.bounds.width == 120 && v.bounds.height == 20 } }
func step(_ what: String, _ body: () -> Void) {
    Log.lines = []
    body()
    RunLoop.main.run(until: Date().addingTimeInterval(0.1)); host.layoutSubtreeIfNeeded()
    print("\(what): \(Log.lines.isEmpty ? "nothing" : Log.lines.joined(separator: "; "))")
}
func centre(_ v: NSView) -> (CGFloat, CGFloat) {
    let r = v.frame
    return (r.midX, host.isFlipped ? r.midY : height - r.midY)
}

for s in ["upright", "tilted", "corner"] { print("\(s): \(field(s).map(top) ?? "none")") }
print("bar: \(bar().map(top) ?? "none")")
print("button: \(button().map(top) ?? "none")")

// the bar stands upright now: a click 45 above its middle reaches it,
// one 45 to the right of it does not
let (bx, by) = centre(bar()!)
step("click 45 above the bar's middle") { click(bx, by - 45) }
step("click 45 right of the bar's middle") { click(bx + 45, by) }

let (cx, cy) = centre(button()!)
step("click the button") { click(cx, cy) }
print("button: \(button().map(top) ?? "none")")
step("click it upside down") { click(cx, cy) }
print("button: \(button().map(top) ?? "none")")

// an AppKit view turned with frameCenterRotation
final class Box: NSView {
    override func mouseDown(_ event: NSEvent) { log("box") }
}
let plain = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
let box = Box(frame: NSRect(x: 40, y: 90, width: 120, height: 20))
plain.addSubview(box)
box.frameCenterRotation = 90
print("box: frame \(Int(box.frame.minX)),\(Int(box.frame.minY)) \(Int(box.frame.width))x\(Int(box.frame.height)), turned \(Int(box.frameCenterRotation)), bounds \(Int(box.bounds.width))x\(Int(box.bounds.height))")
print("hit 45 above its middle: \(plain.hitTest(NSPoint(x: 100, y: 145)) === box ? "box" : "nothing")")
print("hit 45 right of its middle: \(plain.hitTest(NSPoint(x: 145, y: 100)) === box ? "box" : "nothing")")
let p = box.convert(NSPoint(x: 0, y: 0), to: plain)
print("its corner in the parent: \(Int(p.x.rounded())),\(Int(p.y.rounded()))")
box.frameCenterRotation = 0
print("hit 45 right after turning back: \(plain.hitTest(NSPoint(x: 145, y: 100)) === box ? "box" : "nothing")")

// CGAffineTransform from Swift
let t = CGAffineTransform(translationX: 10, y: 0).rotated(by: .pi / 2)
let q = CGPoint(x: 1, y: 0).applying(t)
print("turned point: \(Int(q.x.rounded())),\(Int(q.y.rounded()))")
let back = q.applying(t.inverted())
print("and back: \(Int(back.x.rounded())),\(Int(back.y.rounded()))")
let box2 = CGRect(x: 0, y: 0, width: 4, height: 2).applying(CGAffineTransform(rotationAngle: .pi / 2))
print("turned rect: \(Int(box2.width.rounded()))x\(Int(box2.height.rounded()))")
print("identity: \(CGAffineTransform.identity.isIdentity) \(t.isIdentity)")

// a symbol from the theme keeps its way up: arrow.up's ink is narrow at
// the top and wide at the bottom
if let img = NSImage(systemSymbolName: "arrow.up", accessibilityDescription: nil) {
    let canvas = NSImage(size: NSSize(width: 40, height: 40))
    canvas.lockFocus()
    img.draw(in: NSRect(x: 0, y: 0, width: 40, height: 40))
    canvas.unlockFocus()
    if let tiff = canvas.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
        // a bitmap's rows run from the top down
        var rows: [Int] = []
        for y in 0..<40 {
            var n = 0
            for x in 0..<40 where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 { n += 1 }
            if n > 0 { rows.append(n) }
        }
        if let first = rows.first, let last = rows.last {
            print("arrow.up: \(first < last ? "points up" : "points down")")
        } else { print("arrow.up: no ink") }
    } else { print("arrow.up: no bitmap") }
}
