import CryptoKit
import XCTest
@testable import BibleAtlas

/// Quotations, prophecies and parallels are the site's: bible-notes-fixtures.json is
/// what its own code says and shows (scripts/bible-notes-fixtures.mjs).
final class BibleNotesTests: XCTestCase {
    private struct Fixtures: Decodable {
        /// By note, book and way of reading: a hash of the line under every verse.
        let lines: [String: [[String]]]
        /// By note, chapter and way of reading: a hash of every verse's page.
        let pages: [String: [Int: [Int: String]]]
        /// By book and way of reading: a hash of the map's colored links.
        let kinds: [[String]]
        let kept: [String: [Int: [Int: String]]]
        /// How many verses have a line.
        let counts: [String: [Int]]
    }

    /// Simple, Study, Deep, and Deep with commentary open.
    private static let ways = [NoteReading(depth: .simple, isOpen: false), .init(depth: .study, isOpen: false), .init(depth: .deep, isOpen: false), .init(depth: .deep, isOpen: true)]
    private static let ids = ["quotes", "prophecies", "parallels"]

    private static func fixtures() throws -> Fixtures {
        try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: Bundle(for: BibleNotesTests.self).url(forResource: "bible-notes-fixtures", withExtension: "json")!))
    }

    private static func hash(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() }

    private static func line(_ id: String, _ v: Int, _ how: NoteReading, _ a: Atlas) async throws -> String? {
        switch id {
        case "quotes": try await BibleNotes.shared.quotes(a).line(v, echoes: how.depth >= .study, a)
        case "prophecies": try await BibleNotes.shared.prophecies(a).line(v, how, a)
        default: try await BibleNotes.shared.parallels(a).line(v, a)
        }
    }

    private static func page(_ id: String, _ v: Int, _ how: NoteReading, _ a: Atlas, words: Bool = true) async throws -> [NoteBlock] {
        switch id {
        case "quotes": try await QuotesPage.blocks(v, how, a, words: words)
        case "prophecies": try await PropheciesPage.blocks(v, how, a, words: words)
        default: try await ParallelsPage.blocks(v, how, a, words: words)
        }
    }

    // MARK: A page in the lines the fixtures are written in

    private static func tidy(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    private static func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    private static func text(_ runs: [WriterRun]) -> String {
        runs.map { switch $0 { case .words(let s): s; case .verses(let v, _, let s): "[v\(v):\(s)]" } }.joined()
    }

    private static func lines(_ v: NoteVerse) -> [String] {
        var out = v.isMissing && v.runs.isEmpty ? ["gap\t\(NoteVerse.missing)"] : []
        let runs = v.runs.map { r in
            let s = r.isShared ? "[m:\(r.text)]" : r.text
            return (s, r.isAround)
        }
        // Words around a quotation can hold a shared word: the site marks it inside them.
        let said = runs.map { $0.1 ? "(q:\($0.0))" : $0.0 }.joined()
        let missing = v.isMissing && v.runs.map(\.text).joined().isEmpty && !v.runs.isEmpty
        out.append("text\t\(trim("\(v.number.map { "^\($0) " } ?? "")\(missing ? NoteVerse.missing : said)"))")
        if let words = v.words {
            out.append("orig\t\(tidy(words.map { "{\($0.text)|\($0.root.map(String.init) ?? "")|\($0.isShared ? "s" : "")\($0.isOther ? "o" : "")\($0.isVariant ? "v" : "")}" }.joined(separator: " ")))")
        }
        return out
    }

    private static func lines(_ c: NoteCard) -> [String] { ["name\t[v\(c.from):\(c.name)]"] + c.notes.map { "note\t\($0)" } + c.verses.flatMap(lines) }

    private static func lines(_ t: ParallelTexts, pick: Int) -> [String] {
        var out: [String] = []
        if let h = t.hint { out.append("hint\t\(h)") }
        if let d = t.deeper { out.append("deeper\t\(d.to.rawValue)|\(d.words)") }
        guard !t.others.isEmpty else { return out + t.plain.flatMap(lines) }
        let at = pick < t.others.count ? pick : 0, other = t.others[at]
        if t.others.count > 1 { out.append("pick\tCompare \(t.home.short) with: \(t.others.enumerated().map { ($0.offset == at ? "*" : "") + $0.element.side.short }.joined(separator: ", "))") }
        for s in [t.home, other.side] {
            out.append("name\t[v\(s.from):\(s.name)]")
            if s.isDoubted { out.append("unsure\t[?\(ParallelTexts.unsure)]") }
        }
        for r in other.rows {
            out.append("row\t\(r.isHere ? "here" : "")")
            out += r.mine.flatMap(lines)
            out.append("with\t")
            out += r.theirs.flatMap(lines)
            if r.isHere, r.theirs.isEmpty { out.append("gap\t\(ParallelTexts.nothing)") }
        }
        return out
    }

    private static func lines(_ blocks: [NoteBlock], pick: Int = 0) -> [String] {
        func doubt(_ s: String?) -> String { s.map { " [?\($0)]" } ?? "" }
        func pair(_ w: (text: String, root: Int?, gloss: String)?) -> String { w.map { "{\($0.text)|\($0.root.map(String.init) ?? "")} \($0.gloss)" } ?? "" }
        return blocks.flatMap { b -> [String] in
            switch b {
            case .lead(let s): return ["lead\t\(s)"]
            case .hint(let s): return ["hint\t\(s)"]
            case .markedHint: return ["hint\t[m:Marked] words are in both passages."]
            case .card(let c): return lines(c)
            case .compare(let t): return lines(t, pick: pick)
            case .says(let v, let name, let words): return ["says\t[v\(v):\(name)]: \(words)"]
            case .writers(let how, let cites): return ["strength\t\(how)"] + cites.flatMap { ["cite\t\(trim($0.quote))", "by\t\(tidy($0.credit)) <\($0.url)|Read it>"] }
            case .closed(let line, let key): return ["closed\t\(line)", "ask\t\(key)"]
            case .commentaryFoot: return ["foot\tCommentary, not God’s Word · See the notice again"]
            case .heading(let s, let unsure): return ["h\t\(s)\(unsure == nil ? "" : " ")\(doubt(unsure))"]
            case .sub(let s): return ["sub\t\(s)"]
            case .text(let runs, let unsure): return ["p\t\(text(runs))\(doubt(unsure))"]
            case .pairs(let p): return p.map { "pair\t\(tidy("\(pair($0.greek)) = \(pair($0.hebrew))\($0.isOften ? " often" : "")"))" }
            case .facts(let f): return f.map { "fact\t\($0.name)\t\(trim($0.lines.joined(separator: " / ")))" }
            case .items(let items): return items.map { "li\t\(trim(text($0.runs)))" }
            case .list(let name, let lists): return ["summary\t\(name)"] + lists.flatMap { l in (l.heading.map { ["h4\t\($0)"] } ?? []) + l.items.map { "li\t\(trim(text($0.runs)))" } }
            case .deeper(let d, let s): return ["deeper\t\(d.rawValue)|\(s)"]
            case .source(let s): return ["source\t\(s)"]
            }
        }
    }

    /// The page, and for parallels again with each other passage chosen.
    private static func whole(_ blocks: [NoteBlock]) -> String {
        var out = lines(blocks), most = 0
        for case .compare(let t) in blocks { most = max(most, t.others.count) }
        for k in stride(from: 1, to: most, by: 1) { out += ["picked\t\(k)"] + lines(blocks, pick: k) }
        return out.joined(separator: "\n")
    }

    // MARK: Against the site

    /// All 31,102 verses, at each level: the line is the site's, word for word.
    func testEveryLineIsTheSites() async throws {
        let a = try await AtlasTests.atlas(), f = try Self.fixtures()
        XCTAssertEqual(a.n, 31_102)
        for id in Self.ids {
            var wrong: [String] = [], counts = [0, 0, 0, 0]
            for (b, book) in a.books.enumerated() {
                for (m, how) in Self.ways.enumerated() {
                    var said = ""
                    for v in book.start..<(b + 1 < a.books.count ? a.books[b + 1].start : a.n) {
                        guard let l = try await Self.line(id, v, how, a) else { continue }
                        counts[m] += 1
                        said += "\(v)\t\(l)\n"
                    }
                    if (said.isEmpty ? "" : Self.hash(said)) != f.lines[id]![b][m] { wrong.append("\(book.name) \(m)") }
                }
            }
            XCTAssertEqual(wrong, [], id)
            XCTAssertEqual(counts, f.counts[id]!, id)
        }
    }

    func testAFewPagesWordForWord() async throws {
        let a = try await AtlasTests.atlas(), f = try Self.fixtures()
        for (id, verses) in f.kept {
            for (v, ways) in verses {
                for (m, want) in ways {
                    let got = Self.whole(try await Self.page(id, v, Self.ways[m], a))
                    for (x, y) in zip(got.split(separator: "\n", omittingEmptySubsequences: false), want.split(separator: "\n", omittingEmptySubsequences: false)) where x != y {
                        XCTFail("\(id) \(a.label(v)) \(m)\napp:  \(x)\nsite: \(y)")
                        break
                    }
                    XCTAssertEqual(got.count, want.count, "\(id) \(v) \(m)")
                }
            }
        }
    }

    /// Every page there is, at every level: the same texts, marks, names, facts, credits and order.
    func testEveryPageIsAsTheSiteHasIt() async throws {
        let a = try await AtlasTests.atlas(), f = try Self.fixtures()
        for id in Self.ids {
            let chapters = f.pages[id]!
            XCTAssertGreaterThan(chapters.count, 50)
            let wrong = try await withThrowingTaskGroup(of: [String].self) { group in
                for (c, ways) in chapters {
                    group.addTask {
                        var out: [String] = []
                        for (m, want) in ways {
                            var all = ""
                            for v in Int(a.chapterStart[c])..<Int(a.chapterStart[c + 1]) {
                                let blocks = try await Self.page(id, v, Self.ways[m], a)
                                if !blocks.isEmpty { all += "\(v)\n\(Self.whole(blocks))\n" }
                            }
                            if Self.hash(all) != want { out.append("\(a.title(a.place(of: Int(a.chapterStart[c])))) \(m)") }
                        }
                        return out
                    }
                }
                return try await group.reduce(into: [String]()) { $0 += $1 }
            }
            XCTAssertEqual(wrong.sorted(), [], id)
        }
    }

    /// The map's colored links: the same passages, kinds and order, for every verse.
    func testEveryColoredLinkIsTheSites() async throws {
        let a = try await AtlasTests.atlas(), f = try Self.fixtures(), notes = BibleNotes.shared
        let q = try await notes.quotes(a), p = try await notes.prophecies(a), r = try await notes.parallels(a)
        for (b, book) in a.books.enumerated() {
            for (m, how) in Self.ways.enumerated() {
                var all = ""
                for v in book.start..<(b + 1 < a.books.count ? a.books[b + 1].start : a.n) {
                    let ks = LinkKinds.found(v, how, q, p, r, a)
                    if !ks.isEmpty { all += "\(v)\t\(ks.map { "\($0.passage.lowerBound) \($0.kind.id)" }.joined(separator: ","))\n" }
                }
                XCTAssertEqual(all.isEmpty ? "" : Self.hash(all), f.kinds[b][m], "\(book.name) \(m)")
            }
        }
    }

    /// What the links screen steps through: every colored link is lit at every level, each whole.
    func testColoredLinksAreAlwaysLit() async throws {
        let a = try await AtlasTests.atlas()
        // Mark 2:5 is also told in Matthew 9:1–8 and Luke 5:17–26, which are no cross-references of it.
        let v = a.verse(Place(book: 40, chapter: 2), 5), here = await VerseLinks.of(v, depth: .simple, in: a)
        let lit = VerseLinks.steps(here.all, VerseLinks.first(.simple), kinds: here.kinds)
        XCTAssertEqual(lit.links.filter { here.kinds[$0.verse] != nil }.map { a.label($0.verse, span: $0.span) }, ["Matthew 9:1–8", "Luke 5:17–26"])
        XCTAssertEqual(here.kinds.values.first?.words(fromNew: true), "Also told here")
        XCTAssertEqual(lit.links[lit.strongest].verse, a.links(of: v).first?.verse)
        // Matthew 3:3 quotes Isaiah 40:3, but a fulfilment comes first.
        let q = a.verse(Place(book: 39, chapter: 3), 3), isaiah = a.verse(Place(book: 22, chapter: 40), 3)
        let kinds = await LinkKinds.of(q, depth: .simple, in: a), back = await LinkKinds.of(isaiah, depth: .simple, in: a)
        XCTAssertEqual(kinds[isaiah]?.words(fromNew: true), "The prophecy fulfilled here")
        XCTAssertEqual(back[q]?.words(fromNew: false), "Its fulfilment")
        // Romans 4:3 quotes Genesis 15:6.
        let paul = a.verse(Place(book: 44, chapter: 4), 3), abram = a.verse(Place(book: 0, chapter: 15), 6)
        let quoted = await LinkKinds.of(paul, depth: .simple, in: a), quotes = await LinkKinds.of(abram, depth: .simple, in: a)
        XCTAssertEqual(quoted[abram]?.words(fromNew: true), "Quoted here")
        XCTAssertEqual(quotes[paul]?.words(fromNew: false), "Quotes this verse")
        // An echo waits for Study.
        let simple = await LinkKinds.of(a.verse(Place(book: 39, chapter: 1), 23), depth: .simple, in: a), study = await LinkKinds.of(a.verse(Place(book: 39, chapter: 1), 23), depth: .study, in: a)
        XCTAssertFalse(simple.values.contains(.echo))
        XCTAssertTrue(study.values.contains(.echo))
    }

    // MARK: What the notes rest on

    /// People's words are never there before the notice, at any level.
    func testWritersWaitForTheNotice() async throws {
        let a = try await AtlasTests.atlas()
        for v in 0..<a.n {
            for how in Self.ways.dropLast() {
                for b in try await PropheciesPage.blocks(v, how, a, words: false) {
                    if case .writers = b { XCTFail("\(a.label(v)) shows writers") }
                    if how.depth < .deep, case .closed = b { XCTFail("\(a.label(v)) names writers above Deep") }
                }
            }
        }
        // Genesis 3:15: only writers name it.
        let v = a.verse(Place(book: 0, chapter: 3), 15), p = try await BibleNotes.shared.prophecies(a)
        XCTAssertNil(p.line(v, Self.ways[2], a))
        XCTAssertNotNil(p.line(v, Self.ways[3], a))
        XCTAssertNil(p.line(v, NoteReading(depth: .study, isOpen: true), a))
    }

    func testTheVersesOnlyInOtherEditions() async throws {
        let a = try await AtlasTests.atlas()
        for (b, book) in a.books.enumerated() {
            let t = try await TextStore.shared.book(book.osis)
            for v in book.start..<(b + 1 < a.books.count ? a.books[b + 1].start : a.n) {
                let words = a.text(of: v, in: [b: t])!.words
                XCTAssertEqual(!a.bsb[v].isEmpty && !words.isEmpty && words.allSatisfy(\.otherEditionsOnly), a.isInOtherEditionsOnly(v), a.label(v))
            }
        }
    }

    func testEveryWorkIsCredited() async throws {
        let a = try await AtlasTests.atlas()
        for id in ["bsb-usfm", "macula-hebrew", "tbesg", "tbesh", "henry-complete", "calvin-commentaries", "catena-aurea"] {
            XCTAssertTrue(UsedSources.all.contains { $0.id == id }, id)
            XCTAssertTrue(a.meta.sources.contains { $0.id == id }, id)
        }
    }

    func testHowLongTheyTake() async throws {
        let a = try await AtlasTests.atlas(), clock = ContinuousClock()
        func took(_ what: String, under: Duration, _ act: () async throws -> Void) async rethrows {
            let t = try await clock.measure { try await act() }
            print("SPEED \(what):", t)
            XCTAssertLessThan(t, under, what)
        }
        let fresh = BibleNotes()
        try await took("read what every line needs", under: .milliseconds(200)) { _ = (try await fresh.quotes(a), try await fresh.prophecies(a), try await fresh.parallels(a)) }
        try await took("read the evidence", under: .milliseconds(200)) { _ = (try await fresh.quoteNotes(a), try await fresh.prophecyNotes()) }
        let v = a.verse(Place(book: 40, chapter: 2), 5)
        try await took("three lines", under: .milliseconds(20)) { for id in Self.ids { _ = try await Self.line(id, v, Self.ways[1], a) } }
        _ = try await fresh.details(ofBook: 40, a)
        // The longest there are: Psalm 110:1 is quoted most; Luke 1 to 24 has the longest passages.
        for (id, v) in [("quotes", a.verse(Place(book: 18, chapter: 110), 1)), ("prophecies", a.verse(Place(book: 22, chapter: 53), 5)), ("parallels", v), ("parallels", a.verse(Place(book: 12, chapter: 1), 10))] {
            for m in [0, 1, 3] {
                _ = try await Self.page(id, v, Self.ways[m], a)
                try await took("\(id) \(a.label(v)) \(m)", under: .milliseconds(300)) { _ = try await Self.page(id, v, Self.ways[m], a) }
            }
        }
    }
}
