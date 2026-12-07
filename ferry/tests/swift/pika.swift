// SPDX-License-Identifier: GPL-3.0-or-later
//
// What Pika, the colour picker, asks of Ferry (freemac 1.389): a property
// wrapper of the app's own with a @StateObject inside it (the Defaults
// package's @Default) telling its view when the setting changes; a Menu
// whose label is views of its own, its items plain buttons; clear shapes
// and outlines letting clicks through to what is under them; a pull-down
// as wide as its title; a text field taken for the text being edited; and
// title-bar accessories placed beside the window's buttons.
import AppKit
import Combine
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)
_ = NSApplication.shared

func spin(_ seconds: Double = 0.1) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
func all<T>(_ v: NSView, _ type: T.Type) -> [T] {
    v.subviews.compactMap { $0 as? T } + v.subviews.flatMap { all($0, type) }
}
func window(_ view: NSView, _ size: NSSize) -> NSWindow {
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled],
                     backing: .buffered, defer: false)
    w.contentView = view
    w.makeKeyAndOrderFront(nil)
    spin()
    return w
}

// ---- a wrapper of the app's own, with a @StateObject in it

enum Store {
    static var format = "Hex"
    static let changed = PassthroughSubject<Void, Never>()
}
final class Watch: ObservableObject {
    var token: AnyCancellable?
    init() { token = Store.changed.sink { [weak self] in self?.objectWillChange.send() } }
}
@propertyWrapper struct Setting: DynamicProperty {
    @StateObject private var watch = Watch()
    init() {}
    var wrappedValue: String { Store.format }
}
struct FormatLabel: View {
    @Setting var format: String
    var body: some View { Text("format \(format)").fixedSize() }
}
let labelHost = NSHostingView(rootView: FormatLabel())
let labelWindow = window(labelHost, NSSize(width: 200, height: 40))
print("setting:", all(labelHost, NSTextField.self).map(\.stringValue))
Store.format = "RGB"
Store.changed.send()
spin()
print("setting changed elsewhere:", all(labelHost, NSTextField.self).map(\.stringValue))

// ---- a Menu labelled by views of its own, its items plain buttons

struct More: View {
    var body: some View {
        Menu {
            Button("Copy") {}
            Button("Paste") {}
        } label: {
            HStack { Text("More"); Text("…") }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
    }
}
let moreHost = NSHostingView(rootView: More())
let moreWindow = window(moreHost, NSSize(width: 200, height: 40))
let popups = all(moreHost, NSPopUpButton.self)
print("menu label's words:", all(moreHost, NSTextField.self).map(\.stringValue))
print("menu button draws over them nothing:", popups.count, popups.first?.isTransparent ?? false)
print("menu items:", (popups.first?.itemArray.dropFirst() ?? []).map(\.title))

// ---- clear shapes and outlines let clicks through

struct Covered: View {
    var body: some View {
        Button("Press") {}
            .frame(width: 100, height: 40)
            .overlay(Color.clear)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.gray, lineWidth: 2))
    }
}
let coveredHost = NSHostingView(rootView: Covered())
let coveredWindow = window(coveredHost, NSSize(width: 100, height: 40))
var hit = coveredHost.hitTest(NSPoint(x: coveredHost.frame.midX, y: coveredHost.frame.midY))
while let h = hit, !(h is NSButton), h !== coveredHost { hit = h.superview }
print("a click in the middle reaches the button:", hit is NSButton)

// ---- a pull-down is as wide as its title, a list as its widest item

let items = ["sRGB", "A much longer choice, seen only in the menu"]
let pull = NSPopUpButton(frame: .zero, pullsDown: true)
pull.addItems(withTitles: items)
pull.isBordered = false
let list = NSPopUpButton(frame: .zero, pullsDown: false)
list.addItems(withTitles: items)
print("pull-down by its title:", pull.intrinsicContentSize.width < 70,
      "list by its widest item:", list.intrinsicContentSize.width > 150)

// ---- a text field being edited is taken for the text

let field = NSTextField(frame: NSRect(x: 10, y: 10, width: 120, height: 22))
field.stringValue = "1e90ff"
let fieldView = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 40))
fieldView.addSubview(field)
print("not being edited, not a text:", !((field as AnyObject) is NSText))
let fieldWindow = window(fieldView, fieldView.frame.size)
fieldWindow.makeFirstResponder(field)
if let text = fieldWindow.firstResponder as? NSText {
    print("editing, the first responder is a text:", text.string ?? "")
} else {
    print("editing, the first responder is a text: no")
}

// ---- title-bar accessories beside the window's buttons

let barWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
let trailing = NSTitlebarAccessoryViewController()
trailing.view = NSView(frame: NSRect(x: 0, y: 0, width: 60, height: 20))
trailing.layoutAttribute = .trailing
barWindow.addTitlebarAccessoryViewController(trailing)
let leading = NSTitlebarAccessoryViewController()
leading.view = NSView(frame: NSRect(x: 0, y: 0, width: 30, height: 20))
leading.layoutAttribute = .leading
barWindow.addTitlebarAccessoryViewController(leading)
barWindow.makeKeyAndOrderFront(nil)
barWindow.display()
spin()
let zoom = barWindow.standardWindowButton(.zoomButton)!
print("accessories in the window:", trailing.view.window === barWindow, leading.view.window === barWindow)
print("leading after the buttons:", leading.view.frame.minX > zoom.frame.maxX,
      "trailing at the right end:", Int(trailing.view.frame.maxX) == 392)
print("both in the title bar:", Int(trailing.view.frame.midY) == 14, Int(leading.view.frame.midY) == 14)
_ = (labelWindow, moreWindow, coveredWindow)
