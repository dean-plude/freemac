// SPDX-License-Identifier: GPL-3.0-or-later
//
// ObservableObject and @Published (freemac 1.230), which SwiftUI's views
// follow, and Foundation's publishers: notifications, key-value observing
// and timers. Written for Ferry from Apple's documentation.

import Darwin

// ---- ObservableObject ------------------------------------------------------------------

/// Tells whoever follows an object that it is about to change.
public final class ObservableObjectPublisher: Publisher {
    public typealias Output = Void
    public typealias Failure = Never
    private let subject = PassthroughSubject<Void, Never>()

    public init() {}

    public func send() { subject.send(()) }

    public func receive<S: Subscriber>(subscriber: S) where S.Input == Void, S.Failure == Never {
        subject.receive(subscriber: subscriber)
    }
}

/// An object that says when it is about to change.
public protocol ObservableObject: AnyObject {
    associatedtype ObjectWillChangePublisher: Publisher = ObservableObjectPublisher where ObjectWillChangePublisher.Failure == Never
    var objectWillChange: ObjectWillChangePublisher { get }
}

private final class _WeakPublisher {
    weak var object: AnyObject?
    let publisher = ObservableObjectPublisher()
    init(_ o: AnyObject) { object = o }
}

private let _publishersLock = _Lock()
nonisolated(unsafe) private var _publishers: [ObjectIdentifier: _WeakPublisher] = [:]

extension ObservableObject where ObjectWillChangePublisher == ObservableObjectPublisher {
    /// One publisher for each object, made the first time it is asked for
    /// (Apple's keeps it in the object's @Published properties; Ferry's
    /// keeps it beside the object, for as long as the object lives).
    public var objectWillChange: ObservableObjectPublisher {
        let id = ObjectIdentifier(self)
        _publishersLock.lock()
        defer { _publishersLock.unlock() }
        if let p = _publishers[id], p.object === self { return p.publisher }
        if _publishers.count > 256 { _publishers = _publishers.filter { $0.value.object != nil } }
        let p = _WeakPublisher(self)
        _publishers[id] = p
        return p.publisher
    }
}

/// Sends an object's objectWillChange, when it is the usual kind.
public func _sendObjectWillChange(_ object: AnyObject) {
    guard let o = object as? any ObservableObject else { return }
    _send(o)
}

private func _send<O: ObservableObject>(_ o: O) {
    (o.objectWillChange as? ObservableObjectPublisher)?.send()
}

// ---- @Published ------------------------------------------------------------------------

/// A property of an observable object that says when it changes, and
/// publishes each new value.
@propertyWrapper
public struct Published<Value> {
    /// The value lives in its subject, which sends each new one on.
    final class Storage {
        let subject: CurrentValueSubject<Value, Never>
        init(_ v: Value) { subject = CurrentValueSubject(v) }
    }
    let storage: Storage

    public init(wrappedValue: Value) { storage = Storage(wrappedValue) }
    public init(initialValue: Value) { storage = Storage(initialValue) }

    @available(*, unavailable, message: "@Published is only for properties of classes")
    public var wrappedValue: Value {
        get { fatalError() }
        set { fatalError() }
    }

    /// The values the property takes, from the one it has now.
    public struct Publisher: Combine.Publisher {
        public typealias Output = Value
        public typealias Failure = Never
        let subject: CurrentValueSubject<Value, Never>
        public func receive<S: Subscriber>(subscriber: S) where S.Input == Value, S.Failure == Never {
            subject.receive(subscriber: subscriber)
        }
    }

    public var projectedValue: Publisher {
        get { Publisher(subject: storage.subject) }
        set {}
    }

    public static subscript<Owner: AnyObject>(
        _enclosingInstance object: Owner,
        wrapped wrappedKeyPath: ReferenceWritableKeyPath<Owner, Value>,
        storage storageKeyPath: ReferenceWritableKeyPath<Owner, Published<Value>>
    ) -> Value {
        get { object[keyPath: storageKeyPath].storage.subject.value }
        set {
            _sendObjectWillChange(object)
            object[keyPath: storageKeyPath].storage.subject.send(newValue)
        }
    }
}

extension Publisher where Failure == Never {
    /// Keeps a @Published property set to each value, for as long as the
    /// property's object lives.
    public func assign(to published: inout Published<Output>.Publisher) {
        let target = published.subject
        _AssignKeeper.keep(sink { [weak target] v in target?.send(v) }, for: target)
    }
}

enum _AssignKeeper {
    nonisolated(unsafe) static var kept: [ObjectIdentifier: (AnyObject?, [AnyCancellable])] = [:]
    static func keep(_ c: AnyCancellable, for owner: AnyObject) {
        kept = kept.filter { $0.value.0 != nil }
        var entry = kept[ObjectIdentifier(owner)] ?? (owner, [])
        entry.1.append(c)
        kept[ObjectIdentifier(owner)] = entry
    }
}
