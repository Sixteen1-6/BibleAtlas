import CryptoKit
import SwiftUI
import XCTest
@testable import BibleAtlas

/// The verse of the day. Its calendar is held to a second calculation of it, written
/// apart from this one (scripts/daily-fixtures.py), and its words to the app's own Bible.
@MainActor final class DailyTests: PageTestCase {
    private struct Fixtures: Decodable { let counts: [String: Int], read: [String: String], sums: [String: [String]] }

    private static let fixtures: Fixtures = {
        let url = Bundle(for: DailyTests.self).url(forResource: "daily-fixtures", withExtension: "json")!
        return try! JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }()

    private let book = DailyBook.shared
    private func days(_ from: Int, _ to: Int) -> [DailyDay] { (DailyDay(from, 1, 1).n..<DailyDay(to + 1, 1, 1).n).map(DailyDay.init(n:)) }

    private func every(_ e: DailyBook.Edition) -> [[String]] { e.lists.values.flatMap { $0 } + e.ordinary }

    /// The days of the book's own rule, as the fixtures write them.
    private func line(_ y: Int, _ r: String) -> String {
        var out: [DailyDay: DailyCalendar.Marked] = [:]
        for (day, m) in (y - 1...y).flatMap({ DailyCalendar.beginning(in: $0, region: r) }) where day.year == y && out[day] == nil { out[day] = m }
        return out.sorted { $0.key < $1.key }.map { day, _ in
            let t = book.turn(day, region: r), c = DailyDay.calendar(.gmt).dateComponents([.month, .day], from: Date(timeIntervalSince1970: Double(day.n) * 86400))
            return String(format: "%02d%02d", c.month!, c.day!) + ":\(t.list):\(t.turn):\(t.name ?? "")"
        }.joined(separator: "|")
    }

    // MARK: The calendar

    func testEveryDayOfEveryRegionIsTheSecondCalculations() {
        for (name, days) in Self.fixtures.read { XCTAssertEqual(line(Int(name.suffix(4))!, String(name.prefix(2))), days, name) }
        for (r, sums) in Self.fixtures.sums {
            XCTAssertEqual(sums.count, 75)
            let ours = (2026...2100).map { SHA256.hash(data: Data(line($0, r).utf8)).map { String(format: "%02x", $0) }.joined().prefix(16).description }
            XCTAssertEqual(ours, sums, r)
        }
    }

    func testTheDaysAreTheCalendars() {
        let c = DailyDay.calendar(.gmt)
        for n in stride(from: DailyDay(1890, 1, 1).n, to: DailyDay(2310, 1, 1).n, by: 1) {
            let p = c.dateComponents([.year, .month, .day, .weekday], from: Date(timeIntervalSince1970: Double(n) * 86400))
            guard DailyDay(p.year!, p.month!, p.day!).n == n, DailyDay(n: n).year == p.year, DailyDay(n: n).weekday == (p.weekday! + 5) % 7 else { return XCTFail("\(p)") }
        }
    }

    /// Easter by the moon's epact, as the church's own tables give it.
    func testEasterByAnotherWay() {
        for y in 1900...2299 {
            let c = y / 100 + 1, golden = y % 19 + 1
            var epact = (11 * golden + 20 + (8 * c + 5) / 25 - 5 - (3 * c / 4 - 12)) % 30
            if epact < 0 { epact += 30 }
            if epact == 25 && golden > 11 || epact == 24 { epact += 1 }
            var moon = 44 - epact
            if moon < 21 { moon += 30 }
            let full = DailyDay(y, 3, 1) + (moon - 1)
            XCTAssertEqual(DailyCalendar.easter(y), full + (7 - (full.weekday + 1) % 7), "\(y)")
        }
        for (y, m, d) in [(2027, 3, 28), (2028, 4, 16), (2029, 4, 1), (2030, 4, 21), (2031, 4, 13)] { XCTAssertEqual(DailyCalendar.easter(y), DailyDay(y, m, d)) }
    }

    func testWhereTwoMeetTheStrongerHasIt() {
        XCTAssertEqual(DailyCalendar.marked(DailyDay(2029, 2, 14), region: "US")?.list, "ash-wednesday")
        XCTAssertEqual(DailyCalendar.marked(DailyDay(2028, 12, 24), region: "US")?.name, "Christmas Eve")
        // January 2 belongs to the Christmas before it.
        XCTAssertEqual(DailyCalendar.marked(DailyDay(2027, 1, 2), region: "US")?.year, 2026)
        // Seasons are turned about in the south, and there are none near the equator.
        let lists = { (r: String) in Set((DailyDay(2027, 1, 7).n...DailyDay(2027, 2, 8).n).compactMap { DailyCalendar.marked(DailyDay(n: $0), region: r)?.list }) }
        XCTAssertTrue(lists("US").contains("winter") && lists("AU").contains("summer"))
        XCTAssertTrue(lists("SG").union(lists("")).isDisjoint(with: ["spring", "summer", "autumn", "winter"]))
        // National days are only their own nation's.
        XCTAssertEqual(DailyCalendar.marked(DailyDay(2027, 7, 4), region: "US")?.name, "Independence Day")
        XCTAssertNil(DailyCalendar.marked(DailyDay(2028, 7, 4), region: "GB")?.name)
    }

    func testTheDayIsTheReadersOwn() {
        // Whatever calendar the phone is set to, the day is read by the common one.
        let noon = Date(timeIntervalSince1970: Double(DailyDay(2026, 12, 25).n) * 86400 + 43200)
        XCTAssertEqual(DailyDay(noon, in: .gmt), DailyDay(2026, 12, 25))
        // Either side of the date line it is two days at once.
        let east = TimeZone(identifier: "Pacific/Kiritimati")!, west = TimeZone(identifier: "Pacific/Pago_Pago")!
        let late = noon - 5400
        XCTAssertEqual(DailyDay(late, in: east).n - DailyDay(late, in: west).n, 2)
        // Where the clocks change at midnight, that hour is not there: the day still begins once.
        for (zone, y, m, d) in [("America/Havana", 2027, 3, 14), ("Africa/Cairo", 2027, 4, 30), ("America/New_York", 2027, 3, 14), ("America/New_York", 2026, 12, 31), ("Asia/Tokyo", 2028, 2, 28)] {
            let z = TimeZone(identifier: zone)!, first = DailyDay(y, m, d) - 2
            let now = DailyDay.calendar(z).date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 15))!
            let from = DailyDay.calendar(z).date(byAdding: .day, value: first.n - DailyDay(2026, 1, 1).n, to: now)!
            let starts = DailyVerse.starts(from: from, count: 8, in: z)
            XCTAssertEqual(starts.map { DailyDay($0, in: z).n }, Array(first.n..<first.n + 8), zone)
            XCTAssertEqual(starts, starts.sorted())
            for s in starts.dropFirst() { XCTAssertEqual(DailyDay(s - 1, in: z).n, DailyDay(s, in: z).n - 1, zone) }
        }
    }

    // MARK: The verses

    func testTheListsAreWhole() {
        XCTAssertEqual(book.editions.map(\.start), book.editions.map(\.start).sorted())
        for e in book.editions {
            // An edition starts on a January 1, so that no season is changed half way.
            XCTAssertTrue(e.from.hasSuffix("-01-01"))
            XCTAssertEqual(Set(e.lists.keys), Set(Self.fixtures.counts.keys))
            XCTAssertTrue(every(e).allSatisfy { (1...2).contains($0.count) })
            // A verse is in one list only, so an ordinary day never has Christmas's.
            var home: [String: String] = [:]
            for (l, all) in e.lists.merging(["ordinary": e.ordinary], uniquingKeysWith: { a, _ in a }) {
                for v in Set(all.flatMap { $0.flatMap(verses) }) { XCTAssertNil(home.updateValue(l, forKey: v), v) }
            }
        }
        XCTAssertEqual(book.editions[0].lists.mapValues(\.count), Self.fixtures.counts)
        XCTAssertEqual(book.editions[0].ordinary.count, 1023)
    }

    /// "Lam.3.22-23" as its verses.
    private func verses(_ id: String) -> [String] {
        let p = id.split(separator: "."), v = p[2].split(separator: "-").map { Int($0)! }
        return (v[0]...v.last!).map { "\(p[0]).\(p[1]).\($0)" }
    }

    func testEveryWordIsTheBibles() async throws {
        let a = try await AtlasTests.atlas()
        var said: [String: String] = [:]
        for id in Set(book.editions.flatMap(every).flatMap { $0 }) {
            let p = book.passage(id), all = verses(id), v = try XCTUnwrap(a.verse(osis: all[0]), id)
            XCTAssertEqual(p.name, a.label(v, span: all.count), id)
            var words: [String] = []
            for i in 0..<all.count {
                let text = try await TextStore.shared.book(a.books[a.place(of: v + i).book].osis)
                let place = a.place(of: v + i), t = text.chapters[place.chapter - 1][a.number(of: v + i) - 1]
                // The page sets a psalm's title apart from its first line. Nothing else is left off.
                let start = t.lines.contains { $0.kind == .title } ? try XCTUnwrap(t.lines.first { $0.kind != .title }).start : 0
                XCTAssertTrue(start == 0 || place.book == a.books.firstIndex { $0.osis == "Ps" } || a.books[place.book].osis == "Hab", id)
                words.append(String(decoding: Array(a.bsb[v + i].utf16)[start...], as: UTF16.self).trimmingCharacters(in: .whitespaces))
            }
            XCTAssertEqual(p.words, words.joined(separator: " "), id)
            XCTAssertFalse(p.words.isEmpty, id)
            XCTAssertNil(said.updateValue(id, forKey: p.words), "\(id) says the same as another")
            XCTAssertEqual(DailyVerse.verse(in: p.address, of: a), v, id)
        }
        XCTAssertGreaterThan(said.count, 1632)
    }

    func testNoVerseComesBackWithinAYear() {
        for r in ["US", "GB", "AU", ""] {
            var last: [String: Int] = [:], before: DailyVerse?, dates: [String: Int] = [:]
            for day in days(2026, 2060) {
                let v = book.verse(day, region: r)
                for x in Set(verses(v.verse.osis) + verses(v.short.osis)) {
                    if let l = last.updateValue(day.n, forKey: x) { XCTAssertGreaterThanOrEqual(day.n - l, 366, "\(x) in \(day.year) \(r)") }
                }
                // And never two days running from one chapter.
                let chapter = { (p: DailyVerse.Passage) in p.osis.split(separator: ".").prefix(2) }
                if let b = before { XCTAssertNotEqual(chapter(b.verse), chapter(v.verse), "\(v.verse.osis) \(day.year) \(r)") }
                before = v
                // The same date of another year has another verse, for five years at least.
                let date = "\(day.n - DailyDay(day.year, 1, 1).n - (day.year % 4 == 0 && day.n >= DailyDay(day.year, 3, 1).n ? 1 : 0)) \(v.verse.osis)"
                if let y = dates.updateValue(day.year, forKey: date) { XCTAssertGreaterThan(day.year - y, 5, date) }
            }
        }
    }

    /// The Lock Screen's verse rests too: five years at least before the same feast,
    /// or the same date, has it again. And no short verse stands for more than two others.
    func testTheShortVerseRestsAsWell() {
        for r in ["US", "GB", "AU", ""] {
            var last: [String: Int] = [:]
            for day in days(2026, 2060) {
                let v = book.verse(day, region: r), m = DailyCalendar.marked(day, region: r)
                let ofYear = day.n - DailyDay(day.year, 1, 1).n - (day.year % 4 == 0 && day.n >= DailyDay(day.year, 3, 1).n ? 1 : 0)
                // February 29 is not the date of the day after it.
                let leap = day == DailyDay(day.year, 3, 1) - 1 && ofYear == 59
                var when = ["date \(ofYear)\(leap ? " leap" : "")"]
                if let m { when.append("\(m.list) \(m.name ?? String(m.place))") }
                for x in Set(verses(v.verse.osis) + [v.short.osis]) {
                    for w in when {
                        if let y = last.updateValue(day.year, forKey: "\(w) \(x)") { XCTAssertGreaterThanOrEqual(day.year - y, 5, "\(x), \(w), \(day.year) \(r)") }
                    }
                }
            }
        }
        for e in book.editions {
            var uses: [String: Int] = [:]
            for pair in every(e) { uses[pair.last!, default: 0] += 1 }
            XCTAssertEqual(uses.filter { $0.value > 2 }, [:])
        }
    }

    func testANewEditionChangesNoDayBeforeIt() {
        let one = book.editions[0]
        let two = DailyBook.Edition(from: "2028-01-01", lists: one.lists.mapValues { $0.reversed() + $0.prefix(1) }, ordinary: one.ordinary.reversed())
        let grown = DailyBook(editions: [one, two], words: book.words)
        for d in days(2024, 2027) { XCTAssertEqual(grown.verse(d, region: "US"), book.verse(d, region: "US")) }
        XCTAssertNotEqual(days(2028, 2028).map { grown.verse($0, region: "US") }, days(2028, 2028).map { book.verse($0, region: "US") })
        XCTAssertEqual(grown.turn(DailyDay(2028, 1, 7), region: "US").turn, 6)
    }

    // MARK: On the screen

    /// The insides of the smallest phone's widgets, and the same with Display Zoom.
    private static let boxes: [(DailyCard.Shape, CGFloat, CGFloat)] = [
        (.small, 116, 116), (.small, 109, 109), (.medium, 289, 116), (.medium, 260, 109),
        (.large, 289, 292), (.large, 260, 279), (.tall, 289, 480), (.rectangle, 141, 54),
    ]

    func testEveryVerseIsWholeInEveryBox() {
        // The longest name goes with every verse here, which is harder than any real day.
        let all = book.editions.flatMap(every).map { (book.passage($0[0]), book.passage($0.last!)) }
        for (shape, w, h) in Self.boxes {
            var worst: CGFloat = 0
            for (main, short) in all {
                for name in [nil, "Martin Luther King Jr. Day"] {
                    let card = DailyCard(verse: DailyVerse(verse: main, short: short, day: name), shape: shape)
                    let tries = card.tries(1), last = tries.last!
                    XCTAssertEqual(Set(tries).count, tries.count)
                    // With Bold Text on, the letters are wider: the last try is whole then too.
                    let tall = max(height(card.page(last), w), height(card.page(last).environment(\.legibilityWeight, .bold), w))
                    worst = max(worst, tall)
                    if tall > h { XCTFail("\(shape) \(w): \(last.passage.name) is \(tall) tall of \(h), named \(name != nil)") }
                    if shape != .medium { break }
                }
            }
            print("FIT \(shape) \(w)x\(h): the tallest last try is \(worst)")
        }
    }

    func testNoWordIsBrokenInTwo() {
        for (shape, w, _) in Self.boxes {
            // The last try is the one that is shown whatever its words, so every verse is asked.
            for v in book.editions.flatMap(every) {
                let (main, short) = (book.passage(v[0]), book.passage(v.last!))
                let t = DailyCard(verse: DailyVerse(verse: main, short: short, day: nil), shape: shape).tries(1).last!
                XCTAssertTrue(DailyCard.isWhole(t.passage.words, t.size, w), "\(shape) \(w): \(t.passage.name)")
            }
            for day in days(2027, 2027) {
                for t in DailyCard(verse: book.verse(day, region: "US"), shape: shape, width: w).tries(3.1) {
                    XCTAssertTrue(DailyCard.isWhole(t.passage.words, t.size, w), "\(shape) \(w): \(t.passage.name) at \(t.size)")
                }
            }
        }
    }

    private func height(_ v: some View, _ width: CGFloat) -> CGFloat {
        let host = UIHostingController(rootView: v.fixedSize(horizontal: false, vertical: true))
        host.safeAreaRegions = []
        return host.sizeThatFits(in: CGSize(width: width, height: .infinity)).height
    }

    func testNoTryIsThereTwiceAtAnyTextSize() {
        for day in days(2026, 2028) {
            let v = book.verse(day, region: "US")
            for shape in DailyCard.Shape.allCases {
                for scale in [0.8, 1, 1.1, 1.35, 1.9, 3.1] as [CGFloat] {
                    let tries = DailyCard(verse: v, shape: shape).tries(scale)
                    XCTAssertEqual(Set(tries).count, tries.count)
                    // The day's verse, or its short one where there is little room: never another day's.
                    XCTAssertTrue(tries.allSatisfy { $0.passage == v.verse || (shape == .small || shape == .rectangle) && $0.passage == v.short })
                }
            }
        }
    }

    // MARK: A tap

    func testATapOpensTheVerseAndNothingElseDoes() async throws {
        let a = try await AtlasTests.atlas()
        for bad in ["bibleatlas://verse/", "bibleatlas://verse/John.3.999", "bibleatlas://verse/John.3", "bibleatlas://chapter/John.3.16", "https://verse/John.3.16", "bibleatlas://verse/John/3.16", "bibleatlas://verse/John.3.16/x", "file:///John.3.16"] {
            XCTAssertNil(DailyVerse.verse(in: URL(string: bad)!, of: a), bad)
        }
        let v = try XCTUnwrap(DailyVerse.verse(in: URL(string: "bibleatlas://verse/John.3.16")!, of: a))
        XCTAssertEqual(a.label(v), "John 3:16")

        for depth in Depth.allCases {
            let name = "daily.tests", d = UserDefaults(suiteName: name)!
            d.removePersistentDomain(forName: name)
            let app = AppModel(atlas: a, defaults: d)
            app.depth = depth
            func isThere(_ what: String) {
                XCTAssertEqual(app.focus, v, what)
                XCTAssertEqual(app.place, a.place(of: v), what)
                XCTAssertEqual(app.tab, .read, what)
                XCTAssertNil(app.sheet, what)
                XCTAssertNil(app.around.screen, what)
                XCTAssertEqual(app.depth, depth, what)
            }
            app.arrive(at: v)
            isThere("fresh")
            // Again, on the verse that is open already: it stays open.
            app.arrive(at: v)
            isThere("again")
            app.open(Place(book: 0, chapter: 1))
            app.sheet = .settings
            app.arrive(at: v)
            isThere("a sheet open")
            XCTAssertEqual(app.trail.last?.place, Place(book: 0, chapter: 1))
            app.goBack()
            XCTAssertEqual(app.place, Place(book: 0, chapter: 1))
            app.openWheel()
            app.arrive(at: v)
            isThere("the wheel open")
            app.open(Place(book: 0, chapter: 1))
            app.tap(3)
            app.go(.links)
            app.arrive(at: v)
            isThere("another verse's links open")
        }
    }

    func testThePageInTheAppShowsTheWidgetsVerse() async throws {
        let (app, _) = try await shown()
        app.around.path = [.daily]
        app.sheet = .explore
        let today = DailyVerse.on(.now)
        _ = try await find(today.verse.words)
        _ = try await find(DailyPage.steps[1])
        try await press("Read it in its chapter")
        try await until("The verse is open") { app.sheet == nil && app.focus == DailyVerse.verse(in: today.verse.address, of: app.atlas) }
    }
}
