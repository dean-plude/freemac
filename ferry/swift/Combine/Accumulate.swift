// SPDX-License-Identifier: GPL-3.0-or-later
//
// Running results, time limits and values read in a for-await loop
// (freemac 1.368, for Ghostty): scan, timeout and a publisher's values as
// an AsyncSequence, as Apple's Combine documentation describes them.
// Written for Ferry.

extension Publishers {
    /// Each value folded into a running result, which is passed on each time.
    public struct Scan<Upstream: Publisher, Output>: Publisher {
        public typealias Failure = Upstream.Failure
        public let upstream: Upstream
        public let initialResult: Output
        public let nextPartialResult: (Output, Upstream.Output) -> Output
        public init(upstream: Upstream, initialResult: Output, nextPartialResult: @escaping (Output, Upstream.Output) -> Output) {
            self.upstream = upstream
            self.initialResult = initialResult
            self.nextPartialResult = nextPartialResult
        }
        public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
            let running = _Box(initialResult), next = nextPartialResult
            upstream.subscribe(_Through<S, Upstream.Output, Failure>(downstream: subscriber, transform: { v in
                running.value = next(running.value, v)
                return running.value
            }))
        }
    }

    /// Finishes, or fails with an error of the caller's, when no value has
    /// come for a while.
    public struct Timeout<Upstream: Publisher, Context: Scheduler>: Publisher {
        public typealias Output = Upstream.Output
        public typealias Failure = Upstream.Failure
        public let upstream: Upstream
        public let interval: Context.SchedulerTimeType.Stride
        public let scheduler: Context
        public let options: Context.SchedulerOptions?
        public let customError: (() -> Upstream.Failure)?
        public init(upstream: Upstream, interval: Context.SchedulerTimeType.Stride, scheduler: Context,
                    options: Context.SchedulerOptions?, customError: (() -> Upstream.Failure)?) {
            self.upstream = upstream
            self.interval = interval
            self.scheduler = scheduler
            self.options = options
            self.customError = customError
        }
        public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
            let sch = scheduler, wait = interval, error = customError
            let state = _Box((generation: 0, over: false, upstream: Subscription?.none))
            func arm() {
                state.value.generation += 1
                let mine = state.value.generation
                sch.schedule(after: sch.now.advanced(by: wait)) {
                    guard !state.value.over, state.value.generation == mine else { return }
                    state.value.over = true
                    state.value.upstream?.cancel()
                    subscriber.receive(completion: error.map { .failure($0()) } ?? .finished)
                }
            }
            upstream.subscribe(AnySubscriber<Output, Failure>(
                receiveSubscription: { s in
                    state.value.upstream = s
                    subscriber.receive(subscription: s)
                    arm()
                },
                receiveValue: { v in
                    guard !state.value.over else { return .none }
                    arm()
                    return subscriber.receive(v)
                },
                receiveCompletion: { c in
                    guard !state.value.over else { return }
                    state.value.over = true
                    subscriber.receive(completion: c)
                }))
        }
    }
}

extension Publisher {
    public func scan<T>(_ initialResult: T, _ nextPartialResult: @escaping (T, Output) -> T) -> Publishers.Scan<Self, T> {
        Publishers.Scan(upstream: self, initialResult: initialResult, nextPartialResult: nextPartialResult)
    }
    public func timeout<S: Scheduler>(_ interval: S.SchedulerTimeType.Stride, scheduler: S, options: S.SchedulerOptions? = nil,
                                      customError: (() -> Failure)? = nil) -> Publishers.Timeout<Self, S> {
        Publishers.Timeout(upstream: self, interval: interval, scheduler: scheduler, options: options, customError: customError)
    }
}

/// A publisher's values, read one at a time with `for await`.
public struct AsyncPublisher<P: Publisher>: AsyncSequence where P.Failure == Never {
    public typealias Element = P.Output
    let publisher: P
    public init(_ publisher: P) { self.publisher = publisher }

    public struct Iterator: AsyncIteratorProtocol {
        let inbox: _Inbox<P.Output>
        public mutating func next() async -> P.Output? { await inbox.next() }
    }
    public func makeAsyncIterator() -> Iterator {
        let inbox = _Inbox<P.Output>()
        publisher.subscribe(AnySubscriber<P.Output, Never>(
            receiveSubscription: { s in inbox.subscription = s; s.request(.unlimited) },
            receiveValue: { inbox.put($0); return .none },
            receiveCompletion: { _ in inbox.finish() }))
        return Iterator(inbox: inbox)
    }
}

extension Publisher where Failure == Never {
    public var values: AsyncPublisher<Self> { AsyncPublisher(self) }
}

/// Values waiting to be read, and a reader waiting for one.
final class _Inbox<T>: @unchecked Sendable {
    private let lock = _Lock()
    private func sync<R>(_ f: () -> R) -> R { lock.lock(); defer { lock.unlock() }; return f() }
    private var queued: [T] = []
    private var finished = false
    private var waiting: CheckedContinuation<T?, Never>?
    var subscription: Subscription?

    func put(_ v: T) {
        let reader: CheckedContinuation<T?, Never>? = sync {
            if let w = waiting { waiting = nil; return w }
            queued.append(v)
            return nil
        }
        reader?.resume(returning: v)
    }
    func finish() {
        let reader: CheckedContinuation<T?, Never>? = sync {
            finished = true
            defer { waiting = nil }
            return waiting
        }
        reader?.resume(returning: nil)
    }
    func next() async -> T? {
        await withCheckedContinuation { (c: CheckedContinuation<T?, Never>) in
            let now: T?? = sync {
                if !queued.isEmpty { return .some(queued.removeFirst()) }
                if finished { return .some(nil) }
                waiting = c
                return nil
            }
            if let now { c.resume(returning: now) }
        }
    }
    deinit { subscription?.cancel() }
}
