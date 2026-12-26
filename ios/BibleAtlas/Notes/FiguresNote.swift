// How it is written: at Deep, lines set side by side, figures of speech, and two
// people set side by side, as Christian writers name them. Worked out as the site
// does it (web/src/ui/extras/figures/model.ts and Panel.tsx).

import SwiftUI

struct FiguresNote: VerseNote {
    let id = "figures", title = "How it is written"
    let depth = Depth.deep
    let group = NoteGroup.words
    let isCommentary = true

    nonisolated static let source = "From the Christian writers named in each note. Bible text: the BSB. Hebrew and Greek: STEPBible (CC BY 4.0)."
    static let index = PieceData { _ in try FiguresIndex(DeepPacks.figures.file("figures.json")) }
    static let files = DeepFiles<FiguresFile>(DeepPacks.figures)

    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? {
        guard depth >= .deep, let n = try? await Self.notes(v, atlas), let first = n.notes.first else { return nil }
        let more = n.notes.count - 1, all = more > 0 ? "\(first.short), and \(more) more here" : first.short
        return DeepSay.length(all) <= 70 ? all : first.short
    }

    func page(_ v: Int) -> AnyView { AnyView(DeepPage(verse: v, title: title) { try await Self.plan(v, $0) }) }

    static func notes(_ v: Int, _ a: Atlas) async throws -> (index: FiguresIndex, notes: [FiguresFile.Note]) {
        guard let index = await index.get(a) else { throw AtlasError("The figures could not be read") }
        guard index.has[v] != 48 else { return (index, []) }
        return try await (index, files.get("figures/ch/\(a.deepChapter(v)).json").over(v, index))
    }

    static func plan(_ v: Int, _ a: Atlas) async throws -> DeepPlan {
        let (index, notes) = try await notes(v, a), text = try await a.deepText(around: v)
        return await Task.detached(priority: .userInitiated) { plan(v, notes, index, a, text) }.value
    }

    nonisolated static func plan(_ v: Int, _ notes: [FiguresFile.Note], _ index: FiguresIndex, _ a: Atlas, _ text: DeepText) -> DeepPlan {
        var out: [DeepBlock] = []
        if notes.count >= 3 { out.append(.jump(notes.map { (index.forms[$0.form]!.label, $0.id) })) }
        for (i, n) in notes.enumerated() { out += FiguresPlan(note: n, form: index.forms[n.form]!, verse: v, a: a).blocks(first: i == 0, text) }
        let closed = DeepClosed(line: "Christian writers note how this verse is written.", button: notes.count > 1 ? "Show the notes" : "Show the note", source: source)
        return DeepPlan(blocks: out, closed: closed, source: source)
    }
}

// MARK: Data

struct FiguresForm: Decodable, Sendable {
    let kind: String, label: String, about: String
    let term: String?, defined: DeepDefined?

    /// Two people first, then lines, then figures.
    var order: Int { ["contrast": 0, "parallelism": 1, "figure": 2][kind] ?? 3 }
}

struct FiguresIndex: Sendable {
    let forms: [String: FiguresForm]
    /// One character for each verse, "0" where it has none.
    let has: [UInt8]

    init(_ data: Data) throws {
        struct File: Decodable { let forms: [String: FiguresForm], has: String }
        let f = try JSONDecoder().decode(File.self, from: data)
        forms = f.forms
        has = Array(f.has.utf8)
    }
}

struct FiguresFile: Decodable, Sendable {
    struct Line: Decodable, Sendable { let v: Int, t: String, mark: String?, key: String? }
    struct Figure: Decodable, Sendable { let name: String, part: String?, words: String, means: String, v: Int, at: Int }
    struct Side: Decodable, Sendable { let who: String, label: String?, s: Int, e: Int, t: String? }
    struct Original: Decodable, Sendable { let note: String, strong: [String], words: [[Int]]? }

    struct Note: Decodable, Sendable {
        let id: String, kind: String, form: String, v: Int, end: Int, strength: String, short: String, about: String
        let lines: [Line]?, pairs: [[String]]?, figure: Figure?, sides: [Side]?
        let defined: DeepDefined?, original: Original?
        let checked: String?, writers: Int?, evidence: String?, limit: String?
        let cites: [DeepCite]

        /// Parallel lines show only on the verses their lines are in, the rest on all of theirs.
        func sits(on verse: Int) -> Bool {
            v <= verse && verse <= end && (kind != "parallelism" || lines?.contains { $0.v == verse } == true)
        }

        /// Nothing opens empty.
        var isWhole: Bool {
            guard !short.isEmpty, !about.isEmpty, cites.contains(where: { !($0.quote ?? "").isEmpty }) else { return false }
            return switch kind {
            case "parallelism": (lines?.count ?? 0) >= 2
            case "figure": figure?.words.isEmpty == false
            default: sides?.count == 2
            }
        }
    }

    let notes: [Note]

    func over(_ v: Int, _ index: FiguresIndex) -> [Note] {
        let all = notes.filter { $0.sits(on: v) && $0.isWhole && index.forms[$0.form] != nil }
        let order = ["contrast": 0, "parallelism": 1, "figure": 2]
        return all.enumerated().sorted { (order[$0.element.kind] ?? 3, $0.offset) < (order[$1.element.kind] ?? 3, $1.offset) }.map(\.element)
    }
}

// MARK: A note's part of the page

struct FiguresPlan {
    typealias Line = FiguresFile.Line
    let note: FiguresFile.Note, form: FiguresForm, verse: Int, a: Atlas

    func blocks(first: Bool, _ text: DeepText) -> [DeepBlock] {
        let n = note.writers ?? Set(note.cites.map { $0.by ?? $0.name }).count
        let marks = note.kind == "parallelism" ? Self.marks(note.lines ?? [], note.pairs ?? []) : []
        var out: [DeepBlock] = [
            .head(form.label, quiet: DeepWho.strength(note.strength, n), unsure: note.kind == "figure" ? nil : DeepWho.unsure(note.strength), id: note.id),
            .say(DeepSay.smart(note.about), .lead),
        ]
        if note.kind == "parallelism" { out.append(.strip(strip(marks), lights: note.id)) }
        if note.kind == "contrast" { out.append(.strip(contrast(), lights: note.id)) }
        if note.kind != "figure" {
            out.append(.fold(DeepFold(id: "\(note.id)/arcs", show: "How to read the arcs", blocks: [.say(note.kind == "contrast"
                ? "Each dot is a verse. The bars under the line are where each person is told of, and the dashed arc joins the two."
                : "Each arc joins words or lines that answer each other, lettered A and A′. Side by side: said again. Broken at the top: set opposite. Inside each other: a mirror, turning at the centre. Steps: each line builds on the last.")])))
        }
        let body = body(marks, text)
        if first { return out + body }
        return out + [.fold(DeepFold(id: "\(note.id)/lines", show: "See the lines", hide: "Hide the lines", blocks: body))]
    }

    private func body(_ marks: [[Mark]], _ text: DeepText) -> [DeepBlock] {
        var out: [DeepBlock]
        switch note.kind {
        case "parallelism": out = [.ladder(ladder(marks), lights: note.id)]
        case "figure": out = figure()
        default: out = across()
        }
        if let o = note.original {
            out.append(.say(DeepSay.smart(o.note)))
            let row = text(note.v), here = o.words ?? []
            var roots: [Int] = []
            if !here.isEmpty {
                for w in here where w.count == 3 && w[0] == note.v && !roots.contains(w[2]) { roots.append(w[2]) }
            } else {
                let strong = Set(o.strong.map { $0.uppercased() })
                for r in row.compactMap(\.root) where !roots.contains(r) && a.deepNames(r, strong) { roots.append(r) }
            }
            out += Self.original(note.v, row, roots)
        }
        out += what() + DeepWho.parts(note.id, note.cites, limit: note.limit, evidence: note.evidence)
        let name = a.deepName(note.v, note.end)
        let wrong = NoteText.correction(title: "Figures at Deep: \(name) (\(note.id))", body: "Note \(note.id) on \(name), \(note.strength):\n\n\(note.about)\n\nWhat should change, and the source for it:\n")
        out.append(.line([.words(DeepWho.checked(note.checked, "the BSB words, the Hebrew and Greek, and each writer’s quotation. ")), .page("Suggest a correction", url: wrong)], .credit))
        return out
    }

    /// The verse in the original with some of its roots marked, then a key to each.
    static func original(_ v: Int, _ row: [OriginalWord], _ roots: [Int]) -> [DeepBlock] {
        guard !row.isEmpty else { return [] }
        let words = row.filter { !$0.otherEditionsOnly }.map { DeepWord(text: $0.text, root: $0.root, marked: $0.root.map(roots.contains) ?? false) }
        return [.original(v, words)] + (roots.isEmpty ? [] : [.roots(roots)])
    }

    // MARK: Words that answer each other

    struct Mark { let at: Int, words: String; var pair: Int; let answers: Bool }

    /// A word or phrase in a line, as a whole word.
    static func find(_ words: String, in t: String) -> Int? {
        let r = DeepSay.regex("(^|[^A-Za-z’'])(\(NSRegularExpression.escapedPattern(for: words)))(?![A-Za-z])")
        guard let m = r.firstMatch(in: t, range: NSRange(location: 0, length: DeepSay.length(t))) else { return nil }
        return m.range(at: 2).location
    }

    /// Each pair's two words, found in two different lines. Pairs not found are left out.
    static func marks(_ lines: [Line], _ pairs: [[String]]) -> [[Mark]] {
        var out = [[Mark]](repeating: [], count: lines.count)
        /// `p` in the first line that has it and is before one with `q`.
        func place(_ p: String, _ q: String, _ k: Int) -> Bool {
            for i in lines.indices {
                guard let x = find(p, in: lines[i].t) else { continue }
                for j in lines.indices.dropFirst(i + 1) {
                    guard let y = find(q, in: lines[j].t) else { continue }
                    out[i].append(Mark(at: x, words: p, pair: k, answers: false))
                    out[j].append(Mark(at: y, words: q, pair: k, answers: true))
                    return true
                }
            }
            return false
        }
        for (k, p) in pairs.enumerated() where p.count == 2 {
            // The answer may come first in the verse ("perish ... guards").
            if !place(p[0], p[1], k) { _ = place(p[1], p[0], k) }
        }
        out = out.map { ms in ms.enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }.map(\.element) }
        // Lettered in reading order: A is the first word marked.
        var order: [Int] = []
        for m in out.joined() where !order.contains(m.pair) { order.append(m.pair) }
        return out.map { $0.map { Mark(at: $0.at, words: $0.words, pair: order.firstIndex(of: $0.pair)!, answers: $0.answers) } }
    }

    /// Lines whose own marks pair up: A with A′, B with B′.
    static func pairs(_ lines: [Line]) -> [(Int, Int)] {
        lines.enumerated().compactMap { i, l in
            guard let m = l.mark, !m.isEmpty, !m.hasSuffix("'"), let j = lines.firstIndex(where: { $0.mark == "\(m)'" }), j > i else { return nil }
            return (i, j)
        }
    }

    /// Pairs of lines are lit by numbers of their own.
    private static let ofLines = 100

    private func ladder(_ marks: [[Mark]]) -> [DeepRung] {
        let lines = note.lines ?? [], pairs = Self.pairs(lines), n = lines.count
        return lines.enumerated().map { i, l in
            // A mirror steps in to its turn and back out; other lines alternate as the BSB prints them.
            let step = note.form == "mirror" ? min(3, 2 * i < n ? i : n - 1 - i) : note.form == "building" ? min(3, i) : i % 2
            var runs: [DeepRun] = [], at = 0
            for m in marks[i] where m.at >= at {
                let end = m.at + DeepSay.length(m.words)
                runs += [.words(DeepSay.smart(DeepSay.slice(l.t, at, m.at))), .pair(DeepSay.smart(m.words), m.pair, answers: m.answers)]
                at = end
            }
            runs.append(.words(DeepSay.smart(DeepSay.slice(l.t, at))))
            let number = i > 0 && lines[i - 1].v == l.v ? nil : (verse: l.v, words: "\(a.number(of: l.v))")
            let mark = l.mark.flatMap { $0.isEmpty ? nil : DeepSay.primed($0) }
            return DeepRung(step: step, number: number, mark: mark, pair: pairs.firstIndex { $0.0 == i || $0.1 == i }.map { $0 + Self.ofLines }, runs: runs)
        }
    }

    // MARK: The arcs

    /// A tick for each marked word, or for each line, and an arc for each pair.
    private func strip(_ marks: [[Mark]]) -> DeepStrip {
        let lines = note.lines ?? [], pairs = Self.pairs(lines), opposite = note.form == "opposite", building = note.form == "building"
        if !pairs.isEmpty {
            return DeepStrip(
                ticks: lines.map { l in .init(label: l.key ?? "", letter: l.mark.flatMap { $0.isEmpty ? nil : DeepSay.primed($0) }) },
                arcs: pairs.enumerated().map { k, p in .init(from: Double(p.0), to: Double(p.1), style: opposite ? .broken : .solid, pair: Self.ofLines + k) },
                centre: note.form == "mirror" ? Double(lines.count - 1) / 2 : nil,
                label: "\(form.label): \(lines.map { $0.mark ?? "" }.joined(separator: " "))"
            )
        }
        let flat = marks.joined().map { $0 }
        if building || flat.count < 2 {
            return DeepStrip(
                ticks: lines.enumerated().map { .init(label: Self.firstWords($1.t), letter: "\($0 + 1)") },
                arcs: building ? [] : lines.indices.dropFirst().map { .init(from: Double($0 - 1), to: Double($0), pair: 199 + $0) },
                stair: building,
                label: "\(form.label): \(lines.count) lines"
            )
        }
        func tick(_ m: Mark) -> DeepStrip.Tick { .init(label: m.words, letter: DeepRun.letter(m.pair, answers: m.answers)) }
        if opposite {
            // Each pair by itself, side by side, so that they never nest like a mirror.
            let all = Set(flat.map(\.pair)).sorted()
            var s = DeepStrip(ticks: [], label: "\(form.label): \(all.map { p in flat.filter { $0.pair == p }.map(\.words).joined(separator: " against ") }.joined(separator: "; "))")
            for p in all {
                let two = flat.filter { $0.pair == p && !$0.answers } + flat.filter { $0.pair == p && $0.answers }
                guard two.count >= 2 else { continue }
                s.arcs.append(.init(from: Double(s.ticks.count), to: Double(s.ticks.count + 1), style: .broken, pair: p))
                s.ticks += two.prefix(2).map(tick)
            }
            return s
        }
        var seen = Set<Int>(), arcs: [DeepStrip.Arc] = []
        for (i, m) in flat.enumerated() where seen.insert(m.pair).inserted {
            if let j = flat.indices.first(where: { $0 > i && flat[$0].pair == m.pair }) { arcs.append(.init(from: Double(i), to: Double(j), pair: m.pair)) }
        }
        return DeepStrip(ticks: flat.map(tick), arcs: arcs, label: "\(form.label): \(flat.map(\.words).joined(separator: ", "))")
    }

    private static let opening = DeepSay.regex("^(and|but|or|for|nor|then|so|that|the|make|otherwise)\\s+", .caseInsensitive), ending = DeepSay.regex("[,;:.!?]+$")

    /// The first word or two of a line.
    static func firstWords(_ t: String) -> String {
        let two = DeepSay.swap(t, opening, "").components(separatedBy: .whitespaces).filter { !$0.isEmpty }.prefix(2).joined(separator: " ")
        let s = DeepSay.swap(two, ending, "")
        return DeepSay.length(s) > 16 ? "\(DeepSay.slice(s, 0, 15))…" : s
    }

    private func contrast() -> DeepStrip {
        let sides = note.sides ?? [], lo = sides.map(\.s).min() ?? note.v, hi = sides.map(\.e).max() ?? note.end
        let n = max(2, min(hi - lo + 1, 40)), last = Double(n - 1)
        func place(_ v: Int) -> Double { Double(v - lo) / Double(max(1, hi - lo)) * last }
        let ticks = (0..<n).map { i -> DeepStrip.Tick in
            // Halves go up, as in JavaScript.
            let v = Int((Double(lo) + Double(i) / last * Double(hi - lo) + 0.5).rounded(.down))
            return .init(label: i == 0 || i == n - 1 ? "\(a.number(of: v))" : "", here: v == verse)
        }
        // From where one side starts to where the other does, or across it all if they start together.
        let starts = sides.map { place($0.s) }, from = starts.min() ?? 0, to = starts.max() ?? 0
        return DeepStrip(
            ticks: ticks,
            arcs: sides.count != 2 ? [] : [to > from ? .init(from: from, to: to, style: .dashed, pair: 0) : .init(from: 0, to: last, style: .dashed, pair: 0)],
            bars: sides.map { .init(from: place($0.s), to: place($0.e), label: $0.who) },
            label: "Set side by side: \(pieceList(sides.map(\.who))), \(a.deepName(lo, hi))"
        )
    }

    // MARK: A figure, and two people

    private func figure() -> [DeepBlock] {
        guard let f = note.figure else { return [] }
        let t = a.bsb[f.v], words = DeepSay.smart(f.words), end = f.at + DeepSay.length(f.words)
        let runs: [DeepRun] = DeepSay.slice(t, f.at, end) == f.words
            ? [.words(DeepSay.smart(DeepSay.slice(t, 0, f.at))), .mark(words), .words(DeepSay.smart(DeepSay.slice(t, end)))]
            : [.words(DeepSay.smart(t))]
        return [.line(runs, .scripture), .line([.quiet("“\(words)”"), .words(" \(DeepSay.smart(f.means))")], .body)]
    }

    private func across() -> [DeepBlock] {
        let sides = note.sides ?? [], lo = sides.map(\.s).min() ?? 0, hi = sides.map(\.e).max() ?? 0, all = Double(hi - lo + 1)
        return sides.map { s in
            var out: [DeepBlock] = [.say(s.who, .name)]
            if let l = s.label, !l.isEmpty { out.append(.say(DeepSay.smart(l))) }
            if let t = s.t, !t.isEmpty { out.append(.say("“\(DeepSay.smart(t))”", .scripture)) }
            out.append(.line([.verse(s.s, a.deepName(s.s, s.e))], .ref))
            if lo < hi { out.append(.bar(from: Double(s.s - lo) / all, width: Double(s.e - s.s + 1) / all)) }
            return .card(out)
        }
    }

    /// What the form is, in its source's own words.
    private func what() -> [DeepBlock] {
        var name: [DeepRun]
        if note.kind == "figure", let f = note.figure {
            let part = f.part.map { "\($0.range(of: "^of\\b", options: [.regularExpression, .caseInsensitive]) == nil ? ", " : " ")\($0)" }
            name = [.strong(f.name + (part ?? ""))]
        } else {
            name = [.strong(form.label)]
            if note.kind != "figure", let t = form.term, !t.isEmpty { name.append(.words(" · \(t)")) }
        }
        return [.line(name, .name)] + ((note.defined ?? form.defined)?.parts ?? [.say("It rests on the writers named below.", .credit)])
    }
}
