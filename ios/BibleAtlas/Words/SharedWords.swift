// The words two linked verses share. Within a testament, the same word in both.
// Between them, a Hebrew word that the Greek Old Testament (the Septuagint)
// sometimes translates with a Greek word of the other verse. Mirrors sharedRoots in
// web/src/ui/common.tsx, web/src/data/bridges.ts and web/src/ui/WhyLinked.tsx.

import Foundation

struct SharedWords: Sendable {
    /// A word in both, or a Hebrew word and the Greek one it is sometimes translated with.
    struct Pair: Sendable, Hashable {
        let one: Int
        let other: Int
        var isBridge: Bool { one != other }
        /// How each verse puts it, in the order the verses were asked for.
        var here: String = ""
        var there: String = ""
    }

    /// Rarest first.
    let pairs: [Pair]
    /// The two are of different testaments.
    let crosses: Bool

    /// Words used this often (and, the, LORD, son) say little about a link.
    static let common = 1500

    /// Strong's number without the source's letter for a part of it: "H1121G" is H1121.
    private static func number(_ key: String) -> Substring {
        let k = key.utf8
        if k.count > 5, (48...57).contains(k[k.index(k.startIndex, offsetBy: 5)]) { return key[...] }
        return key.prefix(5)
    }

    /// What the bridges need, made once: the Septuagint's words, and how often each number is used in all its senses.
    private struct Table: Sendable {
        let hebrew: [Int: Set<Int>]
        let uses: [Int]
    }
    nonisolated(unsafe) private static var made: Table?
    private static let lock = NSLock()

    private static func table(_ a: Atlas) throws -> Table {
        lock.lock()
        defer { lock.unlock() }
        if let made { return made }
        guard let f = try StudyPacks.words.json("lxx.json") as? [String: [Int]], let greek = f["greek"], let off = f["offsets"], let hebrew = f["hebrew"], off.count > greek.count else { throw AtlasError("lxx.json could not be read") }
        var sums: [Substring: Int] = [:]
        for (i, k) in a.lemmas.key.enumerated() { sums[number(k), default: 0] += a.lemmas.count[i] }
        let t = Table(
            hebrew: Dictionary(uniqueKeysWithValues: greek.enumerated().map { ($1, Set(hebrew[off[$0]..<off[$0 + 1]])) }),
            uses: a.lemmas.key.map { sums[number($0)] ?? 0 }
        )
        made = t
        return t
    }

    private static func roots(_ words: [OriginalWord]) -> [Int] {
        var seen = Set<Int>()
        return words.compactMap { $0.otherEditionsOnly ? nil : $0.root }.filter { seen.insert($0).inserted }
    }

    /// The first way a verse puts a word.
    private static func english(_ r: Int, _ words: [OriginalWord]) -> String {
        words.first { $0.root == r && !$0.otherEditionsOnly }.map { OriginalWords.plain($0.english) } ?? ""
    }

    static func of(_ x: Int, _ y: Int, most: Int = 4, in a: Atlas) async -> SharedWords {
        async let one = a.words(of: x), other = a.words(of: y)
        let (wx, wy) = await (one, other)
        return await Task.detached(priority: .userInitiated) { SharedWords(x, wx, y, wy, most: most, in: a) }.value
    }

    init(_ x: Int, _ wx: [OriginalWord], _ y: Int, _ wy: [OriginalWord], most: Int, in a: Atlas) {
        let old = { (v: Int) in a.books[Int(a.verseBook[v])].isOldTestament }
        crosses = old(x) != old(y)
        var found: [Pair]
        if !crosses {
            let had = Set(Self.roots(wx)), count = a.lemmas.count
            found = Self.roots(wy).filter { had.contains($0) && count[$0] < Self.common }.enumerated()
                .sorted { (count[$0.element], $0.offset) < (count[$1.element], $1.offset) }.prefix(most).map { Pair(one: $0.element, other: $0.element) }
        } else if let t = try? Self.table(a) {
            let ot = Set(Self.roots(old(x) ? wx : wy)), uses = t.uses
            found = []
            for g in Self.roots(old(x) ? wy : wx) where uses[g] < Self.common {
                for h in t.hebrew[g] ?? [] where ot.contains(h) && uses[h] < Self.common { found.append(Pair(one: h, other: g)) }
            }
            found = Array(found.sorted {
                (min(uses[$0.other], uses[$0.one]), max(uses[$0.other], uses[$0.one]), $0.other, $0.one) < (min(uses[$1.other], uses[$1.one]), max(uses[$1.other], uses[$1.one]), $1.other, $1.one)
            }.prefix(most))
        } else { found = [] }
        for i in found.indices {
            let p = found[i]
            found[i].here = Self.english(crosses && !old(x) ? p.other : p.one, wx)
            found[i].there = Self.english(crosses && !old(x) ? p.one : p.other, wy)
        }
        pairs = found
    }

    // MARK: What is said of them, as WhyLinked.tsx says it

    /// What the first pair, or a later one, means.
    static func says(_ p: Pair, first: Bool, in a: Atlas) -> String {
        let h = a.lemmas.word[p.one], g = a.lemmas.word[p.other]
        // The Hebrew stands apart, so that it does not turn the English around it.
        return first ? "In the Greek Old Testament (the Septuagint), \u{2068}\(h)\u{2069} is sometimes translated \(g)." : "The Septuagint sometimes translates \u{2068}\(h)\u{2069} as \(g) too."
    }

    static let note = "The Septuagint is the ancient Greek translation of the Old Testament. Abbott-Smith’s lexicon lists the Hebrew words it translates with each Greek word. A bridge appears when this Old Testament verse has the Hebrew word and the New Testament verse has the Greek one. The Septuagint’s own wording of this verse may differ, and some matches are coincidences. Tap the Greek word for Abbott-Smith’s entry and the verses it cites."
    static let bridgeCredit = "Word bridges: Abbott-Smith’s notes on Septuagint usage, in STEPBible’s TBESG (CC BY 4.0)."
    static let credit = "Links and vote counts: OpenBible.info cross-references (CC BY 4.0). Shared words: STEPBible tagged Hebrew and Greek."
    static let votesNote = "The number is the net votes OpenBible.info readers gave each link: votes for it, minus votes against."

    static func votes(_ n: Int) -> String { "\(n) \(n == 1 ? "vote" : "votes")" }
}
