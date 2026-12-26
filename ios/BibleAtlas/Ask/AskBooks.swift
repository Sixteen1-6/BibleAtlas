// Ask the Bible: the Bible books and verses a question names ("in john 1",
// "proverbs 16:31"). A port of web/src/ui/ask/books.ts, tested against it.

import Foundation

enum AskBooks {
    /// Verses of a book, a chapter, or the verses themselves ("proverbs 16:31").
    struct Named: Sendable, Equatable {
        let from: Int
        /// The verse after the last.
        let to: Int
        var isChapter = false
        var isVerse = false
        func holds(_ v: Int) -> Bool { from <= v && v < to }
    }

    private static let personBooks = AskWords.set(AskTables.personBooks)
    private static let wordBooks = AskWords.set(AskTables.wordBooks)
    private static let inParts = AskWords.set(AskTables.inParts)
    private static let short: [String: String] = AskTables.short.split(separator: "|").reduce(into: [:]) { out, p in
        let kv = p.split(separator: "=")
        out[String(kv[0])] = String(kv[1])
    }
    private static let ordinals = ["1": 1, "2": 2, "3": 3, "first": 1, "second": 2, "third": 3]
    private static let says: Set<String> = ["says", "say", "said", "writes", "wrote"]
    private static let aside: Set<String> = ["book", "books", "gospel", "letter", "epistle", "chapter", "verse"]
    private static let cite = AskPattern(AskTables.cite)
    private static let gods = AskPattern(#"\bgod['’]s\b"#), possessive = AskPattern(#"\b(\p{L}+)['’]s\b"#)

    /// The slips that turn the BSB word `x` into the typed `w`: letters left out,
    /// two neighbours swapped and, in long words, one vowel for another. Other
    /// changes make another word ("witch" is not "watch"), so they never count.
    static func slips(_ w: [UInt16], _ x: [UInt16]) -> Int {
        let far = 1 << 20, long = w.count >= 8
        func vowel(_ c: UInt16) -> Bool { [97, 101, 105, 111, 117].contains(c) }
        var two = [Int](), one = Array(0...x.count)
        for i in stride(from: 1, through: w.count, by: 1) {
            var now = [far]
            for j in stride(from: 1, through: x.count, by: 1) {
                let a = w[i - 1], b = x[j - 1]
                var best = now[j - 1] + 1
                if a == b { best = min(best, one[j - 1]) } else if long, vowel(a), vowel(b) { best = min(best, one[j - 1] + 1) }
                if i > 1, j > 1, a == x[j - 2], w[i - 2] == b { best = min(best, two[j - 2] + 1) }
                now.append(best)
            }
            (two, one) = (one, now)
        }
        return one[x.count]
    }

    /// Consonant outline: "zacheus" and "zacchaeus" both read "zchs".
    static func skeleton(_ w: [UInt16]) -> [UInt16] {
        guard let first = w.first else { return [] }
        var out = [first]
        for c in w.dropFirst() where ![97, 101, 105, 111, 117, 121, 104].contains(c) {
            if out.count > 1, out.last == c { continue }
            out.append(c)
        }
        return out
    }

    /// "16" is a verse as "v16", and the last of a passage as "w33".
    private static func number(_ w: String?, after mark: Character) -> Int? {
        guard let w, w.first == mark, (2...4).contains(w.utf8.count) else { return nil }
        let digits = String(w.dropFirst())
        return AskWords.isNumber(digits) ? Int(digits) : nil
    }

    static func isMark(_ w: String) -> Bool { number(w, after: "v") != nil || number(w, after: "w") != nil }

    /// "16:31" and "16:31-33" after a word, marked as a verse ("16 v31 w33") so the book before them can take them.
    static func marked(_ s: String) -> String {
        cite.replacing(s) { "\($0[1]!) \($0[2]!) v\($0[3]!)\($0[4].map { " w\($0)" } ?? "")" }
    }

    /// "Lot's wife" is Lot's, not the lots that were cast; and "God's voice" is God's.
    static func owned(_ s: String, god: Bool) -> String {
        let s = god ? gods.replacing(s) { _ in "god" } : s
        return AskWords.joined(possessive.replacing(s) { $0[1]! })
    }

    /// The Bible books a question names as books ("in john 1", "leviticus",
    /// "matthew says ... but acts says"), and which of its words did.
    static func named(_ a: Atlas, _ typed: [String]) -> (named: [Named], used: Set<Int>) {
        var byWord: [String: [(book: Int, part: Int)]] = [:], keys: [String] = []
        for (i, b) in a.books.enumerated() {
            let parts = b.name.lowercased().split(separator: " ").map(String.init)
            let part = parts[0].count == 1 ? Int(parts[0]) ?? 0 : 0
            for w in parts.last! == "psalms" ? ["psalms", "psalm"] : [parts.last!] {
                if byWord[w] == nil { keys.append(w) }
                byWord[w, default: []].append((i, part))
            }
        }
        // "philipians 4:13" is Philippians; "eph 6:12" Ephesians; "1cor" First Corinthians.
        var glued: [Int: Int] = [:]
        func at(_ list: [String], _ i: Int) -> String? { list.indices.contains(i) ? list[i] : nil }
        let toks = typed.enumerated().map { i, w -> String in
            var w = w
            if let d = w.first, let part = "123".contains(d) ? d.wholeNumberValue : nil, w.count > 1 {
                let rest = String(w.dropFirst())
                if byWord[rest] != nil || short[rest] != nil { (glued[i], w) = (part, rest) }
            }
            if let whole = short[w], AskWords.isNumber(at(typed, i + 1) ?? ""), !inParts.contains(w) || glued[i] != nil || at(typed, i - 1).flatMap({ ordinals[$0] }) != nil { w = whole }
            if byWord[w] != nil || AskWords.length(w) < 6 { return w }
            let units = Array(w.utf16), outline = skeleton(units)
            return keys.first { let k = Array($0.utf16); return k[0] == units[0] && skeleton(k) == outline && slips(units, k) <= 2 } ?? w
        }
        func isBook(_ w: String?) -> Bool { w.map { byWord[$0] != nil } ?? false }
        // "matthew says ... but acts says": a book that speaks, when another does too.
        let speaking = toks.indices.filter { isBook(toks[$0]) && says.contains(at(toks, $0 + 1) ?? "") }.count
        var out: [Named] = [], used: Set<Int> = []
        for (i, w) in toks.enumerated() {
            guard let books = byWord[w] else { continue }
            let prev = at(toks, i - 1), next = at(toks, i + 1)
            let chapter = next.flatMap { AskWords.isNumber($0) ? Int($0) ?? .max : nil } ?? 0
            let asBook = chapter > 0
                || (!personBooks.contains(w) && !wordBooks.contains(w))
                || prev == "in"
                || (prev == "of" && ["book", "gospel", "letter", "epistle"].contains(at(toks, i - 2) ?? ""))
                || (says.contains(next ?? "") && speaking > 1)
                || (prev == "and" && isBook(at(toks, i - 2)))
                || (next == "and" && isBook(at(toks, i + 2)))
            guard asBook else { continue }
            let part = glued[i] ?? prev.flatMap { ordinals[$0] } ?? 0
            let picked = books.filter { $0.part == part }
            for (book, _) in picked.isEmpty ? books : picked {
                let b = a.books[book]
                let end = book + 1 < a.books.count ? a.books[book + 1].start : a.n
                if chapter > 0, chapter <= b.chapters.count {
                    let r = a.verses(in: Place(book: book, chapter: chapter))
                    // "16:31", "16:31-33": the verses asked about.
                    if let v = number(at(toks, i + 2), after: "v"), v >= 1, r.lowerBound + v - 1 < r.upperBound {
                        let first = r.lowerBound + v - 1
                        let last = number(at(toks, i + 3), after: "w").map { min(r.upperBound - 1, r.lowerBound + $0 - 1, first + 5) } ?? first
                        if last >= first { out.append(Named(from: first, to: last + 1, isVerse: true)) }
                    }
                    out.append(Named(from: r.lowerBound, to: r.upperBound, isChapter: true))
                }
                out.append(Named(from: b.start, to: end))
            }
            used.insert(i)
            if chapter > 0 {
                used.insert(i + 1)
                if number(at(toks, i + 2), after: "v") != nil {
                    used.insert(i + 2)
                    if number(at(toks, i + 3), after: "w") != nil { used.insert(i + 3) }
                }
            }
            if glued[i] == nil, prev.flatMap({ ordinals[$0] }) != nil { used.insert(i - 1) }
            // "the book of romans", "psalm 23 verse 4": words about the book, not of the question.
            for j in [i - 2, i - 1, i + 1, i + 2] where aside.contains(at(toks, j) ?? "") { used.insert(j) }
        }
        return (out, used)
    }

    /// The books, chapters and verses a question names.
    static func named(_ a: Atlas, in question: String) -> [Named] {
        named(a, AskWords.split(marked(owned(question.lowercased(), god: false)))).named
    }
}
