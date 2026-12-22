import SwiftUI
import XCTest
@testable import BibleAtlas

/// The More key's list: the site's notes in the site's order, and how they are set out.
@MainActor final class NotesTests: XCTestCase {
    /// Every extra of the site that is a note here: id, title, level, and whether
    /// it is commentary (web/src/ui/extras/*.extra.tsx, by their order and then their id).
    private static let site: [(String, String, Depth, Bool)] = [
        // The site's Layers key, which stands on the verse itself, before the extras.
        ("layers", "Layers of meaning", .simple, true),
        ("quotes", "Quotations", .simple, false),
        ("hard-verses", "Often asked", .study, true),
        ("prophecies", "Prophecy and fulfilment", .simple, false),
        ("hard-passages", "Hard passages", .deep, false),
        ("aramaic", "Aramaic and Hebrew", .simple, false),
        ("readings", "Two readings", .study, false),
        ("parallels", "Parallel passages", .simple, false),
        ("people", "People", .study, false),
        ("wordplay", "Wordplay", .simple, true),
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
        XCTAssertEqual(name("Quotations", "Quoting Isaiah 40:3"), "Quotations")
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
    }

    private func shown() async throws -> (AppModel, UIWindow) {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "NotesTests"))
        defaults.removePersistentDomain(forName: "NotesTests")
        let app = AppModel(atlas: try await AtlasTests.atlas(), defaults: defaults)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: RootView().environment(app).environment(Player.shared))
        window.isHidden = false
        return (app, window)
    }

    /// The screen has to have been drawn between two taps, as it is under a thumb.
    private func drawn() async throws { try await Task.sleep(for: .milliseconds(300)) }

    private func until(_ what: String, _ done: () -> Bool) async throws {
        for _ in 0..<200 { if done() { return }; try await Task.sleep(for: .milliseconds(50)) }
        XCTFail(what)
    }
}
