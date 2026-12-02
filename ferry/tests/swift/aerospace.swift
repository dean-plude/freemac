// What AeroSpace asks of Network (freemac 1.300): the classic NWListener
// and NWConnection over a Unix socket, as its server and its aerospace
// command talk. A listener on a path, a connection to it, a request sent
// and answered, the reply read to its end, then both cancelled.
import Foundation
import Network

let path = NSTemporaryDirectory() + "ferry-aerospace-test.sock"
let params = NWParameters.tcp
params.requiredLocalEndpoint = NWEndpoint.unix(path: path)
params.allowLocalEndpointReuse = true
let listener = try! NWListener(using: params)
let server = OS_dispatch_queue(label: "server")

func readAll(_ c: NWConnection, _ into: Data, _ done: @escaping (Data) -> Void) {
    c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, isComplete, error in
        var got = into
        if let data { got.append(data) }
        if isComplete || error != nil { done(got) } else { readAll(c, got, done) }
    }
}

listener.newConnectionHandler = { c in
    c.start(queue: server)
    c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, _, _ in
        let asked = String(decoding: data ?? Data(), as: UTF8.self)
        print("server got: \(asked)")
        c.send(content: Data("{\"exitCode\":0,\"stdout\":\"1\\n2\\n3\"}".utf8),
               contentContext: .finalMessage, isComplete: true,
               completion: .contentProcessed { _ in c.cancel() })
    }
}
listener.stateUpdateHandler = { state in
    guard case .ready = state else { return }
    print("listener ready")
    let c = NWConnection(to: .unix(path: path), using: .tcp)
    c.stateUpdateHandler = { state in
        guard case .ready = state else { return }
        print("connection ready")
        var sent = false
        c.send(content: Data("{\"args\":[\"list-workspaces\",\"--all\"]}".utf8),
               completion: .contentProcessed { error in sent = error == nil })
        readAll(c, Data()) { reply in
            print("client sent: \(sent), got: \(String(decoding: reply, as: UTF8.self))")
            c.cancel()
            listener.cancel()
            print("socket file left: \(FileManager.default.fileExists(atPath: path))")
            exit(0)
        }
    }
    c.start(queue: OS_dispatch_queue(label: "client"))
}
// a connection to nothing fails rather than hangs; then the listener starts
let none = NWConnection(to: .unix(path: path + ".none"), using: .tcp)
none.stateUpdateHandler = { state in
    if case .failed(let error) = state {
        print("connecting to nothing: failed, \(error)")
        listener.start(queue: server)
    }
}
none.start(queue: OS_dispatch_queue(label: "none"))

DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
    print("timed out")
    exit(1)
}
dispatchMain()
