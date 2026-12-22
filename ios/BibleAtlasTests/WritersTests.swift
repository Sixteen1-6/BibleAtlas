import CryptoKit
import XCTest
@testable import BibleAtlas

/// The writers on every verse are the site's: writers-fixtures.json is what the
/// site's own panel and notice show (scripts/writers-fixtures.mjs).
final class WritersTests: XCTestCase {
    private struct Fixtures: Decodable {
        /// A chapter: its verses folded, and in full, each as one hash; how many works are on each verse.
        let chapters: [[String]]
        let verses: [String: String]
        let lead: String, source: String
        let facts: [[String]]
        let notice: [[String]]
    }

    private static func fixtures() throws -> Fixtures {
        try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: Bundle(for: WritersTests.self).url(forResource: "writers-fixtures", withExtension: "json")!))
    }

    /// What the app shows, in the lines the fixtures are written in.
    private static func lines(_ cards: [WriterCard], whole: Bool, _ v: Int, _ a: Atlas) throws -> String {
        var out = ["closed\t\(try WriterShelf.shared.index().line(on: v, book: Int(a.verseBook[v])))"]
        for c in cards {
            out.append("h\t\(c.name)")
            if let b = c.book { out.append("book\t\(b). About this book") }
            for l in whole ? c.whole : c.folded {
                switch l {
                case .on(let s): out.append("on\t\(s)")
                case .who(let n, let note, let cite): out.append("who\t\(n)\(note.map { ", \($0)" } ?? "")\(cite.isEmpty ? "" : " \(cite)")")
                case .words(let runs, let cut):
                    out.append("p\t" + runs.map { r in
                        switch r {
                        case .words(let s): s
                        case .verses(let from, let to, let s): "[\(from)|Read \(a.label(from, span: to - from + 1))|\(s)]"
                        }
                    }.joined() + (cut ? "…" : ""))
                case .quiet(let s, let source, let url): out.append("quiet\t\(s)\(source.map { " <\(url!)|Source: \($0)>" } ?? "")")
                case .readAll: out.append("more\tRead all")
                case .more(let n): out.append("more\tShow \(n) more of the Fathers")
                }
            }
        }
        for l in WriterLink.on(v, in: a) { out.append("link\t<\(l.url)|\(l.label)> \(l.site)") }
        out.append("quiet\t\(WriterLink.about)")
        return out.joined(separator: "\n")
    }

    private static func hash(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() }

    func testAFewVersesWordForWord() async throws {
        let a = try await AtlasTests.atlas(), f = try Self.fixtures()
        XCTAssertGreaterThan(f.verses.count, 4)
        for (v, want) in f.verses {
            let got = try Self.lines(try await WriterShelf.shared.cards(Int(v)!, in: a), whole: false, Int(v)!, a)
            for (x, y) in zip(got.split(separator: "\n"), want.split(separator: "\n")) where x != y { XCTFail("\(v)\napp:  \(x)\nsite: \(y)"); break }
            XCTAssertEqual(got.count, want.count, v)
        }
    }

    /// All 31,102, folded and in full: the same writers, names, dates, words, links and order.
    func testEveryVerseIsAsTheSiteHasIt() async throws {
        let a = try await AtlasTests.atlas(), f = try Self.fixtures()
        XCTAssertEqual(f.chapters.count, a.chapterStart.count - 1)
        let wrong = try await withThrowingTaskGroup(of: String?.self) { group in
            for (c, want) in f.chapters.enumerated() {
                group.addTask {
                    var folded = "", whole = "", counts = ""
                    for v in Int(a.chapterStart[c])..<Int(a.chapterStart[c + 1]) {
                        let cards = try await WriterShelf.shared.cards(v, in: a)
                        folded += "\(v)\n\(try Self.lines(cards, whole: false, v, a))\n"
                        whole += "\(v)\n\(try Self.lines(cards, whole: true, v, a))\n"
                        counts += "\(await WritersIndex.count(v, in: a))"
                    }
                    return [Self.hash(folded), Self.hash(whole), counts] == want ? nil : a.label(Int(a.chapterStart[c]))
                }
            }
            return try await group.reduce(into: [String]()) { if let x = $1 { $0.append(x) } }
        }
        XCTAssertEqual(wrong, [], "chapters that differ")
    }

    func testWhatIsSaidAboutThem() async throws {
        let a = try await AtlasTests.atlas(), f = try Self.fixtures()
        XCTAssertEqual(WriterWork.lead(a.label(0)), f.lead)
        XCTAssertEqual(WriterWork.source, f.source.trimmingCharacters(in: .whitespaces))
        XCTAssertEqual(WriterWork.chosen.map { [$0.of, $0.how] }, f.facts)
        for w in WriterWork.all { XCTAssertNotNil(try WriterShelf.shared.source(w.shelf), w.shelf) }
    }

    // MARK: The notice

    func testTheNoticeSaysTheSitesWords() async throws {
        let a = try await AtlasTests.atlas(), f = try Self.fixtures()
        for (k, review) in [(0, false), (2, true)] {
            let w = NoticeWords.self
            XCTAssertEqual(["1 of 2", w.leave(review: review), "Page 1 of 2. \(w.title[0])"] + w.bible + w.commentary + [w.people, "Next", "More below ↓"], f.notice[k])
            XCTAssertEqual(["2 of 2", w.leave(review: review), "Page 2 of 2. \(w.title[1])", w.test, w.bereans(a), w.place, w.trust, w.done(review: review), "Back", "More below ↓"], f.notice[k + 1])
        }
    }

    func testAPageMustBeLookedAt() {
        let t = ContinuousClock.now
        var p = NoticePages(now: t)
        XCTAssertFalse(p.turn(to: 2, t + .milliseconds(799)))
        XCTAssertTrue(p.turn(to: 2, t + .milliseconds(800)))
        // The second tap of a double tap.
        XCTAssertFalse(p.settled(t + .milliseconds(1000)))
        XCTAssertFalse(p.turn(to: 1, t + .milliseconds(1000)))
        XCTAssertEqual(p.page, 2)
        XCTAssertTrue(p.settled(t + .milliseconds(1600)))
    }

    @MainActor func testTheNoticeIsKeptAndCanBeClosedAgain() {
        let name = "writers-tests"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        defer { d.removePersistentDomain(forName: name) }
        let c = Commentary(defaults: d)
        XCTAssertFalse(c.isOpen)
        c.finish()
        XCTAssertEqual(d.string(forKey: "atlas.commentary"), "1")
        XCTAssertTrue(Commentary(defaults: d).isOpen)
        c.close()
        XCTAssertFalse(c.isOpen)
        XCTAssertFalse(Commentary(defaults: d).isOpen)
        d.set("0", forKey: "atlas.commentary")
        XCTAssertFalse(Commentary(defaults: d).isOpen)
    }

    // MARK: Speed

    func testACardIsUpAtOnce() async throws {
        let a = try await AtlasTests.atlas()
        var took: [Double] = []
        // Verses far apart, so that hardly one finds its pack open.
        for v in stride(from: 0, to: a.n, by: 311) {
            let from = ContinuousClock.now
            _ = try await WriterShelf.shared.cards(v, in: a)
            took.append(Double((ContinuousClock.now - from).components.attoseconds) / 1e15)
        }
        took.sort()
        let mean = took.reduce(0, +) / Double(took.count)
        print(String(format: "SPEED writers on a verse, never opened: mean %.1f ms, slowest %.1f ms of %d", mean, took.last!, took.count))
        XCTAssertLessThan(mean, 100)
    }
}
