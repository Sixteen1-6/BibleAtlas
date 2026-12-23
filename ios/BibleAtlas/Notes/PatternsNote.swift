// Patterns: at Deep, details that fit, key words carried through a passage, and
// scenes told again of other people. As web/src/ui/extras/patterns/model.ts and
// Panel.tsx.

import SwiftUI

struct PatternsNote: VerseNote {
    let id = "patterns", title = "Patterns"
    let depth = Depth.deep
    let group = NoteGroup.words
    let isCommentary = true

    nonisolated static let source = "From the Christian writers named in each note. Bible text: the BSB. Hebrew and Greek: STEPBible (CC BY 4.0)."
    static let index = PieceData { _ in try JSONDecoder().decode(DeepIndex.self, from: DeepPacks.built.file("patterns.json")) }
    static let files = DeepFiles<PatternsFile>(DeepPacks.built)

    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? {
        guard depth >= .deep, let i = await Self.index.get(atlas) else { return nil }
        return DeepIndex.line(Self.rows(i, v))
    }

    func page(_ v: Int) -> AnyView { AnyView(DeepPage(verse: v, title: title) { try await Self.plan(v, $0) }) }

    /// Details first, then key words, then scenes.
    nonisolated static func rows(_ i: DeepIndex, _ v: Int) -> [DeepIndex.Row] {
        let order = ["coincidence": 0, "keyword": 1, "scene": 2]
        return i.rows(over: v).enumerated().sorted { (order[$0.element.kind] ?? 3, $0.offset) < (order[$1.element.kind] ?? 3, $1.offset) }.map(\.element)
    }

    static func plan(_ v: Int, _ a: Atlas) async throws -> DeepPlan {
        guard let index = await index.get(a) else { throw AtlasError("The patterns could not be read") }
        var notes: [PatternsFile.Note] = []
        for row in rows(index, v) { notes += try await files.get("patterns/\(row.b[0]).json").notes.filter { $0.id == row.id } }
        return plan(notes, index, a)
    }

    nonisolated static func plan(_ notes: [PatternsFile.Note], _ index: DeepIndex, _ a: Atlas) -> DeepPlan {
        let closed = DeepClosed(line: "Christian writers note a pattern here.", button: notes.count > 1 ? "Show the notes" : "Show the note", source: source)
        return DeepPlan(blocks: notes.flatMap { $0.blocks(index.kinds[$0.kind], a) }, closed: closed, source: source)
    }
}

struct PatternsFile: Decodable, Sendable {
    struct Words: Decodable, Sendable { let v: Int, at: Int, t: String }
    struct Side: Decodable, Sendable { let label: String, s: Int, e: Int, w: [Words] }
    struct Key: Decodable, Sendable { let s: Int, e: Int, lang: String, n: Int, verses: [Int], forms: [String], marks: [Words], words: [[Int]] }
    struct Part: Decodable, Sendable { let id: String, label: String }
    struct Telling: Decodable, Sendable { let who: String, s: Int, e: Int, w: [String: Words] }

    struct Note: Decodable, Sendable {
        let id: String, kind: String, strength: String, about: String
        let writers: Int?, sides: [Side]?, key: Key?, parts: [Part]?, scenes: [Telling]?
        let evidence: String?, limit: String?, checked: String?
        let cites: [DeepCite]
    }

    let notes: [Note]
}

extension PatternsFile.Note {
    /// The most verses a key word lists before the rest are asked for.
    static let few = 6

    func blocks(_ info: DeepKind?, _ a: Atlas) -> [DeepBlock] {
        let n = writers ?? Set(cites.map { $0.by ?? $0.name }).count
        var out: [DeepBlock] = [.head(info?.label ?? kind, quiet: DeepWho.strength(strength, n), unsure: DeepWho.unsure(strength), id: id), .say(about, .lead)]
        for (i, s) in (sides ?? []).enumerated() {
            out.append(.card([.say(s.label, .name), .line([.verse(s.s, a.deepName(s.s, s.e))], .ref)] + s.w.map { .say($0.t, .scripture) }
                + [.fold(DeepFold(id: "\(id)/side\(i)", show: "Read the verses", hide: "Hide the verses", blocks: [.passage(s.s, s.e, note: nil)]))]))
        }
        if let key { out += word(key, a) }
        if let scenes {
            let parts = parts ?? []
            out.append(.scene(parts.map { ($0.id, $0.label) }, scenes.map { t in DeepTelling(who: t.who, verse: t.s, ref: a.deepName(t.s, t.e), words: t.w.mapValues { ($0.v, $0.t) }) }))
        }
        if let info { out.append(.say(info.about)) }
        return out + DeepWho.parts(id, cites, limit: limit, evidence: evidence) + [.say(DeepWho.checked(checked, "the BSB words and each writer’s quotation."), .credit)]
    }

    private func word(_ k: PatternsFile.Key, _ a: Atlas) -> [DeepBlock] {
        let forms = k.forms.map { "“\($0)”" }
        let list = forms.count > 1 ? "\(forms.dropLast().joined(separator: ", ")) or \(forms.last!)" : forms.first ?? ""
        func verse(_ v: Int) -> [DeepBlock] {
            [.line([.verse(v, a.deepName(v))], .ref), .line(DeepSay.marked(a.bsb[v], k.marks.filter { $0.v == v }.map { ($0.at, $0.t) }), .scripture)]
        }
        var out: [DeepBlock] = [.line([
            .words("\(k.lang), the word comes "), .strong("\(k.n) times"),
            .words(" in \(a.deepName(k.s, k.e)), in \(k.verses.count) \(k.verses.count == 1 ? "verse" : "verses"). The BSB gives it as \(list)."),
        ], .body)]
        out += k.verses.prefix(Self.few).flatMap(verse)
        if k.verses.count > Self.few {
            out.append(.rest(DeepFold(id: "\(id)/verses", show: "Show all \(k.verses.count) verses", hide: "Show fewer", blocks: k.verses.dropFirst(Self.few).flatMap(verse))))
        }
        if let w = k.words.first, w.count == 3 { out.append(.study(w[2])) }
        out.append(.say("Marked: the BSB words in the verses where the word comes. A form outside those verses renders another word, so it is not marked.", .credit))
        return out
    }
}
