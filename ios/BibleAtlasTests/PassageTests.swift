// Several verses learned as one: what is kept, what comes back, and the page itself.
// Nothing here makes a sound: the reader and the ear are stood in for.

import SwiftUI
import XCTest
@testable import BibleAtlas

@MainActor final class PassageTests: PageTestCase {
    private let mouth = SilentMouth()
    private var oldMouth: (@MainActor () -> any Mouth)!, oldEar: (@MainActor () -> (any Ear)?)!

    override func setUp() async throws {
        try await super.setUp()
        oldMouth = Aloud.mouth
        oldEar = Aloud.ear
        let mouth = mouth
        Aloud.mouth = { mouth }
        Aloud.ear = { ScriptedEar() }
        ScriptedEar.trouble = nil
    }

    override func tearDown() async throws {
        Aloud.mouth = oldMouth
        Aloud.ear = oldEar
        try await super.tearDown()
    }

    private func store() -> MineStore { MineStore(file: MineFile(url: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)/mine.json"))) }

    // MARK: Names

    func testNamesAreTheSites() async throws {
        let a = try await AtlasTests.atlas(), psalm = a.verse(named: "Ps.23.1")!
        let p = Passage(verse: psalm, span: 6)
        XCTAssertEqual(a.osis(p), "Ps.23.1-Ps.23.6")
        XCTAssertEqual(a.label(p), "Psalm 23:1–6")
        XCTAssertEqual(a.passage(named: "Ps.23.1-Ps.23.6"), p)
        XCTAssertEqual(a.passage(labeled: "Psalm 23:1–6"), p)
        XCTAssertEqual(a.osis(Passage(verse: psalm)), "Ps.23.1")
        XCTAssertEqual(a.passage(named: "Ps.23.1"), Passage(verse: psalm))
        XCTAssertEqual(a.passage(labeled: "Psalm 23:1"), Passage(verse: psalm))
        for bad in ["", "-", "Ps.23.1-", "-Ps.23.1", "Ps.23.6-Ps.23.1", "Ps.23.1-Ps.24.2", "Ps.23.1-Ps.23.7", "Ps.23.1-Ps.23.2-Ps.23.3", "Ps.23.1-6"] { XCTAssertNil(a.passage(named: bad), bad) }
        for bad in ["Psalm 23:1–", "Psalm 23:6–1", "Psalm 23:1–1", "Psalm 23:1–7", "Psalm 23:1–24:2", "Psalm 23:1-6", "Psalm 23:1–6 "] { XCTAssertNil(a.passage(labeled: bad), bad) }
    }

    // MARK: What comes back

    func testAPassageSaidInFullBringsItsVersesBack() async throws {
        let mine = store()
        mine.startLearning("Ps.23.1")
        mine.startLearning("Ps.23.4-Ps.23.5")
        mine.startLearning("Ps.24.1")
        mine.startLearning("Ps.23.1-Ps.23.6")
        XCTAssertEqual(Set(mine.due), ["Ps.23.1", "Ps.23.4-Ps.23.5", "Ps.24.1", "Ps.23.1-Ps.23.6"], "not before it was said in full")
        XCTAssertEqual(mine.kept.whole(of: "Ps.23.2"), "Ps.23.1-Ps.23.6")
        XCTAssertNil(mine.kept.cover(of: "Ps.23.2"))
        mine.said("Ps.23.1-Ps.23.6", byHeart: true)
        XCTAssertEqual(mine.due, ["Ps.24.1"])
        XCTAssertEqual(mine.kept.cover(of: "Ps.23.1"), "Ps.23.1-Ps.23.6")
        XCTAssertEqual(mine.kept.cover(of: "Ps.23.4-Ps.23.5"), "Ps.23.1-Ps.23.6")
        XCTAssertNil(mine.kept.cover(of: "Ps.23.1-Ps.23.6"), "never part of itself")
        XCTAssertNil(mine.kept.cover(of: "Ps.2.3"))
        XCTAssertNil(mine.kept.cover(of: "Ps.123.1"))
        XCTAssertEqual(mine.kept.learning["Ps.23.1"]?.step, 0, "its own days are as they were")
        // Taken off, and its verses come back by themselves; put back, and they wait with it again.
        mine.removeLearning("Ps.23.1-Ps.23.6")
        XCTAssertEqual(Set(mine.due), ["Ps.23.1", "Ps.23.4-Ps.23.5", "Ps.24.1"])
        mine.putBack()
        XCTAssertEqual(mine.due, ["Ps.24.1"])
        await mine.settled()
    }

    func testTheLongestPassageSaidInFullStandsForAVerse() async throws {
        let mine = store()
        for id in ["Ps.23.1-Ps.23.3", "Ps.23.1-Ps.23.6", "Ps.23.1-Ps.23.5"] { mine.startLearning(id) }
        XCTAssertEqual(mine.kept.whole(of: "Ps.23.2"), "Ps.23.1-Ps.23.6")
        mine.said("Ps.23.1-Ps.23.3", byHeart: true)
        XCTAssertEqual(mine.kept.whole(of: "Ps.23.2"), "Ps.23.1-Ps.23.3", "what is known, before what is being learned")
        mine.said("Ps.23.1-Ps.23.5", byHeart: true)
        XCTAssertEqual(mine.kept.whole(of: "Ps.23.2"), "Ps.23.1-Ps.23.5")
        await mine.settled()
    }

    func testACopyHoldsPassages() async throws {
        let a = try await AtlasTests.atlas()
        var kept = MineKept()
        kept.learning = ["Ps.23.1-Ps.23.6": .init(step: 2, due: "2027-01-09"), "Ps.23.1": .init(step: 1, due: "2027-01-03"), "John.3.16": .init(step: 0, due: "2027-01-02")]
        XCTAssertEqual(MineCopy.read(Data(MineCopy.text(kept, a).utf8), a), kept)
        let words = MineCopy.words(kept, a)
        XCTAssertTrue(words.contains("Verses I am memorizing\r\nPsalm 23:1\r\nPsalm 23:1–6\r\nJohn 3:16\r\n"), words)
        // The site's copy has the words alone.
        XCTAssertEqual(MineCopy.read(Data(words.utf8), a).map { Set($0.learning.keys) }, Set(kept.learning.keys))
        let mine = store()
        XCTAssertEqual(mine.bringBack(kept), 3)
        XCTAssertEqual(mine.undo?.words, "Your copy was brought back.")
        XCTAssertEqual(mine.kept.learning, kept.learning)
        await mine.settled()
    }

    // MARK: The words

    func testWordsAreHiddenAcrossAllOfIt() async throws {
        let a = try await AtlasTests.atlas(), p = a.passage(named: "Ps.23.1-Ps.23.6")!, cut = await ByHeart.load(p, a)
        XCTAssertEqual(cut.parts.map(\.number), [1, 2, 3, 4, 5, 6])
        XCTAssertEqual(cut.lines.flatMap(\.pieces).compactMap(\.word), Array(0..<cut.words))
        XCTAssertEqual(cut.said.count, cut.words)
        let steps = cut.hiding(verse: p.verse)
        XCTAssertEqual(steps.count, 5)
        XCTAssertEqual(steps.first, [])
        XCTAssertEqual(steps.last, Set(0..<cut.words))
        for (few, more) in zip(steps, steps.dropFirst()) { XCTAssertTrue(few.isSubset(of: more)) }
        for (i, part) in cut.parts.enumerated() {
            let n = part.words.count, own = ByHeart.hidingOrder(n, verse: p.verse + i)
            for (share, hidden) in zip([0, 0.2, 0.5, 0.8, 1], steps) {
                XCTAssertEqual(Set(hidden.filter(part.words.contains).map { $0 - part.words.lowerBound }), Set(own.prefix(Int((Double(n) * share).rounded(.up)))))
            }
        }
        // By itself a verse is as it always was.
        let one = await ByHeart.load(Passage(verse: p.verse), a), order = ByHeart.hidingOrder(one.words, verse: p.verse)
        XCTAssertEqual(one.parts.map(\.number), [nil])
        XCTAssertEqual(one.hiding(verse: p.verse), ByHeart.rounds(one.words).map { Set(order.prefix($0)) })
    }

    func testAVerseTheTextLeavesOutIsPassedOver() async throws {
        let a = try await AtlasTests.atlas(), v = try XCTUnwrap(a.bsb.firstIndex { $0.isEmpty }), cut = await ByHeart.load(Passage(verse: v - 1, span: 3), a)
        let n = a.number(of: v)
        XCTAssertEqual(cut.parts.map(\.number), [n - 1, n + 1])
    }

    func testNoPhraseRunsIntoTheNextVerse() async throws {
        let a = try await AtlasTests.atlas()
        for name in ["Ps.23.1-Ps.23.6", "Eph.1.3-Eph.1.14", "Rom.8.1-Rom.8.39", "Ps.119.1-Ps.119.176"] {
            let p = a.passage(named: name)!, cut = await ByHeart.load(p, a), phrases = cut.phrases
            XCTAssertEqual(phrases.flatMap { Array($0.words) }, Array(0..<cut.words), name)
            for f in phrases { XCTAssertEqual(cut.parts.filter { $0.words.overlaps(f.words) }.count, 1, f.spoken) }
        }
    }

    func testAWholePassageIsHeard() async throws {
        let a = try await AtlasTests.atlas(), cut = await ByHeart.load(a.passage(named: "Ps.23.1-Ps.23.6")!, a), w = HeardWords(cut.said)
        let all = w.find(cut.said.joined(separator: " "))
        XCTAssertEqual(all.words.count, cut.words)
        XCTAssertTrue(all.isOver)
        // A verse left out is what was missed, and nothing else.
        let third = cut.parts[2].words, without = w.find(cut.said.indices.filter { !third.contains($0) }.map { cut.said[$0] }.joined(separator: " "))
        XCTAssertTrue(Set(0..<cut.words).subtracting(without.words).isSubset(of: third))
        XCTAssertTrue(without.isOver)
        for i in 1..<cut.parts.count { XCTAssertFalse(w.find(cut.said[..<cut.parts[i].words.lowerBound].joined(separator: " ")).isOver, "verse \(i)") }
    }

    func testTheEndOfAVerseIsNotTheStartOfTheNext() async throws {
        let a = try await AtlasTests.atlas(), cut = await ByHeart.load(a.passage(named: "Ps.9.1-Ps.9.3")!, a), first = cut.parts[0].words
        let f = HeardWords(cut.said).find(cut.said[first].joined(separator: " "))
        XCTAssertEqual(f.reached, first.upperBound - 1)
        XCTAssertEqual(f.words, Set(first), "the I of verse 2 was not said")
    }

    /// A long passage is laid along what was heard away from the page, and still as it is said.
    func testALongPassageIsFollowed() async throws {
        let a = try await AtlasTests.atlas(), cut = await ByHeart.load(a.passage(named: "Rom.8.1-Rom.8.11")!, a), s = SayIt()
        let said = cut.said
        let pace = ScriptedEar.pace, script = ScriptedEar.script
        defer { ScriptedEar.pace = pace; ScriptedEar.script = script }
        ScriptedEar.pace = 0.002
        ScriptedEar.script = [(0, said.joined(separator: " "))]
        s.start(cut, whispers: false)
        try await until("all of it was heard") { s.heard.count == cut.words }
        s.finish()
        try await until("done") { s.doing == .done }
        XCTAssertEqual(s.missed, [])
    }

    // MARK: Hear it

    func testItsNameThenEachVerseInPhrasesThenWhole() async throws {
        let a = try await AtlasTests.atlas(), v = await ReadToMe.Verse.load(a.passage(named: "John.11.35-John.11.36")!, a), r = ReadToMe()
        r.patience = (0, 0.02)
        r.start([v], whole: true)
        try await until("done") { r.doing == .done }
        let second = v.cut.parts[1].words, phrases = v.cut.phrases.dropFirst()
        XCTAssertEqual(mouth.said, ["John 11, verses 35 to 36", "Jesus wept."] + phrases.map(\.spoken) + (phrases.count > 1 ? [v.cut.spoken(second)] : []))
    }

    func testAPassageGoesOnWhereItWas() async throws {
        let a = try await AtlasTests.atlas(), v = await ReadToMe.Verse.load(a.passage(named: "John.11.35-John.11.36")!, a), r = ReadToMe()
        r.patience = (0, 0.05)
        r.start([v], whole: true)
        try await until("the second verse") { r.words.map { v.cut.parts[1].words.contains($0.lowerBound) } ?? false }
        r.pause()
        let words = r.words, said = mouth.said.count
        r.giveWay()
        r.startAgain()
        try await until("the same words") { r.words != nil }
        XCTAssertEqual(r.words, words)
        try await until("more was read") { self.mouth.said.count > said }
        XCTAssertNotEqual(mouth.said[said], "John 11, verses 35 to 36")
        r.stop()
    }

    // MARK: The page

    func testAPassageIsChosenAndLearned() async throws {
        let a = try await AtlasTests.atlas(), mine = MineStore.shared, v = a.verse(named: "Ps.117.1")!, id = "Ps.117.1-Ps.117.2"
        try XCTSkipIf(mine.kept.learning[id] != nil || mine.kept.learning["Ps.117.1"] != nil, "kept by whoever uses this phone")
        defer { mine.removeLearning(id); mine.forgetUndo() }
        _ = try await show(NavigationStack { PracticePage(passages: [Passage(verse: v)]) }, .simple)
        try await press("Add more verses")
        _ = try await find("Tap the last verse you want")
        try await press("Verse 2. ")
        try await press("Memorize Psalm 117:1–2")
        _ = try await find("Verse 1. ")
        _ = try await find("Verse 2. ")
        XCTAssertTrue(isThere("Change the verses"))
        XCTAssertNil(mine.kept.learning[id], "choosing keeps nothing")
        try await press("Hear it")
        try await press("Stop")
        XCTAssertTrue(isThere("Change the verses"), "listening first is no reason to start over")
        try await press("Hide a few words")
        XCTAssertFalse(isThere("Change the verses"))
        XCTAssertEqual(mine.kept.learning[id]?.step, 0)
        XCTAssertNil(mine.kept.learning["Ps.117.1"], "the one thing learned is the passage")
        try await press("Hide more words")
        try await press("Hide more words")
        try await press("Hide them all")
        try await press("Check it")
        _ = try await find("Did you have it?")
        try await Task.sleep(for: .milliseconds(800))
        XCTAssertFalse(isThere("Next"), "no verse waits after another")
        try await press("I had it")
        _ = try await find("Well done. It comes back tomorrow.")
        XCTAssertEqual(mine.kept.learning[id]?.step, 1)
    }

    func testTheEndsOfWhatIsChosen() {
        XCTAssertEqual(ChoosePassage.ends(10...10, tapped: 14), 10...14)
        XCTAssertEqual(ChoosePassage.ends(10...14, tapped: 12), 10...12)
        XCTAssertEqual(ChoosePassage.ends(10...14, tapped: 10), 10...10)
        XCTAssertEqual(ChoosePassage.ends(10...14, tapped: 7), 7...14)
    }

    func testEvenTheLongestChapterIsShown() async throws {
        let a = try await AtlasTests.atlas(), p = a.passage(named: "Ps.119.1-Ps.119.176")!
        let clock = ContinuousClock(), from = clock.now
        _ = try await show(NavigationStack { PracticePage(passages: [p]) }, .simple)
        _ = try await find("Verse 1. ")
        print("Psalm 119 as one passage was shown after \(clock.now - from)")
        XCTAssertLessThan(clock.now - from, .seconds(6), "without the compiler's optimizing")
    }
}
