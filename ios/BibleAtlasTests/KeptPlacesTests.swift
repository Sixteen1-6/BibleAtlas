import SwiftUI
import XCTest
@testable import BibleAtlas

/// Every page that a verse is followed from is there again as it was left: as far down,
/// with what was open on it, and under its own key of the bar.
@MainActor final class KeptPlacesTests: PageTestCase {
    private var john = 0

    /// The app at a verse, on one of its keys.
    private func at(_ tab: VerseTab, _ path: [VerseStep] = [], of osis: String = "John.3.16", _ depth: Depth = .study) async throws -> AppModel {
        let (app, _) = try await shown()
        app.depth = depth
        john = try XCTUnwrap(app.atlas.verse(osis: osis))
        app.open(app.atlas.place(of: john))
        app.tap(john)
        if !path.isEmpty { app.stays[john, default: .init()].way = Way(path: path, tab: tab) }
        app.go(tab)
        try await drawn()
        return app
    }

    private func world(_ a: Atlas) async throws -> WordAt {
        let words = await a.words(of: john), w = try XCTUnwrap(words.first { $0.root.map { a.lemmas.word[$0] } == "κόσμος" })
        return WordAt(root: w.root!, verse: john, pos: w.id)
    }

    /// Words of John 3:16, open at these pages of its word for "world".
    private func words(_ path: (WordAt) -> [VerseStep]) async throws -> AppModel {
        let app = try await at(.read), way = path(try await world(app.atlas))
        app.stays[john, default: .init()].way = Way(path: way, tab: .words)
        app.go(.words)
        try await until("the pages were not opened") { app.ways[.words]?.path == way }
        try await drawn()
        return app
    }

    private func question(_ title: String) async throws -> VerseStep {
        let titles = await AskBook.titles()
        return .ask(.asked(.question(try XCTUnwrap(titles?.questions.firstIndex { $0.title == title }))))
    }

    private func scrolls(_ v: UIView) -> [UIScrollView] { ((v as? UIScrollView).map { [$0] } ?? []) + v.subviews.flatMap(scrolls) }

    /// The page on top: of those the reader can see, the one drawn last that has somewhere to go.
    private func page() -> UIScrollView? {
        var top: UIViewController = window.rootViewController!
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        return scrolls(top.view).filter { s in
            var v: UIView? = s
            while let x = v { if x.isHidden || x.alpha == 0 { return false }; v = x.superview }
            return s.window != nil && s.contentSize.height > s.bounds.height + 40 && s.bounds.height > 300
        }.last
    }

    private func y(_ words: String) -> CGFloat? { said().first { $0.accessibilityLabel?.contains(words) == true }?.accessibilityFrame.minY }

    private func scroll(to y: CGFloat) async throws {
        let p = try XCTUnwrap(page())
        p.setContentOffset(CGPoint(x: 0, y: y), animated: false)
        try await drawn()
        XCTAssertEqual(try XCTUnwrap(page()).contentOffset.y, y, accuracy: 1)
    }

    /// Follows a verse and comes back: what was at one height on the screen is there again.
    private func followAndBack(_ app: AppModel, _ words: String, to v: Int = 0) async throws {
        let was = try XCTUnwrap(y(words), words)
        app.open(verse: v)
        try await drawn()
        app.goBack()
        try await until("\(words) is not where it was: \(String(describing: y(words))), not \(was)") { y(words).map { abs($0 - was) < 3 } ?? false }
    }

    func testEchoesComeBackUnfoldedAndAtTheSameRow() async throws {
        let app = try await words { [.deeper(.study($0)), .deeper(.echoes($0))] }
        try await press("Show 20 more")
        try await until("no more echoes") { !isThere("Show 20 more") }
        try await scroll(to: 1200)
        let row = try XCTUnwrap(said().filter { $0.accessibilityFrame.minY > 200 }.compactMap(\.accessibilityLabel).first { $0.contains("also") })
        try await followAndBack(app, row)
        // The word's own page is still under it.
        XCTAssertEqual(app.ways[.words]?.path.count, 2)
    }

    func testAWordsOwnPageComesBackWhereItWas() async throws {
        let app = try await words { [.deeper(.study($0))] }
        _ = try await find("Where it appears")
        try await drawn()
        try await scroll(to: 500)
        try await followAndBack(app, "Definition")
    }

    func testAnAnswerOfAskComesBackAsItWas() async throws {
        let app = try await at(.more, [.note("ask", at: .study), question("Why did Jesus come?")], of: "Isa.53.5")
        try await press("read the whole verse")
        _ = try await find("show the part")
        try await scroll(to: 700)
        let row = try XCTUnwrap(said().filter { $0.accessibilityFrame.minY > 150 }.compactMap(\.accessibilityLabel).first)
        try await followAndBack(app, row)
        // Up again, once it has settled.
        try await Task.sleep(for: .seconds(1.6))
        try await scroll(to: 0)
        XCTAssertTrue(isThere("show the part"))
    }

    /// The list of every verse of an answer: hundreds of keys under their books.
    func testTheVersesOfAnAnswerComeBackWhereTheyWere() async throws {
        let app = try await at(.more, [.note("ask", at: .study), question("Why did Jesus come?")], of: "Isa.53.5")
        _ = try await find("read the whole verse")
        for _ in 0..<12 where !isThere("See all") { try await scrollOn() }
        try await press("See all")
        _ = try await find("Genesis")
        try await drawn()
        for _ in 0..<40 where !isThere("Galatians 2:20") { try await scrollOn() }
        try await press("Galatians 2:20")
        try await drawn()
        try await followAndBack(app, "I have been crucified")
    }

    private func scrollOn() async throws {
        let p = try XCTUnwrap(page())
        p.setContentOffset(CGPoint(x: 0, y: min(p.contentOffset.y + 500, p.contentSize.height - p.bounds.height + p.adjustedContentInset.bottom)), animated: false)
        try await Task.sleep(for: .milliseconds(120))
    }

    /// A page belongs to its key: More does not open on a page of Words. Nor does a verse that is tapped anew.
    func testAKeyOpensOnItsOwnPagesOnly() async throws {
        let app = try await words { [.deeper(.study($0)), .deeper(.verses($0))] }, way = app.ways[.words]?.path
        app.open(verse: john + 3)
        try await drawn()
        app.goBack()
        app.go(.more)
        try await drawn()
        XCTAssertEqual(app.ways[.more]?.path, [])
        app.go(.words)
        try await until("the list did not come back") { app.ways[.words]?.path == way }

        app.open(verse: john + 3)
        try await drawn()
        app.tap(john)
        for t in [VerseTab.more, .words] {
            app.go(t)
            try await drawn()
            XCTAssertEqual(app.ways[t]?.path, [], "\(t)")
        }
    }

    /// The key above the bar does not lead to the verse that is lit already.
    func testTheWayBackIsNotToTheVerseItself() async throws {
        let app = try await at(.links)
        app.open(verse: john + 3)
        XCTAssertEqual(app.back?.focus, john)
        app.tap(john)
        XCTAssertNil(app.back)
        app.closeVerse()
        XCTAssertEqual(app.back?.focus, john)
    }

    /// On a tour, a link that is followed leads back to where it was, and only then to the tour.
    func testALinkFollowedOnATourLeadsBackFirst() async throws {
        let (app, _) = try await shown()
        app.closeVerse()
        let a = app.atlas, one = try XCTUnwrap(a.verse(osis: "John.1.29")), two = try XCTUnwrap(a.verse(osis: "Isa.53.5"))
        // More often than the way back is long.
        for _ in 0..<12 {
            app.read(one, from: .tour)
            XCTAssertNotEqual(app.trail.last?.isAway, true)
            XCTAssertEqual(app.around.home, .tour)
            app.open(verse: two)
            XCTAssertEqual(app.back?.focus, one)
            XCTAssertEqual(app.back?.isAway, true)
            app.goBack()
            XCTAssertEqual(app.focus, one)
            XCTAssertNotEqual(app.trail.last?.isAway, true)
            app.open(verse: two)
            app.goBack()
        }
        app.open(verse: two)
        try await drawn()
        XCTAssertTrue(isThere("Back to John 1:29"))
        XCTAssertFalse(isThere("Back to the tour"))
        app.goBack()
        _ = try await find("Back to the tour")
    }

    func testAWritersWholeNoteIsHis() async throws {
        Commentary.shared.finish()
        let app = try await at(.writers, of: "John.1.29", .deep)
        _ = try await find("The Church Fathers")
        XCTAssertFalse(isThere("John Calvin"))
        app.go(.more)
        try await drawn()
        // Calvin, as the link in Word choice asks for him.
        let calvin = try XCTUnwrap(WriterWork.all.firstIndex { "\($0)".contains("Calvin") })
        app.stays[john, default: .init()].writer = calvin
        app.go(.writers)
        _ = try await find("John Calvin")
        XCTAssertNil(app.stays[john]?.writer)
    }

    func testAPageOfDeepComesBackWithItsPartsOpen() async throws {
        Commentary.shared.finish()
        let app = try await at(.more, [.note("patterns", at: .deep)], of: "Gen.2.4", .deep)
        try await press("Show all 13 verses")
        try await until("the verses were not shown") { !isThere("Show all 13 verses") }
        try await drawn()
        try await scroll(to: 900)
        let row = try XCTUnwrap(said().filter { $0.accessibilityFrame.minY > 150 }.compactMap(\.accessibilityLabel).first)
        try await followAndBack(app, row, to: 5000)
        XCTAssertFalse(isThere("Show all 13 verses"))
    }

    /// The pages over the links are the app's own, not the small app's in the guide, and
    /// a list in them opens at the row that was followed.
    func testAListOverTheLinksOpensAtItsRow() async throws {
        let app = try await at(.links)
        try await drawn()
        try await press("Why linked")
        try await press("θεός")
        try await press("Its 1,154 verses")
        _ = try await find("Matthew 1:23")
        try await drawn()
        for _ in 0..<8 { try await scrollOn() }
        let row = try XCTUnwrap(said().filter { $0.accessibilityFrame.minY > 300 }.compactMap(\.accessibilityLabel).first { $0.contains(":") })
        try await press(row)
        try await until("the verse was not opened") { app.focus != john }
        XCTAssertNotNil(app.walks[john])
        XCTAssertTrue(GuideStage.model(GuideScene(verse: "John.3.16", tab: .links, depth: .study), app.atlas).walks.isEmpty)
        try await drawn()
        try await drawn()
        app.goBack()
        try await until("the list is not at \(row)") { y(row).map { $0 > 100 && $0 < 800 } ?? false }
    }

    /// The verse the reader is on is no key among the two that are linked, and following it from a list keeps the pages.
    func testTheVerseItselfDoesNotLoseThePages() async throws {
        let app = try await at(.links)
        try await drawn()
        try await press("Why linked")
        let here = try await find("John 3:16, For God so loved")
        XCTAssertFalse(here.accessibilityTraits.contains(.button))
        let shared = try XCTUnwrap(said().compactMap(\.accessibilityLabel).first { $0.hasPrefix("Romans 5:8: ") || $0.contains("Romans 5:8: “") })
        XCTAssertFalse(shared.contains(",”"), shared)
        window.rootViewController?.presentedViewController?.dismiss(animated: false)
        try await drawn()
    }

    /// An example under Paths is read from its top, and another verse is still joined to the reader's own.
    func testAnExampleOfPathsIsReadFromItsTop() async throws {
        let app = try await at(.links)
        try await drawn()
        try await press("Paths")
        _ = try await find("Or try")
        try await drawn()
        let p = try XCTUnwrap(page())
        try await scroll(to: p.contentSize.height - p.bounds.height)
        let e = Road.examples[0]
        try await press(e.name)
        try await until("the answer is not at its top") { page().map { $0 !== p && $0.contentOffset.y + $0.adjustedContentInset.top < 2 } ?? false }
        XCTAssertTrue(isThere(app.atlas.label(try XCTUnwrap(app.atlas.verse(osis: e.from)))))
        try await press("To another verse")
        _ = try await find("Old Testament")
        try await Task.sleep(for: .milliseconds(700))
        try await press("John 3")
        _ = try await find("Which verse of John 3?")
        let own = try await find("John 3:16")
        XCTAssertTrue(own.accessibilityTraits.contains(.notEnabled))
        window.rootViewController?.presentedViewController?.dismiss(animated: false)
        try await drawn()
    }

    /// Under a chapter's Word choice, the words of a verse open it, not its number alone.
    func testALineOfAChaptersOutlineIsOneKey() async throws {
        let (app, _) = try await shown()
        app.closeVerse()
        app.depth = .deep
        let p = Place(book: 0, chapter: 1)
        app.open(p)
        app.open(chapterNote: "grammar", on: p)
        let line = try await find("God blessed them")
        XCTAssertGreaterThan(line.accessibilityFrame.width, 200)
        XCTAssertGreaterThanOrEqual(line.accessibilityFrame.height, 44)
        XCTAssertTrue(line.accessibilityActivate())
        try await until("the verse was not opened") { app.sheet == nil }
        XCTAssertEqual(app.trail.last?.note, "grammar")
    }

    /// A verse opened from "Your verses and notes" leads back to that list, also when it was in focus before.
    func testAVerseOfTheReadersListLeadsBackToIt() async throws {
        let (app, _) = try await shown()
        app.closeVerse()
        let v = try XCTUnwrap(app.atlas.verse(osis: "John.3.16"))
        for _ in 0..<2 {
            app.sheet = .mine(.list)
            app.open(verse: v)
            XCTAssertNil(app.sheet)
            XCTAssertEqual(app.focus, v)
            XCTAssertEqual(app.back?.isList, true)
            app.goBack()
            XCTAssertEqual(app.sheet, .mine(.list))
        }
        app.sheet = nil
        try await drawn()
    }

    /// The guide's picture shows its own highlights and notes.
    func testThePictureHasItsColors() {
        var kept = MineKept()
        kept.highlights["John.3.16"] = .init(color: "#ffd34d", at: "2026-12-22")
        XCTAssertEqual(MineStore(picture: kept).colors, ["John.3.16": "#ffd34d"])
    }
}
