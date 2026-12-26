// The Nave's subjects a verse is listed under (web/src/data/naves.ts and NavesRows in
// web/src/ui/VerseThemes.tsx): shown from Study on, for a verse that no theme
// reaches. Nave's is an index only: its headings and where they point, never its own
// lines, and never as a theme.

import SwiftUI

struct NavesRow: Sendable {
    struct Topic: Hashable, Sendable {
        /// Its place in Ask's index.
        let index: Int
        let title: String
        let count: Int
    }
    /// The verse itself is listed; or it is part of passages that are, each with its subjects.
    enum Listing: Sendable {
        case verse([Topic])
        case passages([(span: NoteSpan, topics: [Topic])])
    }
    let listing: Listing

    /// Subjects shown before "+N more".
    static let few = 3
    static let source = "From Nave’s Topical Bible (Orville J. Nave, 1896), in Brady Stephenson’s table edition (CC BY 4.0)."

    /// The site's line. The headings are apart, so that each can be a key.
    enum Run: Sendable, Equatable {
        case words(String)
        case topic(Topic)
        case more(Int)
    }

    func runs(all: Bool, in a: Atlas) -> [Run] {
        // Some headings hold a comma or "and", so a dot, which none holds, keeps each one whole.
        func dotted(_ topics: [Topic]) -> [Run] { topics.enumerated().flatMap { $0.offset == 0 ? [Run.topic($0.element)] : [.words(" · "), .topic($0.element)] } }
        switch listing {
        case .verse(let topics):
            let shown = all ? topics : Array(topics.prefix(Self.few))
            return [.words("Nave’s Topical Bible (1896) lists this verse under ")] + dotted(shown) + (topics.count > shown.count ? [.words(" "), .more(topics.count - shown.count)] : [])
        case .passages(let list):
            var out = [Run.words("Part of \(list.count == 1 ? "a passage" : "passages") Nave’s lists under ")]
            for (i, p) in list.enumerated() {
                if i > 0 { out.append(.words(i == list.count - 1 ? " and " : ", ")) }
                out += dotted(p.topics)
                out.append(.words(" (\(a.label(p.span)))"))
            }
            return out
        }
    }
}

/// Which verses no theme reaches, by its own words, by a related word or through its
/// strongest links (web/src/data/themes.ts, at Study).
private struct Themeless: Sendable {
    private struct Extra: Decodable {
        /// [the verse's root, ...], and [root, ..., the only verses it counts in].
        let related: [Root]?, relatedOnly: [Only]?, left: [Int]?, skipWith: [Int]?
        struct Root: Decodable {
            let root: Int
            init(from d: Decoder) throws {
                var c = try d.unkeyedContainer()
                root = try c.decode(Int.self)
            }
        }
        struct Only: Decodable {
            let root: Int, verses: [Int]?
            init(from d: Decoder) throws {
                var c = try d.unkeyedContainer()
                root = try c.decode(Int.self)
                _ = try c.superDecoder()
                verses = try c.decodeIfPresent([Int].self)
            }
        }
    }
    private struct Rule: Decodable {
        let votes: Int, top: Int, carriers: Int, soloVotes: Int, maxThemeSize: Int
    }
    private struct Meta: Decodable { let themeLinks: Rule? }

    private let atlas: Atlas
    private let rule: Rule
    private let sizes: [Int]
    /// The themes of each verse's own words, those one of its words bars, and whether a related word reaches one.
    private let own: [[Int]], barred: [Int: Set<Int>], related: Set<Int>

    init(_ index: ThemeIndex) throws {
        let a = index.atlas
        atlas = a
        func file<T: Decodable>(_ name: String, _ type: T.Type) throws -> T { try JSONDecoder().decode(T.self, from: Data(contentsOf: Atlas.folder.appendingPathComponent(name))) }
        rule = try file("meta.json", Meta.self).themeLinks ?? Rule(votes: 3, top: 10, carriers: 2, soloVotes: 10, maxThemeSize: 500)
        let extras = try file("themes.json", [Extra].self)
        var own = [[Int]](repeating: [], count: a.n)
        for (j, vs) in index.verses.enumerated() { for v in vs { own[v].append(j) } }
        var barred: [Int: Set<Int>] = [:], related = Set<Int>()
        for (j, t) in extras.enumerated() {
            for r in t.left ?? [] { for v in a.verses(withRoot: r) { barred[v, default: []].insert(j) } }
            guard let words = t.related, !words.isEmpty else { continue }
            var out = Set(index.verses[j])
            for r in (t.left ?? []) + (t.skipWith ?? []) { out.formUnion(a.verses(withRoot: r)) }
            for w in words {
                let only = t.relatedOnly?.first { $0.root == w.root }?.verses
                for v in a.verses(withRoot: w.root) where !out.contains(v) && only?.contains(v) != false { related.insert(v) }
            }
        }
        sizes = index.verses.map(\.count)
        self.own = own
        self.barred = barred
        self.related = related
    }

    func holds(_ v: Int) -> Bool {
        guard own[v].isEmpty, !related.contains(v) else { return false }
        var carriers: [Int: (count: Int, best: Int)] = [:]
        for l in atlas.links(of: v).filter({ $0.votes >= rule.votes }).sorted(by: { ($1.votes, $0.verse) < ($0.votes, $1.verse) }).prefix(rule.top) {
            for j in own[l.verse] {
                let had = carriers[j] ?? (0, 0)
                carriers[j] = (had.count + 1, max(had.best, l.votes))
            }
        }
        return !carriers.contains { j, c in barred[v]?.contains(j) != true && sizes[j] <= rule.maxThemeSize && (c.count >= rule.carriers || c.best >= rule.soloVotes) }
    }
}

enum Naves {
    private struct Book: Decodable {
        struct Topic: Decodable {
            let topic: NavesRow.Topic
            init(from d: Decoder) throws {
                var c = try d.unkeyedContainer()
                topic = try .init(index: c.decode(Int.self), title: c.decode(String.self), count: c.decode(Int.self))
            }
        }
        /// Nothing; the subjects that list the verse; or passages of 4 verses or more it is part of.
        enum Entry: Decodable {
            case none, verse([Int]), passages([[Int]])
            init(from d: Decoder) throws {
                let c = try d.singleValueContainer()
                if (try? c.decode(Int.self)) != nil { self = .none }
                else if let t = try? c.decode([Int].self) { self = t.isEmpty ? .none : .verse(t) }
                else { self = .passages(try c.decode([[Int]].self)) }
            }
        }
        let topics: [Topic], chapters: [[Entry]]
    }

    private final class Kept: @unchecked Sendable {
        let books = NSCache<NSString, Box>()
        final class Box { let book: Book; init(_ b: Book) { book = b } }
        init() { books.countLimit = 6 }
    }
    private static let packs = NotePacks("naves")
    private static let kept = Kept()
    @MainActor private static var themeless: Task<Themeless?, Never>?

    /// What Nave's lists the verse under, whatever themes reach it.
    static func listed(_ v: Int, in a: Atlas) -> NavesRow? {
        let p = a.place(of: v), osis = a.books[p.book].osis
        let book: Book
        if let had = kept.books.object(forKey: osis as NSString) { book = had.book } else {
            guard let read = try? JSONDecoder().decode(Book.self, from: packs.file("\(osis).json")) else { return nil }
            kept.books.setObject(.init(read), forKey: osis as NSString)
            book = read
        }
        let verse = a.number(of: v) - 1
        guard book.chapters.indices.contains(p.chapter - 1), book.chapters[p.chapter - 1].indices.contains(verse) else { return nil }
        switch book.chapters[p.chapter - 1][verse] {
        case .none: return nil
        case .verse(let ts): return NavesRow(listing: .verse(ts.map { book.topics[$0].topic }))
        case .passages(let ps):
            // One entry for each range, with every subject that lists it.
            var out: [(span: NoteSpan, topics: [NavesRow.Topic])] = []
            for p in ps {
                let span = NoteSpan(from: p[1], to: p[2]), topic = book.topics[p[0]].topic
                if let k = out.firstIndex(where: { $0.span == span }) { out[k].topics.append(topic) } else { out.append((span, [topic])) }
            }
            return NavesRow(listing: .passages(out))
        }
    }

    /// The same, only where no theme reaches the verse.
    @MainActor static func row(_ v: Int, in a: Atlas) async -> NavesRow? {
        let index = await ThemeIndex.of(a)
        let reach = themeless ?? Task.detached(priority: .userInitiated) { try? Themeless(index) }
        themeless = reach
        let known = await reach.value
        return await Task.detached(priority: .userInitiated) { known?.holds(v) == true ? listed(v, in: a) : nil }.value
    }
}
