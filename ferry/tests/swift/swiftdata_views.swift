// SPDX-License-Identifier: GPL-3.0-or-later
//
// SwiftData in SwiftUI views (freemac 1.433), as Xcode's app template
// sets it up: modelContainer(for:) gives the views inside a context,
// @Environment(\.modelContext) reads it, and @Query lists the models,
// sorted as asked, coming up to date when one is inserted or deleted, or
// when a model the view shows changes. A container asked for by type is
// made once, so the same models are there on every pass. The model here
// is written out as @Model expands it, since the macro isn't run here,
// and the unsorted query names its descriptor, since Ferry's compiler
// can't work out a bare @Query's type.
// Before, modelContainer, modelContext and @Query were missing, so apps
// that used them couldn't start.
import AppKit
import Observation
import SwiftData
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

final class Item: PersistentModel {
    var title: String {
        get { _$observationRegistrar.access(self, keyPath: \.title); return getValue(forKey: \.title) }
        set { _$observationRegistrar.withMutation(of: self, keyPath: \.title) { setValue(forKey: \.title, to: newValue) } }
    }
    var order: Int {
        get { _$observationRegistrar.access(self, keyPath: \.order); return getValue(forKey: \.order) }
        set { _$observationRegistrar.withMutation(of: self, keyPath: \.order) { setValue(forKey: \.order, to: newValue) } }
    }
    init(title: String, order: Int) {
        self.title = title
        self.order = order
    }
    private var _$backingData: any BackingData<Item> = Item.createBackingData()
    var persistentBackingData: any BackingData<Item> {
        get { _$backingData }
        set { _$backingData = newValue }
    }
    static var schemaMetadata: [Schema.PropertyMetadata] {
        [Schema.PropertyMetadata(name: "title", keypath: \Item.title, defaultValue: nil, metadata: nil),
         Schema.PropertyMetadata(name: "order", keypath: \Item.order, defaultValue: nil, metadata: nil)]
    }
    required init(backingData: any BackingData<Item>) { _$backingData = backingData }
    private let _$observationRegistrar = ObservationRegistrar()
}

struct Rows: View {
    @Query(sort: \Item.order, order: .reverse) var items: [Item]
    @Query(FetchDescriptor<Item>()) var unsorted: [Item]
    @Environment(\.modelContext) var context
    var body: some View {
        VStack(alignment: .leading) {
            Text("\(items.count) items")
            ForEach(items) { item in Text(item.title) }
            Button("Add") { context.insert(Item(title: "Item \(unsorted.count + 1)", order: unsorted.count + 1)) }
            Button("Rename") { items.first?.title = "Renamed" }
            Button("Delete") { if let i = items.last { context.delete(i) } }
        }
    }
}

let host = NSHostingView(rootView: Rows().modelContainer(for: Item.self, inMemory: true))
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 300), styleMask: [], backing: .buffered, defer: false)
window.contentView = host
func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func settle() { host.layoutSubtreeIfNeeded(); wait(0.1); host.layoutSubtreeIfNeeded() }
func shows() -> String {
    all(host).compactMap { ($0 as? NSTextField).map(\.stringValue) }.filter { !$0.isEmpty }.joined(separator: ", ")
}
func click(_ title: String) {
    all(host).compactMap { $0 as? NSButton }.first { $0.title == title }?.performClick(nil)
    settle()
}
settle()
print(shows())
click("Add"); print(shows())
click("Add"); click("Add"); print(shows())
click("Rename"); print(shows())
click("Delete"); print(shows())
// a second window asking for the container by type gets the same models
let second = NSHostingView(rootView: Rows().modelContainer(for: Item.self, inMemory: true))
second.frame = NSRect(x: 0, y: 0, width: 300, height: 300)
second.layoutSubtreeIfNeeded(); wait(0.1); second.layoutSubtreeIfNeeded()
print("second window:", all(second).compactMap { ($0 as? NSTextField).map(\.stringValue) }.filter { !$0.isEmpty }.joined(separator: ", "))
let c = try ModelContainer(for: Item.self, configurations: ModelConfiguration(for: Item.self, isStoredInMemoryOnly: true))
print("other container:", try c.mainContext.fetchCount(FetchDescriptor<Item>()))
print("done")
exit(0)
