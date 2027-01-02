import CryptoKit
import SwiftUI
import XCTest
@testable import BibleAtlas

/// The reader's own things, held to the site's own code by scripts/mine-fixtures.mjs.
@MainActor final class MineTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Site: Decodable {
            let read: [String: [String: [String: Value]]]
            let copy: String
        }
        enum Value: Decodable, Equatable {
            case text(String), number(Int)
            init(from d: Decoder) throws {
                let c = try d.singleValueContainer()
                if let n = try? c.decode(Int.self) { self = .number(n) } else { self = .text(try c.decode(String.self)) }
            }
        }
        let books: [String]
        let cuts: [String: String]
        let days: [[String]]
        /// What the browser held, and the copy the site saved of it.
        let stored: [String: String]
        let copy: String
        /// What the site made of the app's own file.
        let app: Site
    }

    private static func file(_ name: String) throws -> Data {
        try Data(contentsOf: XCTUnwrap(Bundle(for: MineTests.self).url(forResource: name, withExtension: "json")))
    }

    private let fixtures = try! JSONDecoder().decode(Fixtures.self, from: file("mine-fixtures"))
    private var folder = URL.temporaryDirectory
    private var url: URL { folder.appendingPathComponent("Mine/mine.json") }
    private var now = Date()

    override func setUp() { folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func store() -> MineStore { MineStore(file: MineFile(url: url)) { [unowned self] in now } }
    private func put(_ s: String) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(s.utf8).write(to: url)
    }
    private func files() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)) ?? []).sorted() }

    /// Everything the app can write, and what the file in the bundle was made from.
    private let everything = MineKept(
        learning: ["Ps.23.1": .init(step: 2, due: "2026-12-25"), "John.3.16": .init(step: 0, due: "2026-12-22")],
        notes: ["Rom.8.28": .init(text: "Every trial.\n\nJohn 3:16\nAll / \"things\" \\ “good” é 𝄞", at: "2026-12-22T21:04:05.000Z"), "Gen.1.1": .init(text: "First.", at: "2026-12-20T09:00:00.120Z")],
        highlights: ["John.3.16": .init(color: "#ffd34d", at: "2026-12-22T21:04:05.000Z"), "Ps.3.1": .init(color: "#0a0a40", at: "2026-12-21T21:04:05.000Z")]
    )

    // MARK: As on the site

    func testEveryVerseIsCutAndHiddenAsOnTheSite() async throws {
        let a = try await AtlasTests.atlas()
        var v = 0
        for (b, book) in a.books.enumerated() {
            let text = try await TextStore.shared.book(book.osis)
            var hash = SHA256()
            for verse in text.chapters.joined() {
                let cut = ByHeart(verse.english, verse.lines)
                let shown = cut.lines.map { l in (l.isIndented ? ">" : "") + (l.isTitle ? "#" : "") + l.pieces.map { p in p.word.map { "[\($0):\(p.text)]" } ?? p.text }.joined() }.joined(separator: "\n")
                func list(_ n: [Int]) -> String { n.map(String.init).joined(separator: ",") }
                let said = "\(shown)\n\(cut.words) \(list(ByHeart.rounds(cut.words))) \(list(ByHeart.hidingOrder(cut.words, verse: v)))"
                if let site = fixtures.cuts["\(v)"] { XCTAssertEqual(said, site) }
                hash.update(data: Data("\(v)\n\(said)\n".utf8))
                // Nothing of the verse is lost on its way to the screen either.
                let set = cut.lines.map { l in l.isTitle ? l.pieces.map(\.text).joined() : HeartPart.runs(l).map { $0.pieces.map(\.text).joined() }.joined(separator: " ") }.joined(separator: " ")
                XCTAssertEqual(set.split(separator: " "), verse.english.split(whereSeparator: \.isWhitespace), a.label(v))
                v += 1
            }
            XCTAssertEqual(hash.finalize().map { String(format: "%02x", $0) }.joined().prefix(16).description, fixtures.books[b], book.osis)
        }
        XCTAssertEqual(v, a.n)
    }

    func testTheDaysAVerseComesBackAsOnTheSite() async throws {
        func day(_ s: String, _ step: Int = 0) -> Date {
            let p = s.split(separator: "-").map { Int($0)! }
            var c = Calendar(identifier: .gregorian)
            c.timeZone = .current
            return c.date(from: DateComponents(year: p[0], month: p[1], day: p[2] + step, hour: 21, minute: 4, second: 5))!
        }
        XCTAssertEqual(fixtures.days.count, 64)
        for (way, row) in fixtures.days.enumerated() {
            now = day("2026-10-20", way)
            folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let mine = store()
            mine.startLearning("John.3.16")
            XCTAssertEqual(mine.due, ["John.3.16"])
            for (i, site) in row.enumerated() {
                let had = way >> i & 1 == 0
                let back = mine.said("John.3.16", byHeart: had), l = mine.kept.learning["John.3.16"]!
                XCTAssertEqual("\(had ? "had" : "not") \(back) \(l.step) \(l.due) \(MineDays.words(l.due, today: mine.today))", site, "\(way) \(i)")
                now = day(l.due, i % 3 == 2 ? -1 : 0)
                mine.wake()
            }
            await mine.settled()
            try? FileManager.default.removeItem(at: folder)
        }
    }

    func testTheSiteReadsWhatTheAppWrites() async throws {
        let a = try await AtlasTests.atlas()
        // The site was given exactly this file.
        XCTAssertEqual(String(decoding: try everything.data, as: UTF8.self), String(decoding: try Self.file("mine-app-file"), as: UTF8.self).trimmingCharacters(in: .newlines))
        let site = fixtures.app.read
        XCTAssertEqual(site["atlas.learning"], everything.learning.mapValues { ["step": .number($0.step), "due": .text($0.due)] })
        XCTAssertEqual(site["atlas.notes"], everything.notes.mapValues { ["text": .text($0.text), "at": .text($0.at)] })
        XCTAssertEqual(site["atlas.highlights"], everything.highlights.mapValues { ["color": .text($0.color), "at": .text($0.at)] })
        // The same words in a saved copy, before the line that brings it all back.
        XCTAssertEqual(MineCopy.words(everything, a), fixtures.app.copy)
        XCTAssertTrue(MineCopy.text(everything, a).hasPrefix(fixtures.app.copy))
    }

    func testTheAppReadsWhatTheSiteWrites() async throws {
        let a = try await AtlasTests.atlas()
        // The browser's own lists, as they are kept there.
        let (kept, whole) = try XCTUnwrap(MineKept.read(JSONEncoder().encode(fixtures.stored)))
        XCTAssertTrue(whole)
        XCTAssertEqual(kept.learning, ["Ps.23.1": .init(step: 1, due: "2026-12-23"), "John.3.16": .init(step: 0, due: "2026-12-22")])
        XCTAssertEqual(kept.highlights.mapValues(\.color), ["John.3.16": "#ffd34d", "Gen.1.1": "#0a0a40"])
        XCTAssertEqual(Set(kept.notes.keys), ["Rom.8.28", "Phil.4.13"])
        XCTAssertEqual(MineCopy.words(kept, a), fixtures.copy)
        // The site's own copy: every note word for word, and every verse by its name.
        let copy = try XCTUnwrap(MineCopy.read(Data(fixtures.copy.utf8), a))
        XCTAssertEqual(copy.notes.mapValues(\.text), kept.notes.mapValues { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) })
        XCTAssertEqual(Set(copy.learning.keys), Set(kept.learning.keys))
        XCTAssertEqual(Set(copy.highlights.keys), Set(kept.highlights.keys))
    }

    // MARK: Copies

    func testACopyBringsEverythingBack() async throws {
        let a = try await AtlasTests.atlas()
        let text = MineCopy.text(everything, a)
        XCTAssertEqual(MineCopy.read(Data(text.utf8), a), everything)
        // Lines ended another way, and a mark at the start, as some apps leave them.
        XCTAssertEqual(MineCopy.read(Data(("\u{FEFF}" + text.replacingOccurrences(of: "\r\n", with: "\n")).utf8), a), everything)
        // With its last line spoiled the words are still there to read.
        let spoiled = try XCTUnwrap(MineCopy.read(Data(text.replacingOccurrences(of: "{\"", with: "{“").utf8), a))
        XCTAssertEqual(spoiled.notes["Gen.1.1"]?.text, "First.")
        XCTAssertEqual(spoiled.notes["Rom.8.28"]?.text, everything.notes["Rom.8.28"]?.text)
        XCTAssertEqual(Set(spoiled.highlights.keys), Set(everything.highlights.keys))
        for other in ["", "Shopping", "{}", "[1]", "{\"a\":1}", "My verses and notes, from Bible Atlas\r\n\r\n"] { XCTAssertNil(MineCopy.read(Data(other.utf8), a), other) }
    }

    func testBringingBackLosesNothing() async throws {
        let mine = store()
        mine.write("Gen.1.1", "Mine.")
        mine.write("Rom.8.28", everything.notes["Rom.8.28"]!.text)
        mine.highlight("John.3.16", "#5fcf80")
        mine.startLearning("Ps.23.1")
        let before = mine.kept
        XCTAssertEqual(mine.bringBack(everything), 4)
        XCTAssertEqual(mine.kept.notes["Gen.1.1"]?.text, "Mine.\n\nFirst.")
        XCTAssertEqual(mine.kept.notes["Rom.8.28"], before.notes["Rom.8.28"])
        XCTAssertEqual(mine.kept.highlights["John.3.16"]?.color, now.ISO8601Format() > "2026-12-22T21:04:05Z" ? "#5fcf80" : "#ffd34d")
        XCTAssertEqual(mine.kept.learning["Ps.23.1"]?.step, 2)
        // The same copy again adds nothing.
        XCTAssertEqual(mine.bringBack(everything), 0)
        mine.putBack()
        XCTAssertEqual(mine.kept, before)
        await mine.settled()
        XCTAssertEqual(store().kept, before)
    }

    // MARK: Keeping it

    func testWhatIsKeptIsThereAgain() async throws {
        let mine = store()
        XCTAssertTrue(mine.kept.isEmpty)
        XCTAssertEqual(files(), [])
        mine.highlight("John.3.16", "#ffd34d")
        await mine.settled()
        XCTAssertEqual(store().kept, mine.kept)
        for n in 1...200 { mine.write("John.3.16", String(repeating: "a", count: n)) }
        mine.startLearning("Ps.23.1")
        await mine.settled()
        let again = store()
        XCTAssertEqual(again.kept, mine.kept)
        XCTAssertEqual(again.kept.notes["John.3.16"]?.text.count, 200)
        XCTAssertNotNil(again.kept.notes["John.3.16"]?.at.wholeMatch(of: /\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z/))
        XCTAssertEqual(files(), ["mine.json"])
        XCTAssertTrue(mine.keeps)
        // It goes with the phone's own backup.
        XCTAssertNotEqual(try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        XCTAssertTrue(MineFile.home.url.path.contains("/Library/Application Support/"))
    }

    func testTakingOutAndPuttingBack() async throws {
        let mine = store()
        mine.write("John.3.16", "Loved.")
        mine.highlight("John.3.16", "#ffd34d")
        mine.startLearning("John.3.16")
        let all = mine.kept
        for take in 0..<3 {
            if take == 0 { mine.removeNote("John.3.16") } else if take == 1 { mine.removeHighlight("John.3.16") } else { mine.removeLearning("John.3.16") }
            XCTAssertNotEqual(mine.kept, all)
            XCTAssertNotNil(mine.undo)
            mine.putBack()
            XCTAssertEqual(mine.kept, all)
            XCTAssertNil(mine.undo)
        }
        // Erased by hand, letter by letter.
        let was = mine.kept.notes["John.3.16"]
        mine.write("John.3.16", "L")
        mine.write("John.3.16", " \n")
        XCTAssertNil(mine.kept.notes["John.3.16"])
        mine.removeNote("John.3.16", was: was)
        mine.putBack()
        XCTAssertEqual(mine.kept, all)
        await mine.settled()
        XCTAssertEqual(store().kept, all)
    }

    func testADamagedFileIsPutAside() async throws {
        for bad in ["", "not json", "[1,2]", "{\"version\":1,\"atlas.notes\":{\"Gen.1.1\":{\"text\":\"Cut o"] {
            try? FileManager.default.removeItem(at: folder)
            try put(bad)
            let mine = store()
            XCTAssertTrue(mine.kept.isEmpty)
            XCTAssertNotNil(mine.aside)
            // Only looking leaves it where it is.
            XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), bad)
            mine.highlight("John.3.16", "#ffd34d")
            await mine.settled()
            XCTAssertEqual(files().count, 2)
            XCTAssertEqual(try String(contentsOf: XCTUnwrap(mine.aside), encoding: .utf8), bad)
            XCTAssertEqual(store().kept, mine.kept)
            // The next time the app opens it can still be saved from there.
            XCTAssertEqual(store().aside?.lastPathComponent, mine.aside?.lastPathComponent)
            // Once, not at every change.
            mine.highlight("John.3.17", "#ffd34d")
            await mine.settled()
            XCTAssertEqual(files().count, 2)
        }
    }

    func testAFileFromALaterAppOrPartlySpoiledIsReadAndPutAside() async throws {
        let bad = #"{"version":2,"atlas.new":{},"atlas.notes":{"Gen.1.1":{"text":"Here.","at":"x"},"Gen.1.2":{"text":5}},"atlas.highlights":{"Gen.1.1":{"color":"red","at":""}},"atlas.learning":{"Gen.1.1":{"step":-1,"due":"2026-12-22"}}}"#
        try put(bad)
        let mine = store()
        XCTAssertEqual(mine.kept, MineKept(notes: ["Gen.1.1": .init(text: "Here.", at: "x")]))
        mine.highlight("John.3.16", "#ffd34d")
        await mine.settled()
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(mine.aside), encoding: .utf8), bad)
        XCTAssertEqual(store().kept.notes, mine.kept.notes)
    }

    func testAFileThePhoneWillNotGiveIsNotWrittenOver() async throws {
        try put(String(decoding: everything.data, as: UTF8.self))
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        try XCTSkipIf((try? Data(contentsOf: url)) != nil, "this phone reads it all the same")
        let mine = store()
        XCTAssertTrue(mine.kept.isEmpty)
        mine.highlight("Gen.1.1", "#ffd34d")
        await mine.settled()
        XCTAssertFalse(mine.keeps)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        XCTAssertEqual(MineFile(url: url).read(), .kept(everything, whole: true))
        // Once it does, both are there.
        mine.wake()
        await mine.settled()
        XCTAssertTrue(mine.keeps)
        XCTAssertEqual(mine.kept.notes, everything.notes)
        XCTAssertEqual(mine.kept.highlights.count, 3)
        XCTAssertEqual(store().kept, mine.kept)
    }

    func testAPhoneThatKeepsNothingIsSaidSo() async throws {
        // A file stands where the folder should be.
        try Data().write(to: folder)
        let mine = store()
        mine.write("John.3.16", "Loved.")
        await mine.settled()
        XCTAssertFalse(mine.keeps)
        XCTAssertEqual(mine.kept.notes.count, 1)
        try FileManager.default.removeItem(at: folder)
        mine.wake()
        await mine.settled()
        XCTAssertTrue(mine.keeps)
        XCTAssertEqual(store().kept, mine.kept)
    }

    private final class Full: @unchecked Sendable { var isOn = true }

    func testAFullPhoneIsNotFilledWithCopies() async throws {
        let bad = "not json"
        try put(bad)
        let full = Full(), mine = MineStore(file: MineFile(url: url) { if full.isOn { throw CocoaError(.fileWriteOutOfSpace) } else { try $0.write(to: $1, options: .atomic) } })
        for n in 1...5 {
            mine.write("John.3.16", String(repeating: "a", count: n))
            await mine.settled()
            XCTAssertFalse(mine.keeps)
        }
        XCTAssertEqual(files(), ["mine.json"])
        XCTAssertNotNil(mine.aside)
        full.isOn = false
        mine.wake()
        await mine.settled()
        XCTAssertTrue(mine.keeps)
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(mine.aside), encoding: .utf8), bad)
        XCTAssertEqual(store().kept.notes["John.3.16"]?.text, "aaaaa")
    }

    func testAColorHereStandsOverACopyThatDoesNotSayIt() async throws {
        let a = try await AtlasTests.atlas(), mine = store()
        mine.highlight("John.3.16", "#5fcf80")
        // The site's own copy has the verse's name and no color.
        let copy = try XCTUnwrap(MineCopy.read(Data(fixtures.copy.utf8), a))
        XCTAssertNotNil(copy.highlights["John.3.16"])
        mine.bringBack(copy)
        XCTAssertEqual(mine.kept.highlights["John.3.16"]?.color, "#5fcf80")
        XCTAssertEqual(mine.kept.highlights["Gen.1.1"]?.color, "#ffd34d")
        XCTAssertNotNil(mine.kept.highlights["Gen.1.1"]?.at.wholeMatch(of: /\d{4}-\d\d-\d\dT[0-9:.]+Z/))
        await mine.settled()
    }

    func testAClockSetBackHidesNoVerse() async throws {
        let mine = store()
        mine.startLearning("John.3.16")
        mine.startLearning("Ps.23.1")
        for _ in 0..<5 {
            mine.said("Ps.23.1", byHeart: true)
            now += 40 * 86_400
            mine.wake()
        }
        // A month away is as far as any verse is put off.
        let month = mine.said("Ps.23.1", byHeart: true)
        XCTAssertEqual(mine.due, ["John.3.16"])
        XCTAssertTrue(MineDays.words(month, today: mine.today).hasPrefix("on "))
        now -= 400 * 86_400
        mine.wake()
        XCTAssertEqual(Set(mine.due), ["John.3.16", "Ps.23.1"])
        let step = try XCTUnwrap(mine.kept.learning["Ps.23.1"]?.step)
        XCTAssertEqual(mine.said("Ps.23.1", byHeart: true), MineDays.name(now, ahead: 30))
        XCTAssertEqual(mine.kept.learning["Ps.23.1"]?.step, step + 1)
        XCTAssertEqual(mine.due, ["John.3.16"])
        // Nor is one ready early for a day's flight west.
        now -= 86_400
        mine.wake()
        XCTAssertEqual(mine.due, ["John.3.16"])
        await mine.settled()
    }

    func testUndoIsForWhatWasDoneLast() async throws {
        let mine = store()
        mine.write("John.3.16", "Loved.")
        mine.highlight("John.3.16", "#ffd34d")
        mine.removeHighlight("John.3.16")
        // A note that is opened and not changed takes nothing away.
        mine.write("John.3.16", "Loved.")
        XCTAssertNotNil(mine.undo)
        // Said after a copy was brought back: Undo would take the saying back too.
        mine.bringBack(MineKept(learning: ["John.3.16": .init(step: 1, due: MineDays.name(now))]))
        XCTAssertNotNil(mine.undo)
        mine.said("John.3.16", byHeart: true)
        XCTAssertNil(mine.undo)
        await mine.settled()
    }

    func testALetterInANoteDrawsNoVerseAgain() async throws {
        let mine = store()
        mine.highlight("John.3.16", "#ffd34d")
        mine.write("John.3.16", "L")
        XCTAssertEqual(mine.colors, ["John.3.16": "#ffd34d"])
        XCTAssertEqual(mine.written, ["John.3.16"])
        let drawn = Full()
        drawn.isOn = false
        withObservationTracking { _ = (mine.colors, mine.written) } onChange: { drawn.isOn = true }
        mine.write("John.3.16", "Loved.")
        mine.startLearning("John.3.16")
        XCTAssertFalse(drawn.isOn)
        mine.removeNote("John.3.16")
        XCTAssertTrue(drawn.isOn)
        XCTAssertEqual(mine.written, [])
        await mine.settled()
        XCTAssertEqual(store().colors, mine.colors)
    }

    // MARK: Colors

    func testEveryHighlightCanBeRead() throws {
        func linear(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        func light(_ c: [Double]) -> Double { 0.2126 * linear(c[0]) + 0.7152 * linear(c[1]) + 0.0722 * linear(c[2]) }
        func named(_ s: String, _ dark: Bool) -> [Double] {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(named: s)!.resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light)).getRed(&r, green: &g, blue: &b, alpha: &a)
            return [r, g, b]
        }
        var worst = 99.0
        for dark in [false, true] {
            let ink = light(named("Ink", dark)), page = named("Page", dark), part = dark ? Tint.byNight : Tint.byDay
            for r in stride(from: 0, through: 255, by: 51) { for g in stride(from: 0, through: 255, by: 51) { for b in stride(from: 0, through: 255, by: 51) {
                let hex = String(format: "#%02x%02x%02x", r, g, b), t = Tint(hex)
                let laid = zip([t.r, t.g, t.b], page).map { $0 * part + $1 * (1 - part) }
                let l = light(laid), ratio = (max(l, ink) + 0.05) / (min(l, ink) + 0.05)
                worst = min(worst, ratio)
                XCTAssertGreaterThan(ratio, 5.5, "\(hex) \(dark)")
                // And seen: it stands off the page itself.
                XCTAssertGreaterThan(zip(laid, page).map { abs($0 - $1) }.max()!, 0.035, "\(hex) \(dark)")
            } } }
        }
        print("The least contrast of a highlight with its words: \(worst)")
        // Black is lifted to the gray of oklch(0.72 0 0), as a browser draws it.
        XCTAssertEqual(Tint("#000000").r, 0.646, accuracy: 0.004)
        XCTAssertEqual(Tint("#000000").r, Tint("#000000").b, accuracy: 0.002)
        // Those on offer are light enough as they are, but for none.
        for c in MineColors.ready { XCTAssertEqual(Color(picked: c.color).picked, c.color) }
    }

    func testTheReadersOwnColorsStayOnOffer() {
        var h: [String: MineKept.Highlight] = [:]
        for (i, c) in ["#111111", "#222222", "#ffd34d", "#111111", "#333333", "#444444"].enumerated() { h["Gen.1.\(i + 1)"] = .init(color: c, at: "2026-12-22T21:04:0\(i).000Z") }
        XCTAssertEqual(MineColors.mixed(h), ["#444444", "#333333", "#111111"])
    }

    func testNamesOfVerses() async throws {
        let a = try await AtlasTests.atlas()
        for v in stride(from: 0, to: a.n, by: 7) {
            XCTAssertEqual(a.verse(named: a.osis(v)), v)
            XCTAssertEqual(a.verse(labeled: a.label(v)), v)
        }
        for bad in ["", "John", "John.3", "John.3.99", "John.99.1", "John.0.1", "John.3.0", "Foo.1.1", "John.3.16.1", "John.x.1"] { XCTAssertNil(a.verse(named: bad), bad) }
        for bad in ["Psalms 23:1", "John 3:16 ", "John 3:99", "See John 3:16"] { XCTAssertNil(a.verse(labeled: bad), bad) }
    }
}

/// The reader's own pages on the screen.
@MainActor final class MinePagesTests: PageTestCase {
    /// Where the words are: the dark points of a picture of this.
    private func ink(_ words: some View, _ width: CGFloat) async throws -> [Int] {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first!
        let w = UIWindow(windowScene: scene), size = CGSize(width: width + 40, height: 400)
        w.overrideUserInterfaceStyle = .light
        w.rootViewController = UIHostingController(rootView: words.frame(width: width, alignment: .leading).frame(width: size.width, height: size.height, alignment: .top).background(.white).ignoresSafeArea())
        w.makeKeyAndVisible()
        defer { w.isHidden = true }
        try await Task.sleep(for: .milliseconds(120))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in w.drawHierarchy(in: w.bounds, afterScreenUpdates: true) }
        var out = [UInt8](repeating: 255, count: Int(size.width * size.height) * 4)
        let g = CGContext(data: &out, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: Int(size.width) * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        g.draw(image.cgImage!, in: CGRect(origin: .zero, size: size))
        return stride(from: 0, to: out.count, by: 4).filter { out[$0] < 90 && out[$0 + 1] < 90 }
    }

    func testAHighlightMovesNoWord() async throws {
        let a = try await AtlasTests.atlas()
        for v in a.verses(in: Place(book: 42, chapter: 1)).prefix(12) {
            let words = Text(a.bsb[v]).font(.system(size: 20, design: .serif)).lineSpacing(6)
            let plain = try await ink(words, 321), lit = try await ink(words.tinted("#ffd34d"), 321)
            XCTAssertGreaterThan(plain.count, 300)
            // The color under a letter's edge changes how dark it is, and nothing else.
            XCTAssertLessThan(Set(plain).symmetricDifference(lit).count, plain.count / 4, a.label(v))
        }
    }

    func testAVerseIsLearnedByVoiceOver() async throws {
        let a = try await AtlasTests.atlas(), v = a.verse(Place(book: 42, chapter: 11), 35), id = a.osis(v), mine = MineStore.shared
        try XCTSkipIf(mine.kept.learning[id] != nil, "kept by whoever uses this phone")
        defer { mine.removeLearning(id); mine.forgetUndo() }
        _ = try await show(NavigationStack { PracticePage(passages: [Passage(verse: v)]) }, .simple)
        _ = try await find("Read it out loud, once or twice.")
        XCTAssertNil(mine.kept.learning[id])
        try await press("Hide a few words")
        XCTAssertEqual(mine.kept.learning[id]?.step, 0)
        let blank = try await find("Hidden word")
        XCTAssertTrue(blank.accessibilityActivate())
        try await press("Hide them all")
        try await press("Check it")
        _ = try await find("Did you have it?")
        // An answer too soon after the question came is taken for a second tap.
        try await Task.sleep(for: .milliseconds(800))
        try await press("I had it")
        _ = try await find("Well done. It comes back tomorrow.")
        XCTAssertEqual(mine.kept.learning[id]?.step, 1)
    }

    func testTheLineBeingWrittenIsInSight() async throws {
        let a = try await AtlasTests.atlas(), v = a.verse(Place(book: 42, chapter: 3), 17), id = a.osis(v), mine = MineStore.shared
        let had = mine.kept.notes[id]
        defer { mine.write(id, had?.text ?? "") }
        mine.write(id, "")
        _ = try await show(OwnNotePage(verse: v), .simple)
        _ = try await find("Your note on John 3:17")
        func box(_ x: UIView) -> UITextView? { (x as? UITextView) ?? x.subviews.lazy.compactMap(box).first }
        let field = try XCTUnwrap(box(window))
        XCTAssertTrue(field.becomeFirstResponder())
        // The keyboard comes up first, where there is one.
        try await Task.sleep(for: .milliseconds(1000))
        for n in 1...60 { field.insertText("Line \(n) of what I want to say.\n") }
        field.insertText("The last of it.")
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertTrue(mine.kept.notes[id]?.text.hasSuffix("The last of it.") == true)
        let caret = field.convert(field.caretRect(for: field.selectedTextRange!.end), to: window)
        let done = try await find("Done").accessibilityFrame
        XCTAssertLessThan(caret.maxY, done.minY)
        XCTAssertGreaterThan(caret.minY, 60)
        // Typing that comes after it was deleted does not bring it back.
        try await press("Delete")
        try await press("Delete note")
        try await Task.sleep(for: .milliseconds(700))
        field.insertText("x")
        XCTAssertNil(mine.kept.notes[id])
        XCTAssertEqual(mine.undo?.words, "Note deleted.")
        mine.forgetUndo()
    }
}
