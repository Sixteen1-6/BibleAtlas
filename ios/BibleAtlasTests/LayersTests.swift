import CryptoKit
import SwiftUI
import XCTest
@testable import BibleAtlas

/// Layers of meaning, Often asked and Hard passages are the site's, word for
/// word: layers-fixtures.json is what the site's own components show
/// (scripts/layers-fixtures.mjs).
@MainActor final class LayersTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Layers: Decodable { let closed: [String: [String]], open: [String: [String]], kept: [String: String] }
        struct Asked: Decodable { let lines: [String: [String]], pages: [String: String], kept: [String: String], count: Int }
        struct Hard: Decodable { let lines: [String: [String]] }
        struct Sample: Decodable { let file: String, pages: [String: [String]] }
        let layers: Layers, marks: String, asked: Asked, hard: Hard, sample: Sample
    }

    private static func fixtures() throws -> Fixtures {
        try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: Bundle(for: LayersTests.self).url(forResource: "layers-fixtures", withExtension: "json")!))
    }

    private static func hash(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() }

    private static func runs(_ rs: [CreditRun]) -> String {
        rs.map { switch $0 { case .words(let s): s; case .about(let s, let id): "{\(id)|\(s)}"; case .page(let s, let url): "<\(url)|\(s)>" } }.joined()
    }

    private static let foot = "foot\t\(AfterNotice<EmptyView>.reminder) · \(AfterNotice<EmptyView>.again)"

    private func same(_ got: String, _ want: String, _ of: String) {
        for (x, y) in zip(got.split(separator: "\n"), want.split(separator: "\n")) where x != y { XCTFail("\(of)\napp:  \(x)\nsite: \(y)"); return }
        XCTAssertEqual(got.count, want.count, of)
    }

    // MARK: Layers

    /// What the page shows of a passage, in the lines the fixtures are written in.
    private static func lines(_ p: LayerPassage, _ depth: Depth, all: Bool, _ a: Atlas) -> String {
        var out = ["h\tLayers of meaning"]
        let shown = all || depth >= .study ? p.cards : [p.cards[p.lead]]
        for c in shown {
            out += ["kind\t\(c.about ?? "")|\(c.kind)", "strength\t\(c.strength)", "p\t\(c.text)"]
            for r in c.refs {
                let open = "Open this passage\(r.isDashed ? ". \(PassageKey.dashed)" : "")"
                let said = r.quote.map { ", \($0.prefix(1).lowercased())\($0.dropFirst())" } ?? ""
                out.append("ref\t\(r.span.from)|\(r.isDashed ? "dashed" : "drawn")|\(r.about.map { "\($0) " } ?? "")\(open)|\(r.quote == nil ? "" : "“")\(a.label(r.span))\(said)")
            }
            if depth >= .study { for r in c.roots { out.append("word\t\(r)|\(a.lemmas.word[r]) \(a.lemmas.translit[r].isEmpty ? a.lemmas.gloss[r] : a.lemmas.translit[r])") } }
            if depth >= .deep {
                if let e = c.evidence { out.append("deep\t\(e)") }
                if !c.credits.isEmpty { out.append("h4\tSources") }
                out += c.credits.map { "li\t\(runs($0))" }
                out.append("deep\t<\(c.correction)|Suggest a correction>")
            }
        }
        if shown.count < p.cards.count { out.append("all\tSee all \(p.cards.count) layers ›") }
        out.append(foot)
        if depth >= .deep { out.append("deep\t\(p.about(shown))") }
        return out.joined(separator: "\n")
    }

    private static let ways: [(String, Depth, Bool)] = [("simple", .simple, false), ("all", .simple, true), ("study", .study, false), ("deep", .deep, false)]

    /// All 31,102 verses before the notice, at each level: the card, or the lines that point elsewhere.
    func testEveryVerseSaysWhatTheSiteSays() async throws {
        let a = try await AtlasTests.atlas(), f = try Self.fixtures()
        let index = try LayerShelf.index.get(), note = LayersNote()
        for depth in Depth.allCases {
            var books = a.books.map { _ in "" }
            for v in 0..<a.n {
                let closed = index.closed(v, in: a)
                let line = await note.line(v, depth: depth, in: a)
                XCTAssertEqual(line, closed.first)
                guard !closed.isEmpty else { continue }
                let ls = index.passage(at: v) != nil
                    ? ["h\t\(note.title)", "closed\t\(closed[0])", "button\t\(LayerIndex.button)"]
                    : zip(index.leading(to: v), closed).map { "points\t\($0)|\($1) ›" }
                books[Int(a.verseBook[v])] += "\(v)\t\(ls.joined(separator: "\n"))\n"
            }
            let wrong = zip(books, f.layers.closed[depth.rawValue]!).enumerated().filter { Self.hash($1.0) != $1.1 }.map { a.books[$0.offset].osis }
            XCTAssertEqual(wrong, [], "books that differ at \(depth.name)")
        }
    }

    /// Asked for all of them, the one that was read stays first and none is lost.
    func testTheLayerThatWasReadStaysWhereItIs() async throws {
        let a = try await AtlasTests.atlas(), index = try LayerShelf.index.get(), v = a.verse(Place(book: 22, chapter: 7), 14)
        let p = try LayerShelf.passage(XCTUnwrap(index.passage(at: v)), a), one = p.shown(all: false, .simple), all = p.shown(all: true, .simple)
        XCTAssertEqual(one.map(\.text), [p.cards[p.lead].text])
        XCTAssertEqual(all.first?.text, one.first?.text)
        XCTAssertEqual(all.map(\.text).sorted(), p.cards.map(\.text).sorted())
        XCTAssertEqual(p.shown(all: false, .study).map(\.text), p.cards.map(\.text))
    }

    func testAFewPassagesWordForWord() async throws {
        let a = try await AtlasTests.atlas(), f = try Self.fixtures(), index = try LayerShelf.index.get()
        XCTAssertEqual(f.layers.kept.count, 12)
        for (key, want) in f.layers.kept {
            let k = key.split(separator: " "), way = try XCTUnwrap(Self.ways.first { $0.0 == k[1] })
            let p = try LayerShelf.passage(XCTUnwrap(index.passage(at: Int(k[0])!)), a)
            same(Self.lines(p, way.1, all: way.2, a), want, key)
        }
    }

    /// All 1,562 passages, as they open, with all their notes, at Study and at Deep.
    func testEveryPassageIsAsTheSiteHasIt() async throws {
        let a = try await AtlasTests.atlas(), f = try Self.fixtures(), index = try LayerShelf.index.get()
        XCTAssertGreaterThan(index.passages.count, 1500)
        var text = Dictionary(uniqueKeysWithValues: Self.ways.map { ($0.0, a.books.map { _ in "" }) })
        for m in index.passages {
            let p = try LayerShelf.passage(m, a)
            for (k, depth, all) in Self.ways { text[k]![Int(a.verseBook[m.span.from])] += "\(m.id)\n\(Self.lines(p, depth, all: all, a))\n" }
            for c in p.cards {
                // As a link it is still the same address.
                XCTAssertEqual(URL(string: c.correction)?.absoluteString, c.correction)
                for case .page(_, let url) in c.credits.joined() { XCTAssertNotNil(URL(string: url), url) }
            }
            XCTAssertFalse(p.isDraft || p.cards.contains(where: \.isDraft), "\(m.id) is a draft")
        }
        for (k, _, _) in Self.ways {
            let wrong = zip(text[k]!, f.layers.open[k]!).enumerated().filter { Self.hash($1.0) != $1.1 }.map { a.books[$0.offset].osis }
            XCTAssertEqual(wrong, [], "books that differ, \(k)")
        }
    }

    func testTheMarksAreTheSites() async throws {
        let a = try await AtlasTests.atlas(), f = try Self.fixtures()
        await PageNotes.shared.load(a)
        XCTAssertEqual(Self.hash(PageNotes.shared.marks.sorted().map(String.init).joined(separator: " ")), f.marks)
    }

    func testEveryCreditOpensACard() async throws {
        let a = try await AtlasTests.atlas(), index = try LayerShelf.index.get()
        var shelves = Set<String>()
        for m in index.passages { for case .about(_, let id) in try LayerShelf.passage(m, a).cards.flatMap(\.credits).joined() { shelves.insert(id) } }
        let asked = await HardVerses.kept()
        for v in try XCTUnwrap(asked).asked { for p in try AskedCard.of(v.value, on: v.key, a).flatMap(\.pages) { if let id = ShelfWorks.id(for: p.site) { shelves.insert(id) } } }
        XCTAssertGreaterThan(shelves.count, 20)
        for id in shelves { XCTAssertNotNil(try WriterShelf.shared.source(id), id) }
    }

    // MARK: Often asked

    private static func lines(_ c: AskedCard, _ depth: Depth, _ a: Atlas) -> [String] {
        func refs(_ s: [NoteSpan]) -> [String] { s.map { "ref\t\($0.from)|\(a.label($0))" } }
        var out = ["q\t\(c.question)", "lead\t\(c.answer)"] + c.passages.map { "passage\t\($0.from)-\($0.to)" }
        if depth >= .study {
            if !c.views.isEmpty { out.append("h4\tHow Christians explain it") }
            for v in c.views { out += ["label\t\(v.label) \(v.strength)", "p\t\(v.text)"] + refs(v.refs) }
            if !c.helps.isEmpty { out += ["h4\tPassages that help"] + refs(c.helps) }
            if !c.pages.isEmpty { out += ["h4\tRead more"] + c.pages.map(page) }
        }
        if depth >= .deep {
            if let e = c.evidence { out.append("p\t\(e)") }
            out.append("deep\t\(c.source) <\(c.correction)|Suggest a correction>")
        }
        return out
    }

    private static func page(_ p: HardVerses.Page) -> String {
        "li\t<\(p.url)|\(p.title)> \(ShelfWorks.id(for: p.site).map { "{\($0)|\(p.site)}" } ?? p.site)"
    }

    func testEveryQuestionAndAnswer() async throws {
        let a = try await AtlasTests.atlas(), f = try Self.fixtures(), kept = await HardVerses.kept()
        let all = try XCTUnwrap(kept)
        XCTAssertEqual(all.asked.count, f.asked.count)
        for depth in Depth.allCases {
            var asked = a.books.map { _ in "" }, hard = asked
            for v in 0..<a.n {
                if let l = await OftenAskedNote().line(v, depth: depth, in: a) { asked[Int(a.verseBook[v])] += "\(v)\t\(l)\n" }
                if let l = await HardPassagesNote().line(v, depth: depth, in: a) { hard[Int(a.verseBook[v])] += "\(v)\t\(l)\n" }
            }
            XCTAssertEqual(asked.map(Self.hash), f.asked.lines[depth.rawValue]!, "Often asked at \(depth.name)")
            XCTAssertEqual(hard.map(Self.hash), f.hard.lines[depth.rawValue]!, "Hard passages at \(depth.name)")
        }
        for depth in [Depth.study, .deep] {
            var text = ""
            for v in all.asked.keys.sorted() {
                let closed = try XCTUnwrap(all.askedClosed(v))
                let ls = (["closed\t\(closed.line)", "button\t\(closed.button)"] + (try AskedCard.of(all.asked[v]!, on: v, a)).flatMap { Self.lines($0, depth, a) }
                    + [Self.foot, "source\t\(AskedCard.source)"]).joined(separator: "\n")
                if let want = f.asked.kept["\(v) \(depth.rawValue)"] { same(ls, want, "\(v) \(depth.name)") }
                text += "\(v)\n\(ls)\n"
            }
            XCTAssertEqual(Self.hash(text), f.asked.pages[depth.rawValue], "the answers at \(depth.name)")
        }
    }

    // MARK: Hard passages

    /// None is on the list just now, so this is on a list made up for the site's code and the app's alike.
    func testHardPassagesOnAMadeUpList() async throws {
        let f = try Self.fixtures(), all = try HardVerses(Data(f.sample.file.utf8))
        XCTAssertEqual(Set(all.hard.keys.map(String.init)), Set(f.sample.pages.keys))
        for v in all.hard.keys {
            let P = HardPassagesPage.self, spans = all.passages(v), many = spans.count > 1
            let head = ["lead\t\(P.lead(many: many))"] + spans.prefix(3).map { "passage\t\($0.from)-\($0.to)" }
            let closed = head + ["closed\t\(P.closed(many: many))", "button\t\(P.button)", "source\t\(P.source)"]
            let open = head + ["h4\t\(P.heading)"] + all.pages(v).map(Self.page) + ["quiet\t\(P.about)", Self.foot, "source\t\(P.source)"]
            XCTAssertEqual([all.hardLine(v)!, closed.joined(separator: "\n"), open.joined(separator: "\n")], f.sample.pages["\(v)"]!)
        }
    }

    // MARK: Speed

    func testANoteIsUpAtOnce() async throws {
        let a = try await AtlasTests.atlas()
        func ms(_ from: ContinuousClock.Instant) -> Double { Double((ContinuousClock.now - from).components.attoseconds) / 1e15 }
        let fresh = ContinuousClock.now
        let index = try LayerIndex(NotePacks("layers").file("layers-index.json"))
        let first = ms(fresh)
        var lines: [Double] = [], pages: [Double] = []
        for v in stride(from: 0, to: a.n, by: 7) {
            let from = ContinuousClock.now
            _ = await LayersNote().line(v, depth: .simple, in: a)
            lines.append(ms(from))
        }
        // Far apart, so that most find their pack closed.
        for k in stride(from: 0, to: index.passages.count, by: 1) where k % 97 == 0 {
            let m = index.passages[(k * 613) % index.passages.count], from = ContinuousClock.now
            _ = try LayerShelf.passage(m, a)
            pages.append(ms(from))
        }
        print(String(format: "SPEED layers: index %.1f ms, a line %.3f ms, a page mean %.1f ms, slowest %.1f ms", first, lines.reduce(0, +) / Double(lines.count), pages.reduce(0, +) / Double(pages.count), pages.max()!))
        XCTAssertLessThan(pages.reduce(0, +) / Double(pages.count), 100)
    }
}

