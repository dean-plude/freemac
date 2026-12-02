// What AeroSpace's menu bar label and its tracing ask of Ferry (freemac
// 1.301): ImageRenderer draws a SwiftUI view to a picture, which
// Image(cgImage:scale:label:) shows at the scale given, and os's
// OSSignposter, whose intervals are made and ended though nothing records
// them.
import AppKit
import SwiftUI
import os

struct Label: View {
    let text: String
    var body: some View {
        HStack(spacing: 6) {
            Text(text).font(.system(.largeTitle, design: .monospaced)).foregroundStyle(Color.black)
        }
    }
}

_ = NSApplication.shared
let renderer = ImageRenderer(content: Label(text: "1"))
guard let cg = renderer.cgImage else { print("no picture"); exit(1) }
let w = CGImageGetWidth(cg), h = CGImageGetHeight(cg)
print("picture made: \(w > 0 && h > 0), taller than wide: \(h > w), at least 26 high: \(h >= 26)")
// some of its pixels are drawn, and not all
var ink = 0, total = 0
let made: NSBitmapImageRep? = NSBitmapImageRep(cgImage: cg)
if let rep = made, let data = rep.bitmapData {
    total = rep.pixelsWide * rep.pixelsHigh
    for i in 0..<total where data[i * rep.samplesPerPixel + 3] > 128 { ink += 1 }
}
print("drawn: \(ink > 0 && ink < total / 2)")
renderer.scale = 2
if let cg2 = renderer.cgImage { print("scale 2 doubles it: \(CGImageGetWidth(cg2) == 2 * w)") }

// Image(cgImage, scale: 2) is half the picture's size, in points
let host = NSHostingView(rootView: Image(cg, scale: 2, label: Text("1")))
let fit = host.fittingSize
print("shown at half size: \(fit.width == CGFloat(w) / 2 && fit.height == CGFloat(h) / 2)")

// (on a Mac OSLog is this class; Ferry's OSLog is Logger's own, so the
// Mac's name of it is used, as the app's compiled calls name it)
let log = OS_os_log(subsystem: "bobko.aerospace", category: .pointsOfInterest)
print("signposts enabled: \(log.signpostsEnabled)")
let signposter = OSSignposter(logHandle: log)
let id = signposter.makeSignpostID()
print("ids differ: \(id != signposter.makeSignpostID()), not null: \(id != .null)")
let state = signposter.beginInterval("refresh", id: id)
signposter.endInterval("refresh", state)
let sum = signposter.withIntervalSignpost("layout") { 2 + 3 }
print("interval ran: \(sum)")
let fresh = OSSignpostIntervalState.beginState(id: id)
print("first end: \(checkForErrorAndConsumeState(state: fresh)), second: \(checkForErrorAndConsumeState(state: fresh))")
