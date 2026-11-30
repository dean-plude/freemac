// SPDX-License-Identifier: GPL-3.0-or-later
//
// More of Combine (freemac 1.286), as Ice, the menu bar organizer, uses it:
// publishers that start only when connected (ConnectablePublisher, and
// autoconnect, which connects one when it is first subscribed to), map
// with a key path, encode with a coder, and merges of three and four
// publishers. Each has the name and shape Apple's Combine documentation
// gives it, so an app built for a Mac finds it. Written for Ferry.

import Darwin

/// A publisher that sends nothing until it is connected.
public protocol ConnectablePublisher: Publisher {
    func connect() -> Cancellable
}

extension ConnectablePublisher {
    /// Connects this publisher when it is first subscribed to.
    public func autoconnect() -> Publishers.Autoconnect<Self> { Publishers.Autoconnect(self) }
}

extension Publishers {
    /// A connectable publisher that is connected when first subscribed to,
    /// and disconnected once nothing is subscribed to it any more.
    final public class Autoconnect<Upstream: ConnectablePublisher>: Publisher {
        public typealias Output = Upstream.Output
        public typealias Failure = Upstream.Failure
        public final let upstream: Upstream
        private var connection: Cancellable?
        private var subscribers = 0

        public init(_ upstream: Upstream) { self.upstream = upstream }

        public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
            subscribers += 1
            upstream.receive(subscriber: AnySubscriber<Output, Failure>(
                receiveSubscription: { [self] inner in
                    subscriber.receive(subscription: _AutoconnectSubscription(inner) { [weak self] in self?.dropped() })
                },
                receiveValue: { subscriber.receive($0) },
                receiveCompletion: { subscriber.receive(completion: $0) }))
            if connection == nil { connection = upstream.connect() }
        }

        private func dropped() {
            subscribers -= 1
            if subscribers <= 0 { connection?.cancel(); connection = nil; subscribers = 0 }
        }
    }

    /// The value at a key path of each value upstream.
    public struct MapKeyPath<Upstream: Publisher, Output>: Publisher {
        public typealias Failure = Upstream.Failure
        public let upstream: Upstream
        public let keyPath: KeyPath<Upstream.Output, Output>
        public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
            let k = keyPath
            Map(upstream: upstream, transform: { $0[keyPath: k] }).receive(subscriber: subscriber)
        }
    }

    /// Each value upstream, encoded with a coder; a value that won't encode
    /// fails the publisher.
    public struct Encode<Upstream: Publisher, Coder: TopLevelEncoder>: Publisher where Upstream.Output: Encodable {
        public typealias Output = Coder.Output
        public typealias Failure = Error
        public let upstream: Upstream
        private let _encode: (Upstream.Output) throws -> Coder.Output
        public init(upstream: Upstream, encoder: Coder) {
            self.upstream = upstream
            _encode = { try encoder.encode($0) }
        }
        public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Error {
            let subject = PassthroughSubject<Output, Error>()
            subject.receive(subscriber: subscriber)
            let encode = _encode
            let keep = _Box<[AnyCancellable]>([])
            keep.value.append(upstream.sink(receiveCompletion: { c in
                if case .failure(let e) = c { subject.send(completion: .failure(e)) } else { subject.send(completion: .finished) }
            }, receiveValue: { v in
                do { subject.send(try encode(v)) } catch { subject.send(completion: .failure(error)) }
            }))
            _CombineKeeper.keep(keep, as: subject)
        }
    }

    /// The values of three publishers, as they come.
    public struct Merge3<A: Publisher, B: Publisher, C: Publisher>: Publisher
    where A.Output == B.Output, A.Failure == B.Failure, B.Output == C.Output, B.Failure == C.Failure {
        public typealias Output = A.Output
        public typealias Failure = A.Failure
        public let a: A
        public let b: B
        public let c: C
        public init(_ a: A, _ b: B, _ c: C) { self.a = a; self.b = b; self.c = c }
        public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
            _merged([AnyPublisher(a), AnyPublisher(b), AnyPublisher(c)]).receive(subscriber: subscriber)
        }
    }

    /// The values of four publishers, as they come.
    public struct Merge4<A: Publisher, B: Publisher, C: Publisher, D: Publisher>: Publisher
    where A.Output == B.Output, A.Failure == B.Failure, B.Output == C.Output, B.Failure == C.Failure,
          C.Output == D.Output, C.Failure == D.Failure {
        public typealias Output = A.Output
        public typealias Failure = A.Failure
        public let a: A
        public let b: B
        public let c: C
        public let d: D
        public init(_ a: A, _ b: B, _ c: C, _ d: D) { self.a = a; self.b = b; self.c = c; self.d = d }
        public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
            _merged([AnyPublisher(a), AnyPublisher(b), AnyPublisher(c), AnyPublisher(d)]).receive(subscriber: subscriber)
        }
    }
}

func _merged<O, F: Error>(_ all: [AnyPublisher<O, F>]) -> Publishers.MergeMany<AnyPublisher<O, F>> {
    Publishers.MergeMany(all)
}

/// A subscription that tells its publisher when it is cancelled.
final class _AutoconnectSubscription: Subscription {
    let inner: Subscription
    var onCancel: (() -> Void)?
    init(_ inner: Subscription, onCancel: @escaping () -> Void) { self.inner = inner; self.onCancel = onCancel }
    func request(_ demand: Subscribers.Demand) { inner.request(demand) }
    func cancel() {
        inner.cancel()
        let f = onCancel
        onCancel = nil
        f?()
    }
}

extension Publisher {
    /// The value at a key path of each value.
    public func map<T>(_ keyPath: KeyPath<Output, T>) -> Publishers.MapKeyPath<Self, T> {
        Publishers.MapKeyPath(upstream: self, keyPath: keyPath)
    }
    public func merge<B: Publisher, C: Publisher>(with b: B, _ c: C) -> Publishers.Merge3<Self, B, C>
    where B.Output == Output, B.Failure == Failure, C.Output == Output, C.Failure == Failure {
        Publishers.Merge3(self, b, c)
    }
    public func merge<B: Publisher, C: Publisher, D: Publisher>(with b: B, _ c: C, _ d: D) -> Publishers.Merge4<Self, B, C, D>
    where B.Output == Output, B.Failure == Failure, C.Output == Output, C.Failure == Failure,
          D.Output == Output, D.Failure == Failure {
        Publishers.Merge4(self, b, c, d)
    }
}

extension Publisher where Output: Encodable {
    /// Each value, encoded with a coder such as JSONEncoder.
    public func encode<Coder: TopLevelEncoder>(encoder: Coder) -> Publishers.Encode<Self, Coder> {
        Publishers.Encode(upstream: self, encoder: encoder)
    }
}
