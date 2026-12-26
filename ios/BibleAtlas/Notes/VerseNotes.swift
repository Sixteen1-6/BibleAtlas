// Every note a verse can have, in the site's order (the `order` of each
// web/src/ui/extras/*.extra.tsx, then the id), and what they say about the
// verse in focus, found before the reader asks.
//
// Layers is not an extra on the site but a key of the verse itself, before them all.
// The site's Themes are More's own chips, its Places and Journey are the Places
// key of the bar, and its Christian writers are the Writers key.

import SwiftUI

@MainActor enum VerseNotes {
    static let all: [any VerseNote] = [
        LayersNote(),
        QuotesNote(), // 10
        OftenAskedNote(), // 11
        PropheciesNote(), // 11
        HardPassagesNote(), // 12
        FiguresNote(), // 13
        StructureNote(), // 14
        AramaicNote(), // 15
        PatternsNote(), // 15
        SeenNote(), // 15
        ReadingsNote(), // 16
        ParallelsNote(), // 20
        ToursNote(), // 28
        PeopleNote(), // 32
        WordplayNote(), // 35
        GrammarNote(), // 36
        AskNote(), // 40
        PeshittaNote(), // 40
        DictionaryNote(), // 50
        StudyNotesNote(), // 50
        CustomsNote(), // 52
    ]

    static func note(_ id: String) -> (any VerseNote)? { all.first { $0.id == id } }
}

/// A note that has something to say on a verse.
struct NoteRow: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let line: String
    let group: NoteGroup
    /// The level it opens at: the reader's own, or the first that has something to say.
    var depth = Depth.simple

    /// The title over the line, unless the line says it already: "People: Isaiah",
    /// "A study note on this verse", or "In Bible times: ..." of "Life in Bible times".
    var name: String? {
        let words = title.split(separator: " "), one = title.hasSuffix("s") ? String(title.dropLast()) : title
        let said = [one] + (words.count > 3 ? [words.dropFirst().joined(separator: " ")] : [])
        return said.contains { line.localizedCaseInsensitiveContains($0) } ? nil : title
    }
}

/// What More shows on a verse at a level.
struct VerseMore: Sendable {
    /// The strongest of the Bible's own, as whole lines before the rest.
    let lead: [NoteRow]
    let groups: [(group: NoteGroup, rows: [NoteRow])]
    let themes: [Int]
    /// What there is at every level.
    let counts: VerseCounts
    /// What each deeper level adds on this verse, where it adds something.
    let deeper: [(depth: Depth, rows: [NoteRow])]
    /// Its strongest link, where no note leads on to another passage: at every level, so a deeper one takes nothing away.
    var link: Link?
    /// The Nave's subjects of a verse no theme reaches, from Study on.
    var naves: NavesRow?

    /// What a level past the reader's own adds: its notes, and the key it adds to the bar.
    struct Step: Equatable {
        let depth: Depth
        let rows: [NoteRow]
        var tab: VerseTab?

        /// "Original words, People and Study notes"
        var names: String { VerseMore.list((tab.map { [$0 == .words ? "Original words" : "Christian writers"] } ?? []) + rows.map(\.title)) }
    }

    /// What there is past a level, level by level, and none that would open empty.
    func steps(past depth: Depth) -> [Step] {
        Depth.allCases.filter { $0 > depth }.compactMap { d in
            let rows = deeper.first { $0.depth == d }?.rows ?? []
            let tab = [VerseTab.words, .writers].first { $0.depth == d && counts.has($0) }
            return rows.isEmpty && tab == nil ? nil : Step(depth: d, rows: rows, tab: tab)
        }
    }

    /// Whole lines before the groups.
    static let leading = 2

    static func arranged(_ rows: [NoteRow]) -> (lead: [NoteRow], groups: [(group: NoteGroup, rows: [NoteRow])]) {
        let lead = Array(rows.filter { $0.group == .bible }.prefix(leading))
        let groups = NoteGroup.allCases.map { g in (g, rows.filter { r in r.group == g && !lead.contains { $0.id == r.id } }) }
        return (lead, groups.filter { !$0.1.isEmpty })
    }

    /// The quotation and the fulfilment of one other passage are one row, which opens the
    /// quotation; its page leads on to the prophecy's.
    @MainActor static func joined(_ rows: [NoteRow]) -> [NoteRow] {
        guard let q = rows.firstIndex(where: { $0.id == QuotesNote().id }), let p = rows.firstIndex(where: { $0.id == PropheciesNote().id }),
              rows[q].depth == rows[p].depth, let line = one(rows[q].line, rows[p].line) else { return rows }
        var out = rows
        out[q] = NoteRow(id: rows[q].id, title: rows[q].title, line: line, group: rows[q].group, depth: rows[q].depth)
        out.remove(at: p)
        return out
    }

    /// "Quoted and fulfilled in Matthew 1:23", of the two lines that say so apart. Nil when they name different passages.
    static func one(_ quoted: String, _ fulfilled: String) -> String? {
        for (q, f, both) in [("Quoted in ", "Fulfilled in ", "Quoted and fulfilled in "), ("Quoting ", "Fulfilling ", "Quoting and fulfilling ")] {
            guard quoted.hasPrefix(q), fulfilled.hasPrefix(f) else { continue }
            let there = quoted.dropFirst(q.count), same = fulfilled.dropFirst(f.count)
            if there == same || there.hasPrefix("\(same), echo") || there.hasPrefix("\(same), with ") { return both + there }
        }
        return nil
    }

    /// "Study notes, People and 2 more"
    static func list(_ names: [String]) -> String {
        names.count > 4 ? "\(names.prefix(3).joined(separator: ", ")) and \(names.count - 3) more" : pieceList(names)
    }
}

/// Looks up what there is on the verse in focus while the reader is still on the
/// page, so that More opens complete. The last few verses are kept.
@MainActor final class MoreFinder {
    static let shared = MoreFinder(notes: VerseNotes.all)
    /// What there is to say on a verse can change once commentary is open.
    struct Key: Hashable {
        let verse: Int, depth: Depth
        let isOpen: Bool
        @MainActor init(_ verse: Int, _ depth: Depth) {
            self.verse = verse
            self.depth = depth
            isOpen = Commentary.shared.isOpen
        }
    }

    private let notes: [any VerseNote]
    private var found: [(Key, VerseMore)] = []
    private var looking: [Key: Task<VerseMore, Never>] = [:]

    init(notes: [any VerseNote]) { self.notes = notes }

    func kept(_ v: Int, _ depth: Depth) -> VerseMore? { found.first { [key = Key(v, depth)] in $0.0 == key }?.1 }

    /// Begin, without waiting.
    func prepare(_ v: Int, depth: Depth, in atlas: Atlas) { if kept(v, depth) == nil { _ = search(v, depth, atlas) } }

    func find(_ v: Int, depth: Depth, in atlas: Atlas) async -> VerseMore {
        if let had = kept(v, depth) { return had }
        return await search(v, depth, atlas).value
    }

    private func search(_ v: Int, _ depth: Depth, _ atlas: Atlas) -> Task<VerseMore, Never> {
        let key = Key(v, depth)
        if let t = looking[key] { return t }
        let t = Task(priority: .userInitiated) {
            let more = await look(v, depth, atlas)
            looking[key] = nil
            found.append((key, more))
            if found.count > 24 { found.removeFirst() }
            return more
        }
        looking[key] = t
        return t
    }

    private func look(_ v: Int, _ depth: Depth, _ atlas: Atlas) async -> VerseMore {
        async let facts = VerseFacts.of(v, in: atlas)
        async let counts = VerseCounts.of(v, tabs: VerseItems.order, depth: depth, in: atlas)
        async let naves = Naves.row(v, in: atlas)
        // A note with nothing to say at this level is asked at the next, to know what is deeper.
        var rows = await withTaskGroup(of: (Int, NoteRow?).self) { group in
            for (i, note) in notes.enumerated() {
                group.addTask { @MainActor in
                    for d in Depth.allCases where d >= max(depth, note.depth) {
                        if let line = await note.line(v, depth: d, in: atlas) { return (i, NoteRow(id: note.id, title: note.title, line: line, group: note.group, depth: d)) }
                    }
                    return (i, nil)
                }
            }
            var out = [NoteRow?](repeating: nil, count: notes.count)
            for await (i, row) in group { out[i] = row }
            return out.compactMap { $0 }
        }
        rows = VerseMore.joined(rows)
        // The same note twice: the page of the layers leads on to the plays on words.
        if rows.contains(where: { $0.id == LayersNote().id }), rows.contains(where: { $0.id == WordplayNote().id }), await WordplayNote.isInLayers(v, atlas) {
            rows.removeAll { $0.id == WordplayNote().id }
        }
        let (lead, groups) = VerseMore.arranged(rows.filter { $0.depth == depth })
        let deeper = Depth.allCases.filter { $0 > depth }.map { d in (d, rows.filter { $0.depth == d }) }.filter { !$0.1.isEmpty }
        // The answers of Ask lead to many passages, and to none by name.
        let link = lead.allSatisfy { $0.id == AskNote().id } ? await VerseLinks.of(v, depth: depth, in: atlas).all.first : nil
        return VerseMore(lead: lead, groups: groups, themes: await facts.themes, counts: await counts, deeper: deeper, link: link, naves: await naves)
    }
}
