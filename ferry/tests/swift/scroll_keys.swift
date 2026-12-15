// SPDX-License-Identifier: GPL-3.0-or-later
//
// Page Up, Page Down, Home and End that the focused view leaves alone
// scroll the SwiftUI scroll view it is in (freemac 1.416), as a Mac's
// scroll view takes the keys that the views inside it don't use. A page
// keeps a little of the last one in view. A view outside any scroll view
// passes the keys on. A focused view scrolled out of sight keeps the
// focus, so the keys go on working.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

final class Model: ObservableObject { @Published var on = false }

struct Pane: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(spacing: 0) {
            Toggle("Outside", isOn: $m.on)
            ScrollView {
                VStack(spacing: 0) {
                    Toggle("Inside", isOn: $m.on)
                    ForEach(0..<40, id: \.self) { i in
                        Text("Row \(i)").frame(width: 200, height: 20)
                    }
                }
            }
            .frame(width: 200, height: 100)
        }
    }
}

final class Watch: NSView {
    var passed = 0
    override func keyDown(_ e: NSEvent) { passed += 1 }
}

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
let m = Model()
let host = NSHostingView(rootView: Pane(m: m))
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 140), styleMask: [],
                      backing: .buffered, defer: false)
let outer = Watch(frame: NSRect(x: 0, y: 0, width: 200, height: 140))
window.contentView = outer
outer.addSubview(host)
host.frame = outer.bounds
func settle() { host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.15)); host.layoutSubtreeIfNeeded() }
settle()

func button(_ s: String) -> NSView? { all(host).first { ($0 as? NSButton)?.title == s } }
func top(_ s: String) -> CGFloat {
    guard let v = all(host).first(where: { ($0 as? NSTextField)?.stringValue == s }) else { return .nan }
    return v.convert(v.bounds, to: host).minY
}
func press(_ key: Int, _ mods: NSEvent.ModifierFlags = []) {
    let c = String(Character(UnicodeScalar(UInt32(key))!))
    let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0, windowNumber: 0,
                             context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: 0)!
    (window.firstResponder as? NSView)?.keyDown(e)
    settle()
}

let inside = button("Inside"), outside = button("Outside")
print("both toggles shown:", inside != nil, outside != nil)
print("Row 0 at first:", top("Row 0"))
window.makeFirstResponder(inside)
press(NSPageDownFunctionKey)
print("Page Down: a page less 10 points:", top("Row 0"))
press(NSPageDownFunctionKey)
print("again:", top("Row 0"))
press(NSPageUpFunctionKey)
print("Page Up:", top("Row 0"))
press(NSEndFunctionKey)
print("End: the last row at the bottom:", top("Row 39"))
print("the toggle scrolled out of view keeps the focus:", window.firstResponder === inside)
press(NSHomeFunctionKey)
print("Home: back to the top:", top("Row 0"))
press(NSPageDownFunctionKey, .shift)
print("with Shift it is not a scroll:", top("Row 0"), "passed on:", outer.passed)
window.makeFirstResponder(outside)
press(NSPageDownFunctionKey)
print("from outside the scroll view nothing moves:", top("Row 0"), "passed on:", outer.passed)
exit(0)
