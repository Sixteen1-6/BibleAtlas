import MediaPlayer
import SwiftUI
import XCTest
@testable import BibleAtlas

/// Reading out loud and listening, with a mouth and an ear that are silent.
@MainActor final class AloudTests: PageTestCase {
    private var mouth: SilentMouth!

    override func setUp() async throws {
        try await super.setUp()
        let mouth = SilentMouth()
        mouth.pace = 0.01
        self.mouth = mouth
        Aloud.mouth = { mouth }
        ScriptedEar.script = []
        ScriptedEar.pace = 0.01
        ScriptedEar.trouble = nil
        ScriptedEar.opening = 0
        ScriptedEar.late = ""
    }

    private final class Playing: TakesTurns {
        var paused = 0, gaveWay = 0
        func pause() { paused += 1 }
        func giveWay() { gaveWay += 1 }
    }

    private let john = "For God so loved the world that He gave His one and only Son, that everyone who believes in Him shall not perish but have eternal life."

    // MARK: Phrases

    func testEveryVerseIsReadInPhrases() async throws {
        let a = try await AtlasTests.atlas()
        for v in 0..<a.n where !a.bsb[v].isEmpty {
            let cut = ByHeart(a.bsb[v], []), phrases = cut.phrases
            XCTAssertEqual(phrases.flatMap(\.words), Array(0..<cut.words), a.label(v))
            XCTAssertTrue(phrases.allSatisfy { $0.words.count <= ByHeart.longest && !$0.spoken.isEmpty }, a.label(v))
            XCTAssertNil(phrases.map(\.spoken).joined().firstMatch(of: /[A-Z]{2}/), a.label(v))
        }
    }

    func testAVerseBreathesWhereItReads() async throws {
        XCTAssertEqual(ByHeart(john, []).phrases.map(\.spoken), ["For God so loved the world", "that He gave His one and only Son,", "that everyone who believes in Him shall not perish", "but have eternal life."])
        XCTAssertEqual(ByHeart("Jesus wept.", []).phrases.map(\.spoken), ["Jesus wept."])
        let a = try await AtlasTests.atlas(), v = a.verse(named: "Ps.23.1")!
        let psalm = await ReadToMe.Verse.load(Passage(verse: v), a)
        XCTAssertEqual(psalm.spokenName, "Psalm 23, verse 1")
        XCTAssertTrue(psalm.cut.phrases[0].spoken.hasPrefix("The Lord is my shepherd"), psalm.cut.phrases[0].spoken)
    }

    // MARK: What was heard

    private func missed(_ verse: String, _ heard: String) -> [String] {
        let words = ByHeart(verse, []).said, found = HeardWords(words).find(heard)
        return words.indices.filter { !found.words.contains($0) }.map { words[$0] }
    }

    func testAVerseSaidWellIsHeardWhole() async throws {
        let a = try await AtlasTests.atlas()
        for v in stride(from: 0, to: a.n, by: 61) where !a.bsb[v].isEmpty {
            let words = ByHeart(a.bsb[v], []).said, found = HeardWords(words).find(a.bsb[v])
            XCTAssertEqual(found.words.count, words.count, a.label(v))
            XCTAssertEqual(found.reached, words.count - 1, a.label(v))
        }
    }

    /// What the iPhone's own listener made of these verses, read to it as files.
    func testMishearingIsForgiven() {
        XCTAssertEqual(missed("Parthians, Medes, and Elamites; residents of Mesopotamia, Judea and Cappadocia, Pontus and Asia,", "Carthians, maids, and Elamites, residents of Mesopotamia, Judea, and Cappadocia, Pontus and Asia."), [])
        XCTAssertEqual(missed("Then Nebuchadnezzar, furious with rage, summoned Shadrach, Meshach, and Abednego.", "and Nebuchadnezzar, furious with rage, summoned Shadrach, Mashach, and Abed nego"), ["Then"])
        XCTAssertEqual(missed("Now faith is the assurance of what we hope for and the certainty of what we do not see.", "Now faith is the assurance of what we hope for in the certainty of what we do not see."), [])
        XCTAssertEqual(missed("He was five years old when the report about Saul and Jonathan came from Jezreel.", "He was 5 years old when the report about Saul and Jonathan came from Jezreel."), [])
        XCTAssertEqual(missed("And I heard the number of those who were sealed, 144,000 from all the tribes of Israel:", "And I heard the number of those who were sealed, 144,000 from all the tribes of Israel."), [])
    }

    func testAWordLeftOutIsSeen() {
        XCTAssertEqual(missed(john, "For God so loved the world that he gave his only son that everyone who believes in him shall not perish but have life"), ["one", "and", "eternal"])
        XCTAssertEqual(missed(john, "For God so loved the world"), Array(ByHeart(john, []).said.dropFirst(6)))
        XCTAssertEqual(missed(john, ""), ByHeart(john, []).said)
        XCTAssertEqual(missed(john, "what time is dinner tonight").count, 27)
        // Begun again after a slip: all of it was said.
        XCTAssertEqual(missed(john, "For God so loved the world that he for God so loved the world that he gave his one and only son that everyone who believes in him shall not perish but have eternal life"), [])
    }

    func testWhereTheReaderIs() {
        let w = HeardWords(ByHeart(john, []).said)
        XCTAssertEqual(w.find("For God so").reached, 2)
        XCTAssertEqual(w.find("that").reached, -1, "one small word far ahead says nothing")
        // The last words again, or a pause word, are not the next ones.
        XCTAssertEqual(w.find("For God so loved the world that he gave his one and only son that everyone who believes in him shall not perish but have but have").reached, 24)
        XCTAssertEqual(w.find("For God so loved the world that he gave his one and only son for God so loved").reached, 3, "back at the start")
        XCTAssertEqual(w.find("For God so loved the world um").reached, 5)
        for said in ["Jesus Jesus", "Jesus um", "Jesus wait"] { XCTAssertEqual(HeardWords(["Jesus", "wept"]).find(said).reached, 0, said) }
        // Two words short of the end, whatever is said: only the last word ends it.
        XCTAssertEqual(w.find("shall not perish but have something other").reached, w.count - 2)
        // One small word that also stands far ahead moves nobody there, until more follows.
        let stray = w.find("For God so loved the world and")
        XCTAssertEqual(stray.words, Set(0..<6))
        XCTAssertEqual(stray.reached, 5)
        XCTAssertEqual(w.find("the").reached, -1)
        XCTAssertEqual(w.find("For God so loved the world and he gave").reached, 8)
        XCTAssertEqual(w.find("For God so loved the world and only son").reached, 13)
        // Whether it is the verse that is being said.
        XCTAssertTrue(w.find("For God so loved for God").isOnIt)
        XCTAssertFalse(w.find("For God so loved and now the weather").isOnIt)
        // The last word misheard is still the end.
        XCTAssertEqual(w.find(john.replacingOccurrences(of: "life.", with: "light")).reached, w.count - 1)
    }

    /// Back to the start after every word, and on from there a word at a time.
    func testGoingBackToTheStartNeverEndsIt() async throws {
        let a = try await AtlasTests.atlas()
        var over: [String] = [], off = 0, all = 0, steps = 0
        let verses = ["John.3.16", "Rom.5.8", "Ps.51.10", "Josh.1.9", "Gal.2.20", "Prov.3.5", "Rom.6.23", "Ps.119.105"]
        for v in verses.map({ a.verse(named: $0)! }) + Array(stride(from: 5, to: a.n, by: 1501)) where !a.bsb[v].isEmpty {
            let words = ByHeart(a.bsb[v], []).said, w = HeardWords(words)
            for k in stride(from: 2, to: words.count, by: 3) {
                all += 1
                var last = HeardWords.Found(), run = 0
                for q in 1..<words.count {
                    last = w.find((words[..<k] + words[..<q]).joined(separator: " "))
                    steps += 1
                    run = last.isOver ? run + 1 : 0
                    // "All day" and then "Long may he live" sounds like "all day long" for a word or two, and they speak on.
                    if run > 2 { over.append("\(a.label(v)), back after \(k), at \(q)") }
                    if q > 2, last.reached != q - 1 { off += 1 }
                }
                last = w.find((words[..<k] + words).joined(separator: " "))
                XCTAssertTrue(last.isOver, a.label(v))
                XCTAssertEqual(last.words.count, words.count, a.label(v))
            }
        }
        print("Went back \(all) times: over too early \(over.count), place wrong \(off) of \(steps)", over)
        XCTAssertEqual(over, [])
        XCTAssertLessThan(off * 20, steps)
    }

    func testTheLastPhraseAgain() {
        for verse in ["Your word is a lamp to my feet and a light to my path.", "For the wages of sin is death, but the gift of God is eternal life in Christ Jesus our Lord."] {
            let words = ByHeart(verse, []).said, w = HeardWords(words)
            for k in 1...6 {
                let f = w.find((words + words.suffix(k)).joined(separator: " "))
                XCTAssertTrue(f.isOver, "\(k)")
                XCTAssertEqual(f.words.count, words.count, "\(k)")
            }
        }
    }

    func testARemarkIsNotTheLastWord() {
        for verse in [john, "They came out of the land of Egypt"] {
            let words = ByHeart(verse, []).said, w = HeardWords(words)
            for said in ["okay", "oh", "what", "what is it", "let me think", "I forgot"] {
                let f = w.find((words.dropLast() + [said]).joined(separator: " "))
                XCTAssertFalse(f.isOver, said)
                XCTAssertEqual(f.reached, words.count - 2, said)
            }
        }
    }

    func testAnotherSpellingIsTheSameWord() {
        for (read, heard) in [("here", "hear"), ("peace", "piece"), ("led", "lead"), ("ate", "8"), ("plow", "plough"), ("gray", "grey"), ("hour", "our")] {
            XCTAssertEqual(missed("Then \(read) they came", "then \(heard) they came"), [], read)
        }
    }

    func testTheLongestVerseIsFollowedInTime() async throws {
        let a = try await AtlasTests.atlas(), verse = a.bsb.max { $0.count < $1.count }!, w = HeardWords(ByHeart(verse, []).said)
        let took = ContinuousClock().measure { XCTAssertEqual(w.find(verse).words.count, w.count) }
        print("The longest verse, \(w.count) words: \(took)")
        XCTAssertLessThan(took, .milliseconds(400), "without the compiler's optimizing")
    }

    // MARK: Hear it

    private func reading(_ names: [String]) async throws -> [ReadToMe.Verse] {
        let a = try await AtlasTests.atlas()
        var out: [ReadToMe.Verse] = []
        for n in names { out.append(await .load(a.passage(named: n)!, a)) }
        return out
    }

    func testAPhraseThenYourTurn() async throws {
        let r = ReadToMe()
        r.patience = (0, 0.05)
        r.start(try await reading(["John.3.16"]), whole: false)
        try await until("your turn") { r.doing == .yourTurn }
        XCTAssertEqual(r.words, 0..<6)
        try await until("done") { r.doing == .done }
        XCTAssertEqual(mouth.said.count, 4)
        XCTAssertFalse(mouth.isOpen)
        XCTAssertFalse(SoundTurn.isLent)
    }

    func testHandsFreePausesAndGoesOn() async throws {
        let center = MPNowPlayingInfoCenter.default(), was = [MPMediaItemPropertyTitle: "John 1"]
        center.nowPlayingInfo = was
        defer { center.nowPlayingInfo = nil }
        let r = ReadToMe()
        r.patience = (0, 0.05)
        r.start(try await reading(["John.11.35", "John.3.16"]), whole: true)
        try await until("the first phrase") { r.words != nil }
        r.pause()
        let said = mouth.said.count
        XCTAssertEqual(center.nowPlayingInfo?[MPMediaItemPropertyTitle] as? String, "Jesus wept.")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(mouth.said.count, said, "paused is silent")
        XCTAssertFalse(mouth.isOpen, "the headphones' button must find it paused")
        r.goOn()
        try await until("done") { r.doing == .done }
        // The phrase it was paused in is read again from its start.
        XCTAssertEqual(mouth.said, ["John 11, verse 35", "Jesus wept.", "Jesus wept.", "John 3, verse 16"] + ByHeart(john, []).phrases.map(\.spoken) + [john])
        XCTAssertEqual(center.nowPlayingInfo?[MPMediaItemPropertyTitle] as? String, "John 1", "the lock screen is as it was")
    }

    func testOnToTheNextVerseAndBack() async throws {
        let r = ReadToMe()
        r.patience = (0, 5)
        r.start(try await reading(["John.11.35", "John.3.16"]), whole: true)
        try await until("reading") { r.doing == .reading }
        r.nextVerse()
        XCTAssertTrue(r.isOn)
        try await until("the second") { r.at == 1 }
        r.nextVerse()
        try await until("done") { r.doing == .done }
    }

    func testHearItAgainIsTheSamePhrase() async throws {
        let r = ReadToMe()
        r.patience = (0, 5)
        r.start(try await reading(["John.3.16"]), whole: false)
        try await until("your turn") { r.doing == .yourTurn }
        r.next()
        try await until("your turn again") { r.doing == .yourTurn && r.words == 6..<14 }
        r.pause()
        r.back()
        try await until("read again") { self.mouth.said.count == 3 }
        XCTAssertEqual(r.words, 6..<14)
        r.stop()
    }

    func testNoSoundIsSaidSo() async throws {
        mouth.isBusy = true
        let r = ReadToMe()
        r.start(try await reading(["John.11.35"]), whole: false)
        try await until("busy") { r.isBusy }
        XCTAssertEqual(r.doing, .paused)
        r.stop()
        XCTAssertFalse(SoundTurn.isLent)
    }

    // MARK: Whose sound it is

    func testAPracticeOnlyBorrowsTheSound() async throws {
        let player = Playing(), r = ReadToMe()
        SoundTurn.take(player)
        defer { SoundTurn.leave(player) }
        r.start(try await reading(["John.3.16"]), whole: false)
        XCTAssertEqual(player.paused, 1)
        XCTAssertEqual(player.gaveWay, 0, "its bar stays")
        XCTAssertFalse(SoundTurn.isFree(for: player), "the headphones' button is the practice's")
        r.stop()
        XCTAssertTrue(SoundTurn.holder === player)
        // The reader plays a chapter while a verse is being read: the verse stops.
        r.start(try await reading(["John.3.16"]), whole: false)
        SoundTurn.take(player)
        XCTAssertEqual(r.doing, .nothing)
        XCTAssertTrue(SoundTurn.holder === player)
        XCTAssertEqual(player.gaveWay, 0)
    }

    // MARK: Say it

    private func saying(_ script: [(Double, String)], whispers: Bool, wait: Double = 1) -> SayIt {
        ScriptedEar.script = script.map { (after: $0.0, words: $0.1) }
        let s = SayIt()
        s.pace = .init(end: 0.1, pause: 0.3, first: 0.3, noisy: 3, wait: wait, echo: 0.01, look: 0.02)
        s.start(ByHeart(john, []), whispers: whispers)
        return s
    }

    func testWordsLightUpAndItEndsByItself() async throws {
        let s = saying([(0, john)], whispers: false)
        try await until("some of it") { !s.heard.isEmpty }
        XCTAssertLessThan(s.heard.count, 27)
        try await until("done") { s.doing == .done }
        XCTAssertEqual(s.heard.count, 27)
        XCTAssertEqual(s.missed, [])
        XCTAssertEqual(mouth.said, [])
        XCTAssertFalse(SoundTurn.isLent)
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
    }

    func testAPauseBringsTheNextWord() async throws {
        let s = saying([(0, "For God so loved the"), (0.45, "world that he gave his one and only son that everyone who believes in him shall not perish but have eternal life")], whispers: true)
        try await until("done") { s.doing == .done }
        XCTAssertEqual(mouth.said, ["world"])
        XCTAssertEqual(s.helped, [5])
        XCTAssertEqual(s.missed, [])
    }

    func testItStopsWhenTheReaderHasGone() async throws {
        let s = saying([(0, "For God so loved the")], whispers: true)
        try await until("done") { s.doing == .done }
        XCTAssertEqual(mouth.said, ["world", "world that He gave His one and only Son,"])
        XCTAssertEqual(s.missed, Set(14..<27))
    }

    func testStoppingAndNoMicrophone() async throws {
        let s = saying([(0, "For God")], whispers: false, wait: 5)
        try await until("heard") { s.heard.count == 2 }
        s.finish()
        XCTAssertEqual(s.doing, .finishing)
        try await until("done") { s.doing == .done }
        XCTAssertEqual(s.heard, [0, 1])
        ScriptedEar.trouble = .notAllowed
        s.start(ByHeart(john, []), whispers: false)
        try await until("told") { s.trouble == .notAllowed }
        XCTAssertEqual(s.doing, .nothing)
        XCTAssertFalse(SoundTurn.isLent)
    }

    func testWhatIsMadeOutLateStillCounts() async throws {
        ScriptedEar.late = "have eternal life"
        let s = saying([(0, String(john.dropLast(" have eternal life.".count)))], whispers: false, wait: 5)
        try await until("most of it") { s.heard.count == 24 }
        s.finish()
        try await until("done") { s.doing == .done }
        XCTAssertEqual(s.missed, [])
    }

    func testBeingCutOffAsksNothing() async throws {
        let s = saying([(0, "For God")], whispers: true, wait: 5)
        try await until("heard") { s.heard.count == 2 }
        NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        XCTAssertEqual(s.doing, .nothing)
        XCTAssertTrue(s.wasCut)
        XCTAssertEqual(s.heard, [])
        XCTAssertFalse(SoundTurn.isLent)
        // While it still gets ready, too.
        ScriptedEar.opening = 5
        s.start(ByHeart(john, []), whispers: true)
        XCTAssertFalse(s.wasCut)
        NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        XCTAssertEqual(s.doing, .nothing)
        XCTAssertTrue(s.wasCut)
        // The reader's own key, before it listened, is no cut.
        s.start(ByHeart(john, []), whispers: true)
        s.finish()
        XCTAssertEqual(s.doing, .nothing)
        XCTAssertFalse(s.wasCut)
    }

    /// A television goes on and on after the verse, or in the middle of it.
    func testOtherVoicesDoNotKeepItListening() async throws {
        let talk = String(repeating: "tonight cloudy skies bring heavy traffic downtown ", count: 60)
        let s = saying([(0, john + " " + talk)], whispers: false, wait: 5)
        s.pace.noisy = 0.5
        try await until("done") { s.doing == .done }
        XCTAssertEqual(s.missed, [])
        let half = saying([(0, "For God so loved the world " + talk)], whispers: false, wait: 0.3)
        try await until("done") { half.doing == .done }
        XCTAssertEqual(half.heard, Set(0..<6))
        let long = saying([(0, String(repeating: "For God so loved ", count: 200))], whispers: false, wait: 5)
        long.pace.most = 0.3
        long.pace.each = 0
        try await until("done") { long.doing == .done }
    }

    func testAStrayWordDoesNotMoveTheWhisper() async throws {
        let s = saying([(0, "For God so loved the world and")], whispers: true)
        try await until("whispered") { !self.mouth.said.isEmpty }
        XCTAssertEqual(mouth.said, ["that"])
        s.clear()
    }

    func testAPausedPracticeIsInNobodysWay() async throws {
        let r = ReadToMe()
        r.patience = (0, 5)
        r.start(try await reading(["John.3.16"]), whole: false)
        try await until("your turn") { r.doing == .yourTurn }
        XCTAssertTrue(SoundTurn.isPracticing)
        r.pause()
        XCTAssertTrue(SoundTurn.isLent)
        XCTAssertFalse(SoundTurn.isPracticing)
        r.stop()
    }

    /// Said to the end, but still speaking: from the start once more.
    func testItDoesNotEndWhileTheySpeak() async throws {
        let s = saying([(0, "For God so loved the world that he gave " + john)], whispers: true)
        ScriptedEar.pace = 0.05
        try await until("done") { s.doing == .done }
        XCTAssertEqual(s.missed, [])
        XCTAssertEqual(mouth.said, [])
    }

    // MARK: On the page

    func testHandsFreeGoesOnAfterSomethingElsePlayed() async throws {
        let a = try await AtlasTests.atlas(), other = Playing()
        defer { SoundTurn.leave(other) }
        _ = try await show(NavigationStack { HandsFreePage(passages: ["John.3.16", "John.11.35"].map { a.passage(named: $0)! }) }, .simple)
        _ = try await find("Now you say it.")
        try await press("Next verse")
        _ = try await find("Verse 2 of 2.")
        try await press("Pause")
        _ = try await find("Paused.")
        SoundTurn.take(other)
        _ = try await find("Something else is playing. Verse 2 of 2.")
        XCTAssertFalse(said().contains { $0.accessibilityLabel == "Pause" })
        let before = mouth.said.count
        try await press("Go on")
        try await until("the second verse") { self.mouth.said.count > before }
        XCTAssertEqual(mouth.said[before], "John 11, verse 35")
    }

    func testBeingCutOffLeavesTheVerseHidden() async throws {
        let a = try await AtlasTests.atlas(), v = a.verse(named: "John.11.35")!, id = a.osis(v), mine = MineStore.shared
        try XCTSkipIf(mine.kept.learning[id] != nil, "kept by whoever uses this phone")
        defer { mine.removeLearning(id); mine.forgetUndo() }
        _ = try await show(NavigationStack { PracticePage(passages: [Passage(verse: v)]) }, .simple)
        try await press("Hide a few words")
        try await press("Hide them all")
        ScriptedEar.script = [(9, "Jesus wept")]
        try await press("Say it")
        _ = try await find("Say it out loud. Pause, and the next word is whispered.")
        NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        _ = try await find("The iPhone stopped listening. Say it again when you are ready.")
        _ = try await find("Check it")
        XCTAssertFalse(said().contains { $0.accessibilityLabel == "Not yet" })
        // The microphone is refused, and the reader goes on without it.
        ScriptedEar.trouble = .busy
        try await press("Say it")
        _ = try await find("The microphone is in use. You can go on without it.")
        try await press("Check it")
        _ = try await find("Did you have it?")
    }

    func testAVerseIsHeardAndSaidOnThePage() async throws {
        let a = try await AtlasTests.atlas(), v = a.verse(named: "John.11.35")!, id = a.osis(v), mine = MineStore.shared
        try XCTSkipIf(mine.kept.learning[id] != nil, "kept by whoever uses this phone")
        defer { mine.removeLearning(id); mine.forgetUndo() }
        _ = try await show(NavigationStack { PracticePage(passages: [Passage(verse: v)]) }, .simple)
        try await press("Hear it")
        _ = try await find("Now you say it.")
        try await press("Next phrase")
        _ = try await find("Hear it again, or hide a few words.")
        XCTAssertNil(mine.kept.learning[id], "listening keeps nothing")
        try await press("Hide a few words")
        try await press("Hide them all")
        ScriptedEar.script = [(0.5, "Jesus wept")]
        try await press("Say it")
        _ = try await find("Say it out loud. Pause, and the next word is whispered.")
        _ = try await find("I said it")
        _ = try await find("The iPhone heard every word. Did you have it?")
        XCTAssertEqual(mine.kept.learning[id]?.step, 0, "the phone never says it for the reader")
        // A second tap on "I said it" lands here, before the question was seen.
        try await press("I had it")
        XCTAssertEqual(mine.kept.learning[id]?.step, 0)
        try await Task.sleep(for: .milliseconds(800))
        try await press("I had it")
        _ = try await find("Well done. It comes back tomorrow.")
    }
}
