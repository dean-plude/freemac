// SPDX-License-Identifier: GPL-3.0-or-later
//
// Swift's regular expressions (freemac 1.281): Regex from a literal and
// from a string, matching, captures, replacing and splitting, and the
// RegexBuilder DSL, as CodeEdit's find and its language detection use
// them. They are Swift's own _StringProcessing and RegexBuilder libraries,
// built for the Mac by swift/build-runtime.sh.
import RegexBuilder

let line = "let version = 1.281 // freemac"

// a literal (#/…/#, which needs no compiler flag in Swift 5 mode), with
// named captures
if let m = line.firstMatch(of: #/(?<major>\d+)\.(?<minor>\d+)/#) {
    print("literal: major \(m.major), minor \(m.minor)")
}

// a regex made at run time, as a find field's text is
let typed = try Regex("free[a-z]+")
print("from a string: \(line.contains(typed)), \(line.firstMatch(of: typed).map { String(line[$0.range]) } ?? "none")")

// every match, replacing and splitting
let words = "one two  three"
print("words: \(words.matches(of: #/\w+/#).map { String($0.output) })")
print("replaced: \(words.replacing(#/\s+/#, with: "-"))")
print("split: \(words.split(separator: #/\s+/#))")
print("whole match: \("2026-11-30".wholeMatch(of: #/\d{4}-\d{2}-\d{2}/#) != nil), case-insensitive: \("FERRY".contains(#/ferry/#.ignoresCase()))")

// RegexBuilder
let key = Reference(Substring.self)
let value = Reference(Int.self)
let setting = Regex {
    Capture(as: key) { OneOrMore(.word) }
    ZeroOrMore(.whitespace)
    "="
    ZeroOrMore(.whitespace)
    TryCapture(as: value) { OneOrMore(.digit) } transform: { Int($0) }
    Optionally { ";" }
}
if let m = "tabWidth = 4;".firstMatch(of: setting) {
    print("builder: \(m[key]) is \(m[value] + 0)")
}
let choice = Regex { ChoiceOf { "swift"; "python"; "rust" } }
print("choice: \("main.rust".firstMatch(of: choice).map { String($0.output) } ?? "none")")
