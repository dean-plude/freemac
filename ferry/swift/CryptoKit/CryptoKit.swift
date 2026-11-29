// SPDX-License-Identifier: GPL-3.0-or-later
//
// CryptoKit's hash functions (freemac 1.278): SHA-256, SHA-384 and SHA-512,
// and the older MD5 and SHA-1 under Insecure, for apps built against a
// Mac's CryptoKit (NetNewsWire names its cached files by MD5). Written
// for Ferry from Apple's documentation of the HashFunction and Digest
// protocols; the hashing itself is CommonCrypto's, in libSystem
// (src/commoncrypto.c).

import Foundation
import CommonCrypto

/// The fixed-size value a hash function makes, read as its bytes.
public protocol Digest: Hashable, ContiguousBytes, CustomStringConvertible, Sequence where Element == UInt8 {
    /// How many bytes a digest of this kind holds.
    static var byteCount: Int { get }
}

/// A hash function that takes data a piece at a time.
public protocol HashFunction {
    associatedtype Digest: CryptoKit.Digest
    /// The size of the blocks the function works in, in bytes.
    static var blockByteCount: Int { get }
    init()
    mutating func update(bufferPointer: UnsafeRawBufferPointer)
    func finalize() -> Digest
}

extension HashFunction {
    /// The digest of all of the data at once.
    @inlinable
    public static func hash<D: DataProtocol>(data: D) -> Digest {
        var h = Self()
        h.update(data: data)
        return h.finalize()
    }

    /// Adds data to what has been hashed so far.
    @inlinable
    public mutating func update<D: DataProtocol>(data: D) {
        for region in data.regions {
            region.withUnsafeBytes { update(bufferPointer: $0) }
        }
    }
}

// ---- the digests: their bytes, compared, hashed and shown in hex ---------------

@usableFromInline
internal func _hex(_ bytes: [UInt8]) -> String {
    let digits: [Character] = Array("0123456789abcdef")
    var s = ""
    for b in bytes {
        s.append(digits[Int(b >> 4)])
        s.append(digits[Int(b & 15)])
    }
    return s
}

/// What the digests share, kept as their bytes.
public protocol _FerryDigest: CryptoKit.Digest {
    var _bytes: [UInt8] { get }
    static var _name: String { get }
}

extension _FerryDigest {
    public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
        try _bytes.withUnsafeBytes(body)
    }
    public func makeIterator() -> Array<UInt8>.Iterator { _bytes.makeIterator() }
    public var description: String { "\(Self._name) digest: \(_hex(_bytes))" }
}

public struct SHA256Digest: _FerryDigest {
    public let _bytes: [UInt8]
    public static var byteCount: Int { 32 }
    public static var _name: String { "SHA256" }
}

public struct SHA384Digest: _FerryDigest {
    public let _bytes: [UInt8]
    public static var byteCount: Int { 48 }
    public static var _name: String { "SHA384" }
}

public struct SHA512Digest: _FerryDigest {
    public let _bytes: [UInt8]
    public static var byteCount: Int { 64 }
    public static var _name: String { "SHA512" }
}

/// Hash functions kept for what still needs them, though no longer safe
/// against someone making two inputs with one digest.
public enum Insecure {
    public struct MD5Digest: _FerryDigest {
        public let _bytes: [UInt8]
        public static var byteCount: Int { 16 }
        public static var _name: String { "MD5" }
    }

    public struct SHA1Digest: _FerryDigest {
        public let _bytes: [UInt8]
        public static var byteCount: Int { 20 }
        public static var _name: String { "SHA1" }
    }

    public struct MD5: HashFunction {
        private var context = CC_MD5_CTX()
        public static var blockByteCount: Int { 64 }
        public static var byteCount: Int { 16 }
        public init() { CC_MD5_Init(&context) }
        public mutating func update(bufferPointer: UnsafeRawBufferPointer) {
            CC_MD5_Update(&context, bufferPointer.baseAddress, CC_LONG(bufferPointer.count))
        }
        public func finalize() -> MD5Digest {
            var c = context
            var out = [UInt8](repeating: 0, count: 16)
            CC_MD5_Final(&out, &c)
            return MD5Digest(_bytes: out)
        }
    }

    public struct SHA1: HashFunction {
        private var context = CC_SHA1_CTX()
        public static var blockByteCount: Int { 64 }
        public static var byteCount: Int { 20 }
        public init() { CC_SHA1_Init(&context) }
        public mutating func update(bufferPointer: UnsafeRawBufferPointer) {
            CC_SHA1_Update(&context, bufferPointer.baseAddress, CC_LONG(bufferPointer.count))
        }
        public func finalize() -> SHA1Digest {
            var c = context
            var out = [UInt8](repeating: 0, count: 20)
            CC_SHA1_Final(&out, &c)
            return SHA1Digest(_bytes: out)
        }
    }
}

public struct SHA256: HashFunction {
    private var context = CC_SHA256_CTX()
    public static var blockByteCount: Int { 64 }
    public static var byteCount: Int { 32 }
    public init() { CC_SHA256_Init(&context) }
    public mutating func update(bufferPointer: UnsafeRawBufferPointer) {
        CC_SHA256_Update(&context, bufferPointer.baseAddress, CC_LONG(bufferPointer.count))
    }
    public func finalize() -> SHA256Digest {
        var c = context
        var out = [UInt8](repeating: 0, count: 32)
        CC_SHA256_Final(&out, &c)
        return SHA256Digest(_bytes: out)
    }
}

public struct SHA384: HashFunction {
    private var context = CC_SHA512_CTX()
    public static var blockByteCount: Int { 128 }
    public static var byteCount: Int { 48 }
    public init() { CC_SHA384_Init(&context) }
    public mutating func update(bufferPointer: UnsafeRawBufferPointer) {
        CC_SHA384_Update(&context, bufferPointer.baseAddress, CC_LONG(bufferPointer.count))
    }
    public func finalize() -> SHA384Digest {
        var c = context
        var out = [UInt8](repeating: 0, count: 48)
        CC_SHA384_Final(&out, &c)
        return SHA384Digest(_bytes: out)
    }
}

public struct SHA512: HashFunction {
    private var context = CC_SHA512_CTX()
    public static var blockByteCount: Int { 128 }
    public static var byteCount: Int { 64 }
    public init() { CC_SHA512_Init(&context) }
    public mutating func update(bufferPointer: UnsafeRawBufferPointer) {
        CC_SHA512_Update(&context, bufferPointer.baseAddress, CC_LONG(bufferPointer.count))
    }
    public func finalize() -> SHA512Digest {
        var c = context
        var out = [UInt8](repeating: 0, count: 64)
        CC_SHA512_Final(&out, &c)
        return SHA512Digest(_bytes: out)
    }
}
