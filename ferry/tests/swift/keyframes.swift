// SPDX-License-Identifier: GPL-3.0-or-later
//
// Keyframe animations and springs (freemac 1.430). A KeyframeAnimator
// moves a value through its keyframes, track by track, and draws the view
// at each moment: linear keyframes at an even pace, cubic ones along a
// smooth curve, springs settling, and a move keyframe at once. A
// repeating one goes round for as long as it is shown; one with a trigger
// runs once each time the trigger changes. KeyframeTimeline reads the
// value at any time, Spring and UnitCurve give their shapes, and
// .smooth, .snappy and .bouncy animate. Before, apps that used any of
// them could not start: Ferry's SwiftUI had no such names.
import AppKit
import Combine
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

struct Motion {
    var x = 0.0
    var scale = 1.0
}

final class Model: ObservableObject {
    @Published var taps = 0
    @Published var wide = false
}

struct Panel: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            KeyframeAnimator(initialValue: Motion()) { v in
                Color.blue.frame(width: 30, height: 30).padding(.leading, v.x)
            } keyframes: { _ in
                KeyframeTrack(\Motion.x) {
                    LinearKeyframe(100, duration: 0.2)
                    CubicKeyframe(200, duration: 0.2)
                    MoveKeyframe(0)
                    LinearKeyframe(0, duration: 0.1)
                }
            }
            Color.red.frame(width: 30, height: 30)
                .keyframeAnimator(initialValue: Motion(), trigger: m.taps) { view, v in
                    view.padding(.leading, v.x)
                } keyframes: { _ in
                    KeyframeTrack(\.x) {
                        SpringKeyframe(150, duration: 0.3, spring: .snappy)
                        LinearKeyframe(150, duration: 0.1)
                        LinearKeyframe(0, duration: 0.2, timingCurve: .easeInOut)
                    }
                }
            Color.green.frame(width: m.wide ? 200 : 30, height: 30)
        }
        .frame(width: 320, height: 140, alignment: .topLeading)
    }
}

// the timeline alone
let line = KeyframeTimeline(initialValue: Motion()) {
    KeyframeTrack(\.x) {
        LinearKeyframe(100, duration: 1)
        CubicKeyframe(0, duration: 1)
    }
    KeyframeTrack(\.scale) {
        SpringKeyframe(2, duration: 0.5, spring: Spring(duration: 0.3, bounce: 0))
    }
}
func f(_ d: Double) -> String { String(format: "%.2f", d) }
print("timeline: lasts \(f(line.duration)), x at 0.5 \(f(line.value(time: 0.5).x)), at 1 \(f(line.value(time: 1).x)), at 2 \(f(line.value(time: 2).x)), after \(f(line.value(time: 9).x))")
print("timeline: scale springs \(line.value(time: 0.1).scale > 1 && line.value(time: 0.1).scale < 2), settles \(f(line.value(time: 0.5).scale)), half way by progress \(f(line.value(progress: 0.25).x))")
print("curves: linear \(f(UnitCurve.linear.value(at: 0.3))), ease in slow first \(UnitCurve.easeIn.value(at: 0.3) < 0.3), ease out fast first \(UnitCurve.easeOut.value(at: 0.3) > 0.3), ends \(f(UnitCurve.easeInOut.value(at: 1)))")
let s = Spring(duration: 0.4, bounce: 0.3)
print("spring: bounce \(f(s.bounce)), duration \(f(s.duration)), overshoots \(s.value(target: 1.0, time: 0.3) > 1), smooth has none \(f(Spring.smooth.bounce))")

let model = Model()
let host = NSHostingView(rootView: Panel(m: model))
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 140), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
host.layoutSubtreeIfNeeded()

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func leaves() -> [NSView] {
    all(host).filter { !($0 is NSControl) && $0.subviews.isEmpty && $0.superview != nil }
        .sorted { host.isFlipped ? $0.frame.minY < $1.frame.minY : $0.frame.minY > $1.frame.minY }
}

// repeating: over to the right, back at once, round again
var xs: [Int] = []
for _ in 0..<50 { wait(0.025); xs.append(Int(leaves()[0].frame.minX.rounded())) }
let far = xs.firstIndex { $0 >= 190 }
print("repeating: goes right \(far != nil), passes the middle on the way \(xs.contains { $0 > 60 && $0 < 140 }), back at the start \(xs.dropFirst((far ?? 0) + 1).contains { $0 <= 5 })")
print("repeating: round again \(xs.dropFirst((far ?? 0) + 4).contains { $0 >= 190 })")

// a trigger: once out and back
print("trigger: still before \(Int(leaves()[1].frame.minX))")
model.taps += 1
var rs: [Int] = []
for _ in 0..<30 { wait(0.03); rs.append(Int(leaves()[1].frame.minX.rounded())) }
print("trigger: goes out \(rs.max()! >= 140), comes back \(rs.last! == 0)")
wait(0.2)
print("trigger: stays back \(Int(leaves()[1].frame.minX))")

// the new springs animate a change
withAnimation(.snappy(duration: 0.3)) { model.wide = true }
wait(0.12)
let w = leaves()[2].frame.width
wait(0.5)
print("snappy: on its way \(w > 35 && w < 199), ends \(Int(leaves()[2].frame.width))")
withAnimation(.bouncy) { model.wide = false }
wait(0.8)
print("bouncy: ends \(Int(leaves()[2].frame.width))")
