// SPDX-License-Identifier: GPL-3.0-or-later
//
// Repeating animations (freemac 1.428). An animation made to repeat
// forever keeps going, such as a spinner turned from 0 to 360 degrees or a
// dot that pulses, until the view changes again; one repeated a number of
// times goes back every other time when it autoreverses and ends where
// the change put it. A turn by whole turns goes round on the way, though
// both its ends look the same, and setting it back without an animation
// stops it. Before, Ferry ran every animation once, and a spinner never
// turned.
import AppKit
import Combine
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

final class Model: ObservableObject {
    @Published var spin = false
    @Published var pulse = false
    @Published var hop = false
    @Published var tilt = false
}

struct Panel: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Color.blue.frame(width: 40, height: 40).rotationEffect(.degrees(m.spin ? 360 : 0))
            Color.green.frame(width: 40, height: 40).opacity(m.pulse ? 0.2 : 1)
            Color.red.frame(width: 30, height: 30).padding(.leading, m.hop ? 100 : 0)
            Color.orange.frame(width: 30, height: 30).rotationEffect(.degrees(m.tilt ? 90 : 0))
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
func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
let byY = all(host).filter { !($0 is NSControl) && $0.subviews.isEmpty }
    .sorted { host.isFlipped ? $0.frame.minY < $1.frame.minY : $0.frame.minY > $1.frame.minY }
let spinner = byY[0], dot = byY[1], hopper = byY[2], tilted = byY[3]

// a spinner turned once round, over and over
withAnimation(.linear(duration: 0.4).repeatForever(autoreverses: false)) { model.spin = true }
var turns: [CGFloat] = []
for _ in 0..<8 { wait(0.11); turns.append(spinner.frameCenterRotation) }
let moving = Set(turns.map { Int($0.rounded()) }).count
print("spinner: turning \(moving >= 6), within one turn \(turns.allSatisfy { $0 >= -1 && $0 <= 361 }), size kept \(Int(spinner.frame.width))x\(Int(spinner.frame.height))")
wait(0.5)
let a = spinner.frameCenterRotation; wait(0.1)
print("spinner, a second on: still turning \(abs(spinner.frameCenterRotation - a) > 1)")
model.tilt = true
wait(0.1)
let b = spinner.frameCenterRotation; wait(0.1)
print("spinner, after another view changed: still turning \(abs(spinner.frameCenterRotation - b) > 1)")
model.tilt = false
wait(0.1)
model.spin = false
wait(0.1)
let s1 = spinner.frameCenterRotation; wait(0.15)
print("spinner, set back without an animation: stopped \(s1 == 0 && spinner.frameCenterRotation == 0)")

// a pulse that goes back and forth
withAnimation(.easeInOut(duration: 0.3).repeatForever()) { model.pulse = true }
var alphas: [CGFloat] = []
for _ in 0..<14 { wait(0.07); alphas.append(dot.alphaValue) }
let lo = alphas.min()!, hi = alphas.max()!
print("pulse: goes down \(lo < 0.4), comes back up \(hi > 0.8), more than once \(alphas.firstIndex(of: lo)! < alphas.count - 1)")
model.pulse = false
wait(0.1)
print("pulse, set back: stopped \(dot.alphaValue == 1)")

// three runs, going back on the second, ending where the change put it
let x0 = hopper.frame.minX
withAnimation(.linear(duration: 0.3).repeatCount(3, autoreverses: true)) { model.hop = true }
wait(0.45)
let back = hopper.frame.minX
print("hop, half way through the second run: on its way back \(back > x0 + 10 && back < x0 + 90)")
wait(0.6)
print("hop, after three runs: at the end \(Int(hopper.frame.minX - x0))")

// a quarter turn still runs once and stays
withAnimation(.linear(duration: 0.3)) { model.tilt = true }
wait(0.15)
let t = tilted.frameCenterRotation
print("tilt: part way \(t < -5 && t > -85)")
wait(0.3)
print("tilt: turned \(Int(tilted.frameCenterRotation.rounded()))")
print("done")
