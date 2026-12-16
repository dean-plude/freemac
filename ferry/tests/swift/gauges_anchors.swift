// SPDX-License-Identifier: GPL-3.0-or-later
//
// Gauges, light and dark, and anchors (freemac 1.434). A Gauge shows its
// label, its bounds and its current value, as a bar by default, and a
// gauge style of the app's own is given the value as a fraction of the way
// between the bounds. A view reads the colour scheme its window is drawn
// in, and preferredColorScheme makes its window dark. An anchor passed up
// with anchorPreference knows where its view is, so a GeometryReader in
// overlayPreferenceValue turns it into a rectangle in its own coordinates;
// frame(in: .global) and frame(in: .named(...)) say where a reader is.
// Before, apps that used any of these couldn't start.
import AppKit
import Combine
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

struct Percent: GaugeStyle {
    func makeBody(configuration: Configuration) -> some View {
        Text("custom \(Int((configuration.value * 100).rounded()))")
    }
}

struct Spot: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

final class Model: ObservableObject {
    @Published var dark = false
    @Published var tick = 0
}

func r(_ f: CGRect) -> String { "\(Int(f.minX.rounded())),\(Int(f.minY.rounded())) \(Int(f.width.rounded()))x\(Int(f.height.rounded()))" }

struct Scheme: View {
    @Environment(\.colorScheme) var scheme
    var body: some View { Text("scheme \(scheme == .dark ? "dark" : "light")") }
}

struct Panel: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Gauge(value: 30, in: 0...100) {
                Text("CPU")
            } currentValueLabel: {
                Text("30%")
            } minimumValueLabel: {
                Text("0")
            } maximumValueLabel: {
                Text("100")
            }
            .frame(width: 200)
            Gauge(value: 4, in: 0...10) { Text("ignored") }.gaugeStyle(Percent())
            HStack {
                Gauge(value: 0.5) { Text("A") } currentValueLabel: { Text("50") }.gaugeStyle(.accessoryCircularCapacity)
                Gauge(value: 0.25) { Text("B") } currentValueLabel: { Text("25") }.gaugeStyle(.accessoryCircular)
                Gauge(value: 0.75) { Text("C") }.gaugeStyle(.accessoryLinearCapacity).frame(width: 80)
            }
            Scheme().tag(m.tick)
            if m.dark { Text("asks for dark").preferredColorScheme(.dark) }
            HStack(spacing: 0) {
                Color.clear.frame(width: 30, height: 20)
                Color.blue.frame(width: 40, height: 20)
                    .anchorPreference(key: Spot.self, value: .bounds) { $0 }
            }
            .overlayPreferenceValue(Spot.self) { spot in
                GeometryReader { p in
                    if let spot { Text("spot \(r(p[spot]))").font(.caption) }
                }
            }
            .frame(width: 200, height: 20, alignment: .leading)
            GeometryReader { p in
                Text("reader global \(r(p.frame(in: .global))), named \(r(p.frame(in: .named("panel"))))")
            }
            .frame(width: 300, height: 20)
        }
        .coordinateSpace(name: "panel")
        .padding(12)
        .frame(width: 400, height: 360, alignment: .topLeading)
    }
}

let model = Model()
let host = NSHostingView(rootView: Panel(m: model))
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 360), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func settle() { for _ in 0..<3 { host.layoutSubtreeIfNeeded(); wait(0.1) } }
func texts() -> [String] { all(host).compactMap { ($0 as? NSTextField)?.stringValue } }
func appearance() -> String {
    guard let a = window.appearance else { return "none" }
    return a.name == NSAppearanceNameDarkAqua ? "dark" : "light"
}

settle()
for t in texts() { print(t) }
print("window appearance \(appearance())")
model.dark = true
settle()
print(texts().filter { $0.hasPrefix("scheme") || $0.hasPrefix("asks") })
print("window appearance \(appearance())")
model.dark = false
settle()
print(texts().filter { $0.hasPrefix("scheme") })
print("window appearance \(appearance())")
window.appearance = NSAppearance(named: NSAppearanceNameDarkAqua)
model.tick += 1
settle()
print(texts().filter { $0.hasPrefix("scheme") })
print("done")
exit(0)
