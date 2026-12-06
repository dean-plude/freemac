// SPDX-License-Identifier: GPL-3.0-or-later
//
// Ferry's Combine (freemac 1.230): publishers, subscribers and
// subscriptions as Apple's documentation of the framework describes them,
// with the subjects, the common operators, schedulers on Dispatch queues
// and run loops, and ObservableObject and @Published, which SwiftUI's
// views follow. Written for Ferry. It is small: values are delivered as
// they come, a subscriber's demand is kept by the subjects and passed
// along by the operators, and nothing here is thread-safe beyond what a
// lock around each subject gives.

import Darwin

// ---- the protocols ---------------------------------------------------------------------

/// An identifier for a subscriber, unique for as long as it lives.
public struct CombineIdentifier: Hashable, CustomStringConvertible, Sendable {
    private static let lock = _Lock()
    nonisolated(unsafe) private static var next: UInt64 = 0
    private let value: UInt64

    public init() {
        CombineIdentifier.lock.lock()
        CombineIdentifier.next += 1
        value = CombineIdentifier.next
        CombineIdentifier.lock.unlock()
    }

    public init(_ obj: AnyObject) { value = UInt64(UInt(bitPattern: ObjectIdentifier(obj).hashValue)) }

    public var description: String { "0x\(String(value, radix: 16))" }
}

public protocol CustomCombineIdentifierConvertible {
    var combineIdentifier: CombineIdentifier { get }
}

extension CustomCombineIdentifierConvertible where Self: AnyObject {
    public var combineIdentifier: CombineIdentifier { CombineIdentifier(self) }
}

/// Something whose work can be stopped.
public protocol Cancellable {
    func cancel()
}

/// What a publisher gives a subscriber, through which it asks for values.
public protocol Subscription: Cancellable, CustomCombineIdentifierConvertible {
    func request(_ demand: Subscribers.Demand)
}

/// What receives a publisher's values and its completion.
public protocol Subscriber<Input, Failure>: CustomCombineIdentifierConvertible {
    associatedtype Input
    associatedtype Failure: Error
    func receive(subscription: Subscription)
    func receive(_ input: Input) -> Subscribers.Demand
    func receive(completion: Subscribers.Completion<Failure>)
}

/// Something that sends values, then perhaps a completion, to its subscribers.
public protocol Publisher<Output, Failure> {
    associatedtype Output
    associatedtype Failure: Error
    func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure
}

extension Publisher {
    public func subscribe<S: Subscriber>(_ subscriber: S) where S.Input == Output, S.Failure == Failure {
        receive(subscriber: subscriber)
    }
}

/// A publisher one can send values through.
public protocol Subject<Output, Failure>: AnyObject, Publisher {
    func send(_ value: Output)
    func send(completion: Subscribers.Completion<Failure>)
    func send(subscription: Subscription)
}

extension Subject where Output == Void {
    public func send() { send(()) }
}

public enum Subscribers {}
public enum Publishers {}

extension Subscribers {
    /// How a publisher's sending ends. Frozen, as Apple's is, so that a
    /// Mac app's code passes it the way this module takes it.
    @frozen public enum Completion<Failure: Error> {
        case finished
        case failure(Failure)
    }

    /// How many more values a subscriber wants. Frozen, as Apple's is: a
    /// Mac app takes one back in a register, where a resilient one goes
    /// through memory the caller never gave (freemac 1.286: Ice's event
    /// monitor crashed in Sink.receive on its first click).
    @frozen public struct Demand: Equatable, Comparable, Hashable, Sendable, CustomStringConvertible {
        @usableFromInline let rawValue: UInt
        init(rawValue: UInt) { self.rawValue = rawValue }

        public static let unlimited = Demand(rawValue: .max)
        public static let none = Demand(rawValue: 0)
        public static func max(_ value: Int) -> Demand {
            precondition(value >= 0, "a demand can't be negative")
            return Demand(rawValue: UInt(value))
        }

        public var max: Int? { self == .unlimited ? nil : Int(rawValue) }
        public var description: String { self == .unlimited ? "unlimited" : "max(\(rawValue))" }

        public static func + (a: Demand, b: Demand) -> Demand {
            if a == .unlimited || b == .unlimited { return .unlimited }
            let (s, o) = a.rawValue.addingReportingOverflow(b.rawValue)
            return o || s == .max ? .unlimited : Demand(rawValue: s)
        }
        public static func + (a: Demand, b: Int) -> Demand { b < 0 ? a - .max(-b) : a + .max(b) }
        public static func += (a: inout Demand, b: Demand) { a = a + b }
        public static func += (a: inout Demand, b: Int) { a = a + b }
        public static func - (a: Demand, b: Demand) -> Demand {
            if a == .unlimited { return .unlimited }
            if b == .unlimited { return .none }
            return Demand(rawValue: a.rawValue > b.rawValue ? a.rawValue - b.rawValue : 0)
        }
        public static func - (a: Demand, b: Int) -> Demand { b < 0 ? a + .max(-b) : a - .max(b) }
        public static func -= (a: inout Demand, b: Demand) { a = a - b }
        public static func -= (a: inout Demand, b: Int) { a = a - b }
        public static func < (a: Demand, b: Demand) -> Bool { a.rawValue < b.rawValue }
        public static func > (a: Demand, b: Int) -> Bool { a.rawValue > UInt(Swift.max(b, 0)) || (b < 0) }
        public static func == (a: Demand, b: Int) -> Bool { b >= 0 && a.rawValue == UInt(b) }
    }
}

extension Subscribers.Completion: Equatable where Failure: Equatable {}
extension Subscribers.Completion: Hashable where Failure: Hashable {}

/// A subscription that does nothing, for publishers that send nothing.
public enum Subscriptions {
    public static let empty: Subscription = _EmptySubscription()
}

private final class _EmptySubscription: Subscription {
    func request(_ demand: Subscribers.Demand) {}
    func cancel() {}
}

// ---- AnyCancellable --------------------------------------------------------------------

/// Cancels its work when it is cancelled or let go.
public final class AnyCancellable: Cancellable, Hashable {
    private var onCancel: (() -> Void)?

    public init(_ cancel: @escaping () -> Void) { onCancel = cancel }
    public init<C: Cancellable>(_ canceller: C) { onCancel = canceller.cancel }

    public func cancel() {
        let f = onCancel
        onCancel = nil
        f?()
    }

    deinit { cancel() }

    public static func == (a: AnyCancellable, b: AnyCancellable) -> Bool { a === b }
    public func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(self)) }

    public func store<C: RangeReplaceableCollection>(in collection: inout C) where C.Element == AnyCancellable {
        collection.append(self)
    }

    public func store(in set: inout Set<AnyCancellable>) { set.insert(self) }
}

extension Cancellable {
    public func store<C: RangeReplaceableCollection>(in collection: inout C) where C.Element == AnyCancellable {
        AnyCancellable(self).store(in: &collection)
    }
    public func store(in set: inout Set<AnyCancellable>) { AnyCancellable(self).store(in: &set) }
}

// ---- the subjects ----------------------------------------------------------------------

/// One subscriber's place at a subject: its demand, and whether it is still there.
final class _SubjectConduit<Output, Failure: Error>: Subscription {
    weak var subject: _SubjectBase<Output, Failure>?
    var downstream: AnySubscriber<Output, Failure>?
    var demand: Subscribers.Demand = .none
    let lock = _RecursiveLock()

    init(_ subject: _SubjectBase<Output, Failure>, _ s: AnySubscriber<Output, Failure>) {
        self.subject = subject
        downstream = s
    }

    func request(_ d: Subscribers.Demand) {
        lock.lock()
        demand += d
        lock.unlock()
        subject?.demanded(self)
    }

    func offer(_ v: Output) -> Bool {
        lock.lock()
        guard let s = downstream, demand > 0 else { lock.unlock(); return false }
        demand -= 1
        lock.unlock()
        let more = s.receive(v)
        lock.lock()
        demand += more
        lock.unlock()
        return true
    }

    func finish(_ c: Subscribers.Completion<Failure>) {
        lock.lock()
        let s = downstream
        downstream = nil
        lock.unlock()
        s?.receive(completion: c)
    }

    func cancel() {
        lock.lock()
        downstream = nil
        lock.unlock()
        subject?.remove(self)
    }
}

/// What the subjects share: their subscribers and their completion.
public class _SubjectBase<Output, Failure: Error> {
    var conduits: [_SubjectConduit<Output, Failure>] = []
    var completion: Subscribers.Completion<Failure>?
    var upstream: [Subscription] = []
    let lock = _RecursiveLock()

    func attach<S: Subscriber>(_ subscriber: S) where S.Input == Output, S.Failure == Failure {
        lock.lock()
        if let c = completion {
            lock.unlock()
            subscriber.receive(subscription: Subscriptions.empty)
            subscriber.receive(completion: c)
            return
        }
        let conduit = _SubjectConduit(self, AnySubscriber(subscriber))
        conduits.append(conduit)
        lock.unlock()
        subscriber.receive(subscription: conduit)
    }

    func demanded(_ c: _SubjectConduit<Output, Failure>) {}

    func remove(_ c: _SubjectConduit<Output, Failure>) {
        lock.lock()
        conduits.removeAll { $0 === c }
        lock.unlock()
    }

    func broadcast(_ v: Output) {
        lock.lock()
        let all = conduits
        lock.unlock()
        for c in all { _ = c.offer(v) }
    }

    public func send(completion c: Subscribers.Completion<Failure>) {
        lock.lock()
        guard completion == nil else { lock.unlock(); return }
        completion = c
        let all = conduits
        conduits = []
        lock.unlock()
        for x in all { x.finish(c) }
    }

    public func send(subscription: Subscription) {
        lock.lock()
        upstream.append(subscription)
        lock.unlock()
        subscription.request(.unlimited)
    }
}

/// A subject that passes on what is sent while subscribers are there.
public final class PassthroughSubject<Output, Failure: Error>: _SubjectBase<Output, Failure>, Subject {
    public override init() {}

    public func send(_ value: Output) { broadcast(value) }
    public override func send(completion: Subscribers.Completion<Failure>) { super.send(completion: completion) }
    public override func send(subscription: Subscription) { super.send(subscription: subscription) }

    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
        attach(subscriber)
    }
}

/// A subject that holds a value, sends it to each new subscriber, and
/// sends each new one.
public final class CurrentValueSubject<Output, Failure: Error>: _SubjectBase<Output, Failure>, Subject {
    private var current: Output

    public init(_ value: Output) { current = value }

    public var value: Output {
        get {
            lock.lock()
            defer { lock.unlock() }
            return current
        }
        set { send(newValue) }
    }

    public func send(_ value: Output) {
        lock.lock()
        current = value
        lock.unlock()
        broadcast(value)
    }
    public override func send(completion: Subscribers.Completion<Failure>) { super.send(completion: completion) }
    public override func send(subscription: Subscription) { super.send(subscription: subscription) }

    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
        attach(subscriber)
    }

    // a subscriber's first demand gets the value held
    private var greeted = Set<ObjectIdentifier>()
    override func demanded(_ c: _SubjectConduit<Output, Failure>) {
        lock.lock()
        let first = greeted.insert(ObjectIdentifier(c)).inserted
        let v = current
        lock.unlock()
        if first { _ = c.offer(v) }
    }

    override func remove(_ c: _SubjectConduit<Output, Failure>) {
        lock.lock()
        greeted.remove(ObjectIdentifier(c))
        lock.unlock()
        super.remove(c)
    }
}

// ---- type erasure ----------------------------------------------------------------------

/// Any subscriber of an input and failure. Laid out as a Mac's is (freemac
/// 1.367): a box holding the subscriber, three thunks for its description,
/// mirror and playground description, then its identifier. A Mac app builds
/// one with code of its own and calls the box's methods itself (Clipy).
@frozen public struct AnySubscriber<Input, Failure: Error>: Subscriber, CustomStringConvertible,
    CustomReflectable, CustomPlaygroundDisplayConvertible {
    @usableFromInline internal let box: AnySubscriberBase<Input, Failure>
    @usableFromInline internal let descriptionThunk: () -> String
    @usableFromInline internal let customMirrorThunk: () -> Mirror
    @usableFromInline internal let playgroundDescriptionThunk: () -> Any
    public let combineIdentifier: CombineIdentifier

    @inlinable public init<S: Subscriber>(_ s: S) where S.Input == Input, S.Failure == Failure {
        if let erased = s as? AnySubscriber<Input, Failure> {
            self = erased
            return
        }
        combineIdentifier = s.combineIdentifier
        box = AnySubscriberBox(s)
        if let d = s as? CustomStringConvertible {
            descriptionThunk = { d.description }
        } else {
            let name = String(describing: type(of: s))
            descriptionThunk = { name }
        }
        if let r = s as? CustomReflectable {
            customMirrorThunk = { r.customMirror }
        } else {
            customMirrorThunk = { Mirror(s, children: [:]) }
        }
        if let p = s as? CustomPlaygroundDisplayConvertible {
            playgroundDescriptionThunk = { p.playgroundDescription }
        } else if let d = s as? CustomStringConvertible {
            playgroundDescriptionThunk = { d.description }
        } else {
            let name = String(describing: type(of: s))
            playgroundDescriptionThunk = { name }
        }
    }

    public init(receiveSubscription: ((Subscription) -> Void)? = nil,
                receiveValue: ((Input) -> Subscribers.Demand)? = nil,
                receiveCompletion: ((Subscribers.Completion<Failure>) -> Void)? = nil) {
        box = ClosureBasedAnySubscriber(receiveSubscription ?? { _ in },
                                        receiveValue ?? { _ in .none },
                                        receiveCompletion ?? { _ in })
        combineIdentifier = CombineIdentifier()
        descriptionThunk = { "Anonymous AnySubscriber" }
        customMirrorThunk = { Mirror(reflecting: "Anonymous AnySubscriber") }
        playgroundDescriptionThunk = { "Anonymous AnySubscriber" }
    }

    public var description: String { descriptionThunk() }
    public var customMirror: Mirror { customMirrorThunk() }
    public var playgroundDescription: Any { playgroundDescriptionThunk() }

    @inlinable public func receive(subscription: Subscription) { box.receive(subscription: subscription) }
    @inlinable public func receive(_ value: Input) -> Subscribers.Demand { box.receive(value) }
    @inlinable public func receive(completion: Subscribers.Completion<Failure>) { box.receive(completion: completion) }
}

/// What an AnySubscriber holds: its methods are overridden by the boxes.
@usableFromInline internal class AnySubscriberBase<Input, Failure: Error>: Subscriber {
    @usableFromInline internal init() {}
    @usableFromInline internal func receive(subscription: Subscription) {}
    @usableFromInline internal func receive(_ input: Input) -> Subscribers.Demand { .none }
    @usableFromInline internal func receive(completion: Subscribers.Completion<Failure>) {}
}

/// A subscriber of any type, boxed.
@usableFromInline internal final class AnySubscriberBox<Base: Subscriber>:
    AnySubscriberBase<Base.Input, Base.Failure> {
    @usableFromInline internal let base: Base
    @usableFromInline internal init(_ base: Base) { self.base = base }
    @usableFromInline override internal func receive(subscription: Subscription) { base.receive(subscription: subscription) }
    @usableFromInline override internal func receive(_ input: Input) -> Subscribers.Demand { base.receive(input) }
    @usableFromInline override internal func receive(completion: Subscribers.Completion<Failure>) { base.receive(completion: completion) }
}

/// A subscriber made of three closures.
internal final class ClosureBasedAnySubscriber<Input, Failure: Error>: AnySubscriberBase<Input, Failure> {
    let onSubscription: (Subscription) -> Void
    let onInput: (Input) -> Subscribers.Demand
    let onCompletion: (Subscribers.Completion<Failure>) -> Void
    init(_ s: @escaping (Subscription) -> Void, _ v: @escaping (Input) -> Subscribers.Demand,
         _ c: @escaping (Subscribers.Completion<Failure>) -> Void) {
        onSubscription = s; onInput = v; onCompletion = c
    }
    override func receive(subscription: Subscription) { onSubscription(subscription) }
    override func receive(_ input: Input) -> Subscribers.Demand { onInput(input) }
    override func receive(completion: Subscribers.Completion<Failure>) { onCompletion(completion) }
}

extension Subscriber where Input == Void {
    /// Tells the subscriber that the publisher has sent a value of nothing.
    public func receive() -> Subscribers.Demand { receive(()) }
}

extension Publisher {
    /// Sends what this publisher sends through a subject.
    public func subscribe<S: Subject>(_ subject: S) -> AnyCancellable where S.Failure == Failure, S.Output == Output {
        let relay = _SubjectRelay<S>(subject)
        receive(subscriber: relay)
        return AnyCancellable(relay)
    }

    /// The first value this publisher sends, then the end.
    public func first() -> Publishers.First<Self> { Publishers.First(upstream: self) }
}

/// Passes what a publisher sends to a subject, which asks for the values.
final class _SubjectRelay<S: Subject>: Subscriber, Cancellable {
    typealias Input = S.Output
    typealias Failure = S.Failure
    private var subject: S?
    private var upstream: Subscription?
    private let lock = _Lock()
    init(_ subject: S) { self.subject = subject }
    func receive(subscription: Subscription) {
        lock.lock()
        guard upstream == nil, let s = subject else { lock.unlock(); subscription.cancel(); return }
        upstream = subscription
        lock.unlock()
        s.send(subscription: subscription)
    }
    func receive(_ input: Input) -> Subscribers.Demand {
        lock.lock(); let s = subject; lock.unlock()
        s?.send(input)
        return .none
    }
    func receive(completion: Subscribers.Completion<Failure>) {
        lock.lock(); let s = subject; subject = nil; upstream = nil; lock.unlock()
        s?.send(completion: completion)
    }
    func cancel() {
        lock.lock(); let u = upstream; upstream = nil; subject = nil; lock.unlock()
        u?.cancel()
    }
}

extension Publishers {
    /// Sends the first value its upstream sends, then finishes.
    public struct First<Upstream: Publisher>: Publisher {
        public typealias Output = Upstream.Output
        public typealias Failure = Upstream.Failure
        public let upstream: Upstream
        public init(upstream: Upstream) { self.upstream = upstream }
        public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
            upstream.subscribe(_FirstInner<S>(subscriber))
        }
    }
}

final class _FirstInner<Downstream: Subscriber>: Subscriber, Subscription {
    typealias Input = Downstream.Input
    typealias Failure = Downstream.Failure
    let downstream: Downstream
    private var upstream: Subscription?
    private var done = false
    private let lock = _Lock()
    init(_ d: Downstream) { downstream = d }
    func receive(subscription: Subscription) {
        lock.lock(); upstream = subscription; lock.unlock()
        downstream.receive(subscription: self)
    }
    func request(_ demand: Subscribers.Demand) {
        lock.lock(); let u = upstream; lock.unlock()
        if demand > .none { u?.request(.unlimited) }
    }
    func cancel() {
        lock.lock(); let u = upstream; upstream = nil; done = true; lock.unlock()
        u?.cancel()
    }
    func receive(_ input: Input) -> Subscribers.Demand {
        lock.lock()
        if done { lock.unlock(); return .none }
        done = true
        let u = upstream; upstream = nil
        lock.unlock()
        u?.cancel()
        _ = downstream.receive(input)
        downstream.receive(completion: .finished)
        return .none
    }
    func receive(completion: Subscribers.Completion<Failure>) {
        lock.lock()
        if done { lock.unlock(); return }
        done = true; upstream = nil
        lock.unlock()
        downstream.receive(completion: completion)
    }
}

/// Any publisher of an output and failure. As on a Mac it is one reference
/// to a box (freemac 1.280): apps keep it in their own stored properties,
/// laid out as one word.
@frozen public struct AnyPublisher<Output, Failure: Error>: Publisher, CustomStringConvertible {
    @usableFromInline internal let box: PublisherBoxBase<Output, Failure>

    @inlinable public init<P: Publisher>(_ publisher: P) where P.Output == Output, P.Failure == Failure {
        if let erased = publisher as? AnyPublisher<Output, Failure> {
            box = erased.box
        } else {
            box = PublisherBox(base: publisher)
        }
    }

    public var description: String { "AnyPublisher" }

    @inlinable public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
        box.receive(subscriber: subscriber)
    }
}

/// The class an AnyPublisher's box is, whatever publisher it holds.
@usableFromInline internal class PublisherBoxBase<Output, Failure: Error>: Publisher {
    @usableFromInline internal init() {}
    @usableFromInline internal func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
        fatalError("PublisherBoxBase.receive is abstract")
    }
}

/// The box that holds one publisher.
@usableFromInline internal final class PublisherBox<PublisherType: Publisher>:
    PublisherBoxBase<PublisherType.Output, PublisherType.Failure> {
    @usableFromInline internal let base: PublisherType
    @usableFromInline internal init(base: PublisherType) {
        self.base = base
        super.init()
    }
    @inlinable override internal func receive<S: Subscriber>(subscriber: S)
        where S.Input == PublisherType.Output, S.Failure == PublisherType.Failure {
        base.receive(subscriber: subscriber)
    }
}

extension Publisher {
    public func eraseToAnyPublisher() -> AnyPublisher<Output, Failure> { AnyPublisher(self) }
}

// ---- the subscribers that end a chain --------------------------------------------------

extension Subscribers {
    /// Calls closures with each value and with the completion; asks for all.
    public final class Sink<Input, Failure: Error>: Subscriber, Cancellable, CustomStringConvertible {
        public let receiveValue: (Input) -> Void
        public let receiveCompletion: (Subscribers.Completion<Failure>) -> Void
        private var subscription: Subscription?
        private let lock = _Lock()

        public init(receiveCompletion: @escaping (Subscribers.Completion<Failure>) -> Void,
                    receiveValue: @escaping (Input) -> Void) {
            self.receiveCompletion = receiveCompletion
            self.receiveValue = receiveValue
        }

        public var description: String { "Sink" }

        public func receive(subscription s: Subscription) {
            lock.lock()
            guard subscription == nil else { lock.unlock(); s.cancel(); return }
            subscription = s
            lock.unlock()
            s.request(.unlimited)
        }

        public func receive(_ value: Input) -> Subscribers.Demand {
            receiveValue(value)
            return .none
        }

        public func receive(completion: Subscribers.Completion<Failure>) {
            receiveCompletion(completion)
            lock.lock()
            subscription = nil
            lock.unlock()
        }

        public func cancel() {
            lock.lock()
            let s = subscription
            subscription = nil
            lock.unlock()
            s?.cancel()
        }
    }

    /// Writes each value to a property of an object.
    public final class Assign<Root, Input>: Subscriber, Cancellable, CustomStringConvertible {
        public typealias Failure = Never
        public private(set) var object: Root?
        public let keyPath: ReferenceWritableKeyPath<Root, Input>
        private var subscription: Subscription?

        public init(object: Root, keyPath: ReferenceWritableKeyPath<Root, Input>) {
            self.object = object
            self.keyPath = keyPath
        }

        public var description: String { "Assign" }

        public func receive(subscription s: Subscription) {
            guard subscription == nil else { s.cancel(); return }
            subscription = s
            s.request(.unlimited)
        }

        public func receive(_ value: Input) -> Subscribers.Demand {
            object?[keyPath: keyPath] = value
            return .none
        }

        public func receive(completion: Subscribers.Completion<Never>) {
            object = nil
            subscription = nil
        }

        public func cancel() {
            subscription?.cancel()
            subscription = nil
            object = nil
        }
    }
}

extension Publisher {
    public func sink(receiveCompletion: @escaping (Subscribers.Completion<Failure>) -> Void,
                     receiveValue: @escaping (Output) -> Void) -> AnyCancellable {
        let s = Subscribers.Sink<Output, Failure>(receiveCompletion: receiveCompletion, receiveValue: receiveValue)
        subscribe(s)
        return AnyCancellable(s)
    }
}

extension Publisher where Failure == Never {
    public func sink(receiveValue: @escaping (Output) -> Void) -> AnyCancellable {
        sink(receiveCompletion: { _ in }, receiveValue: receiveValue)
    }

    public func assign<Root>(to keyPath: ReferenceWritableKeyPath<Root, Output>, on object: Root) -> AnyCancellable {
        let s = Subscribers.Assign(object: object, keyPath: keyPath)
        subscribe(s)
        return AnyCancellable(s)
    }
}
