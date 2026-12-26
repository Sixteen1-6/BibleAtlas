import SwiftUI
import XCTest
@testable import BibleAtlas

/// The study notes, customs and dictionaries as a reader meets them.
@MainActor final class StudyPageTests: PageTestCase {
    func testNothingShowsBeforeTheNotice() async throws {
        Commentary.shared.close()
        _ = try await show(StudyNotesNote().page(593))
        _ = try await find("Bible scholars wrote notes on this verse")
        XCTAssertFalse(isThere("placed his hand"))
        try await press("Show the notes")
        _ = try await find(NoticeWords.title[0])
        try await Task.sleep(for: .milliseconds(900))
        try await press("Next")
        _ = try await find(NoticeWords.title[1])
        try await Task.sleep(for: .milliseconds(900))
        try await press(NoticeWords.done(review: false))
        _ = try await find("placed his hand")
        XCTAssertTrue(Commentary.shared.isOpen)
    }

    func testAPassageNoteOpensInItsPlace() async throws {
        Commentary.shared.finish()
        _ = try await show(StudyNotesNote().page(593))
        _ = try await find("Trusting in the Lord")
        XCTAssertFalse(isThere("Isaac's marriage to Rebekah"))
        try await press("About verses 1–67")
        _ = try await find("Isaac's marriage to Rebekah")
    }

    func testALongCustomIsReadInFull() async throws {
        Commentary.shared.finish()
        _ = try await show(CustomsNote().page(593))
        _ = try await find("The most intelligent and faithful servant")
        XCTAssertFalse(isThere("peculiar to the patriarchs"))
        try await press("Read all")
        _ = try await find("peculiar to the patriarchs")
        try await press("Show less")
        _ = try await find("Read all")
    }

    func testFromAVerseToAnEntryAndOnToTheOtherDictionary() async throws {
        Commentary.shared.finish()
        _ = try await show(DictionaryNote().page(1960))
        try await press("Quails, Easton")
        _ = try await find("The Israelites were twice relieved")
        try await press("Also in Smith's Bible Dictionary")
        _ = try await find("There can be no doubt")
        // By its whole name: Easton's page, with a key like it, is still leaving.
        try await press("Read on in, Smith's Bible Dictionary")
        _ = try await find("Jerusalem")
        try await press("Manna")
        _ = try await find("The most important passages of the Old Testament on this topic")
    }

    /// The longest entry there is, from the tap to its words set on the screen.
    func testTheLongestEntryIsUpAtOnce() async throws {
        Commentary.shared.finish()
        let a = try await AtlasTests.atlas(), books = try OldDictionary.index.get().books
        var longest = (size: 0, slug: "", book: books[0])
        for b in books {
            for r in try OldDictionary.names(of: b) {
                let n = try OldDictionary.entry(r.slug, in: b, a).text.reduce(0) { $0 + $1.reduce(0) { $0 + $1.length } }
                if n > longest.size { longest = (n, r.slug, b) }
            }
        }
        _ = try await show(EmptyView())
        let from = ContinuousClock.now
        let e = try OldDictionary.entry(longest.slug, in: longest.book, a)
        let words = VStack { ForEach(e.text.indices, id: \.self) { StudyWords(words: WriterText.set(e.text[$0], cut: false)) } }
        let size = UIHostingController(rootView: words).sizeThatFits(in: CGSize(width: 350, height: CGFloat.infinity))
        let took = Double((ContinuousClock.now - from).components.attoseconds) / 1e15
        print(String(format: "SPEED the longest entry (%@, %d letters, %.0f points tall): %.1f ms", longest.slug, longest.size, size.height, took))
        XCTAssertLessThan(took, 300)
    }

    func testALetterAndItsNames() async throws {
        _ = try await show(DictionaryBookPage(book: try OldDictionary.index.get().books[0]))
        try await press("Q")
        _ = try await find("entries under Q")
        _ = try await find("Quails")
    }

    /// A verse named in a note opens on the page; a page elsewhere is left to the phone.
    func testAVerseInANoteOpens() async throws {
        struct Probe: View {
            let got: (OpenURLAction) -> Void
            @Environment(\.openURL) private var open
            var body: some View { Color.clear.onAppear { got(open) } }
        }
        var action: OpenURLAction?
        let app = try await show(Probe { action = $0 }.opensVerses())
        for _ in 0..<40 where action == nil { try await Task.sleep(for: .milliseconds(50)) }
        try XCTUnwrap(action)(WriterText.url(1449))
        XCTAssertEqual(app.place, app.atlas.place(of: 1449))
        XCTAssertEqual(app.arrival?.verse, 1449)
    }
}
