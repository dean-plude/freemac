// SPDX-License-Identifier: GPL-3.0-or-later
//
// Bytes and lines as async sequences (freemac 1.281): FileHandle.bytes,
// which reads a file or pipe without blocking the task, and .lines on any
// async sequence of bytes, as a Mac's Foundation has them since macOS 12.
// CodeEdit reads git's and the shell's output this way.
import Dispatch

extension FileHandle {
    /// A file handle's bytes, read as they come.
    public struct AsyncBytes: AsyncSequence {
        public typealias Element = UInt8
        let handle: FileHandle

        public struct Iterator: AsyncIteratorProtocol {
            let handle: FileHandle
            var buffer: [UInt8] = []
            var index = 0
            var finished = false

            public mutating func next() async throws -> UInt8? {
                if index < buffer.count { index += 1; return buffer[index - 1] }
                if finished { return nil }
                let handle = self.handle
                // a read blocks until there is something, so it runs on a
                // queue of its own, not on the task's thread
                let chunk: Data = await withCheckedContinuation { done in
                    DispatchQueue.global(qos: .utility).async { done.resume(returning: handle.availableData) }
                }
                if chunk.isEmpty { finished = true; return nil }
                buffer = Array(chunk)
                index = 1
                return buffer[0]
            }
        }

        public func makeAsyncIterator() -> Iterator { Iterator(handle: handle) }
    }

    /// The handle's bytes as an async sequence.
    public var bytes: AsyncBytes { AsyncBytes(handle: self) }
}

/// The lines of an async sequence of UTF-8 bytes, each without its line
/// ending (a newline, a carriage return, both, or Unicode's line and
/// paragraph separators).
public struct AsyncLineSequence<Base>: AsyncSequence where Base: AsyncSequence, Base.Element == UInt8 {
    public typealias Element = String
    let base: Base

    public struct AsyncIterator: AsyncIteratorProtocol {
        public typealias Element = String
        var byteSource: Base.AsyncIterator
        var pending: UInt8? = nil
        var done = false

        public mutating func next() async throws -> String? {
            if done { return nil }
            var line: [UInt8] = []
            while true {
                let byte: UInt8?
                if let p = pending { byte = p; pending = nil } else { byte = try await byteSource.next() }
                guard let b = byte else {
                    done = true
                    return line.isEmpty ? nil : String(decoding: line, as: UTF8.self)
                }
                switch b {
                case 0x0A:
                    return String(decoding: line, as: UTF8.self)
                case 0x0D:
                    // \r\n is one ending
                    if let n = try await byteSource.next(), n != 0x0A { pending = n }
                    return String(decoding: line, as: UTF8.self)
                default:
                    line.append(b)
                    // U+2028 and U+2029 (E2 80 A8, E2 80 A9) end a line too
                    if line.count >= 3, line[line.count - 3] == 0xE2, line[line.count - 2] == 0x80,
                       line[line.count - 1] == 0xA8 || line[line.count - 1] == 0xA9 {
                        line.removeLast(3)
                        return String(decoding: line, as: UTF8.self)
                    }
                }
            }
        }
    }

    public func makeAsyncIterator() -> AsyncIterator { AsyncIterator(byteSource: base.makeAsyncIterator()) }
}

extension AsyncSequence where Self.Element == UInt8 {
    /// The sequence's bytes read as UTF-8 lines.
    public var lines: AsyncLineSequence<Self> { AsyncLineSequence(base: self) }
}
