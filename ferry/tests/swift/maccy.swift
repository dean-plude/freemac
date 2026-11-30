// SPDX-License-Identifier: GPL-3.0-or-later
//
// SwiftUI as Maccy's popup and settings use it (freemac 1.282): a search
// field that @FocusState puts the typing in and whose binding follows each
// key, an onTapGesture around rows that leaves the field and buttons inside
// it their own clicks, a Picker whose choices are a ForEach's ids with no
// .tag, a Spacer inside a frame inside an HStack, and an Observable model
// whose change brings the views up to date, also where only a ForEach's
// rows read it, as CotEditor's status bar counts are (freemac 1.288).
import AppKit
import Observation
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

enum Mode: String, CaseIterable, Identifiable {
    case exact, fuzzy, regexp
    var id: Self { self }
}

// what @Observable writes, by hand: the toolchain's macro plugin isn't here
@available(macOS 14, *)
final class Model: Observable {
    private let registrar = ObservationRegistrar()
    private var _count = 0
    var count: Int {
        get { registrar.access(self, keyPath: \.count); return _count }
        set { registrar.withMutation(of: self, keyPath: \.count) { _count = newValue } }
    }
}

@available(macOS 14, *)
struct Popup: View {
    @State var query = ""
    @State var mode = Mode.exact
    @FocusState var searching: Bool
    @Bindable var model: Model
    var body: some View {
        VStack {
            TextField("Search", text: $query)
                .focused($searching)
            Text("query: \(query)")
            Text("count: \(model.count)")
            Picker("Search", selection: $mode) {
                ForEach(Mode.allCases) { Text($0.rawValue) }
            }
            HStack {
                Text("Quit")
                Spacer().frame(maxWidth: .infinity)
                Text("⌘Q")
            }
            .frame(width: 300)
            Button("Clear") { query = "" }
        }
        .padding()
        .contentShape(Rectangle())
        .onTapGesture { print("row tapped") }
        .onAppear { searching = true }
    }
}

// the model held as a plain property, read only inside a ForEach's rows
@available(macOS 14, *)
struct Counts: View {
    var model: Model
    var body: some View {
        HStack {
            ForEach(["Lines", "Characters"], id: \.self) { name in
                Text("\(name): \(model.count)")
            }
        }
    }
}

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
func texts(_ v: NSView) -> [String] {
    all(v).compactMap { ($0 as? NSTextField).flatMap { $0.isEditable ? nil : $0.stringValue } }
}
func spin() { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }

@available(macOS 14, *)
func run() {
    let model = Model()
    let window = NSWindow(contentRect: NSMakeRect(0, 0, 360, 300), styleMask: [.titled], backing: .buffered, defer: false)
    let host = NSHostingView(rootView: Popup(model: model))
    window.contentView = host
    window.makeKeyAndOrderFront(nil)
    host.layoutSubtreeIfNeeded()
    spin()

    let field = all(host).compactMap { $0 as? NSTextField }.first { $0.isEditable }!
    let r = window.firstResponder
    let focused = r === field || ((r as? NSTextView)?.delegate as AnyObject?) === field
    print("search field has the typing: \(focused)")

    field.stringValue = "Meet"
    NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: field)
    field.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: field))
    spin()
    host.layoutSubtreeIfNeeded()
    print("texts: \(texts(host))")

    // hitTest takes a point in the view's superview's coordinates
    let mid = field.convert(NSPoint(x: field.bounds.midX, y: field.bounds.midY), to: nil)
    let top = window.contentView!
    let hit = top.hitTest(top.superview?.convert(mid, from: nil) ?? mid)
    print("a click on the field goes to it: \(hit === field || hit?.isDescendant(of: field) == true)")
    let clear = all(host).compactMap { $0 as? NSButton }.first { $0.title == "Clear" }!
    let cmid = clear.convert(NSPoint(x: clear.bounds.midX, y: clear.bounds.midY), to: nil)
    print("a click on Clear goes to it: \(top.hitTest(top.superview?.convert(cmid, from: nil) ?? cmid) === clear)")

    if let menu = all(host).compactMap({ $0 as? NSPopUpButton }).first {
        print("picker: \(menu.itemTitles ?? []) chosen \(menu.titleOfSelectedItem ?? "none")")
        menu.selectItem(at: 2)
        _ = menu.target?.perform(menu.action, with: menu)
        spin()
        print("picker after choosing: \(menu.titleOfSelectedItem ?? "none")")
    }

    let quit = all(host).compactMap { $0 as? NSTextField }.first { $0.stringValue == "Quit" }!
    let keys = all(host).compactMap { $0 as? NSTextField }.first { $0.stringValue == "⌘Q" }!
    print("row spans the frame: \(keys.frame.maxX - quit.frame.minX > 250)")

    model.count = 3
    spin()
    host.layoutSubtreeIfNeeded()
    print("after the model changed: \(texts(host).filter { $0.hasPrefix("count") })")

    let bar = NSWindow(contentRect: NSMakeRect(0, 0, 300, 40), styleMask: [.titled], backing: .buffered, defer: false)
    let counts = NSHostingView(rootView: Counts(model: model))
    bar.contentView = counts
    bar.orderFront(nil)
    counts.layoutSubtreeIfNeeded()
    spin()
    model.count = 7
    spin()
    counts.layoutSubtreeIfNeeded()
    print("rows after the model changed: \(texts(counts))")
}

if #available(macOS 14, *) { run() } else { print("not macOS 14") }
