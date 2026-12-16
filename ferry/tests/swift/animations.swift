// SPDX-License-Identifier: GPL-3.0-or-later
//
// Animated changes (freemac 1.426). A change made in withAnimation, or
// under .animation(_:value:) when its value changes, is drawn going from
// how the views looked to how they look after it, over the animation's
// time: a view on its way is part of the way along, and lands where the
// change puts it. Views that appear fade in. A change made without an
// animation, or where .animation(nil, value:) or a transaction takes the
// animation away, still happens at once, a delayed animation waits before
// it starts, and withAnimation's completion runs once the change is done.
// Before, Ferry made every change at once.
import AppKit
import Combine
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

final class Model: ObservableObject {
    @Published var right = false      // moves the red square across
    @Published var wide = false       // widens the blue bar, with .animation
    @Published var faint = false      // fades the green square
    @Published var shown = false      // shows a caption
    @Published var still = false      // moves the grey square, animation taken away
    @Published var late = false       // moves the orange square, after a delay
}

struct Panel: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Color.red.frame(width: 40, height: 40).padding(.leading, m.right ? 200 : 0)
            Color.blue.frame(width: m.wide ? 240 : 40, height: 20)
                .animation(.easeInOut(duration: 0.4), value: m.wide)
            Color.green.frame(width: 40, height: 40).opacity(m.faint ? 0.2 : 1)
            Color.gray.frame(width: 30, height: 30).padding(.leading, m.still ? 200 : 0)
                .animation(nil, value: m.still)
            Color.orange.frame(width: 30, height: 30).padding(.leading, m.late ? 200 : 0)
            if m.shown { Text(verbatim: "hello") }
        }
        .frame(width: 300, height: 300, alignment: .topLeading)
    }
}

let model = Model()
let host = NSHostingView(rootView: Panel(m: model))
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 300), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.15)); host.layoutSubtreeIfNeeded()

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
func plain(_ w: CGFloat, _ h: CGFloat, _ n: Int = 0) -> NSView? {
    let vs = all(host).filter { !($0 is NSControl) && $0.subviews.isEmpty && $0.bounds.height == h }
    return vs.filter { w == 0 || $0.bounds.width == w }.sorted { $0.frame.minY < $1.frame.minY }.dropFirst(n).first
}
let red = plain(40, 40, host.isFlipped ? 0 : 1)!
let green = plain(40, 40, host.isFlipped ? 1 : 0)!
let blue = plain(40, 20)!
let squares = all(host).filter { !($0 is NSControl) && $0.bounds.width == 30 && $0.bounds.height == 30 }
    .sorted { host.isFlipped ? $0.frame.minY < $1.frame.minY : $0.frame.minY > $1.frame.minY }
let grey = squares[0], orange = squares[1]
func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func way(_ v: CGFloat, _ from: CGFloat, _ to: CGFloat) -> String {
    let near = max(abs(to - from) / 100, 0.001)
    if abs(v - from) < near { return "at the start" }
    if abs(v - to) < near { return "at the end" }
    return (min(from, to) < v && v < max(from, to)) ? "on the way" : "somewhere else (\(v))"
}

// withAnimation moves the red square over 0.6 seconds
let x0 = red.frame.minX
withAnimation(.linear(duration: 0.6)) { model.right = true }
wait(0.25)
print("red square, part way: \(way(red.frame.minX, x0, x0 + 200))")
wait(0.6)
print("red square, after: \(way(red.frame.minX, x0, x0 + 200))")

// without an animation it moves back at once
model.right = false
wait(0.08)
print("red square, no animation: \(way(red.frame.minX, x0, x0 + 200))")

// .animation(_:value:) widens the blue bar whenever its value changes
model.wide = true
wait(0.2)
print("blue bar, part way: \(way(blue.frame.width, 40, 240))")
wait(0.5)
print("blue bar, after: \(way(blue.frame.width, 40, 240)), drawn \(Int(blue.bounds.width)) wide")

// opacity fades
withAnimation(.easeOut(duration: 0.5)) { model.faint = true }
wait(0.2)
print("green square, part way: \(way(green.alphaValue, 1, 0.2))")
wait(0.5)
print("green square, after: \(way(green.alphaValue, 1, 0.2))")

// a view that appears fades in, and the completion runs once it is done
var done = false
withAnimation(.easeInOut(duration: 0.5)) { model.shown = true } completion: { done = true }
wait(0.15)
let caption = all(host).first { ($0 as? NSTextField)?.stringValue == "hello" }
print("caption, part way: \(caption.map { way($0.alphaValue, 0, 1) } ?? "missing"), completion run: \(done)")
wait(0.6)
print("caption, after: \(caption.map { way($0.alphaValue, 0, 1) } ?? "missing"), completion run: \(done)")

// .animation(nil, value:) takes withAnimation's animation away
let g0 = grey.frame.minX
withAnimation(.linear(duration: 0.6)) { model.still = true }
wait(0.15)
print("grey square, animation taken away: \(way(grey.frame.minX, g0, g0 + 200))")

// a delayed animation waits, then moves
let o0 = orange.frame.minX
withAnimation(.linear(duration: 0.6).delay(0.4)) { model.late = true }
wait(0.2)
print("orange square, in the delay: \(way(orange.frame.minX, o0, o0 + 200))")
wait(0.5)
print("orange square, after the delay: \(way(orange.frame.minX, o0, o0 + 200))")
wait(0.6)
print("orange square, after: \(way(orange.frame.minX, o0, o0 + 200))")

// a change while one is on its way turns it round from where it is
withAnimation(.linear(duration: 0.6)) { model.right = true }
wait(0.3)
let mid = red.frame.minX
withAnimation(.linear(duration: 0.6)) { model.right = false }
wait(0.1)
print("red square, turned round: \(way(red.frame.minX, mid, x0)), heading back: \(red.frame.minX < mid)")
wait(0.7)
print("red square, back: \(way(red.frame.minX, x0, x0 + 200))")

// springs settle where they are going
withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { model.right = true }
wait(1.2)
print("red square, after a spring: \(way(red.frame.minX, x0, x0 + 200))")
print("done")
