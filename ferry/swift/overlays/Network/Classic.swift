// SPDX-License-Identifier: GPL-3.0-or-later
//
// Network's listeners and connections in their first Swift style, with
// callbacks on a dispatch queue (freemac 1.300, AeroSpace, whose window
// manager and its `aerospace` command talk over a Unix socket with them):
// NWParameters, NWListener and NWConnection. Written for Ferry from Apple's
// public documentation of these classes, over the computer's own sockets.
// TCP to a host and port and stream sockets at a path (NWEndpoint.unix) are
// carried; TLS, UDP and other protocols aren't. Their queues are a Mac's
// OS_dispatch_queue, as an app built there passes them.
import Darwin
import Dispatch
import Foundation

// ---- parameters ----------------------------------------------------------------------------

/// How a listener listens or a connection connects.
public final class NWParameters: CustomDebugStringConvertible, @unchecked Sendable {
    /// The endpoint a listener listens at, or a connection connects from.
    public var requiredLocalEndpoint: NWEndpoint?
    /// Whether a listener may take an address that was in use a moment ago.
    public var allowLocalEndpointReuse = false
    /// Whether a listener takes only connections from this computer.
    public var acceptLocalOnly = false
    public var includePeerToPeer = false
    public var preferNoProxies = false
    public var allowFastOpen = false

    var _tls = false

    public init() {}

    /// TCP's parameters, without TLS.
    public static var tcp: NWParameters { NWParameters() }

    /// TCP with TLS: carried as plain TCP is not, so a listener or
    /// connection made with these fails as unsupported.
    public static var tls: NWParameters {
        let p = NWParameters()
        p._tls = true
        return p
    }

    public func copy() -> NWParameters {
        let p = NWParameters()
        p.requiredLocalEndpoint = requiredLocalEndpoint
        p.allowLocalEndpointReuse = allowLocalEndpointReuse
        p.acceptLocalOnly = acceptLocalOnly
        p.includePeerToPeer = includePeerToPeer
        p.preferNoProxies = preferNoProxies
        p.allowFastOpen = allowFastOpen
        p._tls = _tls
        return p
    }

    public var debugDescription: String {
        "tcp" + (_tls ? ", tls" : "") + (requiredLocalEndpoint.map { ", local: \($0)" } ?? "")
    }
}

// ---- sockets -------------------------------------------------------------------------------

/// A socket for an endpoint: the descriptor, unbound and unconnected, and
/// the address to bind it to or connect it with.
private func _ferryOpen(_ endpoint: NWEndpoint) -> Result<(Int32, Data), NWError> {
    var address: Data
    let family: Int32
    switch endpoint {
    case .unix(let path):
        // a Mac's sockaddr_un: its length, its family and 104 bytes of path
        let bytes = Array(path.utf8)
        let room = 104
        guard bytes.count < room else { return .failure(.posix(.ENAMETOOLONG)) }
        var raw = [UInt8](repeating: 0, count: 2 + room)
        raw[0] = UInt8(raw.count)
        raw[1] = UInt8(AF_UNIX)
        raw.replaceSubrange(2..<(2 + bytes.count), with: bytes)
        address = Data(raw)
        family = AF_UNIX
    case .hostPort(let host, let port):
        switch host {
        case .ipv6(let a):
            var sa = sockaddr_in6()
            sa.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            sa.sin6_family = sa_family_t(AF_INET6)
            sa.sin6_port = port.rawValue.bigEndian
            withUnsafeMutableBytes(of: &sa.sin6_addr) { $0.copyBytes(from: a.rawValue) }
            address = withUnsafeBytes(of: &sa) { Data($0) }
            family = AF_INET6
        case .ipv4:
            guard var sa = try? _ferrySockaddr(endpoint) else { return .failure(.posix(.EAFNOSUPPORT)) }
            address = withUnsafeBytes(of: &sa) { Data($0) }
            family = AF_INET
        case .name(let name, _):
            // a host by name: its first address, from the system's resolver
            var hints = addrinfo()
            hints.ai_socktype = SOCK_STREAM
            var list: UnsafeMutablePointer<addrinfo>?
            let rc = getaddrinfo(name.isEmpty ? nil : name, String(port.rawValue), &hints, &list)
            guard rc == 0, let first = list else { return .failure(.dns(rc)) }
            defer { freeaddrinfo(list) }
            address = Data(bytes: first.pointee.ai_addr, count: Int(first.pointee.ai_addrlen))
            family = first.pointee.ai_family
        }
    default:
        return .failure(.posix(.EAFNOSUPPORT))
    }
    let fd = socket(family, SOCK_STREAM, 0)
    if fd < 0 { return .failure(NWError._errno) }
    _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
    if family != AF_UNIX {
        var one: Int32 = 1
        _ = setsockopt(fd, IPPROTO_TCP, 1 /* TCP_NODELAY */, &one, socklen_t(MemoryLayout<Int32>.size))
    }
    return .success((fd, address))
}

private func _ferryCall(_ fd: Int32, _ address: Data, _ call: (Int32, UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
    address.withUnsafeBytes { p in
        call(fd, p.baseAddress!.assumingMemoryBound(to: sockaddr.self), socklen_t(address.count))
    }
}

/// Waits until fd can be read, or the socket is closed: true when it can.
private func _ferryWait(_ socket: _FerrySocket, _ events: Int16) -> Bool {
    while !socket.isClosed {
        var p = pollfd(fd: socket.fd, events: events, revents: 0)
        let n = poll(&p, 1, 250)
        if n > 0 { return !socket.isClosed }
        if n < 0 && errno != EINTR { return false }
    }
    return false
}

// ---- listeners -----------------------------------------------------------------------------

/// Listens for connections and hands each to newConnectionHandler.
public final class NWListener: CustomDebugStringConvertible, @unchecked Sendable {
    /// Where a listener is in its life.
    public enum State: Equatable, Sendable {
        case setup
        case waiting(NWError)
        case ready
        case failed(NWError)
        case cancelled
    }

    public let parameters: NWParameters
    public var stateUpdateHandler: ((State) -> Void)?
    public var newConnectionHandler: ((NWConnection) -> Void)?
    public var newConnectionLimit: Int = Int.max
    public private(set) var state: State = .setup
    public private(set) var queue: OS_dispatch_queue?

    let _requestedPort: NWEndpoint.Port
    var _socket: _FerrySocket?
    var _boundPort: NWEndpoint.Port?
    var _unixPath: String?

    /// A listener on port (any free one by default) or at the parameters'
    /// requiredLocalEndpoint. Throws when the parameters can't be carried.
    public init(using parameters: NWParameters, on port: NWEndpoint.Port = .any) throws {
        if parameters._tls { throw NWError.posix(.EPROTONOSUPPORT) }
        self.parameters = parameters
        _requestedPort = port
    }

    /// The port it listens on, once ready.
    public var port: NWEndpoint.Port? { _boundPort }

    public var debugDescription: String {
        "[listener] " + (_unixPath ?? (_boundPort.map { "port \($0.rawValue)" } ?? "\(parameters)"))
    }

    func _tell(_ s: State) {
        state = s
        guard let q = queue, let h = stateUpdateHandler else { return }
        q.async { h(s) }
    }

    /// Starts listening, telling its state and its connections on queue.
    public func start(queue: OS_dispatch_queue) {
        guard self.queue == nil else { return }
        self.queue = queue
        switch _bind() {
        case .failure(let e):
            _tell(.failed(e))
        case .success(let s):
            _socket = s
            _tell(.ready)
            let box = _UncheckedNetBox(self)
            Thread.detachNewThread { box.value._accept(s) }
        }
    }

    func _bind() -> Result<_FerrySocket, NWError> {
        let endpoint: NWEndpoint
        if let local = parameters.requiredLocalEndpoint {
            endpoint = local
        } else {
            endpoint = .hostPort(host: parameters.acceptLocalOnly ? .ipv4(.loopback) : .ipv4(.any), port: _requestedPort)
        }
        let opened = _ferryOpen(endpoint)
        guard case .success(let (fd, address)) = opened else {
            if case .failure(let e) = opened { return .failure(e) }
            return .failure(.posix(.EIO))
        }
        let s = _FerrySocket(fd)
        if case .unix(let path) = endpoint {
            _unixPath = path
            if _ferryCall(fd, address, Darwin.bind) != 0 {
                guard errno == EADDRINUSE else { let e = NWError._errno; s.close(); return .failure(e) }
                // a path left by a listener that is gone: taken over, as
                // nothing answers there
                let probe = socket(AF_UNIX, SOCK_STREAM, 0)
                let alive = probe >= 0 && _ferryCall(probe, address, Darwin.connect) == 0
                if probe >= 0 { _ = Darwin.close(probe) }
                if alive { s.close(); return .failure(.posix(.EADDRINUSE)) }
                // only a socket is taken over: a file or folder of the same
                // name is the user's, and stays (freemac 1.304)
                var info = stat()
                guard lstat(path, &info) == 0, (UInt32(info.st_mode) & 0o170000) == 0o140000 else {
                    s.close(); return .failure(.posix(.EADDRINUSE))
                }
                _ = unlink(path)
                if _ferryCall(fd, address, Darwin.bind) != 0 { let e = NWError._errno; s.close(); return .failure(e) }
            }
        } else {
            var one: Int32 = 1
            _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
            if _ferryCall(fd, address, Darwin.bind) != 0 { let e = NWError._errno; s.close(); return .failure(e) }
            var sa = sockaddr_storage()
            var len = socklen_t(MemoryLayout<sockaddr_storage>.size)
            let got = withUnsafeMutablePointer(to: &sa) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
            }
            if got == 0 {
                let raw: UInt16 = withUnsafeBytes(of: &sa) { p in
                    p.load(fromByteOffset: 2, as: UInt16.self)
                }
                _boundPort = NWEndpoint.Port(rawValue: UInt16(bigEndian: raw))
            }
        }
        if listen(fd, 64) != 0 { let e = NWError._errno; s.close(); return .failure(e) }
        return .success(s)
    }

    func _accept(_ s: _FerrySocket) {
        while _ferryWait(s, Int16(POLLIN)) {
            let fd = accept(s.fd, nil, nil)
            if fd < 0 {
                if errno == EINTR || errno == EAGAIN || errno == ECONNABORTED { continue }
                break
            }
            _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
            let connection = NWConnection(_accepted: _FerrySocket(fd), parameters: parameters,
                                          endpoint: _unixPath.map { .unix(path: $0) })
            if let q = queue {
                let box = _UncheckedNetBox((self, connection))
                q.async {
                    let (listener, c) = box.value
                    if let h = listener.newConnectionHandler { h(c) } else { c.cancel() }
                }
            }
        }
        if !s.isClosed {
            _tell(.failed(NWError._errno))
            s.close()
        }
    }

    /// Stops listening; the connections it made carry on.
    public func cancel() {
        guard state != .cancelled else { return }
        _socket?.close()
        if let path = _unixPath, _socket != nil { _ = unlink(path) }
        _tell(.cancelled)
    }
}

// ---- connections ---------------------------------------------------------------------------

/// A two-way connection to an endpoint, read and written with callbacks.
public final class NWConnection: CustomDebugStringConvertible, @unchecked Sendable {
    /// Where a connection is in its life.
    public enum State: Equatable, Sendable {
        case setup
        case waiting(NWError)
        case preparing
        case ready
        case failed(NWError)
        case cancelled
    }

    /// What a piece of data sent or received is part of.
    public final class ContentContext: @unchecked Sendable {
        public let identifier: String
        public let isFinal: Bool
        public let expirationMilliseconds: UInt64
        public let relativePriority: Double

        public init(identifier: String, expiration: UInt64 = 0, priority: Double = 0.5, isFinal: Bool = false) {
            self.identifier = identifier
            self.isFinal = isFinal
            expirationMilliseconds = expiration
            relativePriority = priority
        }

        /// A message of its own; on a stream, data sent with it is
        /// simply written.
        public static let defaultMessage = ContentContext(identifier: "default")
        /// The last message: sending it complete ends the writing side.
        public static let finalMessage = ContentContext(identifier: "final", isFinal: true)
        /// The stream as a whole: sending it complete ends the writing side.
        public static let defaultStream = ContentContext(identifier: "stream", isFinal: true)
    }

    /// What to do when sent data has gone.
    public enum SendCompletion {
        case contentProcessed((NWError?) -> Void)
        case idempotent
    }

    public let endpoint: NWEndpoint
    public let parameters: NWParameters
    public var stateUpdateHandler: ((State) -> Void)?
    public var viabilityUpdateHandler: ((Bool) -> Void)?
    public var betterPathUpdateHandler: ((Bool) -> Void)?
    public private(set) var state: State = .setup
    public private(set) var queue: OS_dispatch_queue?

    var _socket: _FerrySocket?
    let _lock = NSLock()
    // reads and writes each wait in their own order, off the app's queue
    let _reads = DispatchQueue(label: "ferry.nwconnection.read")
    let _writes = DispatchQueue(label: "ferry.nwconnection.write")
    let _connected = DispatchSemaphore(value: 0)
    var _isConnected = false

    /// A connection to endpoint, made when it is started.
    public init(to endpoint: NWEndpoint, using parameters: NWParameters) {
        self.endpoint = endpoint
        self.parameters = parameters
    }

    public convenience init(host: NWEndpoint.Host, port: NWEndpoint.Port, using parameters: NWParameters) {
        self.init(to: .hostPort(host: host, port: port), using: parameters)
    }

    init(_accepted socket: _FerrySocket, parameters: NWParameters, endpoint: NWEndpoint?) {
        self.endpoint = endpoint ?? .unix(path: "")
        self.parameters = parameters
        _socket = socket
        _isConnected = true
    }

    public var debugDescription: String { "[connection] \(endpoint)" }

    func _tell(_ s: State) {
        _lock.lock()
        if state == .cancelled || (state == s && s != .ready) { _lock.unlock(); return }
        state = s
        let q = queue, h = stateUpdateHandler
        _lock.unlock()
        if let q = q, let h = h { q.async { h(s) } }
    }

    /// Connects (or, for one a listener accepted, is ready at once), telling
    /// its state on queue.
    public func start(queue: OS_dispatch_queue) {
        _lock.lock()
        guard self.queue == nil else { _lock.unlock(); return }
        self.queue = queue
        _lock.unlock()
        if _isConnected {
            _tell(.ready)
            _connected.signal()
            return
        }
        if parameters._tls {
            _tell(.failed(.posix(.EPROTONOSUPPORT)))
            _connected.signal()
            return
        }
        _tell(.preparing)
        let box = _UncheckedNetBox(self)
        DispatchQueue.global().async {
            let c = box.value
            switch _ferryOpen(c.endpoint) {
            case .failure(let e):
                c._tell(.failed(e))
            case .success(let (fd, address)):
                let s = _FerrySocket(fd)
                c._lock.lock()
                let cancelled = c.state == .cancelled
                if !cancelled { c._socket = s }
                c._lock.unlock()
                if cancelled {
                    s.close()
                } else if _ferryCall(fd, address, Darwin.connect) != 0 {
                    let e = NWError._errno
                    s.close()
                    c._tell(.failed(e))
                } else {
                    c._isConnected = true
                    c._tell(.ready)
                }
            }
            c._connected.signal()
        }
    }

    /// Waits for start to finish connecting: the socket, or nil when it failed.
    func _whenConnected() -> _FerrySocket? {
        _connected.wait()
        _connected.signal()
        _lock.lock(); defer { _lock.unlock() }
        return _isConnected ? _socket : nil
    }

    func _deliver(_ block: @escaping () -> Void) {
        let box = _UncheckedNetBox(block)
        if let q = queue { q.async { box.value() } } else { DispatchQueue.global().async { box.value() } }
    }

    /// Sends content: once it has been written, completion is told.
    public func send(content: Data?, contentContext: ContentContext = .defaultMessage, isComplete: Bool = true,
                     completion: SendCompletion) {
        let box = _UncheckedNetBox((self, content, contentContext, isComplete, completion))
        _writes.async {
            // (each by its own name: Swift 6.1 miscounts the references of a
            // closure whose tuple-destructured names shadow the function's own)
            let c = box.value.0, data = box.value.1, context = box.value.2
            let complete = box.value.3, told = box.value.4
            var error: NWError?
            if let s = c._whenConnected() {
                if let data, !data.isEmpty {
                    data.withUnsafeBytes { p in
                        var done = 0
                        while done < p.count {
                            let n = Darwin.send(s.fd, p.baseAddress! + done, p.count - done, 0)
                            if n < 0 {
                                if errno == EINTR { continue }
                                if errno == EAGAIN { _ = _ferryWait(s, Int16(POLLOUT)); continue }
                                error = NWError._errno
                                break
                            }
                            done += n
                        }
                    }
                }
                if error == nil && complete && context.isFinal { _ = shutdown(s.fd, SHUT_WR) }
            } else {
                error = c._failure ?? .posix(.ENOTCONN)
            }
            if case .contentProcessed(let finished) = told {
                c._deliver { finished(error) }
            }
            if let e = error, e != .posix(.ECANCELED) { c._tell(.failed(e)) }
        }
    }

    /// Sends a batch of sends together: here, one after another.
    public func batch(_ block: () -> Void) { block() }

    var _failure: NWError? {
        _lock.lock(); defer { _lock.unlock() }
        switch state {
        case .failed(let e): return e
        case .cancelled: return .posix(.ECANCELED)
        default: return nil
        }
    }

    /// Reads at least minimumIncompleteLength bytes (fewer at the end) and
    /// at most maximumLength, then tells completion: the data, its context,
    /// whether the other side has finished, and any error.
    public func receive(minimumIncompleteLength: Int, maximumLength: Int,
                        completion: @escaping (Data?, ContentContext?, Bool, NWError?) -> Void) {
        let box = _UncheckedNetBox((self, completion))
        _reads.async {
            let c = box.value.0, done = box.value.1     // (by other names, as in send)
            guard let s = c._whenConnected() else {
                let e = c._failure ?? .posix(.ENOTCONN)
                c._deliver { done(nil, nil, false, e) }
                return
            }
            var data = Data()
            var ended = false
            var error: NWError?
            let want = max(1, min(minimumIncompleteLength, maximumLength))
            var buffer = [UInt8](repeating: 0, count: max(1, min(maximumLength, 1 << 16)))
            while data.count < want && !ended {
                guard _ferryWait(s, Int16(POLLIN)) else {
                    error = .posix(.ECANCELED)
                    break
                }
                let room = min(buffer.count, maximumLength - data.count)
                let n = buffer.withUnsafeMutableBytes { recv(s.fd, $0.baseAddress!, room, 0) }
                if n > 0 {
                    data.append(contentsOf: buffer[0..<n])
                } else if n == 0 {
                    ended = true
                } else if errno != EINTR && errno != EAGAIN {
                    error = NWError._errno
                    break
                }
            }
            if let e = error, data.isEmpty {
                c._deliver { done(nil, nil, false, e) }
                if e != .posix(.ECANCELED) { c._tell(.failed(e)) }
                return
            }
            let context: ContentContext = ended ? .finalMessage : .defaultMessage
            let content = data.isEmpty ? nil : data
            c._deliver { done(content, context, ended, nil) }
        }
    }

    /// Reads what there is, up to a whole message: here, up to 64 KB.
    public func receiveMessage(completion: @escaping (Data?, ContentContext?, Bool, NWError?) -> Void) {
        receive(minimumIncompleteLength: 1, maximumLength: 1 << 16, completion: completion)
    }

    /// Closes the connection: reads and writes waiting end with an error.
    public func cancel() {
        _lock.lock()
        if state == .cancelled { _lock.unlock(); return }
        let s = _socket
        _lock.unlock()
        s?.close()
        _tell(.cancelled)
        _lock.lock()
        state = .cancelled
        _lock.unlock()
    }

    /// Closes at once, as cancel does.
    public func forceCancel() { cancel() }

    /// Tries again after waiting: here, nothing to do.
    public func restart() {}

    public var currentPath: NWPath? { nil }
}
