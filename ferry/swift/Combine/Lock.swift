// SPDX-License-Identifier: GPL-3.0-or-later
//
// The locks Combine's subjects and operators hold (freemac 1.280). On a Mac
// Combine sits below Foundation and Dispatch, which extend it, so it locks
// with pthreads rather than NSLock. Written for Ferry.

import Darwin

/// A lock taken once at a time.
final class _Lock {
    private let m: UnsafeMutablePointer<pthread_mutex_t>
    init() {
        m = .allocate(capacity: 1)
        pthread_mutex_init(m, nil)
    }
    deinit {
        pthread_mutex_destroy(m)
        m.deallocate()
    }
    func lock() { pthread_mutex_lock(m) }
    func unlock() { pthread_mutex_unlock(m) }
}

/// A lock the thread holding it may take again.
final class _RecursiveLock {
    private let m: UnsafeMutablePointer<pthread_mutex_t>
    init() {
        m = .allocate(capacity: 1)
        var a = pthread_mutexattr_t()
        pthread_mutexattr_init(&a)
        pthread_mutexattr_settype(&a, PTHREAD_MUTEX_RECURSIVE)
        pthread_mutex_init(m, &a)
        pthread_mutexattr_destroy(&a)
    }
    deinit {
        pthread_mutex_destroy(m)
        m.deallocate()
    }
    func lock() { pthread_mutex_lock(m) }
    func unlock() { pthread_mutex_unlock(m) }
}
