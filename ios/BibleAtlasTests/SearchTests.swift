// The Swift search against the site's own answers (scripts/search-fixtures.mjs).

import XCTest
@testable import BibleAtlas

final class SearchTests: XCTestCase {
    struct Answer: Decodable {
        let verses: [Int]
        let spans: [Int]
        let via: [String?]
        let total: Int
        /// The word as typed, then the words it was read as.
        let guesses: [[String]]
        let unknown: [String]
        let words: [String]
        /// The best verse, with matched words in brackets.
        let marked: String
    }
    struct Fixtures: Decodable {
        struct Query: Decodable {
            let q: String
            let plain: Answer
            let extra: Answer
        }
        struct Typed: Decodable {
            let q: String
            let range: [Int]?
        }
        let queries: [Query]
        let references: [Typed]
    }

    static var kept: (plain: EnglishSearch, extra: EnglishSearch)?
    static func searches() async throws -> (plain: EnglishSearch, extra: EnglishSearch) {
        if let k = kept { return k }
        let plain = EnglishSearch(atlas: try await AtlasTests.atlas())
        var extra = plain
        let started = Date()
        extra.extra = try XCTUnwrap(ExtraIndex(atlas: plain.atlas, lexicon: plain.base))
        print("Extra index: \(extra.extra!.lexicon.count) words, \(extra.extra!.verses.count) places, \(extra.extra!.apart.count) pairs, \(Int(Date().timeIntervalSince(started) * 1000)) ms")
        kept = (plain, extra)
        return (plain, extra)
    }

    func fixtures() throws -> Fixtures {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "search-fixtures", withExtension: "json"))
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    /// What differs, or nil when the two answers are the same.
    func difference(_ s: EnglishSearch, _ q: String, _ want: Answer) -> String? {
        guard let got = s.search(q) else { return "no answer" }
        if got.verses != want.verses { return "verses \(got.verses) for \(want.verses)" }
        if got.spans != want.spans { return "spans" }
        if got.via != want.via { return "via \(got.via) for \(want.via)" }
        if got.total != want.total { return "total \(got.total) for \(want.total)" }
        if got.guesses.map({ [$0.typed] + $0.read }) != want.guesses { return "guesses \(got.guesses) for \(want.guesses)" }
        if got.unknown != want.unknown { return "unknown \(got.unknown) for \(want.unknown)" }
        if got.words != Set(want.words) { return "words \(got.words.symmetricDifference(want.words))" }
        // The site marks "seven", " " and "thousand" apart; here they are one piece.
        let marked = got.verses.first.map { v in EnglishSearch.markWords(s.atlas.bsb[v], got.words).map { $0.mark ? "[\($0.text)]" : $0.text }.joined() } ?? ""
        let wanted = want.marked.replacingOccurrences(of: "][", with: "")
        return marked == wanted ? nil : "marked \(marked) for \(wanted)"
    }

    func testAnswersEqualTheSites() async throws {
        let s = try await Self.searches()
        let queries = try fixtures().queries
        XCTAssertGreaterThan(queries.count, 150)
        var same = 0
        for f in queries {
            for (name, search, want) in [("plain", s.plain, f.plain), ("extra", s.extra, f.extra)] {
                if let d = difference(search, f.q, want) { XCTFail("\"\(f.q)\" (\(name)): \(d)") } else { same += 1 }
            }
        }
        print("Search parity: \(same) of \(queries.count * 2)")
    }

    func testReferencesEqualTheSites() async throws {
        let a = try await AtlasTests.atlas()
        let list = try fixtures().references
        var same = 0
        for f in list {
            let got = Reference(f.q, in: a).map { [$0.first, $0.last] }
            XCTAssertEqual(got, f.range, "\"\(f.q)\"")
            if got == f.range { same += 1 }
        }
        print("Reference parity: \(same) of \(list.count)")
    }

    func testReferenceLabels() async throws {
        let a = try await AtlasTests.atlas()
        for (q, label) in [("jn 3 16", "John 3:16"), ("rom 8:28-30", "Romans 8:28–30"), ("ps 23", "Psalm 23"), ("1 cor 13", "1 Corinthians 13"), ("gen 1-3", "Genesis 1–3"), ("jude", "Jude"), ("jude 5", "Jude 1:5"), ("jn 3:16-4:2", "John 3:16–4:2"), ("ps", "Psalms")] {
            XCTAssertEqual(Reference(q, in: a)?.label(in: a), label)
        }
        XCTAssertEqual(Reference("ps 23", in: a)?.chapter(in: a), Place(book: 18, chapter: 23))
        XCTAssertNil(Reference("ps 23:1", in: a)?.chapter(in: a))
    }

    func testWhatTheScreenSays() async throws {
        let a = try await AtlasTests.atlas()
        let engine = SearchEngine(atlas: a)
        for prepared in [false, true] {
            if prepared { await engine.prepare() }
            for q in await SearchScreen.examples {
                let x = await engine.answer(q)
                XCTAssertTrue(x?.destination != nil || x?.rows.isEmpty == false, q)
                XCTAssertNil(x?.note, q)
            }
            let typo = await engine.answer("shepard")
            XCTAssertEqual(typo?.note, "Showing shepherd for “shepard”.")
            let none = await engine.answer("bitcoin")
            XCTAssertNotNil(none?.nothing)
            let place = await engine.answer("mathew 5:3")
            XCTAssertEqual(place?.destination?.label, "Matthew 5:3")
            XCTAssertEqual(place?.rows.isEmpty, true)
            // Someone in danger is given hope, never verses about killing.
            let care = await engine.answer("I want to kill myself")
            XCTAssertEqual(care?.rows.first?.label, "Psalm 34:18")
            XCTAssertEqual(care?.rows.count, 7)
        }
        let older = await engine.answer("suffer the little children")
        XCTAssertEqual(older?.rows.first?.note, "Matched King James wording")
    }

    /// The KJV has 16 verses that the BSB leaves out: a result or a place never shows as a blank.
    func testAVerseTheBSBLeavesOutSaysSo() async throws {
        let engine = SearchEngine(atlas: try await AtlasTests.atlas())
        await engine.prepare()
        let found = await engine.answer("this kind goeth not out but by prayer and fasting")
        let row = try XCTUnwrap(found?.rows.first)
        XCTAssertEqual(row.label, "Matthew 17:21")
        XCTAssertTrue(row.pieces.isEmpty)
        XCTAssertEqual(row.note, "Matched King James wording. The Berean Standard Bible leaves this verse out.")
        let place = await engine.answer("mt 17:21")
        XCTAssertEqual(place?.destination?.opening, SearchEngine.leftOut)
    }

    func testAPlaceThatIsNotThereSaysWhereTheBookEnds() async throws {
        let a = try await AtlasTests.atlas()
        for (q, line) in [("jn 3:99", "John 3 has 36 verses."), ("jn 3:16-99", "John 3 has 36 verses."), ("jn 99", "John has 21 chapters."), ("ps 151", "Psalms has 150 chapters."), ("1 thess 3 16", "1 Thessalonians 3 has 13 verses."), ("jude 99", "Jude has 25 verses.")] {
            XCTAssertEqual(Reference.limit(q, in: a), line, q)
        }
        for q in ["jn 3:16", "love 3", "40 days", "john", "jn 0", "acts 40 days"] { XCTAssertNil(Reference.limit(q, in: a), q) }
        let x = await SearchEngine(atlas: a).answer("jn 3:99")
        XCTAssertNil(x?.destination)
        XCTAssertEqual(x?.note ?? x?.nothing, "John 3 has 36 verses.")
    }

    /// Recent searches keep a place by its label, so every label must read back as the same place.
    func testEveryPlaceLabelReadsBack() async throws {
        let a = try await AtlasTests.atlas()
        for b in a.books {
            for last in [b.start, b.start + b.chapters[0] - 1, b.start + b.chapters.reduce(0, +) - 1] {
                let r = Reference(first: b.start, last: last)
                XCTAssertEqual(Reference(r.label(in: a), in: a), r)
            }
        }
    }

    /// A book pasted by mistake: cut short, so it answers without taking the phone's memory.
    func testAVeryLongQueryIsCutShort() async throws {
        let a = try await AtlasTests.atlas()
        let engine = SearchEngine(atlas: a)
        let x = await engine.answer(a.bsb[0..<1500].joined(separator: " "))
        XCTAssertLessThanOrEqual(try XCTUnwrap(x).query.count, SearchEngine.longestQuery)
        XCTAssertEqual(x?.rows.isEmpty, false)
    }

    func testACancelledSearchGivesNoAnswer() async throws {
        let engine = SearchEngine(atlas: try await AtlasTests.atlas())
        let t = Task { () -> SearchAnswer? in
            while !Task.isCancelled { await Task.yield() }
            return await engine.answer("the lord is my shepherd")
        }
        t.cancel()
        let answer = await t.value
        XCTAssertNil(answer)
    }

    func testRecentSearchesAreFewAndNewestFirst() {
        let before = RecentSearches.all
        defer {
            RecentSearches.clear()
            before.reversed().forEach(RecentSearches.add)
        }
        RecentSearches.clear()
        for q in ["one", "two", "three", "four", "five", "six", "seven", " Two ", ""] { RecentSearches.add(q) }
        XCTAssertEqual(RecentSearches.all, ["Two", "seven", "six", "five", "four", "three"])
        RecentSearches.clear()
        XCTAssertTrue(RecentSearches.all.isEmpty)
    }
}
