// SPDX-License-Identifier: GPL-3.0-or-later
//
// SwiftUI scroll views that scroll (freemac 1.413): a turn of the wheel
// over one moves what is in it, no further than its ends; what moves out
// of it is clipped, hidden once wholly outside, and takes no clicks where
// it doesn't show, which go to what is there instead. CodeEdit's settings
// pages are grouped forms longer than the window, whose ends were out of
// reach until 1.413. The wheel turns are made as an app makes them, with
// CGEventCreateScrollWheelEvent, and NSEvent(cgEvent:).
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

final class Model: ObservableObject {
    @Published var clicked = "none"
}

struct Rows: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(spacing: 0) {
            Button("Header") { m.clicked = "Header" }
                .frame(height: 40)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(0..<40, id: \.self) { i in
                        Button("Row \(i)") { m.clicked = "Row \(i)" }
                            .frame(height: 30)
                    }
                }
            }
            .frame(height: 200)
        }
    }
}

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
let model = Model()
let host = NSHostingView(rootView: Rows(m: model))
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 240), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
host.frame = NSRect(x: 0, y: 0, width: 300, height: 240)
func settle() { host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.1)); host.layoutSubtreeIfNeeded() }
settle()

func button(_ title: String) -> NSButton? {
    all(host).compactMap { $0 as? NSButton }.first { $0.title == title }
}
func top(_ title: String) -> CGFloat {
    guard let b = button(title) else { return .nan }
    return b.convert(b.bounds, to: host).minY
}
/// A turn of the wheel at a point in the host, lines up the screen
/// positive, made as an app makes one. Its point is on the screen, top
/// down; the window is at the screen's corner, unshown.
func wheel(_ lines: Int32, at p: CGPoint) -> NSEvent? {
    let cg = CGEventCreateScrollWheelEvent2(nil, CGScrollEventUnit(kCGScrollEventUnitLine), 1, lines, 0, 0)!.takeRetainedValue()
    let inWindow = host.convert(p, to: nil)
    let screen = (NSScreen.main ?? NSScreen.screens.first)?.frame ?? .zero
    CGEventSetLocation(cg, CGPoint(x: inWindow.x - screen.minX, y: screen.maxY - inWindow.y))
    return NSEvent(cgEvent: cg)
}
func turn(_ lines: Int32, at p: CGPoint) {
    guard let e = wheel(lines, at: p) else { print("no event"); return }
    host.scrollWheel(e)
    settle()
}

print("a wheel event from a CGEvent:", wheel(-2, at: .zero).map {
    "\($0.type == .scrollWheel) \($0.scrollingDeltaY) precise \($0.hasPreciseScrollingDeltas)"
} ?? "none")
let row0 = top("Row 0")
print("Row 0 starts under the header:", abs(row0 - 40) <= 2)
print("Row 30 is hidden:", button("Row 30")?.isHidden ?? false)
let middle = CGPoint(x: 150, y: 140)
turn(-3, at: middle)
print("three lines down moves it up 90:", row0 - top("Row 0"))
turn(-100, at: middle)
let lastBottom = top("Row 39") + 30
print("no further than its end:", abs(lastBottom - 240) <= 2, "Row 39 shows:", !(button("Row 39")?.isHidden ?? true))
print("Row 0 is hidden:", button("Row 0")?.isHidden ?? false)
// Row 32 lies partly under the header: a click on the header is the header's
let rowUnder = all(host).compactMap { $0 as? NSButton }.first { b in
    let r = b.convert(b.bounds, to: host)
    return !b.isHidden && r.minY < 40 && r.maxY > 30 && b.title.hasPrefix("Row")
}
print("a row reaches under the header:", rowUnder?.title ?? "none")
let hit = host.hitTest(host.convert(NSPoint(x: 150, y: 35), to: host.superview))
print("a click there is the header's:", (hit as? NSButton)?.title ?? String(describing: hit.map { type(of: $0) }))
turn(200, at: middle)
print("back at the top:", top("Row 0") == row0)
turn(5, at: CGPoint(x: 150, y: 20))
print("the wheel over the header moves nothing:", top("Row 0") == row0)
exit(0)
