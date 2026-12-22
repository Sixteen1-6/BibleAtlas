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
