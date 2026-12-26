// The site's own data, read as it is: atlas.bin (crates/atlas-core/src/container.rs)
// is mapped into memory and each section is a typed view over it, so opening
// the app copies and parses almost nothing. Mirrors web/src/data/atlas.ts.

import Foundation

struct Book: Decodable, Sendable {
    let osis: String
    let name: String
    let testament: String
    let genre: String
    let start: Int
    /// Verses in each chapter.
    let chapters: [Int]

    /// The name before a chapter number: "Psalm 23", not "Psalms 23".
    var chapterName: String { osis == "Ps" ? "Psalm" : name }
    var isOldTestament: Bool { testament == "OT" }
}

struct SourceCredit: Decodable, Sendable, Identifiable {
    let id: String
    let title: String
    let provides: String
    let license: String
    let attribution: String
    let homepage: String
}

struct ThemeGroup: Decodable, Sendable, Identifiable {
    let id: String
    let name: String
}

struct Meta: Decodable, Sendable {
    let buildId: String
    let books: [Book]
    let sources: [SourceCredit]
    let themeGroups: [ThemeGroup]
    let themeFeatured: [String]
}

/// Hebrew, Aramaic and Greek roots, one entry of each array per root.
struct Lemmas: Decodable, Sendable {
    let key: [String]
    let word: [String]
    let translit: [String]
    let gloss: [String]
    /// One character per root: H, A or G.
    let lang: String
    let count: [Int]
    let origin: [String: String]?
}

struct Theme: Decodable, Sendable, Identifiable {
    let id: String
    let name: String
    let blurb: String
    let roots: [Int]
    let group: String?
    let level: String?
    let keyVerses: [Int]?
    let skipWith: [Int]?
}

/// A chapter: a book's index (0 to 65) and its chapter number (from 1).
struct Place: Hashable, Codable, Sendable {
    var book: Int
    var chapter: Int
}

/// Another passage a verse is linked to.
struct Link: Identifiable, Sendable {
    let verse: Int
    /// How many verses the passage covers.
    let span: Int
    let votes: Int
    /// How many verses readers voted on, where a wider passage is shown.
    var voted: Int?
    var id: Int { verse }
}

/// A typed view over part of the mapped file.
struct Column<T>: @unchecked Sendable {
    fileprivate let base: UnsafeBufferPointer<T>
    var count: Int { base.count }
    @inline(__always) subscript(i: Int) -> T { base[i] }
}

struct AtlasError: LocalizedError {
    let errorDescription: String?
    init(_ s: String) { errorDescription = s }
}

final class Atlas: @unchecked Sendable {
    let meta: Meta
    let books: [Book]
    /// Verse count. A verse is its index here, 0 for Genesis 1:1.
    let n: Int
    let lemmas: Lemmas
    let themes: [Theme]
    /// Every English word of the BSB, normalized and sorted, for search.
    let englishWords: [String]
    /// The BSB, one string per verse ("" where the BSB leaves a verse out).
    let bsb: [String]

    let bookChapterStart: Column<UInt32>
    let chapterStart: Column<UInt32>
    let verseBook: Column<UInt8>
    /// How central a verse is among the links (the most central is 1).
    let rank: Column<Float>
    /// Links out of verse v: xOff[v]..<xOff[v + 1], strongest first.
    let xOff: Column<UInt32>
    let xDst: Column<UInt32>
    let xSpan: Column<UInt16>
    let xVotes: Column<Int16>
    /// Verses that hold root r: lVerse[lOff[r]..<lOff[r + 1]] (a verse repeats when the root does).
    let lOff: Column<UInt32>
    let lVerse: Column<UInt32>
    /// Which word of its verse each of those is.
    let lPos: Column<UInt16>
    /// Verses that hold englishWords[i]: eVerse[eOff[i]..<eOff[i + 1]].
    let eOff: Column<UInt32>
    let eVerse: Column<UInt32>

    /// Links into a verse, built on first use.
    private lazy var incoming: (off: [Int32], edge: [Int32], from: [Int32]) = buildIncoming()
    private let lock = NSLock()
    private let bytes: NSData

    static let folder = Bundle.main.resourceURL!.appendingPathComponent("data")

    static func load() async throws -> Atlas {
        try await Task.detached(priority: .userInitiated) { try await Atlas(folder: folder) }.value
    }

    init(folder: URL) async throws {
        @Sendable func json<T: Decodable & Sendable>(_ name: String, _ type: T.Type) throws -> T {
            try JSONDecoder().decode(T.self, from: Data(contentsOf: folder.appendingPathComponent(name)))
        }
        async let meta = json("meta.json", Meta.self)
        async let lemmas = json("lemmas.json", Lemmas.self)
        async let themes = json("themes.json", [Theme].self)
        async let words = json("words.json", [String].self)
        async let text = Atlas.lines(of: folder.appendingPathComponent("bsb.txt"))

        bytes = try NSData(contentsOf: folder.appendingPathComponent("atlas.bin"), options: .alwaysMapped)
        let raw = UnsafeRawBufferPointer(start: bytes.bytes, count: bytes.length)
        guard raw.count > 16, raw.prefix(4).elementsEqual("ATLS".utf8), raw.load(fromByteOffset: 4, as: UInt32.self) == 1 else {
            throw AtlasError("atlas.bin is not a file this app reads")
        }
        var sections: [String: (type: UInt32, count: Int, offset: Int)] = [:]
        for i in 0..<Int(raw.load(fromByteOffset: 8, as: UInt32.self)) {
            let at = 16 + i * 32
            let name = String(decoding: raw[at..<at + 16].prefix { $0 != 0 }, as: UTF8.self)
            sections[name] = (raw.load(fromByteOffset: at + 16, as: UInt32.self), Int(raw.load(fromByteOffset: at + 20, as: UInt32.self)), Int(raw.load(fromByteOffset: at + 24, as: UInt32.self)))
        }
        // The codes in container.rs: u8 0, u16 1, u32 2, i16 3, f32 4, i32 5.
        func column<T>(_ name: String, _ code: UInt32) throws -> Column<T> {
            guard let s = sections[name], s.type == code, s.offset + s.count * MemoryLayout<T>.stride <= raw.count else { throw AtlasError("atlas.bin has no \(name)") }
            let start = (raw.baseAddress! + s.offset).assumingMemoryBound(to: T.self)
            return Column(base: UnsafeBufferPointer(start: start, count: s.count))
        }
        bookChapterStart = try column("vz_bchap", 2)
        chapterStart = try column("vz_chap", 2)
        verseBook = try column("v_book", 0)
        rank = try column("v_rank", 4)
        xOff = try column("x_off", 2)
        xDst = try column("x_dst", 2)
        xSpan = try column("x_span", 1)
        xVotes = try column("x_votes", 3)
        lOff = try column("l_off", 2)
        lVerse = try column("l_verse", 2)
        lPos = try column("l_pos", 1)
        eOff = try column("e_off", 2)
        eVerse = try column("e_verse", 2)
        n = verseBook.count

        self.meta = try await meta
        books = self.meta.books
        self.lemmas = try await lemmas
        self.themes = try await themes
        englishWords = try await words
        bsb = try await text
        guard bsb.count == n else { throw AtlasError("bsb.txt has \(bsb.count) verses, not \(n)") }
    }

    /// The lines of a file with one verse on each.
    static func lines(of url: URL) throws -> [String] {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        var out: [String] = []
        out.reserveCapacity(31_102)
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            var from = 0
            for i in 0..<raw.count where raw[i] == 10 {
                out.append(String(decoding: raw[from..<i], as: UTF8.self))
                from = i + 1
            }
            if from < raw.count { out.append(String(decoding: raw[from...], as: UTF8.self)) }
        }
        return out
    }

    // MARK: Places

    private func floorIndex(_ v: Int) -> Int {
        var lo = 0, hi = chapterStart.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if Int(chapterStart[mid]) <= v { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    func place(of v: Int) -> Place {
        let b = Int(verseBook[v])
        return Place(book: b, chapter: floorIndex(v) - Int(bookChapterStart[b]) + 1)
    }

    /// The verse's number in its chapter.
    func number(of v: Int) -> Int { v - Int(chapterStart[floorIndex(v)]) + 1 }

    func verses(in p: Place) -> Range<Int> {
        let c = Int(bookChapterStart[p.book]) + p.chapter - 1
        return Int(chapterStart[c])..<Int(chapterStart[c + 1])
    }

    func verse(_ p: Place, _ number: Int) -> Int { verses(in: p).lowerBound + number - 1 }

    func isPlace(_ p: Place) -> Bool { books.indices.contains(p.book) && p.chapter >= 1 && p.chapter <= books[p.book].chapters.count }

    /// The chapter `step` after (or before) this one, across books.
    func chapter(_ p: Place, step: Int) -> Place? {
        let c = Int(bookChapterStart[p.book]) + p.chapter - 1 + step
        guard c >= 0, c < chapterStart.count - 1 else { return nil }
        return place(of: Int(chapterStart[c]))
    }

    /// "Psalm 23"
    func title(_ p: Place) -> String { "\(books[p.book].chapterName) \(p.chapter)" }

    /// "Psalm 23:1", or "Psalm 23:1–3" for a passage.
    func label(_ v: Int, span: Int = 1) -> String {
        let p = place(of: v)
        let one = "\(title(p)):\(number(of: v))"
        let last = min(v + span - 1, n - 1)
        guard span > 1, last > v else { return one }
        let q = place(of: last)
        if q == p { return "\(one)–\(number(of: last))" }
        if q.book == p.book { return "\(one)–\(q.chapter):\(number(of: last))" }
        return "\(one) – \(title(q)):\(number(of: last))"
    }

    /// "John.3.16", the form the site's addresses use.
    func osis(_ v: Int) -> String {
        let p = place(of: v)
        return "\(books[p.book].osis).\(p.chapter).\(number(of: v))"
    }

    // MARK: Links

    private func buildIncoming() -> (off: [Int32], edge: [Int32], from: [Int32]) {
        let m = xDst.count
        var off = [Int32](repeating: 0, count: n + 1)
        for e in 0..<m { off[Int(xDst[e]) + 1] += 1 }
        for i in 0..<n { off[i + 1] += off[i] }
        var next = off
        var edge = [Int32](repeating: 0, count: m), from = edge
        for v in 0..<n {
            for e in Int(xOff[v])..<Int(xOff[v + 1]) {
                let d = Int(xDst[e])
                edge[Int(next[d])] = Int32(e)
                from[Int(next[d])] = Int32(v)
                next[d] += 1
            }
        }
        return (off, edge, from)
    }

    /// Every passage a verse is linked to in either direction, strongest first,
    /// as the site's Connections panel lists them. Links readers voted down
    /// are left out.
    func links(of v: Int) -> [Link] {
        lock.lock()
        let back = incoming
        lock.unlock()
        // Readers may have linked both a verse and a passage that starts with it, or the two
        // ways: the strongest link stands, with its own passage and its own votes.
        var by: [Int: Link] = [:]
        func add(_ l: Link) { if (by[l.verse]?.votes ?? .min) < l.votes { by[l.verse] = l } }
        for e in Int(xOff[v])..<Int(xOff[v + 1]) {
            add(Link(verse: Int(xDst[e]), span: Int(xSpan[e]), votes: Int(xVotes[e])))
        }
        for i in Int(back.off[v])..<Int(back.off[v + 1]) {
            add(Link(verse: Int(back.from[i]), span: 1, votes: Int(xVotes[Int(back.edge[i])])))
        }
        return by.values.filter { $0.votes > 0 && $0.verse != v }.sorted { ($1.votes, $0.verse) < ($0.votes, $1.verse) }
    }

    /// Every link into a verse as it is stored: the verse it is from, and its votes.
    func linksIn(_ v: Int) -> [(from: Int, votes: Int)] {
        lock.lock()
        let back = incoming
        lock.unlock()
        return (Int(back.off[v])..<Int(back.off[v + 1])).map { (Int(back.from[$0]), Int(xVotes[Int(back.edge[$0])])) }
    }

    /// Every verse that holds a root, in Bible order.
    func verses(withRoot r: Int) -> [Int] {
        var out: [Int] = []
        for i in Int(lOff[r])..<Int(lOff[r + 1]) where out.last != Int(lVerse[i]) { out.append(Int(lVerse[i])) }
        return out
    }
}
