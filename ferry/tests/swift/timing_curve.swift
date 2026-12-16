// SPDX-License-Identifier: GPL-3.0-or-later
//
// Animations along their own timing curves (freemac 1.437). A change made
// with .timingCurve(c0x, c0y, c1x, c1y, duration:) moves along that cubic
// curve: one that starts slow stays behind a linear move partway through,
// one that starts fast is ahead of it, and both end where the change put
// them. .timingCurve(UnitCurve, duration:) does the same with a curve
// value, and changes made in withAnimation calls one after the other keep
// their own animations. A completion after an animation that repeats for ever is never
// called, as on a Mac, since that animation never ends. Before, every
// timing curve moved like .easeInOut, changes made in the same turn all
// took the last animation, and such a completion was called after the
// first run.
import AppKit
import Combine
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

final class Model: ObservableObject {
    @Published var slow = false
    @Published var fast = false
    @Published var even = false
    @Published var spin = false
}

struct Panel: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Color.red.frame(width: 20, height: 20).padding(.leading, m.slow ? 200 : 0)
            Color.green.frame(width: 20, height: 20).padding(.leading, m.fast ? 200 : 0)
            Color.blue.frame(width: 20, height: 20).padding(.leading, m.even ? 200 : 0)
            Color.gray.frame(width: 20, height: 20).rotationEffect(.degrees(m.spin ? 360 : 0))
        }
        .frame(width: 300, height: 200, alignment: .topLeading)
    }
}

let model = Model()
let host = NSHostingView(rootView: Panel(m: model))
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.15)); host.layoutSubtreeIfNeeded()

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
let byY = all(host).filter { !($0 is NSControl) && $0.subviews.isEmpty }
    .sorted { host.isFlipped ? $0.frame.minY < $1.frame.minY : $0.frame.minY > $1.frame.minY }
let slow = byY[0], fast = byY[1], even = byY[2]

// three moves of 200 points over the same time, each along its own
// curve, looked at halfway through and at the end
func halfway(_ v: NSView, _ animation: Animation, _ change: () -> Void) -> CGFloat {
    withAnimation(animation, change)
    wait(0.4)
    let x = v.frame.minX
    wait(0.6)
    return x
}
let e = halfway(even, .linear(duration: 0.8)) { model.even = true }
let s = halfway(slow, .timingCurve(0.9, 0, 1, 0.1, duration: 0.8)) { model.slow = true }
let f = halfway(fast, .timingCurve(UnitCurve.bezier(startControlPoint: UnitPoint(x: 0, y: 0.9), endControlPoint: UnitPoint(x: 0.1, y: 1)), duration: 0.8)) { model.fast = true }
print("linear: halfway there \(e > 60 && e < 140)")
print("slow start: well behind it \(s < e - 40)")
print("fast start: well ahead of it \(f > e + 40)")
print("all three end at \(Int(slow.frame.minX)), \(Int(fast.frame.minX)), \(Int(even.frame.minX))")

// all three started in the same turn, each with its own animation
withAnimation(.linear(duration: 0.8)) { model.even = false }
withAnimation(.timingCurve(0.9, 0, 1, 0.1, duration: 0.8)) { model.slow = false }
withAnimation(.timingCurve(0, 0.9, 0.1, 1, duration: 0.8)) { model.fast = false }
wait(0.4)
let e2 = even.frame.minX, s2 = slow.frame.minX, f2 = fast.frame.minX
print("together: linear halfway back \(e2 > 60 && e2 < 140), slow start still near the end \(s2 > e2 + 40), fast start nearly back \(f2 < e2 - 40)")
wait(0.6)
print("together, all back at \(Int(slow.frame.minX)), \(Int(fast.frame.minX)), \(Int(even.frame.minX))")

// a completion runs after an animation that ends, never after one that repeats for ever
var ended = false, endedForever = false
withAnimation(.easeOut(duration: 0.2), { model.slow = true }, completion: { ended = true })
withAnimation(.linear(duration: 0.2).repeatForever(autoreverses: false), { model.spin = true }, completion: { endedForever = true })
wait(0.7)
print("completion after an ending animation: \(ended)")
print("completion after one that repeats for ever: \(endedForever)")
model.spin = false
wait(0.1)
exit(0)
