// How it is built: at Deep, a passage shaped across verses or chapters, or two
// people set side by side across books. As web/src/ui/extras/structure/model.ts
// and Panel.tsx.

import SwiftUI

struct StructureNote: VerseNote {
    let id = "structure", title = "How it is built"
    let depth = Depth.deep
    let group = NoteGroup.words
    let isCommentary = true

    nonisolated static let source = "From the Christian writers named in each note. Bible text: the BSB."
    static let index = PieceData { _ in try JSONDecoder().decode(DeepIndex.self, from: DeepPacks.built.file("structure.json")) }
    static let files = DeepFiles<StructureFile>(DeepPacks.built)

    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? {
        guard depth >= .deep, let i = await Self.index.get(atlas) else { return nil }
        return DeepIndex.line(i.rows(over: v))
    }

    func page(_ v: Int) -> AnyView { AnyView(DeepPage(verse: v, title: title) { try await Self.plan(v, $0) }) }

    static func plan(_ v: Int, _ a: Atlas) async throws -> DeepPlan {
        guard let index = await index.get(a) else { throw AtlasError("The structures could not be read") }
        var notes: [StructureFile.Note] = []
        for row in index.rows(over: v) { notes += try await files.get("structure/\(row.b[0]).json").notes.filter { $0.id == row.id } }
        return plan(v, notes, index, a)
    }

    nonisolated static func plan(_ v: Int, _ notes: [StructureFile.Note], _ index: DeepIndex, _ a: Atlas) -> DeepPlan {
        let closed = DeepClosed(line: "Christian writers note how this passage is built.", button: notes.count > 1 ? "Show the notes" : "Show the note", source: source)
        return DeepPlan(blocks: notes.flatMap { $0.blocks(v, index.kinds[$0.kind], a) }, closed: closed, source: source)
    }
}

struct StructureFile: Decodable, Sendable {
    /// A part: its verses, and the verse its words are in.
    struct Member: Decodable, Sendable { let mark: String, s: Int, e: Int, v: Int, t: String, tie: String? }
    struct Said: Decodable, Sendable { let v: Int, t: String }
    struct Side: Decodable, Sendable { let who: String, label: String, r: [[Int]], w: [Said] }

    struct Note: Decodable, Sendable {
        let id: String, kind: String, v: Int, end: Int, strength: String, about: String
        let writers: Int?, members: [Member]?, sides: [Side]?
        let evidence: String?, limit: String?, checked: String?
        let cites: [DeepCite]
    }

    let notes: [Note]
}

extension StructureFile.Note {
    func blocks(_ verse: Int, _ info: DeepKind?, _ a: Atlas) -> [DeepBlock] {
        let n = writers ?? Set(cites.map { $0.by ?? $0.name }).count
        var out: [DeepBlock] = [.head(info?.label ?? kind, quiet: DeepWho.strength(strength, n), unsure: DeepWho.unsure(strength), id: id), .say(about, .lead)]
        if let members { out += built(members, verse, a) }
        if let sides { out += foil(sides, a) }
        if let info { out.append(.say(info.about)) }
        return out + DeepWho.parts(id, cites, limit: limit, evidence: evidence) + [.say(DeepWho.checked(checked, "the BSB words and each writer’s quotation."), .credit)]
    }

    /// Parts that answer one another: A with A′, every return of a refrain, every A of a turn.
    private func group(_ m: StructureFile.Member) -> String { kind == "refrain" ? "R" : m.mark.replacingOccurrences(of: "'", with: "") }

    private func built(_ ms: [StructureFile.Member], _ verse: Int, _ a: Atlas) -> [DeepBlock] {
        var groups: [String] = [], letters: [String] = [], ties: [String: String] = [:]
        for m in ms {
            if !groups.contains(group(m)) { groups.append(group(m)) }
            if !letters.contains(m.mark) { letters.append(m.mark) }
            if let t = m.tie { ties[group(m)] = t }
        }
        func pair(_ m: StructureFile.Member) -> Int { groups.firstIndex(of: group(m))! }

        var arcs: [DeepStrip.Arc] = []
        if kind == "inclusio" || kind == "chiasm" {
            arcs = (0..<ms.count / 2).map { .init(from: Double($0), to: Double(ms.count - 1 - $0), pair: pair(ms[$0])) }
        } else {
            var last: [Int: Int] = [:]
            for (i, m) in ms.enumerated() {
                if let p = last[pair(m)] { arcs.append(.init(from: Double(p), to: Double(i), pair: pair(m))) }
                last[pair(m)] = i
            }
        }
        let strip = DeepStrip(
            ticks: ms.map { .init(label: Self.tick($0, a), letter: DeepSay.primed($0.mark), here: $0.s <= verse && verse <= $0.e) },
            arcs: arcs,
            centre: kind == "chiasm" && ms.count % 2 == 1 ? Double(ms.count / 2) : nil,
            label: "\(ms.count) parts, \(ms.map { DeepSay.primed($0.mark) }.joined(separator: " ")), from \(a.deepName(v, end))"
        )
        let rungs = ms.enumerated().map { i, m -> DeepRung in
            let step = kind == "chiasm" ? min(i, ms.count - 1 - i, 3) : kind == "alternation" ? min(letters.firstIndex(of: m.mark)!, 3) : 0
            var runs: [DeepRun] = [.words(m.t)]
            if let tie = ties[group(m)], !tie.isEmpty, let at = DeepSay.offset(of: tie, in: m.t) { runs = DeepSay.marked(m.t, [(at, tie)]) }
            return DeepRung(step: step, mark: DeepSay.primed(m.mark), pair: pair(m), ref: (m.v, a.deepName(m.s, m.e)), runs: runs)
        }
        return [.strip(strip, lights: id), .ladder(rungs, lights: id)] + (ties.isEmpty ? [] : [.say("The underlined words are in each part that answers it.", .credit)])
    }

    /// "8:1", "2:12–17", "8:1–9:3"
    private static func tick(_ m: StructureFile.Member, _ a: Atlas) -> String {
        let s = a.place(of: m.s).chapter, e = a.place(of: m.e).chapter, one = "\(s):\(a.number(of: m.s))"
        return m.s == m.e ? one : s == e ? "\(one)–\(a.number(of: m.e))" : "\(one)–\(e):\(a.number(of: m.e))"
    }

    private func foil(_ sides: [StructureFile.Side], _ a: Atlas) -> [DeepBlock] {
        sides.enumerated().map { i, s in
            var out: [DeepBlock] = [.line([.strong(s.who), .quiet(s.label)], .name)]
            for w in s.w { out += [.say(w.t, .scripture), .line([.verse(w.v, a.deepName(w.v))], .ref)] }
            out.append(.fold(DeepFold(id: "\(id)/side\(i)", show: "Read \(s.r.count > 1 ? "all the verses" : "the verses")", hide: "Hide the verses", blocks: s.r.map { .passage($0[0], $0[1], note: nil) })))
            return .card(out)
        }
    }
}
