// SPDX-License-Identifier: GPL-3.0-or-later
//
// Phase animators (freemac 1.430). A PhaseAnimator with no trigger draws
// its content at each phase in turn, animated from one to the next with
// that phase's animation, and goes round them for as long as it is shown.
// View.phaseAnimator with a trigger goes through the phases once each time
// the trigger changes and ends back at the first. Before, an app that used
// them could not start, because Ferry's SwiftUI had no such names.
import AppKit
import Combine
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

final class Model: ObservableObject {
    @Published var taps = 0
}

enum Step: CaseIterable { case left, middle, right }

struct Panel: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PhaseAnimator(Step.allCases) { step in
                Color.blue.frame(width: 30, height: 30)
                    .padding(.leading, step == .left ? 0 : step == .middle ? 100 : 200)
            } animation: { step in
                step == .left ? .linear(duration: 0.1) : .linear(duration: 0.2)
            }
            Color.red.frame(width: 30, height: 30)
                .phaseAnimator([1.0, 0.25], trigger: m.taps) { view, fade in
                    view.opacity(fade)
                } animation: { _ in .linear(duration: 0.2) }
        }
        .frame(width: 300, height: 120, alignment: .topLeading)
    }
}

let model = Model()
let host = NSHostingView(rootView: Panel(m: model))
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 120), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
host.layoutSubtreeIfNeeded()

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func leaves() -> [NSView] {
    all(host).filter { !($0 is NSControl) && $0.subviews.isEmpty && $0.superview != nil }
        .sorted { host.isFlipped ? $0.frame.minY < $1.frame.minY : $0.frame.minY > $1.frame.minY }
}

// going round: left, middle, right, left again, drawn on the way
// (sampled for up to four seconds, until it is seen left of the middle again
// after the right: a busy machine draws fewer frames, and the left itself is
// only passed through)
var xs: [Int] = []
func near(_ x: Int, _ to: Int) -> Bool { abs(x - to) <= 8 }
func back() -> Bool {
    guard let r = xs.firstIndex(where: { near($0, 200) }) else { return false }
    return xs.dropFirst(r + 1).contains { $0 < 90 }
}
for i in 0..<160 {
    wait(0.025); xs.append(Int(leaves()[0].frame.minX.rounded()))
    if i >= 59 && back() { break }
}
let mid = xs.firstIndex { near($0, 100) }, right = xs.firstIndex { near($0, 200) }
print("round: reaches the middle \(mid != nil), the right \(right != nil), back at the left \(back())")
print("round: drawn on the way \(xs.contains { !near($0, 0) && !near($0, 100) && !near($0, 200) })")
print("round: in order \((mid ?? 99) < (right ?? 0))")
wait(0.5)
let a = leaves()[0].frame.minX; wait(0.15)
print("round: still going a second on \(leaves()[0].frame.minX != a)")

// a trigger: once through, back to the first
let dot = leaves()[1]
print("trigger: at the first phase before \(dot.alphaValue == 1)")
model.taps += 1
var alphas: [CGFloat] = []
for _ in 0..<30 { wait(0.03); alphas.append(dot.alphaValue) }
print("trigger: fades to the second phase \(alphas.min()! < 0.35), comes back \(alphas.last! == 1)")
wait(0.3)
print("trigger: stays at the first afterwards \(dot.alphaValue == 1)")
model.taps += 1
wait(0.15)
print("trigger again: runs again \(dot.alphaValue < 0.9)")
wait(0.5)
print("trigger again: back \(dot.alphaValue == 1)")
