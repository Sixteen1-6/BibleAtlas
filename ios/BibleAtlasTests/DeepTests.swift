import CryptoKit
import SwiftUI
import XCTest
@testable import BibleAtlas

/// The notes of the Deep level are the site's: deep-fixtures.json is what the site's own
/// lines and panels show for every verse (scripts/deep-fixtures.mjs), and the parts the
/// pages are drawn from say the same, word for word.
final class DeepTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Note: Decodable {
            let title: String, level: String, commentary: Bool, count: Int
            /// By book, each one hash: every verse's line, and every page, closed and with all of it opened.
            let lines: [String], pages: [[String]]
            /// The words in a page's place before the notice, over all verses.
            let closed: String
        }
        struct Page: Decodable { let id: String, verse: Int, line: String, lines: [String] }
        let notes: [String: Note]
        let pages: [Page]
        /// By book: every chapter's line and outline.
        let chapters: [String]
    }

    private static let fixtures: Fixtures = try! JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: Bundle(for: DeepTests.self).url(forResource: "deep-fixtures", withExtension: "json")!))
    private static func hash(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() }

    @MainActor private static let all: [(note: any VerseNote, plan: (Int, Atlas) async throws -> DeepPlan)] = [
        (FiguresNote(), { try await FiguresNote.plan($0, $1) }), (StructureNote(), { try await StructureNote.plan($0, $1) }),
        (PatternsNote(), { try await PatternsNote.plan($0, $1) }), (SeenNote(), { try await SeenNote.plan($0, $1) }),
        (GrammarNote(), { try await GrammarNote.plan($0, $1) }), (PeshittaNote(), { try await PeshittaNote.plan($0, $1) }),
    ]

    // MARK: A page as the fixtures write it

    private static func say(_ runs: [DeepRun]) -> String {
        runs.map { r in
            switch r {
            case .words(let s), .strong(let s): s
            case .mark(let s): "{\(s)}"
            case .pair(let s, let k, let answers): "[set|\(s)^\(DeepRun.letter(k, answers: answers))]"
            case .quiet(let s), .unsure(let s): "‹\(s)›"
            case .verse(let v, let s): "[go \(v)|\(s)]"
            case .page(let s, let url): "[\(url)|\(s)]"
            case .work(let s, let shelf): "[source \(shelf)|\(s)]"
            case .writer(let s, _): "[extra voices|\(s)]"
            }
        }.joined()
    }

    private static func tile(_ w: DeepWord) -> String { w.root.map { "[word \($0)|‹\(w.text)›‹\(w.english)›]" } ?? "‹‹\(w.text)›‹\(w.english)››" }

    /// As JSON.stringify.
    private static func json(_ s: DeepStrip) -> String {
        func t(_ s: String) -> String { "\"\(s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\"" }
        func n(_ x: Double) -> String {
            let r = (x * 1000).rounded() / 1000
            return r == r.rounded() ? "\(Int(r))" : "\(r)"
        }
        let ticks = s.ticks.map { "[\(t($0.label)),\(t($0.letter ?? "")),\($0.here)]" }, arcs = s.arcs.map { "[\(n($0.from)),\(n($0.to)),\(t($0.style.rawValue)),\($0.pair)]" }
        let bars = s.bars.map { "[\(n($0.from)),\(n($0.to)),\(t($0.label))]" }
        return "[[\(ticks.joined(separator: ","))],[\(arcs.joined(separator: ","))],\(s.stair),[\(bars.joined(separator: ","))],\(n(s.centre ?? -1)),\(t(s.label))]"
    }

    private static func lines(_ blocks: [DeepBlock], open: Bool) -> [String] {
        func fold(_ f: DeepFold) -> String { "[set|\(open ? f.hide! : f.show)\(f.on.map { "‹\($0)›" } ?? "")]" }
        return blocks.reduce(into: []) { out, b in
            // The site has this key on one line with the one before it.
            if case .study(let r) = b, out.last?.hasPrefix("[set|Show") == true { out[out.count - 1] += "[word \(r)|Study the word]" } else { out += lines(b, fold) }
        }
        func lines(_ b: DeepBlock, _ fold: (DeepFold) -> String) -> [String] {
            switch b {
            case .jump(let names): return names.map { "[set|\($0.name)]" }
            case .head(let name, let quiet, let unsure, _): return ["\(name)\(quiet.map { "‹\($0)›" } ?? "")\(unsure.map { "‹\($0)›" } ?? "")"]
            case .line(let runs, _): return [say(runs)]
            case .aside, .bar: return []
            case .strip(let s, _): return ["strip \(json(s))"]
            case .ladder(let rungs, _):
                return rungs.flatMap { r -> [String] in
                    if let ref = r.ref { return ["[set|\(r.mark ?? "")]", "[go \(ref.verse)|\(ref.words)]", say(r.runs)] }
                    return [(r.number.map { "[go \($0.verse)|\($0.words)]" } ?? "") + (r.mark.map { "‹\($0)›" } ?? "") + say(r.runs)]
                }
            case .original(let v, let words): return ["original \(v): \(words.map { $0.marked ? "{\($0.text)}" : $0.text }.joined(separator: " "))"]
            case .roots(let roots): return roots.map { "word \($0)" }
            case .study(let r): return ["[word \(r)|Study the word]"]
            case .words(let words, _): return [words.map(tile).joined()]
            case .beside(let w, _, let blocks): return [tile(w)] + Self.lines(blocks, open: open)
            case .card(let blocks): return Self.lines(blocks, open: open)
            case .passage(let from, let to, let note): return ["passage \(from)\(to > from ? "-\(to)" : "")\(note.map { " \($0)" } ?? "")"]
            case .fold(let f):
                if f.hide == nil { return [f.show] + Self.lines(f.blocks, open: open) }
                return [fold(f)] + (open ? Self.lines(f.blocks, open: open) : [])
            case .rest(let f): return (open ? Self.lines(f.blocks, open: open) : []) + [fold(f)]
            case .facts(let rows): return rows.map { "\($0.name): \(say($0.runs))" }
            case .scene(let parts, let tellings):
                return ["Tap a part to light it in every telling.", parts.map { "[set|\($0.name)]" }.joined()] + tellings.flatMap { t in
                    ["\(t.who) [go \(t.verse)|\(t.ref)]"] + parts.flatMap { p in t.words[p.id].map { [p.name, "[go \($0.verse)|\($0.words)]"] } ?? [] }
                }
            case .syriac(let name, let words, let latin, let unsure): return [name, words] + (latin.isEmpty ? [] : ["\(latin) ‹\(unsure)›"])
            case .notice(let line, let button, let blocks): return ["closed: \(line) [\(button)]"] + Self.lines(blocks, open: open) + ["foot: Commentary, not God’s Word"]
            }
        }
    }

    private static let space = try! NSRegularExpression(pattern: "\\s+")
    private static func page(_ p: DeepPlan, open: Bool) -> [String] {
        (lines(p.blocks, open: open) + (p.closed == nil ? [] : ["foot: Commentary, not God’s Word"]) + ["source: \(p.source)"]).compactMap { l in
            let s = space.stringByReplacingMatches(in: l, range: NSRange(location: 0, length: l.utf16.count), withTemplate: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            return s.isEmpty ? nil : s
        }
    }

    // MARK: The site's words

    /// Every note's line on all 31,102 verses, and nothing before Deep.
    @MainActor func testTheLinesAreTheSites() async throws {
        let a = try await AtlasTests.atlas()
        for (note, _) in Self.all {
            let site = try XCTUnwrap(Self.fixtures.notes[note.id])
            XCTAssertEqual(note.title, site.title)
            XCTAssertEqual(note.depth.rawValue, site.level)
            XCTAssertEqual(note.isCommentary, site.commentary)
            var text = [String](repeating: "", count: a.books.count), count = 0
            for v in 0..<a.n {
                let line = await note.line(v, depth: .deep, in: a)
                text[Int(a.verseBook[v])] += "\(v)\t\(line ?? "")\n"
                if line != nil { count += 1 }
                if v % 97 == 0 { let early = await note.line(v, depth: .study, in: a); XCTAssertNil(early) }
            }
            XCTAssertEqual(count, site.count, note.id)
            for (b, t) in text.enumerated() where Self.hash(t) != site.lines[b] { XCTFail("\(note.id): the lines of \(a.books[b].osis)") }
        }
    }

    /// Every page of every note, closed and opened, and what stands in its place before the notice.
    @MainActor func testThePagesAreTheSites() async throws {
        let a = try await AtlasTests.atlas(), kept = Dictionary(uniqueKeysWithValues: Self.fixtures.pages.map { ("\($0.id) \($0.verse)", $0) })
        var found = 0
        for (note, plan) in Self.all {
            let site = try XCTUnwrap(Self.fixtures.notes[note.id])
            var text = [[String]](repeating: [String](repeating: "", count: a.books.count), count: 2), closed = ""
            for v in 0..<a.n where await note.line(v, depth: .deep, in: a) != nil {
                let p = try await plan(v, a), b = Int(a.verseBook[v])
                if let c = p.closed { closed += "\(v)\t\(c.line)\t\(c.button)\t\(c.source)\n" }
                for (k, open) in [false, true].enumerated() { text[k][b] += "\(v)\n\(Self.page(p, open: open).joined(separator: "\n"))\n" }
                if let page = kept["\(note.id) \(v)"] {
                    found += 1
                    for (mine, theirs) in zip(Self.page(p, open: true), page.lines) { XCTAssertEqual(mine, theirs, "\(note.id) \(a.label(v))") }
                }
            }
            for k in 0...1 {
                for (b, t) in text[k].enumerated() where Self.hash(t) != site.pages[k][b] {
                    XCTFail("\(note.id): the pages of \(a.books[b].osis), \(k == 0 ? "closed" : "open")")
                    if let folder = ProcessInfo.processInfo.environment["DEEP_DUMP"] { try t.write(toFile: "\(folder)/\(note.id).\(a.books[b].osis).\(k).txt", atomically: true, encoding: .utf8) }
                }
            }
            XCTAssertEqual(closed.isEmpty ? "" : Self.hash(closed), site.closed, "\(note.id): the closed words")
        }
        XCTAssertEqual(found, kept.count)
    }

    @MainActor func testTheOutlinesOfTheChaptersAreTheSites() async throws {
        let a = try await AtlasTests.atlas(), note = GrammarNote()
        for (b, book) in a.books.enumerated() {
            var text = ""
            for c in 1...book.chapters.count {
                let p = Place(book: b, chapter: c), line = await note.line(p, depth: .deep, in: a), early = await note.line(p, depth: .study, in: a)
                XCTAssertNil(early)
                let page = line == nil ? "" : try await Self.page(GrammarNote.plan(p, a), open: true).joined(separator: "\n")
                text += "\(c)\t\(line ?? "")\n\(page)\n"
            }
            XCTAssertEqual(Self.hash(text), Self.fixtures.chapters[b], "the chapters of \(book.osis)")
        }
    }

    // MARK: Speed and size

    /// A line that is asked for again is there at once, and a page is up well under a tenth of a second.
    @MainActor func testALineIsAtOnceAndAPageSoon() async throws {
        let a = try await AtlasTests.atlas(), clock = ContinuousClock()
        for (note, plan) in Self.all {
            let verses = Self.fixtures.pages.filter { $0.id == note.id }.map(\.verse) + (note.id == "figures" ? [22754, 29349] : [])
            for v in verses {
                _ = await note.line(v, depth: .deep, in: a)
                let line = await clock.measure { _ = await note.line(v, depth: .deep, in: a) }
                // The page the reader comes from has read the book already.
                _ = await a.verseText(v)
                let page = try await clock.measure { _ = try await plan(v, a) }
                print("TIME \(note.id) \(a.label(v)): line \(line), page \(page)")
                XCTAssertLessThan(line, .milliseconds(5), note.id)
                XCTAssertLessThan(page, .milliseconds(100), note.id)
            }
        }
    }

    func testThePacksAreSmall() throws {
        let folder = Atlas.folder.appendingPathComponent("deep")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey])?.allObjects as? [URL])
        let size = try files.reduce(0) { try $0 + ($1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
        print("SIZE deep \(size)")
        XCTAssertLessThan(size, 9_000_000)
    }

    // MARK: The sky

    /// What does not fit under the ticks is left to the letters, and a tap finds the arc under it.
    func testTheSkyFitsAndAnswers() {
        let strip = DeepStrip(ticks: [.init(label: "way", letter: "A"), .init(label: "path", letter: "A′"), .init(label: "right", letter: "B"), .init(label: "wicked", letter: "B′")],
                              arcs: [.init(from: 0, to: 1, pair: 0), .init(from: 2, to: 3, pair: 1)], label: "")
        func plan(_ width: CGFloat, _ wide: CGFloat) -> DeepSkyPlan { DeepSkyPlan(strip, width: width, scale: 1) { _ in wide } }
        XCTAssertEqual(plan(344, 60).fit, .one)
        XCTAssertEqual(plan(344, 110).fit, .two)
        XCTAssertEqual(plan(344, 250).fit, .letters)
        let p = plan(344, 60)
        XCTAssertEqual(p.pair(at: p.point(strip.arcs[0], 0.5)), 0)
        XCTAssertEqual(p.pair(at: p.point(strip.arcs[1], 0.5)), 1)
        XCTAssertEqual(p.pair(at: CGPoint(x: p.x(3), y: DeepSkyPlan.line + 16)), 1)
        XCTAssertNil(p.pair(at: CGPoint(x: p.width / 2, y: 4)))
        // The 26 lines of a long refrain: as many numbers as stand clear, the first and the last among them.
        let long = DeepSkyPlan(DeepStrip(ticks: (1...26).map { .init(label: "His loving", letter: "\($0)") }, arcs: [], label: ""), width: 344, scale: 1) { _ in 60 }
        let written = (0..<26).filter(long.numbered)
        XCTAssertEqual([written.first, written.last], [0, 25])
        XCTAssertTrue(zip(written, written.dropFirst()).allSatisfy { long.x(Double($1)) - long.x(Double($0)) >= 20 })
    }
}
