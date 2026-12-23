import SwiftUI
import XCTest
@testable import BibleAtlas

/// The More key's list: the site's notes in the site's order, and how they are set out.
@MainActor final class NotesTests: PageTestCase {
    /// Every extra of the site that is a note here: id, title, level, and whether
    /// it is commentary (web/src/ui/extras/*.extra.tsx, by their order and then their id).
    private static let site: [(String, String, Depth, Bool)] = [
        // The site's Layers key, which stands on the verse itself, before the extras.
        ("layers", "Layers of meaning", .simple, true),
        ("quotes", "Quotations", .simple, false),
        ("hard-verses", "Often asked", .study, true),
        ("prophecies", "Prophecy and fulfilment", .simple, false),
        ("hard-passages", "Hard passages", .deep, false),
        ("figures", "How it is written", .deep, true),
        ("structure", "How it is built", .deep, true),
        ("aramaic", "Aramaic and Hebrew", .simple, false),
        ("patterns", "Patterns", .deep, true),
        ("seen", "Seen in the words", .deep, true),
        ("readings", "Two readings", .study, false),
        ("parallels", "Parallel passages", .simple, false),
        ("tours", "Guided tour", .simple, false),
        ("people", "People", .study, false),
        ("wordplay", "Wordplay", .simple, true),
        ("grammar", "Word choice", .deep, false),
        ("ask", "Ask the Bible", .study, false),
        ("peshitta", "Syriac translation", .deep, false),
        ("dictionary", "Old Bible dictionaries", .study, true),
        ("notes", "Study notes", .study, true),
        ("customs", "Life in Bible times", .study, true),
    ]

    func testTheNotesAreTheSitesInItsOrder() {
        XCTAssertEqual(VerseNotes.all.map(\.id), Self.site.map(\.0))
        for (n, s) in zip(VerseNotes.all, Self.site) {
            XCTAssertEqual(n.title, s.1, s.0)
            XCTAssertEqual(n.depth, s.2, s.0)
            XCTAssertEqual(n.isCommentary, s.3, s.0)
        }
        XCTAssertEqual(NoteGroup.allCases.map(\.name), ["In the Bible", "The words", "People and times", "From writers"])
    }

    private struct Fake: VerseNote {
        let id: String
        var depth = Depth.simple, group = NoteGroup.bible, isCommentary = false
        /// The level at which it has something to say on verse 7.
        var says = Depth.simple
        var title: String { id.capitalized }
        func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? { v == 7 && depth >= says ? "\(id) at \(depth.name)" : nil }
        func page(_ v: Int) -> AnyView { AnyView(EmptyView()) }
    }

    func testTheStrongestComeFirstAndNoGroupIsEmpty() async throws {
        let a = try await AtlasTests.atlas()
        let finder = MoreFinder(notes: [
            Fake(id: "one"), Fake(id: "word", group: .words), Fake(id: "two"), Fake(id: "three"), Fake(id: "echo", says: .study),
            Fake(id: "note", depth: .study, group: .writers, isCommentary: true), Fake(id: "late", depth: .deep, group: .words),
        ])
        let simple = await finder.find(7, depth: .simple, in: a)
        XCTAssertEqual(simple.lead.map(\.id), ["one", "two"])
        XCTAssertEqual(simple.groups.map(\.group), [.bible, .words])
        XCTAssertEqual(simple.groups.map { $0.rows.map(\.id) }, [["three"], ["word"]])
        // What is deeper is by itself, each at the first level that has something to say.
        XCTAssertEqual(simple.deeper.map(\.depth), [.study, .deep])
        XCTAssertEqual(simple.deeper.map { $0.rows.map(\.line) }, [["echo at Study", "note at Study"], ["late at Deep"]])

        let study = await finder.find(7, depth: .study, in: a)
        XCTAssertEqual(study.groups.map { $0.rows.map(\.id) }, [["three", "echo"], ["word"], ["note"]])
        XCTAssertEqual(study.lead.first?.line, "one at Study")
        XCTAssertEqual(study.deeper.map(\.depth), [.deep])

        let deep = await finder.find(7, depth: .deep, in: a)
        XCTAssertTrue(deep.deeper.isEmpty)
        let none = await finder.find(8, depth: .deep, in: a)
        XCTAssertTrue(none.lead.isEmpty && none.groups.isEmpty && none.deeper.isEmpty)
        // Kept for the next time, and at hand without waiting.
        XCTAssertNotNil(finder.kept(7, .study))
        XCTAssertNil(finder.kept(9, .study))
    }

    func testATitleIsNotSaidTwice() {
        func name(_ title: String, _ line: String) -> String? { NoteRow(id: "x", title: title, line: line, group: .words).name }
        XCTAssertNil(name("People", "People: Isaiah"))
        XCTAssertNil(name("Old Bible dictionaries", "In old Bible dictionaries"))
        XCTAssertNil(name("Study notes", "A study note on this verse"))
        XCTAssertNil(name("Life in Bible times", "In Bible times: Swaddling Clothes Manger Inn"))
        XCTAssertEqual(name("Quotations", "Quoting Isaiah 40:3"), "Quotations")
    }

    /// One other passage that a verse is both quoted and fulfilled in is one row, and only
    /// when the two lines name the same one.
    func testAQuotationAndItsFulfilmentAreOneRow() async throws {
        XCTAssertEqual(VerseMore.one("Quoted in Matthew 1:23", "Fulfilled in Matthew 1:23"), "Quoted and fulfilled in Matthew 1:23")
        XCTAssertNil(VerseMore.one("Quoted in Matthew 1:23", "Fulfilled in Luke 1:31"))
        XCTAssertNil(VerseMore.one("Quoted in Matthew 1:2", "Fulfilled in Matthew 1:23"))
        XCTAssertNil(VerseMore.one("Quoting Isaiah 7:14", "Fulfilled in Isaiah 7:14"))
        let a = try await AtlasTests.atlas(), isaiah = a.verse(Place(book: 22, chapter: 7), 14)
        let more = await MoreFinder(notes: VerseNotes.all).find(isaiah, depth: .simple, in: a), rows = more.lead + more.groups.flatMap(\.rows)
        XCTAssertEqual(rows.map(\.id), ["quotes", "tours", "layers"])
        XCTAssertEqual(rows.first?.line, "Quoted and fulfilled in Matthew 1:23")
    }

    /// The best known verses with no note at Simple open on their strongest link.
    func testNoVerseOpensEmpty() async throws {
        let a = try await AtlasTests.atlas(), finder = MoreFinder(notes: VerseNotes.all)
        for (b, c, n) in [(42, 3, 16), (44, 8, 28), (49, 4, 13), (19, 3, 5)] {
            let v = a.verse(Place(book: b, chapter: c), n), more = await finder.find(v, depth: .simple, in: a)
            XCTAssertTrue(more.lead.isEmpty && more.groups.isEmpty, a.label(v))
            let link = try XCTUnwrap(more.link, a.label(v)), all = await VerseLinks.of(v, depth: .simple, in: a).all
            XCTAssertEqual(link.verse, all.first?.verse, a.label(v))
            XCTAssertFalse(more.steps(past: .simple).isEmpty, a.label(v))
            // A deeper level adds to it, and takes nothing away.
            let study = await finder.find(v, depth: .study, in: a)
            XCTAssertTrue(study.link != nil || !study.lead.isEmpty, a.label(v))
        }
    }

    /// The page that is gone back to is as far down as it was, with what was unfolded on it.
    func testTheWayBackIsToTheSamePlace() async throws {
        Commentary.shared.finish()
        let (app, window) = try await shown()
        defer { window.isHidden = true }
        let isaiah = app.atlas.verse(Place(book: 22, chapter: 7), 14)
        app.open(app.atlas.place(of: isaiah))
        app.open(note: "layers", on: isaiah)
        try await press("See all 7 layers")
        _ = try await find("Plain meaning")
        func scrolls(_ v: UIView) -> [UIScrollView] { ((v as? UIScrollView).map { [$0] } ?? []) + v.subviews.flatMap(scrolls) }
        /// The page is the longest thing on the screen but the text.
        func page() -> UIScrollView? { scrolls(window).filter { $0.contentSize.height > 2000 && $0.window != nil }.last }
        try await drawn()
        let down = CGPoint(x: 0, y: 1500), before = try XCTUnwrap(page())
        before.setContentOffset(down, animated: false)
        try await drawn()
        XCTAssertEqual(before.contentOffset.y, down.y, accuracy: 1)
        app.open(verse: 0)
        try await drawn()
        app.goBack()
        try await until("the page is not where it was") { page().map { $0 !== before && abs($0.contentOffset.y - down.y) < 2 } ?? false }
        XCTAssertFalse(isThere("See all 7 layers"))
    }

    /// From its mark in the text a note leads back to the text, as it was before.
    func testBackFromAMarkIsTheText() async throws {
        let (app, window) = try await shown()
        defer { window.isHidden = true }
        let isaiah = app.atlas.verse(Place(book: 22, chapter: 7), 14)
        app.open(app.atlas.place(of: isaiah))
        try await drawn()
        for lit in [false, true] {
            if lit { app.tap(isaiah) }
            app.open(note: "layers", on: isaiah)
            try await until("the note was not opened") { app.ways[.more]?.path == [.note("layers", at: .simple)] }
            try await drawn()
            try await press("Back")
            try await until("the text did not come back") { app.tab == .read }
            XCTAssertEqual(app.focus, lit ? isaiah : nil)
            try await drawn()
        }
    }

    /// A verse followed from a page about the whole chapter leads back to that page, in the same chapter too.
    func testAVerseFromAChaptersPageLeadsBackToIt() async throws {
        let (app, window) = try await shown()
        defer { window.isHidden = true }
        let psalm = Place(book: 18, chapter: 119), first = app.atlas.verses(in: psalm).lowerBound
        app.open(psalm)
        try await drawn()
        for (note, p, v) in [("wordplay", psalm, first + 96), ("aramaic", Place(book: 26, chapter: 3), first)] {
            app.open(p)
            app.open(chapterNote: note, on: p)
            try await until("the page was not opened") { app.chapterWay != nil }
            app.open(verse: v)
            XCTAssertNil(app.sheet)
            XCTAssertEqual(app.trail.last?.note, note)
            app.goBack()
            XCTAssertEqual(app.place, p)
            XCTAssertEqual(app.sheet, .chapter(note, p))
            app.sheet = nil
            try await drawn()
        }
    }

    func testTheNamesOfWhatIsDeeper() {
        XCTAssertEqual(VerseMore.list(["A"]), "A")
        XCTAssertEqual(VerseMore.list(["A", "B", "C", "D"]), "A, B, C and D")
        XCTAssertEqual(VerseMore.list(["A", "B", "C", "D", "E"]), "A, B, C and 2 more")
    }

    /// A verse opened from a note's page leads back to that page, as deep as it was taken.
    func testTheWayBackIsToTheSameNote() async throws {
        let (app, window) = try await shown()
        defer { window.isHidden = true }
        let a = app.atlas, matthew = a.verse(Place(book: 39, chapter: 3), 3)
        app.open(a.place(of: matthew))
        app.open(note: "quotes", on: matthew)
        XCTAssertEqual(app.focus, matthew)
        XCTAssertEqual(app.tab, .more)
        try await until("the note was not opened") { app.ways[.more]?.path == [.note("quotes", at: .simple)] }
        XCTAssertNil(app.stays[matthew]?.way)
        app.open(verse: 0)
        XCTAssertEqual(app.stays[matthew]?.way?.path, [.note("quotes", at: .simple)])
        try await drawn()
        app.goBack()
        XCTAssertEqual(app.focus, matthew)
        XCTAssertEqual(app.tab, .more)
        try await until("the note did not come back") { app.ways[.more]?.path == [.note("quotes", at: .simple)] }
        // The key that is lit goes back to the list.
        app.go(.more)
        try await until("the list did not come back") { app.ways[.more]?.path == [] }
        // From the page again, with More already open once.
        app.go(.read)
        try await drawn()
        app.open(note: "quotes", on: matthew)
        try await until("the note was not opened again") { app.ways[.more]?.path.count == 1 }
    }

    /// Nothing opened by name changes the level of the whole app.
    func testANoteFromADeeperLevelLeavesTheLevelAlone() async throws {
        let (app, window) = try await shown()
        defer { window.isHidden = true }
        let john = app.atlas.verse(Place(book: 42, chapter: 3), 16)
        app.open(app.atlas.place(of: john))
        app.tap(john)
        app.stays[john, default: .init()].way = Way(path: [.note("notes", at: .study)])
        app.go(.more)
        try await until("the note was not opened") { app.ways[.more]?.path.count == 1 }
        XCTAssertEqual(app.depth, .simple)
        XCTAssertFalse(app.shows(.words))
    }

    /// What the bar says there is, the map has: every link and every kind of it.
    func testTheBarsCountIsTheMaps() async throws {
        let a = try await AtlasTests.atlas()
        for d in Depth.allCases {
            for v in stride(from: 5, to: a.n, by: 617) {
                let n = await VerseCounts.of(v, tabs: [.links], depth: d, in: a).links, map = await VerseLinks.of(v, depth: d, in: a)
                XCTAssertEqual(n, map.all.count, a.label(v))
                XCTAssertEqual(Set(map.all.map(\.verse)).count, n, a.label(v))
                XCTAssertEqual(VerseLinks.steps(map.all, .max, kinds: map.kinds).links.count, n, a.label(v))
            }
        }
    }

    /// Under a chapter's title: when it happened, and for the few that have one a line of their own.
    func testTheLinesOfAChapter() async throws {
        let a = try await AtlasTests.atlas()
        await PageNotes.shared.load(a)
        XCTAssertEqual(PageNotes.shared.lines.count, 24)
        XCTAssertEqual(PageNotes.shared.lines[Place(book: 18, chapter: 119)]?.note, "wordplay")
        XCTAssertEqual(PageNotes.shared.lines[Place(book: 26, chapter: 3)]?.note, "aramaic")
        for l in PageNotes.shared.lines.values { XCTAssertTrue(VerseNotes.note(l.note) is any ChapterNote) }
        // At Deep most chapters have an outline too, and one line stands for both.
        func ids(_ b: Int, _ c: Int, _ d: Depth) -> [String] { PageNotes.shared.notes(on: Place(book: b, chapter: c), depth: d, in: a).map(\.note) }
        XCTAssertEqual(ids(18, 119, .study), ["wordplay"])
        XCTAssertEqual(ids(18, 119, .deep), ["wordplay", "grammar"])
        XCTAssertEqual(ids(44, 12, .study), [])
        XCTAssertEqual(ids(44, 12, .deep), ["grammar"])
    }

    private func shown() async throws -> (AppModel, UIWindow) {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "NotesTests"))
        defaults.removePersistentDomain(forName: "NotesTests")
        let app = AppModel(atlas: try await AtlasTests.atlas(), defaults: defaults)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: RootView().environment(app).environment(Player.shared))
        window.isHidden = false
        self.window = window
        return (app, window)
    }

    /// The screen has to have been drawn between two taps, as it is under a thumb.
    private func drawn() async throws { try await Task.sleep(for: .milliseconds(300)) }

    private func until(_ what: String, _ done: () -> Bool) async throws {
        for _ in 0..<200 { if done() { return }; try await Task.sleep(for: .milliseconds(50)) }
        XCTFail(what)
    }
}
