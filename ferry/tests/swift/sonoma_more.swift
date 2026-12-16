// SPDX-License-Identifier: GPL-3.0-or-later
//
// More macOS 14 names (freemac 1.431). inspector(isPresented:) shows its
// content in a column at the trailing side, as wide as
// inspectorColumnWidth asks, and takes it away when the binding turns
// false. A transition of an app's own, written as Transition's
// body(content:phase:), scales and fades the way its body says, and
// .blurReplace fades and shrinks. visualEffect works its effect out from
// the view's size; scrollTransition draws the view as it looks fully in
// view. sensoryFeedback, scrollTargetBehavior, scrollTargetLayout,
// geometryGroup and typesettingLanguage are taken. Before, apps that used
// any of these couldn't start.
import AppKit
import Combine
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

struct Pop: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.scaleEffect(phase.isIdentity ? 1 : 0.5).opacity(phase.isIdentity ? 1 : 0)
    }
}

final class Model: ObservableObject {
    @Published var inspector = true
    @Published var shown = false
    @Published var count = 0
}

struct Panel: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                if m.shown {
                    Color.red.frame(width: 80, height: 40).transition(Pop())
                }
            }
            .frame(width: 100, height: 50, alignment: .topLeading)
            Color.blue.frame(width: 40, height: 20)
                .visualEffect { e, proxy in e.offset(x: proxy.size.width / 2) }
            ScrollView {
                HStack {
                    ForEach(0..<3) { _ in
                        Color.green.frame(width: 30, height: 30)
                            .scrollTransition { e, phase in e.opacity(phase.isIdentity ? 1 : 0.2).scaleEffect(phase.isIdentity ? 1 : 0.5) }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .frame(height: 40)
            Text("Saved").contentTransition(.opacity).transition(.blurReplace)
                .sensoryFeedback(.success, trigger: m.count)
                .geometryGroup()
                .typesettingLanguage(Locale.Language(identifier: "en"))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .inspector(isPresented: $m.inspector) {
            Color.orange.inspectorColumnWidth(120)
        }
        .frame(width: 400, height: 200)
    }
}

let model = Model()
let host = NSHostingView(rootView: Panel(m: model))
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func settle() { host.layoutSubtreeIfNeeded(); wait(0.15); host.layoutSubtreeIfNeeded() }
func r(_ f: NSRect) -> String { "\(Int(f.minX.rounded())),\(Int(f.minY.rounded())) \(Int(f.width.rounded()))x\(Int(f.height.rounded()))" }
func dump(_ label: String) {
    print("-- \(label)")
    for v in all(host) where v.subviews.isEmpty && !(v is NSControl) && !(v.superview is NSBox) && v.superview != nil {
        let f = v.convert(v.bounds, to: host)
        print("\(type(of: v)) \(r(f)) alpha \(String(format: "%.2f", v.alphaValue))")
    }
    for b in all(host) where b is NSBox { print("divider \(r(b.convert(b.bounds, to: host)))") }
}
settle()
dump("start")
withAnimation(.linear(duration: 0.6)) { model.shown = true }
wait(0.3); host.layoutSubtreeIfNeeded()
// the red view is the only one in the top 50 points
if let red = all(host).first(where: { $0.subviews.isEmpty && $0.convert($0.bounds, to: host).maxY <= 50 }) {
    let w = red.convert(red.bounds, to: host).width
    print("coming in:", w > 40 && w < 79 ? "smaller" : "size \(w)", red.alphaValue > 0.05 && red.alphaValue < 0.95 ? "see-through" : "alpha \(red.alphaValue)")
} else { print("coming in: no red view") }
wait(0.6); settle()
dump("in")
model.inspector = false
settle()
dump("no inspector")
model.count += 1
settle()
print("done")
exit(0)
