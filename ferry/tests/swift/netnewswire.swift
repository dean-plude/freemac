// What NetNewsWire asks of Swift's Mac overlays and CryptoKit (freemac
// 1.278): CryptoKit's hash functions, PropertyListEncoder and Decoder, a
// Scanner, OSAllocatedUnfairLock, a file's dispatch source, enumerating a
// string's words, ranges in a Substring, and a Set from an NSArray handed
// where an NSSet was declared, each called as an app built on a Mac calls it.
import Foundation
import CryptoKit
import os

func hex<D: Sequence>(_ d: D) -> String where D.Element == UInt8 {
    d.map { String(format: "%02x", $0) }.joined()
}
let abc = Data("abc".utf8)
print("md5 abc: \(hex(Insecure.MD5.hash(data: abc)))")
print("sha1 abc: \(hex(Insecure.SHA1.hash(data: abc)))")
print("sha256 abc: \(hex(SHA256.hash(data: abc)))")
print("sha384 abc: \(hex(SHA384.hash(data: abc)).prefix(16))…")
print("sha512 abc: \(hex(SHA512.hash(data: abc)).prefix(16))…")
var md5 = Insecure.MD5()
md5.update(data: Data("a".utf8))
md5.update(data: Data("bc".utf8))
let piecewise = md5.finalize()
print("md5 in pieces: \(piecewise == Insecure.MD5.hash(data: abc)), \(Insecure.MD5Digest.byteCount) bytes")
print("described: \(SHA256.hash(data: abc).description.prefix(24))")
let digestBytes = piecewise.withUnsafeBytes { Data($0) }
print("as bytes: \(digestBytes.count)")

struct Settings: Codable, Equatable {
    var name: String
    var count: Int
    var tags: [String]
}
let settings = Settings(name: "Feeds", count: 3, tags: ["a", "b"])
let encoder = PropertyListEncoder()
encoder.outputFormat = .binary
let plist = try! encoder.encode(settings)
let back = try! PropertyListDecoder().decode(Settings.self, from: plist)
print("property list round trip: \(back == settings), binary \(plist.starts(with: Array("bplist".utf8)))")

let scanner = Scanner(string: "width=42; height=7.5")
_ = scanner.scanUpToString("=")
_ = scanner.scanString("=")
let width = scanner.scanInt()
_ = scanner.scanUpToCharacters(from: .decimalDigits)
let height = scanner.scanDouble()
print("scanned: \(width ?? -1) \(height ?? -1), at end \(scanner.isAtEnd)")

let lock = OSAllocatedUnfairLock(initialState: 0)
for _ in 0..<5 { lock.withLock { $0 += 1 } }
print("locked count: \(lock.withLock { $0 })")

let path = NSTemporaryDirectory() + "/nnw-watch.txt"
FileManager.default.createFile(atPath: path, contents: Data("x".utf8))
let fd = open(path, O_EVTONLY)
let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete], queue: .main)
print("file source mask: \(source.mask.contains(.write)) \(source.mask.contains(.delete))")
source.cancel()
close(fd)

let text = "Ferry runs NetNewsWire today"
var words: [String] = []
text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .byWords) { word, _, _, _ in
    if let word { words.append(word) }
}
print("words: \(words)")

let line = "title: Hello, World"
let sub = line[line.index(line.startIndex, offsetBy: 7)...]
if let r = sub.range(of: "World") {
    let ns = NSRange(r, in: sub)
    print("in substring: \(sub[r]) at \(ns.location) length \(ns.length)")
    print("back to a range: \(Range(ns, in: sub).map { String(sub[$0]) } ?? "none")")
}

let array = NSArray(array: ["one", "two", "two"])
let set = unsafeBitCast(array, to: NSSet.self) as! Set<String>
print("set from an array: \(set.sorted())")
