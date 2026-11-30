// SPDX-License-Identifier: GPL-3.0-or-later
//
// More of Combine's operators (freemac 1.280): flatMap, switchToLatest,
// mergeMany, an optional's publisher, and the coder protocols decode and
// encode use. Each has the name and shape Apple's Combine documentation
// gives it, so an app built for a Mac finds it. Written for Ferry.

import Darwin

/// Something that decodes values from some input, as JSONDecoder does.
public protocol TopLevelDecoder {
    associatedtype Input
    func decode<T: Decodable>(_ type: T.Type, from: Input) throws -> T
}

/// Something that encodes values to some output, as JSONEncoder does.
public protocol TopLevelEncoder {
    associatedtype Output
    func encode<T: Encodable>(_ value: T) throws -> Output
}

extension Optional {
    /// Sends the value an optional holds, if it holds one, then finishes.
    public struct Publisher: Combine.Publisher {
        public typealias Output = Wrapped
        public typealias Failure = Never
        public let output: Wrapped?
        public init(_ output: Wrapped?) { self.output = output }

        public func receive<S: Subscriber>(subscriber: S) where S.Input == Wrapped, S.Failure == Never {
            if let output {
                Just(output).receive(subscriber: subscriber)
            } else {
                subscriber.receive(subscription: Subscriptions.empty)
                subscriber.receive(completion: .finished)
            }
        }
    }

    public var publisher: Publisher { Publisher(self) }
}

extension Publishers.Sequence where Elements: Collection, Failure == Never {
    public func first() -> Optional<Output>.Publisher { Optional.Publisher(sequence.first) }
    public func last() -> Optional<Output>.Publisher where Elements: BidirectionalCollection {
        Optional.Publisher(sequence.last)
    }
    public func count() -> Just<Int> { Just(sequence.count) }
}

extension Publishers {
    /// The values of the publishers each upstream value is turned into.
    public struct FlatMap<NewPublisher: Publisher, Upstream: Publisher>: Publisher
    where NewPublisher.Failure == Upstream.Failure {
        public typealias Output = NewPublisher.Output
        public typealias Failure = Upstream.Failure
        public let upstream: Upstream
        public let maxPublishers: Subscribers.Demand
        public let transform: (Upstream.Output) -> NewPublisher

        public init(upstream: Upstream, maxPublishers: Subscribers.Demand,
                    transform: @escaping (Upstream.Output) -> NewPublisher) {
            self.upstream = upstream
            self.maxPublishers = maxPublishers
            self.transform = transform
        }

        public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
            let subject = PassthroughSubject<Output, Failure>()
            subject.receive(subscriber: subscriber)
            let t = transform
            let keep = _Box<[AnyCancellable]>([])
            let open = _Box(1), lock = _Lock()
            let done: (Subscribers.Completion<Failure>) -> Void = { c in
                lock.lock()
                open.value -= 1
                let last = open.value == 0
                lock.unlock()
                if case .failure = c { subject.send(completion: c) } else if last { subject.send(completion: .finished) }
            }
            let outer = upstream.sink(receiveCompletion: done, receiveValue: { v in
                lock.lock()
                open.value += 1
                lock.unlock()
                let inner = t(v).sink(receiveCompletion: done, receiveValue: { subject.send($0) })
                lock.lock()
                keep.value.append(inner)
                lock.unlock()
            })
            lock.lock()
            keep.value.append(outer)
            lock.unlock()
            _CombineKeeper.keep(keep, as: subject)
        }
    }

    /// The values of the latest publisher the upstream sent, dropping the one before.
    public struct SwitchToLatest<P: Publisher, Upstream: Publisher>: Publisher
    where P == Upstream.Output, P.Failure == Upstream.Failure {
        public typealias Output = P.Output
        public typealias Failure = P.Failure
        public let upstream: Upstream
        public init(upstream: Upstream) { self.upstream = upstream }

        public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
            let subject = PassthroughSubject<Output, Failure>()
            subject.receive(subscriber: subscriber)
            let current = _Box<AnyCancellable?>(nil), generation = _Box(0)
            let upstreamDone = _Box(false), innerDone = _Box(true), lock = _Lock()
            let outer = upstream.sink(receiveCompletion: { c in
                if case .failure = c { subject.send(completion: c); return }
                lock.lock()
                upstreamDone.value = true
                let finish = innerDone.value
                lock.unlock()
                if finish { subject.send(completion: .finished) }
            }, receiveValue: { p in
                lock.lock()
                generation.value += 1
                let mine = generation.value
                let old = current.value
                innerDone.value = false
                lock.unlock()
                old?.cancel()
                let c = p.sink(receiveCompletion: { c in
                    if case .failure = c { subject.send(completion: c); return }
                    lock.lock()
                    guard generation.value == mine else { lock.unlock(); return }
                    innerDone.value = true
                    let finish = upstreamDone.value
                    lock.unlock()
                    if finish { subject.send(completion: .finished) }
                }, receiveValue: { v in
                    lock.lock()
                    let live = generation.value == mine
                    lock.unlock()
                    if live { subject.send(v) }
                })
                lock.lock()
                if generation.value == mine { current.value = c }
                lock.unlock()
            })
            _CombineKeeper.keep(_Box((outer, current)), as: subject)
        }
    }

    /// The values of any number of publishers of one kind, as they come.
    public struct MergeMany<Upstream: Publisher>: Publisher {
        public typealias Output = Upstream.Output
        public typealias Failure = Upstream.Failure
        public let publishers: [Upstream]
        public init(_ upstream: Upstream...) { publishers = upstream }
        public init<S: Swift.Sequence>(_ upstream: S) where Upstream == S.Element { publishers = Array(upstream) }

        public func merge(with other: Upstream) -> MergeMany<Upstream> { MergeMany(publishers + [other]) }

        public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
            let subject = PassthroughSubject<Output, Failure>()
            subject.receive(subscriber: subscriber)
            guard !publishers.isEmpty else { subject.send(completion: .finished); return }
            let left = _Box(publishers.count), lock = _Lock()
            let done: (Subscribers.Completion<Failure>) -> Void = { c in
                lock.lock()
                left.value -= 1
                let last = left.value == 0
                lock.unlock()
                if case .failure = c { subject.send(completion: c) } else if last { subject.send(completion: .finished) }
            }
            let keep = _Box<[AnyCancellable]>([])
            for p in publishers { keep.value.append(p.sink(receiveCompletion: done, receiveValue: { subject.send($0) })) }
            _CombineKeeper.keep(keep, as: subject)
        }
    }
}

extension Publisher {
    public func flatMap<T, P: Publisher>(maxPublishers: Subscribers.Demand = .unlimited,
                                         _ transform: @escaping (Output) -> P) -> Publishers.FlatMap<P, Self>
    where T == P.Output, P.Failure == Failure {
        Publishers.FlatMap(upstream: self, maxPublishers: maxPublishers, transform: transform)
    }
    public func flatMap<P: Publisher>(maxPublishers: Subscribers.Demand = .unlimited,
                                      _ transform: @escaping (Output) -> P)
    -> Publishers.FlatMap<Publishers.SetFailureType<P, Failure>, Self> where P.Failure == Never {
        Publishers.FlatMap(upstream: self, maxPublishers: maxPublishers,
                           transform: { transform($0).setFailureType(to: Failure.self) })
    }
}

extension Publisher where Failure == Never {
    public func flatMap<P: Publisher>(maxPublishers: Subscribers.Demand = .unlimited,
                                      _ transform: @escaping (Output) -> P) -> Publishers.FlatMap<P, Self>
    where P.Failure == Never {
        Publishers.FlatMap(upstream: self, maxPublishers: maxPublishers, transform: transform)
    }
}

extension Publisher where Output: Publisher, Output.Failure == Failure {
    public func switchToLatest() -> Publishers.SwitchToLatest<Output, Self> { Publishers.SwitchToLatest(upstream: self) }
}

extension Publisher where Failure == Never, Output: Publisher, Output.Failure == Never {
    public func switchToLatest() -> Publishers.SwitchToLatest<Output, Self> { Publishers.SwitchToLatest(upstream: self) }
}
