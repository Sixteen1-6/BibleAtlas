// The photo widget: the order of the photos, making them small, following the folder,
// and what is shown. Every picture here is drawn on the spot, in a folder made for the test.

import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import WidgetKit
import XCTest
@testable import BibleAtlas

private struct Dice: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 {
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return s ^ (s >> 29)
    }
}

private func ids(_ n: Int) -> [UUID] { (0..<n).map { _ in UUID() } }

final class PhotoPlanTests: XCTestCase {
    private var g = Dice(s: 11)
    private func plan(_ all: [UUID], at hour: Int = 1000) -> PhotoPlan {
        var p = PhotoPlan()
        p.change(to: all, at: hour, using: &g)
        return p
    }

    func testEveryPhotoHasATurnBeforeAnyComesAgain() {
        for n in [1, 2, 3, 4, 7, 170, 500] {
            let all = ids(n), p = plan(all)
            let rounds = (0..<5).map { r in (0..<n).map { p.photo(at: 1000 + r * n + $0)! } }
            for r in rounds { XCTAssertEqual(Set(r), Set(all), "\(n)") }
            guard n > 1 else { continue }
            for (a, b) in zip(rounds, rounds.dropFirst()) { XCTAssertNotEqual(a.last, b.first, "\(n): none stays two hours") }
            if n > 6 {
                XCTAssertNotEqual(rounds[0], all, "mixed")
                XCTAssertNotEqual(rounds[0], rounds[1], "and mixed anew")
                XCTAssertNotEqual(rounds[1], rounds[2])
            }
        }
    }

    func testNoPhotos() {
        XCTAssertNil(plan([]).photo(at: 1000))
        var p = plan(ids(3))
        p.change(to: [], at: 1001, using: &g)
        XCTAssertNil(p.photo(at: 1001))
    }

    func testNothingChangesWhenTheFolderDidNot() {
        let all = ids(5)
        var p = plan(all)
        let was = p
        p.change(to: all, at: 1003, using: &g)
        XCTAssertEqual(p, was)
    }

    func testAChangeKeepsTheTurns() {
        for seed in 0..<50 as Range<UInt64> {
            g = Dice(s: seed)
            let all = ids(10)
            var p = plan(all)
            let seen = (0..<4).map { p.photo(at: 1000 + $0)! }
            // At the fourth hour two new ones come, one that was seen goes, and one that was not.
            let unseen = all.filter { !seen.contains($0) }, new = ids(2)
            let after = all.filter { $0 != seen[0] && $0 != unseen[0] } + new
            p.change(to: after, at: 1003, using: &g)
            XCTAssertEqual(p.photo(at: 1003), seen[3], "the one on the screen stays")
            let rest = (1...7).map { p.photo(at: 1003 + $0)! }
            XCTAssertEqual(Set(rest), Set(unseen.dropFirst() + new), "then those without a turn, and the new ones")
            let next = (0..<after.count).map { p.photo(at: 1011 + $0)! }
            XCTAssertEqual(Set(next), Set(after), "then all of them again")
            XCTAssertNotEqual(rest.last, next.first)
        }
    }

    /// Photos come one after another while the folder is copied. None of them is lost or doubled.
    func testComingOneByOne() {
        let all = ids(30)
        var p = PhotoPlan()
        var shown: [UUID] = []
        for i in all.indices {
            p.change(to: Array(all[...i]), at: 1000 + i / 10, using: &g)
            if i % 10 == 9 { shown.append(p.photo(at: 1000 + i / 10)!) }
        }
        shown += (1003..<1030).map { p.photo(at: $0)! }
        XCTAssertEqual(shown.count, 30)
        XCTAssertEqual(Set(shown), Set(all))
    }

    func testTheOneOnTheScreenIsTakenAway() {
        let all = ids(4)
        var p = plan(all)
        let now = p.photo(at: 1000)!
        p.change(to: all.filter { $0 != now }, at: 1000, using: &g)
        XCTAssertEqual(Set((1000..<1003).map { p.photo(at: $0)! }), Set(all).subtracting([now]))
    }

    func testAChangeInALaterRound() {
        let all = ids(5)
        var p = plan(all)
        let seen = (1005...1007).map { p.photo(at: $0)! }, new = ids(1)
        p.change(to: all + new, at: 1007, using: &g)
        XCTAssertEqual(p.photo(at: 1007), seen[2])
        XCTAssertEqual(Set((1008..<1011).map { p.photo(at: $0)! }), Set(all + new).subtracting(seen))
    }

    func testAClockSetBack() {
        let p = plan(ids(5))
        XCTAssertEqual(p.photo(at: 3), p.photo(at: 1000))
    }

    func testHours() {
        XCTAssertEqual(PhotoPlan.hour(Date(timeIntervalSince1970: 7199)), 1)
        XCTAssertEqual(PhotoPlan.hour(PhotoPlan.start(of: 500_000)), 500_000)
    }
}

@MainActor final class PhotoTests: PageTestCase {
    private var folder: URL!
    private var theirs: URL { folder.appendingPathComponent("theirs") }
    private var home: URL { folder.appendingPathComponent("group/Photos") }
    private var shelf: PhotoShelf { PhotoShelf(home: home) }
    private var now = Date(timeIntervalSince1970: 1_800_000_000)
    private var redrawn = 0

    override func setUp() async throws {
        try await super.setUp()
        folder = URL.temporaryDirectory.appendingPathComponent("PhotoTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: theirs, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: shelf.list.path)
        try FileManager.default.removeItem(at: folder)
        try await super.tearDown()
    }

    private func open() -> PhotoAlbum {
        let a = PhotoAlbum(shelf: shelf, clock: { [unowned self] in now }, redraw: { [unowned self] in redrawn += 1 })
        a.begin()
        return a
    }

    private func chosen(_ names: String...) async throws -> PhotoAlbum {
        for n in names { try put(n) }
        let a = open()
        a.choose(theirs)
        await a.finished()
        return a
    }

    /// Three stripes side by side, red, green and blue, drawn here.
    private func put(_ name: String, _ w: Int = 300, _ h: Int = 200, type: UTType = .jpeg, turned: Int = 1) throws {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        for (i, color) in [(1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0)].enumerated() {
            c.setFillColor(red: color.0, green: color.1, blue: color.2, alpha: 1)
            c.fill(CGRect(x: w * i / 3, y: 0, width: w / 3 + 1, height: h))
        }
        let d = CGImageDestinationCreateWithURL(theirs.appendingPathComponent(name) as CFURL, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(d, c.makeImage()!, [kCGImagePropertyOrientation: turned, kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 1.0, kCGImagePropertyGPSLatitudeRef: "N"]] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(d))
    }

    private var copies: Set<String> { Set(((try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []).filter { $0 != "photos.json" }) }
    private var inFolder: [String: Data] {
        get throws { try Dictionary(uniqueKeysWithValues: FileManager.default.contentsOfDirectory(atPath: theirs.path).map { ($0, try Data(contentsOf: theirs.appendingPathComponent($0))) }) }
    }

    private func size(_ url: URL) -> (Int, Int)? {
        guard let s = CGImageSourceCreateWithURL(url as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return nil }
        return (i.width, i.height)
    }

    /// Red, green or blue, at a place from 0 to 1 across and down.
    private func color(_ image: CGImage, _ x: Double, _ y: Double) -> String {
        var p = [UInt8](repeating: 0, count: 4)
        let c = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.draw(image, in: CGRect(x: -x * Double(image.width - 1), y: -(1 - y) * Double(image.height - 1), width: Double(image.width), height: Double(image.height)))
        return p[0] > 180 && p[1] < 80 && p[2] < 80 ? "red" : p[1] > 180 && p[0] < 80 && p[2] < 80 ? "green" : p[2] > 180 && p[0] < 80 && p[1] < 80 ? "blue" : "\(p)"
    }

    // MARK: Choosing, copying, removing

    func testChoosing() async throws {
        try Data("words".utf8).write(to: theirs.appendingPathComponent("Notes.txt"))
        try Data("no picture".utf8).write(to: theirs.appendingPathComponent("Bad.jpg"))
        try FileManager.default.createDirectory(at: theirs.appendingPathComponent("Inside"), withIntermediateDirectories: true)
        try put(".Hidden.jpg")
        try put("Three.png", type: .png)
        try put("Four.heic", type: .heic)
        let a = try await chosen("One.jpg", "TWO.JPG")
        XCTAssertEqual(Set(a.kept.photos.map(\.name)), ["One.jpg", "TWO.JPG", "Three.png", "Four.heic"])
        XCTAssertEqual(copies, Set(a.kept.photos.map(\.file)), "nothing else is left behind")
        XCTAssertEqual(a.kept.refused.count, 1)
        XCTAssertEqual(a.folder, .fine)
        XCTAssertEqual(a.kept.title, "theirs")
        XCTAssertNil(a.copying)
        XCTAssertFalse(a.isLooking)
        XCTAssertGreaterThanOrEqual(redrawn, 2, "at the first photo, and when all are here")
        XCTAssertEqual(open().kept, a.kept, "it is all kept")
        XCTAssertEqual(shelf.read(), .kept(a.kept))
        for name in copies { XCTAssertFalse(name.contains("One"), "a copy does not carry the photo's name") }
        XCTAssertEqual(try URL(fileURLWithPath: home.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    }

    func testFollowingTheFolder() async throws {
        let a = try await chosen("One.jpg", "Two.jpg", "Three.jpg")
        let was = a.kept, drawn = redrawn
        a.refresh()
        await a.finished()
        XCTAssertEqual(a.kept, was, "nothing is new")
        XCTAssertEqual(redrawn, drawn, "and the widget is left alone")

        try put("Four.jpg")
        try FileManager.default.removeItem(at: theirs.appendingPathComponent("One.jpg"))
        a.refresh()
        await a.finished()
        XCTAssertEqual(Set(a.kept.photos.map(\.name)), ["Two.jpg", "Three.jpg", "Four.jpg"])
        XCTAssertEqual(copies, Set(a.kept.photos.map(\.file)))
        XCTAssertEqual(Set(a.kept.plan.all), Set(a.kept.photos.map(\.id)))
        XCTAssertGreaterThan(redrawn, drawn)
    }

    func testAnotherPictureUnderTheSameName() async throws {
        let a = try await chosen("One.jpg", "Two.jpg"), was = a.kept.photos.first { $0.name == "One.jpg" }!, plan = a.kept.plan, drawn = redrawn
        try put("One.jpg", 500, 400)
        a.refresh()
        await a.finished()
        let new = a.kept.photos.first { $0.name == "One.jpg" }!
        XCTAssertEqual(new.id, was.id)
        XCTAssertNotEqual(new.file, was.file)
        XCTAssertEqual(size(shelf.url(new))?.0, 500)
        XCTAssertEqual(a.kept.plan, plan, "it has the same turn")
        XCTAssertEqual(copies, Set(a.kept.photos.map(\.file)))
        XCTAssertGreaterThan(redrawn, drawn)
    }

    func testTheFolderIsOnlyRead() async throws {
        try put("Three.png", 2500, 300, type: .png)
        try put("One.jpg")
        let was = try inFolder
        let a = try await chosen("Two.jpg")
        a.refresh()
        await a.finished()
        a.stop()
        XCTAssertEqual(try inFolder.filter { $0.key != "Two.jpg" }, was)
        XCTAssertNotNil(try inFolder["Two.jpg"])
    }

    func testStopping() async throws {
        let a = try await chosen("One.jpg", "Two.jpg"), drawn = redrawn
        a.stop()
        XCTAssertEqual(copies, [])
        XCTAssertEqual(a.kept, PhotoKept())
        XCTAssertEqual(redrawn, drawn + 1)
        XCTAssertEqual(PhotoTurn.next(4, from: now, on: shelf).turns, [PhotoTurn(date: now, shows: .choose)])
        a.refresh()
        await a.finished()
        XCTAssertEqual(copies, [], "the folder is forgotten")
        XCTAssertNil(open().kept.folder)
    }

    func testStoppingWhileItCopies() async throws {
        for i in 0..<12 { try put("\(i).png", 1500, 1500, type: .png) }
        let a = open()
        a.choose(theirs)
        while a.kept.photos.isEmpty { try await Task.sleep(for: .milliseconds(2)) }
        a.stop()
        await a.finished()
        XCTAssertEqual(a.kept, PhotoKept())
        XCTAssertEqual(copies, [])
        XCTAssertNil(a.copying)
    }

    func testAnotherFolder() async throws {
        let a = try await chosen("One.jpg", "Two.jpg"), two = a.kept.photos.first { $0.name == "Two.jpg" }
        let other = folder.appendingPathComponent("other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        // An empty one changes nothing.
        a.choose(other)
        await a.finished()
        XCTAssertEqual(a.folder, .otherEmpty)
        XCTAssertEqual(a.kept.title, "theirs")
        XCTAssertEqual(a.kept.photos.count, 2)
        try FileManager.default.copyItem(at: theirs.appendingPathComponent("Two.jpg"), to: other.appendingPathComponent("Two.jpg"))
        try FileManager.default.copyItem(at: theirs.appendingPathComponent("One.jpg"), to: other.appendingPathComponent("New.jpg"))
        a.choose(other)
        await a.finished()
        XCTAssertEqual(Set(a.kept.photos.map(\.name)), ["Two.jpg", "New.jpg"])
        XCTAssertEqual(a.kept.photos.first { $0.name == "Two.jpg" }?.id, two?.id)
        XCTAssertEqual(a.kept.title, "other")
        XCTAssertEqual(copies, Set(a.kept.photos.map(\.file)))
    }

    /// iCloud's list may be empty for a moment. A folder that stays empty is believed.
    func testAFolderThatLooksEmpty() async throws {
        let a = try await chosen("One.jpg")
        try FileManager.default.removeItem(at: theirs.appendingPathComponent("One.jpg"))
        a.refresh()
        await a.finished()
        XCTAssertEqual(a.kept.photos.count, 1)
        now += PhotoAlbum.patience + 1
        a.refresh()
        await a.finished()
        XCTAssertEqual(copies, [])
        XCTAssertEqual(PhotoTurn.next(4, from: now, on: shelf).turns.map(\.shows), [.coming])
        try put("New.jpg")
        a.refresh()
        await a.finished()
        XCTAssertEqual(a.kept.photos.map(\.name), ["New.jpg"])
        XCTAssertNil(a.kept.emptySince)
    }

    /// Another folder with fewer of the same photos: nothing is copied, and still the widget must change.
    func testAnotherFolderWithNothingNew() async throws {
        let a = try await chosen("One.jpg", "Two.jpg"), drawn = redrawn, other = folder.appendingPathComponent("other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: theirs.appendingPathComponent("Two.jpg"), to: other.appendingPathComponent("Two.jpg"))
        a.choose(other)
        await a.finished()
        XCTAssertEqual(a.kept.photos.map(\.name), ["Two.jpg"])
        XCTAssertGreaterThan(redrawn, drawn)
    }

    func testAPhotoThatDoesNotOpenIsTriedAgain() async throws {
        let a = try await chosen("One.jpg", "Two.jpg"), one = theirs.appendingPathComponent("One.jpg")
        let had = a.kept.photos.first { $0.name == "One.jpg" }
        try put("One.jpg", 500, 400)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: one.path)
        a.refresh()
        await a.finished()
        XCTAssertEqual(a.folder, .missed)
        XCTAssertTrue(a.kept.refused.isEmpty)
        XCTAssertEqual(a.kept.photos.first { $0.name == "One.jpg" }, had, "the one there was is still shown")
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: one.path)
        a.refresh()
        await a.finished()
        XCTAssertEqual(a.folder, .fine)
        XCTAssertNotEqual(a.kept.photos.first { $0.name == "One.jpg" }?.file, had?.file)
    }

    func testABadFileIsForgottenOnceItIsGone() async throws {
        try Data("no picture".utf8).write(to: theirs.appendingPathComponent("Bad.jpg"))
        let a = try await chosen("One.jpg")
        XCTAssertEqual(a.kept.refused.count, 1)
        try put("Bad.jpg")
        a.refresh()
        await a.finished()
        XCTAssertEqual(a.kept.refused, [])
        XCTAssertEqual(a.kept.photos.count, 2)
    }

    /// The app is left during a long copy, the folder changes, and the app comes back.
    func testComingBackWhileItCopies() async throws {
        for i in 0..<8 { try put("\(i).png", 1500, 1500, type: .png) }
        let a = open()
        a.choose(theirs)
        while a.kept.photos.isEmpty { try await Task.sleep(for: .milliseconds(2)) }
        try put("Late.jpg")
        a.refresh()
        while a.copying != nil || a.kept.photos.count < 9 {
            await a.finished()
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(a.kept.photos.contains { $0.name == "Late.jpg" })
    }

    func testAFolderThatIsGone() async throws {
        let a = try await chosen("One.jpg")
        try FileManager.default.removeItem(at: theirs)
        a.refresh()
        await a.finished()
        XCTAssertEqual(a.folder, .closed)
        XCTAssertEqual(a.kept.photos.count, 1, "what was copied is still shown")
        try FileManager.default.createDirectory(at: theirs, withIntermediateDirectories: true)
    }

    func testAListThatCannotBeRead() async throws {
        _ = try await chosen("One.jpg")
        let was = try Data(contentsOf: shelf.list)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: shelf.list.path)
        XCTAssertEqual(shelf.read(), .locked)
        let found = PhotoTurn.next(4, from: now, on: shelf)
        XCTAssertEqual(found.turns.map(\.shows), [.locked])
        XCTAssertEqual(found.again, now + 900, "it is asked again soon")
        let early = open()
        early.refresh()
        early.stop()
        await early.finished()
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: shelf.list.path)
        XCTAssertEqual(try Data(contentsOf: shelf.list), was, "it was not written over")
        XCTAssertEqual(copies.count, 1, "and no copy was deleted")
        early.begin()
        XCTAssertEqual(early.kept.photos.count, 1)
    }

    func testADamagedListIsBegunAnew() async throws {
        _ = try await chosen("One.jpg")
        try Data("{".utf8).write(to: shelf.list)
        XCTAssertEqual(open().kept, PhotoKept())
        XCTAssertEqual(copies, [])
    }

    /// The verse widget, the notes and Listen must not notice any of this.
    func testNothingElseIsTouched() async throws {
        XCTAssertEqual(DailyVerse.kind, "verse-of-the-day")
        XCTAssertNotEqual(PhotoCard.kind, DailyVerse.kind)
        XCTAssertEqual(ListenFolder.title("A talk", "x.mp3"), "A talk")
        try put("One.jpg")
        try Data("sound".utf8).write(to: theirs.appendingPathComponent("Talk.mp3"))
        let heard = try await ListenFolder.look(theirs), seen = try await ListenFolder.look(theirs, for: PhotoAlbum.endings)
        XCTAssertEqual(heard.map(\.name), ["Talk.mp3"], "Listen still finds only recordings")
        XCTAssertEqual(seen.map(\.name), ["One.jpg"])
        let a = try await chosen()
        XCTAssertEqual(a.kept.photos.count, 1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), ["group", "theirs"])
    }

    /// The app is signed with the folder that it shares with its widget.
    func testTheSharedFolderIsThere() throws {
        let shared = try XCTUnwrap(PhotoShelf.shared)
        XCTAssertFalse(shared.home.path.hasPrefix(URL.applicationSupportDirectory.path))
    }

    // MARK: Making them small

    func testCopiesAreSmall() throws {
        let to = folder.appendingPathComponent("copy.jpg")
        func copy(_ name: String) throws -> Bool {
            try? FileManager.default.removeItem(at: to)
            return try PhotoPicture.copy(theirs.appendingPathComponent(name), to: to)
        }
        try put("Large.jpg", 6000, 4000)
        XCTAssertTrue(try copy("Large.jpg"))
        let large = try XCTUnwrap(size(to))
        XCTAssertLessThanOrEqual(large.0 * large.1, 1_901_000)
        XCTAssertEqual(Double(large.0) / Double(large.1), 1.5, accuracy: 0.01)
        XCTAssertGreaterThan(large.0, 1600)
        let p = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithURL(to as CFURL, nil)!, 0, nil) as! [CFString: Any]
        XCTAssertNil(p[kCGImagePropertyGPSDictionary], "where it was taken stays behind")

        // One that lies on its side stands up.
        for (w, h) in [(3000, 2000), (900, 600)] {
            try put("Side.jpg", w, h, turned: 6)
            XCTAssertTrue(try copy("Side.jpg"))
            let side = PhotoPicture.fill(to, width: 200, height: 300)!
            XCTAssertEqual([0.1, 0.5, 0.9].map { color(side, 0.5, $0) }, ["red", "green", "blue"])
        }
        XCTAssertEqual(size(to)?.0, 600)
        XCTAssertEqual(size(to)?.1, 900)

        // A wide one keeps enough to fill a tall widget.
        try put("Wide.jpg", 9000, 2250)
        XCTAssertTrue(try copy("Wide.jpg"))
        XCTAssertGreaterThan(size(to)?.1 ?? 0, 680)

        try put("Small.jpg", 1200, 800)
        XCTAssertTrue(try copy("Small.jpg"))
        XCTAssertEqual(try Data(contentsOf: to), try Data(contentsOf: theirs.appendingPathComponent("Small.jpg")), "a small one loses nothing")

        try Data("x".utf8).write(to: theirs.appendingPathComponent("Bad.jpg"))
        XCTAssertFalse(try copy("Bad.jpg"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: to.path))
        // One that does not open now is no bad picture: it is tried again.
        XCTAssertThrowsError(try copy("Gone.jpg"))
    }

    func testFillingAWidget() throws {
        try put("Wide.jpg", 1200, 400)
        let wide = theirs.appendingPathComponent("Wide.jpg")
        for (w, h) in [(510, 510), (1092, 510), (1092, 1146), (1092, 1740), (1, 1)] {
            let i = try XCTUnwrap(PhotoPicture.fill(wide, width: w, height: h))
            XCTAssertEqual(Double(i.width) / Double(i.height), Double(w) / Double(h), accuracy: 0.01)
            XCTAssertLessThanOrEqual(i.width, w)
            XCTAssertLessThanOrEqual(i.height, 400, "never more dots than there are")
        }
        let square = PhotoPicture.fill(wide, width: 300, height: 300)!
        for x in [0.1, 0.5, 0.9] { for y in [0.02, 0.98] { XCTAssertEqual(color(square, x, y), "green", "the middle, to every edge") } }
        let whole = PhotoPicture.fill(wide, width: 600, height: 200)!
        XCTAssertEqual([0.1, 0.5, 0.9].map { color(whole, $0, 0.5) }, ["red", "green", "blue"])
        XCTAssertNil(PhotoPicture.fill(theirs.appendingPathComponent("None.jpg"), width: 10, height: 10))
    }

    // MARK: What is shown

    func testTheHours() async throws {
        XCTAssertEqual(PhotoTurn.next(4, from: now, on: shelf).turns.map(\.shows), [.choose])
        XCTAssertEqual(PhotoTurn.next(4, from: now, on: nil).turns.map(\.shows), [.choose])
        let a = try await chosen("1.jpg", "2.jpg", "3.jpg", "4.jpg", "5.jpg")
        now += 1000
        let (turns, again) = PhotoTurn.next(4, from: now, on: shelf)
        XCTAssertEqual(turns.count, 4)
        XCTAssertEqual(turns[0].date, now)
        let hour = PhotoPlan.hour(now)
        XCTAssertEqual(turns.dropFirst().map(\.date), (1...3).map { PhotoPlan.start(of: hour + $0) })
        XCTAssertEqual(again, PhotoPlan.start(of: hour + 4))
        let (later, _) = PhotoTurn.next(4, from: again!, on: shelf)
        XCTAssertEqual(Set((turns + later.prefix(1)).map { "\($0.shows)" }).count, 5, "five photos in five hours")
        for case .photo(let url) in turns.map(\.shows) { XCTAssertTrue(a.kept.photos.contains { shelf.url($0) == url }) }
    }

    func testTheWidgetsPicture() async throws {
        let a = try await chosen("One.jpg")
        let url = shelf.url(a.kept.photos[0])
        for (w, h) in [(170.0, 170.0), (364, 170), (364, 382), (364, 580)] {
            let r = ImageRenderer(content: PhotoCard(shows: .photo(url)).frame(width: w, height: h).environment(\.displayScale, 3))
            r.scale = 3
            let i = try XCTUnwrap(r.cgImage)
            XCTAssertEqual(i.width, Int(w * 3))
            XCTAssertEqual(i.height, Int(h * 3))
            for (x, y) in [(0.5, 0.005), (0.5, 0.995), (0.5, 0.5)] { XCTAssertEqual(color(i, x, y), "green", "\(w) by \(h)") }
        }
    }

    // MARK: The page

    func testThePage() async throws {
        let a = open()
        _ = try await show(PhotoScreen(album: a))
        _ = try await find("Choose a folder")
        XCTAssertFalse(said().contains { $0.accessibilityLabel == "Stop using this folder" })
        for n in ["One.jpg", "Two.jpg"] { try put(n) }
        a.choose(theirs)
        await a.finished()
        _ = try await find("2 photos")
        _ = try await find("Choose another folder")
        try await press("Stop using this folder")
        try await press("Delete the copies")
        _ = try await find("Choose a folder")
        XCTAssertEqual(copies, [])
        XCTAssertEqual(try inFolder.count, 2)
    }

    func testATapOnTheEmptyWidget() async throws {
        let app = AppModel(atlas: try await AtlasTests.atlas(), defaults: UserDefaults(suiteName: "photo-tests")!)
        XCTAssertNil(DailyVerse.verse(in: PhotoCard.page, of: app.atlas))
        app.openPhotos()
        XCTAssertEqual(app.sheet, .photos)
    }
}
