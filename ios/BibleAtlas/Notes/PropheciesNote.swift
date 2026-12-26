// Prophecy and fulfilment (web/src/ui/extras/prophecies). A pair the New Testament
// itself calls fulfilled is Scripture's own claim and shows at every level. A pair
// only Christian writers name is commentary: it shows only at Deep, once the
// commentary notice has been finished, and so do the writers' own words.

import SwiftUI

struct PropheciesNote: VerseNote {
    let id = "prophecies", title = BibleNote.prophecies.title
    let depth = Depth.simple, group = NoteGroup.bible

    /// At Deep it can say more once commentary is open, so ask again then.
    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? {
        let how = NoteReading(depth: depth, isOpen: Commentary.shared.isOpen)
        return (try? await BibleNotes.shared.prophecies(atlas))?.line(v, how, atlas)
    }

    func page(_ v: Int) -> AnyView { AnyView(BibleNotePage(note: .prophecies, verse: v)) }
}

struct Prophecies: Sendable {
    struct File: Decodable { let format: Int, pairs: [[Int]] }

    struct Pair: Sendable {
        /// Its place in the file of evidence.
        let i: Int
        let old: ClosedRange<Int>, new: ClosedRange<Int>
        /// The New Testament says so in its own words.
        let isSaid: Bool
        /// How many writers state it.
        let writers: Int
    }

    let pairs: [Pair]
    private var at: [Int: [Pair]] = [:]

    init(_ f: File, _ atlas: Atlas) {
        pairs = f.format != 1 ? [] : f.pairs.enumerated().compactMap { i, r in
            guard r.count == 6, r.prefix(4).allSatisfy({ (0..<atlas.n).contains($0) }), r[0] <= r[1], r[2] <= r[3] else { return nil }
            return Pair(i: i, old: r[0]...r[1], new: r[2]...r[3], isSaid: r[4] == 1, writers: r[5])
        }
        for p in pairs { for v in [p.old, p.new].joined() { at[v, default: []].append(p) } }
    }

    /// Whether the pairs only writers name are shown.
    static func showsWriters(_ how: NoteReading) -> Bool { how.depth >= .deep && how.isOpen }

    /// The pairs of a verse: the New Testament's own first, then by how many writers state them.
    func on(_ v: Int, _ how: NoteReading) -> [Pair] {
        (at[v] ?? []).filter { $0.isSaid || Self.showsWriters(how) }
            .sorted { ($0.isSaid ? 0 : 1, -$0.writers, $0.i) < ($1.isSaid ? 0 : 1, -$1.writers, $1.i) }
    }

    /// "Fulfilled in Matthew 1:23", "Fulfilling Isaiah 7:14 and 2 more".
    func line(_ v: Int, _ how: NoteReading, _ atlas: Atlas) -> String? {
        let old = !atlas.isNewTestament(v)
        let names = QuoteLinks.distinct(on(v, how).map { old ? $0.new : $0.old }).map { atlas.name($0.lowerBound, $0.upperBound) }
        guard !names.isEmpty else { return nil }
        for n in stride(from: min(names.count, 3), through: 1, by: -1) {
            let said = (old ? "Fulfilled in " : "Fulfilling ") + (n < names.count ? "\(names.prefix(n).joined(separator: ", ")) and \(names.count - n) more" : pieceList(names))
            if said.utf16.count <= 70 || n == 1 { return said }
        }
        return nil
    }
}

/// The New Testament's own words for a pair, and the writers who state it.
struct ProphecyEvidence: Decodable, Sendable {
    struct File: Decodable { let notes: [ProphecyEvidence] }

    struct Cite: Decodable, Sendable {
        let by: String, work: String, when: String, quote: String, url: String, read: String, retrieved: String
        let on: [Int]
        let edition: String?, label: String?

        func shown(_ atlas: Atlas) -> WriterCite {
            WriterCite(quote: "“\(quote)”", credit: "\(by), \(work) (\(when)), on \(atlas.name(on[0], on[1]))\(edition.map { ", \($0)" } ?? "")\(label.map { "; shown on the linked page as \($0)" } ?? ""). Read in \(read), \(retrieved).", url: url)
        }
    }

    struct Says: Decodable, Sendable {
        let verse: Int, words: String
        init(from d: Decoder) throws {
            var c = try d.unkeyedContainer()
            verse = try c.decode(Int.self)
            words = try c.decode(String.self)
        }
    }

    let says: Says?
    let cites: [Cite]
}

enum PropheciesPage {
    static let source = "From the Berean Standard Bible, and at Deep the words of Matthew Henry, John Calvin and the Church Fathers in the Catena Aurea (all public domain)."

    /// "widely agreed", "commonly held", "some interpreters": by how many writers say so.
    static func strength(_ writers: Int) -> String { writers >= 3 ? "widely agreed" : writers == 2 ? "commonly held" : "some interpreters" }

    static func blocks(_ v: Int, _ how: NoteReading, _ atlas: Atlas, words: Bool) async throws -> [NoteBlock] {
        let all = try await BibleNotes.shared.prophecies(atlas)
        let notes = (try? await BibleNotes.shared.prophecyNotes()) ?? []
        let texts = words && how.depth >= .deep ? await BibleNotes.texts(of: all.on(v, how).flatMap { [$0.old.lowerBound, $0.new.lowerBound] }, in: atlas) : nil
        return build(v, how, all, notes, atlas, texts)
    }

    static func build(_ v: Int, _ how: NoteReading, _ all: Prophecies, _ notes: [ProphecyEvidence], _ atlas: Atlas, _ texts: NoteTexts?) -> [NoteBlock] {
        let pairs = all.on(v, how), deep = how.depth >= .deep
        guard !pairs.isEmpty else { return [] }
        let who = pairs.contains(where: \.isSaid) ? "The New Testament says" : "Christian writers say"
        var out: [NoteBlock] = [.lead(atlas.isNewTestament(v) ? "\(who) this fulfils an older passage." : "\(who) this was fulfilled.")]
        for p in pairs {
            out.append(.card(PassageText.card(p.old.lowerBound, p.old.upperBound, notes: ["The prophecy"], kind: .fulfil, atlas, deep ? texts : nil)))
            out.append(.card(PassageText.card(p.new.lowerBound, p.new.upperBound, notes: ["Its fulfilment"], kind: .fulfil, atlas, deep ? texts : nil)))
            guard notes.indices.contains(p.i) else { continue }
            let n = notes[p.i]
            if let s = n.says { out.append(.says(verse: s.verse, name: atlas.label(s.verse), words: "“\(s.words)”")) }
            guard deep, !n.cites.isEmpty else { continue }
            if how.isOpen {
                out.append(.writers("Christian writers who say so: \(p.writers) \(p.writers == 1 ? "writer" : "writers") (\(strength(p.writers)))", n.cites.map { $0.shown(atlas) }))
            } else {
                out.append(.closed(line: "Christian writers also name this fulfilment.", key: "Show what they wrote"))
            }
        }
        if how.depth >= .study { out.append(every(all, how, atlas)) }
        if deep, how.isOpen { out.append(.commentaryFoot) }
        out.append(.source(source))
        return out
    }

    /// Every pair, by the book of its prophecy.
    private static func every(_ all: Prophecies, _ how: NoteReading, _ atlas: Atlas) -> NoteBlock {
        let shown = Prophecies.showsWriters(how) ? all.pairs : all.pairs.filter(\.isSaid)
        var books: [(book: Int, items: [NoteItem])] = []
        for p in shown {
            let b = Int(atlas.verseBook[p.old.lowerBound])
            func go(_ r: ClosedRange<Int>) -> WriterRun { .verses(r.lowerBound, r.upperBound, atlas.name(r.lowerBound, r.upperBound)) }
            let item = NoteItem(runs: [go(p.old), .words(" fulfilled in "), go(p.new)])
            if let k = books.firstIndex(where: { $0.book == b }) { books[k].items.append(item) } else { books.append((b, [item])) }
        }
        return .list("Every prophecy and fulfilment here (\(shown.count))", books.map { NoteList(heading: atlas.books[$0.book].name, items: $0.items) })
    }
}
