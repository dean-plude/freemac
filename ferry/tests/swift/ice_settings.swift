// SPDX-License-Identifier: GPL-3.0-or-later
//
// SwiftUI as Ice's settings window builds it (freemac 1.286): a sidebar
// List whose rows choose the pane a click lands on, under a header in a
// big font of its own; rows that put a switch or a menu beside a label of
// the row's own, the control's own label hidden with .labelsHidden(),
// LabeledContent's too; and a Menu among views, a pull-down button whose
// items are its views: an inline picker's choices, the chosen one checked,
// a divider and a button.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

enum Pane: String, CaseIterable, Hashable { case general = "General", layout = "Layout", about = "About" }
enum Tint: String, CaseIterable, Hashable, Identifiable {
    case none = "None", solid = "Solid"
    var id: Self { self }
}

final class Model: ObservableObject {
    @Published var pane = Pane.general
    @Published var show = true
    @Published var tint = Tint.none
    @Published var icon = "Dot"
    @Published var chose = 0
}

struct RowToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        LabeledContent {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .labelsHidden()
                .toggleStyle(.switch)
        } label: {
            configuration.label
        }
    }
}

struct Settings: View {
    @ObservedObject var m: Model
    var body: some View {
        NavigationSplitView {
            List(selection: $m.pane) {
                Section {
                    ForEach(Pane.allCases, id: \.self) { Text($0.rawValue) }
                } header: {
                    Text("Ice").font(.system(size: 36))
                }
            }
        } detail: {
            VStack {
                Text("Pane: " + m.pane.rawValue)
                Toggle("Show icon", isOn: $m.show).toggleStyle(RowToggleStyle())
                LabeledContent("Tint") {
                    LabeledContent {
                        Picker(selection: $m.tint) {
                            ForEach(Tint.allCases) { Text($0.rawValue).tag($0) }
                        } label: { Text("Tint") }
                    } label: { Text("Tint") }
                    .labelsHidden()
                }
                LabeledContent("Icon") {
                    Menu {
                        Picker("Icon", selection: $m.icon) {
                            Text("Dot").tag("Dot")
                            Text("Cube").tag("Cube")
                        }
                        .pickerStyle(.inline)
                        Divider()
                        Button("Choose image…") { m.chose += 1 }
                    } label: {
                        Text(m.icon)
                    }
                }
            }
            .frame(width: 300)
        }
    }
}

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
let model = Model()
let host = NSHostingView(rootView: Settings(m: model))
host.frameSize = NSSize(width: 700, height: 400)
func settle() { host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.1)); host.layoutSubtreeIfNeeded() }
settle()

func labels() -> [String] { all(host).compactMap { ($0 as? NSTextField)?.stringValue } }
let header = all(host).compactMap { $0 as? NSTextField }.first { $0.stringValue == "Ice" }
print("the header keeps its font:", header?.font?.pointSize == 36)
print("a hidden label shows once:", labels().filter { $0 == "Show icon" }.count == 1,
      all(host).contains { $0 is NSSwitch })
print("LabeledContent hides its label too:", labels().filter { $0 == "Tint" }.count == 1)

let pull = all(host).compactMap { $0 as? NSPopUpButton }.first { $0.pullsDown }
print("a menu is a pull-down:", pull != nil)
print("no item is left as a view:", !all(host).contains { ($0 as? NSButton)?.title == "Choose image…" })
func items() -> [String] { (pull?.menu?.items ?? []).map { $0.isSeparatorItem ? "-" : ($0.state == .on ? "*" : "") + $0.title } }
print("its items:", items())
func choose(_ title: String) {
    if let i = pull?.menu?.items.first(where: { $0.title == title && $0.action != nil }), let a = i.action {
        NSApplication.shared.sendAction(a, to: i.target, from: i)
    }
}
choose("Cube")
choose("Choose image…")
settle()
print("chosen:", model.icon, model.chose)
let pull2 = all(host).compactMap { $0 as? NSPopUpButton }.first { $0.pullsDown }
print("its items now:", (pull2?.menu?.items ?? []).map { $0.isSeparatorItem ? "-" : ($0.state == .on ? "*" : "") + $0.title })

let rows = all(host).compactMap { $0 as? NSButton }.filter { ["General", "Layout", "About"].contains($0.title) }
print("rows to click:", rows.map { $0.title })
rows.first { $0.title == "Layout" }?.performClick(nil)
settle()
print("a click chooses:", model.pane.rawValue, labels().contains("Pane: Layout"))
