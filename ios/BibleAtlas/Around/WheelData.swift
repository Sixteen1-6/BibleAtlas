// The wheel of books (web/src/ui/Wheel.tsx, WheelCards.tsx): all 66 books around a
// circle, as long as their verses, with ribbons as wide as the links that join two
// books. The same numbers, order and words as the site, held to it by AroundTests.

import Foundation

struct WheelPair: Sendable, Equatable {
    /// The earlier book, and the later.
    let i: Int, j: Int
    /// Links between them that readers voted for, both ways.
    let n: Int
}

/// Links from one book to others.
struct WheelPartner: Sendable, Equatable {
    let j: Int, n: Int
}

struct WheelBook: Sendable {
    let i: Int
    let verses: Int
    /// The verses of the book that the rest of the Bible leans on most, strongest first.
    let top: [Int]
    /// The books it shares the most links with.
    let partners: [WheelPartner]
    /// Links to other books, and those of them to the other Testament.
    let between: Int, cross: Int
}

struct WheelRow: Sendable, Equatable {
    let a: Int, aSpan: Int, b: Int, bSpan: Int, votes: Int
}

/// What two books say to each other.
struct WheelPassages: Sendable {
    let i: Int, j: Int
    let total: Int
    /// Different pairs of verses among them.
    let pairs: Int
    let rows: [WheelRow]
}

struct Wheel: Sendable {
    struct Arc: Sendable, Equatable {
        var from = 0.0, to = 0.0
        var middle: Double { (from + to) / 2 }
    }

    static let gap = 0.006, full = Double.pi * 2
    /// The strongest pairs of books, each drawn as a ribbon.
    static let ribbons = 420

    let atlas: Atlas
    let books: [Arc]
    /// The pairs with a ribbon, strongest first, and each ribbon's two ends.
    let top: [WheelPair]
    let ends: [(Arc, Arc)]
    /// The ribbons that touch each book, strongest first.
    let byBook: [[Int]]
    /// Links readers voted for, in the whole Bible.
    let links: Int
    private let flow: [Int]
    private let ribbon: [Int: Int]

    /// The wheel, and every book's card, so that a turn waits for nothing.
    struct Whole: Sendable {
        let wheel: Wheel
        let books: [WheelBook]
    }

    @MainActor private(set) static var kept: Whole?
    @MainActor static func of(_ atlas: Atlas) async -> Whole {
        if let kept { return kept }
        let w = await Task.detached(priority: .userInitiated) {
            let w = Wheel(atlas)
            return Whole(wheel: w, books: atlas.books.indices.map(w.facts))
        }.value
        kept = w
        return w
    }

    init(_ atlas: Atlas) {
        let count = atlas.books.count, n = atlas.n
        self.atlas = atlas
        var flow = [Int](repeating: 0, count: count * count), links = 0
        for v in 0..<n {
            let from = Int(atlas.verseBook[v]) * count
            for e in Int(atlas.xOff[v])..<Int(atlas.xOff[v + 1]) where atlas.xVotes[e] > 0 {
                flow[from + Int(atlas.verseBook[Int(atlas.xDst[e])])] += 1
                links += 1
            }
        }
        self.flow = flow
        self.links = links
        func end(_ i: Int) -> Int { i + 1 < count ? atlas.books[i + 1].start : n }

        let usable = Self.full * (1 - Self.gap * Double(count))
        var books: [Arc] = [], at = -Double.pi / 2
        for i in 0..<count {
            let span = usable * Double(end(i) - atlas.books[i].start) / Double(n)
            books.append(Arc(from: at, to: at + span))
            at += span + Self.full * Self.gap
        }
        self.books = books

        var pairs: [WheelPair] = []
        for i in 0..<count {
            for j in i + 1..<count {
                let links = flow[i * count + j] + flow[j * count + i]
                if links > 0 { pairs.append(WheelPair(i: i, j: j, n: links)) }
            }
        }
        pairs.sort { ($1.n, $0.i, $0.j) < ($0.n, $1.i, $1.j) }
        let top = Array(pairs.prefix(Self.ribbons))
        // Each book's arc is shared among its ribbons, in order around the circle.
        var ends = [(Arc, Arc)](repeating: (Arc(), Arc()), count: top.count)
        var byBook = [[Int]](repeating: [], count: count)
        for (k, p) in top.enumerated() {
            byBook[p.i].append(k)
            byBook[p.j].append(k)
        }
        for i in 0..<count {
            func other(_ k: Int) -> Int { ((top[k].i == i ? top[k].j : top[k].i) - i + count) % count }
            let sum = byBook[i].reduce(0) { $0 + top[$1].n }
            var at = books[i].from
            for k in byBook[i].sorted(by: { other($0) < other($1) }) {
                let span = (books[i].to - books[i].from) * Double(top[k].n) / Double(sum)
                if top[k].i == i { ends[k].0 = Arc(from: at, to: at + span) } else { ends[k].1 = Arc(from: at, to: at + span) }
                at += span
            }
        }
        self.top = top
        self.ends = ends
        self.byBook = byBook
        ribbon = Dictionary(uniqueKeysWithValues: top.enumerated().map { ($1.i * count + $1.j, $0) })
    }

    func ribbon(_ i: Int, _ j: Int) -> Int? { ribbon[min(i, j) * atlas.books.count + max(i, j)] }

    func total(_ i: Int, _ j: Int) -> Int {
        let c = atlas.books.count
        return i == j ? flow[i * c + i] : flow[i * c + j] + flow[j * c + i]
    }

    private func verses(of i: Int) -> Range<Int> { atlas.books[i].start..<(i + 1 < atlas.books.count ? atlas.books[i + 1].start : atlas.n) }

    /// The book whose stretch of the rim an angle falls in; between two books, the one whose middle is nearest.
    func book(at angle: Double) -> Int {
        var t = angle
        while t < -.pi / 2 { t += Self.full }
        while t >= 3 * .pi / 2 { t -= Self.full }
        if let i = books.firstIndex(where: { t >= $0.from && t <= $0.to }) { return i }
        func off(_ a: Arc) -> Double { let d = abs(t - a.middle); return min(d, Self.full - d) }
        return books.indices.min { off(books[$0]) < off(books[$1]) }!
    }

    // MARK: What the cards say

    func facts(_ i: Int) -> WheelBook {
        let range = verses(of: i), isOld = atlas.books[i].isOldTestament
        let top = range.sorted { (atlas.rank[$1], $0) < (atlas.rank[$0], $1) }.prefix(6)
        let partners = atlas.books.indices.compactMap { j -> WheelPartner? in
            let n = total(i, j)
            return j == i || n == 0 ? nil : WheelPartner(j: j, n: n)
        }
        let cross = partners.filter { atlas.books[$0.j].isOldTestament != isOld }.reduce(0) { $0 + $1.n }
        let best = partners.sorted { ($1.n, $0.j) < ($0.n, $1.j) }.prefix(5)
        return WheelBook(i: i, verses: range.count, top: Array(top), partners: Array(best), between: partners.reduce(0) { $0 + $1.n }, cross: cross)
    }

    /// The strongest pairs of verses that join two books. A link both ways counts once,
    /// with its stronger vote, and no verse is in more than two rows.
    func passages(_ i: Int, _ j: Int) -> WheelPassages {
        struct Key: Hashable { let a: Int, b: Int }
        var by: [Key: WheelRow] = [:]
        func scan(_ from: Int, _ to: Int) {
            for v in verses(of: from) {
                for e in Int(atlas.xOff[v])..<Int(atlas.xOff[v + 1]) {
                    let w = Int(atlas.xDst[e]), votes = Int(atlas.xVotes[e]), span = Int(atlas.xSpan[e])
                    guard Int(atlas.verseBook[w]) == to else { continue }
                    let r = from == i ? WheelRow(a: v, aSpan: 1, b: w, bSpan: span, votes: votes) : WheelRow(a: w, aSpan: span, b: v, bSpan: 1, votes: votes)
                    if let had = by[Key(a: r.a, b: r.b)], had.votes >= votes { continue }
                    by[Key(a: r.a, b: r.b)] = r
                }
            }
        }
        scan(i, j)
        scan(j, i)
        let all = by.values.filter { $0.votes > 0 }.sorted { ($1.votes, $0.a, $0.b) < ($0.votes, $1.a, $1.b) }
        var used: [Int: Int] = [:], rows: [WheelRow] = []
        for r in all where rows.count < 8 {
            guard used[r.a, default: 0] < 2, used[r.b, default: 0] < 2 else { continue }
            used[r.a, default: 0] += 1
            used[r.b, default: 0] += 1
            rows.append(r)
        }
        return WheelPassages(i: i, j: j, total: total(i, j), pairs: all.count, rows: rows)
    }

    // MARK: The site's words

    static let genres: [(id: String, name: String)] = [
        ("law", "Law"), ("history", "History"), ("wisdom", "Wisdom and poetry"), ("major-prophets", "Major prophets"), ("minor-prophets", "Minor prophets"),
        ("gospels", "Gospels"), ("acts", "Acts"), ("pauline", "Paul’s letters"), ("general", "General letters"), ("apocalyptic", "Revelation"),
    ]

    func about(_ f: WheelBook) -> String {
        let b = atlas.books[f.i], c = b.chapters.count
        return "\(Self.genres.first { $0.id == b.genre }?.name ?? "") · \(c.formatted()) \(c == 1 ? "chapter" : "chapters") · \(f.verses.formatted()) verses"
    }

    func reach(_ f: WheelBook) -> String {
        let share = f.between > 0 ? Int((100 * Double(f.cross) / Double(f.between)).rounded()) : 0
        return "Shares \(f.cross.formatted()) links with the \(atlas.books[f.i].isOldTestament ? "New" : "Old") Testament: \(share)% of its links to other books."
    }

    var howBook: String {
        "These are ranked by PageRank over the \(links.formatted()) links readers voted up, weighted by their votes: a verse ranks high when many passages point to it, and higher still when those passages are themselves widely linked. It measures links, not importance, so lists of names can rank high too. “Talks most with” and the share above count the links between two books in both directions."
    }

    static func between(_ p: WheelPassages) -> String { "\(p.total.formatted()) links between them (\(p.pairs.formatted()) verse pairs)" }
    static let strongest = "Strongest first, by readers’ votes. Tap a verse to read it."
    static let noVotes = "No links between these two books have positive votes yet."

    func howPair(_ p: WheelPassages) -> String {
        "Each row is one pair of verses, strongest first by readers’ votes on OpenBible.info. A link that runs both ways counts once, with its stronger vote. A verse can appear in at most two rows, so one famous verse cannot fill the list. "
            + (ribbon(p.i, p.j) != nil
                ? "The \(p.total.formatted()) links are what sizes this ribbon on the wheel."
                : "Only the \(Self.ribbons) strongest book pairs get a ribbon; this pair is drawn as a thin thread while its card is open.")
    }

    static let sourceBook = "Links: OpenBible.info cross-references (CC BY 4.0)."
    static let sourcePair = "Links and votes: OpenBible.info cross-references (CC BY 4.0)."
}
