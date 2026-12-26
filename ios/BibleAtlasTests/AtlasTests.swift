import XCTest
@testable import BibleAtlas

final class AtlasTests: XCTestCase {
    static var kept: Atlas?
    static func atlas() async throws -> Atlas {
        if let a = kept { return a }
        let a = try await Atlas.load()
        kept = a
        return a
    }

    /// Each row is one link as it is stored: its passage with its own votes, and none stronger to that place.
    func testEachLinkHasItsOwnVotes() async throws {
        let a = try await Self.atlas()
        for v in 0..<a.n {
            var stored: [Int: [(span: Int, votes: Int)]] = [:]
            for e in Int(a.xOff[v])..<Int(a.xOff[v + 1]) { stored[Int(a.xDst[e]), default: []].append((Int(a.xSpan[e]), Int(a.xVotes[e]))) }
            for l in a.linksIn(v) { stored[l.from, default: []].append((1, l.votes)) }
            for l in a.links(of: v) {
                let all = try XCTUnwrap(stored[l.verse])
                guard all.contains(where: { $0.span == l.span && $0.votes == l.votes }), l.votes == all.map(\.votes).max() else { return XCTFail("\(a.label(v)) to \(a.label(l.verse))") }
            }
        }
        func at(_ osis: String, _ c: Int, _ v: Int) -> Int { a.verse(Place(book: a.books.firstIndex { $0.osis == osis }!, chapter: c), v) }
        let peter = at("1Pet", 5, 10), romans = at("Rom", 8, 28)
        XCTAssertEqual(a.links(of: peter).first { $0.verse == romans }?.span, 1)
    }

    func testPlaces() async throws {
        let a = try await Self.atlas()
        XCTAssertEqual(a.n, 31_102)
        let john = a.books.firstIndex { $0.osis == "John" }!
        let v = a.verse(Place(book: john, chapter: 3), 16)
        XCTAssertEqual(a.label(v), "John 3:16")
        XCTAssertEqual(a.osis(v), "John.3.16")
        XCTAssertTrue(a.bsb[v].hasPrefix("For God so loved the world"))
        XCTAssertEqual(a.label(0, span: 3), "Genesis 1:1–3")
        XCTAssertEqual(a.place(of: a.n - 1), Place(book: 65, chapter: 22))
        XCTAssertNil(a.chapter(Place(book: 0, chapter: 1), step: -1))
        XCTAssertEqual(a.chapter(Place(book: 0, chapter: 50), step: 1), Place(book: 1, chapter: 1))
    }

    func testLinksGoBothWaysStrongestFirst() async throws {
        let a = try await Self.atlas()
        let v = a.verse(Place(book: 42, chapter: 3), 16)
        let links = a.links(of: v)
        XCTAssertFalse(links.isEmpty)
        XCTAssertEqual(links.map(\.votes), links.map(\.votes).sorted(by: >))
        XCTAssertTrue(links.allSatisfy { $0.votes > 0 })
        XCTAssertTrue(a.links(of: links[0].verse).contains { $0.verse == v })
    }

    func testEveryBookReadsAndAgreesWithThePlainText() async throws {
        let a = try await Self.atlas()
        for (b, book) in a.books.enumerated() {
            let t = try await TextStore.shared.book(book.osis)
            XCTAssertEqual(t.chapters.map(\.count), book.chapters, book.name)
            for (c, verses) in t.chapters.enumerated() {
                let r = a.verses(in: Place(book: b, chapter: c + 1))
                for (i, v) in r.enumerated() { XCTAssertEqual(verses[i].english, a.bsb[v]) }
            }
        }
    }
}
