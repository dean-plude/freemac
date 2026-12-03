// SPDX-License-Identifier: GPL-3.0-or-later
//
// What UTM, the virtual machine app, needs (freemac 1.309): #available
// answered from the macOS Ferry presents; a Section laid out as an app's
// inlined inits put one together (a header, the content, a footer and
// whether it is expanded); a toolbar's items shown, in a sheet along its
// bottom with the confirming button last; an alert shown by a sheet; a
// Grid's rows; a split view's style; TipKit's tips and their parameters;
// AppIntents' dependencies; and the IOKit and URL session settings it asks
// for as it starts.
import AppIntents
import AppKit
import SwiftUI
import TipKit

setvbuf(stdout, nil, _IONBF, 0)
_ = NSApplication.shared

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
func texts(_ v: NSView) -> [String] {
    all(v).compactMap { ($0 as? NSTextField).flatMap { $0.isEditable ? nil : $0.stringValue } }
}
func buttons(_ v: NSView) -> [NSButton] { all(v).compactMap { $0 as? NSButton }.filter { !$0.title.isEmpty } }
func spin() { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }

// ---- availability
if #available(macOS 14.5, *) { print("macOS 14.5 or later: true") } else { print("macOS 14.5 or later: false") }
if #available(macOS 26, *) { print("macOS 26 or later: true") } else { print("macOS 26 or later: false") }

// ---- a section put together field by field
typealias S = Section<Text, Text, EmptyView>
print("section is laid out as its parts: \(MemoryLayout<S>.size == MemoryLayout<(Text, Text, EmptyView, Binding<Bool>?)>.size)")
let made = unsafeBitCast((Text("Drives"), Text("Disk 1"), EmptyView(), Binding<Bool>?.none), to: S.self)

final class AppData: ObservableObject { let name = "Linux VM" }

struct Page: View {
    let section: S
    @State var shown = false
    @EnvironmentObject var data: AppData  // given to the view the sheet is shown from, not to the sheet
    var body: some View {
        VStack {
            Text(data.name)
            Form { section }
            Grid {
                GridRow { Text("CPU"); Text("4 cores") }
                GridRow { Text("Memory"); Text("4096 MiB") }
            }
            NavigationSplitView { Text("Library") } detail: { Text("Welcome") }
                .navigationSplitViewStyle(.balanced)
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Continue") { shown = true } }
            ToolbarItem(placement: .navigation) { Button("Go Back") {} }
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") {} }
        }
        .alert("Please select a boot image.", isPresented: $shown) { Button("OK") {} }
    }
}

struct Main: View {
    var body: some View {
        Text("Welcome to UTM")
            .sheet(isPresented: .constant(true)) { Page(section: made) }
            .environmentObject(AppData())
    }
}

let window = NSWindow(contentRect: NSMakeRect(0, 0, 640, 480), styleMask: [.titled], backing: .buffered, defer: false)
window.contentView = NSHostingView(rootView: Main())
window.makeKeyAndOrderFront(nil)
window.contentView!.layoutSubtreeIfNeeded()
window.display()
spin(); spin()
// a SwiftUI sheet is a window of its own, shown over the main one
let sheet = window.attachedSheet ?? NSApp.windows.first { $0 !== window }!
let host = sheet.contentView!
host.layoutSubtreeIfNeeded()
spin()
let t = texts(host)
print("section header and rows: \(t.contains("Drives")) \(t.contains("Disk 1"))")
print("sheet sees the app's object: \(t.contains("Linux VM"))")
print("grid rows: \(["CPU", "4 cores", "Memory", "4096 MiB"].allSatisfy(t.contains))")
print("split view: \(t.contains("Library")) \(t.contains("Welcome"))")
let bar = buttons(host).filter { ["Go Back", "Cancel", "Continue"].contains($0.title) }
    .sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
print("toolbar buttons, left to right: \(bar.map(\.title))")
let low = bar.map { $0.convert($0.bounds, to: nil).midY }
print("along the sheet's bottom: \(low.allSatisfy { $0 < 80 })")

// the confirming button shows an alert, a sheet of the sheet
bar.first { $0.title == "Continue" }?.performClick(nil)
spin(); spin()
let alert = sheet.attachedSheet
print("alert on the sheet: \(alert != nil) \(alert.map { texts($0.contentView!).contains("Please select a boot image.") } ?? false)")
if let alert { sheet.endSheet(alert); spin() }
print("alert gone: \(sheet.attachedSheet == nil)")

// ---- a machine's row in the list: a long one-line text is cut short so the row fits
struct Row: View {
    var body: some View {
        HStack {
            Image(systemName: "desktopcomputer").frame(width: 30, height: 30)
            VStack(alignment: .leading) {
                Text("Linux").font(.headline).lineLimit(1)
                Text("Standard PC (Q35 + ICH9, 2009) (alias of pc-q35-10.0) (q35)").font(.subheadline).lineLimit(1)
            }
            Spacer()
            Button { } label: { Label("Run", systemImage: "play.fill").labelStyle(.iconOnly) }.buttonStyle(.plain)
        }
    }
}
let rowHost = NSHostingView(rootView: Row().frame(width: 220, height: 40))
rowHost.frame = NSMakeRect(0, 0, 220, 40)
rowHost.layoutSubtreeIfNeeded()
let long = all(rowHost).compactMap { $0 as? NSTextField }.first { $0.stringValue.hasPrefix("Standard PC") }!
let parts = all(rowHost).map { $0.convert($0.bounds, to: rowHost) }.filter { $0.width > 0 }
print("row fits: \(parts.allSatisfy { $0.minX >= 0 && $0.maxX <= 220.5 }); long text cut short: \(long.frame.width < 200) \(long.lineBreakMode == .byTruncatingTail)")

// ---- CGRect's own helpers
let r = CGRect(x: 0.5, y: 1.2, width: 10.2, height: 3.1)
print("integral: \(r.integral == CGRect(x: 0, y: 1, width: 11, height: 4)); contains a rect: \(r.contains(CGRect(x: 1, y: 2, width: 2, height: 1))) \(r.contains(CGRect(x: 1, y: 2, width: 20, height: 1)))")
let (slice, rest) = r.divided(atDistance: 4, from: .minXEdge)
print("divided: \(slice.width) \(rest.minX)")

// ---- TipKit
struct NewTip: Tip {
    @Tips.Parameter(NewTip.self, "seen", false) static var seen: Bool
    var title: Text { Text("Create a virtual machine") }
}
let rule = Tips.Rule(NewTip.$seen) { PredicateExpressions.build_Equal(lhs: $0, rhs: PredicateExpressions.build_Arg(true)) }
try? Tips.configure()
print("tip has an id: \(!NewTip().id.isEmpty); rule before: \(rule.isSatisfied)")
NewTip.seen = true
print("parameter: \(NewTip.seen); rule after: \(rule.isSatisfied)")

// ---- AppIntents dependencies
final class Data1: Sendable { let name = "VM list" }
AppDependencyManager.shared.add(dependency: Data1())
struct Reader { @Dependency var data: Data1 }
print("dependency: \(Reader().data.name)")

// ---- IOKit's HID event system (which UTM declares itself) and the URL session's settings
@_silgen_name("IOHIDEventSystemClientCreateSimpleClient")
func IOHIDEventSystemClientCreateSimpleClient(_ allocator: CFAllocator?) -> CFTypeRef
@_silgen_name("IOHIDEventSystemClientCopyServices")
func IOHIDEventSystemClientCopyServices(_ client: CFTypeRef) -> CFArray?
let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
let services = IOHIDEventSystemClientCopyServices(client) as? [Any]
print("HID services: \(services?.count ?? -1)")
let config = URLSessionConfiguration.default
print("expensive and constrained by default: \(config.allowsExpensiveNetworkAccess) \(config.allowsConstrainedNetworkAccess)")
config.allowsExpensiveNetworkAccess = false
print("expensive after setting: \(config.allowsExpensiveNetworkAccess) copy \((config.copy() as! URLSessionConfiguration).allowsExpensiveNetworkAccess)")
