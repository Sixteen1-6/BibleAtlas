import ImageIO
import XCTest
@testable import BibleAtlas

final class LinksTests: XCTestCase {
    private func plan(_ a: Atlas, _ size: CGSize = CGSize(width: 402, height: 440)) -> LinksPlan {
        LinksPlan(size: size, matthew: a.books.first { !$0.isOldTestament }!.start, n: a.n)
    }

    private func john(_ a: Atlas) -> Int { a.verse(Place(book: 42, chapter: 3), 16) }

    func testTheStrongestAreSteppedThroughInBibleOrder() async throws {
        let a = try await AtlasTests.atlas(), v = john(a), all = a.links(of: v)
        let simple = VerseLinks.steps(all, VerseLinks.first(.simple))
        XCTAssertEqual(simple.links.count, 14)
        XCTAssertEqual(simple.links.map(\.verse), simple.links.map(\.verse).sorted())
        XCTAssertEqual(simple.links[simple.strongest].verse, all[0].verse)
        XCTAssertEqual(Set(simple.links.map(\.verse)), Set(all.prefix(14).map(\.verse)))
        XCTAssertEqual(VerseLinks.steps(all, VerseLinks.first(.study)).links.count, 40)
        XCTAssertEqual(VerseLinks.steps(all, VerseLinks.first(.deep)).links.count, all.count)
        XCTAssertTrue(VerseLinks.steps([], 14).links.isEmpty)
    }

    func testEachTestamentHasAboutHalfTheLineAndNoVerseLeavesIt() async throws {
        let a = try await AtlasTests.atlas(), p = plan(a)
        XCTAssertEqual(p.down(0), 0)
        XCTAssertEqual(p.down(a.n - 1), 1, accuracy: 1e-9)
        XCTAssertEqual(p.down(p.matthew - 1), 0.449, accuracy: 1e-9)
        XCTAssertEqual(p.down(p.matthew), 0.478, accuracy: 1e-9)
        for v in 1..<a.n { XCTAssertGreaterThan(p.down(v), p.down(v - 1)) }
        // The longest arc there is stays on the map, upright or on its side.
        for size in [CGSize(width: 390, height: 380), CGSize(width: 440, height: 480), CGSize(width: 430, height: 290)] {
            let q = plan(a, size), box = q.arc(0, a.n - 1).boundingRect
            XCTAssertLessThanOrEqual(box.maxX, size.width)
            XCTAssertGreaterThanOrEqual(box.minY, 0)
            XCTAssertLessThanOrEqual(box.maxY, size.height)
        }
    }

    func testASlideLightsOneLinkForEachSmallDistance() {
        var s = LinkSlide(start: CGPoint(x: 10, y: 100)), at = 5
        at = s.move(to: 106, at: at, of: 20)
        XCTAssertEqual(at, 5)
        XCTAssertFalse(s.moved)
        at = s.move(to: 110, at: at, of: 20)
        XCTAssertEqual(at, 5)
        XCTAssertTrue(s.moved)
        at = s.move(to: 110 + 3 * LinkSlide.step, at: at, of: 20)
        XCTAssertEqual(at, 8)
        // Far past the end, turning back answers at once.
        at = s.move(to: 2000, at: at, of: 20)
        XCTAssertEqual(at, 19)
        at = s.move(to: 2000 - LinkSlide.step, at: at, of: 20)
        XCTAssertEqual(at, 18)
        at = s.move(to: -5000, at: at, of: 20)
        XCTAssertEqual(at, 0)
    }

    func testATapFindsTheEndOrTheArcUnderIt() async throws {
        let a = try await AtlasTests.atlas(), v = john(a), p = plan(a)
        let links = VerseLinks.steps(a.links(of: v), 40).links
        // Ends can lie closer together than a finger; the one found is as near as any.
        for l in links {
            let i = try XCTUnwrap(p.nearest(to: CGPoint(x: 60, y: p.y(l.verse)), from: v, among: links))
            XCTAssertEqual(p.y(links[i].verse), p.y(l.verse), accuracy: 0.01)
        }
        let far = try XCTUnwrap(links.indices.max { abs(p.down(links[$0].verse) - p.down(v)) < abs(p.down(links[$1].verse) - p.down(v)) })
        let top = p.arc(v, links[far].verse).boundingRect
        XCTAssertEqual(p.nearest(to: CGPoint(x: top.maxX, y: top.midY), from: v, among: links), far)
        XCTAssertNil(p.nearest(to: CGPoint(x: 395, y: 5), from: v, among: links))
    }

    func testAPassageIsReadWholeUnlessItIsVeryLong() async throws {
        let a = try await AtlasTests.atlas()
        XCTAssertEqual(VerseLinks.words(Link(verse: 0, span: 5, votes: 1), in: a), a.bsb[0..<5].joined(separator: " "))
        XCTAssertTrue(VerseLinks.words(Link(verse: 0, span: 60, votes: 1), in: a).hasSuffix(" …"))
        XCTAssertFalse(VerseLinks.words(Link(verse: a.n - 1, span: 3, votes: 1), in: a).isEmpty)
    }

    /// The bundled picture is of the links in this data. If not, run ios/scripts/glow.swift.
    func testTheGlowIsOfTheseLinks() async throws {
        let a = try await AtlasTests.atlas()
        var drawn = 0, mark = 0
        for v in 0..<a.n {
            for e in Int(a.xOff[v])..<Int(a.xOff[v + 1]) where a.xVotes[e] >= 8 {
                drawn += 1
                mark = (mark &* 31 &+ v &* 7 &+ Int(a.xDst[e]) &+ Int(a.xVotes[e])) & 0xffff_ffff
            }
        }
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(XCTUnwrap(LinksGlow.address) as CFURL, nil))
        let about = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let tiff = about?[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        XCTAssertEqual(tiff?[kCGImagePropertyTIFFImageDescription] as? String, "\(drawn) links, \(mark)")
    }

    func testHowLongTheMapTakes() async throws {
        let a = try await AtlasTests.atlas(), p = plan(a), clock = ContinuousClock()
        // Isaiah 9:6 has the most links of any verse.
        let v = a.verse(Place(book: 22, chapter: 9), 6)
        _ = a.links(of: v)
        print("SPEED unpack the glow (off the main thread):", clock.measure { XCTAssertNotNil(LinksGlow.load()) })
        let links = a.links(of: v)
        XCTAssertGreaterThan(links.count, 200)
        let arcs = clock.measure { for l in links { _ = p.arc(v, l.verse) } }
        print("SPEED shape \(links.count) arcs:", arcs)
        XCTAssertLessThan(arcs, .milliseconds(100))
        let tap = clock.measure { _ = p.nearest(to: CGPoint(x: 200, y: 200), from: v, among: links) }
        print("SPEED find the arc under a tap:", tap)
        XCTAssertLessThan(tap, .milliseconds(100))
    }
}
