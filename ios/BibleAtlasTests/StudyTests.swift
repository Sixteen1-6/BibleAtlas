import CryptoKit
import XCTest
@testable import BibleAtlas

/// The study notes, the customs of Bible times and the old dictionaries say what the site
/// says: study-fixtures.json is the site's own pages (scripts/study-fixtures.mjs).
final class StudyTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Extra: Decodable {
            let title: String, level: String
            let commentary: Bool
            let on: Int
            /// A book's lines, and a chapter's pages, each as one hash.
            let books: [String], chapters: [String]
        }
        struct Dictionary: Decodable {
            let first: [String]
            let entries: Int
            let letters: [[String]]
        }
        let extras: [String: Extra]
        let dictionaries: [String: Dictionary]
        let search: [String: [[String]]]
        let pages: [String: [String]]
    }

    private static func fixtures() throws -> Fixtures {
        try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: Bundle(for: StudyTests.self).url(forResource: "study-fixtures", withExtension: "json")!))
    }

    private static func hash(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() }
    private static func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    // MARK: The pages, in the lines the fixtures are written in

    private static func words(_ runs: [StudyRun], _ a: Atlas) -> String {
        trim(runs.map { r in
            switch r {
            case .words(let s): s
            case .italics(let s): "{\(s)}"
            case .verses(let from, let to, let s): "[\(from)|Read \(a.label(from, span: to - from + 1))|\(s)]"
            }
        }.joined())
    }

    private static func words(_ runs: [WriterRun], titled: Bool, _ a: Atlas) -> String {
        runs.map { r in
            switch r {
            case .words(let s): s
            case .verses(let from, let to, let s): "[\(from)|\(titled ? "Read \(a.label(from, span: to - from + 1))|" : "")\(s)]"
            }
        }.joined()
    }

    private static func facts(_ rows: [StudyFact]) -> [String] {
        rows.map { r in
            let said = r.link.map { r.words.replacingOccurrences(of: $0.words, with: "<\($0.url)|\($0.words)>") } ?? r.words
            return trim("fact\t\(r.name) | \(said)")
        }
    }

    private static func page(_ id: String, _ v: Int, _ a: Atlas) throws -> [String] {
        let closed: (line: String, button: String), source: String
        var parts: [(Depth, [String])] = []
        switch id {
        case "notes":
            let p = try StudyNotes.page(v, in: a)
            closed = p.closed
            source = StudyNotes.source
            func lines(_ n: StudyNotes.Note) -> [String] {
                n.blocks.flatMap { b -> [String] in
                    switch b {
                    case .words(let runs): ["p\t\(words(runs, a))"]
                    case .list(let items, let numbered): items.map { "\(numbered ? "ol" : "ul")\t\(words($0, a))" }
                    }
                }
            }
            for d in [Depth.study, .deep] {
                var out = ["lead\t\(p.lead)"]
                for n in p.own { out += (n.heading.map { ["h\t\($0)"] } ?? []) + lines(n) }
                if !p.wide.isEmpty, !p.own.isEmpty { out.append("h\tThe passage around it") }
                for (k, n) in p.wide.enumerated() { out += ["fold \(p.isOpen(k, d) ? "open" : "closed")\tAbout \(n.on)"] + lines(n) }
                if d == .deep { out += ["h\tWhere these notes come from"] + facts(p.facts) }
                parts.append((d, out))
            }
        case "customs":
            let list = try Customs.entries(v, in: a)
            closed = Customs.closed(list.count, a.label(v))
            source = Customs.source
            for d in [Depth.study, .deep] {
                var out = ["lead\t\(Customs.lead(v, a))"]
                for e in list {
                    out += ["h\t\(e.title)", "quote\t\(e.on)\(e.quote)"]
                    let ps = d == .deep ? e.whole : e.folded
                    for (k, p) in ps.enumerated() { out.append("p\t\(trim(words(p, titled: true, a) + (d == .study && e.isLong && k == ps.count - 1 ? "…" : "")))") }
                    if e.isLong { out.append("more\t\(d == .deep ? "Show less" : "Read all")") }
                    out.append("from\t\(e.from)")
                }
                parts.append((d, out + (d == .deep ? facts(Customs.facts) : [])))
            }
        default:
            let list = try OldDictionary.listings(v, a)
            closed = OldDictionary.closed(list, a.label(v))
            source = OldDictionary.source
            let out = ["lead\t\(OldDictionary.lead(list, a.label(v)))"] + list.map { "item\t\($0.name) | \($0.from)" }
            parts = [(.study, out), (.deep, out + facts(OldDictionary.facts(list)))]
        }
        return ["closed\t\(closed.line) | \(closed.button)"] + parts.flatMap { [$0.0.rawValue] + $0.1 + ["foot\tCommentary, not God’s Word", "source\t\(source)"] }
    }

    private static func entry(_ slug: String, _ b: DictionaryBook, _ a: Atlas) throws -> [String] {
        let e = try OldDictionary.entry(slug, in: b, a)
        var out = ["h\t\(e.name)", "closed\t\(b.from) | Show the entry", "text\t\(e.text.map { words($0, titled: false, a) }.joined(separator: "\n\n"))"]
        if let t = e.twin { out.append("twin\tAlso in \(t.book.title): \(t.row.name) ›") }
        if !e.refs.isEmpty {
            out.append("fold closed\t\(e.refsName)")
            out.append("p\t" + e.refs.map { "[\($0.from)|\(a.label($0.from, span: $0.to - $0.from + 1))]" }.joined(separator: ", "))
        }
        return out + ["foot\tCommentary, not God’s Word"]
    }

    // MARK: The tests

    @MainActor private static let notes: [any VerseNote] = [StudyNotesNote(), CustomsNote(), DictionaryNote()]

    /// All 31,102 verses: the same line, or none, and nothing at Simple.
    @MainActor func testEveryLineIsTheSites() async throws {
        let a = try await AtlasTests.atlas(), f = try Self.fixtures()
        for n in Self.notes {
            let want = try XCTUnwrap(f.extras[n.id])
            XCTAssertEqual([n.title, n.depth.rawValue, "\(n.isCommentary)", n.group.name], [want.title, want.level, "\(want.commentary)", "From writers"])
            var on = 0, wrong: [String] = []
            for (b, book) in a.books.enumerated() {
                let end = b + 1 < a.books.count ? a.books[b + 1].start : a.n
                var said = ""
                for v in book.start..<end {
                    let line = await n.line(v, depth: .study, in: a)
                    if line != nil { on += 1 }
                    said += "\(v)\t\(line ?? "")\n"
                }
                if Self.hash(said) != want.books[b] { wrong.append(book.name) }
                let deep = await n.line(book.start, depth: .deep, in: a), study = await n.line(book.start, depth: .study, in: a), simple = await n.line(book.start, depth: .simple, in: a)
                XCTAssertEqual(deep, study)
                XCTAssertNil(simple)
            }
            XCTAssertEqual(wrong, [], n.id)
            XCTAssertEqual(on, want.on, n.id)
        }
    }

    func testAFewPagesWordForWord() async throws {
        let a = try await AtlasTests.atlas(), f = try Self.fixtures()
        XCTAssertGreaterThan(f.pages.count, 15)
        let books = try OldDictionary.index.get().books
        for (k, want) in f.pages {
            let at = k.split(separator: " ").map(String.init)
            let got: [String]
            if at.count == 2 { got = try Self.page(at[0], Int(at[1])!, a) } else {
                let of = k.split(separator: "/").map(String.init)
                got = try Self.entry(of[1], books.first { $0.id == of[0] }!, a)
            }
            for (x, y) in zip(got, want) where x != y { XCTFail("\(k)\napp:  \(x)\nsite: \(y)"); break }
            XCTAssertEqual(got.count, want.count, k)
        }
    }

    /// Every page on every verse, at Study and at Deep, folded and in full.
    func testEveryPageIsTheSites() async throws {
        let a = try await AtlasTests.atlas(), f = try Self.fixtures()
        for id in ["notes", "customs", "dictionary"] {
            let want = f.extras[id]!.chapters
            XCTAssertEqual(want.count, a.chapterStart.count - 1)
            let wrong = try await withThrowingTaskGroup(of: String?.self) { group in
                for c in want.indices {
                    group.addTask {
                        var text = ""
                        for v in Int(a.chapterStart[c])..<Int(a.chapterStart[c + 1]) {
                            let has = switch id {
                            case "notes": try StudyNotes.index.get().line(v, a) != nil
                            case "customs": try Customs.line(v) != nil
                            default: try OldDictionary.line(v, a) != nil
                            }
                            if has { text += "\(v)\n\(try Self.page(id, v, a).joined(separator: "\n"))\n" }
                        }
                        return Self.hash(text) == want[c] ? nil : a.label(Int(a.chapterStart[c]))
                    }
                }
                return try await group.reduce(into: [String]()) { if let x = $1 { $0.append(x) } }
            }
            XCTAssertEqual(wrong, [], "\(id): chapters that differ")
        }
    }

    /// All 8,523 entries: their words, the verses they name, and the other dictionary's entry.
    func testEveryDictionaryEntryIsTheSites() async throws {
        let a = try await AtlasTests.atlas(), f = try Self.fixtures()
        for b in try OldDictionary.index.get().books {
            let want = try XCTUnwrap(f.dictionaries[b.id]), rows = try OldDictionary.names(of: b)
            XCTAssertEqual(rows.count, want.entries)
            var by: [String: String] = [:]
            for r in rows { by[String(r.slug.first!), default: ""] += "\(r.slug)\n\(try Self.entry(r.slug, b, a).joined(separator: "\n"))\n" }
            XCTAssertEqual(want.letters.filter { Self.hash(by[$0[0]] ?? "") != $0[1] }.map { $0[0] }, [], b.id)
            XCTAssertEqual(by.count, want.letters.count)
            let tries = OldDictionary.tries.compactMap { t in rows.first { $0.slug == t }?.name }
            XCTAssertEqual(["sub\t\(OldDictionary.sub(b, entries: rows.count))", "start\tSearch for a word or pick a letter. Try \(tries.dropLast().joined(separator: ", ")) or \(tries.last!).", "credit\t\(OldDictionary.credit)"], want.first)
            for q in f.search[b.id]! { XCTAssertEqual(OldDictionary.search(rows, q[0]).map(\.slug), Array(q.dropFirst()), "\(b.id): \(q[0])") }
        }
    }

    /// Every entry a verse lists opens.
    func testEveryListedEntryIsThere() async throws {
        let a = try await AtlasTests.atlas(), (books, has) = try OldDictionary.index.get()
        let slugs = try Dictionary(uniqueKeysWithValues: books.map { ($0, Set(try OldDictionary.names(of: $0).map(\.slug))) })
        for v in has.sorted() { for l in try OldDictionary.listings(v, a) where slugs[l.book]?.contains(l.slug) != true { XCTFail("\(l.id) on \(a.label(v))") } }
    }

    /// A passage named by a number alone is a key with its whole name, and the words stay as they are.
    func testANumberAloneIsNotALink() async throws {
        let a = try await AtlasTests.atlas(), from: [WriterRun] = [.verses(26136, 26136, "John 3:16"), .words(", "), .verses(26137, 26137, "17"), .words(", "), .verses(26138, 26139, "18-19")]
        let (words, spans) = OldDictionary.keyed(from)
        XCTAssertEqual(words.map(\.length), from.map(\.length))
        XCTAssertEqual(spans.map(a.label), ["John 3:17", "John 3:18–19"])
        XCTAssertEqual(words.filter { if case .verses = $0 { true } else { false } }.count, 1)
    }

    func testTheirSourcesAreCredited() async throws {
        let a = try await AtlasTests.atlas()
        for id in ["aquifer-osn", "freeman-customs", "easton", "smith"] {
            XCTAssertTrue(UsedSources.all.contains { $0.id == id }, id)
            XCTAssertTrue(a.meta.sources.contains { $0.id == id }, id)
        }
    }

    @MainActor func testHowFast() async throws {
        let a = try await AtlasTests.atlas()
        func ms(_ work: () async throws -> Void) async rethrows -> Double {
            let from = ContinuousClock.now
            try await work()
            let t = (ContinuousClock.now - from).components
            return Double(t.seconds) * 1000 + Double(t.attoseconds) / 1e15
        }
        func say(_ what: String, _ t: [Double], under limit: Double) {
            let mean = t.reduce(0, +) / Double(t.count)
            print(String(format: "SPEED %@: mean %.2f ms, slowest %.1f ms of %d", what, mean, t.max()!, t.count))
            XCTAssertLessThan(mean, limit, what)
        }
        for n in Self.notes {
            _ = await n.line(0, depth: .deep, in: a)
            var lines: [Double] = []
            for v in 0..<1000 { lines.append(await ms { _ = await n.line(v, depth: .deep, in: a) }) }
            say("\(n.id), a line once loaded", lines, under: 5)
        }
        // Verses far apart, so that hardly one finds its pack open.
        var notes: [Double] = [], customs: [Double] = [], lists: [Double] = [], entries: [Double] = []
        for v in stride(from: 7, to: a.n, by: 311) { notes.append(try await ms { _ = try StudyNotes.page(v, in: a) }) }
        for v in try Customs.titles.get().keys.prefix(60) { customs.append(try await ms { _ = try Customs.entries(v, in: a) }) }
        for v in stride(from: 7, to: a.n, by: 311) { lists.append(try await ms { _ = try OldDictionary.listings(v, a) }) }
        for b in try OldDictionary.index.get().books {
            let rows = try OldDictionary.names(of: b)
            for k in stride(from: 0, to: rows.count, by: 97) { entries.append(try await ms { _ = try OldDictionary.entry(rows[k * 31 % rows.count].slug, in: b, a) }) }
        }
        say("a verse's study notes", notes, under: 100)
        say("a verse's customs", customs, under: 100)
        say("a verse's dictionary entries", lists, under: 100)
        say("a dictionary entry", entries, under: 100)
    }
}
