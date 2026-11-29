// SPDX-License-Identifier: GPL-3.0-or-later
//
// Ferry's Network overlay (freemac 1.277): the Swift side of
// Network.framework's path monitor, which Swift apps use to learn whether
// the computer is online and over which kind of link (Flutter's
// connectivity_plus, in LocalSend). Written for Ferry from Apple's public
// documentation of NWPathMonitor, NWPath and NWInterface, over the C calls
// of Ferry's Network.framework (media/Network.m), which reads Linux's
// /sys/class/net. Connections and listeners aren't here, as they aren't in
// Ferry's Network.
@_exported import Network
import Dispatch
import Foundation

/// One network interface of the computer.
public struct NWInterface: Hashable, CustomDebugStringConvertible, Sendable {
    /// The kind of link an interface is.
    public enum InterfaceType: Sendable {
        case other, wifi, cellular, wiredEthernet, loopback

        init(_ t: nw_interface_type_t) {
            switch t {
            case nw_interface_type_wifi: self = .wifi
            case nw_interface_type_cellular: self = .cellular
            case nw_interface_type_wired: self = .wiredEthernet
            case nw_interface_type_loopback: self = .loopback
            default: self = .other
            }
        }

        var _c: nw_interface_type_t {
            switch self {
            case .other: return nw_interface_type_other
            case .wifi: return nw_interface_type_wifi
            case .cellular: return nw_interface_type_cellular
            case .wiredEthernet: return nw_interface_type_wired
            case .loopback: return nw_interface_type_loopback
            }
        }
    }

    public let type: InterfaceType
    public let name: String
    public let index: Int

    public var debugDescription: String { name }
}

/// What the computer's network looks like at one moment.
public struct NWPath: Equatable, CustomDebugStringConvertible, Sendable {
    /// Whether the network can be used.
    public enum Status: Sendable {
        case satisfied, unsatisfied, requiresConnection
    }

    public let status: Status
    public let availableInterfaces: [NWInterface]
    public let isExpensive: Bool
    public let isConstrained: Bool
    public let supportsIPv4: Bool
    public let supportsIPv6: Bool
    public let supportsDNS: Bool

    /// Whether the path goes over that kind of link.
    public func usesInterfaceType(_ type: NWInterface.InterfaceType) -> Bool {
        availableInterfaces.contains { $0.type == type }
    }

    public var debugDescription: String {
        "\(status), interfaces: \(availableInterfaces.map(\.name).joined(separator: ", "))"
    }

    init(status: Status) {
        self.status = status
        availableInterfaces = []
        isExpensive = false
        isConstrained = false
        supportsIPv4 = false
        supportsIPv6 = false
        supportsDNS = false
    }

    init(_ p: nw_path_t) {
        switch nw_path_get_status(p) {
        case nw_path_status_satisfied: status = .satisfied
        case nw_path_status_satisfiable: status = .requiresConnection
        default: status = .unsatisfied
        }
        var list: [NWInterface] = []
        nw_path_enumerate_interfaces(p) { i in
            list.append(NWInterface(type: NWInterface.InterfaceType(nw_interface_get_type(i)),
                                    name: String(cString: nw_interface_get_name(i)),
                                    index: Int(nw_interface_get_index(i))))
            return true
        }
        availableInterfaces = list
        isExpensive = nw_path_is_expensive(p)
        isConstrained = nw_path_is_constrained(p)
        supportsIPv4 = nw_path_has_ipv4(p)
        supportsIPv6 = nw_path_has_ipv6(p)
        supportsDNS = nw_path_has_dns(p)
    }
}

extension NWPath.Status {
    public static func == (a: NWPath.Status, b: NWPath.Status) -> Bool {
        switch (a, b) {
        case (.satisfied, .satisfied), (.unsatisfied, .unsatisfied),
             (.requiresConnection, .requiresConnection): return true
        default: return false
        }
    }
}

/// Watches the computer's network and says when it changes.
public final class NWPathMonitor: @unchecked Sendable {
    private let monitor: nw_path_monitor_t
    private let lock = NSLock()
    private var latest = NWPath(status: .unsatisfied)
    private var handler: ((NWPath) -> Void)?
    private var started: OS_dispatch_queue?

    /// A monitor of every interface.
    public init() {
        monitor = nw_path_monitor_create()
        hook()
    }

    /// A monitor of one kind of interface only.
    public init(requiredInterfaceType: NWInterface.InterfaceType) {
        monitor = nw_path_monitor_create_with_type(requiredInterfaceType._c)
        hook()
    }

    /// A monitor that leaves out some kinds of interface; Ferry's Network
    /// watches them all, and the paths it gives leave those out.
    public init(prohibitedInterfaceTypes: [NWInterface.InterfaceType]) {
        monitor = nw_path_monitor_create()
        prohibited = prohibitedInterfaceTypes
        hook()
    }

    private var prohibited: [NWInterface.InterfaceType] = []

    deinit {
        nw_path_monitor_cancel(monitor)
        nw_release(UnsafeMutableRawPointer(monitor))
    }

    private func hook() {
        nw_path_monitor_set_update_handler(monitor) { [weak self] p in
            guard let self, let p else { return }
            let path = self.prohibited.isEmpty ? NWPath(p) : NWPath(p, without: self.prohibited)
            self.lock.lock()
            self.latest = path
            let h = self.handler
            self.lock.unlock()
            h?(path)
        }
    }

    /// Called on the monitor's queue with each new path.
    public var pathUpdateHandler: ((NWPath) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return handler }
        set { lock.lock(); handler = newValue; lock.unlock() }
    }

    /// The path as last seen.
    public var currentPath: NWPath {
        lock.lock(); defer { lock.unlock() }
        return latest
    }

    /// The queue the monitor was started on.
    public var queue: OS_dispatch_queue? { started }

    /// Starts watching, calling the handler on that queue.
    public func start(queue: OS_dispatch_queue) {
        started = queue
        nw_path_monitor_set_queue(monitor, queue)
        nw_path_monitor_start(monitor)
    }

    /// Stops watching.
    public func cancel() { nw_path_monitor_cancel(monitor) }
}

extension NWPath {
    fileprivate init(_ p: nw_path_t, without types: [NWInterface.InterfaceType]) {
        let full = NWPath(p)
        status = full.status
        availableInterfaces = full.availableInterfaces.filter { !types.contains($0.type) }
        isExpensive = full.isExpensive
        isConstrained = full.isConstrained
        supportsIPv4 = full.supportsIPv4
        supportsIPv6 = full.supportsIPv6
        supportsDNS = full.supportsDNS
    }
}
