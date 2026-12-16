// SPDX-License-Identifier: GPL-3.0-or-later
//
// Matched geometry (freemac 1.429). A view marked with
// matchedGeometryEffect that takes another's place in an animated change,
// such as a small card that opens into a big one, comes from where and
// how big the other was, and the other goes at once; a view that is not
// the source, such as the highlight behind the chosen tab, takes the
// frame of the source with the same name, and slides to the next one
// when the choice changes. A @Namespace keeps its name between updates.
// Before, Ferry left matchedGeometryEffect alone, so the card jumped and
// the highlight stayed where it was laid out.
import AppKit
import Combine
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

final class Model: ObservableObject {
    @Published var big = false
    @Published var tab = 0
}

struct Panel: View {
    @ObservedObject var m: Model
    @Namespace var ns
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ZStack(alignment: .topLeading) {
                if m.big {
                    Color.purple.matchedGeometryEffect(id: "card", in: ns).frame(width: 240, height: 120)
                } else {
                    Color.purple.matchedGeometryEffect(id: "card", in: ns).frame(width: 60, height: 40)
                        .padding(.leading, 100).padding(.top, 40)
                }
            }
            .frame(width: 300, height: 120, alignment: .topLeading)
            HStack(spacing: 20) {
                ForEach(0..<3) { i in
                    Color.gray.frame(width: 60, height: 30).matchedGeometryEffect(id: i, in: ns)
                }
            }
            .background(alignment: .topLeading) {
                Color.yellow.frame(width: 10, height: 10).matchedGeometryEffect(id: m.tab, in: ns, isSource: false)
            }
        }
        .frame(width: 320, height: 240, alignment: .topLeading)
    }
}

let model = Model()
let host = NSHostingView(rootView: Panel(m: model))
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 240), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.15)); host.layoutSubtreeIfNeeded()

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func leaves() -> [NSView] { all(host).filter { !($0 is NSControl) && $0.subviews.isEmpty && $0.superview != nil } }
func r(_ f: NSRect) -> String { "\(Int(f.minX.rounded())),\(Int(f.minY.rounded())) \(Int(f.width.rounded()))x\(Int(f.height.rounded()))" }
func between(_ x: CGFloat, _ a: CGFloat, _ b: CGFloat) -> Bool { x > min(a, b) + 2 && x < max(a, b) - 2 }

// the views in the order they are drawn: the card, the highlight behind the tabs, the tabs
var vs = leaves()
print("views: \(vs.count)")
var card = vs[0], mark = vs[1]
let tabs = Array(vs[2...4])
print("small card: \(r(card.frame))")
print("highlight on the first tab: \(r(mark.frame) == r(tabs[0].frame))")

// the card opens into the big one, growing from where the small one was
let small = card.frame
withAnimation(.linear(duration: 0.4)) { model.big = true }
wait(0.02)
vs = leaves()
print("one card while it opens: \(vs.count == 5)")
card = vs[0]
wait(0.18)
let mid = card.frame
host.layoutSubtreeIfNeeded()
wait(0.4)
let end = card.frame
print("card half way: wider \(between(mid.width, small.width, end.width)), left of where it was \(between(mid.minX, small.minX, end.minX))")
print("big card: \(r(end))")

// the highlight slides to the chosen tab
withAnimation(.linear(duration: 0.4)) { model.tab = 2 }
wait(0.2)
mark = leaves()[1]
print("highlight half way: \(between(mark.frame.midX, tabs[0].frame.midX, tabs[2].frame.midX)), same size \(r(mark.frame).hasSuffix("60x30"))")
wait(0.4)
print("highlight on the third tab: \(r(mark.frame) == r(tabs[2].frame))")

// without an animation, at once
model.tab = 1
wait(0.05)
print("highlight on the second tab at once: \(r(leaves()[1].frame) == r(tabs[1].frame))")
model.big = false
wait(0.05)
print("small card again at once: \(r(leaves()[0].frame) == r(small))")
