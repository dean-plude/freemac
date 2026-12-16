// SPDX-License-Identifier: GPL-3.0-or-later
//
// .shadow (freemac 1.423). The views inside a shadow modifier are drawn
// with a shadow under them, which falls outside them, down the screen for
// a positive y; a view lying on another one inside it (a card's text on
// the card) casts none of its own. A shadow turned off goes away. Before,
// Ferry drew no shadow at all, and AppKit views without a layer drew none.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

struct Panel: View {
    @State var on = true
    var body: some View {
        ZStack {
            Color(white: 0.9)
            VStack(spacing: 30) {
                Text(verbatim: "card").frame(width: 80, height: 40).background(Color.white)
                    .cornerRadius(8).shadow(radius: 4)
                Color.blue.frame(width: 60, height: 40)
                    .shadow(color: .black.opacity(on ? 0.5 : 0), radius: 3, x: 0, y: 8)
                Button("switch") { on.toggle() }
            }
        }
        .frame(width: 200, height: 260)
    }
}

let host = NSHostingView(rootView: Panel())
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 260), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.15)); host.layoutSubtreeIfNeeded()

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
let height = host.bounds.height
func top(_ v: NSView) -> CGRect {
    let r = v.convert(v.bounds, to: host)
    return CGRect(x: r.minX, y: host.isFlipped ? r.minY : height - r.maxY, width: r.width, height: r.height)
}
func says(_ s: NSShadow?) -> String {
    guard let s, let c = s.shadowColor else { return "none" }
    return "offset \(Int(s.shadowOffset.width)),\(Int(s.shadowOffset.height)) blur \(Int(s.shadowBlurRadius)) alpha \(String(format: "%.1f", c.alphaComponent))"
}
func blue() -> NSView? { all(host).first { v in top(v).width == 60 && top(v).height == 40 } }
func card() -> NSView? { all(host).first { v in top(v).width == 80 && top(v).height == 40 && !(v is NSTextField) } }
func text() -> NSView? { all(host).first { ($0 as? NSTextField)?.stringValue == "card" } }
// how dark the panel is drawn at a point from its top left
func grey(_ x: CGFloat, _ y: CGFloat) -> Int {
    let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: rep)
    let c = rep.colorAt(x: Int(x), y: Int(y))!
    return Int((c.redComponent + c.greenComponent + c.blueComponent) / 3 * 255)
}
func report() {
    print("card: \(says(card()?.shadow)); its text: \(says(text()?.shadow))")
    print("blue: \(says(blue()?.shadow))")
    if let b = blue().map(top) {
        let under = grey(b.midX, b.maxY + 6), over = grey(b.midX, b.minY - 6), far = grey(10, 10)
        print("under the blue darker than above it: \(under < over - 10), above it as the panel: \(abs(over - far) <= 6)")
    }
}
report()
func press() {
    let b = all(host).compactMap { $0 as? NSButton }.first { $0.title == "switch" }!
    b.performClick(nil)
    RunLoop.main.run(until: Date().addingTimeInterval(0.1)); host.layoutSubtreeIfNeeded()
}
press(); print("switched off"); report()
press(); print("switched on"); report()
