// SPDX-License-Identifier: GPL-3.0-or-later
//
// Colour effects and blur (freemac 1.425). Views inside grayscale,
// saturation, brightness, contrast, colorMultiply, hueRotation,
// colorInvert and luminanceToAlpha are drawn with their colours changed
// that way, nested effects one after another, and views inside blur are
// drawn blurred, the blur spreading outside them. An effect turned off
// draws the views as they are again. Before, Ferry drew all of these as
// if there were no effect, and an app using contrast, colorInvert or
// luminanceToAlpha didn't start.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

let red = Color(red: 0.9, green: 0.1, blue: 0.1)
struct Panel: View {
    @State var on = true
    var body: some View {
        ZStack {
            Color.white
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    red.frame(width: 30, height: 30)
                    red.frame(width: 30, height: 30).grayscale(1)
                    red.frame(width: 30, height: 30).saturation(0.5)
                    red.frame(width: 30, height: 30).brightness(0.3)
                    red.frame(width: 30, height: 30).contrast(0.5)
                }
                HStack(spacing: 10) {
                    red.frame(width: 30, height: 30).colorMultiply(Color(red: 1, green: 1, blue: 0))
                    red.frame(width: 30, height: 30).hueRotation(.degrees(120))
                    red.frame(width: 30, height: 30).colorInvert()
                    red.frame(width: 30, height: 30).grayscale(1).colorInvert()
                    Color.white.frame(width: 30, height: 30).luminanceToAlpha()
                }
                HStack(spacing: 30) {
                    Color.black.frame(width: 30, height: 30).blur(radius: 3)
                    Color.black.frame(width: 30, height: 30).blur(radius: on ? 3 : 0)
                    Button("switch") { on.toggle() }.grayscale(on ? 1 : 0)
                }
            }
        }
        .frame(width: 260, height: 160)
    }
}

let host = NSHostingView(rootView: Panel())
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 260, height: 160), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.15)); host.layoutSubtreeIfNeeded()

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
let height = host.bounds.height
func top(_ v: NSView) -> CGRect {
    let r = v.convert(v.bounds, to: host)
    return CGRect(x: r.minX, y: host.isFlipped ? r.minY : height - r.maxY, width: r.width, height: r.height)
}
// the squares, left to right and top to bottom
func squares() -> [CGRect] {
    all(host).map(top).filter { $0.width == 30 && $0.height == 30 }
        .sorted { abs($0.minY - $1.minY) > 2 ? $0.minY < $1.minY : $0.minX < $1.minX }
}
var rep: NSBitmapImageRep!
func snap() {
    rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: rep)
}
func colour(_ x: CGFloat, _ y: CGFloat) -> String {
    let c = rep.colorAt(x: Int(x), y: Int(y))!
    func k(_ v: CGFloat) -> Int { Int((v * 10).rounded()) }
    return "\(k(c.redComponent)) \(k(c.greenComponent)) \(k(c.blueComponent))"
}
func grey(_ x: CGFloat, _ y: CGFloat) -> Int {
    let c = rep.colorAt(x: Int(x), y: Int(y))!
    return Int((c.redComponent + c.greenComponent + c.blueComponent) / 3 * 255)
}
snap()
let s = squares()
print("squares: \(s.count)")
let names = ["plain", "grayscale", "saturation 0.5", "brightness 0.3", "contrast 0.5",
             "multiplied by yellow", "hue turned 120", "inverted", "grey then inverted", "white as alpha"]
for (i, n) in names.enumerated() where i < s.count {
    print("\(n): \(colour(s[i].midX, s[i].midY)) (tenths of red green blue)")
}
func blurs() {
    snap()
    let q = squares()
    guard q.count >= 12 else { print("blurred squares missing"); return }
    for (i, b) in [q[10], q[11]].enumerated() {
        let middle = grey(b.midX, b.midY), edge = grey(b.minX + 1, b.midY), outside = grey(b.minX - 3, b.midY)
        print("black square \(i + 1): middle dark \(middle < 40), edge softened \(edge > 60), shade outside \(outside < 245)")
    }
}
blurs()
func press() {
    let b = all(host).compactMap { $0 as? NSButton }.first { $0.title == "switch" }!
    b.performClick(nil)
    RunLoop.main.run(until: Date().addingTimeInterval(0.1)); host.layoutSubtreeIfNeeded()
}
press(); print("blur turned off"); blurs()
press(); print("blur turned on"); blurs()
