// Ask the Bible: the verse a question quotes ("in my king james it says suffer
// the little children to come unto me"), found by its words in the BSB, the KJV
// or the ASV. A port of web/src/ui/ask/quote.ts, tested against it.

import Foundation

/// The three translations a quoted verse is looked for in, as search has them.
struct AskQuotes: Sendable {
    /// A quote is `run` words in a row of one verse, `words` of them more than the
    /// small words every verse has, said by no more than `most` verses.
    static let run = 5, words = 3, most = 3

    private static let small = AskWords.set(AskTables.small)

    private let atlas: Atlas
    private let base: Lexicon
    private let extra: ExtraIndex?
    /// The KJV and the ASV, one verse on a line, read where they lie.
    private let versions: [Lines]

    private struct Lines: Sendable {
        let bytes: Data
        let ends: [Int]

        init?(_ name: String) {
            guard let d = try? Data(contentsOf: Atlas.folder.appendingPathComponent("search/\(name.lowercased()).txt"), options: .alwaysMapped) else { return nil }
            bytes = d
            ends = d.withUnsafeBytes { raw in raw.indices.filter { raw[$0] == 10 } }
        }

        subscript(v: Int) -> String {
            v < ends.count ? String(decoding: bytes[(v == 0 ? 0 : ends[v - 1] + 1)..<ends[v]], as: UTF8.self) : ""
        }
    }

    init(atlas: Atlas, search: EnglishSearch) {
        self.atlas = atlas
        base = search.base
        extra = search.extra
        versions = search.extra == nil ? [] : ExtraIndex.names.compactMap(Lines.init)
    }

    /// The verses `question` quotes, the closest first, or none.
    func verses(in question: String) -> [Int] {
        let m = Words.list(question).words
        guard m.count >= Self.run else { return [] }
        let big = m.map { !Self.small.contains($0) && !AskWords.isNumber($0) }
        // Verses that hold enough of the question's words to hold a quote of it.
        var count = [UInt8](repeating: 0, count: atlas.n), last = [Int16](repeating: -1, count: atlas.n)
        /// Where each word stands in the question.
        var places: [String: [Int]] = [:]
        for (i, w) in m.enumerated() {
            places[w, default: []].append(i)
            guard big[i], places[w]!.count == 1 else { continue }
            func note(_ v: Int) {
                if last[v] != Int16(i) { count[v] = min(count[v], 254) + 1; last[v] = Int16(i) }
            }
            if let k = base.find(w) { for p in Int(atlas.eOff[k])..<Int(atlas.eOff[k + 1]) { note(Int(atlas.eVerse[p])) } }
            if let extra, let k = extra.lexicon.find(w) { for p in Int(extra.start[k])..<Int(extra.start[k + 1]) { note(Int(extra.verses[p])) } }
        }
        var found: [(verse: Int, run: Int)] = []
        for v in 0..<atlas.n where count[v] >= UInt8(Self.words) {
            var best = longest(atlas.bsb[v], places, big)
            for text in versions { best = max(best, longest(text[v], places, big)) }
            if best > 0 { found.append((v, best)) }
        }
        guard let top = found.map(\.run).max() else { return [] }
        let close = found.filter { $0.run >= top - 1 }
        // Words many verses say ("i am the way") quote none of them.
        if close.count > Self.most { return [] }
        return close.sorted { x, y in
            if x.run != y.run { return x.run > y.run }
            let r = (atlas.rank[x.verse], atlas.rank[y.verse])
            return r.0 != r.1 ? r.0 > r.1 : x.verse < y.verse
        }.map(\.verse)
    }

    /// The longest run of the question's words in a row that the verse says in the
    /// same order, with enough words of weight in it.
    private func longest(_ verse: String, _ places: [String: [Int]], _ big: [Bool]) -> Int {
        guard !verse.isEmpty else { return 0 }
        /// The run up to the verse's last word that ends just before each word of the question.
        var before = [Int](repeating: 0, count: big.count + 1), held: [Int] = [], best = 0
        for w in Words.list(verse).words {
            var now: [(Int, Int)] = []
            for i in places[w] ?? [] {
                let run = before[i] + 1
                now.append((i + 1, run))
                if run >= Self.run, run > best, big[(i - run + 1)...i].filter({ $0 }).count >= Self.words { best = run }
            }
            for i in held { before[i] = 0 }
            for (i, run) in now { before[i] = run }
            held = now.map(\.0)
        }
        return best
    }
}
