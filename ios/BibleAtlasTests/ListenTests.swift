// Listen: what it remembers and picks, the copying from a folder, and taking
// turns with the chapters. The player is held still throughout: every sound
// here is silence made on the spot, and none of it is played.

import AVFoundation
import MediaPlayer
import SwiftUI
import XCTest
@testable import BibleAtlas

/// The same chances every time.
private struct Dice: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 {
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return s ^ (s >> 29)
    }
}

private func piece(_ name: String, _ seconds: Double = 1000) -> ListenPiece { ListenPiece(name: name, file: "\(name).x", bytes: 5, title: name, seconds: seconds) }
private func found(_ name: String, _ bytes: Int? = 5, _ changed: Date = .distantPast) -> ListenFound { ListenFound(name: name, bytes: bytes, changed: changed) }
private let hour = 3600.0

/// What is remembered and decided, with no files.
final class ListenKeptTests: XCTestCase {
    private var g = Dice(s: 7)

    func testEachIsHeardOnceARound() {
        for seed in 0..<100 as Range<UInt64> {
            var g = Dice(s: seed), k = ListenKept(pieces: (0..<6).map { piece("\($0)") })
            let rounds = (0..<3).map { _ in (0..<6).map { _ in
                let name = k.pick(using: &g)!.name
                k.finish()
                return name
            } }
            for r in rounds { XCTAssertEqual(Set(r).count, 6) }
            XCTAssertNotEqual(rounds[0].last, rounds[1].first)
            XCTAssertNotEqual(rounds[1].last, rounds[2].first)
        }
    }

    func testAPassedOneComesAfterAllThatWait() {
        var k = ListenKept(pieces: (0..<4).map { piece("\($0)") })
        let first = k.pick(using: &g)!
        k[k.now]?.at = 300
        k.pass()
        for _ in 0..<3 {
            XCTAssertNotEqual(k.pick(using: &g)?.id, first.id)
            k.finish()
        }
        let again = k.pick(using: &g)
        XCTAssertEqual(again?.id, first.id)
        XCTAssertEqual(again?.at, 300)
    }

    func testPassing() {
        var k = ListenKept(pieces: [piece("a")])
        k.pick(using: &g)
        k[k.now]?.at = 59
        k.pass()
        XCTAssertEqual(k[k.now]?.at, 0, "hardly begun")
        XCTAssertEqual(k[k.now]?.turn, .passed)
        k[k.now]?.at = 990
        k.pass()
        XCTAssertEqual(k[k.now]?.turn, .heard, "only the last words were left")
    }

    func testDone() {
        XCTAssertFalse(ListenPiece.isDone(at: 900, of: 1000))
        XCTAssertTrue(ListenPiece.isDone(at: 981, of: 1000))
        XCTAssertFalse(ListenPiece.isDone(at: 170, of: 180))
        XCTAssertTrue(ListenPiece.isDone(at: 176, of: 180))
        XCTAssertFalse(ListenPiece.isDone(at: 0, of: 0))
    }

    func testFollowingTheFolder() {
        var k = ListenKept(pieces: [piece("a"), piece("b"), piece("c"), piece("d")])
        let t = Date()
        k.now = k.pieces[0].id
        k.pieces[1].at = 200
        XCTAssertEqual(k.follow([], at: t), [])
        XCTAssertTrue(k.pieces.allSatisfy { $0.gone == nil }, "a list with nothing in it is not believed")
        XCTAssertEqual(k.follow([found("d")], at: t), [])
        XCTAssertEqual(k.follow([found("d"), found("c")], at: t + 5 * hour), [])
        XCTAssertNil(k.pieces[2].gone, "it came back")
        XCTAssertEqual(k.follow([found("d")], at: t + 7 * hour), [], "a is in the player, b half heard, c away only now")
        XCTAssertEqual(k.follow([found("d")], at: t + 13 * hour), ["c.x"])
        // Half heard, so it is still offered, until it is finished.
        k[k.now]?.turn = .heard
        k[k.pieces.last?.id]?.turn = .heard
        XCTAssertEqual(k.pick(using: &g)?.name, "b")
        k.finish()
        XCTAssertEqual(k.follow([found("d")], at: t + 14 * hour), ["a.x"])
        k.pick(using: &g)
        XCTAssertEqual(k.follow([found("d")], at: t + 14 * hour), ["b.x"])
    }

    func testWanted() {
        var k = ListenKept(pieces: [piece("a"), piece("b")])
        k.refused = ["bad|5"]
        let t = Date()
        let there = [found("a"), found("old", 5, t - 9), found("b", 6, t - 5), found("new", nil, t), found("bad"), found("bad", 6, t - 7)]
        XCTAssertEqual(k.wanted(there).map(\.name), ["new", "b", "bad", "old"])
        XCTAssertEqual(k.wanted([found("a", nil)]), [], "iCloud does not say its size: taken for the same")
    }

    func testAnotherFolder() {
        var k = ListenKept(pieces: [piece("a"), piece("b"), piece("c")])
        k.now = k.pieces[0].id
        k.refused = ["bad|5"]
        XCTAssertEqual(k.move(to: [found("a"), found("b"), found("c")], playing: false), [], "the same folder again: nothing is copied twice")
        XCTAssertEqual(k.move(to: [found("b")], playing: true), ["c.x"], "the one that is playing plays on")
        XCTAssertEqual(k.move(to: [found("b")], playing: false), ["a.x"])
        XCTAssertNil(k.now)
        XCTAssertTrue(k.refused.isEmpty)
    }

    func testBackAndForward() {
        var k = ListenKept(pieces: [piece("a"), piece("b"), piece("c")])
        XCTAssertNil(k.goBack())
        let first = k.pick(using: &g)!
        k[k.now]?.at = 400
        k.pass()
        let second = k.pick(using: &g)!
        XCTAssertEqual(k.goBack()?.id, first.id)
        XCTAssertEqual(k[k.now]?.at, 400)
        XCTAssertEqual(k.goBack()?.id, second.id)
    }

    func testOneOrNone() {
        var one = ListenKept(pieces: [piece("a")])
        let id = one.pick(using: &g)?.id
        one[one.now]?.at = 700
        one.finish()
        XCTAssertEqual(one.pick(using: &g)?.id, id)
        XCTAssertEqual(one[one.now]?.at, 0)
        var none = ListenKept()
        XCTAssertNil(none.pick(using: &g))
    }
}

/// With real files, and the player held still.
@MainActor
final class ListenTests: PageTestCase {
    private var folder: URL!
    private var theirs: URL { folder.appendingPathComponent("theirs") }
    private var home: URL { folder.appendingPathComponent("home") }
    private var list: URL { home.appendingPathComponent("listen.json") }

    override func setUp() async throws {
        try await super.setUp()
        folder = URL.temporaryDirectory.appendingPathComponent("ListenTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: theirs, withIntermediateDirectories: true)
        if let h = SoundTurn.holder { SoundTurn.leave(h) }
    }

    override func tearDown() async throws {
        if let h = SoundTurn.holder { SoundTurn.leave(h) }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: list.path)
        try FileManager.default.removeItem(at: folder)
        try await super.tearDown()
    }

    private func open() -> Listen {
        let l = Listen(home: home, isSilent: true)
        l.othersPlay = { false }
        l.begin()
        return l
    }

    private func chosen(_ names: String..., seconds: Double = 700) async throws -> Listen {
        for n in names { try put(n, seconds) }
        let l = open()
        l.choose(theirs)
        await l.finished()
        return l
    }

    /// A WAV file of silence.
    private func put(_ name: String, _ seconds: Double) throws {
        var d = Data()
        func u32(_ v: Int, _ to: inout Data) { withUnsafeBytes(of: UInt32(v).littleEndian) { to.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        let n = Int(seconds * 400) * 2
        d.append(contentsOf: "WAVEfmt ".utf8); u32(16, &d); u16(1); u16(1); u32(400, &d); u32(800, &d); u16(2); u16(16)
        d.append(contentsOf: "data".utf8); u32(n, &d); d.append(Data(count: n))
        var all = Data("RIFF".utf8)
        u32(d.count, &all)
        all.append(d)
        try all.write(to: theirs.appendingPathComponent(name))
    }

    private var copies: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []).filter { $0 != "listen.json" } }

    private func throwsTrouble(_ want: ListenTrouble, _ l: Listen, line: UInt = #line) async {
        do {
            try await l.goOn()
            XCTFail("It went on", line: line)
        } catch { XCTAssertEqual(error as? ListenTrouble, want, line: line) }
    }

    // MARK: The folder

    func testCopying() async throws {
        try Data("words".utf8).write(to: theirs.appendingPathComponent("Notes.txt"))
        try Data("not a sound".utf8).write(to: theirs.appendingPathComponent("Bad.mp3"))
        try FileManager.default.createDirectory(at: theirs.appendingPathComponent("Inside.mp3"), withIntermediateDirectories: true)
        try put(".Hidden.wav", 10)
        let l = try await chosen("One.wav", "Two_parts.WAV")
        XCTAssertEqual(Set(l.kept.pieces.map(\.title)), ["One", "Two parts"])
        XCTAssertEqual(Set(copies), Set(l.kept.pieces.map(\.file)), "nothing else is left behind")
        XCTAssertTrue(l.kept.refused.contains { $0.hasPrefix("Bad.mp3|") })
        XCTAssertEqual(l.kept.pieces.first?.seconds ?? 0, 700, accuracy: 0.1)
        XCTAssertEqual(l.folder, .fine)
        XCTAssertNil(l.copying)
        XCTAssertNotNil(l.now, "something is ready to play")
        XCTAssertFalse(l.isShown, "but no bar until it was asked for")

        // The folder changes: the new one comes, and the old one stays for now.
        try put("Three.wav", 20)
        try FileManager.default.removeItem(at: theirs.appendingPathComponent("One.wav"))
        l.refresh()
        await l.finished()
        XCTAssertEqual(Set(l.kept.pieces.map(\.name)), ["One.wav", "Two_parts.WAV", "Three.wav"])
        XCTAssertNotNil(l.kept.pieces.first { $0.name == "One.wav" }?.gone)

        // The same folder again keeps the copies there are.
        let files = Set(l.kept.pieces.filter { $0.gone == nil }.map(\.file))
        l.choose(theirs)
        await l.finished()
        XCTAssertTrue(Set(copies).isSuperset(of: files))

        // No more folder: what was copied still plays.
        try FileManager.default.removeItem(at: theirs)
        l.refresh()
        await l.finished()
        XCTAssertEqual(l.folder, .closed)
        try await l.goOn()
        XCTAssertTrue(l.playing)
        l.removeAll()
        XCTAssertEqual(copies, [])
        XCTAssertNil(l.now)
        XCTAssertNil(l.kept.folder)
    }

    func testAnEmptyFolder() async throws {
        let l = try await chosen()
        XCTAssertEqual(l.folder, .noRecordings)
        XCTAssertNil(l.kept.folder)
        XCTAssertFalse(l.isLooking)
    }

    func testRemovingWhileItCopies() async throws {
        for i in 0..<8 { try put("\(i).wav", 700) }
        let l = open()
        l.choose(theirs)
        while l.now == nil { try await Task.sleep(for: .milliseconds(2)) }
        l.removeAll()
        await l.finished()
        XCTAssertTrue(l.kept.pieces.isEmpty)
        XCTAssertEqual(copies, [])
        XCTAssertNil(l.copying)
    }

    func testTitles() {
        XCTAssertEqual(ListenFolder.title("A quiet talk ", "x.mp3"), "A quiet talk")
        XCTAssertEqual(ListenFolder.title("Track 3", "On_rest.mp3"), "On rest")
        XCTAssertEqual(ListenFolder.title(" ", "On rest.m4a"), "On rest")
        XCTAssertEqual(ListenFolder.title(nil, "On rest.m4a"), "On rest")
        XCTAssertEqual(ListenFolder.title("0412", "On rest.m4a"), "On rest")
        XCTAssertEqual(ListenFolder.title("01 Track 1", "On rest.m4a"), "On rest")
        XCTAssertEqual(ListenFolder.title("talk_final_v2.mp3", "x.mp3"), "talk final v2")
        XCTAssertEqual(ListenFolder.title("Rest &amp; quiet &#8211; part 2", "x.mp3"), "Rest & quiet \u{2013} part 2")
        XCTAssertNil(ListenFolder.speaker("Unknown Artist"))
        XCTAssertEqual(ListenFolder.speaker("A. Speaker"), "A. Speaker")
    }

    func testAFolderOfBrokenFiles() async throws {
        try Data("no sound".utf8).write(to: theirs.appendingPathComponent("One.mp3"))
        let l = open()
        l.choose(theirs)
        await l.finished()
        XCTAssertEqual(l.folder, .noRecordings)
        XCTAssertEqual(copies, [])
    }

    func testAnotherRecordingUnderTheSameName() async throws {
        let l = try await chosen("One.wav", "Two.wav"), was = l.kept.pieces.first { $0.name == "One.wav" }!.id
        l.refresh()
        await l.finished()
        XCTAssertEqual(l.kept.pieces.count, 2, "nothing is new")
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 3600)], ofItemAtPath: theirs.appendingPathComponent("One.wav").path)
        l.refresh()
        await l.finished()
        XCTAssertEqual(l.kept.pieces.count, 3)
        XCTAssertNotNil(l.kept[was]?.gone)
    }

    func testTheOnlyOneKeepsItsPlace() async throws {
        let l = try await chosen("One.wav")
        try await l.goOn()
        l.seek(to: 300)
        l.next()
        XCTAssertEqual(l.time.at, 300)
        XCTAssertTrue(l.playing)
        XCTAssertFalse(MPRemoteCommandCenter.shared().nextTrackCommand.isEnabled)
    }

    func testCopiesAreNotInBackups() async throws {
        _ = try await chosen("One.wav")
        XCTAssertEqual(try URL(fileURLWithPath: home.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    }

    // MARK: Going on

    func testItIsAsItWasLeft() async throws {
        let l = try await chosen("One.wav", "Two.wav")
        try await l.goOn()
        l.setSpeed(1.5)
        l.seek(to: 321)
        l.pause()
        let again = open()
        XCTAssertEqual(again.now?.id, l.now?.id)
        XCTAssertEqual(again.now?.at, 321)
        XCTAssertEqual(again.time.at, 321)
        XCTAssertEqual(again.kept.speed, 1.5)
        XCTAssertTrue(again.isShown)
        XCTAssertFalse(again.playing)
        try await again.goOn()
        XCTAssertEqual(again.time.at, 316, "a few words back")
        XCTAssertTrue(again.playing)
        again.close()
        XCTAssertFalse(open().isShown, "put away")
        XCTAssertEqual(open().now?.at, 316, "but its place is kept")
    }

    /// The headphones were put away during a practice, and later Shortcuts asks for Listen.
    func testAPausedPracticeGivesWay() async throws {
        let mouth = SilentMouth(), was = Aloud.mouth
        Aloud.mouth = { mouth }
        defer { Aloud.mouth = was }
        let l = try await chosen("One.wav"), r = ReadToMe(), a = try await AtlasTests.atlas()
        l.othersPlay = { SoundTurn.isPracticing }
        r.start([await .load(a.passage(named: "John.3.16")!, a)], whole: false)
        try await l.goOn()
        XCTAssertFalse(l.playing, "the practice was there first")
        XCTAssertTrue(r.isOn)
        r.pause()
        try await l.goOn()
        XCTAssertTrue(l.playing)
        XCTAssertEqual(r.doing, .nothing)
    }

    func testAListThatCannotBeRead() async throws {
        let l = try await chosen("One.wav")
        l.seek(to: 200)
        let was = try Data(contentsOf: list)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: list.path)
        let early = open()
        await throwsTrouble(.locked, early)
        early.setSpeed(2)
        early.refresh()
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: list.path)
        XCTAssertEqual(try Data(contentsOf: list), was, "it was not written over")
        try await early.goOn()
        XCTAssertEqual(early.now?.name, "One.wav")
        XCTAssertEqual(early.time.at, 195)
    }

    func testADamagedListIsBegunAnew() async throws {
        _ = try await chosen("One.wav")
        try Data("{".utf8).write(to: list)
        let l = open()
        XCTAssertNil(l.now)
        XCTAssertEqual(copies, [])
        await throwsTrouble(.nothing, l)
    }

    func testOthersArePlaying() async throws {
        let l = try await chosen("One.wav")
        l.othersPlay = { true }
        try await l.goOn()
        XCTAssertFalse(l.playing)
        XCTAssertNil(SoundTurn.holder)
        XCTAssertFalse(l.isShown)
        // The reader's own finger is another thing.
        l.play()
        try await until("It plays") { l.playing }
    }

    func testAFinishedOneMakesWay() async throws {
        let l = try await chosen("One.wav", "Two.wav")
        try await l.goOn()
        let first = l.now?.id
        l.seek(to: 695)
        l.pause()
        try await l.goOn()
        XCTAssertNotEqual(l.now?.id, first)
        XCTAssertEqual(l.kept[first]?.turn, .heard)
        // The end: it stops, and the next one waits.
        l.ended()
        XCTAssertFalse(l.playing)
        XCTAssertEqual(l.now?.id, first)
        XCTAssertEqual(l.time.at, 0)
        XCTAssertTrue(l.isShown)
    }

    func testNextAndBackPlayOn() async throws {
        let l = try await chosen("One.wav", "Two.wav")
        try await l.goOn()
        let first = l.now?.id
        l.seek(to: 300)
        l.next()
        XCTAssertNotEqual(l.now?.id, first)
        XCTAssertTrue(l.playing)
        l.goBack()
        XCTAssertEqual(l.now?.id, first)
        try await until("It is open") { l.time.at == 295 }
        XCTAssertTrue(l.playing)
        l.pause()
        l.next()
        try await drawn()
        XCTAssertFalse(l.playing, "paused stays paused")
    }

    /// One copy that is no good must not stand in the way of the others, and the folder brings it again.
    func testARecordingThatIsGone() async throws {
        let l = try await chosen("One.wav", "Two.wav", "Three.wav")
        let lost = l.now!
        try FileManager.default.removeItem(at: home.appendingPathComponent(lost.file))
        try await l.goOn()
        XCTAssertTrue(l.playing)
        XCTAssertNil(l.trouble)
        XCTAssertNotEqual(l.now?.name, lost.name)
        await l.finished()
        XCTAssertEqual(l.kept.pieces.count, 3)
        XCTAssertEqual(copies.count, 3)
        XCTAssertNil(l.kept[lost.id])
    }

    func testTheOnlyRecordingIsGone() async throws {
        let l = try await chosen("One.wav")
        try FileManager.default.removeItem(at: home.appendingPathComponent(l.now!.file))
        l.play()
        try await until("It says so") { l.trouble == "This recording could not be played." }
        XCTAssertFalse(l.playing)
        await throwsTrouble(.notYet, l)
        await l.finished()
        try await l.goOn()
        XCTAssertEqual(l.now?.name, "One.wav")
        XCTAssertTrue(l.playing)
    }

    func testOneThatBreaksOff() async throws {
        let l = try await chosen("One.wav", "Two.wav")
        try await l.goOn()
        let first = l.now?.name
        l.brokeOff(AVError(.mediaServicesWereReset))
        XCTAssertTrue(l.playing, "that was the phone, not the recording")
        l.brokeOff(nil)
        XCTAssertFalse(l.playing)
        XCTAssertNotNil(l.trouble)
        try await l.goOn()
        XCTAssertNotEqual(l.now?.name, first)
        XCTAssertTrue(l.playing)
        await l.finished()
        XCTAssertEqual(l.kept.pieces.count, 2)
    }

    func testChosenButNothingIsHereYet() async throws {
        try put("One.wav", 100)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try JSONEncoder().encode(ListenKept(folder: try ListenFolder.bookmark(theirs))).write(to: list)
        let l = open()
        await throwsTrouble(.notYet, l)
        await l.finished()
        try await l.goOn()
        XCTAssertEqual(l.now?.name, "One.wav")
    }

    func testAPlaceChosenWhileItStarts() async throws {
        let l = try await chosen("One.wav")
        l.play()
        l.seek(to: 300)
        try await until("It plays") { l.playing }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(l.time.at, 300)
        XCTAssertEqual(l.now?.at, 300)
    }

    func testTheLockScreenHasTheTruePlace() async throws {
        let l = try await chosen("One.wav")
        try await l.goOn()
        l.seek(to: 321)
        l.pause()
        try await l.goOn()
        XCTAssertEqual(l.time.at, 316)
        XCTAssertEqual(MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double, 316)
    }

    /// What a version before this one, or after it, would have left.
    func testAListWithLessInIt() throws {
        let id = UUID()
        let k = try JSONDecoder().decode(ListenKept.self, from: Data(#"{"pieces":[{"id":"\#(id)","name":"a.mp3","file":"x.mp3","bytes":5,"title":"a","seconds":9}],"more":1}"#.utf8))
        XCTAssertEqual(k.pieces, [ListenPiece(id: id, name: "a.mp3", file: "x.mp3", bytes: 5, title: "a", seconds: 9)])
        XCTAssertEqual(k.speed, 1)
        let full = ListenKept(folder: Data([1]), pieces: [ListenPiece(name: "b", file: "b", bytes: 1, title: "b", by: "c", seconds: 5, at: 2, turn: .passed, gone: .distantPast)], now: id, before: id, isOpen: true, speed: 2, refused: ["d"])
        XCTAssertEqual(try JSONDecoder().decode(ListenKept.self, from: JSONEncoder().encode(full)), full)
    }

    // MARK: Taking turns

    private final class Other: TakesTurns {
        var gave = 0
        func giveWay() { gave += 1 }
    }

    func testTurns() {
        let a = Other(), b = Other()
        XCTAssertTrue(SoundTurn.isFree(for: a))
        SoundTurn.take(a)
        SoundTurn.take(a)
        XCTAssertEqual(a.gave, 0)
        SoundTurn.take(b)
        XCTAssertEqual(a.gave, 1)
        SoundTurn.leave(a)
        XCTAssertFalse(SoundTurn.isFree(for: a))
        SoundTurn.leave(b)
        XCTAssertTrue(SoundTurn.isFree(for: a))
    }

    func testTheOtherOneIsHeard() async throws {
        let l = try await chosen("One.wav"), chapter = Other()
        SoundTurn.take(chapter)
        try await l.goOn()
        XCTAssertEqual(chapter.gave, 1)
        XCTAssertEqual(MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyTitle] as? String, "One")
        XCTAssertTrue(MPRemoteCommandCenter.shared().skipForwardCommand.isEnabled)
        l.seek(to: 100)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [MPMediaItemPropertyTitle: "John 3"]
        SoundTurn.take(chapter)
        XCTAssertFalse(l.playing)
        XCTAssertFalse(l.isShown)
        XCTAssertEqual(l.now?.at, 100)
        XCTAssertFalse(MPRemoteCommandCenter.shared().skipForwardCommand.isEnabled)
        l.next()
        l.close()
        XCTAssertEqual(MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyTitle] as? String, "John 3", "the lock screen is the other one's")
        // And the chapters leave it alone when it is Listen's.
        Player().close()
        XCTAssertNotNil(MPNowPlayingInfoCenter.default().nowPlayingInfo)
    }

    // MARK: The screen

    func testTheScreen() async throws {
        let l = open()
        _ = try await show(ListenScreen(listen: l))
        _ = try await find("Choose a folder of recordings")
        _ = try await find("Your files stay on this iPhone.")
        XCTAssertFalse(isThere("Play"))
        l.choose(theirs)
        _ = try await find("There are no recordings in that folder.")
        try put("One.wav", 700)
        l.choose(theirs)
        _ = try await find("1 recording, 1 MB on this iPhone.")
        _ = try await find("One")
        for k in ["Start over", "Back 15 seconds", "Forward 15 seconds", "Another recording", "Speed", "More", "Place in the recording"] { _ = try await find(k) }
        try await press("Play")
        _ = try await find("Pause")
        try await press("Forward 15 seconds")
        XCTAssertGreaterThanOrEqual(l.time.at, 15)
        try await press("Start over")
        XCTAssertEqual(l.time.at, 0)
        try await press("Pause")
        try FileManager.default.removeItem(at: theirs)
        l.refresh()
        _ = try await find("The folder could not be opened. Choose it again.")
        l.removeAll()
        _ = try await find("Choose a folder of recordings")
    }

    func testTheBar() async throws {
        let l = try await chosen("One.wav")
        try await l.goOn()
        let app = try await show(ListenBar(listen: l))
        try await press("One")
        XCTAssertEqual(app.sheet, .listen)
        try await press("Pause")
        XCTAssertFalse(l.playing)
        try await press("Stop and put the player away")
        XCTAssertFalse(l.isShown)
        XCTAssertNil(MPNowPlayingInfoCenter.default().nowPlayingInfo)
    }
}
