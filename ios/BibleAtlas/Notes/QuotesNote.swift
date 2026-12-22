// Quotations: where the New Testament quotes the Old, and from Study on where it
// echoes it (web/src/ui/extras/quotes). The links and what is said of them come
// from the BSB's own footnotes.

import SwiftUI

struct QuotesNote: VerseNote {
    let id = "quotes", title = BibleNote.quotes.title
    let depth = Depth.simple, group = NoteGroup.bible

    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? {
        (try? await BibleNotes.shared.quotes(atlas))?.line(v, echoes: depth >= .study, atlas)
    }

    func page(_ v: Int) -> AnyView { AnyView(BibleNotePage(note: .quotes, verse: v)) }
}

/// Where the New Testament quotes or echoes the Old.
struct QuoteLinks: Sendable {
    struct File: Decodable { let format: Int, links: [[Int]] }

    struct Link: Sendable, Equatable {
        /// Its place in the file of evidence.
        let i: Int
        let nt: Int, ntTo: Int, ot: Int, otTo: Int
        let isEcho: Bool

        /// The passage on the other side, seen from the New Testament or the Old.
        func other(fromNew: Bool) -> ClosedRange<Int> { fromNew ? ot...otTo : nt...ntTo }
    }

    /// How many the file lists.
    let count: Int
    private var at: [Int: [Link]] = [:]

    init(_ f: File, _ atlas: Atlas) {
        count = f.links.count
        guard f.format == 1 else { return }
        for (i, r) in f.links.enumerated() where r.count == 5 && r.prefix(4).allSatisfy({ (0..<atlas.n).contains($0) }) && r[0] <= r[1] && r[2] <= r[3] {
            guard atlas.isNewTestament(r[0]), atlas.isNewTestament(r[1]), !atlas.isNewTestament(r[2]), !atlas.isNewTestament(r[3]) else { continue }
            let l = Link(i: i, nt: r[0], ntTo: r[1], ot: r[2], otTo: r[3], isEcho: r[4] != 0)
            for v in l.nt...l.ntTo { at[v, default: []].append(l) }
            for v in l.ot...l.otTo { at[v, default: []].append(l) }
        }
    }

    /// Every link of a verse, quotations first.
    func on(_ v: Int, echoes: Bool) -> [Link] {
        let all = at[v] ?? []
        return all.filter { !$0.isEcho } + (echoes ? all.filter(\.isEcho) : [])
    }

    static func distinct(_ rs: [ClosedRange<Int>], skip: [ClosedRange<Int>] = []) -> [ClosedRange<Int>] {
        var seen = Set(skip)
        return rs.filter { seen.insert($0).inserted }
    }

    /// Passages that follow on from each other in one book, as one.
    static func joined(_ rs: [ClosedRange<Int>], _ atlas: Atlas) -> [ClosedRange<Int>] {
        var out: [ClosedRange<Int>] = []
        for r in rs {
            if let last = out.last, r.lowerBound >= last.lowerBound, r.lowerBound <= last.upperBound + 1, atlas.verseBook[r.lowerBound] == atlas.verseBook[last.lowerBound] {
                out[out.count - 1] = last.lowerBound...max(last.upperBound, r.upperBound)
            } else { out.append(r) }
        }
        return out
    }

    // MARK: The line

    /// "Quoting Isaiah 40:3", "Quoted in Matthew 3:3, Mark 1:3 and 2 more", "Echoing Psalm
    /// 110:1 and Daniel 7:13": the fullest wording that fits one short line.
    func line(_ v: Int, echoes: Bool, _ atlas: Atlas) -> String? {
        let ls = on(v, echoes: echoes)
        guard !ls.isEmpty else { return nil }
        let new = atlas.isNewTestament(v)
        let quoted = Self.distinct(ls.filter { !$0.isEcho }.map { $0.other(fromNew: new) })
        let echoed = Self.distinct(ls.filter(\.isEcho).map { $0.other(fromNew: new) }, skip: quoted)
        let q = Self.joined(quoted, atlas).map { atlas.name($0.lowerBound, $0.upperBound) }
        let e = Self.joined(echoed, atlas).map { atlas.name($0.lowerBound, $0.upperBound) }
        let head = new ? ("Quoting ", "echoing ", "Echoing ") : ("Quoted in ", "echoed in ", "Echoed in ")
        func most(_ n: Int) -> Int { n <= 3 ? n : 2 }
        func list(_ names: [String], _ k: Int) -> String { k < names.count ? "\(names.prefix(k).joined(separator: ", ")) and \(names.count - k) more" : pieceList(names) }
        var tries: [String] = []
        if !q.isEmpty {
            for k in stride(from: most(q.count), through: 1, by: -1) {
                let start = head.0 + list(q, k)
                guard !e.isEmpty else { tries.append(start); continue }
                for j in stride(from: min(most(e.count), 3 - k), through: 1, by: -1) { tries.append("\(start), \(head.1)\(list(e, j))") }
                tries.append("\(start), with \(e.count == 1 ? "1 echo" : "\(e.count) echoes")")
            }
        } else {
            for j in stride(from: most(e.count), through: 1, by: -1) { tries.append(head.2 + list(e, j)) }
        }
        return tries.first { $0.utf16.count <= 70 } ?? tries.last
    }
}

/// The evidence for one link.
struct QuoteEvidence: Decodable, Sendable {
    struct File: Decodable { let notes: [QuoteEvidence] }
    /// How close the English is: 0 word for word, 1 close, 2 loose.
    let c: Int
    /// What the footnote points to (`has`).
    let x: Int
    /// Why it is a quotation (1 to 5) or an echo (6 to 9).
    let r: Int
    /// The New Testament's footnote.
    let n: String
    /// The longest run of words in common, the key words in common, and all key words.
    let k: [Int]
    /// The words that introduce it.
    let f: String?
    /// The Old Testament's footnote.
    let m: String?
    /// The quoted words: first verse, start, last verse, end.
    let s: [Int]?
    /// Shared words: verse, start, end, start, end and so on.
    let h: [[Int]]?
    /// A Greek word and its Hebrew one: verse, word, verse, word, how.
    let w: [[Int]]?

    static let septuagint = 1, scrolls = 2, part = 64
    func has(_ flag: Int) -> Bool { x & flag != 0 }

    static let why = [
        1: "A quotation: in quotation marks and introduced as one.",
        2: "A quotation: in quotation marks, and the footnote points to the Septuagint, whose wording the English cannot be checked against.",
        3: "A quotation: in quotation marks, with five or more words in a row the same.",
        4: "A quotation: in quotation marks and word for word.",
        5: "A quotation: in quotation marks, with most or all of its key words the same.",
        6: "An echo: the footnote says “See”.",
        7: "An echo: the words at the footnote are not in quotation marks.",
        8: "An echo: not introduced as a quotation, and too few words are the same.",
        9: "An echo: no word is the same as here.",
    ]
    static let closeness = ["Quoted word for word", "Quoted closely", "Quoted loosely"]

    /// "All 8 of its key words, and 15 words in a row, in the BSB’s English"
    var wordsInCommon: String {
        let (run, shared, keys) = (k[0], k[1], k[2])
        let row = run >= 2 ? ", and \(run) words in a row" : ""
        if keys == 0 { return "No key words to compare\(row), in the BSB’s English" }
        let all = keys == 1 ? "Its one key word" : keys == 2 ? "Both of its key words" : "All \(keys) of its key words"
        return "\(shared == keys ? all : "\(shared) of its \(keys) key \(keys == 1 ? "word" : "words")")\(row), in the BSB’s English"
    }
}

enum QuotesPage {
    static func blocks(_ v: Int, _ how: NoteReading, _ atlas: Atlas, words: Bool) async throws -> [NoteBlock] {
        let all = try await BibleNotes.shared.quotes(atlas)
        let notes = (try? await BibleNotes.shared.quoteNotes(atlas)) ?? []
        var texts: NoteTexts?
        if words, how.depth >= .deep {
            let ls = all.on(v, echoes: true)
            texts = await BibleNotes.texts(of: ls.flatMap { [$0.nt, $0.ot] }, in: atlas)
        }
        return build(v, how, all, notes, atlas, texts)
    }

    static func build(_ v: Int, _ how: NoteReading, _ all: QuoteLinks, _ notes: [QuoteEvidence], _ atlas: Atlas, _ texts: NoteTexts?) -> [NoteBlock] {
        let links = all.on(v, echoes: how.depth >= .study), deep = how.depth >= .deep, new = atlas.isNewTestament(v)
        guard !links.isEmpty else { return [] }
        func note(_ l: QuoteLinks.Link) -> QuoteEvidence? { notes.indices.contains(l.i) ? notes[l.i] : nil }

        // This passage: every verse of every link at this verse.
        var here = v...v
        for l in links { let r = l.other(fromNew: !new); here = min(here.lowerBound, r.lowerBound)...max(here.upperBound, r.upperBound) }
        let quotes = QuoteLinks.distinct(links.filter { !$0.isEcho }.map { $0.other(fromNew: new) })
        let echoes = QuoteLinks.distinct(links.filter(\.isEcho).map { $0.other(fromNew: new) })

        func card(_ r: ClosedRange<Int>, of ls: [QuoteLinks.Link], onNew: Bool, notes said: [String] = [], kind: LinkKind? = nil, id: Int) -> NoteCard {
            // The New Testament's side holds the quoted words; what is around them is quieter.
            let isQuoted = onNew && ls.allSatisfy { note($0)?.s != nil }
            var shared: [Int: [Range<Int>]] = [:], quoted: [Int: [Range<Int>]] = [:], paired: [Int: Set<Int>] = [:]
            func add(_ m: inout [Int: [Range<Int>]], _ v: Int, _ a: Int, _ b: Int) { if b > a { m[v, default: []].append(a..<b) } }
            for l in ls {
                guard let n = note(l) else { continue }
                for row in n.h ?? [] where r.contains(row[0]) { for j in stride(from: 1, to: row.count - 1, by: 2) { add(&shared, row[0], row[j], row[j + 1]) } }
                if isQuoted, let s = n.s { for u in s[0]...s[2] { add(&quoted, u, u == s[0] ? s[1] : 0, u == s[2] ? s[3] : .max) } }
                for w in n.w ?? [] { if onNew { paired[w[0], default: []].insert(w[1]) } else { paired[w[2], default: []].insert(w[3]) } }
            }
            let end = min(r.upperBound, r.lowerBound + PassageText.most - 1)
            return NoteCard(from: r.lowerBound, name: atlas.name(r.lowerBound, r.upperBound), notes: said, kind: kind, verses: (r.lowerBound...end).map { u in
                NoteVerse(
                    id: u, number: r.count > 1 ? "\(atlas.number(of: u))" : nil,
                    runs: PassageText.runs(atlas.bsb[u], shared: shared[u] ?? [], quoted: isQuoted ? quoted[u] ?? [] : nil),
                    words: deep ? PassageText.words(u, atlas, texts) { paired[u]?.contains($0.id) == true } : nil
                )
            }, id: id)
        }

        var out: [NoteBlock] = [.lead(lead(here, v, new, quotes, echoes, atlas)), .card(card(here, of: links, onNew: new, id: 0))]
        for (k, l) in links.enumerated() {
            var said: [String] = []
            if l.isEcho { said = ["An echo"] } else if let n = note(l) {
                said = [QuoteEvidence.closeness.indices.contains(n.c) ? QuoteEvidence.closeness[n.c] : QuoteEvidence.closeness[2]]
                if let f = n.f { said.append("Introduced with “\(f.replacingOccurrences(of: "“", with: "‘").replacingOccurrences(of: "”", with: "’"))”") }
            }
            out.append(.card(card(l.other(fromNew: new), of: [l], onNew: !new, notes: said, kind: l.isEcho ? .echo : .quote, id: k + 1)))
        }
        if links.contains(where: { note($0)?.h?.isEmpty == false }) { out.append(.markedHint) }
        if !echoes.isEmpty { out.append(.hint("An echo: a footnote links the two passages, but the words are not clearly quoted.")) }

        func pairName(_ l: QuoteLinks.Link) -> String { "\(atlas.name(l.nt, l.ntTo)) and \(atlas.name(l.ot, l.otTo))" }
        if deep, !notes.isEmpty {
            let paired = links.filter { note($0)?.w?.isEmpty == false }
            if !paired.isEmpty, texts != nil {
                out.append(.heading("Word by word", unsure: "matched by computer"))
                out.append(.hint("Each Greek word is set beside the Hebrew word it stands for. Most pairs are the Septuagint’s own: the Greek Old Testament uses that same Greek word for that Hebrew word in this verse. A pair marked “often” is a word the Septuagint often uses for it elsewhere, as Abbott-Smith’s lexicon notes. A program made these pairs, so some may be wrong."))
                for l in paired {
                    if paired.count > 1 { out.append(.sub(pairName(l))) }
                    out.append(.pairs((note(l)?.w ?? []).map { w in
                        WordPair(greek: word(w[0], w[1], atlas, texts), hebrew: word(w[2], w[3], atlas, texts), isOften: (w.count > 4 ? w[4] : 1) != 0)
                    }))
                }
            }
            if new {
                out.append(.heading("Elsewhere in the New Testament", unsure: nil))
                for t in QuoteLinks.distinct(links.map { $0.other(fromNew: true) }) { out.append(.text(elsewhere(t, shown: links, all, atlas), unsure: nil)) }
            }
            out.append(.heading("How \(links.count == 1 ? "this was" : "these were") found", unsure: nil))
            for l in links {
                guard let n = note(l) else { continue }
                if links.count > 1 { out.append(.sub(pairName(l))) }
                out.append(.facts(evidence(l, n, atlas)))
            }
            out.append(.hint("The BSB’s footnotes name the passage behind each quotation, and the Old Testament’s footnotes list where a verse is cited. Here, words in quotation marks count as a quotation when they are introduced as one (“it is written”, “God said”), share five words in a row or most of their key words with the older passage, or have a footnote that points to the Septuagint. The other passages the footnotes point to count as echoes. Wording is compared in the BSB’s English, so a quotation of the Septuagint can look loose."))
        }
        if !deep { out.append(.deeper(.deep, "See the Hebrew and Greek")) }
        out.append(.source(deep ? "Quotations from the footnotes of the Berean Standard Bible (public domain). Word pairs from the Septuagint words in MACULA Hebrew (Biblica, CC BY 4.0) and from STEPBible’s Greek and Hebrew lexicons, TBESG (from Abbott-Smith) and TBESH (CC BY 4.0)." : "Quotations from the footnotes of the Berean Standard Bible (public domain)."))
        return out
    }

    /// "Acts 2:25–28 quotes Psalm 16:8–11.", "Isaiah 40:3 is quoted in Matthew 3:3, Mark 1:3 and John 1:23."
    private static func lead(_ here: ClosedRange<Int>, _ v: Int, _ new: Bool, _ quoting: [ClosedRange<Int>], _ echoing: [ClosedRange<Int>], _ atlas: Atlas) -> String {
        let me = new ? atlas.name(here.lowerBound, here.upperBound) : atlas.label(v)
        let q = QuoteLinks.joined(quoting, atlas), e = QuoteLinks.joined(echoing, atlas)
        func named(_ rs: [ClosedRange<Int>], _ many: String) -> String { rs.count > 4 ? many : pieceList(rs.map { atlas.name($0.lowerBound, $0.upperBound) }) }
        if new {
            let quotes = "quotes \(named(q, "\(q.count) passages of the Old Testament"))"
            let echoes = "echoes \(named(e, q.isEmpty ? "\(e.count) passages of the Old Testament" : "\(e.count) other passages"))"
            return "\(me) \(q.isEmpty ? echoes : e.isEmpty ? quotes : "\(quotes) and \(echoes)")."
        }
        let quoted = q.count > 4 ? "is quoted \(q.count) times in the New Testament" : "is quoted in \(named(q, ""))"
        let echoed = e.count > 4 ? "echoed \(e.count) times" : "echoed in \(named(e, ""))"
        return "\(me) \(q.isEmpty ? "is \(echoed)" : e.isEmpty ? quoted : "\(quoted) and \(echoed)")."
    }

    /// Every other place that quotes or echoes the same Old Testament words.
    private static func elsewhere(_ t: ClosedRange<Int>, shown: [QuoteLinks.Link], _ all: QuoteLinks, _ atlas: Atlas) -> [WriterRun] {
        var seen = Set(shown.map(\.i)), others: [QuoteLinks.Link] = []
        for u in t { for l in all.inFileOrder(u) where seen.insert(l.i).inserted { others.append(l) } }
        others = others.enumerated().sorted { ($0.element.nt, $0.element.ntTo, $0.offset) < ($1.element.nt, $1.element.ntTo, $1.offset) }.map(\.element)
        let q = others.filter { !$0.isEcho }, e = others.filter(\.isEcho), name = atlas.name(t.lowerBound, t.upperBound)
        func links(_ ls: [QuoteLinks.Link]) -> [WriterRun] {
            ls.enumerated().flatMap { k, l -> [WriterRun] in
                let go = WriterRun.verses(l.nt, l.ntTo, atlas.name(l.nt, l.ntTo))
                return k == 0 ? [go] : [.words(k == ls.count - 1 ? " and " : ", "), go]
            }
        }
        if q.isEmpty, e.isEmpty { return [.words("The BSB’s footnotes name no other place that quotes \(name).")] }
        if q.isEmpty { return [.words("No other place quotes \(name); it is echoed in ")] + links(e) + [.words(".")] }
        return [.words("\(name) is also quoted in ")] + links(q) + (e.isEmpty ? [] : [.words(", and echoed in ")] + links(e)) + [.words(".")]
    }

    private static func evidence(_ l: QuoteLinks.Link, _ n: QuoteEvidence, _ atlas: Atlas) -> [NoteFact] {
        var out = [NoteFact("Footnote in \(atlas.name(l.nt, l.ntTo))", "“\(n.n)”")]
        if let m = n.m, !m.isEmpty { out.append(NoteFact("Footnote in \(atlas.name(l.ot, l.otTo))", "“\(m)”")) }
        if n.has(QuoteEvidence.septuagint) { out.append(NoteFact("Septuagint", "The footnote points to it too (“LXX”): the Greek translation of the Old Testament that the New Testament often quotes. Its wording can differ from the Hebrew, which the BSB translates.")) }
        if n.has(QuoteEvidence.scrolls) { out.append(NoteFact("Dead Sea Scrolls", "The footnote points to them too (“DSS”): Hebrew scrolls copied in the centuries around the time of Jesus, among the oldest copies of the Old Testament known.")) }
        if n.has(QuoteEvidence.part) { out.append(NoteFact("Compared with", "Only the words that come from this passage, since the footnote names several.")) }
        out.append(NoteFact("Words in common", n.wordsInCommon))
        out.append(NoteFact("Sorted as", QuoteEvidence.why[n.r] ?? (l.isEcho ? "An echo." : "A quotation.")))
        return out
    }

    /// A word of a pair, without the punctuation that follows it, and its sense here.
    private static func word(_ v: Int, _ at: Int, _ atlas: Atlas, _ texts: NoteTexts?) -> (text: String, root: Int?, gloss: String)? {
        guard let w = atlas.text(of: v, in: texts)?.words.first(where: { $0.id == at }) else { return nil }
        var u = Substring(w.text).unicodeScalars
        while let last = u.last, last.properties.isWhitespace || ",.;:!?\u{B7}\u{37E}\u{387}\u{B6}\u{5C3}\u{5C0}\u{5BE}".unicodeScalars.contains(last) { u.removeLast() }
        return (String(Substring(u)), w.root, w.english)
    }
}

extension QuoteLinks {
    /// The links of a verse as the file lists them.
    func inFileOrder(_ v: Int) -> [Link] { on(v, echoes: true).sorted { $0.i < $1.i } }
}
