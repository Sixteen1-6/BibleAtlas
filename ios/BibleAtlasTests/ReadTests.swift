import XCTest
@testable import BibleAtlas

/// The numbers here were printed by the site's own TypeScript (verseThemes and
/// themeVerses in web/src/data, links in web/src/ui/Connections.tsx) over the
/// same data, so they need printing again when the data or a rule changes.
final class ReadTests: XCTestCase {
    private func atlas() async throws -> Atlas { try await AtlasTests.atlas() }

    /// The site's fixtures hash numbers in order (FNV's prime, 64 bits).
    private struct Tally {
        var hash: UInt64 = 0, count = 0
        mutating func add(_ numbers: Int...) {
            for n in numbers { hash = (hash ^ UInt64(n)) &* 1_099_511_628_211 }
            count += 1
        }
    }

    private static let site: [(verse: String, links: Int, first: String, themes: String)] = [
        ("Gen.1.1", 74, "John.1.1+3:304 Heb.11.3+1:238 Isa.45.18+1:200 Rev.4.11+1:165 Heb.1.10+1:158", "heaven creation"),
        ("Gen.22.8", 14, "Gen.22.14+1:16 John.1.36+1:13 John.1.29+1:11 Lev.1.3+1:10 Rev.5.12+1:8", "lamb sacrifice"),
        ("Exod.12.3", 29, "John.1.29+1:13 Exod.12.21+1:6 Lev.1.2+1:3 Lev.5.6+1:3 1Cor.5.7+1:3", "lamb"),
        ("Ps.23.1", 37, "Phil.4.19+1:378 John.10.11+1:324 Isa.40.11+1:239 John.10.27+4:232 John.10.14+1:191", "shepherd song"),
        ("Ps.119.105", 16, "Prov.6.23+1:167 Ps.43.3+1:141 Ps.18.28+1:122 2Pet.1.19+1:114 Job.29.3+1:92", "light lamp"),
        ("Isa.53.5", 37, "1Pet.2.24+2:204 1Pet.3.18+1:99 Matt.20.28+1:90 2Cor.5.21+1:79 Rom.5.6+5:66", "sin healing peace"),
        ("Dan.7.13", 71, "Matt.26.64+1:75 Rev.1.7+1:71 Luke.21.27+1:60 Rev.14.14+1:51 Matt.24.30+1:47", "heaven"),
        ("Matt.17.21", 0, "", ""),
        ("John.1.1", 68, "Gen.1.1+1:304 John.17.5+1:204 Rev.19.13+1:181 Col.1.17+1:179 John.1.14+1:166", ""),
        ("John.3.16", 80, "Rom.5.8+1:871 1John.4.9+2:618 John.3.15+1:439 Rom.8.32+1:434 John.11.25+2:400", "life faith forever love"),
        ("Rom.8.28", 117, "1Pet.5.10+1:496 Jas.1.12+1:396 Gen.50.20+1:320 Rom.5.3+3:263 1Cor.2.9+1:225", "love"),
        ("Rev.5.6", 47, "Rev.13.8+1:25 Zech.4.10+1:22 John.1.29+1:17 Rev.5.12+1:17 Zech.3.9+1:15", "lamb throne spirit horn"),
    ]

    private func verse(_ osis: String, _ a: Atlas) -> Int {
        let p = osis.split(separator: ".")
        return a.verse(Place(book: a.books.firstIndex { $0.osis == p[0] }!, chapter: Int(p[1])!), Int(p[2])!)
    }

    func testLinksAndThemesOfVersesAsOnTheSite() async throws {
        let a = try await atlas()
        for s in Self.site {
            let v = verse(s.verse, a)
            XCTAssertEqual(a.osis(v), s.verse)
            let facts = await VerseFacts.of(v, in: a)
            XCTAssertEqual(facts.links.count, s.links, s.verse)
            XCTAssertEqual(facts.links.prefix(5).map { "\(a.osis($0.verse))+\($0.span):\($0.votes)" }.joined(separator: " "), s.first, s.verse)
            XCTAssertEqual(facts.themes.map { a.themes[$0].id }.joined(separator: " "), s.themes, s.verse)
        }
    }

    func testLinksAndThemesOfEveryVerseAsOnTheSite() async throws {
        let a = try await atlas()
        let index = await ThemeIndex.of(a)
        var links = Tally(), themes = Tally(), members = Tally()
        for v in 0..<a.n {
            let list = a.links(of: v)
            for l in list { links.add(v, l.verse, l.span, l.votes) }
            for j in index.themes(of: v, links: list) { themes.add(v, j) }
        }
        for (j, set) in index.verses.enumerated() { for v in set { members.add(j, v) } }
        XCTAssertEqual(links.count, 597_276)
        XCTAssertEqual(links.hash, 3_570_522_434_905_545_765)
        XCTAssertEqual(themes.count, 41_389)
        XCTAssertEqual(themes.hash, 7_495_809_241_947_637)
        XCTAssertEqual(members.count, 52_254)
        XCTAssertEqual(members.hash, 12_808_390_053_973_737_618)
    }

    func testPoetryLosesNothing() async throws {
        let a = try await atlas()
        var beyondASCII = 0
        for book in a.books {
            let t = try await TextStore.shared.book(book.osis)
            for verse in t.chapters.joined() where !verse.lines.isEmpty {
                let lines = setLines(verse.english, verse.lines)
                XCTAssertEqual(lines.map(\.text).joined(), verse.english)
                // Counted in any other unit, the cuts would fall inside words.
                for l in lines.dropLast() { XCTAssertTrue(l.text.hasSuffix(" ") || l.text.hasSuffix("\u{2014}"), l.text) }
                if verse.english.utf8.count != verse.english.utf16.count { beyondASCII += 1 }
            }
        }
        XCTAssertGreaterThan(beyondASCII, 1_000)
        let psalm = try await TextStore.shared.book("Ps").chapters[2][1]
        XCTAssertEqual(setLines(psalm.english, psalm.lines), [
            SetLine(kind: .line, gap: false, text: "Many say of me, "),
            SetLine(kind: .indent, gap: false, text: "“God will not deliver him.” "),
            SetLine(kind: .refrain, gap: false, text: "Selah"),
        ])
    }

    func testAddressAndQuotation() async throws {
        let a = try await atlas()
        XCTAssertEqual(a.address(verse("John.3.16", a)).absoluteString, "https://everyversemap.com/#v=John.3.16&tab=connections")
        XCTAssertEqual(a.address(verse("1Cor.13.4", a)).absoluteString, "https://everyversemap.com/#v=1Cor.13.4&tab=connections")
        XCTAssertEqual(a.address(root: a.lemmas.key.firstIndex(of: "H7200G")!).absoluteString, "https://everyversemap.com/#w=H7200G&tab=word")
        XCTAssertEqual(a.address(theme: a.themes.firstIndex { $0.id == "lamb" }!).absoluteString, "https://everyversemap.com/#t=lamb&tab=themes")
        XCTAssertTrue(a.lemmas.key.allSatisfy { $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } })
        XCTAssertTrue(a.themes.allSatisfy { URL(string: "https://everyversemap.com/#t=\($0.id)") != nil })
        XCTAssertEqual(a.quotation(verse("John.11.35", a)), "Jesus wept.\nJohn 11:35 (BSB)")
        XCTAssertEqual(a.words(verse("Matt.17.21", a)), omittedVerse)
    }

    func testOnlyTheSiteOpensInTheApp() {
        let home = "everyversemap.com"
        XCTAssertTrue(Site.isHome(URL(string: "https://everyversemap.com/#v=John.3.16")!, home))
        XCTAssertFalse(Site.isHome(URL(string: "https://creativecommons.org/licenses/by/4.0/")!, home))
        XCTAssertFalse(Site.isHome(URL(string: "https://everyversemap.com.example.org/")!, home))
        XCTAssertFalse(Site.isHome(URL(string: "mailto:someone@example.org")!, home))
    }

    /// Nothing answers at this address on the device itself, as with no connection.
    @MainActor func testAnUnreachableSiteSaysSo() async throws {
        let site = Site()
        site.open(URL(string: "https://127.0.0.1:9/")!)
        XCTAssertEqual(site.state, .loading)
        for _ in 0..<100 where site.state == .loading { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(site.state, .failed)
        XCTAssertFalse(site.busy)
    }

    /// Every word a reader can tap leads to at least the verse it was tapped in,
    /// and none shows a blank or one of the source's own marks.
    func testNoWordOpensEmpty() async throws {
        let a = try await atlas()
        let holds = a.lemmas.word.indices.map { Set(a.verses(withRoot: $0)) }
        for v in 0..<a.n {
            for w in await OriginalWords.of(v, in: a) {
                XCTAssertFalse(OriginalWords.script(w.text).isEmpty, a.label(v))
                // Not counted in the lists of verses, so these are shown without a way on.
                if w.otherEditionsOnly { continue }
                let english = OriginalWords.english(w)
                if english.isEmpty || english.contains(where: { "[]<>{}¿`".contains($0) }) || english.contains("obj.") { XCTFail("\(a.label(v)) \(english)") }
                guard let r = w.root else { continue }
                if !holds[r].contains(v) { XCTFail("\(a.label(v)) \(w.text)") }
            }
        }
        for r in a.lemmas.word.indices {
            XCTAssertFalse(a.lemmas.word[r].isEmpty)
            XCTAssertFalse(OriginalWords.meaning(r, a).isEmpty)
        }
    }

    func testEnglishOfAWordWithoutTheSourcesMarks() {
        for (from, to) in [
            ("[is] shepherd my", "is shepherd my"), ("<the>", "the"), ("and <obj.>", "and"), ("<obj.> them", "them"),
            ("<obj.>", ""), ("\u{BF} from", "from"), ("{8.1} And", "And"), ("[?]", ""), ("an object of terror", "an object of terror"),
        ] {
            XCTAssertEqual(OriginalWords.plain(from), to)
        }
        XCTAssertEqual(OriginalWords.script("[[Καὶ"), "Καὶ")
        XCTAssertEqual(OriginalWords.script("αὐτῶν.¶"), "αὐτῶν.")
    }

    /// The woman caught in adultery and the end of Mark are in the English, so their Greek is too.
    func testPassagesSomeManuscriptsLeaveOutHaveTheirWords() async throws {
        let a = try await atlas()
        var others: [Int] = []
        for v in 0..<a.n {
            let words = await OriginalWords.of(v, in: a)
            XCTAssertEqual(words.isEmpty, a.bsb[v].isEmpty, a.label(v))
            if !words.isEmpty, words.allSatisfy(\.otherEditionsOnly) {
                others.append(v)
                XCTAssertTrue(OriginalWords.note(words, a, v).hasPrefix("Some old manuscripts do not have this passage."))
            } else {
                XCTAssertFalse(words.contains(where: \.otherEditionsOnly), a.label(v))
            }
        }
        XCTAssertEqual(others, Array(verse("Mark.16.9", a)...verse("Mark.16.20", a)) + Array(verse("John.7.53", a)...verse("John.8.11", a)))
    }

    func testAWordInOneSenseDoesNotPassForTheWhole() async throws {
        let a = try await atlas()
        let provider = a.lemmas.key.firstIndex(of: "H7200N")!
        XCTAssertEqual(a.times(ofRoot: provider), 1)
        XCTAssertGreaterThan(a.timesInOtherSenses(ofRoot: provider), 1_000)
        XCTAssertEqual(OriginalWords.tally(times: 1, verses: 1, others: 1_300), "Once in this sense")
        XCTAssertEqual(OriginalWords.tally(times: 1, verses: 1, others: 0), "Once in the Bible")
        XCTAssertEqual(OriginalWords.tally(times: 216, verses: 194, others: 162), "216 times in this sense, in 194 verses")
        XCTAssertEqual(OriginalWords.tally(times: 3, verses: 1, others: 0), "3 times, in 1 verse")
    }

    // MARK: Keeping the reader's place

    @MainActor private func model(_ a: Atlas, _ d: UserDefaults) -> AppModel { AppModel(atlas: a, defaults: d) }

    private func fresh() -> UserDefaults {
        let name = "ReadTests-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return UserDefaults(suiteName: name)!
    }

    @MainActor func testTheWayBackAfterALink() async throws {
        let a = try await atlas()
        let app = model(a, fresh())
        let psalm = a.place(of: verse("Ps.23.1", a)), john = a.place(of: verse("John.10.11", a))
        app.open(psalm)
        XCTAssertTrue(app.trail.isEmpty, "choosing a chapter is not a way off")
        app.top = verse("Ps.23.4", a)
        app.open(verse: verse("John.10.11", a))
        XCTAssertEqual(app.trail.map(\.place), [psalm])
        app.open(verse: verse("John.10.14", a))
        XCTAssertEqual(app.trail.count, 1, "the same chapter is not another place")
        app.open(verse: verse("1Cor.13.4", a))
        app.goBack()
        XCTAssertEqual(app.place, john)
        app.goBack()
        XCTAssertEqual(app.place, psalm)
        XCTAssertEqual(app.arrival, .init(verse: verse("Ps.23.4", a), quiet: true))
        XCTAssertTrue(app.trail.isEmpty)

        app.open(found: john)
        app.turn(1)
        XCTAssertEqual(app.trail.count, 1, "one turn may be a slip")
        app.turn(1)
        XCTAssertTrue(app.trail.isEmpty)
    }

    @MainActor func testTheLineIsKeptWhenTurningBackAndBetweenVisits() async throws {
        let a = try await atlas(), d = fresh()
        let app = model(a, d)
        let v = verse("John.3.16", a)
        app.open(a.place(of: v))
        app.top = v
        app.turn(1)
        XCTAssertNil(app.arrival)
        app.turn(-1)
        XCTAssertEqual(app.arrival, .init(verse: v, quiet: true))
        app.keepTop()
        XCTAssertEqual(model(a, d).arrival, .init(verse: v, quiet: true))
        app.top = verse("John.3.1", a)
        app.keepTop()
        XCTAssertNil(model(a, d).arrival, "a chapter's start is its title")
        app.turn(1)
        XCTAssertNil(model(a, d).arrival)
    }

    func testLanguagesInPlainWords() async throws {
        let a = try await atlas()
        for (key, name) in [
            ("G0001G", "Greek"), ("G0003", "Hebrew, written in Greek letters"), ("G0005", "Aramaic, written in Greek letters"),
            ("G0239", "Greek, from Hebrew"), ("G0964", "Aramaic or Hebrew, written in Greek letters"), ("G4521", "Greek, from Aramaic or Hebrew"),
            ("H0001G", "Hebrew"), ("H0002", "Aramaic"),
        ] {
            XCTAssertEqual(a.language(ofRoot: a.lemmas.key.firstIndex(of: key)!), name)
        }
    }

    func testEverySourceUsedIsCredited() async throws {
        let a = try await atlas()
        for used in UsedSources.all {
            let s = try XCTUnwrap(a.meta.sources.first { $0.id == used.id }, used.id)
            XCTAssertFalse(s.attribution.isEmpty || s.license.isEmpty)
            XCTAssertNotNil(URL(string: s.homepage))
            XCTAssertEqual(UsedSources.licensePage(s.license) != nil, s.license.contains("CC BY"), used.id)
        }
    }
}
