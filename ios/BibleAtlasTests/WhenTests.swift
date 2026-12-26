import CryptoKit
import XCTest
@testable import BibleAtlas

/// When each chapter happened and was written, in the site's words:
/// when-fixtures.json is what the site's own line and panel show
/// (scripts/when-fixtures.mjs), the timeline's bars included.
final class WhenTests: XCTestCase {
    private struct Fixtures: Decodable {
        /// A book: its chapters before the notice, after it, open, and unfolded, each as one hash.
        let books: [[String]]
        let chapters: [String: [String]]
    }

    private static func fixtures() throws -> Fixtures {
        try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: Bundle(for: WhenTests.self).url(forResource: "when-fixtures", withExtension: "json")!))
    }

    private static func eras() throws -> Eras {
        try JSONDecoder().decode(Eras.self, from: Data(contentsOf: Atlas.folder.appendingPathComponent("eras.json")))
    }

    private static func text(_ l: WhenLine) -> [String] {
        func by(_ who: String?, _ s: String) -> String { (who.map { "\($0): " } ?? "") + s }
        switch l {
        case .era(let n, let y): return ["era\t\(n)\(y.map { " · \($0)" } ?? "")"]
        case .quote(let q): return ["q\t“\(q)”"]
        case .other(let who, let s, let liked): return ["li\t\(by(who, s))\(liked ? " | The dictionary prefers this view." : "")"]
        case .chapters(let s): return ["chs\t\(s)"]
        case .view(let who, let s): return ["view\t\(by(who, s))"]
        case .preferred(let s): return ["pref\t\(s)"]
        case .cite(let lead, let s): return ["cite\t\(lead.map { "\($0) · " } ?? "")\(s)"]
        case .end(let k, let s, let h): return ["end\t\(k): \(s)\(h.map { " \($0)" } ?? "")"]
        case .why(let s, let q): return ["why\t\(s)"] + (q.map { ["whyq\t\($0)"] } ?? [])
        case .row(let head, let cells): return (head ?? []).map { "th\t\($0)" } + cells.map { "td\t\($0)" }
        }
    }

    /// A bar where the site's picture has it: its plot starts at 16 percent.
    private static func bar(_ b: WhenTimeline.Bar) -> String {
        let name = switch b.kind {
        case .band(let other): other ? "tp-band alt" : "tp-band"
        case .current: "tp-band cur"
        case .view: "tp-eview"
        case .lane: "tp-band tp-lane"
        case .written(let first): first ? "tp-wbar first" : "tp-wbar"
        }
        let x = 16 + b.at * WhenTimeline.plot, w = b.width * WhenTimeline.plot
        if b.isTick { return "\(name) \(String(format: "%.2f", x + w / 2)) tick" }
        return "\(name) \(String(format: "%.2f %.2f", x, w))\(b.fade == .left ? " left" : b.fade == .right ? " right" : "")"
    }

    private static func lines(_ w: ChapterWhen?, noticed: Bool, open: Bool, all: Bool) -> [String] {
        guard let w else { return [] }
        // Before the notice the site says "Written: when scholars date it", and the app does not.
        let site = [w.era.map { "When: \($0.summary)" }, w.written.isEmpty ? nil : "Written: when scholars date it"].compactMap { $0 }.joined(separator: " · ")
        var out = ["line\t\(noticed ? w.line(open: true) : site)"]
        guard open else { return out }
        let t = w.timeline
        out += ["frame\t\(ChapterWhen.framing)", "time\t\(t.spoken)"]
        out.append("bars\t" + ((t.bands + t.views + t.lanes + t.written).map(bar) + t.ticks.map { "\(String(format: "%.2f", 16 + $0.at * WhenTimeline.plot)) \($0.name)" }).joined(separator: "; "))
        if !w.happened.isEmpty { out += ["h\tWhen it happened"] + w.happened.flatMap(text) }
        if !w.dates.isEmpty {
            out += ["h\tWhen it was written"] + (all ? w.dates[...] : w.dates.prefix(ChapterWhen.few)).flatMap { $0.lines.flatMap(text) }
            if !all, w.folded > 0 { out.append("more\tShow \(w.folded) more \(w.folded == 1 ? "view" : "views") of when this book was written") }
        }
        if all {
            if !w.proofHappened.isEmpty { out += ["h\tWhen it happened"] + w.proofHappened.flatMap(text) }
            if !w.proofWritten.isEmpty { out += ["h\tWhen it was written"] + w.proofWritten.flatMap(text) }
        }
        return out + ["source\t\(ChapterWhen.source)"]
    }

    func testAFewChaptersWordForWord() async throws {
        let a = try await AtlasTests.atlas(), e = try Self.eras(), f = try Self.fixtures()
        XCTAssertGreaterThan(f.chapters.count, 8)
        for (at, want) in f.chapters {
            let p = at.split(separator: ".").compactMap { Int($0) }
            let got = Self.lines(ChapterWhen(Place(book: p[0], chapter: p[1]), e, a), noticed: true, open: true, all: true)
            for (x, y) in zip(got, want) where x != y { XCTFail("\(at)\napp:  \(x)\nsite: \(y)"); break }
            XCTAssertEqual(got.count, want.count, at)
        }
    }

    /// All 1,189: the line before and after the notice, and the page folded and in full.
    func testEveryChapterIsAsTheSiteHasIt() async throws {
        let a = try await AtlasTests.atlas(), e = try Self.eras(), f = try Self.fixtures()
        XCTAssertEqual(f.books.count, a.books.count)
        for (b, want) in f.books.enumerated() {
            var text = ["", "", "", ""]
            for c in 1...a.books[b].chapters.count {
                let w = ChapterWhen(Place(book: b, chapter: c), e, a)
                for (k, how) in [(false, false, false), (true, false, false), (true, true, false), (true, true, true)].enumerated() {
                    text[k] += "\(c)\n\(Self.lines(w, noticed: how.0, open: how.1, all: how.2).joined(separator: "\n"))\n"
                }
            }
            XCTAssertEqual(text.map { SHA256.hash(data: Data($0.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() }, want, a.books[b].name)
        }
    }

    /// Before the notice the line names no date of writing.
    func testTheDatesOfWritingWaitForTheNotice() async throws {
        let a = try await AtlasTests.atlas(), e = try Self.eras()
        let w = try XCTUnwrap(ChapterWhen(Place(book: 42, chapter: 3), e, a))
        XCTAssertEqual(w.line(open: false), "When: Chronology of Jesus’ Life")
        var bare = 0
        for b in a.books.indices {
            for c in 1...a.books[b].chapters.count {
                guard let w = ChapterWhen(Place(book: b, chapter: c), e, a) else { continue }
                XCTAssertFalse(w.line(open: false).contains("Written:"))
                if w.era == nil {
                    bare += 1
                    XCTAssertEqual(w.line(open: false), "Tap for when it was written")
                }
            }
        }
        XCTAssertGreaterThan(bare, 0)
        XCTAssertFalse(w.line(open: false).contains("AD"))
        XCTAssertTrue(w.line(open: true).contains("before AD 70"))
    }

    /// The file is read once, off the main thread, and a chapter's page is made in a blink.
    @MainActor func testItIsQuick() async throws {
        let a = try await AtlasTests.atlas(), clock = ContinuousClock()
        let read = try clock.measure {
            _ = try JSONDecoder().decode(Eras.self, from: Data(contentsOf: Atlas.folder.appendingPathComponent("eras.json")))
        }
        let e = try await Eras.load()
        let made = clock.measure { for c in 1...50 { _ = ChapterWhen(Place(book: 0, chapter: c), e, a) } } / 50
        print("SPEED eras read \(read), a chapter's page made \(made)")
        XCTAssertLessThan(made, .milliseconds(20))
    }
}
