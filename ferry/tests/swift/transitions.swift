// SPDX-License-Identifier: GPL-3.0-or-later
//
// Transitions (freemac 1.427). A view that an animated change adds or
// takes away comes and goes as its transition says: it fades, slides in
// from an edge of the window or out to one, grows from nothing, moves by
// an offset, or comes one way and goes another. A view on its way out
// stays drawn, out of reach of the mouse, until its transition ends, and
// is gone after. Without an animation, views still come and go at once,
// and a transition with its own animation animates without one. Before,
// Ferry showed and took away every view at once.
import AppKit
import Combine
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

final class Model: ObservableObject {
    @Published var fade = false
    @Published var slide = false
    @Published var grow = false
    @Published var nudge = false
    @Published var both = false
    @Published var own = false
}

final class Log { static var taps = 0 }

struct Panel: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if m.fade { Text(verbatim: "fade").frame(width: 60, height: 20) }
            if m.slide { Text(verbatim: "slide").frame(width: 60, height: 20).transition(.move(edge: .leading)) }
            if m.grow { Text(verbatim: "grow").frame(width: 60, height: 20).transition(.scale) }
            if m.nudge { Text(verbatim: "nudge").frame(width: 60, height: 20).transition(.offset(x: 0, y: 50).combined(with: .opacity)) }
            if m.both {
                Button("both") { Log.taps += 1 }.frame(width: 80, height: 24)
                    .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .opacity))
            }
            if m.own { Text(verbatim: "own").frame(width: 60, height: 20).transition(.opacity.animation(.linear(duration: 0.5))) }
        }
        .frame(width: 400, height: 300, alignment: .topLeading)
        .padding(50)
    }
}

let model = Model()
let host = NSHostingView(rootView: Panel(m: model))
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 400), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.15)); host.layoutSubtreeIfNeeded()

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
func text(_ s: String) -> NSView? { all(host).first { ($0 as? NSTextField)?.stringValue == s } }
func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func n(_ x: CGFloat) -> Int { Int(x.rounded()) }
let flip: CGFloat = host.isFlipped ? 1 : -1

// a fade, the transition views have when they name none
withAnimation(.linear(duration: 0.6)) { model.fade = true }
wait(0.25)
let fade = text("fade")!
let a = fade.alphaValue
print("fade coming in: part way \(a > 0.1 && a < 0.9)")
wait(0.5)
print("fade in: \(fade.alphaValue == 1)")
withAnimation(.linear(duration: 0.6)) { model.fade = false }
wait(0.25)
print("fade going: still drawn \(fade.superview != nil), part way \(fade.alphaValue > 0.1 && fade.alphaValue < 0.9)")
wait(0.5)
print("fade gone: \(fade.superview == nil && text("fade") == nil)")

// sliding in from the window's leading edge
withAnimation(.linear(duration: 0.6)) { model.slide = true }
wait(0.02)
let slide = text("slide")!
print("slide starts: at the left edge \(slide.frame.maxX < 25)")
wait(0.3)
print("slide coming in: on screen and short of its place \(slide.frame.maxX > 1 && slide.frame.minX < 49)")
wait(0.45)
print("slide in: at \(n(slide.frame.minX))")
withAnimation(.linear(duration: 0.4)) { model.slide = false }
wait(0.5)
print("slide out: gone \(slide.superview == nil), left past the edge \(slide.frame.maxX <= 1)")

// growing from nothing about its middle
withAnimation(.linear(duration: 0.6)) { model.grow = true }
wait(0.02)
let grow = text("grow")!
let mid = CGPoint(x: grow.frame.midX, y: grow.frame.midY)
wait(0.3)
let g = grow.frame
print("grow coming in: smaller \(g.width > 5 && g.width < 55), about its middle \(abs(g.midX - 80) < 2)")
wait(0.45)
print("grow in: \(n(grow.frame.width))x\(n(grow.frame.height)), drawn \(n(grow.bounds.width))x\(n(grow.bounds.height)), middle kept \(abs(mid.x - grow.frame.midX) < 1)")

// an offset and a fade together, going out
withAnimation(.linear(duration: 0.6)) { model.nudge = true }
wait(0.02)
let nudge = text("nudge")!
wait(0.65)
let place = nudge.frame.minY
withAnimation(.linear(duration: 0.6)) { model.nudge = false }
wait(0.3)
let dy = (nudge.frame.minY - place) * flip
print("nudge going: below its place by \(dy > 5 && dy < 50 ? "part of 50" : "\(dy)"), fading \(nudge.alphaValue < 0.9)")
wait(0.45)
print("nudge gone: \(nudge.superview == nil)")

// coming one way and going another; a button on its way out takes no clicks
withAnimation(.linear(duration: 0.6)) { model.both = true }
wait(0.02)
let both = all(host).compactMap { $0 as? NSButton }.first { $0.title == "both" }!
print("both starts: at the right edge \(both.frame.minX >= host.bounds.width - 40)")
wait(0.75)
let bx = both.frame.minX
print("both in: at \(n(bx))")
withAnimation(.linear(duration: 0.6)) { model.both = false }
wait(0.25)
print("both going: fades in place \(abs(both.frame.minX - bx) < 1 && both.alphaValue < 0.9)")
let p = both.convert(NSPoint(x: both.bounds.midX, y: both.bounds.midY), to: host)
print("both going: a click there reaches it \(host.hitTest(p) === both)")
wait(0.5)
print("both gone: \(both.superview == nil)")

// without an animation, views come and go at once
model.fade = true
wait(0.08)
print("no animation: shown at once \(text("fade")?.alphaValue == 1)")
model.fade = false
wait(0.08)
print("no animation: gone at once \(text("fade") == nil)")

// a transition with an animation of its own animates without withAnimation
model.own = true
wait(0.25)
let own = text("own")!
print("own animation: part way \(own.alphaValue > 0.1 && own.alphaValue < 0.9)")
wait(0.4)
print("own animation: in \(own.alphaValue == 1)")
print("done")
