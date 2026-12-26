// Seen in the words: at Deep, the figures of speech a verse's own words show, where
// no writer is quoted for the place. As web/src/ui/extras/seen/model.ts and Panel.tsx.

import SwiftUI

struct SeenNote: VerseNote {
    let id = "seen", title = "Seen in the words"
    let depth = Depth.deep
    let group = NoteGroup.words
    let isCommentary = true

    nonisolated static let source = "Bible text: the BSB. Hebrew and Greek: STEPBible (CC BY 4.0). What each figure is: E. W. Bullinger, Figures of Speech Used in the Bible (1898)."
    static let has = PieceData { _ -> [UInt8] in
        struct File: Decodable { let has: String }
        return try Array(JSONDecoder().decode(File.self, from: DeepPacks.seen.file("figures-seen.json")).has.utf8)
    }
    static let files = DeepFiles<SeenFile>(DeepPacks.seen)

    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? {
        guard depth >= .deep, let (index, notes) = try? await Self.notes(v, atlas), !notes.isEmpty else { return nil }
        var names: [String] = []
        for n in notes { if let l = index.forms[n.form]?.label, !names.contains(l) { names.append(l) } }
        let line = "Seen in the words: \(names[0])\(names.count > 1 ? ", and \(names.count - 1) more" : "")"
        return DeepSay.length(line) <= 70 ? line : "Seen in the words: \(names.count) figures of speech"
    }

    func page(_ v: Int) -> AnyView { AnyView(DeepPage(verse: v, title: title) { try await Self.plan(v, $0) }) }

    static func notes(_ v: Int, _ a: Atlas) async throws -> (index: FiguresIndex, notes: [SeenFile.Note]) {
        guard let has = await has.get(a), let index = await FiguresNote.index.get(a) else { throw AtlasError("The figures could not be read") }
        guard has.indices.contains(v), has[v] != 48 else { return (index, []) }
        return try await (index, files.get("figures-seen/ch/\(a.deepChapter(v)).json").over(v, index))
    }

    static func plan(_ v: Int, _ a: Atlas) async throws -> DeepPlan {
        let (index, notes) = try await notes(v, a)
        return try await plan(notes, index, a, a.deepText(around: v))
    }

    nonisolated static func plan(_ notes: [SeenFile.Note], _ index: FiguresIndex, _ a: Atlas, _ text: DeepText) -> DeepPlan {
        let intro = DeepBlock.say("No writer is quoted here. The marked words are the Bible’s own, and they show the figure.")
        let closed = DeepClosed(line: "Figures of speech seen in this verse’s own words.", button: "Show them", source: source)
        return DeepPlan(blocks: [intro] + notes.flatMap { $0.blocks(index.forms[$0.form]!, a, text) }, closed: closed, source: source)
    }
}

struct SeenFile: Decodable, Sendable {
    struct Note: Decodable, Sendable {
        let id: String, form: String, v: Int, e: Int?
        /// The BSB's words, or for lines its own poetry lines.
        let words: [String]
        let original: [String]?, whole: Bool?
    }

    let notes: [Note]

    func over(_ v: Int, _ index: FiguresIndex) -> [Note] {
        notes.filter { $0.v <= v && v <= $0.e ?? $0.v && index.forms[$0.form] != nil && !$0.words.isEmpty }.enumerated()
            .sorted { (index.forms[$0.element.form]!.order, $0.offset) < (index.forms[$1.element.form]!.order, $1.offset) }.map(\.element)
    }
}

extension SeenFile.Note {
    func blocks(_ form: FiguresForm, _ a: Atlas, _ text: DeepText) -> [DeepBlock] {
        var out: [DeepBlock] = [.head(form.label, quiet: form.term.flatMap { $0.isEmpty || $0 == form.label ? nil : $0 }, unsure: nil, id: id), .say(form.about, .lead)]
        let lines = form.kind == "parallelism" && whole != true
        for v in self.v...max(self.v, e ?? self.v) {
            let t = a.bsb[v], mine = words.filter { DeepSay.offset(of: $0, in: t) != nil || $0.isEmpty }
            out.append(.line([.verse(v, a.deepName(v))], .ref))
            if lines, mine.count > 1 {
                // The BSB's own lines, one under another.
                out += mine.map { .say($0, .scripture) }
            } else {
                out.append(.line(whole == true ? [.words(t)] : Self.marked(t, mine), .scripture))
            }
        }
        if let original, !original.isEmpty {
            let row = text(v), strong = Set(original.map { $0.uppercased() })
            var roots: [Int] = []
            for r in row.compactMap(\.root) where !roots.contains(r) && a.deepNames(r, strong) { roots.append(r) }
            if !roots.isEmpty {
                out.append(.say("In the \(a.isOld(v) ? "Hebrew" : "Greek"), the marked words show it."))
                out += FiguresPlan.original(v, row, roots)
            }
        }
        if let d = form.defined { out.append(.fold(DeepFold(id: "\(id)/what", show: "What this figure is, in Bullinger’s words", blocks: d.parts))) }
        return out
    }

    /// The verse with the words marked. Words that touch or overlap are one mark.
    private static func marked(_ t: String, _ words: [String]) -> [DeepRun] {
        var spans: [(from: Int, to: Int)] = []
        let all = words.compactMap { w in w.isEmpty ? nil : DeepSay.offset(of: w, in: t).map { (from: $0, to: $0 + DeepSay.length(w)) } }
        for s in all.sorted(by: { $0.from < $1.from }) {
            if let last = spans.last, s.from <= last.to { spans[spans.count - 1].to = max(last.to, s.to) } else { spans.append(s) }
        }
        return DeepSay.marked(t, spans.map { ($0.from, DeepSay.slice(t, $0.from, $0.to)) })
    }
}
