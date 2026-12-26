import CryptoKit
import SwiftUI
import XCTest
@testable import BibleAtlas

/// The notes on words and people are the site's: notes-words-fixtures.json is what the
/// site's own lines and panels show (scripts/notes-words-fixtures.mjs).
final class NotesWordsTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Note: Decodable {
            let title: String, level: String
            /// By book: every verse's line, and every page at a level, each as one hash.
            let lines: [String]
            let pages: [String: [String]]
        }
        struct Page: Decodable { let id: String, verse: Int, level: String, lines: [String] }
        let notes: [String: Note]
        let pages: [Page]
        /// The note, "book.chapter", its line, its page at each level.
        let chapters: [[String]]
        let walk: String, stops: Int, closed: String
    }

    private static func fixtures() throws -> Fixtures {
        try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: Bundle(for: NotesWordsTests.self).url(forResource: "notes-words-fixtures", withExtension: "json")!))
    }

    private static func hash(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() }

    /// Everything the pages are drawn from.
    private struct All: @unchecked Sendable {
        let a: Atlas
        let aramaic: AramaicData, deep: AramaicDeep, wordplay: WordplayData
        let readings: ReadingsData, people: PeopleData
        /// Every verse's original words.
        let words: [[OriginalWord]]
    }

    @MainActor private static var kept: All?
    @MainActor private static func all() async throws -> All {
        if let kept { return kept }
        let a = try await AtlasTests.atlas()
        var words: [[OriginalWord]] = []
        for b in a.books { words += try await TextStore.shared.book(b.osis).chapters.flatMap { $0.map(\.words) } }
        let x = await (AramaicNote.data.get(a), AramaicNote.deep.get(a), WordplayNote.data.get(a), ReadingsNote.notes.get(a), PeopleNote.data.get(a))
        let all = try All(a: a, aramaic: XCTUnwrap(x.0), deep: XCTUnwrap(x.1), wordplay: XCTUnwrap(x.2), readings: XCTUnwrap(x.3), people: XCTUnwrap(x.4), words: words)
        kept = all
        return all
    }

    @MainActor private static let notes: [any VerseNote] = [AramaicNote(), WordplayNote(), ReadingsNote(), PeopleNote()]

    // MARK: The lines the fixtures are written in

    private static func runs(_ r: [WriterRun]) -> String {
        r.map { if case .verses(let v, _, let s) = $0 { "[go \(v)|\(s)]" } else if case .words(let s) = $0 { s } else { "" } }.joined()
    }
    private static func passage(_ v: Int, _ d: Depth) -> String { "passage\t\(v)\(d == .deep ? " and its original words" : "")" }
    private static func sure(_ c: String) -> String { c == "widely agreed" ? c : "‹\(c)›" }
    private static func said(_ out: [String]) -> [String] {
        out.map { l in
            let p = l.split(separator: "\t", maxSplits: 1)
            return "\(p[0])\t\(p[1].split(whereSeparator: \.isWhitespace).joined(separator: " "))"
        }
    }

    private static func sources(_ s: [String], _ x: All) -> [String] {
        s.isEmpty ? [] : ["h3\tSources"] + s.map { t in ShelfWorks.id(for: t).map { "li\t[source \($0)|\(t)]" } ?? "li\t\(t)" }
    }

    private static func aramaic(_ es: [AramaicData.Entry], _ v: Int, _ d: Depth, _ x: All) -> [String] {
        let w = AramaicWords.self
        var out = ["lead\t\(w.lead(v, es, x.a))"]
        for e in es {
            out += ["say\t\(e.word)\(e.isUnsure ? " ‹\(e.certainty)›" : "")", "means\t\(e.means)"]
            if let s = e.english(at: v) { out.append("meta\t\(s)") }
            out += ["meta\t\(e.said(at: v))", "note\t\(runs(e.note.runs(x.a)))"]
            guard d >= .study else { continue }
            let main = e.main(at: v)
            out += [
                "figcaption\t\(e.lettersCaption.isEmpty ? "\(e.language)\(e.isUnsure ? " ‹\(w.suggested)›" : "")" : e.lettersCaption)", "sq\t\(e.aramaic)",
                "figcaption\t\(main == nil ? w.inGreek : "\(w.followed) ‹\(w.differ)›")", "gk\t\(e.greek(at: v))",
            ]
            if !e.lettersNote.isEmpty { out.append("hint\t\(e.lettersNote)") }
            if let s = e.mainLine(at: v) { out.append("hint\t\(s)") }
        }
        let why = w.why(v, es, x.a)
        if d >= .study { out.append("hint\t\(w.hint)") }
        out += [passage(v, d), "h3\t\(why.title)", "p\t\(why.body)"]
        if d < .study { out.append("deeper\tstudy \(w.toLetters(es))") }
        if d == .study { out.append("deeper\tdeep \(w.toDeep)") }
        if d >= .deep {
            for e in es {
                out.append("h3\t\(e.word): more detail")
                let more = x.deep.entries[e.id]
                if let more {
                    out.append("p\t\(runs(more.deep.runs(x.a)))")
                    if !more.aramaicNote.parts.isEmpty { out.append("hint\t\(runs(more.aramaicNote.runs(x.a)))") }
                }
                out += ["fact\tLanguage: \(e.language)", "fact\tHow sure: \(sure(e.certainty))", "fact\t\(w.capital(e.verb)): \(e.speaker(at: v))", "fact\tKept in: \(runs(e.places(from: v, x.a)))", "h3\tWord study"]
                for r in e.roots {
                    let l = x.a.lemmas
                    out.append("li\t[word \(r)|\(l.word[r]) “\(l.gloss[r])”](\(x.a.language(ofRoot: r)) · \(l.key[r])\(x.aramaic.roots[r].map { " · \(sure($0.certainty))" } ?? ""))")
                    if let s = x.deep.roots["\(r)"], !s.isEmpty { out.append("hint\t\(s)") }
                }
                out += sources(more?.sources ?? [], x)
            }
        }
        return out + ["source\t\(w.source(section: false, deep: d >= .deep))"]
    }

    private static func aramaic(_ s: AramaicData.Section, _ v: Int, _ d: Depth, _ x: All) -> [String] {
        let w = AramaicWords.self
        var out = ["lead\t\(w.lead(s, x.a))", "note\t\(runs(s.note.runs(x.a)))"]
        if d >= .study {
            out.append("h3\t\(x.a.pieceName(v)) in the original")
            for r in w.runs(s, v, x.words[v]) { out += ["run\t(\(r.name))", "verse\t" + r.words.map { "[\($0.root.map { "word \($0)" } ?? "set")|\($0.text)]" }.joined(separator: " ")] }
            out.append("hint\t\(w.runsHint)")
        }
        out += [passage(v, d), "h3\t\(w.whyTitle)", "p\t\(w.whyBody)"]
        if d < .study { out.append("deeper\tstudy \(w.toStudy)") }
        if d == .study { out.append("deeper\tdeep \(w.toDeep)") }
        if d >= .deep {
            let more = x.deep.sections[s.id]
            out.append("h3\tMore detail")
            if let more { out.append("p\t\(runs(more.deep.runs(x.a)))") }
            out += ["fact\tWhere: [go \(s.from)|\(x.a.pieceName(s.from, to: s.to))]", "fact\tVerses: \(w.verses(s))", "fact\tHow it was checked: \(w.checked(s))"]
            out += sources(more?.sources ?? [], x)
        }
        return out + ["source\t\(w.source(section: true, deep: d >= .deep))"]
    }

    private static func wordplay(_ v: Int, stop: Int?, _ d: Depth, _ x: All) -> [String] {
        let w = WordplayWords.self, data = x.wordplay, s = data.said
        let here = stop.map { data.walk[$0] } ?? v
        let plays = (stop == nil ? data.plays[v] : data.stops[here]) ?? []
        var out = stop == nil ? [] : ["where\t[go \(here)|\(x.a.label(here))]"]
        out.append("lead\t\(w.lead(plays, s))")
        for p in plays {
            out += ["kind\t\(p.kind)\(p.isUnsure ? "‹\(p.strength)›" : d >= .study ? " · \(p.strength)" : "")", "text\t\(p.text)"]
            if d >= .study, !p.roots.isEmpty {
                out.append("words\t" + p.roots.map { r in
                    let letters = WordplayLetters.of(r, in: p, s).map { $0.isShared ? "{\($0.text)}" : $0.text }.joined()
                    return "[word \(r.root)|(\(letters))(\(s.say(r.root)))(\((w.english(x.words[r.verse], r) ?? x.a.lemmas.gloss[r.root]).trimmingCharacters(in: .whitespaces)))]"
                }.joined())
            }
            if d >= .study { out += p.beside(here).map { passage($0, d) } }
            if d >= .deep, !p.evidence.isEmpty { out.append("deep\tBehind this note: \(p.evidence).") }
        }
        let langs = s.languages(plays), walk = data.around(v, stop: stop)
        if d < .study, !langs.isEmpty { out.append("deeper\tstudy See the \(pieceList(langs)) words") }
        func key(_ name: String, _ to: Int?) -> String { "[\(to.map { "stop \($0)" } ?? "none")|\(name)]" }
        out.append("walk\t\(key("Previous", walk.before))Wordplay walk\(walk.number > 0 ? ": \(walk.number) of \(data.walk.count)" : "")\(key("Next", walk.after))")
        return out + ["foot\t\(AfterNotice<EmptyView>.reminder)", "source\t\(w.source)"]
    }

    private static func poem(_ p: WordplayData.Poem, _ d: Depth, _ x: All) -> [String] {
        let w = WordplayWords.self
        var out = ["lead\t\(w.poemLead)"]
        for l in PoemPage.parts(p, d) {
            out.append("\(l.isExtra ? "extra" : "li")\t[go \(l.verse)|(\(x.wordplay.letters[l.letter]))(\(WordplaySounds.letterNames[l.letter]))(v. \(x.a.number(of: l.verse)))]\(l.isInOtherCopies ? "‹other copies›" : "")\(l.isExtra ? "‹extra›" : "")")
        }
        if let m = w.missing(p) { out.append("missing\t\(m)") }
        out.append("hint\t\(w.poemHint)")
        if d < .deep { out.append("deeper\tdeep \(w.deeper(p))") } else {
            if !p.note.isEmpty { out.append("p\t\(WordplayData.smart(p.note))") }
            out += ["fact\tVerses: \(x.a.label(p.from)) to \(x.a.label(p.to))", "fact\tHow checked: \(w.poemChecked)"]
        }
        return out + ["source\t\(w.poemSource)"]
    }

    private static func readings(_ v: Int, _ d: Depth, _ x: All) -> [String] {
        let w = ReadingsWords.self, notes = x.readings.notes[v] ?? []
        guard !notes.isEmpty else { return [] }
        var out = ["lead\t\(w.lead(notes, on: v))"]
        for (on, ns) in ReadingsData.byVerse(notes) {
            out += ["side\t\(w.here)", "section\t[go \(on)|\(x.a.label(on))]"]
            let text = w.pieces(x.a.bsb[on], ns).map { p in
                switch p {
                case .letter(let i): "^\(w.letter(i)) "
                case .words(let s, let isMarked): isMarked ? "{\(s)}" : s
                }
            }.joined()
            if !text.trimmingCharacters(in: .whitespaces).isEmpty { out.append("p\t\(text)") }
            for (i, n) in ns.enumerated() { if let s = w.follows(n) { out.append("who\t\(ns.count > 1 ? "^\(w.letter(i)) " : "")\(s)") } }
            out.append("side\t\(w.there)")
            for (i, n) in ns.enumerated() {
                if n.at != nil { out.append("note\t^\(w.letter(i))") }
                if n.isPrinted {
                    out += ["h4\t\(w.says)", "words\t\(n.foot)"]
                    if let k = w.key(n) { out.append("who\t\(k)") }
                }
                for o in n.others {
                    out.append("h4\t\(w.heading(o, x.a))")
                    for (k, q) in o.q.enumerated() { out.append("words\t\(k > 0 ? "or " : "")\(w.quoted(q))") }
                    out.append("who\t\(w.whose(o))")
                }
            }
        }
        if d >= .deep {
            let parted = notes.filter { !$0.isPrinted }
            if !parted.isEmpty { out.append("h3\t\(w.printed(parted.count))") }
            out += parted.map { "foot\t\(x.a.label($0.on)): \($0.foot)" }
            out += ["h3\t\(w.original)", passage(notes[0].on, d)]
        }
        return out + ["source\t\(w.source)"]
    }

    /// The people of a verse as the site lists them, one under the other; `open` with every verse asked for.
    private static func people(_ v: Int, open: Bool, _ d: Depth, _ x: All) -> [String] {
        let w = PeopleWords.self, here = x.people.at[v] ?? []
        var out = ["lead\t\(w.lead(x.a.label(v)))"]
        for i in here {
            let p = x.people.people[i], others = p.others(than: v)
            out += ["name\t\(p.name)", "count\t\(p.count)\(p.verses.count > 1 ? " [mark \(p.verses.count)|Mark them on the map]" : "")"]
            if !p.kin.isEmpty {
                out.append("family\t" + p.kin.map { k in
                    "\(k.name): " + k.people.map { j in "[\(here.contains(j) ? "to \(x.people.people[j].name)" : "person \(j)")|\(x.people.people[j].name)]" }.joined(separator: ", ")
                }.joined(separator: " · "))
            }
            if !p.said.isEmpty { out.append("said\t" + p.said.map { "[go \($0.verse)|\(x.a.label($0.verse))] \($0.line)" }.joined(separator: " ")) }
            out += others.first.map { passage($0, d) }
            if !others.rest.isEmpty {
                out.append(open ? "all\t\(others.rest.map { "[go \($0)|\(x.a.label($0))]" }.joined(separator: " · "))" : "person\t[set|\(p.every("\(others.rest.count)"))]")
            }
        }
        if d >= .deep { out.append("how\t\(w.how) [source theographic|\(w.about)]") }
        return out + ["source\t\(w.source)"]
    }

    private static func page(_ id: String, _ v: Int, _ d: Depth, open: Bool = false, _ x: All) -> [String] {
        switch id {
        case "aramaic":
            guard let at = x.aramaic.verses[v] else { return [] }
            return said(at.section.map { aramaic($0, v, d, x) } ?? aramaic(at.entries, v, d, x))
        case "wordplay": return said(wordplay(v, stop: nil, d, x))
        case "readings": return said(readings(v, d, x))
        default: return said(people(v, open: open, d, x))
        }
    }

    // MARK: Against the site

    /// All 31,102 verses, at every level: the same words, or nothing where the site has nothing.
    @MainActor func testEveryLineIsTheSites() async throws {
        let a = try await AtlasTests.atlas(), f = try Self.fixtures()
        for n in Self.notes {
            let want = try XCTUnwrap(f.notes[n.id])
            XCTAssertEqual(n.title, want.title)
            XCTAssertEqual(n.depth.rawValue, want.level)
            for d in Depth.allCases {
                var text = [String](repeating: "", count: a.books.count), some = 0
                for v in 0..<a.n {
                    let line = await n.line(v, depth: d, in: a)
                    XCTAssertNotEqual(line, "")
                    if line != nil { some += 1 }
                    text[Int(a.verseBook[v])] += "\(v)\t\(line ?? "")\n"
                }
                if d < n.depth { XCTAssertEqual(some, 0, "\(n.id) shows below its level"); continue }
                XCTAssertGreaterThan(some, 60)
                let wrong = zip(text, want.lines).enumerated().filter { Self.hash($0.element.0) != $0.element.1 }.map { a.books[$0.offset].name }
                XCTAssertEqual(wrong, [], "\(n.id) at \(d.name): books whose lines differ")
            }
        }
        XCTAssertEqual(Self.notes.filter(\.isCommentary).map(\.id), ["wordplay"])
    }

    /// A few pages, line by line, to read when something differs.
    @MainActor func testAFewPagesWordForWord() async throws {
        let x = try await Self.all(), f = try Self.fixtures()
        XCTAssertGreaterThan(f.pages.count, 20)
        for p in f.pages {
            let got = Self.page(p.id, p.verse, Depth(rawValue: p.level)!, x)
            for (g, w) in zip(got, p.lines) where g != w { XCTFail("\(p.id) \(p.verse) \(p.level)\napp:  \(g)\nsite: \(w)"); break }
            XCTAssertEqual(got.count, p.lines.count, "\(p.id) \(p.verse) \(p.level)")
        }
    }

    /// Every page there is, at every level: the same words, names, passages, order and sources.
    @MainActor func testEveryPageIsTheSites() async throws {
        let x = try await Self.all(), f = try Self.fixtures()
        for (id, want) in f.notes {
            let lines: [Int: Bool] = switch id {
            case "aramaic": x.aramaic.verses.mapValues { _ in true }
            case "wordplay": x.wordplay.lines.mapValues { _ in true }
            case "readings": x.readings.notes.mapValues { _ in true }
            default: x.people.at.mapValues { _ in true }
            }
            for d in Depth.allCases where d.rawValue >= "" && d >= Depth(rawValue: want.level)! {
                let hashes = await withTaskGroup(of: (Int, String).self) { group in
                    for b in x.a.books.indices {
                        group.addTask {
                            var text = ""
                            let from = x.a.books[b].start, to = b + 1 < x.a.books.count ? x.a.books[b + 1].start : x.a.n
                            for v in from..<to where lines[v] != nil {
                                for open in id == "people" ? [false, true] : [false] { text += "\(v)\n\(Self.page(id, v, d, open: open, x).joined(separator: "\n"))\n" }
                            }
                            return (b, Self.hash(text))
                        }
                    }
                    return await group.reduce(into: [Int: String]()) { $0[$1.0] = $1.1 }
                }
                let wrong = want.pages[d.rawValue]!.enumerated().filter { hashes[$0.offset] != $0.element }.map { x.a.books[$0.offset].name }
                XCTAssertEqual(wrong, [], "\(id) at \(d.name): books whose pages differ")
            }
        }
    }

    @MainActor func testTheChaptersAndTheWalk() async throws {
        let x = try await Self.all(), f = try Self.fixtures()
        var count = 0
        for n in [AramaicNote(), WordplayNote()] as [any ChapterNote] {
            for b in x.a.books.indices {
                for c in 1...x.a.books[b].chapters.count {
                    let p = Place(book: b, chapter: c)
                    let line = await n.line(p, depth: .simple, in: x.a), want = f.chapters.first { $0[0] == n.id && $0[1] == "\(b).\(c)" }
                    XCTAssertEqual(line, want?[2], x.a.title(p))
                    guard let want else { continue }
                    count += 1
                    for (i, d) in Depth.allCases.enumerated() {
                        let got = if let poem = x.wordplay.poems[p], n.id == "wordplay" { Self.poem(poem, d, x) } else {
                            Self.aramaic(x.aramaic.chapters[p]!.section, max(x.aramaic.chapters[p]!.section.from, x.a.verses(in: p).lowerBound), d, x)
                        }
                        XCTAssertEqual(Self.hash(Self.said(got).joined(separator: "\n")), want[3 + i], "\(n.id) \(x.a.title(p)) \(d.name)")
                    }
                }
            }
        }
        XCTAssertEqual(count, f.chapters.count)
        XCTAssertEqual(x.wordplay.walk.count, f.stops)
        XCTAssertEqual(Self.hash(x.wordplay.walk.indices.map { "\($0)\n\(Self.said(Self.wordplay(0, stop: $0, .study, x)).joined(separator: "\n"))\n" }.joined()), f.walk)
        let closed = x.wordplay.lines.keys.sorted().map { v in
            let c = WordplayWords.closed(x.wordplay.plays[v]!)
            return "\(v)\t\(c.line)\t\(c.button)\t\(WordplayWords.source)\n"
        }.joined()
        XCTAssertEqual(Self.hash(closed), f.closed)
    }

    // MARK: What only the app has

    @MainActor func testWhatAPageOpensIsThere() async throws {
        let x = try await Self.all()
        for p in x.people.people {
            XCTAssertFalse(p.verses.isEmpty)
            XCTAssertTrue(p.family.joined().allSatisfy(x.people.people.indices.contains), p.name)
        }
        for w in ["theographic"] + x.deep.entries.values.flatMap(\.sources).compactMap({ ShelfWorks.id(for: $0) }) + x.deep.sections.values.flatMap(\.sources).compactMap({ ShelfWorks.id(for: $0) }) {
            XCTAssertNotNil(try WriterShelf.shared.source(w), w)
        }
    }

    @MainActor func testSpeed() async throws {
        let a = try await AtlasTests.atlas()
        func ms(_ work: () throws -> Void) rethrows -> Double {
            let from = ContinuousClock.now
            try work()
            let c = (ContinuousClock.now - from).components
            return Double(c.seconds) * 1000 + Double(c.attoseconds) / 1e15
        }
        let took = try [
            ("aramaic", ms { _ = try AramaicData(a) }), ("aramaic deep", ms { _ = try AramaicDeep.read() }), ("wordplay", ms { _ = try WordplayData(a) }),
            ("readings lines", ms { _ = try ReadingsLines() }), ("readings notes", ms { _ = try ReadingsData() }), ("people", ms { _ = try PeopleData() }),
        ]
        for (name, t) in took {
            print(String(format: "SPEED notes, first read of %@: %.1f ms", name, t))
            XCTAssertLessThan(t, 2000, name)
        }
        for n in Self.notes { _ = await n.line(0, depth: .deep, in: a) }
        let from = ContinuousClock.now
        for v in stride(from: 0, to: a.n, by: 31) { for n in Self.notes { _ = await n.line(v, depth: .deep, in: a) } }
        let each = Double((ContinuousClock.now - from).components.attoseconds) / 1e15 / 1004
        print(String(format: "SPEED notes, four lines of a verse once read: %.3f ms", each))
        XCTAssertLessThan(each, 5)
    }
}
