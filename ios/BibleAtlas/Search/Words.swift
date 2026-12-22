// Words as search sees them, and a compact table of them.
//
// Normalization must match web/src/data/search.ts and
// crates/atlas-cli/src/english.rs exactly: lowercase, a possessive "'s"
// dropped, other apostrophes dropped. It works on UTF-8 bytes because three
// whole Bibles go through it when search is first opened.

import Foundation

enum Words {
    private enum Class { static let gap: UInt8 = 0, letter: UInt8 = 1, apostrophe: UInt8 = 2, other: UInt8 = 3, stop: UInt8 = 4 }

    /// What each byte is. `stop` is punctuation that a number never runs across.
    private static let classes: [UInt8] = (0..<256).map { b in
        switch UInt8(b) {
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"): Class.letter
        case UInt8(ascii: "'"): Class.apostrophe
        case 128...: Class.other
        default: ",;:.!?()".utf8.contains(UInt8(b)) ? Class.stop : Class.gap
        }
    }

    private static func isWordScalar(_ s: Unicode.Scalar) -> Bool {
        switch s.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber, .letterNumber, .otherNumber: true
        default: false
        }
    }

    /// Calls `body` with each word of `text`, normalized: its bytes, where it
    /// stands in `text`, and whether punctuation came between it and the word before.
    @inline(__always)
    static func each(in text: UnsafeBufferPointer<UInt8>, _ body: (_ word: UnsafeBufferPointer<UInt8>, _ from: Int, _ to: Int, _ afterStop: Bool) -> Void) {
        let n = text.count
        // Lowercase can be longer than what was written, never over three times.
        withUnsafeTemporaryAllocation(of: UInt8.self, capacity: n * 3 + 8) { out in
            classes.withUnsafeBufferPointer { classes in
                var i = 0
                var stop = false
                while i < n {
                    let from = i
                    var len = 0
                    var apostrophes = false
                    scan: while i < n {
                        let c = text[i]
                        switch classes[Int(c)] {
                        case Class.letter:
                            out[len] = c >= 65 && c <= 90 ? c | 32 : c
                            len += 1
                            i += 1
                        case Class.apostrophe:
                            out[len] = 39
                            len += 1
                            i += 1
                            apostrophes = true
                        case Class.other:
                            let (s, size) = scalar(text, i)
                            if s == "\u{2019}" {
                                out[len] = 39
                                len += 1
                                apostrophes = true
                            } else if isWordScalar(s) {
                                for b in s.properties.lowercaseMapping.utf8 {
                                    out[len] = b
                                    len += 1
                                }
                            } else {
                                if i == from { i += size }
                                break scan
                            }
                            i += size
                        default:
                            if i == from {
                                if classes[Int(c)] == Class.stop { stop = true }
                                i += 1
                            }
                            break scan
                        }
                    }
                    guard len > 0 else { continue }
                    var start = 0
                    if apostrophes {
                        while start < len, out[start] == 39 { start += 1 }
                        while len > start, out[len - 1] == 39 { len -= 1 }
                        if len - start >= 2, out[len - 1] == UInt8(ascii: "s"), out[len - 2] == 39 { len -= 2 }
                        var kept = start
                        for k in start..<len where out[k] != 39 {
                            out[kept] = out[k]
                            kept += 1
                        }
                        len = kept
                    }
                    guard len > start else { continue }
                    body(UnsafeBufferPointer(rebasing: out[start..<len]), from, i, stop)
                    stop = false
                }
            }
        }
    }

    @inline(never)
    private static func scalar(_ t: UnsafeBufferPointer<UInt8>, _ i: Int) -> (Unicode.Scalar, Int) {
        let size = t[i] >= 0xF0 ? 4 : t[i] >= 0xE0 ? 3 : 2
        return (String(decoding: t[i..<min(t.count, i + size)], as: UTF8.self).unicodeScalars.first!, size)
    }

    /// The words of `text`, normalized, and which of them come right after punctuation.
    static func list(_ text: String) -> (words: [String], breaks: [Bool]) {
        var words: [String] = [], breaks: [Bool] = []
        var text = text
        text.withUTF8 {
            each(in: $0) { w, _, _, stop in
                words.append(String(decoding: w, as: UTF8.self))
                breaks.append(stop)
            }
        }
        return (words, breaks)
    }
}

/// Every word once, each with a number. Words are kept as one run of bytes with
/// an open-addressed table over them.
struct Lexicon: Sendable {
    private var bytes: [UInt8] = []
    private var ends: [Int32] = [0]
    private var hashes: [UInt64] = []
    private var table: [Int32]

    var count: Int { hashes.count }

    init(capacity: Int) {
        var size = 1024
        while size < capacity * 2 { size *= 2 }
        table = [Int32](repeating: -1, count: size)
        ends.reserveCapacity(capacity + 1)
        hashes.reserveCapacity(capacity)
        bytes.reserveCapacity(capacity * 8)
    }

    // A running product, so the hash of two words joined comes from their own two.
    private static let step: UInt64 = 0x100_0000_01B3
    @inline(__always) private static func hash(_ w: UnsafeBufferPointer<UInt8>) -> UInt64 {
        var h: UInt64 = 0
        for b in w { h = h &* step &+ UInt64(b) &+ 1 }
        return h
    }
    @inline(__always) private func slot(_ h: UInt64) -> Int {
        Int(truncatingIfNeeded: (h &* 0x9E37_79B9_7F4A_7C15) >> 32) & (table.count - 1)
    }

    func length(_ id: Int) -> Int { Int(ends[id + 1] - ends[id]) }

    func word(_ id: Int) -> String { String(decoding: bytes[Int(ends[id])..<Int(ends[id + 1])], as: UTF8.self) }

    /// The bytes of a word, from its place in the table.
    func withBytes<R>(_ body: (_ bytes: UnsafeBufferPointer<UInt8>, _ ends: UnsafeBufferPointer<Int32>) -> R) -> R {
        bytes.withUnsafeBufferPointer { b in ends.withUnsafeBufferPointer { body(b, $0) } }
    }

    private func find(_ w: UnsafeBufferPointer<UInt8>, _ h: UInt64) -> Int? {
        var s = slot(h)
        while table[s] >= 0 {
            let id = Int(table[s])
            if hashes[id] == h, length(id) == w.count {
                let from = Int(ends[id])
                var k = 0
                while k < w.count, bytes[from + k] == w[k] { k += 1 }
                if k == w.count { return id }
            }
            s = (s + 1) & (table.count - 1)
        }
        return nil
    }

    func find(_ w: UnsafeBufferPointer<UInt8>) -> Int? { find(w, Self.hash(w)) }

    func find(_ w: String) -> Int? {
        var w = w
        return w.withUTF8 { find($0) }
    }

    /// The word that `a` and `b` make when written as one, if there is one.
    func findJoined(_ a: Int, _ b: Int) -> Int? {
        var h = hashes[a]
        for k in Int(ends[b])..<Int(ends[b + 1]) { h = h &* Self.step &+ UInt64(bytes[k]) &+ 1 }
        var s = slot(h)
        while table[s] >= 0 {
            let id = Int(table[s])
            if hashes[id] == h, length(id) == length(a) + length(b) {
                let from = Int(ends[id])
                if bytes[from..<from + length(a)] == bytes[Int(ends[a])..<Int(ends[a + 1])],
                   bytes[from + length(a)..<Int(ends[id + 1])] == bytes[Int(ends[b])..<Int(ends[b + 1])] { return id }
            }
            s = (s + 1) & (table.count - 1)
        }
        return nil
    }

    /// The word's number, giving it one if it is new.
    mutating func add(_ w: UnsafeBufferPointer<UInt8>) -> Int {
        let h = Self.hash(w)
        if let id = find(w, h) { return id }
        let id = count
        bytes.append(contentsOf: w)
        ends.append(Int32(bytes.count))
        hashes.append(h)
        if count * 2 > table.count {
            table = [Int32](repeating: -1, count: table.count * 2)
            for i in 0..<count { place(i) }
        } else {
            place(id)
        }
        return id
    }

    mutating func add(_ w: String) -> Int {
        var w = w
        return w.withUTF8 { add($0) }
    }

    private mutating func place(_ id: Int) {
        var s = slot(hashes[id])
        while table[s] >= 0 { s = (s + 1) & (table.count - 1) }
        table[s] = Int32(id)
    }
}
