// References the way people type them: "jn 3 16", "1 Cor 13:4-7", "Psalm 23",
// "II Kings 2:11", "Mathew 5:3". A port of crates/atlas-core/src/refs.rs and the
// short names in canon.rs, which the site's search box asks.

import Foundation

struct Reference: Sendable, Equatable {
    let first: Int
    /// The last verse, itself included.
    let last: Int

    /// Short names for each book, in Bible order, lowercase and without spaces.
    fileprivate static let shortNames: [[String]] = [
        ["gen", "ge", "gn"], ["exod", "exo", "ex"], ["lev", "le", "lv"], ["num", "nu", "nm"], ["deut", "deu", "dt"], ["josh", "jos", "jsh"],
        ["judg", "jdg", "jg"], ["ruth", "rut", "ru"], ["1sam", "1sa", "1sm"], ["2sam", "2sa", "2sm"], ["1kgs", "1ki", "1kg"], ["2kgs", "2ki", "2kg"],
        ["1chr", "1ch", "1chron"], ["2chr", "2ch", "2chron"], ["ezra", "ezr"], ["neh", "ne"], ["esth", "est", "es"], ["job", "jb"],
        ["ps", "psa", "psalm", "pss", "psm"], ["prov", "pro", "pr", "prv"], ["eccl", "ecc", "ec", "qoh", "qoheleth"],
        ["song", "sng", "sos", "songofsongs", "canticles"], ["isa", "is"], ["jer", "je", "jr"], ["lam", "la"], ["ezek", "ezk", "eze"],
        ["dan", "da", "dn"], ["hos", "ho"], ["joel", "jol", "jl"], ["amos", "amo", "am"], ["obad", "oba", "ob"], ["jonah", "jon", "jnh"],
        ["mic", "mc"], ["nah", "nam", "na"], ["hab", "hb"], ["zeph", "zep", "zp"], ["hag", "hg"], ["zech", "zec", "zc"], ["mal", "ml"],
        ["matt", "mat", "mt"], ["mark", "mrk", "mk", "mr"], ["luke", "luk", "lk"], ["john", "jhn", "jn", "joh"], ["acts", "act", "ac"],
        ["rom", "ro", "rm"], ["1cor", "1co"], ["2cor", "2co"], ["gal", "ga"], ["eph", "ephes"], ["phil", "php", "pp"], ["col"],
        ["1thess", "1th", "1thes"], ["2thess", "2th", "2thes"], ["1tim", "1ti", "1tm"], ["2tim", "2ti", "2tm"], ["titus", "tit"],
        ["phlm", "phm", "philem"], ["heb"], ["jas", "jm", "jam"], ["1pet", "1pe", "1pt"], ["2pet", "2pe", "2pt"], ["1john", "1jn", "1jo"],
        ["2john", "2jn", "2jo"], ["3john", "3jn", "3jo"], ["jude", "jud"], ["rev", "re", "rv", "apocalypse"],
    ]

    /// Read `input`, or nil when it names no place in the Bible.
    init?(_ input: String, in atlas: Atlas) {
        guard let q = Typed(input, atlas.books) else { return nil }
        self.init(q, atlas)
    }

    /// "John 3 has 36 verses", when `input` names a chapter or verse past the last one.
    static func limit(_ input: String, in atlas: Atlas) -> String? {
        guard let q = Typed(input, atlas.books), q.chapter > 0, Reference(q, atlas) == nil else { return nil }
        let book = atlas.books[q.book]
        func count(_ n: Int, _ one: String) -> String { "\(n) \(one)\(n == 1 ? "" : "s")." }
        guard max(q.chapter, q.endChapter) <= book.chapters.count else {
            // In a book with one chapter, the number typed was a verse.
            return book.chapters.count == 1 ? "\(book.name) has \(count(book.chapters[0], "verse"))" : "\(book.name) has \(count(book.chapters.count, "chapter"))"
        }
        let chapter = q.verse > book.chapters[q.chapter - 1] ? q.chapter : max(q.chapter, q.endChapter)
        return "\(atlas.title(Place(book: q.book, chapter: chapter))) has \(count(book.chapters[chapter - 1], "verse"))"
    }

    init(first: Int, last: Int) {
        self.first = first
        self.last = last
    }

    /// A whole book or chapter is all of its verses. In a book with one chapter, "Jude 5" is verse 5.
    private init?(_ typed: Typed, _ atlas: Atlas) {
        var q = typed
        let chapters = atlas.books[q.book].chapters
        if chapters.count == 1, q.chapter > 1, q.verse == 0 {
            q = Typed(book: q.book, chapter: 1, verse: q.chapter, endChapter: 1, endVerse: max(q.endChapter, q.chapter))
        }
        func index(_ chapter: Int, _ verse: Int) -> Int? {
            guard chapter >= 1, chapter <= chapters.count, verse >= 1, verse <= chapters[chapter - 1] else { return nil }
            return atlas.verse(Place(book: q.book, chapter: chapter), verse)
        }
        if q.chapter == 0 {
            first = atlas.books[q.book].start
            last = first + chapters.reduce(0, +) - 1
            return
        }
        let endChapter = max(q.endChapter, q.chapter)
        guard endChapter <= chapters.count, let start = index(q.chapter, max(q.verse, 1)),
              let end = index(endChapter, q.endVerse == 0 ? chapters[endChapter - 1] : q.endVerse) else { return nil }
        first = start
        last = max(start, end)
    }

    /// The chapter this names whole (or begins with, for a book or several chapters).
    func chapter(in atlas: Atlas) -> Place? {
        let p = atlas.place(of: first)
        return first == atlas.verses(in: p).lowerBound && last >= atlas.verses(in: p).upperBound - 1 ? p : nil
    }

    /// "John 3:16", "Romans 8:28–30", "Psalm 23", "Genesis 1–3" or "Jude".
    func label(in atlas: Atlas) -> String {
        let p = atlas.place(of: first), q = atlas.place(of: last)
        guard chapter(in: atlas) != nil, last == atlas.verses(in: q).upperBound - 1 else { return atlas.label(first, span: last - first + 1) }
        let book = atlas.books[p.book]
        if p.chapter == 1, q.chapter == book.chapters.count { return book.name }
        return p == q ? atlas.title(p) : "\(atlas.title(p))–\(q.chapter)"
    }

    // MARK: Reading

    /// What was typed, before it is known to exist. Chapters and verses count from 1; 0 means the whole.
    fileprivate struct Typed {
        var book: Int
        var chapter: Int
        var verse: Int
        var endChapter: Int
        var endVerse: Int
    }
}

private func isDigit(_ c: Unicode.Scalar) -> Bool { c.value >= 48 && c.value <= 57 }
private func isWord(_ c: Unicode.Scalar) -> Bool { c.properties.isAlphabetic || c.properties.numericType != nil }

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Lowercase letters and digits only: "Song of Solomon" -> "songofsolomon".
    var squashed: String {
        var out = String.UnicodeScalarView()
        for c in lowercased().unicodeScalars where isWord(c) { out.append(c) }
        return String(out)
    }
    var endsInDigit: Bool { unicodeScalars.last.map(isDigit) ?? false }
    var startsWithDigit: Bool { unicodeScalars.first.map(isDigit) ?? false }
}

private extension Reference.Typed {
    init?(_ input: String, _ books: [Book]) {
        let s = Self.normalizeNumbers(input).trimmed
        // The book's name ends where the chapter starts: a digit after at least one letter.
        var seenLetter = false
        let split = s.unicodeScalars.firstIndex {
            if $0.properties.isAlphabetic { seenLetter = true }
            return seenLetter && isDigit($0)
        } ?? s.endIndex
        var name = String(s[..<split])
        while let c = name.last, c == "." || c.isWhitespace { name.removeLast() }
        let hasNumbers = split < s.endIndex
        guard let (key, nameLength) = Self.bookKey(name),
              let book = Self.exactBook(key, books) ?? (hasNumbers ? Self.closeBook(key, nameLength, books) : nil) else { return nil }
        if !hasNumbers {
            self.init(book: book, chapter: 0, verse: 0, endChapter: 0, endVerse: 0)
            return
        }
        guard let n = Self.numbers(String(s[split...])), n.0 > 0 else { return nil }
        self.init(book: book, chapter: n.0, verse: n.1, endChapter: n.2, endVerse: n.3)
    }

    /// "II Kings", "Second Kings", "2nd Kings" -> "2kings", and how long the name part is.
    static func bookKey(_ input: String) -> (String, Int)? {
        var rest = input.trimmed.lowercased()
        var number = ""
        for (word, n) in [("iii ", "3"), ("ii ", "2"), ("i ", "1"), ("third ", "3"), ("second ", "2"), ("first ", "1"), ("3rd ", "3"), ("2nd ", "2"), ("1st ", "1")] where rest.hasPrefix(word) {
            number = n
            rest.removeFirst(word.count)
            break
        }
        let name = rest.squashed
        let key = number + name
        return key.isEmpty ? nil : (key, name.utf8.count)
    }

    static func exactBook(_ key: String, _ books: [Book]) -> Int? {
        for (i, b) in books.enumerated() where Reference.shortNames[i].contains(key) || b.name.squashed == key || b.osis.squashed == key { return i }
        // The start of one full name only: "revel", but not "phili".
        guard key.utf8.count >= 3 else { return nil }
        let hits = books.indices.filter { books[$0].name.squashed.hasPrefix(key) }
        return hits.count == 1 ? hits[0] : nil
    }

    /// A misspelled name ("Mathew", "Phillipians"): the one book whose name is
    /// closest, if close enough and no other is as close. Only when numbers
    /// follow, so a word like "truth" never turns into Ruth.
    static func closeBook(_ key: String, _ nameLength: Int, _ books: [Book]) -> Int? {
        let key = Array(key.utf8)
        guard nameLength >= 4, key.allSatisfy({ $0 < 128 }) else { return nil }
        // By distance, then by how close the lengths are, so a swapped pair
        // ("Jonh" -> John) beats a dropped letter (Jonah).
        var best = (d: Int.max, gap: 0), book: Int?, tied = false
        for (i, b) in books.enumerated() {
            let name = Array(b.name.squashed.utf8)
            var d = distance(key, name)
            // A shortened misspelling ("Phillip 4") still finds Philippians.
            if name.count > key.count { d = min(d, distance(key, Array(name.prefix(key.count)))) }
            let score = (d: d, gap: abs(name.count - key.count))
            if score < best { (best, book, tied) = (score, i, false) } else if score == best { tied = true }
        }
        return !tied && best.d > 0 && best.d <= (nameLength >= 7 ? 2 : 1) ? book : nil
    }

    /// Edit distance with adjacent swaps ("Jonh" -> "John").
    static func distance(_ a: [UInt8], _ b: [UInt8]) -> Int {
        let w = b.count + 1
        var d = [Int](repeating: 0, count: (a.count + 1) * w)
        for i in 0...a.count { d[i * w] = i }
        for j in 0..<w { d[j] = j }
        for i in 1...a.count {
            for j in 1..<w {
                var v = min(d[(i - 1) * w + j] + 1, d[i * w + j - 1] + 1, d[(i - 1) * w + j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { v = min(v, d[(i - 2) * w + j - 2] + 1) }
                d[i * w + j] = v
            }
        }
        return d[a.count * w + b.count]
    }

    /// "3", "3:16", "3.16", "3 16", "3:16-18", "3:16-4:2" or "3-4", as chapter, verse, end chapter, end verse.
    static func numbers(_ s: String) -> (Int, Int, Int, Int)? {
        func isDash(_ c: Character) -> Bool { c == "-" || c == "–" || c == "—" }
        func pair(_ t: Substring) -> (Int, Int?)? {
            let parts = t.split { $0 == ":" || $0 == "." || $0 == " " }.map { UInt16($0) }
            guard let a = parts.first ?? nil, parts.count <= 2 else { return nil }
            guard parts.count == 2 else { return (Int(a), nil) }
            return parts[1].map { (Int(a), Int($0)) }
        }
        let s = s.trimmed
        let dash = s.firstIndex(where: isDash)
        guard let (chapter, v) = pair(s[..<(dash ?? s.endIndex)]) else { return nil }
        let verse = v ?? 0
        guard let dash else { return (chapter, verse, chapter, verse) }
        guard let (x, y) = pair(s[dash...].drop(while: isDash)) else { return nil }
        if let y { return (chapter, verse, x, y) }
        // "3:16-18" ends at verse 18; "3-4" ends at chapter 4.
        return verse != 0 ? (chapter, verse, chapter, x) : (chapter, verse, x, 0)
    }

    /// "John 3 v 16", "John ch. 3 verse 16", "John 3v16" -> "John 3:16"; and a
    /// list after the first verse is dropped: "John 3:16, 18" -> "John 3:16".
    static func normalizeNumbers(_ input: String) -> String {
        var s = input.trimmed.lowercased()
        if let i = s.firstIndex(where: { $0 == "," || $0 == ";" }), s[..<i].unicodeScalars.contains(where: isDigit) { s = String(s[..<i]) }
        var out = ""
        let words = s.split(whereSeparator: \.isWhitespace).map(String.init)
        for (k, w) in words.enumerated() {
            var bare = w
            while bare.hasSuffix(".") { bare.removeLast() }
            // "John ch 3", but not "1 Ch 3" (1 Chronicles).
            if ["ch", "chap", "chapter"].contains(bare), k > 0, words[k - 1].unicodeScalars.contains(where: \.properties.isAlphabetic) {
                out += " "
                continue
            }
            if ["v", "vs", "vv", "ver", "verse", "verses"].contains(bare), k > 0, words[k - 1].endsInDigit {
                out += ":"
                continue
            }
            // "3v16", "3vs16"
            var t = w
            for mark in ["vs", "v"] {
                guard let r = t.range(of: mark) else { continue }
                let a = String(t[..<r.lowerBound]), b = String(t[r.upperBound...])
                if a.endsInDigit, b.startsWithDigit {
                    t = "\(a):\(b)"
                    break
                }
            }
            if !out.isEmpty, !out.hasSuffix(":") { out += " " }
            out += t
        }
        return out
    }
}
