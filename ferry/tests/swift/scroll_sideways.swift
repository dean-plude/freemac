// SPDX-License-Identifier: GPL-3.0-or-later
//
// SwiftUI scroll views that scroll sideways (freemac 1.414): a row of
// items wider than ScrollView(.horizontal) gets its full width, the view
// is as tall as the row, and a touchpad's sideways swipe moves it, no
// further than its ends. A mouse's wheel only turns up and down, so over
// a view that only goes sideways it moves that, as nothing there goes up
// and down. The events are made as an app makes them, with
// CGEventCreateScrollWheelEvent2, and NSEvent(cgEvent:).
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

struct Strip: View {
    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(0..<20, id: \.self) { i in
                        Button("Item \(i)") {}
                            .frame(width: 60, height: 30)
                    }
                }
            }
            Spacer()
        }
    }
}

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
let host = NSHostingView(rootView: Strip())
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
host.frame = NSRect(x: 0, y: 0, width: 300, height: 200)
func settle() { host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.1)); host.layoutSubtreeIfNeeded() }
settle()

func button(_ title: String) -> NSButton? {
    all(host).compactMap { $0 as? NSButton }.first { $0.title == title }
}
func frame(_ title: String) -> CGRect {
    guard let b = button(title) else { return .null }
    return b.convert(b.bounds, to: host)
}
/// A scroll event at a point in the host: lines from a mouse's wheel, or
/// points from a touchpad, up the screen or to the left positive.
func event(_ unit: Int32, down: Int32, across: Int32, at p: CGPoint) -> NSEvent? {
    let cg = CGEventCreateScrollWheelEvent2(nil, CGScrollEventUnit(unit), 2, down, across, 0)!.takeRetainedValue()
    let inWindow = host.convert(p, to: nil)
    let screen = (NSScreen.main ?? NSScreen.screens.first)?.frame ?? .zero
    CGEventSetLocation(cg, CGPoint(x: inWindow.x - screen.minX, y: screen.maxY - inWindow.y))
    return NSEvent(cgEvent: cg)
}
func send(_ e: NSEvent?) {
    guard let e else { print("no event"); return }
    host.scrollWheel(e)
    settle()
}
let line = Int32(kCGScrollEventUnitLine), pixel = Int32(kCGScrollEventUnitPixel)
let at = CGPoint(x: 150, y: 15)

if let e = event(pixel, down: 0, across: -50, at: at) {
    print("a sideways swipe from a CGEvent:", e.scrollingDeltaX, e.scrollingDeltaY, "precise", e.hasPreciseScrollingDeltas)
}
let item0 = frame("Item 0")
print("Item 0 at the left, its full width:", abs(item0.minX) <= 2, abs(item0.width - 60) <= 4)
print("as tall as the row:", abs(frame("Item 5").height - 30) <= 4)
print("Item 10 is hidden:", button("Item 10")?.isHidden ?? false)
send(event(pixel, down: 0, across: -50, at: at))
print("a swipe left of 50 moves it 50:", item0.minX - frame("Item 0").minX)
send(event(line, down: -3, across: 0, at: at))
print("three lines of a mouse's wheel move it 90 more, in all:", item0.minX - frame("Item 0").minX)
send(event(pixel, down: 0, across: -5000, at: at))
print("no further than its end:", abs(frame("Item 19").maxX - 300) <= 2, "Item 19 shows:", !(button("Item 19")?.isHidden ?? true))
print("Item 0 is hidden:", button("Item 0")?.isHidden ?? false)
send(event(pixel, down: 0, across: 5000, at: at))
print("back at the start:", frame("Item 0").minX == item0.minX)
send(event(line, down: -3, across: 0, at: CGPoint(x: 150, y: 120)))
print("the wheel below the row moves nothing:", frame("Item 0").minX == item0.minX)

// a scroll view made to go both ways: a grid wider and taller than it
struct Grid: View {
    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            VStack(spacing: 0) {
                ForEach(0..<10, id: \.self) { r in
                    HStack(spacing: 0) {
                        ForEach(0..<10, id: \.self) { c in
                            Button("Cell \(r).\(c)") {}.frame(width: 60, height: 30)
                        }
                    }
                }
            }
        }
        .frame(width: 300, height: 200)
    }
}
let grid = NSHostingView(rootView: Grid())
window.contentView = grid
grid.frame = NSRect(x: 0, y: 0, width: 300, height: 200)
grid.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.1)); grid.layoutSubtreeIfNeeded()
func cell(_ t: String) -> CGRect {
    guard let b = all(grid).compactMap({ $0 as? NSButton }).first(where: { $0.title == t }) else { return .null }
    return b.convert(b.bounds, to: grid)
}
let start = cell("Cell 0.0")
if let e = event(pixel, down: -40, across: -70, at: CGPoint(x: 150, y: 100)) {
    grid.scrollWheel(e)
    grid.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.1)); grid.layoutSubtreeIfNeeded()
}
let now = cell("Cell 0.0")
print("both ways, a swipe moves it left and up:", start.minX - now.minX, start.minY - now.minY)
exit(0)
