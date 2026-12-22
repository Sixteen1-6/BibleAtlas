// Study notes: what Bible scholars note about a verse and the passage around
// it, as web/src/ui/extras/notes.extra.tsx and notes/ have them. Always shown
// as these scholars' notes, never as the app's own claim, or as Scripture.

import SwiftUI

struct StudyNotesNote: VerseNote {
    let id = "notes", title = "Study notes"
    let depth = Depth.study, group = NoteGroup.writers, isCommentary = true

    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? {
        guard depth >= self.depth else { return nil }
        return await Task.detached(priority: .userInitiated) { try? StudyNotes.index.get().line(v, atlas) }.value
    }

    func page(_ v: Int) -> AnyView { AnyView(StudyNotesPage(verse: v)) }
}

/// A piece of a note.
enum StudyRun: Sendable {
    case words(String), italics(String)
    case verses(Int, Int, String)
}

enum StudyBlock: Sendable {
    case words([StudyRun])
    case list([[StudyRun]], numbered: Bool)
}

enum StudyNotes {
    static let source = "Study notes from the Aquifer Open Study Notes by Mission Mutual, adapted from the Tyndale Open Study Notes by Tyndale House Publishers, CC BY-SA 4.0."
    static let index = ReadOnce { try StudyNotesIndex(StudyPacks.list("notes.json")) }

    /// One note on a verse: what it is on, and its words.
    struct Note: Sendable, Identifiable {
        let id: Int
        /// The number the source gives it.
        let number: String
        /// "this verse", or "verses 6–8".
        let on: String
        /// "On this verse", where the page needs to say so.
        let heading: String?
        let blocks: [StudyBlock]
    }

    /// Everything the page shows.
    struct Page: Sendable {
        /// What is said before the commentary notice.
        let closed: (line: String, button: String)
        let lead: String
        /// On the verse itself, then on the passage around it, narrowest first.
        let own: [Note], wide: [Note]
        let version: String

        /// At Study the narrowest passage note is open; at Deep all are.
        func isOpen(_ k: Int, _ depth: Depth) -> Bool { depth == .deep || (depth == .study && k == 0) }

        var facts: [StudyFact] {
            [
                StudyFact("Written by", "Bible scholars at Tyndale House Publishers, as the Tyndale Open Study Notes (2023)"),
                StudyFact("Adapted by", "Mission Mutual, in plain English, as the Aquifer Open Study Notes\(version.isEmpty ? "" : ", version \(version)") (2026)"),
                StudyFact("How matched", "Each note names the passage it is about. A note on up to three verses shows with each of them; a longer passage’s note shows with every verse in it."),
                StudyFact("Changed here", "Shown as plain text: links, empty headings and styling are left out. Verse names that the Berean Standard Bible numbers differently are left as plain words. Where a note points to one of Tyndale’s theme notes, profiles or book introductions, which this app does not include, its words are kept as written."),
                StudyFact("Note numbers", (own + wide).map(\.number).filter { !$0.isEmpty }.joined(separator: ", ")),
            ]
        }
    }

    static func page(_ v: Int, in atlas: Atlas) throws -> Page {
        let i = try index.get(), h = i.hits(v, atlas), osis = atlas.books[Int(atlas.verseBook[v])].osis
        var files: [Int: [Any]] = [:]
        func note(_ x: StudyNotesIndex.Hit, heading: Bool) throws -> Note {
            let k = x.i / 32 // NOTES in crates/atlas-cli/src/shards.rs
            let file = try files[k] ?? (StudyPacks.notes.json("extras/notes/\(osis)/\(k).json") as? [Any] ?? [])
            files[k] = file
            guard file.indices.contains(x.i % 32), let n = file[x.i % 32] as? [String: Any], let blocks = n["b"] as? [[Any]] else { throw AtlasError("A study note could not be read") }
            let on = WriterNote.name(x.from, x.to, from: v, atlas)
            return Note(id: x.i, number: n["id"] as? String ?? "", on: on, heading: heading ? "On \(on)" : nil, blocks: blocks.compactMap(block))
        }
        return Page(
            closed: i.closed(v, atlas),
            lead: "What Bible scholars note about \(h.own.isEmpty ? "the passage around this verse" : "this verse"), \(atlas.label(v)). These are their notes, written to help, not the words of the Bible.",
            own: try h.own.map { try note($0, heading: h.own.count > 1 || $0.from != $0.to) },
            wide: try h.wide.map { try note($0, heading: false) },
            version: i.version
        )
    }

    private static func block(_ b: [Any]) -> StudyBlock? {
        guard b.count == 2, let kind = b[0] as? String else { return nil }
        if kind == "p" { return (b[1] as? [Any]).map { .words($0.compactMap(run)) } }
        return (b[1] as? [[Any]]).map { .list($0.map { $0.compactMap(run) }, numbered: kind == "ol") }
    }

    private static func run(_ r: Any) -> StudyRun? {
        if let s = r as? String { return .words(s) }
        guard let r = r as? [Any] else { return nil }
        if r.count == 1, let s = r[0] as? String { return .italics(s) }
        guard r.count == 3, let from = r[0] as? Int, let to = r[1] as? Int, let s = r[2] as? String else { return nil }
        return .verses(from, to, s)
    }

    static func set(_ runs: [StudyRun]) -> AttributedString {
        runs.reduce(into: AttributedString()) { out, r in
            switch r {
            case .words(let s): out += AttributedString(s)
            case .italics(let s):
                var i = AttributedString(s)
                i.inlinePresentationIntent = .emphasized
                out += i
            case .verses(let from, let to, let s): out += WriterText.set([.verses(from, to, s)], cut: false)
            }
        }
    }
}

/// notes.json: the verses of every note, in order.
struct StudyNotesIndex: Sendable {
    struct Hit: Sendable {
        /// Its place in the book.
        let i: Int
        let from: Int, to: Int
    }

    let version: String
    private let from: [Int32], to: [Int32]
    /// The first note of each book, and one past the last book's.
    private let start: [Int]

    init(_ f: [String: Any]) throws {
        guard let n = f["n"] as? [Int], let per = f["per"] as? [Int] else { throw AtlasError("notes.json could not be read") }
        version = f["version"] as? String ?? ""
        var at = 0, from: [Int32] = [], to: [Int32] = []
        for k in 0..<n.count / 2 {
            at += n[2 * k]
            from.append(Int32(at))
            to.append(Int32(at + n[2 * k + 1]))
        }
        self.from = from
        self.to = to
        start = per.reduce(into: [0]) { $0.append($0.last! + $1) }
        guard start.last! <= from.count else { throw AtlasError("notes.json is cut short") }
    }

    /// The notes on a verse itself (or on up to three verses with it), and those on a
    /// wider passage around it, each narrowest first.
    func hits(_ v: Int, _ atlas: Atlas) -> (own: [Hit], wide: [Hit]) {
        let b = Int(atlas.verseBook[v])
        guard start.indices.contains(b + 1) else { return ([], []) }
        var all: [Hit] = []
        for k in start[b]..<start[b + 1] {
            if from[k] > v { break }
            if to[k] >= v { all.append(Hit(i: k - start[b], from: Int(from[k]), to: Int(to[k]))) }
        }
        all.sort { ($0.to - $0.from, $0.from, $0.i) < ($1.to - $1.from, $1.from, $1.i) }
        return (all.filter { $0.to - $0.from < 3 }, all.filter { $0.to - $0.from >= 3 })
    }

    func line(_ v: Int, _ atlas: Atlas) -> String? {
        let h = hits(v, atlas)
        guard let first = h.own.first ?? h.wide.first else { return nil }
        let many = h.own.count > 1 && h.own.allSatisfy { $0.from == first.from && $0.to == first.to }
        return "\(many ? "Study notes" : "A study note") on \(WriterNote.name(first.from, first.to, from: v, atlas))"
    }

    /// What is said before the commentary notice.
    func closed(_ v: Int, _ atlas: Atlas) -> (line: String, button: String) {
        let h = hits(v, atlas), button = h.own.count + h.wide.count > 1 ? "Show the notes" : "Show the note"
        guard let own = h.own.first else {
            return ("Bible scholars wrote \(h.wide.count > 1 ? "notes" : "a note") on the passage around this verse.", button)
        }
        let on = WriterNote.name(own.from, own.to, from: v, atlas)
        return (h.wide.isEmpty ? "Bible scholars wrote \(h.own.count > 1 ? "notes" : "a note") on \(on)." : "Bible scholars wrote notes on \(on) and the passage around it.", button)
    }
}

// MARK: The page

struct StudyNotesPage: View {
    @PageDepth private var depth
    let verse: Int
    @Environment(AppModel.self) private var app
    @State private var got: Result<StudyNotes.Page, Error>?
    @State private var tries = 0
    /// The passage notes the reader opened or closed.
    @Stays("turned") private var turned: [Int: Bool] = [:]

    var body: some View {
        NotePage(verse: verse, title: "Study notes", source: StudyNotes.source) {
            StudyLoading(got: got) { tries += 1 } content: { p in
                AfterNotice(line: p.closed.line, button: p.closed.button) { notes(p) }
            }
        }
        .opensVerses()
        .task(id: tries) {
            let v = verse, atlas = app.atlas
            got = await Task.detached(priority: .userInitiated) { Result { try StudyNotes.page(v, in: atlas) } }.value
        }
    }

    @ViewBuilder private func notes(_ p: StudyNotes.Page) -> some View {
        StudyLead(words: p.lead)
        ForEach(p.own) { n in
            VStack(alignment: .leading, spacing: 10) {
                if let h = n.heading { StudyHead(h) }
                StudyBlocks(blocks: n.blocks)
            }
            .padding(.bottom, 6)
        }
        if !p.wide.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                if !p.own.isEmpty { StudyHead("The passage around it").padding(.bottom, 10) }
                ForEach(Array(p.wide.enumerated()), id: \.element.id) { k, n in
                    StudyFold(name: "About \(n.on)", isOpen: Binding { turned[n.id] ?? p.isOpen(k, depth) } set: { turned[n.id] = $0 }) {
                        StudyBlocks(blocks: n.blocks)
                    }
                }
            }
        }
        if depth == .deep {
            StudyHead("Where these notes come from").padding(.top, 8)
            StudyFacts(rows: p.facts)
        }
    }
}

private struct StudyBlocks: View {
    let blocks: [StudyBlock]

    var body: some View {
        ForEach(blocks.indices, id: \.self) { k in
            switch blocks[k] {
            case .words(let runs): StudyWords(words: StudyNotes.set(runs))
            case .list(let items, let numbered):
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(items.indices, id: \.self) { j in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(numbered ? "\(j + 1)." : "•").scripture(scale: 0.9).foregroundStyle(Color("Muted")).accessibilityHidden(!numbered)
                            StudyWords(words: StudyNotes.set(items[j]))
                        }
                    }
                }
            }
        }
    }
}
