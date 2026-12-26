import CryptoKit
import SwiftUI
import XCTest
@testable import BibleAtlas

/// The tours, the most connected verses and the wheel are the site's, word for word:
/// around-fixtures.json is what the site's own code says (scripts/around-fixtures.mjs).
@MainActor final class AroundTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Wheel: Decodable {
            let books: [[Double]], top: [[Double]], angles: [Int], cards: [[String]], pairs: [String], kept: [String]
        }
        let lines: [String]
        let panels: [String: [String]]
        let edges: [String: [[Int]]]
        let hubs: [String]
        let hubsFirst: Int
        let wheel: Wheel
    }

    private static let fixtures: Fixtures = {
        let url = Bundle(for: AroundTests.self).url(forResource: "around-fixtures", withExtension: "json")!
        return try! JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }()

    private func hash(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined().prefix(16).description }

    private func model(_ a: Atlas) -> AppModel {
        let name = "around.tests", d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return AppModel(atlas: a, defaults: d)
    }

    // MARK: Tours

    func testEveryLineIsTheSites() async throws {
        let a = try await AtlasTests.atlas(), note = ToursNote()
        for depth in Depth.allCases {
            var text = a.books.map { _ in "" }
            for v in 0..<a.n { text[Int(a.verseBook[v])] += "\(v - a.books[Int(a.verseBook[v])].start)\t\(await note.line(v, depth: depth, in: a) ?? "")\n" }
            XCTAssertEqual(text.map(hash), Self.fixtures.lines, depth.name)
        }
    }

    func testEveryPanelIsTheSites() async throws {
        let a = try await AtlasTests.atlas(), tours = await Tours.load()
        XCTAssertEqual(Set(tours.at.keys), Set(Self.fixtures.panels.keys.compactMap(Int.init)))
        XCTAssertEqual(tours.at.count, 179)
        XCTAssertEqual(tours.all.count, 6)
        for (key, site) in Self.fixtures.panels {
            let v = Int(key)!
            let ours = tours.at[v]!.flatMap { t -> [String] in
                let i = t.steps.firstIndex(of: v)!
                // The site's key ends in an arrow, which is a picture here.
                return ["x-tours-title\t\(t.title)", "x-tours-count\t\(Tours.count(t, i))", "x-tours-btn\t\(Tours.follow) ›"]
                    + (i > 0 ? ["x-tours-btn\t\(Tours.again)"] : []) + t.steps.map { "x-tours-link\t\(a.label($0))" }
            }
            XCTAssertEqual(ours, site, key)
        }
    }

    func testTheMapDrawsTheSitesLinks() async throws {
        let a = try await AtlasTests.atlas()
        for t in await Tours.load().all {
            let ours = Set(a.edges(among: t.steps).map { [$0.from, $0.to, $0.span] })
            XCTAssertEqual(ours, Set(Self.fixtures.edges[t.id]!), t.id)
        }
    }

    func testAWalk() async throws {
        let a = try await AtlasTests.atlas(), app = model(a), t = await Tours.load().all[0]
        let here = app.place
        app.depth = .simple
        app.sheet = .explore
        app.follow(t, at: 4)
        XCTAssertNil(app.sheet)
        XCTAssertEqual(app.around.screen, .tour)
        // The page under it stays where it was.
        XCTAssertEqual(app.place, here)
        app.around.step(1)
        XCTAssertEqual(app.around.at, 5)
        // Reading a stop on the page, wandering off, and back to the same stop.
        app.read(t.steps[5], from: .tour)
        XCTAssertNil(app.around.screen)
        XCTAssertEqual(app.focus, t.steps[5])
        XCTAssertEqual(app.place, a.place(of: t.steps[5]))
        app.open(Place(book: 0, chapter: 3))
        XCTAssertEqual(app.around.home, .tour)
        app.comeBack()
        XCTAssertEqual(app.around.screen, .tour)
        XCTAssertNil(app.around.home)
        XCTAssertEqual(app.around.at, 5)
        // It stops at its ends, and nothing has changed the level.
        app.around.step(99)
        XCTAssertEqual(app.around.at, 5)
        app.around.go(to: 99)
        XCTAssertEqual(app.around.at, 5)
        app.around.go(to: t.steps.count - 1)
        XCTAssertEqual(app.around.at, t.steps.count - 1)
        app.around.go(to: 5)
        app.around.endTour()
        XCTAssertNil(app.around.tour)
        XCTAssertNil(app.around.screen)
        XCTAssertEqual(app.depth, .simple)
        // The same verse again stays lit: it is not a second tap.
        app.read(t.steps[5], from: .hubs)
        app.read(t.steps[5], from: .hubs)
        XCTAssertEqual(app.focus, t.steps[5])
        app.comeBack()
        XCTAssertEqual(app.sheet, .explore)
        XCTAssertEqual(app.around.hub, t.steps[5])
    }

    func testATourIsThereAgain() async throws {
        let a = try await AtlasTests.atlas(), d = UserDefaults(suiteName: "around.tests")!, tours = await Tours.load().all
        var app = model(a)
        func again() -> AppModel { app.keep(); return AppModel(atlas: a, defaults: d) }
        // Closed by the phone with the tour open, or while a verse of it is read.
        app.follow(tours[5], at: 20)
        app = again()
        XCTAssertEqual(app.around.screen, .tour)
        XCTAssertEqual(app.around.tour, tours[5])
        XCTAssertEqual(app.around.at, 20)
        app.read(tours[5].steps[20], from: .tour)
        app = again()
        XCTAssertNil(app.around.screen)
        XCTAssertEqual(app.around.home, .tour)
        app.comeBack()
        XCTAssertEqual(app.around.screen, .tour)
        XCTAssertEqual(app.around.at, 20)
        // Left, it does not come back by itself, and carries on from the same stop. Each has its own.
        app.around.endTour()
        app = again()
        XCTAssertNil(app.around.tour)
        XCTAssertNil(app.around.home)
        XCTAssertEqual(app.around.stopped(tours[5]), 20)
        XCTAssertNil(app.around.stopped(tours[0]))
        app.follow(tours[0], at: 0)
        XCTAssertNil(app.around.stopped(tours[0]))
        app.around.step(1)
        XCTAssertEqual(app.around.stopped(tours[0]), 1)
        // Walked to its end, it starts from its first stop again.
        app.around.go(to: tours[0].steps.count - 1)
        app.around.endTour()
        app = again()
        XCTAssertNil(app.around.stopped(tours[0]))
        XCTAssertEqual(app.around.stopped(tours[5]), 20)
    }

    // MARK: The most connected

    func testTheMostConnectedAreTheSites() async throws {
        let a = try await AtlasTests.atlas(), h = Hubs(a), site = Self.fixtures.hubs
        XCTAssertEqual(Hubs.first, Self.fixtures.hubsFirst)
        XCTAssertEqual(site[0], "h2\tMost connected verses")
        XCTAssertEqual(site[1].dropFirst(6), "Ranked by PageRank over the cross-reference graph: a" + Hubs.why.dropFirst(1))
        let ours = h.list.enumerated().flatMap { i, x in ["row\t\(i + 1). \(a.label(x.verse))\(x.links) links", "snip\t\(x.verse)"] }
        XCTAssertEqual(ours, Array(site[2..<102]))
        // The site prints the number as the file has it, 0.8500000238418579.
        XCTAssertEqual("source\t\(h.source)", site[102].replacingOccurrences(of: "0.8500000238418579", with: "0.85"))
    }

    // MARK: The wheel

    func testTheWheelStandsAsOnTheSite() async throws {
        let a = try await AtlasTests.atlas(), w = Wheel(a), site = Self.fixtures.wheel
        XCTAssertEqual(w.books.count, 66)
        for (x, y) in zip(w.books, site.books) {
            XCTAssertEqual(x.from, y[0], accuracy: 2e-6)
            XCTAssertEqual(x.to, y[1], accuracy: 2e-6)
        }
        XCTAssertEqual(w.top.map { [$0.i, $0.j, $0.n] }, site.top.map { $0.prefix(3).map(Int.init) })
        for (e, y) in zip(w.ends, site.top) {
            for (x, z) in zip([e.0.from, e.0.to, e.1.from, e.1.to], y.dropFirst(3)) { XCTAssertEqual(x, z, accuracy: 2e-6) }
        }
        for (k, i) in site.angles.enumerated() { XCTAssertEqual(w.book(at: Double(k - 720) * .pi / 360), i, "\(k)") }
    }

    private func words(_ w: Wheel, _ f: WheelBook) -> [String] {
        let b = w.atlas.books
        return ["h2\t\(b[f.i].name)", "wh-sub\t\(w.about(f))", "wh-h3\tMost connected verses"]
            + f.top.flatMap { ["wh-verse\t\(w.atlas.label($0))", "snip\t\($0)"] }
            + ["wh-h3\tTalks most with"] + f.partners.map { "wh-partner\t\(b[$0.j].name)\($0.n.formatted())" }
            + ["wh-reach\t\(w.reach(f))", "summary\tHow these are chosen", "p\t\(w.howBook)", "source\t\(Wheel.sourceBook)"]
    }

    private func words(_ w: Wheel, _ p: WheelPassages) -> [String] {
        let a = w.atlas
        return ["h2\t↔", "wh-bookbtn\t\(a.books[p.i].name)", "wh-bookbtn\t\(a.books[p.j].name)", "wh-sub\t\(Wheel.between(p))",
                p.rows.isEmpty ? "wh-lead\t\(Wheel.noVotes)" : "wh-lead\t\(Wheel.strongest)"]
            + p.rows.flatMap { r in
                ["wh-pair\t\(r.votes.formatted())", "wh-verse\t\(a.label(r.a, span: r.aSpan))", "snip\t\(r.a)", "wh-verse\t\(a.label(r.b, span: r.bSpan))", "snip\t\(r.b)"]
            }
            + ["summary\tHow these are chosen", "p\t\(w.howPair(p))", "source\t\(Wheel.sourcePair)"]
    }

    func testEveryBooksCardIsTheSites() async throws {
        let a = try await AtlasTests.atlas(), w = Wheel(a)
        for (i, site) in Self.fixtures.wheel.cards.enumerated() {
            // The site's two step keys and its reader key are keys here too, with words of their own.
            XCTAssertEqual(words(w, w.facts(i)), site.filter { !$0.hasPrefix("wh-step") && !$0.hasPrefix("wh-read") }, a.books[i].name)
        }
    }

    func testEveryPairsCardIsTheSites() async throws {
        let a = try await AtlasTests.atlas(), w = Wheel(a), site = Self.fixtures.wheel
        XCTAssertEqual(words(w, w.passages(0, 57)), site.kept)
        for i in 0..<66 {
            var all = ""
            for j in i + 1..<66 where w.total(i, j) > 0 { all += "\(i) \(j)\n\(words(w, w.passages(i, j)).joined(separator: "\n"))\n" }
            XCTAssertEqual(hash(all), site.pairs[i], a.books[i].name)
        }
    }

    func testTheWheelTurnsToTheBook() async throws {
        let w = Wheel(try await AtlasTests.atlas())
        var turn = 0.0
        for i in [0, 65, 1, 40, 18, 65, 0] {
            let next = WheelPlan.turn(to: w.books[i].middle, from: turn)
            XCTAssertLessThanOrEqual(abs(next - turn), .pi + 1e-9)
            XCTAssertEqual(w.book(at: .pi / 2 - next), i)
            turn = next
        }
        // A quarter of a circle under the thumb is about a quarter of a turn.
        let plan = WheelPlan(size: CGSize(width: 390, height: 380)), c = plan.center, r = plan.radius
        var sum = 0.0
        for k in 0..<90 {
            func at(_ d: Int) -> CGPoint { CGPoint(x: c.x + cos(Double(d) * .pi / 180) * r, y: c.y + sin(Double(d) * .pi / 180) * r) }
            sum += plan.turned(from: at(k), to: at(k + 1))
        }
        XCTAssertEqual(sum, .pi / 2, accuracy: 0.01)
        XCTAssertLessThan(c.y + r + WheelPlan.rim + 44, 380)
    }

    // MARK: The guide

    func testEveryStopShowsWhatItSays() async throws {
        let a = try await AtlasTests.atlas()
        XCTAssertEqual(Set(GuideStops.all.map(\.stop.id)).count, GuideStops.all.count)
        for s in [GuideStops.hello] + GuideStops.all.map(\.stop) {
            XCTAssertFalse((s.title + s.body).contains("\u{2014}"), s.id)
            for name in [s.scene.verse, s.scene.chapter, s.scene.from].compactMap({ $0 }) { XCTAssertNotNil(a.verse(osis: name), name) }
            if case .theme(let id) = s.scene.page { XCTAssertTrue(a.themes.contains { $0.id == id }) }
            if case .ask(let id) = s.scene.page { let ix = await AskBook.index(); XCTAssertTrue(ix?.questions.contains { $0.id == id } == true) }
            let app = GuideStage.model(s.scene, a)
            XCTAssertEqual(app.focus, s.scene.verse.flatMap(a.verse(osis:)), s.id)
            XCTAssertEqual(app.tab, s.scene.tab, s.id)
            // No stop quietly needs a deeper level than it says.
            XCTAssertEqual(app.depth, s.scene.depth, s.id)
            XCTAssertEqual(app.trail.isEmpty, s.scene.from == nil, s.id)
            // The keys the words speak of are really on the bar.
            if let v = app.focus, s.scene.tab == .places || s.scene.tab == .links {
                let c = await VerseCounts.of(v, tabs: VerseItems.order, depth: s.scene.depth, in: a)
                XCTAssertTrue(s.scene.tab == .places ? c.places : c.links > 0, s.id)
            }
        }
        XCTAssertNil(GuideVoices.one)
    }

    func testTheGuideTouchesNothingOfTheReaders() async throws {
        let a = try await AtlasTests.atlas(), app = model(a)
        XCTAssertTrue(app.around.offers)
        let was = (app.place, app.depth, Commentary.shared.isOpen)
        let mine = MineStore.shared, kept = mine.kept, isMarking = mine.isMarking
        app.openGuide()
        for (_, s, _) in GuideStops.all {
            let small = GuideStage.model(s.scene, a)
            XCTAssertFalse(small.mine === mine, s.id)
            XCTAssertEqual(small.mine.kept, s.scene.isMine ? GuideStage.kept : MineKept(), s.id)
            // Even a change made there stays there.
            small.mine.highlight("John.1.1", MineColors.ready[1].color)
        }
        XCTAssertEqual(mine.kept, kept)
        XCTAssertEqual(mine.isMarking, isMarking)
        XCTAssertEqual(app.place, was.0)
        XCTAssertEqual(app.depth, was.1)
        XCTAssertEqual(Commentary.shared.isOpen, was.2)
        // Offered once: answered either way, it does not come again.
        XCTAssertFalse(app.around.offers)
        XCTAssertFalse(Around(defaults: UserDefaults(suiteName: "around.tests")!).offers)
    }

    func testSpeed() async throws {
        let a = try await AtlasTests.atlas()
        func ms(_ name: String, _ limit: Double, _ f: () -> Void) {
            let t = ContinuousClock().measure(f) / .milliseconds(1)
            print("SPEED \(name): \(t.formatted(.number.precision(.fractionLength(2)))) ms")
            XCTAssertLessThan(t, limit, name)
        }
        _ = await Tours.load()
        let tours = Tours.kept!
        ms("31,102 tour lines", 100) { for v in 0..<a.n { _ = tours.line(v) } }
        ms("links of the six tours", 50) { for t in tours.all { _ = a.edges(among: t.steps) } }
        ms("most connected verses, first time", 400) { _ = Hubs(a) }
        var w: Wheel!
        ms("the wheel, first time", 400) { w = Wheel(a) }
        ms("66 books' cards", 400) { for i in 0..<66 { _ = w.facts(i) } }
        ms("Isaiah and Psalms", 100) { _ = w.passages(18, 22) }
    }
}
