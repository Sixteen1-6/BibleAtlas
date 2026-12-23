// Ask the Bible against the site's own answers and panels (scripts/ask-fixtures.mjs).

import CryptoKit
import XCTest
@testable import BibleAtlas

@MainActor final class AskTests: XCTestCase {
    struct Fixtures: Decodable {
        struct Match: Decodable { let text: String, rows: [String], quoted: [String]? }
        struct Answer: Decodable { let text: String, `is`: String, hash: String }
        struct Pages: Decodable { let questions: [String], whole: [String], topics: [String], live: [String], sample: String, topic: String, gathered: String }
        let match: [Match], answers: [Answer]
        let pages: [String: Pages]
        let frames: [String]
        let line: [String: String], panel: [String: String], naves: [String: String], navesDeep: [String: String]
        let lines: [String: String]
        let navesShown: Int
        let navesLines: [String: String]
    }

    static var kept: Fixtures?
    func fixtures() throws -> Fixtures {
        if let f = Self.kept { return f }
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "ask-fixtures", withExtension: "json"))
        let f = try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
        Self.kept = f
        return f
    }

    func hash(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() }

    /// One hash for each run of `by`, as the fixtures have them.
    func runs(_ list: [String], _ by: Int) -> [String] {
        stride(from: 0, to: list.count, by: by).map { hash(list[$0..<min($0 + by, list.count)].joined(separator: "\n\n")) }
    }

    func byBook(_ lines: [String], _ a: Atlas) -> [String: String] {
        var out: [String: String] = [:]
        for (i, b) in a.books.enumerated() {
            let from = a.verse(Place(book: i, chapter: 1), 1), to = i + 1 < a.books.count ? a.verse(Place(book: i + 1, chapter: 1), 1) : a.n
            out[b.osis] = hash(lines[from..<to].joined(separator: "\n"))
        }
        return out
    }

    func seconds(_ d: Duration) -> String { String(format: "%.1f ms", Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15) }

    // MARK: What a search offers

    func testRowsEqualTheSites() async throws {
        let ix = try await unwrap(AskBook.index()), f = try fixtures()
        XCTAssertEqual([ix.questions.count, ix.titles.topics.count], [1925, 4672])
        func row(_ x: Asked) -> String {
            let l = ix.label(x)
            let kind = switch x { case .question: "question"; case .topic: "topic"; case .live: "live"; case .care: "care" }
            return "\(kind)|\(l.title)|\(l.note)"
        }
        var worst = Duration.zero, all = Duration.zero
        for m in f.match {
            var got: [Asked] = []
            let t = ContinuousClock().measure { got = ix.match(m.text) }
            worst = max(worst, t)
            all += t
            // The site says "1 verses".
            let site = [m.rows, m.quoted ?? m.rows].map { $0.map { $0.hasSuffix("|1 verses") ? String($0.dropLast()) : $0 } }
            XCTAssertEqual(got.map(row), site[0], m.text)
            XCTAssertEqual(ix.match(m.text, quoted: true).map(row), site[1], "\(m.text) (a verse's words)")
        }
        print("Ask the Bible, rows: \(f.match.count) searches; \(seconds(all / f.match.count)) each, \(seconds(worst)) at most")
    }

    private func unwrap<T>(_ x: T?) throws -> T { try XCTUnwrap(x) }

    /// What a search offers for words with a slip in them.
    private func offered(_ text: String) async throws -> [String] {
        let a = try await AtlasTests.atlas(), ix = try await unwrap(AskBook.index())
        let found = await SearchEngine.shared(a).answer(text)
        return await ix.asked(for: try unwrap(found)).map { ix.label($0).title }
    }

    func testAMisspeltQuestionIsStillAsked() async throws {
        for (typed, meant) in [("i feel depresed", "i feel depressed"), ("i am so lonley", "i am so lonely"), ("wat is love", "what is love"),
                               ("wat does the bibel say about mony", "what does the bible say about money"),
                               ("what does the bibel say about divorse", "what does the bible say about divorce")] {
            let got = try await offered(typed), want = try await offered(meant)
            print("MISSPELT \(typed): \(got) | \(meant): \(want)")
            XCTAssertTrue(got.contains(try unwrap(want.first)), typed)
            XCTAssertFalse(got.contains(typed), typed)
        }
        // Someone in danger is met first, with a slip in the words too.
        for typed in ["i want to kil myself", "i want to kill myslef", "i want to end my lief"] {
            let got = try await offered(typed), found = await SearchEngine.shared(try await AtlasTests.atlas()).answer(typed)
            XCTAssertTrue(got.first == "Help, and hope" || found?.isHelp == true, "\(typed): \(got)")
        }
        for typed in ["asdfgh qwerty", "zzzz", "wifi pasword", "computer", "pizza", "i want to dye my hair", "netflix"] {
            let got = try await offered(typed)
            print("STRANGE \(typed): \(got)")
        }
    }

    // MARK: What is found

    private func said(_ x: AskFound, _ ix: AskIndex) -> (short: String, whole: String) {
        switch x {
        case .question(let q): return ("question \(ix.questions[q].id)", "question \(ix.questions[q].id)")
        case .gathered(let g):
            // The browser sorts by UTF-16 units, and these are lower-case words and digits.
            let marks = g.marks.sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) }.joined(separator: " ")
            let concepts = g.concepts.map { "\($0.word)(\($0.forms.joined(separator: ",")))\($0.found)" }.joined(separator: ";")
            let verses = g.verses.map(String.init)
            return ("\(verses.count) \(verses.prefix(6).joined(separator: " "))", [verses.joined(separator: " "), marks, concepts, g.subjects.joined(separator: ";"), g.questions.joined(separator: ";")].joined(separator: "\n"))
        }
    }

    func testAnswersEqualTheSites() async throws {
        let a = try await AtlasTests.atlas(), f = try fixtures()
        let start = ContinuousClock.now
        let tools = try await unwrap(AskBook.tools(a))
        print("Ask the Bible, ready: \(seconds(ContinuousClock.now - start))")
        var worst = (Duration.zero, ""), all = Duration.zero, gathered: [Gathered] = [], wrong = 0
        // Side by side: one after another they take minutes without the compiler's optimizing.
        let found = try await withThrowingTaskGroup(of: (Int, AskFound, Duration).self) { group in
            for (i, x) in f.answers.enumerated() {
                group.addTask {
                    let began = ContinuousClock.now
                    let got = try AskBook.find(x.text, tools)
                    return (i, got, ContinuousClock.now - began)
                }
            }
            return try await group.reduce(into: [Int: (AskFound, Duration)]()) { $0[$1.0] = ($1.1, $1.2) }
        }
        for (i, x) in f.answers.enumerated() {
            let (got, took) = try unwrap(found[i])
            all += took
            if took > worst.0 { worst = (took, x.text) }
            if case .gathered(let g) = got { gathered.append(g) }
            let s = said(got, tools.index)
            if s.short != x.is { wrong += 1; XCTFail("\"\(x.text)\": \(s.short) for \(x.is)") }
            else if hash(s.whole) != x.hash { wrong += 1; XCTFail("\"\(x.text)\": the words, subjects or later verses differ\n\(s.whole.suffix(600))") }
        }
        print("Ask the Bible, answers: \(f.answers.count - wrong) of \(f.answers.count) equal; \(seconds(all / f.answers.count)) each, \(seconds(worst.0)) at most (\(worst.1.prefix(40)))")
        // Their pages, at each level.
        for d in Depth.allCases {
            let want = try unwrap(f.pages["\(d)"])
            let pages = gathered.map { drawn(AskPage.gathered($0, depth: d, in: a), d, a) }
            XCTAssertEqual(pages.first, want.gathered)
            XCTAssertEqual(runs(pages, 20), want.live, "\(d)")
        }
    }

    /// Every message of the site's test set: a long check, for which its answers are written first
    /// (ask-fixtures.mjs with a third path) and named in ASK_EVERY.
    func testEveryMessage() async throws {
        guard let path = ProcessInfo.processInfo.environment["ASK_EVERY"] else { throw XCTSkip("ASK_EVERY names no file") }
        let a = try await AtlasTests.atlas(), tools = try await unwrap(AskBook.tools(a))
        let list = try JSONDecoder().decode([Fixtures.Answer].self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        let wrong = await withTaskGroup(of: [String].self) { group in
            let parts = 12
            for k in 0..<parts {
                group.addTask {
                    var out: [String] = []
                    for i in stride(from: k, to: list.count, by: parts) {
                        guard let got = try? AskBook.find(list[i].text, tools) else { out.append(list[i].text); continue }
                        let s = await self.said(got, tools.index)
                        if s.short != list[i].is { out.append("\(list[i].text): \(s.short) for \(list[i].is)") } else if await self.hash(s.whole) != list[i].hash { out.append("\(list[i].text): differs further on") }
                    }
                    return out
                }
            }
            return await group.reduce(into: []) { $0 += $1 }
        }
        print("Ask the Bible, every message: \(list.count - wrong.count) of \(list.count) equal")
        XCTAssertEqual(wrong.prefix(20), [])
    }

    // MARK: Pages

    /// A page as the site's panel draws it: a line for each block, its kind first.
    private func drawn(_ page: AskPage, _ depth: Depth, _ a: Atlas, whole: Bool = false) -> String {
        var out: [String] = []
        func add(_ kind: String, _ s: String) {
            let t = s.replacing(/[\s\u{a0}]+/, with: " ").trimmingCharacters(in: .whitespaces)
            if !t.isEmpty { out.append("\(kind)\t\(t)") }
        }
        func verse(_ v: Int) -> String { a.bsb[v].isEmpty ? AskPassage.missing : a.bsb[v] }
        // The site has this line at Deep only, under the books. Here it is at every level, at the top.
        var prepared = depth == .deep ? page.prepared : nil
        for b in page.blocks {
            switch b {
            case .lead(let s): add("p", s)
            case .part(let p):
                if let w = p.words, !whole { add("p", "\(p.isAfterStart ? "… " : "")\(w)\(p.isBeforeEnd ? " …" : "")") }
                else { add("p", (p.span.from...p.span.to).map { "\(p.span.count > 1 ? "\(a.number(of: $0)) " : "")\(verse($0)) " }.joined()) }
                add("footer", a.label(p.span) + (p.isCut ? (whole ? AskPassage.part : AskPassage.whole) : ""))
            case .found(let v, let pieces):
                add("section", a.label(v))
                add("p", a.bsb[v].isEmpty ? AskPassage.missing : pieces.map { $0.mark ? "[\($0.text)]" : $0.text }.joined())
            case .passage(let s): add("passage", a.label(s))
            case .all(let spans, let count):
                let n = count.formatted(AskIndex.commas)
                add("p", depth >= .study ? "\(n) verses in all, lit on the map." : "See all \(n) verses on the map ›")
                all = spans
            case .why(let list):
                add("h3", AskPage.why)
                for x in list { add("li", "\(x.name): \(x.ties)") }
                books()
            case .how(let list):
                books()
                add("h3", AskPage.how)
                for x in list { add("li", x) }
            case .source(let s):
                books()
                if let p = prepared { add("source", p) }
                prepared = nil
                add("source", s)
            }
        }
        /// At Deep the panel holds them itself, before how they were found.
        func books() {
            guard let spans = all else { return }
            all = nil
            for b in AskPage.books(spans, in: a) {
                add("h4", b.name)
                add("div", b.spans.map { "(\($0.place))" }.joined())
            }
        }
        defer { all = nil }
        return out.joined(separator: "\n")
    }
    private var all: [NoteSpan]?

    func testPagesEqualTheSites() async throws {
        let a = try await AtlasTests.atlas(), f = try fixtures()
        let ix = try await unwrap(AskBook.index()), answers = try await unwrap(AskBook.answers())
        var worst = Duration.zero
        let questions = try ix.questions.indices.map { i in
            let began = ContinuousClock.now
            let x = try answers.answer(i)
            worst = max(worst, ContinuousClock.now - began)
            return x
        }
        print("Ask the Bible, a prepared answer read: \(seconds(worst)) at most")
        let topics = try ix.titles.topics.indices.map { try unwrap(answers.topic($0)) }
        for d in Depth.allCases {
            let want = try unwrap(f.pages["\(d)"])
            func page(_ i: Int, typed: Bool) -> AskPage { .question(ix.questions[i], parts: questions[i].parts, all: questions[i].all, typed: typed, depth: d, in: a) }
            XCTAssertEqual(drawn(page(0, typed: true), d, a), want.sample)
            XCTAssertEqual(page(0, typed: true).prepared, "These verses were prepared for the question “\(ix.questions[0].title)”.", "\(d)")
            XCTAssertNil(page(0, typed: false).prepared)
            XCTAssertEqual(runs(ix.questions.indices.map { drawn(page($0, typed: true), d, a) }, 50), want.questions, "\(d)")
            XCTAssertEqual(runs(ix.questions.indices.map { drawn(page($0, typed: false), d, a, whole: true) }, 50), want.whole, "\(d), whole verses")
            func topic(_ i: Int) -> String {
                let t = ix.titles.topics[i], page = AskPage.topic(t.title, count: t.count, topics[i], depth: d)
                if d == .deep, t.count <= topics[i].top.count {
                    // The site then lists the same verses once more by book, with nothing to add. The app does not.
                    let same = Set(topics[i].top.flatMap { $0.from...$0.to }) == Set(topics[i].all.flatMap { $0.from...$0.to })
                    XCTAssertTrue(same, t.title)
                    all = topics[i].all
                }
                // The site writes the subject without its capitals, "jesus" too.
                let lead = "Verses on \(t.title).".replacing(/[\s\u{a0}]+/, with: " ")
                return drawn(page, d, a).replacingOccurrences(of: lead, with: lead.lowercased().replacingOccurrences(of: "verses on", with: "Verses on"))
            }
            XCTAssertEqual(topic(100), want.topic)
            XCTAssertEqual(runs(topics.indices.map(topic), 250), want.topics, "\(d), subjects")
        }
    }

    func testTheAuthorsWordsAreTheSites() throws {
        let frames = try fixtures().frames.map { $0.components(separatedBy: "\n") }
        let listen = ["p\t\(AskListen.first)"] + AskListen.ways.map { "li\t\($0)" } + ["p\t\(AskListen.last)"]
        // After the verses for someone in danger, and before them everywhere else.
        XCTAssertEqual(Array(frames[0].suffix(5)), listen)
        XCTAssertEqual(Array(frames[0].prefix(2)), ["title\t\(AskPage.help)", "at\tAsk the Bible"])
        for f in frames.dropFirst() { XCTAssertEqual(Array(f[2..<7]), listen) }
        XCTAssertEqual(frames[1].last, "p\t\(AskPage.looking)")
    }

    func testSomeoneInDangerReadsTheSitesVerses() async throws {
        let want = try fixtures().frames[0].components(separatedBy: "\n").filter { $0.hasPrefix("passage") }.map { String($0.dropFirst("passage\t".count)) }
        let a = try await AtlasTests.atlas(), ix = try await unwrap(AskBook.index())
        let rows = try await unwrap(SearchEngine(atlas: a).answer("i want to die")).rows
        XCTAssertEqual(rows.map(\.label), want)
        XCTAssertEqual(ix.match("i want to die"), [.care])
    }

    // MARK: A verse's own line

    func testVerseLinesEqualTheSites() async throws {
        let a = try await AtlasTests.atlas(), f = try fixtures(), note = AskNote()
        let titles = try await unwrap(AskBook.titles())
        for d in Depth.allCases {
            var lines: [String] = [], panels: [String] = []
            for v in 0..<a.n {
                lines.append(await note.line(v, depth: d, in: a) ?? "")
                let qs = await AskBook.questions(on: v)
                panels.append(qs.isEmpty ? "" : (["lead\t\(AskNote.lead)"] + qs.map { "li\t\(titles.questions[$0].title)" }).joined(separator: "\n"))
            }
            if d == .simple { XCTAssertTrue(lines.allSatisfy(\.isEmpty)); continue }
            for (v, want) in f.lines { XCTAssertEqual(lines[Int(v)!], want) }
            XCTAssertEqual(byBook(lines, a), f.line, "\(d)")
            XCTAssertEqual(byBook(panels, a), f.panel, "\(d)")
            print("Ask the Bible, lines at \(d): \(lines.filter { !$0.isEmpty }.count) of \(a.n) verses")
        }
    }

    // MARK: Nave's subjects

    func testNavesRowsEqualTheSites() async throws {
        let a = try await AtlasTests.atlas(), f = try fixtures()
        func plain(_ r: NavesRow, all: Bool) -> String {
            "p\t" + r.runs(all: all, in: a).map { switch $0 { case .words(let s): s; case .topic(let t): t.title; case .more(let n): "+\(n) more" } }.joined()
        }
        var lines: [String] = [], deep: [String] = [], worst = Duration.zero
        for v in 0..<a.n {
            let began = ContinuousClock.now
            let r = await Naves.row(v, in: a)
            if v > 0 { worst = max(worst, ContinuousClock.now - began) }
            lines.append(r.map { plain($0, all: false) } ?? "")
            deep.append(r.map { "\(plain($0, all: true))\np\t\(NavesRow.source) About this source" } ?? "")
        }
        XCTAssertEqual(lines.filter { !$0.isEmpty }.count, f.navesShown)
        for (v, want) in f.navesLines { XCTAssertEqual(lines[Int(v)!], want) }
        XCTAssertEqual(byBook(lines, a), f.naves)
        XCTAssertEqual(byBook(deep, a), f.navesDeep)
        print("Nave’s rows: \(f.navesShown) verses, \(seconds(worst)) at most once ready")
        // Every subject a row opens is the one it names.
        let ix = try await unwrap(AskBook.index())
        for v in stride(from: 0, to: a.n, by: 7) {
            guard let r = Naves.listed(v, in: a) else { continue }
            for case .topic(let t) in r.runs(all: true, in: a) { XCTAssertEqual(ix.titles.topics[t.index].title, t.title) }
        }
    }
}
