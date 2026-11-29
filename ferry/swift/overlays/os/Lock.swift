// SPDX-License-Identifier: GPL-3.0-or-later
//
// OSAllocatedUnfairLock (macOS 13): a value guarded by an os_unfair_lock,
// both kept in one allocation so the lock never moves (freemac 1.278,
// NetNewsWire). Written for Ferry from Apple's documentation of the os
// module: the lock and its state live in a ManagedBuffer, whose header is
// the state and whose one element is the lock.

@frozen
public struct OSAllocatedUnfairLock<State>: @unchecked Sendable {
    @usableFromInline
    internal let __lock: ManagedBuffer<State, os_unfair_lock_s>

    /// Who owns the lock, for precondition(_:).
    @frozen
    public enum Ownership: Hashable, Sendable {
        case owner
        case notOwner
    }

    public init(uncheckedState initialState: State) {
        __lock = ManagedBuffer<State, os_unfair_lock_s>.create(minimumCapacity: 1) { _ in initialState }
        __lock.withUnsafeMutablePointerToElements { $0.initialize(to: os_unfair_lock_s()) }
    }

    public init(initialState: State) where State: Sendable {
        self.init(uncheckedState: initialState)
    }

    public func withLockUnchecked<R>(_ body: (inout State) throws -> R) rethrows -> R {
        try __lock.withUnsafeMutablePointers { state, lock in
            os_unfair_lock_lock(lock)
            defer { os_unfair_lock_unlock(lock) }
            return try body(&state.pointee)
        }
    }

    public func withLock<R: Sendable>(_ body: @Sendable (inout State) throws -> R) rethrows -> R {
        try withLockUnchecked(body)
    }

    public func withLockIfAvailableUnchecked<R>(_ body: (inout State) throws -> R) rethrows -> R? {
        try __lock.withUnsafeMutablePointers { state, lock in
            guard os_unfair_lock_trylock(lock) else { return nil }
            defer { os_unfair_lock_unlock(lock) }
            return try body(&state.pointee)
        }
    }

    public func withLockIfAvailable<R: Sendable>(_ body: @Sendable (inout State) throws -> R) rethrows -> R? {
        try withLockIfAvailableUnchecked(body)
    }

    public func precondition(_ condition: Ownership) {
        __lock.withUnsafeMutablePointerToElements { lock in
            switch condition {
            case .owner: os_unfair_lock_assert_owner(lock)
            case .notOwner: os_unfair_lock_assert_not_owner(lock)
            }
        }
    }
}

extension OSAllocatedUnfairLock where State == () {
    public init() { self.init(uncheckedState: ()) }

    public func lock() { __lock.withUnsafeMutablePointerToElements { os_unfair_lock_lock($0) } }
    public func unlock() { __lock.withUnsafeMutablePointerToElements { os_unfair_lock_unlock($0) } }
    public func lockIfAvailable() -> Bool {
        __lock.withUnsafeMutablePointerToElements { os_unfair_lock_trylock($0) }
    }

    public func withLockUnchecked<R>(_ body: () throws -> R) rethrows -> R {
        try withLockUnchecked { (_: inout ()) in try body() }
    }

    public func withLock<R: Sendable>(_ body: @Sendable () throws -> R) rethrows -> R {
        try withLockUnchecked { (_: inout ()) in try body() }
    }
}
