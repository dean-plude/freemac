// SPDX-License-Identifier: GPL-3.0-or-later
//
// One publisher after another (freemac 1.287, CotEditor): Concatenate, which
// sends all of one publisher's values and then all of the next one's, and
// prepend and append, built on it; Merge5 to Merge8; and filter on a Filter,
// which joins the two tests into one. Written for Ferry from Apple's
// documentation of Combine.

extension Publishers {
    /// Every value of the prefix, then every value of the suffix.
    public struct Concatenate<Prefix: Publisher, Suffix: Publisher>: Publisher
    where Prefix.Output == Suffix.Output, Prefix.Failure == Suffix.Failure {
        public typealias Output = Suffix.Output
        public typealias Failure = Suffix.Failure
        public let prefix: Prefix
        public let suffix: Suffix
        public init(prefix: Prefix, suffix: Suffix) {
            self.prefix = prefix
            self.suffix = suffix
        }
        public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
            let c = _Concatenation<S>(subscriber, suffix: AnyPublisher(suffix))
            subscriber.receive(subscription: c)
            prefix.subscribe(_ConcatenationPart(owner: c))
        }
    }
}

extension Publishers.Concatenate: Equatable where Prefix: Equatable, Suffix: Equatable {}

/// The subscription of a Concatenate: asks the publisher it's on for what
/// the subscriber still wants, and moves on to the suffix with it.
final class _Concatenation<S: Subscriber>: Subscription {
    let lock = _Lock()
    var subscriber: S?
    var suffix: AnyPublisher<S.Input, S.Failure>?
    var upstream: Subscription?
    var wanted = Subscribers.Demand.none

    init(_ subscriber: S, suffix: AnyPublisher<S.Input, S.Failure>) {
        self.subscriber = subscriber
        self.suffix = suffix
    }

    func request(_ demand: Subscribers.Demand) {
        lock.lock()
        wanted += demand
        let up = upstream
        lock.unlock()
        up?.request(demand)
    }

    func cancel() {
        lock.lock()
        let up = upstream
        upstream = nil
        subscriber = nil
        suffix = nil
        lock.unlock()
        up?.cancel()
    }

    func attach(_ s: Subscription) {
        lock.lock()
        guard subscriber != nil else { lock.unlock(); s.cancel(); return }
        upstream = s
        let w = wanted
        lock.unlock()
        if w > .none { s.request(w) }
    }

    func value(_ v: S.Input) -> Subscribers.Demand {
        lock.lock()
        guard let sub = subscriber else { lock.unlock(); return .none }
        if wanted > .none { wanted -= 1 }
        lock.unlock()
        let more = sub.receive(v)
        lock.lock()
        wanted += more
        lock.unlock()
        return more
    }

    func finished(_ c: Subscribers.Completion<S.Failure>) {
        lock.lock()
        guard let sub = subscriber else { lock.unlock(); return }
        upstream = nil
        if case .finished = c, let next = suffix {
            suffix = nil
            lock.unlock()
            next.subscribe(_ConcatenationPart(owner: self))
            return
        }
        subscriber = nil
        suffix = nil
        lock.unlock()
        sub.receive(completion: c)
    }
}

struct _ConcatenationPart<S: Subscriber>: Subscriber {
    typealias Input = S.Input
    typealias Failure = S.Failure
    let owner: _Concatenation<S>
    let combineIdentifier = CombineIdentifier()
    func receive(subscription: Subscription) { owner.attach(subscription) }
    func receive(_ input: Input) -> Subscribers.Demand { owner.value(input) }
    func receive(completion: Subscribers.Completion<Failure>) { owner.finished(completion) }
}

extension Publisher {
    /// These values first, then the publisher's.
    public func prepend(_ elements: Output...) -> Publishers.Concatenate<Publishers.Sequence<[Output], Failure>, Self> {
        prepend(elements)
    }
    public func prepend<S: Swift.Sequence>(_ elements: S) -> Publishers.Concatenate<Publishers.Sequence<S, Failure>, Self>
    where S.Element == Output {
        Publishers.Concatenate(prefix: Publishers.Sequence(sequence: elements), suffix: self)
    }
    public func prepend<P: Publisher>(_ publisher: P) -> Publishers.Concatenate<P, Self>
    where P.Output == Output, P.Failure == Failure {
        Publishers.Concatenate(prefix: publisher, suffix: self)
    }
    /// The publisher's values first, then these.
    public func append(_ elements: Output...) -> Publishers.Concatenate<Self, Publishers.Sequence<[Output], Failure>> {
        append(elements)
    }
    public func append<S: Swift.Sequence>(_ elements: S) -> Publishers.Concatenate<Self, Publishers.Sequence<S, Failure>>
    where S.Element == Output {
        Publishers.Concatenate(prefix: self, suffix: Publishers.Sequence(sequence: elements))
    }
    public func append<P: Publisher>(_ publisher: P) -> Publishers.Concatenate<Self, P>
    where P.Output == Output, P.Failure == Failure {
        Publishers.Concatenate(prefix: self, suffix: publisher)
    }
}

extension Publishers.Filter {
    /// Values that pass both tests, as one Filter.
    public func filter(_ isIncluded: @escaping (Output) -> Bool) -> Publishers.Filter<Upstream> {
        let first = self.isIncluded
        return Publishers.Filter(upstream: upstream, isIncluded: { first($0) && isIncluded($0) })
    }
}

extension Publishers {
    public struct Merge5<A: Publisher, B: Publisher, C: Publisher, D: Publisher, E: Publisher>: Publisher
    where A.Output == B.Output, A.Failure == B.Failure,
          B.Output == C.Output, B.Failure == C.Failure,
          C.Output == D.Output, C.Failure == D.Failure,
          D.Output == E.Output, D.Failure == E.Failure {
        public typealias Output = A.Output
        public typealias Failure = A.Failure
        public let a: A
        public let b: B
        public let c: C
        public let d: D
        public let e: E
        public init(_ a: A, _ b: B, _ c: C, _ d: D, _ e: E) { self.a = a; self.b = b; self.c = c; self.d = d; self.e = e }
        public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
            _merged([AnyPublisher(a), AnyPublisher(b), AnyPublisher(c), AnyPublisher(d), AnyPublisher(e)]).receive(subscriber: subscriber)
        }
    }
}

extension Publisher {
    public func merge<B: Publisher, C: Publisher, D: Publisher, E: Publisher>(with b: B, _ c: C, _ d: D, _ e: E) -> Publishers.Merge5<Self, B, C, D, E>
    where B.Output == Output, B.Failure == Failure,
          C.Output == Output, C.Failure == Failure,
          D.Output == Output, D.Failure == Failure,
          E.Output == Output, E.Failure == Failure {
        Publishers.Merge5(self, b, c, d, e)
    }
}

extension Publishers {
    public struct Merge6<A: Publisher, B: Publisher, C: Publisher, D: Publisher, E: Publisher, F: Publisher>: Publisher
    where A.Output == B.Output, A.Failure == B.Failure,
          B.Output == C.Output, B.Failure == C.Failure,
          C.Output == D.Output, C.Failure == D.Failure,
          D.Output == E.Output, D.Failure == E.Failure,
          E.Output == F.Output, E.Failure == F.Failure {
        public typealias Output = A.Output
        public typealias Failure = A.Failure
        public let a: A
        public let b: B
        public let c: C
        public let d: D
        public let e: E
        public let f: F
        public init(_ a: A, _ b: B, _ c: C, _ d: D, _ e: E, _ f: F) { self.a = a; self.b = b; self.c = c; self.d = d; self.e = e; self.f = f }
        public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
            _merged([AnyPublisher(a), AnyPublisher(b), AnyPublisher(c), AnyPublisher(d), AnyPublisher(e), AnyPublisher(f)]).receive(subscriber: subscriber)
        }
    }
}

extension Publisher {
    public func merge<B: Publisher, C: Publisher, D: Publisher, E: Publisher, F: Publisher>(with b: B, _ c: C, _ d: D, _ e: E, _ f: F) -> Publishers.Merge6<Self, B, C, D, E, F>
    where B.Output == Output, B.Failure == Failure,
          C.Output == Output, C.Failure == Failure,
          D.Output == Output, D.Failure == Failure,
          E.Output == Output, E.Failure == Failure,
          F.Output == Output, F.Failure == Failure {
        Publishers.Merge6(self, b, c, d, e, f)
    }
}

extension Publishers {
    public struct Merge7<A: Publisher, B: Publisher, C: Publisher, D: Publisher, E: Publisher, F: Publisher, G: Publisher>: Publisher
    where A.Output == B.Output, A.Failure == B.Failure,
          B.Output == C.Output, B.Failure == C.Failure,
          C.Output == D.Output, C.Failure == D.Failure,
          D.Output == E.Output, D.Failure == E.Failure,
          E.Output == F.Output, E.Failure == F.Failure,
          F.Output == G.Output, F.Failure == G.Failure {
        public typealias Output = A.Output
        public typealias Failure = A.Failure
        public let a: A
        public let b: B
        public let c: C
        public let d: D
        public let e: E
        public let f: F
        public let g: G
        public init(_ a: A, _ b: B, _ c: C, _ d: D, _ e: E, _ f: F, _ g: G) { self.a = a; self.b = b; self.c = c; self.d = d; self.e = e; self.f = f; self.g = g }
        public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
            _merged([AnyPublisher(a), AnyPublisher(b), AnyPublisher(c), AnyPublisher(d), AnyPublisher(e), AnyPublisher(f), AnyPublisher(g)]).receive(subscriber: subscriber)
        }
    }
}

extension Publisher {
    public func merge<B: Publisher, C: Publisher, D: Publisher, E: Publisher, F: Publisher, G: Publisher>(with b: B, _ c: C, _ d: D, _ e: E, _ f: F, _ g: G) -> Publishers.Merge7<Self, B, C, D, E, F, G>
    where B.Output == Output, B.Failure == Failure,
          C.Output == Output, C.Failure == Failure,
          D.Output == Output, D.Failure == Failure,
          E.Output == Output, E.Failure == Failure,
          F.Output == Output, F.Failure == Failure,
          G.Output == Output, G.Failure == Failure {
        Publishers.Merge7(self, b, c, d, e, f, g)
    }
}

extension Publishers {
    public struct Merge8<A: Publisher, B: Publisher, C: Publisher, D: Publisher, E: Publisher, F: Publisher, G: Publisher, H: Publisher>: Publisher
    where A.Output == B.Output, A.Failure == B.Failure,
          B.Output == C.Output, B.Failure == C.Failure,
          C.Output == D.Output, C.Failure == D.Failure,
          D.Output == E.Output, D.Failure == E.Failure,
          E.Output == F.Output, E.Failure == F.Failure,
          F.Output == G.Output, F.Failure == G.Failure,
          G.Output == H.Output, G.Failure == H.Failure {
        public typealias Output = A.Output
        public typealias Failure = A.Failure
        public let a: A
        public let b: B
        public let c: C
        public let d: D
        public let e: E
        public let f: F
        public let g: G
        public let h: H
        public init(_ a: A, _ b: B, _ c: C, _ d: D, _ e: E, _ f: F, _ g: G, _ h: H) { self.a = a; self.b = b; self.c = c; self.d = d; self.e = e; self.f = f; self.g = g; self.h = h }
        public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
            _merged([AnyPublisher(a), AnyPublisher(b), AnyPublisher(c), AnyPublisher(d), AnyPublisher(e), AnyPublisher(f), AnyPublisher(g), AnyPublisher(h)]).receive(subscriber: subscriber)
        }
    }
}

extension Publisher {
    public func merge<B: Publisher, C: Publisher, D: Publisher, E: Publisher, F: Publisher, G: Publisher, H: Publisher>(with b: B, _ c: C, _ d: D, _ e: E, _ f: F, _ g: G, _ h: H) -> Publishers.Merge8<Self, B, C, D, E, F, G, H>
    where B.Output == Output, B.Failure == Failure,
          C.Output == Output, C.Failure == Failure,
          D.Output == Output, D.Failure == Failure,
          E.Output == Output, E.Failure == Failure,
          F.Output == Output, F.Failure == Failure,
          G.Output == Output, G.Failure == Failure,
          H.Output == Output, H.Failure == Failure {
        Publishers.Merge8(self, b, c, d, e, f, g, h)
    }
}
