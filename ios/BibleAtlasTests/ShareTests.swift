import ImageIO
import XCTest
@testable import BibleAtlas

/// The picture of a verse: its sizes, its words, and that it is truly drawn.
final class ShareTests: XCTestCase {
    private func verse(_ a: Atlas, _ osis: String, _ chapter: Int, _ number: Int) -> Int {
        a.verse(Place(book: a.books.firstIndex { $0.osis == osis }!, chapter: chapter), number)
    }

    /// A verse that nothing is linked to.
    private func alone(_ a: Atlas) throws -> Int { try XCTUnwrap((0..<a.n).first { !a.bsb[$0].isEmpty && a.links(of: $0).isEmpty }) }

    /// The bytes of a picture, four to a pixel.
    private func pixels(_ image: UIImage) throws -> (w: Int, h: Int, at: [UInt8]) {
        let i = try XCTUnwrap(image.cgImage)
        var out = [UInt8](repeating: 0, count: i.width * i.height * 4)
        let g = CGContext(data: &out, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        g.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
        return (i.width, i.height, out)
    }

    /// How many pixels of a band across the picture, by parts of its height, are bright.
    private func bright(_ p: (w: Int, h: Int, at: [UInt8]), _ from: Double, _ to: Double) -> Int {
        (Int(Double(p.h) * from) * p.w..<Int(Double(p.h) * to) * p.w).count { max(p.at[$0 * 4], p.at[$0 * 4 + 1], p.at[$0 * 4 + 2]) > 150 }
    }

    func testTheSizesAndNamesAreTheSites() async throws {
        let a = try await AtlasTests.atlas()
        XCTAssertEqual(ShareShape.allCases.map(\.name), ["Story", "Square", "Wide"])
        XCTAssertEqual(ShareShape.allCases.map(\.size), [CGSize(width: 1080, height: 1920), CGSize(width: 1080, height: 1080), CGSize(width: 1200, height: 630)])
        XCTAssertEqual(SharePicture.fileName(verse(a, "John", 3, 16), .story, in: a), "John-3-16-story.png")
        XCTAssertEqual(SharePicture.fileName(verse(a, "1John", 4, 8), .wide, in: a), "1-John-4-8-wide.png")
    }

    func testTheWordsAreTheBSBsAndTheSites() async throws {
        let a = try await AtlasTests.atlas(), john = verse(a, "John", 3, 16)
        XCTAssertEqual(SharePicture.quoted(john, in: a), "“\(a.bsb[john])”")
        // A verse with marks of its own is given exactly as it is.
        let poor = verse(a, "Matt", 5, 3)
        XCTAssertTrue(a.bsb[poor].hasPrefix("“"))
        XCTAssertEqual(SharePicture.quoted(poor, in: a), a.bsb[poor])
        let links = a.links(of: john), books = Set(links.map { a.verseBook[$0.verse] }).count
        XCTAssertEqual(SharePicture.linked(links, in: a), "Linked to \(links.count) passages in \(books) books")
        XCTAssertEqual(SharePicture.linked([], in: a), "Not yet linked to other passages")
        XCTAssertEqual(SharePicture.linked([links[0]], in: a), "Linked to 1 passage")
    }

    func testTheLongestVersesFitWholeAndAShortOneIsLarge() async throws {
        let a = try await AtlasTests.atlas()
        let long = Set((0..<a.n).sorted { a.bsb[$0].count > a.bsb[$1].count }.prefix(60)).union([verse(a, "Esth", 8, 9)])
        for shape in ShareShape.allCases {
            for v in long {
                let w = SharePicture.words(v, shape, in: a)
                XCTAssertTrue(w.isWhole, "\(a.label(v)), \(shape)")
                XCTAssertTrue(w.verse.contains(a.bsb[v]))
            }
            let short = SharePicture.words(verse(a, "John", 11, 35), shape, in: a), esther = SharePicture.words(verse(a, "Esth", 8, 9), shape, in: a)
            print("SHARE \(shape): John 11:35 at \(short.size), Esther 8:9 at \(esther.size)")
            XCTAssertGreaterThan(short.size, esther.size)
        }
    }

    func testAPictureIsDrawnInEveryShape() async throws {
        let a = try await AtlasTests.atlas(), glow = LinksGlow.load(), clock = ContinuousClock()
        XCTAssertNotNil(glow)
        let verses = [verse(a, "John", 3, 16), verse(a, "Ps", 119, 105), verse(a, "Esth", 8, 9), verse(a, "John", 11, 35), verse(a, "Isa", 9, 6), verse(a, "Matt", 5, 3), try alone(a)]
        for v in verses {
            for shape in ShareShape.allCases {
                var made: SharePicture?
                let took = try clock.measure { made = try SharePicture.make(v, shape, glow: glow, in: a) }
                let picture = try XCTUnwrap(made), p = try pixels(picture.image)
                print("SHARE \(a.label(v)) \(shape) \(a.links(of: v).count) links: \(took), \(try Data(contentsOf: picture.file).count / 1024) KB")
                XCTAssertEqual(CGSize(width: p.w, height: p.h), shape.size)
                // Both the sky and the words below it have light in them.
                if !a.links(of: v).isEmpty { XCTAssertGreaterThan(bright(p, 0.05, 0.45), 200, "\(a.label(v)), \(shape)") }
                XCTAssertGreaterThan(bright(p, 0.6, 0.9), 400, "\(a.label(v)), \(shape)")
                // The file is the same picture, by its own name.
                let source = try XCTUnwrap(CGImageSourceCreateWithURL(picture.file as CFURL, nil))
                XCTAssertEqual(CGImageSourceGetType(source) as String?, "public.png")
                XCTAssertEqual(CGImageSourceCreateImageAtIndex(source, 0, nil).map { CGSize(width: $0.width, height: $0.height) }, shape.size)
            }
        }
    }

    func testItsOwnLinksAreLitOverTheGlow() async throws {
        let a = try await AtlasTests.atlas(), glow = LinksGlow.load()
        // Without the glow, all the light in the sky is the verse's own.
        let own = try pixels(SharePicture.draw(verse(a, "John", 3, 16), .story, glow: nil, in: a)), none = try pixels(SharePicture.draw(try alone(a), .story, glow: nil, in: a))
        XCTAssertGreaterThan(bright(own, 0.05, 0.45), 20 * max(1, bright(none, 0.05, 0.45)))
        // And the glow is under it, fainter.
        let both = try pixels(SharePicture.draw(try alone(a), .story, glow: glow, in: a))
        XCTAssertGreaterThan(both.at.reduce(0) { $0 + Int($1) }, none.at.reduce(0) { $0 + Int($1) })
    }
}

/// The sheet as VoiceOver meets it.
@MainActor final class ShareSheetTests: PageTestCase {
    func testThePictureAndItsKeysAreThereAndEachShapeCanBeChosen() async throws {
        let kept = UserDefaults.standard.string(forKey: "shareShape")
        defer { UserDefaults.standard.set(kept, forKey: "shareShape") }
        UserDefaults.standard.set("story", forKey: "shareShape")
        let a = try await AtlasTests.atlas(), john = a.verse(Place(book: 42, chapter: 3), 16)
        _ = try await show(ShareSheet(verse: john), .simple)
        _ = try await find("John 3:16 with its links on the map")
        for words in ["Share John 3:16", "Share picture", "Share words", "Done"] { _ = try await find(words) }
        for shape in ShareShape.allCases {
            try await press("\(shape.name). \(shape.about)")
            try await Task.sleep(for: .milliseconds(100))
            let key = try await find("\(shape.name). \(shape.about)")
            XCTAssertTrue(key.accessibilityTraits.contains(.selected), shape.name)
            _ = try await find("John 3:16 with its links on the map")
        }
        XCTAssertEqual(UserDefaults.standard.string(forKey: "shareShape"), "wide")
    }
}
