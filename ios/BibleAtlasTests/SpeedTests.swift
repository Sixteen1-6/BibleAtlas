import XCTest
@testable import BibleAtlas

/// How long the things a reader waits on take. The limits are loose, so a slow
/// machine does not fail them; the printed times are what to read. Run in
/// Release (see README) for numbers that mean anything.
final class SpeedTests: XCTestCase {
    private func timed(_ what: String, under limit: Double, _ work: () async throws -> Void) async rethrows {
        let from = ContinuousClock.now
        try await work()
        let took = Double((ContinuousClock.now - from).components.attoseconds) / 1e15 + Double((ContinuousClock.now - from).components.seconds) * 1000
        print(String(format: "SPEED %@: %.1f ms", what, took))
        XCTAssertLessThan(took, limit, what)
    }

    func testWhatAReaderWaitsOn() async throws {
        var kept: Atlas?
        try await timed("open the Bible", under: 3000) { kept = try await Atlas.load() }
        let a = kept!
        for osis in ["Ps", "Jer", "John"] {
            try await timed("read \(osis) for the first time", under: 3000) { _ = try await TextStore.shared.book(osis) }
        }
        let v = a.verse(Place(book: 42, chapter: 3), 16)
        await timed("first links", under: 1500) { _ = a.links(of: v) }
        await timed("links after that", under: 100) { _ = a.links(of: v + 1) }
    }
}
