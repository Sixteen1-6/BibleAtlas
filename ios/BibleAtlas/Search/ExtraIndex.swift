// Two more public-domain translations for search (KJV and ASV), and the folded
// words of all three (Fold.swift): a port of buildExtra in web/src/data/search.ts.
//
// Built in the background when search is first opened. Every word is a number
// that fits in 16 bits, so three Bibles take a few megabytes and ranking by
// word order compares numbers, not strings.

import Foundation

final class ExtraIndex: Sendable {
    /// The text of one translation as word numbers, folded.
    struct Text: Sendable {
        fileprivate(set) var words: [UInt16] = []
        /// Verse v is words[start[v]..<start[v + 1]].
        fileprivate(set) var start: [Int32] = [0]
    }

    static let names = ["KJV", "ASV"]

    /// The BSB's words first, numbered as in Atlas.englishWords, then the rest.
    let lexicon: Lexicon
    /// Verses that hold word w: verses[start[w]..<start[w + 1]]. A BSB word as
    /// it is written is in the Atlas index instead.
    let start: [Int32]
    let verses: [UInt16]
    /// The BSB, then each of `names`.
    let texts: [Text]
    /// Word pairs the texts write apart even though they also join them ("pass
    /// over", "every day"), first << 16 | second: a query never joins these.
    let apart: Set<UInt32>

    func isApart(_ a: Int, _ b: Int) -> Bool { apart.contains(UInt32(a) << 16 | UInt32(b)) }

    /// nil when a file is missing or is not one line per verse.
    init?(atlas: Atlas, lexicon base: Lexicon, folder: URL = Atlas.folder) {
        let files = Self.names.compactMap { try? Data(contentsOf: folder.appendingPathComponent("search/\($0.lowercased()).txt"), options: .alwaysMapped) }
        guard files.count == Self.names.count else { return nil }
        let n = atlas.n
        let lines = files.map { Self.lineStarts($0) }
        guard n < 1 << 16, lines.allSatisfy({ $0.count == n + 1 }) else { return nil }

        var words = Vocabulary(base)
        // (word, verse) in verse order, each once.
        var pairWord: [UInt16] = []
        pairWord.reserveCapacity(1_400_000)
        var pairStart = [Int32](repeating: 0, count: n + 1)
        var texts = [Text](repeating: Text(), count: 1 + files.count)
        for t in texts.indices {
            texts[t].words.reserveCapacity(850_000)
            texts[t].start.reserveCapacity(n + 1)
        }

        var ids: [Int32] = [], facts: [Fold.Facts] = [], breaks: [Bool] = [], folded: [Fold.Token] = []
        func line(_ bytes: UnsafeBufferPointer<UInt8>, _ v: Int, _ t: Int) {
            ids.removeAll(keepingCapacity: true)
            facts.removeAll(keepingCapacity: true)
            breaks.removeAll(keepingCapacity: true)
            folded.removeAll(keepingCapacity: true)
            Words.each(in: bytes) { w, _, _, stop in
                let id = words.add(w)
                ids.append(Int32(id))
                facts.append(words.facts[id])
                breaks.append(stop)
            }
            func put(_ id: Int) {
                guard words.lastVerse[id] != Int32(v) else { return }
                words.lastVerse[id] = Int32(v)
                words.uses[id] += 1
                pairWord.append(UInt16(truncatingIfNeeded: id))
            }
            // The BSB's words as written are in the Atlas index already.
            if t > 0 { for id in ids { put(Int(id)) } }
            facts.withUnsafeBufferPointer { f in breaks.withUnsafeBufferPointer { Fold.spans(f, breaks: $0, into: &folded) } }
            for f in folded {
                let id: Int
                if case .same = f.kind {
                    id = Int(ids[f.from])
                } else {
                    id = words.add(f.kind)
                    put(id)
                }
                texts[t].words.append(UInt16(truncatingIfNeeded: id))
            }
        }
        for v in 0..<n {
            var bsb = atlas.bsb[v]
            bsb.withUTF8 { line($0, v, 0) }
            texts[0].start.append(Int32(texts[0].words.count))
            for (k, file) in files.enumerated() {
                file.withUnsafeBytes { raw in
                    line(UnsafeBufferPointer(rebasing: raw.bindMemory(to: UInt8.self)[lines[k][v]..<max(lines[k][v], lines[k][v + 1] - 1)]), v, k + 1)
                }
                texts[k + 1].start.append(Int32(texts[k + 1].words.count))
            }
            pairStart[v + 1] = Int32(pairWord.count)
        }
        guard words.lexicon.count < 1 << 16 else { return nil }

        // Turn (verse -> words) into (word -> verses).
        var start = [Int32](repeating: 0, count: words.lexicon.count + 1)
        for w in 0..<words.lexicon.count { start[w + 1] = start[w] + words.uses[w] }
        var next = start
        verses = [UInt16](unsafeUninitializedCapacity: pairWord.count) { out, count in
            for v in 0..<n {
                for p in Int(pairStart[v])..<Int(pairStart[v + 1]) {
                    let w = Int(pairWord[p])
                    out[Int(next[w])] = UInt16(v)
                    next[w] += 1
                }
            }
            count = pairWord.count
        }
        self.start = start

        var apart: Set<UInt32> = []
        let lexicon = words.lexicon
        let plain = (0..<lexicon.count).map { EnglishSearch.isPlainWord(lexicon.word($0)) }
        for t in texts {
            for v in 0..<n {
                var i = Int(t.start[v])
                let end = Int(t.start[v + 1])
                while i + 1 < end {
                    let a = Int(t.words[i]), b = Int(t.words[i + 1])
                    if plain[a], plain[b], lexicon.findJoined(a, b) != nil { apart.insert(UInt32(a) << 16 | UInt32(b)) }
                    i += 1
                }
            }
        }
        self.lexicon = lexicon
        self.texts = texts
        self.apart = apart
    }

    /// Where each line starts, and the end of the last.
    private static func lineStarts(_ data: Data) -> [Int] {
        var out = [0]
        out.reserveCapacity(31_200)
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var at = 0
            while at < raw.count, let hit = memchr(base + at, 10, raw.count - at) {
                at = UnsafeRawPointer(hit) - base + 1
                out.append(at)
            }
            // A last line with no line break: as if it had one.
            if at < raw.count { out.append(raw.count + 1) }
        }
        return out
    }

    /// The words while the index is being built, with what is known of each.
    private struct Vocabulary {
        var lexicon: Lexicon
        var facts: [Fold.Facts]
        /// The last verse each was noted in, and in how many verses.
        var lastVerse: [Int32]
        var uses: [Int32]
        /// Word numbers of Fold.texts, once met, and of numbers.
        private var textIds = [Int32](repeating: -1, count: Fold.texts.count)
        private var numberIds: [Double: Int] = [:]

        init(_ base: Lexicon) {
            lexicon = base
            facts = (0..<base.count).map { Fold.facts(of: base.word($0)) }
            lastVerse = [Int32](repeating: -1, count: base.count)
            uses = [Int32](repeating: 0, count: base.count)
        }

        mutating func add(_ w: UnsafeBufferPointer<UInt8>) -> Int {
            let id = lexicon.add(w)
            if id == facts.count {
                facts.append(Fold.facts(of: lexicon.word(id)))
                lastVerse.append(-1)
                uses.append(0)
            }
            return id
        }

        private mutating func add(_ w: String) -> Int {
            var w = w
            return w.withUTF8 { add($0) }
        }

        mutating func add(_ kind: Fold.Token.Kind) -> Int {
            switch kind {
            case .same: preconditionFailure("the word is known")
            case .text(let i):
                if textIds[i] < 0 { textIds[i] = Int32(add(Fold.texts[i])) }
                return Int(textIds[i])
            case .number(let value, let ordinal):
                // Ordinals apart, as negatives: no number here is below zero.
                let key = ordinal ? -value - 1 : value
                if let id = numberIds[key] { return id }
                let id = add(Fold.numberText(value, ordinal: ordinal))
                numberIds[key] = id
                return id
            }
        }
    }
}
