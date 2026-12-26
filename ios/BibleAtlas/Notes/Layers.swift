// Layers of meaning: what a passage says plainly, and the meanings stacked on top
// of it, as web/src/data/layers.ts and web/src/ui/Layers.tsx have them. Every
// word here is held to the site's by LayersTests. The notes are drawn from
// Christian writers, so they open only after the commentary notice.

import Foundation
import SwiftUI

struct LayersNote: VerseNote {
    let id = "layers"
    let title = "Layers of meaning"
    let depth = Depth.simple
    let group = NoteGroup.writers
    let isCommentary = true

    /// The site's line before the notes are opened; or, on a verse that other
    /// passages' notes lead to, the first of those. The page has the others.
    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? {
        await Self.index()?.closed(v, in: atlas).first
    }

    func page(_ v: Int) -> AnyView { AnyView(LayersPage(verse: v)) }

    static func index() async -> LayerIndex? {
        await Task.detached(priority: .userInitiated) { try? LayerShelf.index.get() }.value
    }
}

/// Which passages have layers, and which verses their notes point at.
struct LayerIndex: Sendable {
    static let line = "Notes on what this passage means, drawn from Christian writers."
    static let button = "Read the notes"

    struct Mark: Sendable {
        let id: String
        let span: NoteSpan
    }
    private struct File: Decodable {
        struct Layer: Decodable { let refs: [LayerFile.Ref] }
        let id: String, v: Int, end: Int, layers: [Layer]
    }

    let passages: [Mark]
    /// By verse: the passage it is in.
    private let home: [Int: Int]
    /// By verse outside a passage: the first three whose notes point at it.
    private let from: [Int: [Int]]
    let marks: Set<Int>

    init(_ data: Data) throws {
        let all = try JSONDecoder().decode([File].self, from: data)
        var home: [Int: Int] = [:], from: [Int: [Int]] = [:]
        for (k, p) in all.enumerated() where p.v <= p.end { for v in p.v...p.end where home[v] == nil { home[v] = k } }
        for (k, p) in all.enumerated() {
            for r in p.layers.flatMap(\.refs) where r.s <= r.e {
                for v in r.s...r.e where home[v] == nil && from[v]?.last != k && (from[v]?.count ?? 0) < 3 { from[v, default: []].append(k) }
            }
        }
        passages = all.map { Mark(id: $0.id, span: NoteSpan(from: $0.v, to: $0.end)) }
        self.home = home
        self.from = from
        marks = Set(all.map(\.v))
    }

    func passage(at v: Int) -> Mark? { home[v].map { passages[$0] } }

    /// The first verses of the passages elsewhere whose notes lead to this one.
    func leading(to v: Int) -> [Int] { (from[v] ?? []).map { passages[$0].span.from } }

    static func leads(_ from: Int, _ atlas: Atlas) -> String { "\(atlas.label(from)) has layers of meaning that lead here" }

    /// What a verse shows before its notes are opened.
    func closed(_ v: Int, in atlas: Atlas) -> [String] {
        home[v] != nil ? [Self.line] : leading(to: v).map { Self.leads($0, atlas) }
    }
}

/// The site's files, as they are.
enum LayerFile {
    struct Ref: Decodable { let s: Int, e: Int, arc: Bool }

    struct Cite: Decodable {
        let writer: String, about: String?, named: String, work: String, written: String, edition: String?
        let on: String?, at: String?, part: String
        let read_from: String, label: String?, read_on: String?, checked: String?
        let url: String, shelf: String
    }

    struct Layer: Decodable {
        let kind: String, strength: String, text: String, evidence: String?
        let refs: [Ref]
        let words: [[Int]]
        let cites: [Cite]?
        let draft: Bool?
    }

    struct Passage: Decodable {
        let id: String, v: Int, end: Int, source: String
        let reviewed_by: [String]
        let draft: Bool
        let layers: [Layer]
    }
}

/// One note, ready to be shown.
struct LayerCard: Sendable {
    let kind: String, about: String?, strength: String
    /// Only in a preview build of the data; the site marks it too.
    let isDraft: Bool
    let text: String
    let refs: [PassageKey]
    /// At Study: its Hebrew or Greek words, each once.
    let roots: [Int]
    /// At Deep: what is behind it, who wrote it, and where to say it is wrong.
    let evidence: String?
    let credits: [[CreditRun]]
    let correction: String
}

/// A passage's notes.
struct LayerPassage: Sendable {
    let cards: [LayerCard]
    /// The one that shows first.
    let lead: Int
    let isDraft: Bool
    private let source: String
    private let reviewed: [String]

    /// What the page shows. At Simple one note, and the others under it when they are
    /// asked for, so that the one that was read stays where it is.
    func shown(all: Bool, _ depth: Depth) -> [LayerCard] {
        guard depth < .study, cards.indices.contains(lead) else { return cards }
        return [cards[lead]] + (all ? cards.indices.filter { $0 != lead }.map { cards[$0] } : [])
    }

    /// Said of them all, at Deep.
    func about(_ shown: [LayerCard]) -> String {
        "\(source) Each note names the writers it rests on, with a link to read each one. "
            + (reviewed.isEmpty ? "" : "Reviewed by \(reviewed.joined(separator: " and ")). ")
            + "Every quotation of four or more words is checked against the BSB when the data is built."
            + (shown.contains { $0.refs.contains { $0.quote != nil } } ? " A “ on a link marks a direct quotation, as the BSB’s own footnotes show it." : "")
    }

    init(_ p: LayerFile.Passage, _ quotes: LayerQuotes, _ atlas: Atlas) {
        let here = NoteSpan(from: p.v, to: p.end)
        cards = p.layers.map { LayerCard($0, on: here, id: p.id, quotes, atlas) }
        // The first deeper one that is widely agreed, or else the first deeper one.
        let deeper = p.layers.indices.filter { p.layers[$0].kind != "plain meaning" }
        lead = deeper.first { p.layers[$0].strength == "widely agreed" } ?? deeper.first ?? 0
        isDraft = p.draft
        source = p.source
        reviewed = p.reviewed_by
    }
}

extension LayerCard {
    private static let kinds: [String: (name: String, about: String)] = [
        "plain meaning": ("Plain meaning", "What the passage says in its own setting"),
        "quotation": ("Quotation", "Another passage quotes these words"),
        "allusion": ("Allusion", "Another passage borrows these words or images without saying so"),
        "wordplay": ("Wordplay", "A play on Hebrew or Greek words that English can hide"),
        "name meaning": ("Name", "What a name means, and why it matters here"),
        "pattern": ("Pattern", "A story shape or image that repeats elsewhere"),
        "irony": ("Irony", "Words that mean more than the speaker knows"),
        "fulfillment": ("Fulfillment", "A promise or picture that comes true later"),
        "setting": ("Setting", "Background that changes how the passage reads"),
    ]

    init(_ l: LayerFile.Layer, on here: NoteSpan, id: String, _ quotes: LayerQuotes, _ atlas: Atlas) {
        kind = Self.kinds[l.kind]?.name ?? l.kind
        about = Self.kinds[l.kind]?.about
        strength = l.strength
        isDraft = l.draft ?? false
        text = NoteText.smart(l.text)
        let spans = l.refs.map { NoteSpan(from: $0.s, to: $0.e) }
        // The passage itself needs no key; the others are where the note leads.
        refs = zip(l.refs, spans).filter { !(here.contains($1.from) && here.contains($1.to)) }.map { r, s in
            PassageKey(span: s, quote: quotes.quote(s, among: [here] + spans, atlas), isDashed: !r.arc)
        }
        var seen = Set<String>()
        roots = l.words.compactMap { $0.count > 2 && seen.insert(atlas.lemmas.word[$0[2]]).inserted ? $0[2] : nil }
        evidence = l.evidence.flatMap { $0.isEmpty ? nil : NoteText.behind("Behind this note", $0) }
        credits = LayerCredits.lines(l.cites ?? [])
        let place = atlas.label(here.from)
        correction = NoteText.correction(
            title: "Layer: \(place), \(kind)",
            body: "Passage: \(place) (\(id))\nLayer: \(l.kind), \(l.strength)\n\n> \(l.text)\n\nWhat should change, and why (a verse, a footnote or a source helps):\n"
        )
    }
}

/// Who wrote what a note rests on: the writer and who he was, the work and its
/// date, the place in it, where the app read it and when.
enum LayerCredits {
    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    /// "2026-10-20" as "20 October 2026".
    private static func date(_ iso: String) -> String {
        let p = iso.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 && (1...12).contains(p[1]) ? "\(p[2]) \(months[p[1] - 1]) \(p[0])" : iso
    }

    private static func when(_ c: LayerFile.Cite) -> String {
        if let read = c.read_on { return "retrieved \(date(read))" }
        return "checked against the source by \(date(c.checked ?? "")); the date it was read was not recorded"
    }

    /// "Genesis 2:7", "2:7" when the book is the one before.
    private static func short(_ on: String, after first: String) -> String {
        func book(_ s: String) -> String { s.replacing(/\s+\d+(:[\d\-]+)?(-[\d:]+)?$/, with: "") }
        let b = book(on)
        return b == book(first) ? String(on.dropFirst(b.count + 1)) : on
    }

    /// Cites of one writer, work and date are one line, in the order the note has them.
    static func lines(_ cites: [LayerFile.Cite]) -> [[CreditRun]] {
        func same(_ a: LayerFile.Cite, _ b: LayerFile.Cite) -> Bool {
            func some(_ s: String?) -> Bool { !(s ?? "").isEmpty }
            return a.writer == b.writer && a.work == b.work && a.written == b.written && a.read_from == b.read_from && a.label == b.label
                && when(a) == when(b) && !some(a.at) && !some(b.at) && some(a.on) && some(b.on)
        }
        var groups: [[LayerFile.Cite]] = []
        for c in cites {
            if let k = groups.firstIndex(where: { same($0[0], c) }) { groups[k].append(c) } else { groups.append([c]) }
        }
        return groups.map(line)
    }

    private static func line(_ g: [LayerFile.Cite]) -> [CreditRun] {
        let c = g[0], about = c.about.map { " (\($0))" } ?? ""
        let ons = g.compactMap(\.on).filter { !$0.isEmpty }
        var place = c.part
        if g.count > 1 {
            place = "on \(ons[0])"
            for (i, o) in ons.dropFirst().enumerated() { place += (i == ons.count - 2 ? " and " : ", ") + short(o, after: ons[0]) }
        }
        var out: [CreditRun] = switch c.named {
        case "unnamed": [.about(c.writer.prefix(1).uppercased() + c.writer.dropFirst(), shelf: c.shelf), .words(", \(c.work)")]
        case "attributed": [.words("\(c.work), printed without a writer's name and generally credited to "), .about(c.writer, shelf: c.shelf), .words(about)]
        default: [.about(c.writer, shelf: c.shelf), .words("\(about), \(c.work)")]
        }
        out.append(.words("\(c.edition.map { ", \($0)" } ?? ""), \(c.written), \(place). Read on \(c.read_from)\(c.label.map { ", which labels it “\($0)”" } ?? ""); \(when(c)). "))
        if g.count == 1 { return out + [.page("Read it there ›", url: c.url)] }
        out.append(.words("Read them there: "))
        for (i, x) in g.enumerated() {
            if i > 0 { out.append(.words(", ")) }
            out.append(.page("\(i == 0 ? x.on ?? "" : short(x.on ?? "", after: ons[0])) ›", url: x.url))
        }
        return out
    }
}

/// The quotations the BSB's own footnotes show (extras/quotes.json), to mark the
/// links in a note that are one. Echoes never count.
struct LayerQuotes: Sendable {
    private struct File: Decodable { let format: Int, links: [[Int]] }
    private let new: [Int: [NoteSpan]]
    private let old: [Int: [NoteSpan]]

    init(_ data: Data) throws {
        let f = try JSONDecoder().decode(File.self, from: data)
        guard f.format == 1 else { throw AtlasError("quotes.json has a format this app does not read") }
        var new: [Int: [NoteSpan]] = [:], old = new
        for l in f.links where l.count == 5 && l[4] == 0 && l[0] <= l[1] && l[2] <= l[3] {
            for v in l[0]...l[1] { new[v, default: []].append(NoteSpan(from: l[2], to: l[3])) }
            for v in l[2]...l[3] { old[v, default: []].append(NoteSpan(from: l[0], to: l[1])) }
        }
        self.new = new
        self.old = old
    }

    /// "Quotes Psalm 8:2" or "Quoted in Matthew 21:16", when the other side is among these passages.
    func quote(_ s: NoteSpan, among: [NoteSpan], _ atlas: Atlas) -> String? {
        guard s.from <= s.to else { return nil }
        let isNew = !atlas.books[Int(atlas.verseBook[s.from])].isOldTestament
        var seen = Set<NoteSpan>(), names: [String] = []
        for v in s.from...s.to {
            for other in (isNew ? new : old)[v] ?? [] where among.contains(where: { $0.from <= other.to && other.from <= $0.to }) && seen.insert(other).inserted {
                names.append(atlas.label(other))
            }
        }
        return names.isEmpty ? nil : "\(isNew ? "Quotes" : "Quoted in") \(pieceList(names))"
    }
}

/// The notes in the app: which passages, then a chapter's notes at a time.
enum LayerShelf {
    private static let packs = NotePacks("layers")
    static let index = ReadOnce { try LayerIndex(packs.file("layers-index.json")) }
    private static let quotes = ReadOnce { try LayerQuotes(Data(contentsOf: Atlas.folder.appendingPathComponent("extras/quotes.json"))) }

    /// The passages of one of the site's chapter files.
    static func passages(in p: Place, _ atlas: Atlas) throws -> [LayerFile.Passage] {
        try JSONDecoder().decode([LayerFile.Passage].self, from: packs.file("layers/\(atlas.books[p.book].osis).\(p.chapter).json"))
    }

    static func passage(_ m: LayerIndex.Mark, _ atlas: Atlas) throws -> LayerPassage {
        guard let p = try passages(in: atlas.place(of: m.span.from), atlas).first(where: { $0.id == m.id }) else { throw AtlasError("The notes have no \(m.id)") }
        return LayerPassage(p, try quotes.get(), atlas)
    }
}
