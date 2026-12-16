// SPDX-License-Identifier: GPL-3.0-or-later
//
// Navigation by value (freemac 1.432). In a NavigationStack, a
// NavigationLink to a value pushes the value, and the stack shows the
// view that navigationDestination(for:) gives for its type, with a Back
// button that pops it. The values are the app's own path where it gives
// one, an array or a NavigationPath, so the app can push and pop by
// changing it. navigationDestination(isPresented:) and (item:) show their
// view while the binding is set, and Back clears it. The root keeps its
// state under what is pushed. Before, navigationDestination was missing,
// so apps that used it couldn't start, and a link to a value did nothing
// in a stack.
import AppKit
import Combine
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

struct Fruit: Hashable { var name: String }

final class Model: ObservableObject {
    @Published var path: [Int] = []
    @Published var fruits = NavigationPath()
    @Published var about = false
    @Published var item: Int? = nil
}

struct Counter: View {
    @State var count = 0
    var body: some View { Button("Count \(count)") { count += 1 } }
}

struct Free: View {
    var body: some View {
        NavigationStack {
            VStack {
                Text("Free root")
                Counter()
                NavigationLink("Number 3", value: 3)
                NavigationLink("Apple", value: Fruit(name: "Apple"))
            }
            .navigationDestination(for: Int.self) { n in
                VStack {
                    Text("Number page \(n)")
                    NavigationLink("Next", value: n + 1)
                }
            }
            .navigationDestination(for: Fruit.self) { f in Text("Fruit page \(f.name)") }
        }
    }
}

struct Bound: View {
    @ObservedObject var m: Model
    var body: some View {
        NavigationStack(path: $m.path) {
            Text("Bound root")
                .navigationDestination(for: Int.self) { n in Text("Bound page \(n)") }
                .navigationDestination(isPresented: $m.about) { Text("About page") }
                .navigationDestination(item: $m.item) { i in Text("Item page \(i)") }
        }
    }
}

struct Pathed: View {
    @ObservedObject var m: Model
    var body: some View {
        NavigationStack(path: $m.fruits) {
            Text("Path root")
                .navigationDestination(for: Fruit.self) { f in Text("Path fruit \(f.name)") }
        }
    }
}

let model = Model()
var hosts: [NSHostingView<AnyView>] = []
for v in [AnyView(Free()), AnyView(Bound(m: model)), AnyView(Pathed(m: model))] {
    let h = NSHostingView(rootView: v)
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [], backing: .buffered, defer: false)
    w.contentView = h
    hosts.append(h)
}
func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func settle() { for h in hosts { h.layoutSubtreeIfNeeded() }; wait(0.1); for h in hosts { h.layoutSubtreeIfNeeded() } }
func shows(_ i: Int) -> String {
    all(hosts[i]).compactMap { v -> String? in
        if let b = v as? NSButton { return "[\(b.title)]" }
        if let t = v as? NSTextField, !t.stringValue.isEmpty { return t.stringValue }
        return nil
    }.joined(separator: " ")
}
func click(_ i: Int, _ title: String) {
    guard let b = all(hosts[i]).compactMap({ $0 as? NSButton }).last(where: { $0.title == title }) else {
        print("no button \(title)"); return
    }
    b.performClick(nil); settle()
}
settle()
print("free:", shows(0))
click(0, "Count 0"); click(0, "Count 1")
click(0, "Number 3"); print("free:", shows(0))
click(0, "Next"); print("free:", shows(0))
click(0, "Back"); print("free:", shows(0))
click(0, "Back"); print("free:", shows(0))
click(0, "Apple"); print("free:", shows(0))
click(0, "Back"); print("free:", shows(0))

print("bound:", shows(1))
model.path = [1, 2]; settle(); print("bound:", shows(1))
click(1, "Back"); print("bound:", shows(1), "path", model.path)
model.path = []; model.about = true; settle(); print("bound:", shows(1))
click(1, "Back"); print("bound:", shows(1), "about", model.about)
model.item = 7; settle(); print("bound:", shows(1))
click(1, "Back"); print("bound:", shows(1), "item", model.item as Any)

print("path:", shows(2))
model.fruits.append(Fruit(name: "Pear")); settle(); print("path:", shows(2), "count", model.fruits.count)
click(2, "Back"); print("path:", shows(2), "count", model.fruits.count)
print("done")
exit(0)
