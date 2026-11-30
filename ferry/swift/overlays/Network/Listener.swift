// SPDX-License-Identifier: GPL-3.0-or-later
//
// Network's listeners and connections in the Swift style that macOS 26
// added (freemac 1.287, CotEditor, whose remote-editing server listens with
// them): endpoints, addresses and ports, errors, TCP's options, a builder of
// parameters, and NetworkListener, NetworkConnection and NetworkChannel,
// which accept connections and read and write them with async calls.
// Written for Ferry from Apple's public documentation of these types, over
// the computer's own sockets. Only TCP is carried; other protocols' options
// can be named but a listener with them fails as unsupported.
import Darwin
import Dispatch
import Foundation

// ---- addresses, ports and endpoints -------------------------------------------------------

/// An IPv4 address, four bytes in network order.
public struct IPv4Address: Hashable, CustomDebugStringConvertible, Sendable {
    let _bytes: (UInt8, UInt8, UInt8, UInt8)

    init(_ a: UInt8, _ b: UInt8, _ c: UInt8, _ d: UInt8) { _bytes = (a, b, c, d) }

    public init?(_ rawValue: Data, _ interface: NWInterface? = nil) {
        guard rawValue.count == 4 else { return nil }
        let b = [UInt8](rawValue)
        self.init(b[0], b[1], b[2], b[3])
    }

    public init?(_ string: String) {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var v: [UInt8] = []
        for p in parts {
            guard let n = UInt8(p) else { return nil }
            v.append(n)
        }
        self.init(v[0], v[1], v[2], v[3])
    }

    public var rawValue: Data { Data([_bytes.0, _bytes.1, _bytes.2, _bytes.3]) }
    public var interface: NWInterface? { nil }

    public static var any: IPv4Address { IPv4Address(0, 0, 0, 0) }
    public static var broadcast: IPv4Address { IPv4Address(255, 255, 255, 255) }
    public static var loopback: IPv4Address { IPv4Address(127, 0, 0, 1) }

    public var isLoopback: Bool { _bytes.0 == 127 }
    public var isMulticast: Bool { _bytes.0 >= 224 && _bytes.0 <= 239 }
    public var debugDescription: String { "\(_bytes.0).\(_bytes.1).\(_bytes.2).\(_bytes.3)" }

    public static func == (a: IPv4Address, b: IPv4Address) -> Bool { a.rawValue == b.rawValue }
    public func hash(into h: inout Hasher) { h.combine(rawValue) }

    var _inAddr: in_addr {
        in_addr(s_addr: UInt32(_bytes.0) | UInt32(_bytes.1) << 8 | UInt32(_bytes.2) << 16 | UInt32(_bytes.3) << 24)
    }
}

/// An IPv6 address, sixteen bytes in network order.
public struct IPv6Address: Hashable, CustomDebugStringConvertible, Sendable {
    let _raw: Data

    public init?(_ rawValue: Data, _ interface: NWInterface? = nil) {
        guard rawValue.count == 16 else { return nil }
        _raw = rawValue
    }

    public init?(_ string: String) {
        // Groups of hex digits split by colons, with "::" standing for the zeros left out
        let halves = string.components(separatedBy: "::")
        guard halves.count <= 2, !string.isEmpty else { return nil }
        func groups(_ s: String) -> [UInt16]? {
            if s.isEmpty { return [] }
            var out: [UInt16] = []
            for g in s.split(separator: ":", omittingEmptySubsequences: false) {
                guard g.count <= 4, let v = UInt16(g, radix: 16) else { return nil }
                out.append(v)
            }
            return out
        }
        guard let head = groups(halves[0]) else { return nil }
        var all = head
        if halves.count == 2 {
            guard let tail = groups(halves[1]), head.count + tail.count < 8 else { return nil }
            all += [UInt16](repeating: 0, count: 8 - head.count - tail.count) + tail
        }
        guard all.count == 8 else { return nil }
        _raw = Data(all.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xff)] })
    }

    public var rawValue: Data { _raw }
    public var interface: NWInterface? { nil }
    public static var any: IPv6Address { IPv6Address(Data(count: 16))! }
    public static var loopback: IPv6Address { IPv6Address(Data([UInt8](repeating: 0, count: 15) + [1]))! }
    public var isLoopback: Bool { self == .loopback }
    public var debugDescription: String {
        let b = [UInt8](_raw)
        let g = (0 ..< 8).map { UInt16(b[2 * $0]) << 8 | UInt16(b[2 * $0 + 1]) }
        // The longest run of zero groups, two or more, becomes "::"
        var best = (start: -1, length: 0), i = 0
        while i < 8 {
            var j = i
            while j < 8 && g[j] == 0 { j += 1 }
            if j - i > best.length && j - i > 1 { best = (i, j - i) }
            i = j == i ? i + 1 : j
        }
        let hex = g.map { String($0, radix: 16) }
        if best.start < 0 { return hex.joined(separator: ":") }
        return hex[..<best.start].joined(separator: ":") + "::" + hex[(best.start + best.length)...].joined(separator: ":")
    }
}

/// Where a connection goes or a listener listens.
public enum NWEndpoint: Hashable, CustomDebugStringConvertible, Sendable {
    /// A computer, by name or address.
    public enum Host: Hashable, CustomDebugStringConvertible, ExpressibleByStringLiteral, Sendable {
        case name(String, NWInterface?)
        case ipv4(IPv4Address)
        case ipv6(IPv6Address)

        public init(_ string: String) {
            if let a = IPv4Address(string) {
                self = .ipv4(a)
            } else if let a = IPv6Address(string) {
                self = .ipv6(a)
            } else {
                self = .name(string, nil)
            }
        }
        public init(stringLiteral value: String) { self.init(value) }

        public var interface: NWInterface? {
            if case .name(_, let i) = self { return i }
            return nil
        }

        public var debugDescription: String {
            switch self {
            case .name(let n, _): return n
            case .ipv4(let a): return a.debugDescription
            case .ipv6(let a): return a.debugDescription
            }
        }

        public static func == (a: Host, b: Host) -> Bool { a.debugDescription == b.debugDescription }
        public func hash(into h: inout Hasher) { h.combine(debugDescription) }
    }

    /// A port number.
    public struct Port: Hashable, CustomDebugStringConvertible, ExpressibleByIntegerLiteral, RawRepresentable, Sendable {
        public let rawValue: UInt16
        public init?(rawValue: UInt16) { self.rawValue = rawValue }
        public init(integerLiteral value: UInt16) { rawValue = value }
        public init?(_ string: String) {
            guard let n = UInt16(string) else { return nil }
            rawValue = n
        }
        public static var any: Port { Port(integerLiteral: 0) }
        public static var ssh: Port { 22 }
        public static var smtp: Port { 25 }
        public static var http: Port { 80 }
        public static var pop: Port { 110 }
        public static var imap: Port { 143 }
        public static var https: Port { 443 }
        public static var imaps: Port { 993 }
        public static var socks: Port { 1080 }
        public var debugDescription: String { String(rawValue) }
    }

    case hostPort(host: Host, port: Port)
    case service(name: String, type: String, domain: String, interface: NWInterface?)
    case unix(path: String)
    case url(URL)
    case opaque(_FerryOpaqueEndpoint)

    public var interface: NWInterface? {
        if case .service(_, _, _, let i) = self { return i }
        return nil
    }

    public var debugDescription: String {
        switch self {
        case .hostPort(let h, let p): return "\(h.debugDescription):\(p.rawValue)"
        case .service(let n, let t, let d, _): return "\(n).\(t)\(d)"
        case .unix(let p): return p
        case .url(let u): return u.absoluteString
        case .opaque: return "opaque"
        }
    }

    public static func == (a: NWEndpoint, b: NWEndpoint) -> Bool { a.debugDescription == b.debugDescription }
    public func hash(into h: inout Hasher) { h.combine(debugDescription) }
}

/// An endpoint that names nothing Ferry can reach.
public struct _FerryOpaqueEndpoint: Sendable {}

// ---- errors -------------------------------------------------------------------------------

/// What went wrong with a network call.
public enum NWError: Error, Equatable, CustomDebugStringConvertible, Sendable {
    case posix(POSIXErrorCode)
    case dns(Int32)
    case tls(Int32)

    public var debugDescription: String {
        switch self {
        case .posix(let c): return "POSIXErrorCode(rawValue: \(c.rawValue)): " + String(cString: strerror(c.rawValue))
        case .dns(let e): return "DNS error \(e)"
        case .tls(let e): return "TLS error \(e)"
        }
    }

    public var errorCode: Int32 {
        switch self {
        case .posix(let c): return c.rawValue
        case .dns(let e), .tls(let e): return e
        }
    }

    static var _errno: NWError { .posix(POSIXErrorCode(rawValue: errno) ?? .EIO) }
}

// ---- protocols and their options ----------------------------------------------------------

/// The options of a network protocol, as a listener or connection is built from them.
public protocol NetworkProtocolOptions: Sendable {
    /// Which protocol it is, to Ferry.
    var _ferryProtocol: _FerryNetworkProtocol { get }
}

/// A protocol whose connections are a stream of bytes, as TCP's are.
public protocol StreamProtocol: NetworkProtocolOptions {
    associatedtype Metadata
    /// What comes with a read that reached, or didn't reach, the stream's end.
    static func _ferryMetadata(endOfStream: Bool) -> Metadata
}

/// A protocol whose listener hands over each connection as its own.
public protocol OneToOneProtocol: NetworkProtocolOptions {}

/// The protocols Ferry carries.
public enum _FerryNetworkProtocol: Sendable {
    case tcp(_FerryTCPOptions)
    case other(String)
}

public struct _FerryTCPOptions: Sendable {
    var noDelay = false
    var keepalive: (idle: UInt32, count: UInt32, interval: UInt32)?
}

/// Extra information that comes with what a connection reads or writes.
open class NWProtocolMetadata: @unchecked Sendable {
    public init() {}
}

/// TCP, and the options a TCP connection is made with.
public struct TCP: NetworkProtocolOptions, StreamProtocol, OneToOneProtocol {
    var _options = _FerryTCPOptions()

    public init() {}

    public var _ferryProtocol: _FerryNetworkProtocol { .tcp(_options) }

    /// What comes with what's read from a TCP connection.
    public struct Metadata: Sendable {
        public let endOfStream: Bool
    }

    public static func _ferryMetadata(endOfStream: Bool) -> Metadata { Metadata(endOfStream: endOfStream) }

    public func noDelay(_ on: Bool = true) -> TCP {
        var t = self
        t._options.noDelay = on
        return t
    }
    public func keepalive(idleTimeInSeconds: UInt32, count: UInt32, intervalInSeconds: UInt32) -> TCP {
        var t = self
        t._options.keepalive = (idleTimeInSeconds, count, intervalInSeconds)
        return t
    }
    /// How long a peer that shows no window may be waited for; the system's own here.
    public func persistTimeout(_ seconds: UInt32) -> TCP { self }
    /// How long unanswered sends are retried before the connection drops; the system's own here.
    public func retransmitConnectionDropTime(_ seconds: UInt32) -> TCP { self }
    public func connectionTimeout(_ seconds: Int) -> TCP { self }
}

// ---- parameters ---------------------------------------------------------------------------

/// Anything that gives a listener or connection its parameters.
public protocol NWParametersProvider {
    var _ferryLocalEndpoint: NWEndpoint? { get set }
}

extension NWParametersProvider {
    /// The same parameters, bound to a local address and port.
    public func localEndpoint(_ endpoint: NWEndpoint?) -> Self {
        var p = self
        p._ferryLocalEndpoint = endpoint
        return p
    }
}

/// What builds a stack of protocols, the application's on top.
@resultBuilder
public struct ProtocolStackBuilder<Top: NetworkProtocolOptions, each Lower: NetworkProtocolOptions> {
    public static func buildBlock(_ top: Top, _ lower: repeat each Lower) -> (Top, repeat each Lower) {
        (top, repeat each lower)
    }
}

/// The parameters of a listener or connection: its protocols, top first.
public struct NWParametersBuilder<ApplicationProtocol: NetworkProtocolOptions, each Lower: NetworkProtocolOptions>:
    NWParametersProvider {
    let _top: ApplicationProtocol
    public var _ferryLocalEndpoint: NWEndpoint?

    public init(@ProtocolStackBuilder<ApplicationProtocol, repeat each Lower> _ build: () -> (ApplicationProtocol, repeat each Lower)) {
        // The top protocol is the tuple's first element, at its start. (Swift 6.1's compiler
        // crashes on `.0` of a tuple that holds a pack, so it's read from there.)
        let stack = build()
        _top = withUnsafePointer(to: stack) {
            UnsafeRawPointer($0).assumingMemoryBound(to: ApplicationProtocol.self).pointee
        }
        _ferryLocalEndpoint = nil
    }
}

/// What a listener advertises itself as, such as a Bonjour service.
public protocol ListenerProvider {}

// ---- sockets ------------------------------------------------------------------------------

/// Runs a call that blocks on a thread of its own and hands its answer back.
func _ferryBlocking<T>(_ body: @escaping @Sendable () -> T) async -> T {
    await withCheckedContinuation { (k: CheckedContinuation<_UncheckedNetBox<T>, Never>) in
        Thread.detachNewThread { k.resume(returning: _UncheckedNetBox(body())) }
    }.value
}

struct _UncheckedNetBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

/// A socket's descriptor, closed once.
final class _FerrySocket: @unchecked Sendable {
    let fd: Int32
    private let lock = NSLock()
    private var closed = false

    init(_ fd: Int32) { self.fd = fd }

    func close() {
        lock.lock()
        let was = closed
        closed = true
        lock.unlock()
        if !was {
            Darwin.shutdown(fd, SHUT_RDWR)
            _ = Darwin.close(fd)
        }
    }

    var isClosed: Bool {
        lock.lock(); defer { lock.unlock() }
        return closed
    }

    deinit { close() }
}

func _ferrySockaddr(_ endpoint: NWEndpoint?) throws -> sockaddr_in {
    var sa = sockaddr_in()
    sa.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    sa.sin_family = sa_family_t(AF_INET)
    switch endpoint {
    case nil:
        sa.sin_addr = IPv4Address.any._inAddr
    case .hostPort(let host, let port)?:
        sa.sin_port = port.rawValue.bigEndian
        switch host {
        case .ipv4(let a): sa.sin_addr = a._inAddr
        case .name(let n, _) where n == "localhost": sa.sin_addr = IPv4Address.loopback._inAddr
        case .name(let n, _) where n.isEmpty || n == "0.0.0.0": sa.sin_addr = IPv4Address.any._inAddr
        default: throw NWError.posix(.EAFNOSUPPORT)
        }
    default:
        throw NWError.posix(.EAFNOSUPPORT)
    }
    return sa
}

// ---- channels and connections -------------------------------------------------------------

/// A two-way flow of data under a protocol.
public class NetworkChannel<ApplicationProtocol: NetworkProtocolOptions>: @unchecked Sendable {
    let _socket: _FerrySocket
    var _readEnded = false

    init(_socket: _FerrySocket) { self._socket = _socket }

    /// Stops the connection.
    public func cancel() { _socket.close() }
}

extension NetworkChannel where ApplicationProtocol: StreamProtocol {
    /// Reads at least `atLeast` bytes and at most `atMost`, unless the stream ends first.
    public func receive(atLeast: Int, atMost: Int) async throws
        -> (content: Data, metadata: ApplicationProtocol.Metadata) {
        let socket = _socket
        let most = max(atMost, 1), least = max(min(atLeast, most), 0)
        let r: (Data, Bool, NWError?) = await _ferryBlocking {
            var got = Data()
            var buf = [UInt8](repeating: 0, count: min(most, 65536))
            while true {
                let want = min(most - got.count, buf.count)
                let n = buf.withUnsafeMutableBytes { Darwin.read(socket.fd, $0.baseAddress, want) }
                if n > 0 {
                    got.append(contentsOf: buf[0 ..< n])
                    if got.count >= least && got.count > 0 || got.count >= most { return (got, false, nil) }
                } else if n == 0 {
                    return (got, true, nil)
                } else if errno == EINTR {
                    continue
                } else {
                    return (got, true, socket.isClosed ? NWError.posix(.ECANCELED) : NWError._errno)
                }
            }
        }
        if let e = r.2 { throw e }
        if r.1 { _readEnded = true }
        return (r.0, ApplicationProtocol._ferryMetadata(endOfStream: r.1))
    }

    /// Reads exactly `length` bytes, unless the stream ends first.
    public func receive(exactly length: Int) async throws -> (content: Data, metadata: ApplicationProtocol.Metadata) {
        try await receive(atLeast: length, atMost: length)
    }

    /// Writes the bytes, and ends the stream after them if asked.
    public func send<Bytes: DataProtocol>(_ content: Bytes, endOfStream: Bool = false,
                                          metadata: () -> [NWProtocolMetadata] = { [] }) async throws {
        let socket = _socket
        let bytes = _UncheckedNetBox([UInt8](content))
        let failure: NWError? = await _ferryBlocking {
            var done = 0
            let all = bytes.value
            while done < all.count {
                let n = all.withUnsafeBytes {
                    Darwin.send(socket.fd, $0.baseAddress! + done, all.count - done, 0)
                }
                if n < 0 {
                    if errno == EINTR { continue }
                    return socket.isClosed ? NWError.posix(.ECANCELED) : NWError._errno
                }
                done += n
            }
            if endOfStream { Darwin.shutdown(socket.fd, SHUT_WR) }
            return nil
        }
        if let failure { throw failure }
    }
}

/// One connection, to or from another computer.
public final class NetworkConnection<ApplicationProtocol: NetworkProtocolOptions>: NetworkChannel<ApplicationProtocol>,
    @unchecked Sendable {
    /// The other end.
    public let remoteEndpoint: NWEndpoint?

    init(_socket: _FerrySocket, remote: NWEndpoint?) {
        remoteEndpoint = remote
        super.init(_socket: _socket)
    }
}

// ---- listeners ----------------------------------------------------------------------------

/// Listens on a port and hands over the connections that come in.
public final class NetworkListener<ApplicationProtocol: NetworkProtocolOptions>: @unchecked Sendable {
    /// Where the listener stands.
    public enum State: Sendable {
        case setup
        case waiting(NWError)
        case ready
        case failed(NWError)
        case cancelled
    }

    let _parameters: NWParametersBuilder<ApplicationProtocol>
    private let _lock = NSLock()
    private var _stateHandler: (@isolated(any) @Sendable (NetworkListener<ApplicationProtocol>, State) -> Void)?
    private var _socket: _FerrySocket?
    private var _boundPort: UInt16 = 0

    public init(for provider: (any ListenerProvider)? = nil,
                using parameters: NWParametersBuilder<ApplicationProtocol>) throws {
        guard case .tcp = parameters._top._ferryProtocol else { throw NWError.posix(.EPROTONOSUPPORT) }
        _parameters = parameters
    }

    /// Calls `handler` each time the listener's state changes.
    @discardableResult
    public func onStateUpdate(
        _ handler: @escaping @isolated(any) @Sendable (NetworkListener<ApplicationProtocol>, State) -> Void) -> Self {
        _lock.lock()
        _stateHandler = handler
        _lock.unlock()
        return self
    }

    /// The port it's listening on, once it's ready.
    public var port: NWEndpoint.Port? {
        _lock.lock(); defer { _lock.unlock() }
        return _boundPort == 0 ? nil : NWEndpoint.Port(rawValue: _boundPort)
    }

    func _tell(_ state: State) {
        _lock.lock()
        let h = _stateHandler
        _lock.unlock()
        guard let h else { return }
        let me = _UncheckedNetBox(self)
        Task { await h(me.value, state) }
    }

    /// Opens the socket and starts listening; the error is why it couldn't.
    func _open() -> Result<_FerrySocket, NWError> {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return .failure(._errno) }
        let s = _FerrySocket(fd)
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
        var sa: sockaddr_in
        do {
            sa = try _ferrySockaddr(_parameters._ferryLocalEndpoint)
        } catch {
            s.close()
            return .failure(error as? NWError ?? .posix(.EINVAL))
        }
        let bound = withUnsafePointer(to: &sa) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, Darwin.listen(fd, 16) == 0 else {
            let e = NWError._errno
            s.close()
            return .failure(e)
        }
        var got = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &got) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
        }
        _lock.lock()
        _socket = s
        _boundPort = UInt16(bigEndian: got.sin_port)
        _lock.unlock()
        return .success(s)
    }

    /// Stops listening.
    public func cancel() {
        _lock.lock()
        let s = _socket
        _socket = nil
        _lock.unlock()
        s?.close()
    }
}

extension NetworkListener where ApplicationProtocol: OneToOneProtocol {
    /// Listens until cancelled, calling `handler` for each connection in a task of its own; a
    /// connection is closed once its handler returns.
    public func run(
        _ handler: @escaping @isolated(any) @Sendable (NetworkConnection<ApplicationProtocol>) async throws -> Void
    ) async throws {
        _tell(.setup)
        let socket: _FerrySocket
        switch _open() {
        case .success(let s): socket = s
        case .failure(let e):
            _tell(.failed(e))
            throw e
        }
        _tell(.ready)
        try await withTaskCancellationHandler {
            try await withThrowingDiscardingTaskGroup { group in
                while true {
                    let accepted: (Int32, NWEndpoint?) = await _ferryBlocking {
                        var peer = sockaddr_in()
                        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
                        while true {
                            let fd = withUnsafeMutablePointer(to: &peer) {
                                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.accept(socket.fd, $0, &len) }
                            }
                            if fd < 0 && errno == EINTR && !socket.isClosed { continue }
                            guard fd >= 0 else { return (-1, nil) }
                            let a = UInt32(peer.sin_addr.s_addr)
                            let host = IPv4Address(UInt8(a & 0xff), UInt8(a >> 8 & 0xff), UInt8(a >> 16 & 0xff),
                                                   UInt8(a >> 24))
                            return (fd, .hostPort(host: .ipv4(host), port: .init(integerLiteral: UInt16(bigEndian: peer.sin_port))))
                        }
                    }
                    guard accepted.0 >= 0 else {
                        if socket.isClosed || Task.isCancelled {
                            _tell(.cancelled)
                            throw CancellationError()
                        }
                        let e = NWError._errno
                        _tell(.failed(e))
                        throw e
                    }
                    let connection = NetworkConnection<ApplicationProtocol>(_socket: _FerrySocket(accepted.0),
                                                                            remote: accepted.1)
                    group.addTask {
                        defer { connection.cancel() }
                        try? await handler(connection)
                    }
                }
            }
        } onCancel: {
            socket.close()
        }
    }
}
