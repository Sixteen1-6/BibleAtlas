import XCTest
@testable import BibleAtlas

/// The places of a verse, against what the site shows for the same data.
final class PlacesTests: XCTestCase {
    private func load() async throws -> (Atlas, PlaceAtlas) {
        let a = try await AtlasTests.atlas()
        let all = await PlaceStore.shared.all(a)
        return (a, try XCTUnwrap(all))
    }

    private func verse(_ a: Atlas, _ osis: String, _ c: Int, _ v: Int) -> Int {
        a.verse(Place(book: a.books.firstIndex { $0.osis == osis }!, chapter: c), v)
    }

    func testAVersesPlaces() async throws {
        let (a, d) = try await load()
        let philippi = verse(a, "Acts", 16, 12)
        XCTAssertEqual(d.names.byVerse[philippi]?.map(\.name), ["Philippi", "Macedonia"])
        XCTAssertEqual(d.names.byVerse.count, 4861)
        let has = await PlacesIndex.has(philippi, in: a), none = await PlacesIndex.has(verse(a, "John", 3, 16), in: a)
        XCTAssertTrue(has)
        XCTAssertFalse(none)
        // Every place a verse names has its line, and the name is one the BSB uses.
        for (v, here) in d.names.byVerse {
            for m in here {
                XCTAssertNotNil(d.info(m.place), a.label(v))
                XCTAssertFalse(m.name.isEmpty)
            }
        }
    }

    func testNoMoreCertainThanTheData() async throws {
        let (_, d) = try await load()
        func named(_ s: String) -> PlaceInfo? { d.names.names.firstIndex(of: s).flatMap { d.info($0) } }
        XCTAssertEqual(named("Philippi")?.confident, true)
        XCTAssertNil(named("Philippi")?.doubt)
        // About one in three: rings at the proposed sites, and the words say so.
        let beersheba = try XCTUnwrap(d.info(try XCTUnwrap(d.journeys.first?.stops.first { $0.name == "Beersheba" }?.place)))
        XCTAssertFalse(beersheba.confident)
        XCTAssertEqual(beersheba.proposed.count, 2)
        XCTAssertEqual(beersheba.doubt, "Location uncertain. The map marks only sites that have been proposed.")
        // Its one position is one the app may not draw.
        let zarephath = try XCTUnwrap(named("Zarephath"))
        XCTAssertNil(zarephath.spot)
        XCTAssertEqual(zarephath.doubt, "It is not marked on this map.")
        // Off the map's edge: said, not pointed at from inside it.
        let india = try XCTUnwrap(named("India"))
        XCTAssertNil(india.spot)
        XCTAssertEqual(india.doubt, "It lies beyond the edge of this map.")
        for p in d.places.compactMap({ $0 }) where !p.confident { XCTAssertNotNil(p.doubt, p.line) }
    }

    func testAJourneyFromAVerse() async throws {
        let (a, d) = try await load()
        let v = verse(a, "Acts", 16, 12)
        let j = try XCTUnwrap(d.journey(at: v, place: d.names.byVerse[v]?.first?.place))
        XCTAssertEqual(j.journey.title, "Paul’s second journey")
        XCTAssertEqual(j.stop + 1, 10)
        XCTAssertEqual(j.journey.stops.count, 19)
        XCTAssertEqual(j.journey.stops[j.stop + 1].name, "Thessalonica")
        XCTAssertNil(d.journey(at: verse(a, "John", 3, 16), place: nil))
        // Macedonia is named there too, but it is not the stop.
        let other = try XCTUnwrap(d.names.byVerse[v]?.last)
        XCTAssertEqual(other.name, "Macedonia")
        let k = try XCTUnwrap(d.journey(at: v, place: other.place))
        XCTAssertNotEqual(k.journey.stops[k.stop].place, other.place)
        XCTAssertEqual(k.journey.stops[k.stop].name, "Philippi")
        // A stop at the place itself comes before another at the verse.
        for (v, here) in d.names.byVerse {
            for m in here where d.journeys.contains(where: { $0.stops.contains { $0.verse == v && $0.place == m.place } }) {
                let j = try XCTUnwrap(d.journey(at: v, place: m.place))
                XCTAssertEqual(j.journey.stops[j.stop].place, m.place, a.label(v))
            }
        }
    }

    func testARoadToAnUncertainPlaceIsNotDrawnAsSure() async throws {
        let (_, d) = try await load()
        var unsure = 0
        for j in d.journeys {
            let sure = Dictionary(j.stops.compactMap { s in d.info(s.place).flatMap { p in p.spot.map { ("\($0)", p.confident) } } }, uniquingKeysWith: { $0 && $1 })
            for l in PlaceScene.of(j, at: j.stops.count - 1, in: d).legs {
                XCTAssertEqual(l.unsure, sure["\(l.from)"] == false || sure["\(l.to)"] == false, j.id)
                if l.unsure { unsure += 1 }
            }
        }
        XCTAssertGreaterThan(unsure, 10)
    }

    func testANameForAnotherPlaceSaysWhich() async throws {
        let (a, d) = try await load()
        func names(_ v: Int) -> [String] { PlaceScene.of(d.names.byVerse[v]!, others: [], picked: 0, in: d).markers.map(\.label) }
        XCTAssertTrue(names(verse(a, "1Pet", 5, 13)).contains("Babylon (Rome)"))
        XCTAssertEqual(d.places.compactMap { $0 }.first { $0.line.hasPrefix("a town, perhaps another name for Ai") }.map { $0.mapName("Avvim") }, "Avvim", "a guess is not a name")
        XCTAssertEqual(d.info(d.names.names.firstIndex(of: "Philippi")!)?.mapName("Philippi"), "Philippi")
    }

    /// Every faint place a finger can choose is an action for VoiceOver too.
    @MainActor func testTheOtherPlacesCanBeChosenWithoutTouchingThem() async throws {
        let (a, d) = try await load()
        let v = verse(a, "Acts", 16, 12), troas = try XCTUnwrap(d.names.byVerse[verse(a, "Acts", 16, 11)]?.first { $0.name == "Troas" })
        let map = PlaceMapView(atlas: d)
        map.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        var chosen: Int?
        map.onTap = { chosen = $0 }
        map.show(.of(d.names.byVerse[v]!, others: [troas], picked: 0, in: d), clear: CGRect(x: 0, y: 130, width: 402, height: 340), covers: [])
        let act = try XCTUnwrap(map.accessibilityCustomActions?.first { $0.name == "Show Troas" })
        XCTAssertEqual(act.actionHandler?(act), true)
        XCTAssertEqual(chosen, troas.place)
    }

    /// Every stop of every journey, and a spread of verses, on a small, a large
    /// and a sideways phone.
    @MainActor func testTheLitPlaceIsClearAndNoNameCoversAnother() async throws {
        let (a, d) = try await load()
        let screens: [(CGSize, CGRect, [CGRect])] = [
            (CGSize(width: 390, height: 844), CGRect(x: 0, y: 124, width: 390, height: 270), [CGRect(x: 12, y: 51, width: 366, height: 69), CGRect(x: 12, y: 398, width: 366, height: 350)]),
            (CGSize(width: 440, height: 956), CGRect(x: 0, y: 140, width: 440, height: 380), [CGRect(x: 12, y: 66, width: 416, height: 70), CGRect(x: 12, y: 524, width: 416, height: 330)]),
            (CGSize(width: 844, height: 390), CGRect(x: 47, y: 78, width: 330, height: 240), [CGRect(x: 59, y: 4, width: 306, height: 70), CGRect(x: 389, y: 10, width: 396, height: 300)]),
        ]
        var scenes: [(String, PlaceScene)] = []
        for j in d.journeys { for i in j.stops.indices { scenes.append(("\(j.id) \(i + 1)", .of(j, at: i, in: d))) } }
        for v in d.names.byVerse.keys.sorted().enumerated().filter({ $0.offset % 40 == 0 }).map(\.element) {
            let here = d.names.byVerse[v]!
            for i in here.indices { scenes.append((a.label(v), .of(here, others: [], picked: i, in: d))) }
        }
        let map = PlaceMapView(atlas: d)
        for (size, clear, covers) in screens {
            map.frame = CGRect(origin: .zero, size: size)
            for (name, scene) in scenes {
                map.show(scene, clear: clear, covers: covers)
                map.layoutIfNeeded()
                let to = PlaceFrame(size: size, clear: clear, box: d.geometry.box).fit(scene.fit, lit: scene.lit, span: scene.span)
                map.look(to)
                if let lit = scene.lit { XCTAssertTrue(clear.contains(to.screen(lit, in: size)), "\(name) is out of sight") }
                let names = map.names()
                if let i = scene.markers.firstIndex(where: { $0.tier == .lit }) { XCTAssertTrue(names.contains { $0.marker == i }, "\(name) has no name") }
                for (i, n) in names.enumerated() {
                    for c in covers { XCTAssertFalse(n.rect.insetBy(dx: 1, dy: 1).intersects(c), "\(name): \(n.text) is under the card") }
                    for m in names.dropFirst(i + 1) { XCTAssertFalse(n.rect.insetBy(dx: 1, dy: 1).intersects(m.rect.insetBy(dx: 1, dy: 1)), "\(name): \(n.text) covers \(m.text)") }
                }
            }
        }
    }

    /// What is under the fingers stays there, and the map is never pushed out of sight.
    func testZoomingAndTheEdge() async throws {
        let (_, d) = try await load()
        let f = PlaceFrame(size: CGSize(width: 402, height: 874), clear: CGRect(x: 0, y: 130, width: 402, height: 340), box: d.geometry.box)
        let start = PlaceCamera(center: PlaceGeometry.project(35, 30), scale: 80), finger = CGPoint(x: 120, y: 300)
        let on = start.map(finger, in: f.size), now = f.zoomed(start, by: 2, about: finger).screen(on, in: f.size)
        XCTAssertEqual(now.x, finger.x, accuracy: 0.01)
        XCTAssertEqual(now.y, finger.y, accuracy: 0.01)
        for far in [(-90.0, 80.0), (170, 80), (-90, -60), (170, -60)] {
            for scale in [1, 40, 5000] as [CGFloat] {
                let c = f.held(PlaceCamera(center: PlaceGeometry.project(far.0, far.1), scale: scale))
                XCTAssertTrue(d.geometry.box.contains(c.map(CGPoint(x: f.clear.midX, y: f.clear.midY), in: f.size)))
                XCTAssertGreaterThanOrEqual(c.scale, f.minScale)
                XCTAssertLessThanOrEqual(c.scale, PlaceFrame.maxScale)
            }
        }
    }

    @MainActor func testTheMapDrawsAtEveryScale() async throws {
        let (a, d) = try await load()
        let v = verse(a, "Acts", 16, 12)
        let j = try XCTUnwrap(d.journey(at: v, place: nil))
        let map = PlaceMapView(atlas: d)
        map.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        map.show(.of(j.journey, at: j.stop, in: d), clear: CGRect(x: 0, y: 130, width: 402, height: 340), covers: [])
        map.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let paper = UIGraphicsImageRenderer(bounds: map.bounds, format: format)
        for scale in [16, 60, 300] as [CGFloat] {
            map.look(PlaceCamera(center: map.camera.center, scale: scale))
            _ = paper.image { _ in map.draw(map.bounds) }
            let t = CACurrentMediaTime()
            _ = paper.image { _ in for _ in 0..<10 { map.draw(map.bounds) } }
            let ms = (CACurrentMediaTime() - t) * 100
            print("map at \(scale): \(ms) ms")
            // Loose, for a busy machine: about 1 ms of it is on the app's own thread.
            XCTAssertLessThan(ms, 250)
        }
    }
}
