// What each page of Ask the Bible holds, in order, as the site's panel shows it
// (web/src/ui/ask/AskSheet.tsx), tested against it. AskPages.swift draws it.

import Foundation

struct AskPage: Sendable {
    enum Block: Sendable {
        /// The plain sentence the page opens with.
        case lead(String)
        /// A part of a prepared answer.
        case part(AskPart)
        /// A verse gathered for the question, with the question's words marked.
        case found(Int, [EnglishSearch.Piece])
        case passage(NoteSpan)
        /// The way to every verse of the wider set.
        case all([NoteSpan], count: Int)
        /// Why each part is in the answer: its place, and what ties it.
        case why([(name: String, ties: String)])
        /// How gathered verses were found.
        case how([String])
        case source(String)
    }

    static let naves = "Nave’s Topical Bible (1896; this edition CC BY 4.0, Brady Stephenson), used as an index only"
    static let looking = "Finding the verses…"
    static let nothing = "No verses came up for these words. Try asking with other words."
    static let failed = "Sorry, these verses could not be loaded right now."
    static let why = "Why each verse is here"
    static let how = "How these verses were found"
    static let help = "Help, and hope"

    /// Verses gathered, at Simple and from Study on.
    static func most(_ depth: Depth) -> Int { depth >= .study ? 12 : 6 }

    /// The prepared question these verses are for, when the reader asked in other words.
    var prepared: String?
    let blocks: [Block]

    /// A prepared question: its answer in the Bible's words, then its wider set.
    /// `typed`: it was asked in other words. The site says so at Deep only.
    static func question(_ q: AskQuestion, parts: [AskPart], all: [NoteSpan], typed: Bool, depth: Depth, in a: Atlas) -> AskPage {
        var out = parts.map(Block.part)
        out.append(.all(all, count: q.count))
        if depth >= .deep {
            out.append(.why(ties(parts, in: a)))
            out.append(.source("Every word above is the Bible’s (BSB). The wider set of verses was gathered with \(naves)."))
        }
        return AskPage(prepared: typed ? "These verses were prepared for the question “\(q.title)”." : nil, blocks: out)
    }

    /// What ties each part to the question or to the others, in the Bible's own data.
    private static func ties(_ parts: [AskPart], in a: Atlas) -> [(name: String, ties: String)] {
        func name(_ j: Int) -> String { a.label(parts[j].span) }
        func names(_ js: [Int]) -> String { js.map(name).joined(separator: ", ") }
        func isNew(_ j: Int) -> Bool { !a.books[Int(a.verseBook[parts[j].span.from])].isOldTestament }
        return parts.enumerated().map { i, p in
            let t = p.ties
            var why: [String] = []
            if let w = t.w { why.append("it says \(w.map { "“\($0)”" }.joined(separator: ", "))") }
            if let s = t.s { why.append("Nave’s lists it under \(s.joined(separator: ", "))") }
            if let x = t.x { why.append("cross-referenced with \(names(x))") }
            for j in t.q ?? [] { why.append(isNew(i) && !isNew(j) ? "quotes \(name(j))" : "quoted in \(name(j))") }
            // One line per root, with every part that shares it.
            var roots: [(root: Int, parts: [Int])] = []
            for pair in t.r ?? [] {
                if let k = roots.firstIndex(where: { $0.root == pair[1] }) { roots[k].parts.append(pair[0]) } else { roots.append((pair[1], [pair[0]])) }
            }
            for r in roots { why.append("shares the \(a.language(ofRoot: r.root)) word \(a.lemmas.word[r.root]) (“\(a.lemmas.gloss[r.root])”) with \(names(r.parts))") }
            if let q = t.p { why.append("the same passage as \(names(q))") }
            return (name(i), why.joined(separator: "; "))
        }
    }

    /// The verses gathered for a question's own words.
    static func gathered(_ g: Gathered, depth: Depth, in a: Atlas) -> AskPage {
        guard !g.verses.isEmpty else { return AskPage(blocks: [.lead(nothing)]) }
        let shown = g.verses.prefix(most(depth))
        var out = [Block.lead("What the Bible says, in its own words.")]
        out += shown.map { .found($0, EnglishSearch.markWords(a.bsb[$0], g.marks)) }
        if g.verses.count > shown.count { out.append(.all(ranges(g.verses), count: g.verses.count)) }
        if depth >= .deep {
            let words = g.concepts.filter { $0.found > 0 }.map { "\($0.word) (\($0.forms.joined(separator: ", ")))" }.joined(separator: "; ")
            var how = ["Words looked for: \(words.isEmpty ? "none" : words)"]
            if !g.subjects.isEmpty { how.append("Subjects in Nave’s index: \(g.subjects.joined(separator: ", "))") }
            if !g.questions.isEmpty { how.append("Prepared questions near these words: \(g.questions.joined(separator: " · "))") }
            how.append("Verses that hold all the words, sit under a matching subject, and are cross-referenced by the others come first.")
            out.append(.how(how))
            out.append(.source("Every verse is the Bible’s own words (BSB), found by words, by \(naves), and by cross-references, with nothing written in between."))
        }
        return AskPage(blocks: out)
    }

    /// A subject of Nave's index: only its name and where it points.
    static func topic(_ title: String, count: Int, _ t: AskTopic, depth: Depth) -> AskPage {
        var out = [Block.lead("Verses on \(title).")]
        out += t.top.map(Block.passage)
        if count > t.top.count { out.append(.all(t.all, count: count)) }
        if depth >= .deep { out.append(.source("Verses gathered with \(naves).")) }
        return AskPage(blocks: out)
    }

    /// Runs of verses that follow one another, in Bible order.
    static func ranges(_ verses: [Int]) -> [NoteSpan] {
        Set(verses).sorted().reduce(into: [NoteSpan]()) { out, v in
            if let last = out.last, last.to == v - 1 { out[out.count - 1] = NoteSpan(from: last.from, to: v) } else { out.append(NoteSpan(from: v, to: v)) }
        }
    }

    /// The passages under their books, each by its place in the book: "8:3–5".
    static func books(_ spans: [NoteSpan], in a: Atlas) -> [(name: String, spans: [(span: NoteSpan, place: String)])] {
        var out: [(book: Int, name: String, spans: [(span: NoteSpan, place: String)])] = []
        for s in spans {
            let b = Int(a.verseBook[s.from]), name = a.books[b].name
            let label = a.label(s), place = label.hasPrefix("\(name) ") ? String(label.dropFirst(name.count + 1)) : label
            if out.last?.book == b { out[out.count - 1].spans.append((s, place)) } else { out.append((b, name, [(s, place)])) }
        }
        return out.map { ($0.name, $0.spans) }
    }
}

/// The author's own words, with every answer: after the verses where someone is in danger.
enum AskListen {
    static let first = "Ask the Bible is a tool to help you bring your questions to God, but it cannot seek him for you. To hear his answer:"
    static let ways = [
        "Gather with other believers, and let the Holy Spirit speak into your life through them.",
        "Keep praying, and you open yourself to hear his voice.",
        "Read his Word to learn what he sounds like. God is always speaking through his Word: his Word is him speaking.",
    ]
    static let last = "We do not believe this tool has the Holy Spirit. It finds verses by math, by how alike words and meanings are. But we believe God can use anything for his purposes, even AI and algorithms."
}
