// A verse cut into its lines, and its lines into words that can be hidden and
// everything between them (spaces and punctuation), which never is. The site's
// own way of it (web/src/ui/mine/words.ts), held to it on every verse.

import Foundation

struct ByHeart: Equatable, Sendable {
    struct Piece: Equatable, Sendable {
        let text: String
        /// Which word of the verse this is, or nil for what lies between words.
        let word: Int?
    }

    struct Line: Equatable, Sendable {
        let pieces: [Piece]
        let isIndented: Bool
        /// A psalm's title: shown, and never hidden.
        let isTitle: Bool
    }

    /// One verse of it, with the number that stands before it. A verse by itself has none.
    struct Part: Equatable, Sendable {
        let number: Int?
        let lines: Range<Int>, words: Range<Int>
    }

    let lines: [Line]
    /// How many words can be hidden.
    let words: Int
    let parts: [Part]

    /// A word with the marks inside it: "Lord’s", "burnt-offering", "144,000".
    private static let word = try! NSRegularExpression(pattern: "[\\p{L}\\p{N}\\p{M}]+(?:[’'-][\\p{L}\\p{N}\\p{M}]+|,[0-9]+)*")

    init(_ text: String, _ poetry: [PoetryLine]) {
        var count = 0
        let set = poetry.isEmpty ? [SetLine(kind: .line, gap: false, text: text)] : setLines(text, poetry)
        lines = set.map { l in
            var s = l.text[...]
            while s.last?.isWhitespace == true { s.removeLast() }
            let line = String(s) as NSString
            var pieces: [Piece] = [], end = 0
            func between(_ to: Int) {
                if to > end { pieces.append(Piece(text: line.substring(with: NSRange(location: end, length: to - end)), word: nil)) }
            }
            if l.kind != .title {
                for m in Self.word.matches(in: line as String, range: NSRange(location: 0, length: line.length)) {
                    between(m.range.location)
                    pieces.append(Piece(text: line.substring(with: m.range), word: count))
                    count += 1
                    end = m.range.upperBound
                }
            }
            between(line.length)
            return Line(pieces: pieces, isIndented: l.kind == .indent || l.kind == .refrain, isTitle: l.kind == .title)
        }
        words = count
        parts = [Part(number: nil, lines: 0..<lines.count, words: 0..<count)]
    }

    /// Several verses as one, each with its number: their words are counted on from verse to
    /// verse. One that the text leaves out has nothing to learn.
    init(_ verses: [(number: Int, cut: ByHeart)]) {
        var lines: [Line] = [], parts: [Part] = [], count = 0
        for (number, cut) in verses where cut.words > 0 {
            let from = lines.count, first = count
            lines += cut.lines.map { l in Line(pieces: l.pieces.map { p in Piece(text: p.text, word: p.word.map { $0 + first }) }, isIndented: l.isIndented, isTitle: l.isTitle) }
            count += cut.words
            parts.append(Part(number: number, lines: from..<lines.count, words: first..<count))
        }
        self.lines = lines
        self.parts = parts
        words = count
    }

    /// The words each round hides. Of a passage, every verse gives the same share in every
    /// round, in the order it would have by itself. `verse`: the first one.
    func hiding(verse: Int) -> [Set<Int>] {
        guard let first = parts.first?.number else {
            let order = Self.hidingOrder(words, verse: verse)
            return Self.rounds(words).map { Set(order.prefix($0)) }
        }
        let orders = parts.map { p in Self.hidingOrder(p.words.count, verse: verse + (p.number ?? first) - first).map { $0 + p.words.lowerBound } }
        return Self.shares.map { share in Set(orders.flatMap { $0.prefix(Int((Double($0.count) * share).rounded(.up))) }) }
    }

    private static let shares = [0, 0.2, 0.5, 0.8, 1]

    /// How many words each round hides: a few, half, most, then all. A short verse has fewer rounds.
    static func rounds(_ words: Int) -> [Int] {
        var out: [Int] = []
        for n in [0] + shares[1...3].map({ Int((Double(words) * $0).rounded(.up)) }) + [words] where !out.contains(n) { out.append(n) }
        return out
    }

    /// The order the verse's words are hidden in: scattered, and the same each time, so
    /// that every round keeps the last one's blanks and adds to them.
    static func hidingOrder(_ words: Int, verse: Int) -> [Int] {
        func mix(_ i: Int) -> UInt32 {
            var h = (UInt32(i + 1) &* 0x9e37_79b1) ^ (UInt32(verse + 1) &* 0x85eb_ca6b)
            h = (h ^ (h >> 15)) &* 0xc2b2_ae35
            return h ^ (h >> 13)
        }
        return (0..<words).map { ($0, mix($0)) }.sorted { ($0.1, $0.0) < ($1.1, $1.0) }.map(\.0)
    }
}
