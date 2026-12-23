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
        app.keep()
        XCTAssertEqual(model(a, d).arrival, .init(verse: v, quiet: true))
        app.top = verse("John.3.1", a)
        app.keep()
        XCTAssertNil(model(a, d).arrival, "a chapter's start is its title")
        app.turn(1)
        XCTAssertNil(model(a, d).arrival)
    }

    // MARK: A verse in focus

    @MainActor func testATapPutsAVerseInFocus() async throws {
        let a = try await atlas()
        let app = model(a, fresh())
        let v = verse("John.3.16", a)
        app.open(a.place(of: v))
        XCTAssertNil(app.focus)
        app.tap(v)
        XCTAssertEqual(app.focus, v)
        XCTAssertEqual(app.tab, .read)
        app.tap(v + 1)
        XCTAssertEqual(app.focus, v + 1, "another verse takes over")
        app.tap(v + 1)
        XCTAssertNil(app.focus, "the same one lets go")

        app.tap(v)
        app.go(.links)
        app.turn(1)
        XCTAssertNil(app.focus)
        XCTAssertEqual(app.tab, .read)
        app.tap(verse("John.4.2", a))
        app.sheet = .books
        XCTAssertNil(app.focus)
        app.sheet = nil
        app.tap(verse("John.4.2", a))
        app.swiped(to: a.place(of: v))
        XCTAssertNil(app.focus)
    }

    @MainActor func testALinkFromAVerseIsInFocusAndLeadsBack() async throws {
        let a = try await atlas()
        let app = model(a, fresh())
        let v = verse("John.3.16", a), there = verse("Gen.22.12", a), near = verse("John.3.15", a)
        app.open(verse: v)
        XCTAssertNil(app.focus, "a verse that was searched for is only shown")
        app.tap(v)
        app.go(.links)
        app.open(verse: there)
        XCTAssertEqual(app.focus, there)
        XCTAssertEqual(app.tab, .read)
        app.goBack()
        XCTAssertEqual(app.focus, v)
        XCTAssertEqual(app.tab, .links, "back to the links it was followed from")
        app.open(verse: near)
        XCTAssertEqual(app.focus, near)
        XCTAssertEqual(app.trail.last?.focus, v, "a link in the same chapter leads back too")
        app.goBack()
        XCTAssertEqual(app.focus, v)
    }

    @MainActor func testReadingAloudDoesNotTakeAVerseAway() async throws {
        let a = try await atlas()
        let app = model(a, fresh())
        let v = verse("John.3.16", a)
        let three = a.place(of: v), four = a.chapter(three, step: 1)!, five = a.chapter(four, step: 1)!, six = a.chapter(five, step: 1)!
        app.open(three)
        app.tap(v)
        app.follow(from: three, to: four)
        app.follow(from: four, to: five)
        XCTAssertEqual(app.place, three)
        XCTAssertEqual(app.focus, v)
        app.closeVerse()
        XCTAssertEqual(app.place, five, "the page catches up when the verse is let go")
        app.follow(from: five, to: six)
        XCTAssertEqual(app.place, six, "and goes on with the reading")

        // A reader on another chapter is left alone, and so is one after the reading stopped.
        app.open(three)
        app.follow(from: six, to: a.chapter(six, step: 1))
        XCTAssertEqual(app.place, three)
        app.tap(v)
        app.follow(from: three, to: four)
        app.follow(from: four, to: nil)
        app.tap(v)
        XCTAssertNil(app.focus)
        XCTAssertEqual(app.place, three)
    }

    @MainActor func testAskingForOneDeeperPartLeavesTheLevelAlone() async throws {
        let a = try await atlas(), d = fresh()
        let app = model(a, d)
        let v = verse("John.3.16", a)
        app.tap(v)
        XCTAssertFalse(app.shows(.words) || app.shows(.writers))
        app.go(.words)
        app.go(.writers)
        XCTAssertEqual(app.tab, .writers)
        XCTAssertEqual(app.depth, .simple)
        XCTAssertTrue(app.shows(.words) && app.shows(.writers), "both stay in the bar of this verse")
        // A verse a writer named, and back to him.
        app.open(verse: verse("Gen.22.12", a))
        XCTAssertFalse(app.shows(.writers), "not on another verse")
        app.goBack()
        XCTAssertEqual(app.tab, .writers)
        app.tap(v + 1)
        XCTAssertFalse(app.shows(.words))
        XCTAssertEqual(model(a, d).depth, .simple)

        // The level itself is kept, and a way back never opens what it has since put away.
        app.depth = .deep
        XCTAssertEqual(model(a, d).depth, .deep)
        app.go(.writers)
        app.open(verse: verse("Gen.22.12", a))
        app.depth = .simple
        app.goBack()
        XCTAssertEqual(app.tab, .read)
    }

    @MainActor func testTheLitKeyGoesBackToTheStart() async throws {
        let a = try await atlas()
        let app = model(a, fresh())
        app.tap(verse("John.3.16", a))
        app.go(.more)
        let before = app.again
        app.go(.more)
        XCTAssertEqual(app.again, before + 1)
        app.go(.links)
        XCTAssertEqual(app.again, before + 1)
    }

    @MainActor func testAVerseFromAThemeLeadsBackToIt() async throws {
        let a = try await atlas()
        let app = model(a, fresh())
        let v = verse("John.3.16", a), there = verse("Ps.136.1", a)
        app.open(a.place(of: v))
        app.tap(v)
        app.go(.more)
        app.ways[.more] = Way(path: [.theme(3)], tab: .more)
        app.open(verse: there)
        XCTAssertEqual(app.focus, there, "the bar is about the verse that is shown")
        XCTAssertEqual(app.tab, .read)
        app.goBack()
        XCTAssertEqual(app.focus, v)
        XCTAssertEqual(app.tab, .more)
        XCTAssertEqual(app.stays[v]?.way?.path, [.theme(3)])
        XCTAssertEqual(app.stays[v]?.way?.tab, .more)
    }

    @MainActor func testAVerseFromASearchLeadsBackToIt() async throws {
        let a = try await atlas(), d = fresh()
        let app = model(a, d)
        let here = a.place(of: verse("John.1.1", a)), near = verse("John.1.14", a), far = verse("Isa.9.6", a)
        app.open(here)
        // From an answer: the verse arrives open, in the same chapter too, and the answer is a tap away.
        app.sheet = .search
        app.searching = LeftSearch(words: "who is jesus", question: "Who is Jesus?")
        app.open(verse: near)
        XCTAssertNil(app.sheet)
        XCTAssertEqual(app.focus, near)
        XCTAssertEqual(app.trail.last?.search?.question, "Who is Jesus?")
        app.goBack()
        XCTAssertEqual(app.sheet, .search)
        XCTAssertEqual(app.searchBack?.words, "who is jesus")
        XCTAssertEqual(app.searchBack?.question, "Who is Jesus?")
        XCTAssertEqual(app.place, here)
        XCTAssertNil(app.focus)
        // Another verse of the same answer, and the app closed by the phone meanwhile.
        app.searching = app.searchBack
        app.open(verse: far)
        XCTAssertEqual(app.focus, far)
        app.keep()
        let next = model(a, d)
        XCTAssertEqual(next.trail, app.trail)
        next.goBack()
        XCTAssertEqual(next.sheet, .search)
        XCTAssertEqual(next.searchBack?.words, "who is jesus")
        // Closed, the next search begins empty.
        next.sheet = nil
        XCTAssertNil(next.searchBack)
        // From another page nothing leads to a search.
        next.open(verse: far)
        XCTAssertNil(next.trail.last?.search)
    }

    @MainActor func testTheVerseAndTheWayBackAreKeptBetweenVisits() async throws {
        let a = try await atlas(), d = fresh()
        let app = model(a, d)
        let v = verse("John.3.16", a), there = verse("Rom.5.8", a)
        app.open(a.place(of: v))
        app.tap(v)
        app.go(.links)
        app.open(verse: there)
        app.keep()
        let next = model(a, d)
        XCTAssertEqual(next.place, a.place(of: there))
        XCTAssertEqual(next.focus, there)
        XCTAssertEqual(next.trail, app.trail)
        next.goBack()
        XCTAssertEqual(next.focus, v)
        XCTAssertEqual(next.tab, .links)
        next.go(.words)
        next.keep()
        XCTAssertEqual(model(a, d).tab, .words)
        next.closeVerse()
        next.keep()
        XCTAssertNil(model(a, d).focus)
        XCTAssertTrue(model(a, d).trail.isEmpty)
        // Something that is not a verse of its chapter is not taken up.
        d.set(try JSONEncoder().encode(["here": ["place": ["book": 42, "chapter": 3]]]), forKey: "verse")
        XCTAssertNil(model(a, d).focus)
    }

    func testTheVerseBarHoldsOnlyWhatIsThere() async throws {
        let a = try await atlas()
        let john = verse("John.3.16", a), none = verse("Matt.17.21", a)
        func open(_ d: Depth) -> [VerseTab] { VerseItems.order.filter { d >= $0.depth } }
        let full = VerseCounts(verse: john, links: 23, places: true, words: true, writers: 7)
        XCTAssertEqual(VerseItems(full, tabs: open(.simple)).tabs, [.read, .links, .places, .more])
        XCTAssertEqual(VerseItems(full, tabs: open(.study)).tabs, [.read, .links, .places, .words, .more])
        XCTAssertEqual(VerseItems(full, tabs: open(.deep)).tabs, [.read, .links, .places, .writers, .words, .more])
        XCTAssertEqual(VerseItems(VerseCounts(verse: none), tabs: open(.deep)).tabs, [.read, .more])

        let counts = await VerseCounts.of(john, tabs: open(.study), in: a)
        XCTAssertEqual(counts.links, a.links(of: john).count)
        XCTAssertTrue(counts.words)
        XCTAssertEqual(counts.writers, 0, "not looked up above its level")
        let left = await VerseCounts.of(none, tabs: open(.deep), in: a)
        XCTAssertFalse(left.has(.links) || left.has(.words))

        // Something slow: every key has its place at once and none moves after.
        var waiting = VerseItems(waitingFor: john, tabs: open(.deep))
        let tabs = waiting.tabs
        XCTAssertFalse(waiting.isReady(.links))
        XCTAssertTrue(waiting.isReady(.read))
        waiting.counts = VerseCounts(verse: john, links: 23)
        XCTAssertEqual(waiting.tabs, tabs)
        XCTAssertTrue(waiting.isReady(.links))
        XCTAssertFalse(waiting.isReady(.places))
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
            // One names its license without a version, so there is no page to lead to.
            XCTAssertEqual(UsedSources.licensePage(s.license) != nil, s.license.contains("CC BY") && s.license.contains("4.0"), used.id)
        }
    }
}
