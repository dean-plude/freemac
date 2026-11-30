// SPDX-License-Identifier: GPL-3.0-or-later
//
// Typed notifications (freemac 1.287, CotEditor): NotificationCenter's
// messages, new in macOS 26. A message is a value that stands for a
// notification; a program watches for one by its type and is handed the
// value, on the main actor or in a task as the message's kind says. Each
// message is carried as the notification of its name, so a message posted
// here reaches an observer of the plain notification and back. Also
// notifications(named:object:), the notifications of a name as an async
// sequence. Written for Ferry from Apple's documentation of these types.

extension NotificationCenter {
    /// A message handed to its observers on the main actor.
    public protocol MainActorMessage {
        associatedtype Subject
        static var name: Notification.Name { get }
        static func makeMessage(_ notification: Notification) -> Self?
        static func makeNotification(_ message: Self) -> Notification
    }

    /// A message handed to its observers in a task of their own.
    public protocol AsyncMessage: Sendable {
        associatedtype Subject
        static var name: Notification.Name { get }
        static func makeMessage(_ notification: Notification) -> Self?
        static func makeNotification(_ message: Self) -> Notification
    }

    /// What names a kind of message, as `.didChange` does.
    public protocol MessageIdentifier {
        associatedtype MessageType
    }

    /// The usual identifier: the message's type alone.
    public struct BaseMessageIdentifier<MessageType>: MessageIdentifier, Sendable {
        public init() where MessageType: MainActorMessage {}
        public init() where MessageType: AsyncMessage {}
    }

    /// What adding an observer gives back, to remove it with.
    public struct ObservationToken: Hashable, Sendable {
        let _id: Int
        public static func == (a: ObservationToken, b: ObservationToken) -> Bool { a._id == b._id }
        public func hash(into h: inout Hasher) { h.combine(_id) }
    }

    /// The notifications of a name, as they're posted.
    public final class Notifications: AsyncSequence, @unchecked Sendable {
        public typealias Element = Notification
        let _center: NotificationCenter
        let _name: Notification.Name
        let _object: AnyObject?

        init(_center: NotificationCenter, _name: Notification.Name, _object: AnyObject?) {
            self._center = _center
            self._name = _name
            self._object = _object
        }

        public struct Iterator: AsyncIteratorProtocol {
            var _inner: AsyncStream<Notification>.Iterator
            public mutating func next() async -> Notification? { await _inner.next() }
        }

        public func makeAsyncIterator() -> Iterator {
            let center = _center, name = _name, object = _object
            let stream = AsyncStream<Notification>(bufferingPolicy: .unbounded) { go in
                let o = center.addObserver(forName: name, object: object, queue: nil) { go.yield($0) }
                let box = _UncheckedBox(o)
                go.onTermination = { _ in if let o = box.value { center.removeObserver(o) } }
            }
            return Iterator(_inner: stream.makeAsyncIterator())
        }
    }

    public func notifications(named name: Notification.Name, object: AnyObject? = nil) -> Notifications {
        Notifications(_center: self, _name: name, _object: object)
    }

    // ---- watching for messages --------------------------------------------------------------

    public func addObserver<Identifier: MessageIdentifier, Message: MainActorMessage>(
        of subject: Message.Subject, for identifier: Identifier,
        using observer: @escaping @MainActor (Message) -> Void) -> ObservationToken
    where Identifier.MessageType == Message, Message.Subject: AnyObject {
        _observeOnMain(Message.self, object: subject, observer)
    }

    public func addObserver<Identifier: MessageIdentifier, Message: AsyncMessage>(
        of subject: Message.Subject, for identifier: Identifier,
        using observer: @escaping @Sendable (Message) async -> Void) -> ObservationToken
    where Identifier.MessageType == Message, Message.Subject: AnyObject {
        _observeInTask(Message.self, object: subject, observer)
    }

    public func addObserver<Identifier: MessageIdentifier, Message: MainActorMessage>(
        of subject: Message.Subject.Type, for identifier: Identifier,
        using observer: @escaping @MainActor (Message) -> Void) -> ObservationToken
    where Identifier.MessageType == Message {
        _observeOnMain(Message.self, object: nil, observer)
    }

    public func addObserver<Message: MainActorMessage>(
        of subject: Message.Subject? = nil, for messageType: Message.Type,
        using observer: @escaping @MainActor (Message) -> Void) -> ObservationToken
    where Message.Subject: AnyObject {
        _observeOnMain(Message.self, object: subject, observer)
    }

    public func addObserver<Identifier: MessageIdentifier, Message: AsyncMessage>(
        of subject: Message.Subject.Type, for identifier: Identifier,
        using observer: @escaping @Sendable (Message) async -> Void) -> ObservationToken
    where Identifier.MessageType == Message {
        _observeInTask(Message.self, object: nil, observer)
    }

    public func addObserver<Message: AsyncMessage>(
        of subject: Message.Subject? = nil, for messageType: Message.Type,
        using observer: @escaping @Sendable (Message) async -> Void) -> ObservationToken
    where Message.Subject: AnyObject {
        _observeInTask(Message.self, object: subject, observer)
    }

    public func removeObserver(_ token: ObservationToken) {
        guard let o = _MessageObservers.take(token._id) else { return }
        removeObserver(o)
    }

    // ---- posting them -----------------------------------------------------------------------

    public func post<Message: MainActorMessage>(_ message: Message, subject: Message.Subject)
    where Message.Subject: AnyObject {
        var n = Message.makeNotification(message)
        n.object = subject
        if Thread.isMainThread {
            post(n)
        } else {
            let box = _UncheckedBox(n)
            DispatchQueue.main.async { self.post(box.value) }
        }
    }

    public func post<Message: MainActorMessage>(_ message: Message, subject: Message.Subject.Type = Message.Subject.self) {
        let n = Message.makeNotification(message)
        if Thread.isMainThread {
            post(n)
        } else {
            let box = _UncheckedBox(n)
            DispatchQueue.main.async { self.post(box.value) }
        }
    }

    public func post<Message: AsyncMessage>(_ message: Message, subject: Message.Subject)
    where Message.Subject: AnyObject {
        var n = Message.makeNotification(message)
        n.object = subject
        post(n)
    }

    public func post<Message: AsyncMessage>(_ message: Message, subject: Message.Subject.Type = Message.Subject.self) {
        post(Message.makeNotification(message))
    }

    // ---- underneath -------------------------------------------------------------------------

    func _observeOnMain<Message: MainActorMessage>(_ type: Message.Type, object: AnyObject?,
                                                   _ observer: @escaping @MainActor (Message) -> Void) -> ObservationToken {
        let o = addObserver(forName: Message.name, object: object, queue: .main) { n in
            guard let m = Message.makeMessage(n) else { return }
            let box = _UncheckedBox(m)
            MainActor.assumeIsolated { observer(box.value) }
        }
        return ObservationToken(_id: _MessageObservers.keep(o ?? NSObject()))
    }

    func _observeInTask<Message: AsyncMessage>(_ type: Message.Type, object: AnyObject?,
                                               _ observer: @escaping @Sendable (Message) async -> Void) -> ObservationToken {
        let o = addObserver(forName: Message.name, object: object, queue: nil) { n in
            guard let m = Message.makeMessage(n) else { return }
            Task { await observer(m) }
        }
        return ObservationToken(_id: _MessageObservers.keep(o ?? NSObject()))
    }
}

extension NotificationCenter.MainActorMessage {
    /// A message type's notification name is its type's name, unless it gives one.
    public static var name: Notification.Name { Notification.Name(String(reflecting: Self.self)) }
    /// A message that makes no message of a notification hears only those posted as messages.
    public static func makeMessage(_ notification: Notification) -> Self? {
        notification.userInfo?[_messageKey] as? Self
    }
    public static func makeNotification(_ message: Self) -> Notification {
        Notification(name: Self.name, object: nil, userInfo: [_messageKey: message])
    }
}

extension NotificationCenter.AsyncMessage {
    public static var name: Notification.Name { Notification.Name(String(reflecting: Self.self)) }
    public static func makeMessage(_ notification: Notification) -> Self? {
        notification.userInfo?[_messageKey] as? Self
    }
    public static func makeNotification(_ message: Self) -> Notification {
        Notification(name: Self.name, object: nil, userInfo: [_messageKey: message])
    }
}

/// Where a message posted as itself rides in its notification.
let _messageKey = "_FerryMessage"

/// The observers that messages are carried by, kept until removed.
enum _MessageObservers {
    nonisolated(unsafe) static var _all: [Int: NSObjectProtocol] = [:]
    nonisolated(unsafe) static var _next = 0
    static let _lock = NSLock()

    static func keep(_ o: NSObjectProtocol) -> Int {
        _lock.lock(); defer { _lock.unlock() }
        _next += 1
        _all[_next] = o
        return _next
    }
    static func take(_ id: Int) -> NSObjectProtocol? {
        _lock.lock(); defer { _lock.unlock() }
        return _all.removeValue(forKey: id)
    }
}

struct _UncheckedBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

// ---- the messages Foundation's own notifications come as -----------------------------------

extension UserDefaults {
    /// The defaults changed.
    public struct DidChangeMessage: NotificationCenter.AsyncMessage {
        public typealias Subject = UserDefaults
        public static var name: Notification.Name { .NSUserDefaultsDidChange }
        public init() {}
        public static func makeMessage(_ notification: Notification) -> DidChangeMessage? { DidChangeMessage() }
        public static func makeNotification(_ message: DidChangeMessage) -> Notification { Notification(name: name) }
    }
}

extension NotificationCenter.MessageIdentifier where Self == NotificationCenter.BaseMessageIdentifier<UserDefaults.DidChangeMessage> {
    public static var didChange: Self { .init() }
}

extension FileManager {
    /// The iCloud account signed in changed: there is none here, so it never does.
    public struct UbiquityIdentityDidChangeMessage: NotificationCenter.MainActorMessage {
        public typealias Subject = FileManager
        public static var name: Notification.Name { .NSUbiquityIdentityDidChange }
        public init() {}
        public static func makeMessage(_ notification: Notification) -> UbiquityIdentityDidChangeMessage? { .init() }
        public static func makeNotification(_ message: UbiquityIdentityDidChangeMessage) -> Notification {
            Notification(name: name)
        }
    }
}

extension NotificationCenter.MessageIdentifier
where Self == NotificationCenter.BaseMessageIdentifier<FileManager.UbiquityIdentityDidChangeMessage> {
    public static var ubiquityIdentityDidChange: Self { .init() }
}

extension NSMetadataQuery {
    /// A metadata query finished its first gathering of results.
    public struct DidFinishGatheringMessage: NotificationCenter.AsyncMessage {
        public typealias Subject = NSMetadataQuery
        public static var name: Notification.Name { .NSMetadataQueryDidFinishGathering }
        public init() {}
        public static func makeMessage(_ notification: Notification) -> DidFinishGatheringMessage? { .init() }
        public static func makeNotification(_ message: DidFinishGatheringMessage) -> Notification {
            Notification(name: name)
        }
    }
}

extension NotificationCenter.MessageIdentifier
where Self == NotificationCenter.BaseMessageIdentifier<NSMetadataQuery.DidFinishGatheringMessage> {
    public static var didFinishGathering: Self { .init() }
}
