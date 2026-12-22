// "Your own audio": names and captions against the site's own code, zips, and
// real adding and playing. Every sound here is silence made on the spot, and
// every test keeps its files in a folder of its own.

import AVFoundation
import Compression
import MediaPlayer
import SwiftUI
import XCTest
import zlib
@testable import BibleAtlas

@MainActor
final class AudioTests: XCTestCase {
    private var folder: URL!
    private var saved: UserDefaults!
    private var player: Player!
    private var atlas: Atlas!
    private var own: OwnAudioShelf { player.own! }

    override func setUp() async throws {
        atlas = try await AtlasTests.atlas()
        folder = URL.temporaryDirectory.appendingPathComponent("AudioTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        saved = UserDefaults(suiteName: folder.lastPathComponent)
        player = openApp()
    }

    override func tearDown() async throws {
        player.close()
        saved.removePersistentDomain(forName: folder.lastPathComponent)
        try FileManager.default.removeItem(at: folder)
    }

    /// A player as the app has it when it opens, over this test's folder.
    private func openApp() -> Player {
        let p = Player()
        p.begin(atlas: atlas, own: OwnAudioShelf(books: atlas.books, folder: folder.appendingPathComponent("kept")), saved: saved)
        return p
    }

    // MARK: Helpers

    private func place(_ osis: String, _ chapter: Int) -> Place { Place(book: atlas.books.firstIndex { $0.osis == osis }!, chapter: chapter) }
    private func osis(_ p: Place?) -> String { p.map { "\(atlas.books[$0.book].osis) \($0.chapter)" } ?? "-" }

    /// A WAV file of silence.
    private func silence(_ seconds: Double) -> Data {
        let n = Int(seconds * 8000) * 2
        var d = Data("RIFF".utf8)
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        u32(36 + n); d.append(contentsOf: "WAVEfmt ".utf8); u32(16); u16(1); u16(1); u32(8000); u32(16000); u16(2); u16(16)
        d.append(contentsOf: "data".utf8); u32(n); d.append(Data(count: n))
        return d
    }

    /// The same as an M4A, which is what people have.
    private func m4a(_ seconds: Double) throws -> Data {
        let url = folder.appendingPathComponent("\(UUID().uuidString).m4a")
        do {
            let f = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1])
            let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(seconds * 44100))!
            b.frameLength = b.frameCapacity
            try f.write(from: b)
        }
        return try Data(contentsOf: url)
    }

    private func picture(_ side: Double) -> Data {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side / 2), format: f).jpegData(withCompressionQuality: 0.8) { c in
            UIColor.brown.setFill()
            c.fill(CGRect(x: 0, y: 0, width: side, height: side))
        }
    }

    @discardableResult private func write(_ name: String, _ data: Data) throws -> URL {
        let url = folder.appendingPathComponent("in/\(name)")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        return url
    }

    @discardableResult private func add(_ urls: URL...) async -> Added? {
        player.adder!.add(urls)
        await player.adder!.finished()
        return player.adder!.added
    }

    private func until(_ what: String, _ seconds: Double = 10, _ done: () -> Bool) async throws {
        let end = Date(timeIntervalSinceNow: seconds)
        while !done() {
            guard Date() < end else { return XCTFail("Waited too long: \(what)") }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private var onDisk: Set<String> { Set((try? FileManager.default.contentsOfDirectory(atPath: own.folder.path)) ?? []) }

    /// Builds a zip a field at a time, so each odd kind can be made.
    private struct Zip {
        struct File {
            var name: String
            var data: Data
            var squeeze = false
            var locked = false
            /// What the list claims, when it should not be the truth.
            var claims: Int?
            var badSum = false
        }

        static func make(_ files: [File], big: Bool = false, wrapped: Bool = false, comment: String = "") -> Data {
            var out = Data(), list = Data()
            func n<T: FixedWidthInteger>(_ v: T, _ d: inout Data) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
            for f in files {
                let packed = f.squeeze ? deflate(f.data) : f.data
                var sum = f.data.withUnsafeBytes { UInt32(truncatingIfNeeded: crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, uInt($0.count))) }
                if f.badSum { sum ^= 1 }
                let at = out.count, size = f.claims ?? f.data.count, name = Data(f.name.utf8)
                let flags: UInt16 = f.locked ? 1 : 0, method: UInt16 = f.squeeze ? 8 : 0
                n(UInt32(0x0403_4b50), &out); n(UInt16(45), &out); n(flags, &out); n(method, &out); n(UInt32(0), &out); n(sum, &out)
                n(UInt32(big ? .max : UInt32(packed.count)), &out); n(UInt32(big ? .max : UInt32(size)), &out); n(UInt16(name.count), &out); n(UInt16(big ? 20 : 0), &out)
                out.append(name)
                if big { n(UInt16(1), &out); n(UInt16(16), &out); n(UInt64(size), &out); n(UInt64(packed.count), &out) }
                out.append(packed)

                n(UInt32(0x0201_4b50), &list); n(UInt16(45), &list); n(UInt16(45), &list); n(flags, &list); n(method, &list); n(UInt32(0), &list); n(sum, &list)
                n(UInt32(big ? .max : UInt32(packed.count)), &list); n(UInt32(big ? .max : UInt32(size)), &list)
                n(UInt16(name.count), &list); n(UInt16(big ? 28 + 5 : 0), &list); n(UInt16(0), &list); n(UInt16(0), &list); n(UInt16(0), &list); n(UInt32(0), &list)
                n(UInt32(big ? .max : UInt32(at)), &list)
                list.append(name)
                // Another program's note comes first, to be stepped over.
                if big { n(UInt16(0x5455), &list); n(UInt16(1), &list); list.append(7); n(UInt16(1), &list); n(UInt16(24), &list); n(UInt64(size), &list); n(UInt64(packed.count), &list); n(UInt64(at), &list) }
            }
            let at = out.count
            out.append(list)
            if big {
                let end = out.count
                n(UInt32(0x0606_4b50), &out); n(UInt64(44), &out); n(UInt16(45), &out); n(UInt16(45), &out); n(UInt32(0), &out); n(UInt32(0), &out)
                n(UInt64(files.count), &out); n(UInt64(files.count), &out); n(UInt64(list.count), &out); n(UInt64(at), &out)
                n(UInt32(0x0706_4b50), &out); n(UInt32(0), &out); n(UInt64(end), &out); n(UInt32(1), &out)
            }
            n(UInt32(0x0605_4b50), &out); n(UInt16(0), &out); n(UInt16(0), &out)
            n(UInt16(big ? .max : UInt16(files.count)), &out); n(UInt16(big ? .max : UInt16(files.count)), &out)
            n(UInt32(big ? .max : UInt32(list.count)), &out); n(UInt32(big ? .max : wrapped ? 5 : UInt32(at)), &out)
            n(UInt16(comment.utf8.count), &out); out.append(Data(comment.utf8))
            return out
        }

        private static func deflate(_ d: Data) -> Data {
            var out = Data(count: d.count + 1000)
            let n = out.withUnsafeMutableBytes { o in d.withUnsafeBytes { i in
                compression_encode_buffer(o.bindMemory(to: UInt8.self).baseAddress!, o.count, i.bindMemory(to: UInt8.self).baseAddress!, d.count, nil, COMPRESSION_ZLIB)
            } }
            return out.prefix(n)
        }
    }

    /// Everything in a zip, read back. Nil for a file that could not be.
    private func unzip(_ data: Data) throws -> [String: Data?] {
        let zip = try ZipReader(write("\(UUID().uuidString).zip", data))
        let out = folder.appendingPathComponent("one")
        return Dictionary(uniqueKeysWithValues: zip.entries.map { e in
            (e.path, (try? zip.copy(e, to: out)).flatMap { try? Data(contentsOf: out) })
        })
    }

    // MARK: Names and captions, as the site reads them

    func testNamesGoWhereTheSitePutsThem() throws {
        let names = FileNames(books: atlas.books)
        let rows = try JSONDecoder().decode([[String]].self, from: Data(Self.siteNames.utf8))
        XCTAssertGreaterThan(rows.count, 80)
        for r in rows { XCTAssertEqual(osis(names.place(of: r[0], zip: r[1])), r[2], "\(r[0]) in \(r[1])") }
        // Every chapter of every book, by both of its names.
        for (b, book) in atlas.books.enumerated() {
            for c in 1...book.chapters.count {
                XCTAssertEqual(names.place(of: "\(book.name) \(c).mp3"), Place(book: b, chapter: c))
                XCTAssertEqual(names.place(of: "\(book.osis)\(String(format: "%03d", c)).m4a"), Place(book: b, chapter: c))
            }
        }
    }

    func testPicturesAreNamedAsTheSiteNamesThem() throws {
        let names = FileNames(books: atlas.books)
        for r in try JSONDecoder().decode([[String]].self, from: Data(Self.sitePictures.utf8)) {
            let got = switch names.picture(r[0]) { case .all: "all"; case .book(let b): atlas.books[b].osis; case nil: "-" }
            XCTAssertEqual(got, r[1], r[0])
        }
    }

    func testCaptionsReadAsTheSiteReadsThem() throws {
        struct Row: Decodable {
            let text: String, lines: [CaptionLine]
            init(from d: Decoder) throws {
                var c = try d.unkeyedContainer()
                text = try c.decode(String.self)
                lines = try c.decode([CaptionLine].self)
            }
        }
        for r in try JSONDecoder().decode([Row].self, from: Data(Self.siteCaptions.utf8)) { XCTAssertEqual(Captions.lines(r.text), r.lines, r.text) }
        let text = "3:1\n00:01.000 --> 00:02.000\nA \u{201C}word\u{201D}"
        XCTAssertEqual(Captions.read(text.data(using: .utf16)!), Captions.lines(text))
        XCTAssertEqual(Captions.read(text.data(using: .windowsCP1252)!), Captions.lines(text))
    }

    func testTheLineAndVerseBeingSaid() {
        let lines = [CaptionLine(from: 1, to: 2, text: "Heading", verse: nil), .init(from: 2, to: 3, text: "a", verse: 1), .init(from: 3, to: 4, text: "Heading", verse: nil), .init(from: 5, to: 6, text: "b", verse: 2)]
        XCTAssertEqual([0, 0.9, 1.9, 4.5, 99].map { Captions.line(in: lines, at: $0) }, [-1, 0, 1, 2, 3])
        XCTAssertEqual((-1...3).map { Captions.verse(in: lines, line: $0) }, [nil, nil, 1, 1, 2])
    }

    // MARK: Zips

    func testZipsMadeByOtherPrograms() throws {
        let john = Data(String(repeating: "For God so loved the world. ", count: 40).utf8)
        let zip = try unzip(Data(base64Encoded: Self.byZip)!)
        XCTAssertEqual(zip["43 John/John 03.txt"], john)
        XCTAssertEqual(zip["43 John/John 04.txt"], Data("short".utf8))
        let finder = try unzip(Data(base64Encoded: Self.byFinder)!)
        XCTAssertEqual(finder["43 John/John 03.txt"], john)
        XCTAssertEqual(finder["43 John/John 04.txt"], Data("short".utf8))
        XCTAssertEqual(try unzip(Data(base64Encoded: Self.byPipe)!)["-"], Data("piped piped piped".utf8))
    }

    func testEveryKindOfZip() throws {
        // Longer than the piece read at a time, and not all the same byte.
        let long = Data((0..<900_000).map { UInt8(truncatingIfNeeded: $0 &* $0 / 977) })
        let files = [Zip.File(name: "stored", data: long), .init(name: "squeezed", data: long, squeeze: true), .init(name: "none", data: Data())]
        for zip in [Zip.make(files), Zip.make(files, big: true), Zip.make(files, wrapped: true), Zip.make(files, comment: "a note"), Zip.make(files, big: true, comment: "a note")] {
            let got = try unzip(zip)
            XCTAssertEqual(got.count, 3)
            for f in files { XCTAssertEqual(got[f.name], f.data, f.name) }
        }
        XCTAssertEqual(try unzip(Zip.make([])).count, 0)
    }

    func testBadZipsAreRefusedNotTrusted() throws {
        let data = Data(repeating: 65, count: 500_000)
        let good = Zip.make([.init(name: "a", data: data, squeeze: true), .init(name: "b", data: data)])
        for cut in [0, 10, 21, 1000, good.count / 2, good.count - 1] { XCTAssertThrowsError(try unzip(good.prefix(cut)), "\(cut)") }
        XCTAssertThrowsError(try unzip(Data(repeating: 7, count: 70_000)))
        // More inside than it says (a zip bomb), less than it says, or not what it says.
        let odd = try unzip(Zip.make([
            .init(name: "more", data: data, squeeze: true, claims: 1000), .init(name: "less", data: data, squeeze: true, claims: 600_000),
            .init(name: "stored", data: data, claims: 10), .init(name: "sum", data: data, badSum: true), .init(name: "locked", data: data, locked: true),
            .init(name: "fine", data: data),
        ]))
        for name in ["more", "less", "stored", "sum", "locked"] { XCTAssertEqual(odd[name], .some(nil), name) }
        XCTAssertEqual(odd["fine"], data)
        // Any byte wrong anywhere must never crash or hang it.
        let small = Zip.make([.init(name: "a", data: Data(repeating: 1, count: 300), squeeze: true), .init(name: "b", data: Data("hello".utf8))], big: true)
        for i in small.indices {
            for v in [UInt8(0), 0x7F, 0xFF] {
                var d = small
                d[i] = v
                _ = try? unzip(d)
            }
        }
        // It writes no more than it claimed.
        let bomb = try ZipReader(write("bomb.zip", Zip.make([.init(name: "more", data: data, squeeze: true, claims: 1000)])))
        let out = folder.appendingPathComponent("bomb")
        XCTAssertThrowsError(try bomb.copy(bomb.entries[0], to: out))
        XCTAssertLessThanOrEqual(try Data(contentsOf: out).count, 1000)
    }

    // MARK: Adding

    func testAddingAZipFromStartToEnd() async throws {
        let words = "WEBVTT\n\n3:1\n00:00.000 --> 00:01.000\nNow there was a man\n"
        let sound = silence(1), better = try m4a(1.2)
        let zip = try write("New Testament.zip", Zip.make([
            .init(name: "43 John/John 03.m4a", data: better), .init(name: "43 John/John 04.wav", data: sound, squeeze: true),
            .init(name: "43 John/John 03.vtt", data: Data(words.utf8), squeeze: true), .init(name: "43 John/cover.jpg", data: picture(2000)),
            .init(name: "Acts/02.wav", data: sound), .init(name: "../../../Mark 1.wav", data: sound), .init(name: "/etc/Mark 2.wav", data: sound),
            .init(name: "__MACOSX/43 John/._John 03.m4a", data: Data("x".utf8)), .init(name: "readme.txt", data: Data("x".utf8)),
            .init(name: "Intro.wav", data: sound), .init(name: "John 5.wav", data: sound, locked: true), .init(name: "John 6.mp3", data: Data("not sound".utf8)),
            .init(name: "John 7.wav", data: sound, badSum: true), .init(name: "Luke 1.vtt", data: Data(words.utf8)), .init(name: "Luke.zip", data: Data("x".utf8)),
        ]))
        let bad = try write("Bad.zip", Data("this is no zip, but it is long enough to look".utf8))
        let got = await add(bad, zip)
        XCTAssertEqual(got?.chapters, [place("John", 3), place("John", 4), place("Acts", 2), place("Mark", 1), place("Mark", 2)])
        XCTAssertEqual(got?.words, [place("John", 3)])
        XCTAssertEqual(got?.covers, [place("John", 1).book])
        XCTAssertEqual(got?.stopped, false)
        XCTAssertEqual(Set(got!.leftOut.map { "\($0.name) \($0.why)" }), [
            "Bad.zip damaged", "Intro.wav unnamed", "John 5.wav locked", "John 6.mp3 cannotPlay", "John 7.wav damaged", "Luke 1.vtt noRecording", "Luke.zip zipInZip",
        ])
        XCTAssertNil(player.adder?.trouble)
        XCTAssertEqual(own.chapters.map(osis), ["Mark 1", "Mark 2", "John 3", "John 4", "Acts 2"])
        XCTAssertTrue(player.has(place("John", 3)))
        XCTAssertFalse(player.has(place("John", 5)))

        // Every file is one of ours in our folder, and nothing is left over.
        XCTAssertEqual(onDisk.count, 5 + 1 + 1 + 1, "\(onDisk)")
        let r = await own.recording(of: place("John", 3))
        XCTAssertEqual(try Data(contentsOf: r!.url), better)
        XCTAssertEqual(r?.lines, [CaptionLine(from: 0, to: 1, text: "Now there was a man", verse: 1)])
        let cover = UIImage(contentsOfFile: r!.cover!.path)!
        XCTAssertEqual(cover.size, CGSize(width: 900, height: 450))
        XCTAssertEqual(try own.folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)

        // All of it is there the next time the app opens.
        let again = OwnAudioShelf(books: atlas.books, folder: own.folder)
        XCTAssertEqual(again.kept, own.kept)
        XCTAssertEqual(again.covers, own.covers)
    }

    func testAddingAFolderAndLooseFiles() async throws {
        let sound = silence(1)
        try write("Bible/43 John/03.wav", sound)
        try write("Bible/43 John/cover.png", picture(100))
        try write("Bible/Acts.zip", Zip.make([.init(name: "01.wav", data: sound)]))
        try write("Bible/notes.pdf", sound)
        var got = await add(folder.appendingPathComponent("in/Bible"))
        XCTAssertEqual(own.chapters.map(osis), ["John 3", "Acts 1"])
        XCTAssertEqual(got?.covers.count, 1)
        XCTAssertEqual(got?.leftOut, [])
        // Files picked by themselves, one from a folder named for its book.
        got = await add(try write("Romans/8.wav", sound), try write("Psalm 23.wav", sound), try write("Psalm 23.srt", Data("1\n00:00:00,000 --> 00:00:01,000\nThe LORD\n".utf8)), try write("what.doc", sound))
        XCTAssertEqual(own.chapters.map(osis), ["Ps 23", "John 3", "Acts 1", "Rom 8"])
        XCTAssertEqual(got?.words, [place("Ps", 23)])
        XCTAssertEqual(got?.leftOut, [.init(name: "what.doc", why: .otherKind)])
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("in/Psalm 23.wav").path), "the reader's own file is copied, not moved")
        // Its words by themselves, later.
        got = await add(try write("Romans 8.vtt", Data("00:00.000 --> 00:01.000\nThere is\n".utf8)))
        XCTAssertEqual(got?.words, [place("Rom", 8)])
    }

    func testStoppingKeepsWhatIsDone() async throws {
        let sound = silence(1)
        let zip = try write("Psalms.zip", Zip.make((1...150).map { .init(name: "Psalm \($0).wav", data: sound) }))
        player.adder!.add([zip])
        try await until("a few chapters", 30) { own.chapters.count >= 3 }
        player.adder!.stop()
        await player.adder!.finished()
        let n = own.chapters.count
        XCTAssertEqual(player.adder?.added?.stopped, true)
        XCTAssertLessThan(n, 150)
        XCTAssertEqual(own.chapters.map(\.chapter), Array(1...n))
        XCTAssertEqual(onDisk.count, n + 1, "no half file is left")
        XCTAssertFalse(player.adder!.busy)
    }

    func testRoomIsCheckedAndSaidPlainly() {
        XCTAssertNil(AudioAdder.noRoom(need: 1_000_000_000, free: 2_000_000_000))
        XCTAssertEqual(AudioAdder.noRoom(need: 5_200_000_000, free: 3_100_000_000), "These recordings need 5.2 GB and this iPhone has 3.1 GB free. Make some room, or add fewer books at a time.")
    }

    func testAZipThatClaimsMoreThanFitsIsNotStarted() async throws {
        let got = await add(try write("John.zip", Zip.make([.init(name: "John 3.wav", data: silence(1), squeeze: true, claims: 1 << 60)], big: true)))
        XCTAssertNil(got)
        XCTAssertTrue(player.adder!.trouble!.hasPrefix("These recordings need"))
        XCTAssertTrue(own.chapters.isEmpty)
    }

    func testAZipWithManyFalseSizesIsRefused() async throws {
        let many = (0..<9000).map { _ in Zip.File(name: "John 3.wav", data: Data(), squeeze: true, claims: 1 << 60) }
        let got = await add(try write("John.zip", Zip.make(many, big: true)))
        XCTAssertNil(got)
        XCTAssertTrue(player.adder!.trouble!.hasPrefix("These recordings need"))
    }

    func testAFileOfAnotherKindIsNotBlamedOnItsName() async throws {
        let got = await add(try write("John 3.wma", Data("x".utf8)), try write("IMG_2.jpg", picture(50)))
        XCTAssertEqual(got?.leftOut, [.init(name: "John 3.wma", why: .otherKind), .init(name: "IMG_2.jpg", why: .unnamedPicture)])
    }

    func testRemoving() async throws {
        let sound = silence(1)
        await add(try write("John 3.wav", sound), try write("John 4.wav", sound), try write("Acts 1.wav", sound), try write("cover.jpg", picture(50)))
        XCTAssertEqual(own.covers.count, 2)
        player.open(place("John", 3), still: true)
        try await until("John to open") { player.time.length > 0 }
        own.remove(book: place("John", 1).book)
        XCTAssertNil(player.now, "the player is put away with its book")
        XCTAssertEqual(own.chapters.map(osis), ["Acts 1"])
        XCTAssertEqual(onDisk.count, 3)
        own.remove(book: nil)
        XCTAssertEqual(onDisk, ["index.json"])
        XCTAssertFalse(player.has(place("Acts", 1)))
    }

    func testWhatAStoppedAddLeftIsSweptAway() async throws {
        await add(try write("John 3.wav", silence(1)))
        try Data("half".utf8).write(to: own.folder.appendingPathComponent("left.mp3"))
        _ = OwnAudioShelf(books: atlas.books, folder: own.folder)
        try await until("the sweep") { onDisk.count == 2 }
        // A list that cannot be read is no reason to delete anything.
        try Data("{".utf8).write(to: own.folder.appendingPathComponent("index.json"))
        _ = OwnAudioShelf(books: atlas.books, folder: own.folder)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(onDisk.count, 2)
    }

    func testAListThatCannotBeReadJustNowIsNotWrittenOver() async throws {
        await add(try write("John 3.wav", silence(1)))
        let list = own.folder.appendingPathComponent("index.json").path
        func allow(_ mode: Int) throws { try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: list) }
        try allow(0)
        let shelf = OwnAudioShelf(books: atlas.books, folder: own.folder)
        try silence(1).write(to: shelf.url("new.wav"))
        XCTAssertThrowsError(try shelf.keep(place("John", 4), file: "new.wav", bytes: 1, seconds: 1))
        try allow(0o644)
        try shelf.keep(place("John", 4), file: "new.wav", bytes: 1, seconds: 1)
        XCTAssertEqual(shelf.chapters.map(osis), ["John 3", "John 4"])
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(shelf.chapters.allSatisfy { FileManager.default.fileExists(atPath: shelf.url(shelf.kept[$0]!.file).path) })
    }

    // MARK: Playing

    func testTheNextChapterStartsByItselfAcrossBooks() async throws {
        let words = "3:1\n00:00.300 --> 00:01.000\na\n\n00:01.000 --> 00:01.300\nHeading\n\n3:2\n00:01.300 --> 00:02.000\nb\n"
        await add(try write("John 20.wav", silence(2)), try write("John 21.m4a", try m4a(2)), try write("Acts 1.wav", silence(2)), try write("John 20.vtt", Data(words.utf8)))
        var heard: [String] = [], verses: [Int?] = []
        player.listen(place("John", 20))
        let start = Date()
        while !(player.now == place("Acts", 1) && !player.playing), Date().timeIntervalSince(start) < 20 {
            if heard.last != osis(player.now) { heard.append(osis(player.now)) }
            if player.now == place("John", 20), verses.last != .some(player.verse) { verses.append(player.verse) }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(heard, ["John 20", "John 21", "Acts 1"])
        XCTAssertEqual(verses, [nil, 1, 2])
        XCTAssertGreaterThan(Date().timeIntervalSince(start), 5.5, "each was played, not skipped")
        XCTAssertLessThan(Date().timeIntervalSince(start), 9)
        try await until("the last to go back to its start") { player.time.at == 0 }
        XCTAssertNil(player.trouble)
    }

    func testAChapterHeardToItsEndStartsAgainFromTheStart() async throws {
        await add(try write("John 3.wav", silence(9)), try write("John 4.wav", silence(9)))
        player.setSpeed(2)
        player.listen(place("John", 3))
        try await until("the next chapter") { player.now == place("John", 4) && player.time.at > 0.2 }
        player.listen(place("John", 3))
        try await until("the first again") { player.now == place("John", 3) && player.playing && player.time.length > 0 }
        XCTAssertLessThan(player.time.at, 2)
    }

    func testANextChapterThatCannotBeReadIsSaidPlainly() async throws {
        await add(try write("John 3.wav", silence(2)), try write("John 4.wav", silence(2)))
        try Data("broken".utf8).write(to: own.url(own.kept[place("John", 4)]!.file))
        player.listen(place("John", 3))
        try await until("the trouble") { player.trouble != nil }
        XCTAssertEqual(player.now, place("John", 4))
        XCTAssertFalse(player.playing)
    }

    func testTheVerseIsSaidOnlyWhenItChanges() async throws {
        await add(try write("John 3.wav", silence(2)), try write("John 3.vtt", Data("3:1\n00:00.000 --> 00:02.000\na\n".utf8)))
        player.listen(place("John", 3))
        try await until("the verse") { player.verse == 1 && player.time.at > 0.3 }
        nonisolated(unsafe) var again = 0
        withObservationTracking { _ = (player.verse, player.line, player.now, player.playing) } onChange: { again += 1 }
        let at = player.time.at
        try await until("time to pass") { player.time.at > at + 0.8 }
        XCTAssertEqual(again, 0)
    }

    func testReplacingTheOneThatIsPlaying() async throws {
        await add(try write("John 3.wav", silence(9)))
        player.listen(place("John", 3))
        try await until("it to play") { player.time.at > 0.3 }
        let old = await own.recording(of: place("John", 3))!.url
        await add(try write("John 3.m4a", try m4a(8)))
        let new = await own.recording(of: place("John", 3))!.url
        XCTAssertNotEqual(old, new)
        XCTAssertTrue(player.playing)
        XCTAssertTrue(FileManager.default.fileExists(atPath: old.path), "kept while it is being played")
        let at = player.time.at
        try await until("it to go on") { player.time.at > at + 0.5 }
        player.pause()
        player.play()
        try await until("the new one") { player.time.length > 7.5 && player.time.length < 8.5 && player.playing }
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertGreaterThan(player.time.at, at)
    }

    func testThePlaceIsRememberedAndComesBackPaused() async throws {
        await add(try write("John 3.wav", silence(60)), try write("John 4.wav", silence(60)))
        player.setSpeed(1.5)
        player.listen(place("John", 3))
        try await until("it to play") { player.playing && player.time.at > 0 }
        player.seek(to: 30)
        try await until("the seek") { player.time.at > 30.2 }
        player.pause()
        XCTAssertFalse(player.playing)
        player.listen(place("John", 4))
        try await until("the other") { player.now == place("John", 4) && player.time.length > 0 }
        player.listen(place("John", 3))
        try await until("where it was left") { player.time.length > 0 && player.time.at >= 30 && player.playing }
        player.pause()
        let next = openApp()
        XCTAssertEqual(next.now, place("John", 3))
        XCTAssertEqual(next.speed, 1.5)
        try await until("it to open") { next.time.length > 0 }
        XCTAssertFalse(next.playing)
        XCTAssertEqual(next.time.at, 30, accuracy: 1)
        next.close()
        XCTAssertNil(openApp().now, "put away stays away")
    }

    func testSleepAtTheEndOfTheChapter() async throws {
        await add(try write("John 3.wav", silence(1.5)), try write("John 4.wav", silence(1.5)))
        player.listen(place("John", 3))
        player.setSleep(.endOfChapter)
        try await until("the end") { player.now == place("John", 4) && !player.playing }
        try await Task.sleep(for: .seconds(0.5))
        XCTAssertFalse(player.playing)
        XCTAssertEqual(player.time.at, 0)
        XCTAssertEqual(player.sleep, .off)
        player.play()
        player.setSleep(.at(Date(timeIntervalSinceNow: 0.5)))
        try await until("the timer") { !player.playing }
        XCTAssertEqual(player.sleep, .off)
        XCTAssertLessThan(player.time.at, 1.3)
    }

    func testCallsAndHeadphones() async throws {
        await add(try write("John 3.wav", silence(20)))
        let center = NotificationCenter.default
        func call(_ type: AVAudioSession.InterruptionType, _ options: AVAudioSession.InterruptionOptions = []) {
            center.post(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [AVAudioSessionInterruptionTypeKey: type.rawValue, AVAudioSessionInterruptionOptionKey: options.rawValue])
        }
        player.listen(place("John", 3))
        try await until("it to play") { player.time.at > 0.2 }
        call(.began)
        XCTAssertFalse(player.playing)
        call(.ended, .shouldResume)
        try await until("it to go on") { player.playing }
        call(.began)
        call(.ended)
        XCTAssertFalse(player.playing, "iOS did not say to go on")
        call(.began)
        call(.ended, .shouldResume)
        XCTAssertFalse(player.playing, "it was paused before the call")
        player.play()
        try await until("it to play") { player.playing }
        center.post(name: AVAudioSession.routeChangeNotification, object: nil, userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue])
        XCTAssertFalse(player.playing)
        player.play()
        try await until("it to play") { player.playing && player.time.at > 0.4 }
        let at = player.time.at
        center.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        try await until("it to come back") { player.playing && player.time.at > at + 0.3 }
    }

    func testNextPreviousAndTheLockScreen() async throws {
        await add(try write("John 3.wav", silence(20)), try write("Acts 1.wav", silence(20)))
        player.listen(place("John", 3))
        try await until("it to play") { player.playing && player.time.length > 0 }
        XCTAssertNil(player.beside(-1))
        player.next()
        try await until("Acts") { player.now == place("Acts", 1) && player.time.length > 0 && player.playing }
        let info = MPNowPlayingInfoCenter.default().nowPlayingInfo
        XCTAssertEqual(info?[MPMediaItemPropertyTitle] as? String, "Acts 1")
        XCTAssertEqual(info?[MPMediaItemPropertyAlbumTitle] as? String, "Acts")
        XCTAssertEqual(info?[MPMediaItemPropertyPlaybackDuration] as? Double ?? 0, 20, accuracy: 0.1)
        XCTAssertNotNil(info?[MPMediaItemPropertyArtwork])
        XCTAssertNil(player.beside(1))
        player.seek(to: 12)
        player.previous()
        XCTAssertEqual(player.now, place("Acts", 1))
        XCTAssertEqual(player.time.at, 0)
        player.previous()
        try await until("John") { player.now == place("John", 3) && player.playing }
    }

    func testANextByMistakeLosesNoPlace() async throws {
        await add(try write("John 3.wav", silence(60)), try write("John 4.wav", silence(60)), try write("John 3.vtt", Data("3:7\n00:00.000 --> 00:59.000\na\n".utf8)))
        player.listen(place("John", 3))
        try await until("the verse") { player.playing && player.verse == 7 && player.time.length > 0 }
        player.seek(to: 30)
        try await until("the seek") { player.time.at > 30.1 }
        player.next()
        XCTAssertEqual(player.now, place("John", 4))
        XCTAssertNil(player.verse, "the old chapter's verse is not the new one's")
        try await until("the next") { player.time.length > 0 && player.playing }
        player.previous()
        try await until("where it was left") { player.now == place("John", 3) && player.time.length > 0 && player.time.at >= 30 }
    }

    func testABookGoesOnFromItsLastChapter() async throws {
        await add(try write("John 3.wav", silence(20)), try write("John 4.wav", silence(20)), try write("Acts 1.wav", silence(20)))
        let john = place("John", 3).book
        XCTAssertNil(player.lastPlace(in: john))
        player.listen(place("John", 4))
        XCTAssertEqual(player.lastPlace(in: john), place("John", 4))
        try await until("it to play") { player.time.at > 0.2 }
        player.close()
        player.listen(place("Acts", 1))
        XCTAssertEqual(player.lastPlace(in: john), place("John", 4))
        own.remove(book: john)
        XCTAssertNil(player.lastPlace(in: john))
    }

    /// The row of a book is drawn once more after its chapters are gone.
    func testRemovingBooksWhileTheirRowsAreShown() async throws {
        for all in [true, false] {
            await add(try write("John 3.wav", silence(1)), try write("Acts 1.wav", silence(1)))
            let window = UIWindow(windowScene: UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first!)
            window.rootViewController = UIHostingController(rootView: OwnAudioScreen().environment(AppModel(atlas: atlas, defaults: saved)).environment(player))
            window.isHidden = false
            try await Task.sleep(for: .milliseconds(400))
            if all { own.remove(book: nil) } else { for b in own.booksKept { own.remove(book: b) } }
            try await Task.sleep(for: .milliseconds(600))
            XCTAssertTrue(own.booksKept.isEmpty)
            window.isHidden = true
        }
    }

    // MARK: What the site itself answers

    /// Made by running web/src/data/own-audio.ts itself: path, zip, where it goes.
    static let siteNames = #"""
    [
        ["John 3.mp3","","John 3"],
        ["43 John/John 03.m4a","","John 3"],
        ["1Cor 13.m4a","","1Cor 13"],
        ["03.mp3","John.zip","John 3"],
        ["John/03.mp3","","John 3"],
        ["1 John 3.mp3","","1John 3"],
        ["1John3.mp3","","1John 3"],
        ["I John 3.mp3","","1John 3"],
        ["First John 3.mp3","","1John 3"],
        ["1st John 3.mp3","","1John 3"],
        ["II Kings 4.mp3","","2Kgs 4"],
        ["2nd Samuel 7.mp3","","2Sam 7"],
        ["Second Samuel 7.mp3","","2Sam 7"],
        ["III John.mp3","","3John 1"],
        ["3 John.mp3","","3John 1"],
        ["Third John 1.mp3","","3John 1"],
        ["Psalm 23.mp3","","Ps 23"],
        ["Psalms 119.mp3","","Ps 119"],
        ["Ps 150.mp3","","Ps 150"],
        ["Ps151.mp3","","-"],
        ["Song of Songs 2.mp3","","Song 2"],
        ["Song of Solomon 2.mp3","","Song 2"],
        ["Song 8.mp3","","Song 8"],
        ["Canticles 1.mp3","","Song 1"],
        ["Acts of the Apostles 28.mp3","","Acts 28"],
        ["Acts 29.mp3","","-"],
        ["Revelations 22.mp3","","Rev 22"],
        ["Rev 1.mp3","","Rev 1"],
        ["Philem.mp3","","Phlm 1"],
        ["Philemon 1.mp3","","Phlm 1"],
        ["Jude.mp3","","Jude 1"],
        ["Obadiah.mp3","","Obad 1"],
        ["Obad 1.mp3","","Obad 1"],
        ["Genesis.mp3","","-"],
        ["John.mp3","","-"],
        ["Chapter 3.mp3","43 John.zip","John 3"],
        ["ch 3.mp3","Romans.zip","Rom 3"],
        ["track 12.mp3","x/y.zip","-"],
        ["Track 12.mp3","Matthew.ZIP","Matt 12"],
        ["audio/Mark/ch. 5.mp3","","Mark 5"],
        ["Mark/disc 1/05.mp3","","Mark 5"],
        ["disc 1/05.mp3","Mark audio.zip","Mark 5"],
        ["B43___03_John________ENGTEST.mp3","","-"],
        ["01_Genesis_001.mp3","","Gen 1"],
        ["19_Psalms_023.mp3","","Ps 23"],
        ["46-1Corinthians-13.mp3","","1Cor 13"],
        ["1_Corinthians_13.mp3","","1Cor 13"],
        ["1 CORINTHIANS 13.MP3","","1Cor 13"],
        ["1cor13.vtt","","1Cor 13"],
        ["2 Tim 3.srt","","2Tim 3"],
        ["Johnny 3.mp3","","-"],
        ["St John 3.mp3","","John 3"],
        ["John 3 (16).mp3","","John 3"],
        ["John chapter 21.mp3","","John 21"],
        ["John 22.mp3","","-"],
        ["John 0.mp3","","-"],
        ["3.mp3","","-"],
        ["0003.mp3","John.zip","-"],
        ["notes.mp3","John.zip","-"],
        ["../../John 3.mp3","","John 3"],
        ["Isaiah/Isa 40.m4a","","Isa 40"],
        ["Lamentations 3.mp3","","Lam 3"],
        ["Jeremiah 3 Lamentations 2.mp3","","Lam 2"],
        ["1 Thess 5.mp3","","1Thess 5"],
        ["1Thess05.wav","","1Thess 5"],
        ["Dan 3.flac","","Dan 3"],
        ["Judges 4.mp3","","Judg 4"],
        ["Jude 1.mp3","","Jude 1"],
        ["Jn 3.mp3","","-"],
        ["Matt 5.mp3","","Matt 5"],
        ["Mt 5.mp3","","-"],
        ["Hebrews 11.v2.mp3","","Heb 11"],
        ["John 3.mp3","","John 3"],
        ["Ésaïe 3.mp3","","-"],
        ["ECCLESIASTES 03.mp3","","Eccl 3"],
        ["Ezra 1.mp3","","Ezra 1"],
        ["i samuel 3.mp3","","1Sam 3"],
        ["ii peter 1.mp3","","2Pet 1"],
        ["First Second John 1.mp3","","2John 1"],
        ["John/","","-"],
        ["a/b/John/c/01.mp3","","John 1"],
        ["03","John.zip","John 3"],
        ["1 Chronicles/1 Chron 29.mp3","","-"],
        ["1 Chronicles/29.mp3","","1Chr 29"],
        ["2 Chronicles 36 1 John 2.mp3","","2Chr 36"],
        ["Phil 4.mp3","","Phil 4"],
        ["Philippians 4.mp3","","Phil 4"],
        ["Phlm 1.mp3","","Phlm 1"],
        ["Esther10.mp3","","Esth 10"],
        ["Esth 11.mp3","","-"],
        ["Numbers 36.mp3","","Num 36"],
        ["Zephaniah 3.m4b","","Zeph 3"],
        ["Song.mp3","","-"]
    ]
    """#
    static let sitePictures = #"""
    [
        ["cover.jpg","all"],
        ["John/Cover.JPG","all"],
        ["folder.png","all"],
        ["Album Art.png","all"],
        ["front.webp","all"],
        ["artwork.jpg","all"],
        ["art art.jpg","all"],
        ["cover 1.jpg","-"],
        ["John.jpg","John"],
        ["43 John/1 John.png","1John"],
        ["Psalm.jpg","Ps"],
        ["photo.jpg","-"],
        ["1Cor.jpg","1Cor"],
        ["covers.jpg","-"],
        ["Revelation cover.jpg","Rev"]
    ]
    """#
    /// A caption file, then the lines the site reads from it.
    static let siteCaptions = #"""
    [
        ["WEBVTT\n\n3:1\n00:00:01.000 --> 00:00:03.500\nNow there was a man\n\n3:1.2\n00:03.500 --> 00:05.000 align:start\nof the <c.red>Pharisees</c>\n",[{"from":1,"to":3.5,"text":"Now there was a man","verse":1},{"from":3.5,"to":5,"text":"of the Pharisees","verse":1}]],
        ["﻿1\r\n00:00:01,000 --> 00:00:02,000\r\nOne &amp; two&nbsp;three &quot;x&quot; &#39;y&#39;\r\n\r\n2\r\n00:00:02,5 --> 00:00:03,25\r\nsecond\r\nline\r\n",[{"from":1,"to":2,"text":"One & two three \"x\" 'y'"},{"from":2.5,"to":3.25,"text":"second line"}]],
        ["00:05.000 --> 00:06.000\nlater\n\n00:01.000 --> 00:02.000\nearlier\n\n00:01.000 --> 00:03.000\nsame start\n",[{"from":1,"to":2,"text":"earlier"},{"from":1,"to":3,"text":"same start"},{"from":5,"to":6,"text":"later"}]],
        ["00:05.000 --> 00:04.000\nbackwards\n\nbad --> worse\nno times\n\n00:01.000 --> 00:02.000\n\n00:07.000 --> 00:08.000\n&amp;lt;b&gt; <i></i>\n",[{"from":7,"to":8,"text":"&lt;b>"}]],
        ["x\r1:02:03.004 --> 1:02:04.5\rold mac\r\r3:16 \r01:00.000 --> 01:01.000\r  spaced   out  \r",[{"from":60,"to":61,"text":"spaced out","verse":16},{"from":3723.004,"to":3724.5,"text":"old mac"}]],
        ["100:16\n00:01.000 --> 00:02.000\na\n3:1000\n00:02.000 --> 00:03.000\nb\n\n 3:17.12\n00:02.000 --> 00:03.000\nc",[{"from":1,"to":2,"text":"a 3:1000 00:02.000 --> 00:03.000 b","verse":16},{"from":2,"to":3,"text":"c","verse":17}]],
        ["3:0\n00:01.000 --> 00:02.000\nHeading\n\n<00:01.000>\n00:02.000 --> 00:03.000\n<v Reader>Said <00:00:02.500>so\n00:04.000 --> 00:05.000\nnext in block",[{"from":1,"to":2,"text":"Heading","verse":0},{"from":2,"to":3,"text":"Said so 00:04.000 --> 00:05.000 next in block"}]],
        ["",[]],
        ["nothing here",[]]
    ]
    """#
    static let byZip = "UEsDBBQAAAAIAPGulV1spcJLKQAAAGAEAAATAAAANDMgSm9obi9Kb2huIDAzLnR4dHPLL1Jwz09RKM5XyMkvS01RKMlIVSjPL8pJ0VNwG5UblRuVG5WjQA4AUEsDBAoAAAAAAPGulV2ikCiPBQAAAAUAAAATAAAANDMgSm9obi9Kb2huIDA0LnR4dHNob3J0UEsBAh4DFAAAAAgA8a6VXWylwkspAAAAYAQAABMAAAAAAAAAAQAAAKSBAAAAADQzIEpvaG4vSm9obiAwMy50eHRQSwECHgMKAAAAAADxrpVdopAojwUAAAAFAAAAEwAAAAAAAAAAAAAApIFaAAAANDMgSm9obi9Kb2huIDA0LnR4dFBLBQYAAAAAAgACAIIAAACQAAAAAAA="
    static let byFinder = "UEsDBAoAAAAAAPGulV0AAAAAAAAAAAAAAAAIABAANDMgSm9obi9VWAwApuYpa6bmKWv1AQAAUEsDBBQACAAIAPGulV0AAAAAAAAAAAAAAAATABAANDMgSm9obi9Kb2huIDAzLnR4dFVYDACm5ilrpuYpa/UBAABzyy9ScM9PUSjOV8jJL0tNUSjJSFUozy/KSdFTcBuVG5UblRuVo0AOAFBLBwhspcJLKQAAAGAEAABQSwMECgAAAAAA8a6VXQAAAAAAAAAAAAAAAAkAEABfX01BQ09TWC9VWAwApuYpa6bmKWv1ARQAUEsDBAoAAAAAAPGulV0AAAAAAAAAAAAAAAARABAAX19NQUNPU1gvNDMgSm9obi9VWAwApuYpa6bmKWv1ARQAUEsDBBQACAAIAPGulV0AAAAAAAAAAAAAAAAeABAAX19NQUNPU1gvNDMgSm9obi8uX0pvaG4gMDMudHh0VVgMAKbmKWum5ilr9QEAAGNgFWNnYGJg8E1MVvAPVohQgAKQGAMnEBsBcSEQg/iLGYgCjiEhQVAmSMcMIOZGU8KIEBdNzs/VSywoyEnVKyjKL0vNS8xLTmVgZGJYKX/T5NmaV0kAUEsHCIIWMsdWAAAAowAAAFBLAwQUAAgACADxrpVdAAAAAAAAAAAAAAAAEwAQADQzIEpvaG4vSm9obiAwNC50eHRVWAwApuYpa6bmKWv1AQAAK87ILyoBAFBLBwiikCiPBwAAAAUAAABQSwMEFAAIAAgA8a6VXQAAAAAAAAAAAAAAAB4AEABfX01BQ09TWC80MyBKb2huLy5fSm9obiAwNC50eHRVWAwApuYpa6bmKWv1AQAAY2AVY2dgYmDwTUxW8A9WiFCAApAYAycQGwHxJCAG8Y8wEAUcQ0KCoEyQji1ALICmhAkqzs3AIJqcn6uXWFCQk6pXUJRflpqXmJecClKzH4hZGRgEQfKpFYm5IBUlqcUlDIxMDCvlb5o8W/MqKSM1JycfAFBLBwi0PxrtcwAAAMQAAABQSwECFQMKAAAAAADxrpVdAAAAAAAAAAAAAAAACAAMAAAAAAAAAABA7UEAAAAANDMgSm9obi9VWAgApuYpa6bmKWtQSwECFQMUAAgACADxrpVdbKXCSykAAABgBAAAEwAMAAAAAAAAAABApIE2AAAANDMgSm9obi9Kb2huIDAzLnR4dFVYCACm5ilrpuYpa1BLAQIVAwoAAAAAAPGulV0AAAAAAAAAAAAAAAAJAAwAAAAAAAAAAED9QbAAAABfX01BQ09TWC9VWAgApuYpa6bmKWtQSwECFQMKAAAAAADxrpVdAAAAAAAAAAAAAAAAEQAMAAAAAAAAAABA/UHnAAAAX19NQUNPU1gvNDMgSm9obi9VWAgApuYpa6bmKWtQSwECFQMUAAgACADxrpVdghYyx1YAAACjAAAAHgAMAAAAAAAAAABApIEmAQAAX19NQUNPU1gvNDMgSm9obi8uX0pvaG4gMDMudHh0VVgIAKbmKWum5ilrUEsBAhUDFAAIAAgA8a6VXaKQKI8HAAAABQAAABMADAAAAAAAAAAAQKSB2AEAADQzIEpvaG4vSm9obiAwNC50eHRVWAgApuYpa6bmKWtQSwECFQMUAAgACADxrpVdtD8a7XMAAADEAAAAHgAMAAAAAAAAAABApIEwAgAAX19NQUNPU1gvNDMgSm9obi8uX0pvaG4gMDQudHh0VVgIAKbmKWum5ilrUEsFBgAAAAAHAAcAGgIAAP8CAAAAAA=="
    static let byPipe = "UEsDBC0AAAAIAPGulV15m03r//////////8BABQALQEAEAARAAAAAAAAAAoAAAAAAAAAK8gsSE1RKECQAFBLAQIeAy0AAAAIAPGulV15m03rCgAAAP////8BAAwAAAAAAAEAAACwEQAAAAAtAQAIABEAAAAAAAAAUEsGBiwAAAAAAAAAHgMtAAAAAAAAAAAAAQAAAAAAAAABAAAAAAAAADsAAAAAAAAAPQAAAAAAAABQSwYHAAAAAHgAAAAAAAAAAQAAAFBLBQYAAAAAAQABADsAAAD/////AAA="
}
