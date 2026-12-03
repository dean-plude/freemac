// SPDX-License-Identifier: GPL-3.0-or-later
// What UTM uses to start a virtual machine (freemac 1.310): a Swift error's
// own message, the QEMU resource cache's folder walk (relative URLs, folders
// after their contents) and copies that keep their dates, a file URL
// relative to a folder (the display socket), a file's id, and lseek's
// SEEK_DATA and SEEK_HOLE, which QEMU asks before it reads its firmware.
import Foundation

enum VMError: Error, LocalizedError {
    case missing, failed(String)
    var errorDescription: String? {
        switch self {
        case .missing: return "The virtual machine is missing."
        case .failed(let why): return "Could not start: \(why)"
        }
    }
}
print("error: \((VMError.missing as NSError).localizedDescription)")
print("error: \(VMError.failed("no firmware").localizedDescription)")

let fm = FileManager.default
let top = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true).appendingPathComponent("ferry-utm-vm-\(getpid())", isDirectory: true)
try? fm.removeItem(at: top)
let src = top.appendingPathComponent("qemu", isDirectory: true)
try! fm.createDirectory(at: src.appendingPathComponent("keymaps"), withIntermediateDirectories: true)
try! Data("firmware".utf8).write(to: src.appendingPathComponent("edk2.fd"))
try! Data("en-us".utf8).write(to: src.appendingPathComponent("keymaps/en-us"))
let old = Date(timeIntervalSince1970: 1_700_000_000)
try! fm.setAttributes([.modificationDate: old], ofItemAtPath: src.appendingPathComponent("edk2.fd").path)

let walk = fm.enumerator(at: src, includingPropertiesForKeys: nil,
                         options: [.producesRelativePathURLs, .includesDirectoriesPostOrder])!
var seen: [String] = []
for case let u as URL in walk {
    seen.append(u.relativePath + (walk.isEnumeratingDirectoryPostOrder ? " (after)" : ""))
}
print("walk: \(seen.sorted())")

let copy = top.appendingPathComponent("cache.fd")
try! fm.copyItem(at: src.appendingPathComponent("edk2.fd"), to: copy)
let date = try! copy.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
print("copy keeps its date: \(date == old)")
let id1 = try! copy.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
let id2 = try! URL(fileURLWithPath: copy.path).resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
print("file id stays the same: \(id1 != nil && id1!.isEqual(id2))")

let socket = URL(fileURLWithPath: "vm.spice", relativeTo: top)
print("relative: \(socket.relativePath) whole path ends right: \(socket.path == top.path + "/vm.spice")")

// a file whose first megabyte is a hole and whose second holds data
let sparse = top.appendingPathComponent("disk.img").path
let fd = open(sparse, O_RDWR | O_CREAT, 0o644)
ftruncate(fd, 2 << 20)
_ = pwrite(fd, "data", 4, 1 << 20)
let data = lseek(fd, 0, 4 /* the Mac's SEEK_DATA */)
let hole = lseek(fd, 1 << 20, 3 /* the Mac's SEEK_HOLE */)
print("data starts at 1 MB or 0: \(data == 1 << 20 || data == 0); a hole after it: \(hole > 1 << 20)")
close(fd)
try? fm.removeItem(at: top)
