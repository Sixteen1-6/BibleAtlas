import SwiftUI
import XCTest
@testable import BibleAtlas

/// The reader's own count, and the site's totals as the counts server really answers them
/// (scripts/insights-fixtures.mjs).
@MainActor final class InsightsTests: PageTestCase {
    private struct Fixtures: Decodable {
        let totals: Everyone
        let features: Int
        let buttons: Int
    }

    private var folder = URL.temporaryDirectory
    private var url: URL { folder.appendingPathComponent("Insights/insights.json") }
    private var defaults: UserDefaults { UserDefaults(suiteName: "insights.tests")! }
    /// Tuesday, December 29, 2026, in the morning, on the phone's own clock.
    private var now = Date()

    override func setUp() async throws {
        try await super.setUp()
        folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defaults.removePersistentDomain(forName: "insights.tests")
        now = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 9, minute: 41))!
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
        try await super.tearDown()
    }

    private func insights() -> Insights { Insights(file: url, defaults: defaults) { [unowned self] in now } }
    private func fixtures() throws -> Fixtures {
        try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: XCTUnwrap(Bundle(for: InsightsTests.self).url(forResource: "insights-fixtures", withExtension: "json"))))
    }

    /// The app on the screen for so many seconds, ticking as it does.
    private func read(_ i: Insights, _ place: String, _ secs: Int, moving: Bool = true, isListening: Bool = false) {
        for k in 0..<(secs / 5) {
            now += 5
            i.tick(place, top: moving ? k : 7, isListening: isListening)
        }
    }

    // MARK: Yours

    func testTimeAndVisits() throws {
        let i = insights()
        i.came()
        i.opened(chapter: "John.3", isNew: false)
        i.opened(verse: "John.3.16")
        read(i, "John.3", 120)
        i.left("John.3", isListening: false)
        XCTAssertEqual(i.kept?.n, ["s.visits": 1, "s.secs": 120, "t.John.3": 120, "c.John.3": 1, "v.John.3.16": 1])
        // Away for a moment is the same visit, and the time away is not time here.
        now += 60
        i.came()
        read(i, "Ps.23", 10)
        XCTAssertEqual(i.kept?.n["s.visits"], 1)
        XCTAssertEqual(i.kept?.n["s.secs"], 130)
        i.left("Ps.23", isListening: false)
        // Tomorrow is another.
        now += 86400
        i.came()
        read(i, "Ps.23", 10)
        XCTAssertEqual(i.kept?.n["s.visits"], 2)
        XCTAssertEqual(i.kept?.days, ["2026-12-29": .init(secs: 130, visits: 1), "2026-12-30": .init(secs: 10, visits: 1)])
        // The chapter the app opens at again is not opened anew.
        i.opened(chapter: "John.3", isNew: false)
        XCTAssertEqual(i.kept?.n["c.John.3"], 1)
        i.opened(chapter: "John.3", isNew: true)
        XCTAssertEqual(i.kept?.n["c.John.3"], 2)
    }

    func testAPhoneLeftLyingOpenStopsTheClock() {
        let i = insights()
        i.came()
        i.tick("John.3", top: 7, isListening: false)
        read(i, "John.3", 3600, moving: false)
        XCTAssertEqual(i.kept?.n["s.secs"], Int(Insights.still))
        // Reading on starts it again.
        read(i, "John.3", 60)
        XCTAssertEqual(i.kept?.n["s.secs"], Int(Insights.still) + 60)
    }

    func testListeningGoesOnWithThePhoneLocked() {
        let i = insights()
        i.came()
        i.left("John.3", isListening: true)
        read(i, "John.3", 300, isListening: true)
        XCTAssertEqual(i.kept?.n["s.listen"], 300)
        XCTAssertNil(i.kept?.n["s.secs"])
    }

    func testItIsKeptErasedAndTurnedOff() throws {
        let i = insights()
        i.came()
        i.opened(verse: "John.3.16")
        i.opened(verse: "Ps.23.1")
        i.opened(verse: "John.3.16")
        XCTAssertEqual(i.kept?.recent.map(\.id), ["John.3.16", "Ps.23.1"])
        i.keep()
        XCTAssertEqual(insights().kept, i.kept)
        i.erase()
        XCTAssertEqual(i.kept?.n, ["s.visits": 1])
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        i.opened(verse: "John.3.16")
        i.keep()
        i.setKeeping(false)
        i.opened(verse: "John.3.16")
        i.keep()
        XCTAssertNil(i.kept)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertFalse(insights().isKeeping)
        i.setKeeping(true)
        i.opened(verse: "John.3.16")
        XCTAssertEqual(i.kept?.most("v").first?.id, "John.3.16")
        XCTAssertTrue(insights().isKeeping)
    }

    func testWhatIsUsedHasAName() {
        for f in ["search", "links", "x-real-map", "x-voices", "words", "turn", "listen", "level", "theme", "word", "memorize", "mine", "note", "highlight", "share", "why", "path", "link", "insights", "ask", "layers"] {
            XCTAssertNotNil(InsightNames.here.features[f], f)
        }
        for note in VerseNotes.all where note.id != "layers" { XCTAssertNotNil(InsightNames.here.features["x-\(note.id)"], note.id) }
    }

    // MARK: Everyone

    func testTheSitesTotals() throws {
        let f = try fixtures(), e = f.totals
        XCTAssertEqual(InsightNames.here.features.count, f.features)
        XCTAssertEqual(InsightNames.here.buttons.count, f.buttons)
        XCTAssertEqual(e.since, "2026-11-29")
        XCTAssertEqual(e.today, "2026-12-29")
        XCTAssertEqual(e.all.visits, 3)
        XCTAssertEqual(e.month.visits, 2)
        XCTAssertEqual(e.all.secs, 990)
        XCTAssertEqual(e.all.total("v"), 5)
        XCTAssertEqual(e.all.pressed, 9)
        XCTAssertEqual(e.all.top["v"]?.first?.id, "John.3.16")
        XCTAssertEqual(e.days.last?.visits, 1)
        XCTAssertEqual(InsightNames.every(InsightNames.here.buttons, "k", in: e.all.n).first?.id, "verse")
    }

    func testWordsForNumbers() {
        XCTAssertEqual([1, 59, 60, 119, 3540, 3600, 4500, 360_000].map(InsightWords.time), ["1 second", "59 seconds", "1 minute", "2 minutes", "59 minutes", "1 hour", "1 hour 15 min", "100 hours"])
        XCTAssertEqual([InsightWords.perVisit(24, 10), InsightWords.perVisit(6, 10), InsightWords.perVisit(140, 10), InsightWords.perVisit(1, 25)], ["2.4 a visit", "0.6 a visit", "14 a visit", "once in 25 visits"])
        XCTAssertEqual([InsightWords.day("2026-12-29", now: now), InsightWords.day("2025-01-03", now: now), InsightWords.day("2026-12-29", short: true, now: now)], ["December 29", "January 3, 2025", "Dec 29"])
        XCTAssertEqual([0, 11, 12, 23].map(InsightWords.hour), ["12 AM to 1 AM", "11 AM to 12 PM", "12 PM to 1 PM", "11 PM to 12 AM"])
        XCTAssertEqual(InsightWords.country("US"), "United States")
    }

    // MARK: On the screen

    func testThePageShowsWhatIsKeptAndLeadsToAVerse() async throws {
        let i = insights()
        i.came()
        i.opened(verse: "John.3.16")
        read(i, "John.3", 120)
        let app = try await show(InsightsPage(insights: i))
        _ = try await find("2 minutes")
        _ = try await find("verse opened")
        _ = try await find("Where you spend the most time")
        try await press("John 3:16")
        try await until("the verse is not in focus") { app.focus == app.atlas.verse(osis: "John.3.16") }
    }

    func testTheGuidesPictureIsNeverCounted() async throws {
        let a = try await AtlasTests.atlas(), was = Insights.shared.kept
        let small = GuideStage.model(GuideScene(page: .insights), a)
        small.used("search")
        small.followed([], [.theme(0)])
        XCTAssertEqual(Insights.shared.kept, was)
        let p = Insights(picture: GuideStage.tally)
        p.used("search")
        p.keep()
        XCTAssertFalse(FileManager.default.fileExists(atPath: URL.temporaryDirectory.appendingPathComponent("insights-picture.json").path))
    }
}
