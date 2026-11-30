// SPDX-License-Identifier: GPL-3.0-or-later
//
// What CotEditor asks of the overlays and AppKit (freemac 1.287): Combine's
// prepend and append, merging five publishers, Swift 6.2's Observations
// following an observable value, a TCP listener and a connection to it over
// loopback, UTType's tags, typed notification messages, a document
// controller subclass made shared, a view controller's ViewLoading property
// and layout priorities as numbers. Built for macOS 26, as CotEditor is:
// macOS: 26.0
import AppKit
import Combine
import Network
import Observation
import UniformTypeIdentifiers

setvbuf(stdout, nil, _IONBF, 0)

// ---- Combine ----

var got: [Int] = []
let c1 = [3, 4].publisher.prepend(1, 2).append(5).append([6, 7]).sink { got.append($0) }
print("concatenated:", got)
got = []
let c2 = Just(1).merge(with: Just(2), Just(3), Just(4), Just(5)).sink { got.append($0) }
print("merged five:", got.sorted())
_ = (c1, c2)

// ---- UTType's tags ----

if let t = UTType(tag: "js", tagClass: .filenameExtension, conformingTo: nil) {
    print("js is", t.identifier, "conforms to source code:", t.conforms(to: .sourceCode))
}
print("plain text tags:", UTType.plainText.tags[.filenameExtension] ?? [])

// ---- typed notifications ----

let center = NotificationCenter()
var heard = 0
let token = center.addObserver(of: UserDefaults.standard, for: .didChange) { (_: UserDefaults.DidChangeMessage) in
    heard += 1
}
center.post(Notification(name: .NSUserDefaultsDidChange, object: UserDefaults.standard))

// ---- AppKit ----

final class DocumentController: NSDocumentController {}
_ = DocumentController()
print("shared is the subclass:", NSDocumentController.shared is DocumentController)

final class Panel: NSViewController {
    @ViewLoading var label: NSTextField
    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 40))
        label = NSTextField(labelWithString: "loaded")
    }
}
print("view loading:", Panel().label.stringValue)

let p = NSLayoutConstraint.Priority.defaultHigh + 1
print("priority:", p.rawValue, p > .defaultHigh, (NSLayoutConstraint.Priority.required - p))
print("margins:", NSView().edgeInsets(for: .margins(cornerAdaptation: nil)).left)

// ---- Observations ----

final class Counter: Observable, @unchecked Sendable {
    private let registrar = ObservationRegistrar()
    private var _value = 0
    var value: Int {
        get { registrar.access(self, keyPath: \.value); return _value }
        set { registrar.withMutation(of: self, keyPath: \.value) { _value = newValue } }
    }
}

let done = DispatchSemaphore(value: 0)

do {
    let counter = Counter()
    Task { @MainActor in
        var seen: [Int] = []
        for await v in Observations({ counter.value }) {
            seen.append(v)
            if v < 2 {
                counter.value = v + 1
            } else {
                break
            }
        }
        print("observed:", seen)
        print("message heard:", heard)
        center.removeObserver(token)
        await listen()
        done.signal()
    }
}

// ---- a listener and a connection over loopback ----

func listen() async {
    do {
        let params = NWParametersBuilder { TCP() }.localEndpoint(.hostPort(host: .ipv4(.loopback), port: 0))
        let listener = try NetworkListener(using: params)
        let server = Task {
            try await listener.run { connection in
                let bytes = try await connection.receive(exactly: 5).content
                try await connection.send(Data(bytes.reversed()))
            }
        }
        while listener.port == nil { try await Task.sleep(for: .milliseconds(10)) }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = listener.port!.rawValue.bigEndian
        addr.sin_addr.s_addr = UInt32(0x7f00_0001).bigEndian
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        _ = Array("hello".utf8).withUnsafeBytes { write(fd, $0.baseAddress, 5) }
        var back = [UInt8](repeating: 0, count: 5)
        var n = 0
        while n < 5 {
            let r = back.withUnsafeMutableBytes { read(fd, $0.baseAddress! + n, 5 - n) }
            if r <= 0 { break }
            n += r
        }
        close(fd)
        print("listener:", ok == 0, String(decoding: back, as: UTF8.self))
        server.cancel()
        listener.cancel()
    } catch {
        print("listener failed:", error)
    }
}

while done.wait(timeout: .now()) == .timedOut {
    RunLoop.main.run(until: Date().addingTimeInterval(0.02))
}
