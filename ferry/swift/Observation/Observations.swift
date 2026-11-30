// SPDX-License-Identifier: GPL-3.0-or-later
//
// Observations (freemac 1.287, CotEditor): the values of a closure over
// @Observable objects as an async sequence, new in Swift 6.2. The first value
// comes at once; each later one comes after a property the closure read has
// changed, read again on the closure's own actor. Written for Ferry from
// Swift's documentation of Observations (SE-0475), and compiled into Swift's
// own Observation library (build-runtime.sh), whose access tracking it uses.

import _Concurrency

@available(SwiftStdlib 6.2, *)
public struct Observations<Element: Sendable, Failure: Error>: AsyncSequence, Sendable {
    let _emit: @isolated(any) @Sendable () throws(Failure) -> Element

    public init(@_inheritActorContext _ emit: @escaping @isolated(any) @Sendable () throws(Failure) -> Element) {
        _emit = emit
    }

    public struct Iterator: AsyncIteratorProtocol {
        let _emit: @isolated(any) @Sendable () throws(Failure) -> Element
        let _state = _FerryObservationsState()
        var _started = false

        public mutating func next(isolation iterationIsolation: isolated (any Actor)? = #isolation) async throws(Failure)
            -> Element? {
            if _started {
                await _state.waitForChange()
            }
            _started = true
            if Task.isCancelled { return nil }
            let (value, list) = try await _ferryTrack(_emit.isolation, _emit)
            if let list {
                let state = _state
                let tracking = ObservationTracking(list)
                ObservationTracking._installTracking(tracking, willSet: nil, didSet: { t in
                    t.cancel()
                    state.changed()
                })
            }
            return value
        }

        public mutating func next() async throws(Failure) -> Element? {
            try await next(isolation: nil)
        }
    }

    public func makeAsyncIterator() -> Iterator {
        Iterator(_emit: _emit)
    }
}

/// Runs the closure on its own actor, with property reads tracked as
/// withObservationTracking tracks them. Already on the closure's actor, its
/// call doesn't suspend, so the reads happen on this thread.
@available(SwiftStdlib 6.2, *)
private func _ferryTrack<Element, Failure: Error>(
    _ actor: isolated (any Actor)?, _ emit: @isolated(any) @Sendable () throws(Failure) -> Element
) async throws(Failure) -> (Element, ObservationTracking._AccessList?) {
    let list = UnsafeMutablePointer<ObservationTracking._AccessList?>.allocate(capacity: 1)
    list.initialize(to: nil)
    defer {
        list.deinitialize(count: 1)
        list.deallocate()
    }
    let previous = _ThreadLocal.value
    _ThreadLocal.value = UnsafeMutableRawPointer(list)
    let value: Element
    do {
        value = try await emit()
    } catch {
        _ThreadLocal.value = previous
        throw error
    }
    _ThreadLocal.value = previous
    return (value, list.pointee)
}

/// Whether a change came since the last value, and who waits for one.
@available(SwiftStdlib 6.2, *)
final class _FerryObservationsState: @unchecked Sendable {
    private let _lock = _ManagedCriticalState(Pending())

    struct Pending {
        var dirty = false
        var waiter: UnsafeContinuation<Void, Never>?
    }

    func changed() {
        let w: UnsafeContinuation<Void, Never>? = _lock.withCriticalRegion {
            if let w = $0.waiter {
                $0.waiter = nil
                return w
            }
            $0.dirty = true
            return nil
        }
        w?.resume()
    }

    func waitForChange() async {
        await withTaskCancellationHandler {
            await withUnsafeContinuation { (k: UnsafeContinuation<Void, Never>) in
                let now: Bool = _lock.withCriticalRegion {
                    if $0.dirty {
                        $0.dirty = false
                        return true
                    }
                    $0.waiter = k
                    return false
                }
                if now { k.resume() }
            }
        } onCancel: {
            self.changed()
        }
    }
}
