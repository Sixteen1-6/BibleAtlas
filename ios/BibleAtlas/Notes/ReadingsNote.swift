// Two readings: where the old copies and translations of the Bible differ, from the
// Berean Standard Bible's own footnotes. Read as the site reads it
// (web/src/ui/extras/readings/model.ts and Panel.tsx).

import SwiftUI

struct ReadingsNote: VerseNote {
    let id = "readings", title = "Two readings"
    let depth = Depth.study
    let group = NoteGroup.words

    static let lines = PieceData { _ in try ReadingsLines() }
    static let notes = PieceData { _ in try ReadingsData() }

    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? { depth < self.depth ? nil : await Self.lines.get(atlas)?.of[v] }
    func page(_ v: Int) -> AnyView { AnyView(ReadingsPage(verse: v, title: title)) }
}

// MARK: Data

struct ReadingsLines: Sendable {
    let of: [Int: String]

    private static let who = [("Some copies", true), ("An old translation", false), ("The Hebrew text", false), ("Most copies", true)]
    private static let does = [("read", "reads"), ("add", "adds"), ("leave out", "leaves out")]
    private static let long = ["other words here", "more words here", "some of these words"]

    init() throws {
        /// A verse, what the others do, who they are, the words when they are short
        /// (none for a verse only they have), how many footnotes.
        struct Row: Decodable {
            let verse: Int, kind: Int, by: Int, words: String?, count: Int
            init(from d: Decoder) throws {
                var c = try d.unkeyedContainer()
                verse = try c.decode(Int.self)
                kind = try c.decode(Int.self)
                by = try c.decode(Int.self)
                words = try c.decodeNil() ? nil : c.decode(String.self)
                count = try c.decode(Int.self)
            }
        }
        struct File: Decodable { let lines: [Row] }
        var out: [Int: String] = [:]
        let lines = try Atlas.piece("extras/readings.json", File.self).lines
        for r in lines where r.kind == ReadingsData.printed { out[r.verse] = "Old copies and translations differ \(r.count > 1 ? "in \(r.count) places" : "here")" }
        for r in lines where Self.who.indices.contains(r.by) && Self.does.indices.contains(r.kind) {
            let (who, many) = Self.who[r.by], (does, doesOne) = Self.does[r.kind]
            let what = r.words.map { $0.isEmpty ? Self.long[r.kind] : "“\($0)”" } ?? (r.kind == ReadingsData.lacks ? "this passage" : "this verse")
            out[r.verse] = "\(who) \(many ? does : doesOne) \(what)\(r.count > 1 ? " and \(r.count - 1) more" : "")"
        }
        of = out
    }
}

struct ReadingsData: Sendable {
    /// What the other texts do: read otherwise (0), add words, or leave words out.
    static let adds = 1, lacks = 2
    /// On a line: a footnote given whole, as printed, since the build does not read it into parts.
    static let printed = 3

    struct Other: Decodable, Sendable {
        let k: Int
        let who: [String]
        /// The wording, or more than one the footnote offers.
        let q: [String]
        /// The verse the words make, when this Bible leaves it out.
        let n: Int?
        /// Where words they leave out stand in the verse, counted as the browser counts.
        let m: [Int]?
        /// The passage they leave out.
        let p: [Int]?
    }

    struct Note: Decodable, Sendable {
        /// The verse the footnote is on, and where in it.
        let on: Int, at: Int?
        /// The texts this Bible follows here, and whether it is only close to them.
        let follows: [String], near: Bool
        /// The footnote calls this Bible's wording a probable one.
        let likely: Bool
        /// None in a footnote given as printed.
        let others: [Other]
        let foot: String
        /// With a footnote given as printed: its short names, and what each stands for.
        let names: [[String]]?
        var isPrinted: Bool { others.isEmpty }
    }

    let notes: [Int: [Note]]

    init() throws {
        struct File: Decodable { let notes: [String: [Note]] }
        notes = Dictionary(try Atlas.piece("extras/readings/notes.json", File.self).notes.compactMap { k, v in Int(k).map { ($0, v) } }) { $1 }
    }

    /// A verse left to a footnote (Matthew 17:21) is told from the verse the footnote is on.
    static func byVerse(_ notes: [Note]) -> [(on: Int, notes: [Note])] {
        var out: [(on: Int, notes: [Note])] = []
        for n in notes {
            if let i = out.firstIndex(where: { $0.on == n.on }) { out[i].notes.append(n) } else { out.append((n.on, [n])) }
        }
        return out
    }
}

// MARK: The site's sentences

enum ReadingsWords {
    static let source = "From the Berean Standard Bible’s own footnotes, public domain."
    static let here = "In this Bible", there = "In other texts", original = "The original words"

    static func letter(_ i: Int) -> String { String(UnicodeScalar(UInt8(97 + i % 26))) }

    static func lead(_ notes: [ReadingsData.Note], on verse: Int) -> String {
        if notes[0].others.contains(where: { $0.p != nil }) { return "Some old copies of the Bible do not have this passage." }
        if notes.contains(where: { $0.on != verse && $0.isPrinted }) { return "The old copies of the Bible differ on this passage." }
        return "The old copies and translations of this verse differ in \(notes.count == 1 ? "one place" : "\(notes.count) places")."
    }

    static let says = "The footnote says"
    /// "TR: the Greek text behind the KJV · LXX: the old Greek translation"
    static func key(_ n: ReadingsData.Note) -> String? {
        let all = (n.names ?? []).filter { $0.count == 2 }.map { "\($0[0]): \($0[1])" }
        return all.isEmpty ? nil : all.joined(separator: " · ")
    }

    static func printed(_ n: Int) -> String { n == 1 ? "The footnote as printed" : "The footnotes as printed" }

    /// Whose wording this Bible has here, where the footnote says.
    static func follows(_ n: ReadingsData.Note) -> String? {
        if n.likely { return "The translators call this the probable wording." }
        return n.follows.isEmpty ? nil : "\(n.near ? "Close to" : "As in") \(pieceList(n.follows))."
    }

    static func heading(_ o: ReadingsData.Other, _ a: Atlas) -> String {
        if let p = o.p { return "Leave out \(a.pieceName(p[0], to: p[1]))" }
        if o.k == ReadingsData.lacks { return o.q.isEmpty ? "Leave out this verse" : "Leave out these words" }
        if o.k == ReadingsData.adds { return o.n.map { "Add verse \($0)" } ?? "Add these words" }
        return "Read"
    }

    static func quoted(_ q: String) -> String { "“\(q.replacingOccurrences(of: "“", with: "‘").replacingOccurrences(of: "”", with: "’"))”" }
    static func whose(_ o: ReadingsData.Other) -> String { "In \(pieceList(o.who))." }

    enum Piece: Equatable {
        case letter(Int)
        /// Words, and whether other texts leave them out.
        case words(String, isMarked: Bool)
    }

    /// The verse with each footnote's letter where it stands.
    static func pieces(_ text: String, _ notes: [ReadingsData.Note]) -> [Piece] {
        let u = Array(text.utf16)
        let spans = notes.flatMap { $0.others.compactMap(\.m) }
        let cuts = Set([0, u.count] + spans.flatMap { $0 } + notes.compactMap(\.at)).filter { $0 <= u.count }.sorted()
        var out: [Piece] = []
        for (i, from) in cuts.enumerated() {
            for (k, n) in notes.enumerated() where n.at == from { out.append(.letter(k)) }
            guard i + 1 < cuts.count else { break }
            let to = cuts[i + 1]
            out.append(.words(String(decoding: u[from..<to], as: UTF16.self), isMarked: spans.contains { $0[0] <= from && to <= $0[1] }))
        }
        return out
    }
}

// MARK: The page

private struct ReadingsPage: View {
    @PageDepth private var depth
    let verse: Int
    let title: String
    @Environment(AppModel.self) private var app
    @State private var notes: [ReadingsData.Note]?
    @State private var failed = false

    var body: some View {
        NotePage(verse: verse, title: title, source: notes == nil ? nil : ReadingsWords.source) {
            if let notes { found(notes) } else { WaitingPiece(failed: failed) }
        }
        .task {
            notes = await ReadingsNote.notes.get(app.atlas)?.notes[verse]
            failed = notes == nil
        }
    }

    @ViewBuilder private func found(_ notes: [ReadingsData.Note]) -> some View {
        LeadPiece(ReadingsWords.lead(notes, on: verse))
        ForEach(ReadingsData.byVerse(notes), id: \.on) { on, ns in
            here(on, ns)
            VStack(alignment: .leading, spacing: 14) {
                side(ReadingsWords.there)
                ForEach(ns.indices, id: \.self) { i in
                    if i > 0 { Color("Hairline").frame(height: 1) }
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        if ns[i].at != nil { mark(i) }
                        VStack(alignment: .leading, spacing: 14) {
                            if ns[i].isPrinted { whole(ns[i]) }
                            ForEach(ns[i].others.indices, id: \.self) { other(ns[i].others[$0]) }
                        }
                    }
                }
            }
            .noteCard()
        }
        if depth >= .deep {
            // One given whole above is not given twice.
            let parted = notes.filter { !$0.isPrinted }
            if !parted.isEmpty { HeadingPiece(ReadingsWords.printed(parted.count)) }
            ForEach(parted.indices, id: \.self) { HintPiece("\(app.atlas.label(parted[$0].on)): \(parted[$0].foot)") }
            HeadingPiece(ReadingsWords.original)
            VersePiece(notes[0].on)
        }
    }

    private func side(_ s: String) -> some View {
        Text(s).font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityAddTraits(.isHeader)
    }

    private func mark(_ i: Int) -> some View {
        Text(ReadingsWords.letter(i)).font(.subheadline.weight(.bold)).foregroundStyle(Color.accentColor).accessibilityLabel("Footnote \(ReadingsWords.letter(i))")
    }

    /// The verse in this Bible, the place marked. A tap opens it on the page.
    private func here(_ on: Int, _ ns: [ReadingsData.Note]) -> some View {
        let text = app.atlas.bsb[on]
        return Button { app.open(verse: on) } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text(ReadingsWords.here).font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted"))
                Text(app.atlas.label(on)).font(.headline).foregroundStyle(Color("LinkBlue"))
                Group {
                    if text.isEmpty { Text(omittedVerse).foregroundStyle(Color("Muted")) } else { Text(marked(text, ns)).accessibilityLabel(text).foregroundStyle(Color("Ink")) }
                }
                .scripture(scale: 0.85)
                ForEach(ns.indices, id: \.self) { i in
                    if let s = ReadingsWords.follows(ns[i]) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            if ns.count > 1 { mark(i) }
                            Text(s).font(.subheadline).foregroundStyle(Color("Muted"))
                        }
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .noteCard()
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens it on the page")
    }

    private func marked(_ text: String, _ ns: [ReadingsData.Note]) -> AttributedString {
        var out = AttributedString()
        for p in ReadingsWords.pieces(text, ns) {
            switch p {
            case .letter(let i):
                // Joined to the word before it, so that it never starts a line alone.
                var s = AttributedString("\u{2060}\(ReadingsWords.letter(i))")
                s.font = .footnote.bold()
                s.baselineOffset = 6
                s.foregroundColor = Color.accentColor
                out += s
            case .words(let w, let isMarked):
                var s = AttributedString(w)
                if isMarked { s.backgroundColor = Color("AccentSoft") }
                out += s
            }
        }
        return out
    }

    private func whole(_ n: ReadingsData.Note) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ReadingsWords.says).font(.subheadline.weight(.semibold)).foregroundStyle(Color("Ink"))
            Text(n.foot).scripture(scale: 0.85).foregroundStyle(Color("Ink"))
            if let k = ReadingsWords.key(n) { Text(k).font(.subheadline).foregroundStyle(Color("Muted")) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private func other(_ o: ReadingsData.Other) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ReadingsWords.heading(o, app.atlas)).font(.subheadline.weight(.semibold)).foregroundStyle(Color("Ink"))
            ForEach(o.q.indices, id: \.self) { i in
                (Text(i > 0 ? "or " : "").foregroundStyle(Color("Muted")) + Text(ReadingsWords.quoted(o.q[i])).foregroundStyle(Color("Ink")))
                    .scripture(scale: 0.85)
            }
            Text(ReadingsWords.whose(o)).font(.subheadline).foregroundStyle(Color("Muted"))
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
