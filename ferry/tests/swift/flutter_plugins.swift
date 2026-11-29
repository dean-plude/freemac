// What LocalSend's Flutter plugins ask of Swift's Mac overlays
// (freemac 1.277): a path monitor (connectivity_plus), UTType
// (file_selector), NSDictionary and NSArray literals, a dispatch group's
// notify (desktop_drop), a CGMutablePath built in Swift, and a Logger's log,
// each called as an app built on a Mac calls it.
import AppKit
import Network
import UniformTypeIdentifiers
import os

let png = UTType("public.png")
print("UTType png: \(png?.identifier ?? "none"), extension \(png?.preferredFilenameExtension ?? "none")")
let byExtension = UTType(filenameExtension: "txt")
print("by extension txt: \(byExtension?.conforms(to: .text) == true)")

// (as an app built on a Mac calls them, from its literals)
let d = NSDictionary(dictionaryLiteral: ("a", 1), ("b", "two"))
let a = NSArray(arrayLiteral: 1, "two", 3.0)
print("NSDictionary literal: \(d.count) \(d["b"] as? String ?? "?"), NSArray literal: \(a.count)")

let path = CGPathCreateMutable()!.takeRetainedValue()
path.move(to: CGPoint(x: 0, y: 0))
path.addLine(to: CGPoint(x: 10, y: 0))
path.addLine(to: CGPoint(x: 10, y: 5))
path.closeSubpath()
let box = CGPathGetBoundingBox(path)
print("path bounds: \(box.width) x \(box.height)")

let logger = Logger(subsystem: "freemac.test", category: "flutter")
_ = logger.logObject
print("a logger's log: yes")

let monitor = NWPathMonitor()
let raw = dispatch_group_create()
let group = unsafeBitCast(raw, to: OS_dispatch_group.self)
dispatch_group_enter(raw)
var told = false
monitor.pathUpdateHandler = { path in
    if !told {
        told = true
        print("path monitor told: yes, loopback-only or online: \(path.status == .satisfied || path.status == .unsatisfied)")
        dispatch_group_leave(raw)
    }
}
monitor.start(queue: OS_dispatch_queue(label: "monitor"))
group.notify(queue: OS_dispatch_queue.main) {
    monitor.cancel()
    print("group notified on the main queue: \(Thread.isMainThread)")
    exit(0)
}
DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
    print("timed out")
    exit(1)
}
dispatchMain()
