// SPDX-License-Identifier: GPL-3.0-or-later
//
// Foundation's part of Combine (freemac 1.280): run loops and operation
// queues as schedulers, and the publishers of notifications, key-value
// observing and timers. On a Mac these are declared in Foundation, and an
// app's code names them that way. Written for Ferry from Apple's
// documentation.

import Combine

/// A block a timer runs.
final class _TimerTarget: NSObject {
    let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func fire(_ t: NSTimer) { action() }
}

extension NSRunLoop {
    /// The time a runloop schedules by: a date.
    public struct SchedulerTimeType: Strideable, Codable, Hashable, Sendable {
        public var date: Date
        public init(_ date: Date) { self.date = date }
        public func distance(to other: SchedulerTimeType) -> Stride { Stride(other.date.timeIntervalSince(date)) }
        public func advanced(by n: Stride) -> SchedulerTimeType { SchedulerTimeType(date + n.timeInterval) }

        public struct Stride: SchedulerTimeIntervalConvertible, Comparable, SignedNumeric, ExpressibleByFloatLiteral,
                              Codable, Hashable, Sendable {
            public var magnitude: TimeInterval
            public var timeInterval: TimeInterval { magnitude }
            public init(_ timeInterval: TimeInterval) { magnitude = timeInterval }
            public init(floatLiteral value: TimeInterval) { magnitude = value }
            public init(integerLiteral value: TimeInterval) { magnitude = value }
            public init?<T: BinaryInteger>(exactly source: T) {
                guard let v = Double(exactly: source) else { return nil }
                magnitude = v
            }
            public static func seconds(_ s: Int) -> Stride { Stride(Double(s)) }
            public static func seconds(_ s: Double) -> Stride { Stride(s) }
            public static func milliseconds(_ ms: Int) -> Stride { Stride(Double(ms) / 1e3) }
            public static func microseconds(_ us: Int) -> Stride { Stride(Double(us) / 1e6) }
            public static func nanoseconds(_ ns: Int) -> Stride { Stride(Double(ns) / 1e9) }
            public static func < (a: Stride, b: Stride) -> Bool { a.magnitude < b.magnitude }
            public static func + (a: Stride, b: Stride) -> Stride { Stride(a.magnitude + b.magnitude) }
            public static func - (a: Stride, b: Stride) -> Stride { Stride(a.magnitude - b.magnitude) }
            public static func * (a: Stride, b: Stride) -> Stride { Stride(a.magnitude * b.magnitude) }
            public static func += (a: inout Stride, b: Stride) { a = a + b }
            public static func -= (a: inout Stride, b: Stride) { a = a - b }
            public static func *= (a: inout Stride, b: Stride) { a = a * b }
        }
    }
    public struct SchedulerOptions: Sendable {}
}

extension NSOperationQueue {
    /// The time a operationqueue schedules by: a date.
    public struct SchedulerTimeType: Strideable, Codable, Hashable, Sendable {
        public var date: Date
        public init(_ date: Date) { self.date = date }
        public func distance(to other: SchedulerTimeType) -> Stride { Stride(other.date.timeIntervalSince(date)) }
        public func advanced(by n: Stride) -> SchedulerTimeType { SchedulerTimeType(date + n.timeInterval) }

        public struct Stride: SchedulerTimeIntervalConvertible, Comparable, SignedNumeric, ExpressibleByFloatLiteral,
                              Codable, Hashable, Sendable {
            public var magnitude: TimeInterval
            public var timeInterval: TimeInterval { magnitude }
            public init(_ timeInterval: TimeInterval) { magnitude = timeInterval }
            public init(floatLiteral value: TimeInterval) { magnitude = value }
            public init(integerLiteral value: TimeInterval) { magnitude = value }
            public init?<T: BinaryInteger>(exactly source: T) {
                guard let v = Double(exactly: source) else { return nil }
                magnitude = v
            }
            public static func seconds(_ s: Int) -> Stride { Stride(Double(s)) }
            public static func seconds(_ s: Double) -> Stride { Stride(s) }
            public static func milliseconds(_ ms: Int) -> Stride { Stride(Double(ms) / 1e3) }
            public static func microseconds(_ us: Int) -> Stride { Stride(Double(us) / 1e6) }
            public static func nanoseconds(_ ns: Int) -> Stride { Stride(Double(ns) / 1e9) }
            public static func < (a: Stride, b: Stride) -> Bool { a.magnitude < b.magnitude }
            public static func + (a: Stride, b: Stride) -> Stride { Stride(a.magnitude + b.magnitude) }
            public static func - (a: Stride, b: Stride) -> Stride { Stride(a.magnitude - b.magnitude) }
            public static func * (a: Stride, b: Stride) -> Stride { Stride(a.magnitude * b.magnitude) }
            public static func += (a: inout Stride, b: Stride) { a = a + b }
            public static func -= (a: inout Stride, b: Stride) { a = a - b }
            public static func *= (a: inout Stride, b: Stride) { a = a * b }
        }
    }
    public struct SchedulerOptions: Sendable {}
}

extension NSRunLoop: Scheduler {
    public var now: SchedulerTimeType { SchedulerTimeType(Date()) }
    public var minimumTolerance: SchedulerTimeType.Stride { 0 }

    public func schedule(options: SchedulerOptions?, _ action: @escaping () -> Void) {
        schedule(after: now, tolerance: minimumTolerance, options: options, action)
    }

    public func schedule(after date: SchedulerTimeType, tolerance: SchedulerTimeType.Stride, options: SchedulerOptions?,
                         _ action: @escaping () -> Void) {
        let target = _TimerTarget(action)
        let t = NSTimer(fire: date.date, interval: 0, target: target, selector: #selector(_TimerTarget.fire(_:)),
                        userInfo: nil, repeats: false)
        add(t, forMode: .common)
    }

    public func schedule(after date: SchedulerTimeType, interval: SchedulerTimeType.Stride,
                         tolerance: SchedulerTimeType.Stride, options: SchedulerOptions?,
                         _ action: @escaping () -> Void) -> Cancellable {
        let target = _TimerTarget(action)
        let t = NSTimer(fire: date.date, interval: interval.timeInterval, target: target,
                        selector: #selector(_TimerTarget.fire(_:)), userInfo: nil, repeats: true)
        add(t, forMode: .common)
        return AnyCancellable { t.invalidate() }
    }
}

extension NSOperationQueue: Scheduler {
    public var now: SchedulerTimeType { SchedulerTimeType(Date()) }
    public var minimumTolerance: SchedulerTimeType.Stride { 0 }

    public func schedule(options: SchedulerOptions?, _ action: @escaping () -> Void) { addOperation(action) }

    public func schedule(after date: SchedulerTimeType, tolerance: SchedulerTimeType.Stride, options: SchedulerOptions?,
                         _ action: @escaping () -> Void) {
        let wait = Swift.max(0, date.date.timeIntervalSinceNow)
        DispatchQueue.global().asyncAfter(deadline: .now() + wait) { [weak self] in self?.addOperation(action) }
    }

    public func schedule(after date: SchedulerTimeType, interval: SchedulerTimeType.Stride,
                         tolerance: SchedulerTimeType.Stride, options: SchedulerOptions?,
                         _ action: @escaping () -> Void) -> Cancellable {
        let timer = DispatchSource.makeTimerSource(queue: .global())
        let wait = Swift.max(0, date.date.timeIntervalSinceNow)
        timer.schedule(deadline: .now() + wait, repeating: interval.timeInterval)
        timer.setEventHandler { [weak self] in self?.addOperation(action) }
        timer.resume()
        return AnyCancellable { timer.cancel() }
    }
}

// ---- Foundation's publishers -----------------------------------------------------------

/// A block called with each notification.
final class _NotificationTarget: NSObject {
    let action: (Notification) -> Void
    init(_ action: @escaping (Notification) -> Void) { self.action = action }
    @objc func fire(_ n: Notification) { action(n) }
}

extension NSNotificationCenter {
    /// Each notification of a name posted here.
    public struct Publisher: Combine.Publisher {
        public typealias Output = Notification
        public typealias Failure = Never
        public let center: NSNotificationCenter
        public let name: Notification.Name
        public let object: AnyObject?

        public func receive<S: Subscriber>(subscriber: S) where S.Input == Notification, S.Failure == Never {
            let subject = PassthroughSubject<Notification, Never>()
            let target = _NotificationTarget { subject.send($0) }
            center.addObserver(target, selector: #selector(_NotificationTarget.fire(_:)), name: name, object: object)
            let c = center
            subject.receive(subscriber: AnySubscriber<Notification, Never>(
                receiveSubscription: { inner in
                    subscriber.receive(subscription: _Cancelling(inner) { c.removeObserver(target) })
                },
                receiveValue: { subscriber.receive($0) },
                receiveCompletion: { subscriber.receive(completion: $0) }))
        }
    }

    public func publisher(for name: Notification.Name, object: AnyObject? = nil) -> Publisher {
        Publisher(center: self, name: name, object: object)
    }
}

/// A subscription that also does something when it is cancelled.
final class _Cancelling: Subscription {
    let inner: Subscription
    var onCancel: (() -> Void)?
    init(_ inner: Subscription, _ onCancel: @escaping () -> Void) {
        self.inner = inner
        self.onCancel = onCancel
    }
    func request(_ demand: Subscribers.Demand) { inner.request(demand) }
    func cancel() {
        inner.cancel()
        let f = onCancel
        onCancel = nil
        f?()
    }
}

/// What a key-value observation calls.
final class _KVOTarget: NSObject {
    let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [AnyHashable: Any]?,
                               context: UnsafeMutableRawPointer?) {
        action()
    }
}

extension NSObject {
    /// The values of an @objc property, from the one it has now, as
    /// key-value observing reports them.
    public struct KeyValueObservingPublisher<Subject: NSObject, Value>: Combine.Publisher {
        public typealias Output = Value
        public typealias Failure = Never
        public let object: Subject
        public let keyPath: KeyPath<Subject, Value>

        public func receive<S: Subscriber>(subscriber: S) where S.Input == Value, S.Failure == Never {
            guard let name = keyPath._kvcKeyPathString else {
                fatalError("KeyValueObservingPublisher needs a key path of @objc properties")
            }
            let obj = object, kp = keyPath
            let subject = CurrentValueSubject<Value, Never>(obj[keyPath: kp])
            let target = _KVOTarget { subject.send(obj[keyPath: kp]) }
            obj.addObserver(target, forKeyPath: name, options: [], context: nil)
            subject.receive(subscriber: AnySubscriber<Value, Never>(
                receiveSubscription: { inner in
                    subscriber.receive(subscription: _Cancelling(inner) { obj.removeObserver(target, forKeyPath: name) })
                },
                receiveValue: { subscriber.receive($0) },
                receiveCompletion: { subscriber.receive(completion: $0) }))
        }
    }
}


/// What gives an NSObject its key-value observing publisher.
public protocol _KeyValueCodingAndObservingPublishing {}
extension NSObject: _KeyValueCodingAndObservingPublishing {}

extension _KeyValueCodingAndObservingPublishing where Self: NSObject {
    public func publisher<Value>(for keyPath: KeyPath<Self, Value>,
                                 options: NSKeyValueObservingOptions = [.initial, .new]) -> NSObject.KeyValueObservingPublisher<Self, Value> {
        NSObject.KeyValueObservingPublisher(object: self, keyPath: keyPath)
    }
}

extension NSTimer {
    /// Sends the date each time a timer fires, once connected.
    public final class TimerPublisher: Combine.Publisher {
        public typealias Output = Date
        public typealias Failure = Never
        public let interval: TimeInterval
        public let runLoop: NSRunLoop
        public let mode: NSRunLoop.Mode
        private let subject = PassthroughSubject<Date, Never>()
        private var timer: NSTimer?
        private var target: _TimerTarget?

        init(interval: TimeInterval, runLoop: NSRunLoop, mode: NSRunLoop.Mode) {
            self.interval = interval
            self.runLoop = runLoop
            self.mode = mode
        }

        public func receive<S: Subscriber>(subscriber: S) where S.Input == Date, S.Failure == Never {
            subject.receive(subscriber: subscriber)
        }

        /// Starts the timer; cancelling stops it.
        public func connect() -> Cancellable {
            // The run loop keeps the timer, the timer its target and the
            // target this publisher, until the timer is stopped.
            let subject = self.subject
            let t = _TimerTarget { subject.send(Date()) }
            let timer = NSTimer(timeInterval: interval, target: t, selector: #selector(_TimerTarget.fire(_:)),
                                userInfo: nil, repeats: true)
            runLoop.add(timer, forMode: mode)
            self.timer = timer
            target = t
            return AnyCancellable { [self] in
                self.timer?.invalidate()
                self.timer = nil
            }
        }

        /// Starts the timer when subscribed to, and stops it when that is cancelled.
        public func autoconnect() -> AnyPublisher<Date, Never> {
            let me = self
            return AnyPublisher(_AutoConnect(publisher: me))
        }
    }

    public static func publish(every interval: TimeInterval, tolerance: TimeInterval? = nil, on runLoop: NSRunLoop,
                               in mode: NSRunLoop.Mode, options: NSRunLoop.SchedulerOptions? = nil) -> TimerPublisher {
        TimerPublisher(interval: interval, runLoop: runLoop, mode: mode)
    }
}

struct _AutoConnect: Publisher {
    typealias Output = Date
    typealias Failure = Never
    let publisher: NSTimer.TimerPublisher
    func receive<S: Subscriber>(subscriber: S) where S.Input == Date, S.Failure == Never {
        let connection = publisher.connect()
        publisher.receive(subscriber: AnySubscriber<Date, Never>(
            receiveSubscription: { inner in subscriber.receive(subscription: _Cancelling(inner) { connection.cancel() }) },
            receiveValue: { subscriber.receive($0) },
            receiveCompletion: { subscriber.receive(completion: $0) }))
    }
}

// ---- the coders, as Combine's decode and encode use them

extension JSONDecoder: TopLevelDecoder { public typealias Input = Data }
extension JSONEncoder: TopLevelEncoder { public typealias Output = Data }
extension PropertyListDecoder: TopLevelDecoder { public typealias Input = Data }
extension PropertyListEncoder: TopLevelEncoder { public typealias Output = Data }
