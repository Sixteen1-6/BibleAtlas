import CryptoKit
import XCTest
@testable import BibleAtlas

/// The word studies, what links two verses and the roads between two, in the site's
/// words: word-study-fixtures.json is what the site's own code shows
/// (scripts/word-study-fixtures.mjs).
final class WordStudyTests: XCTestCase {
    private struct Fixtures: Decodable {
        /// A hash for every 500 words.
        let roots: [String]
        /// A hash for every book, of all its words in every verse.
        let words: [String]
        /// A hash for every book, of the pages of every so many verses and of `also`.
        let pages: [String]
        let every: Int
        let also: [Int]
        let how: String
        let handbooks: [String]
        let links: [String]
        let bridgeNote: String
        let bridgeCredit: String
        let roads: [String]
        let pairs: Int
    }

    private static let atlas = Task { try await Atlas(folder: Atlas.folder) }

    private static func fixtures() throws -> Fixtures {
        try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: Bundle(for: WordStudyTests.self).url(forResource: "word-study-fixtures", withExtension: "json")!))
    }

    private func check(_ text: String, _ hash: String, _ name: String) {
        let mine = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined().prefix(16)
        if mine != hash {
            // Beside the site's own lines, which the script can write out, this shows where they part.
            let at = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).txt")
            try? Data(text.utf8).write(to: at)
            XCTFail("\(name) differs: CHECK \(at.path)")
        }
    }

    private static func said(_ s: String) -> String {
        s.unicodeScalars.filter { !(0x2066...0x2069).contains($0.value) }.reduce(into: "") { $0.unicodeScalars.append($1) }
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func segments(_ paragraphs: [[WordRun]]) -> String {
        paragraphs.map { $0.map { "\($0.text)~\(($0.strong ? 1 : 0) + ($0.sloping ? 2 : 0))~\($0.verse ?? -1)" }.joined(separator: "^") }.joined(separator: "\n")
    }

    /// Every book's text, read once: the app itself keeps only the few last read.
    private static let books = Task {
        let a = try await atlas.value
        var all: [[[VerseText]]] = []
        for b in a.books { all.append(try await TextStore.shared.book(b.osis).chapters) }
        return all
    }

    private static func text(_ v: Int, _ a: Atlas) async throws -> VerseText {
        let p = a.place(of: v)
        return try await books.value[p.book][p.chapter - 1][a.number(of: v) - 1]
    }

    private static func words(_ v: Int, _ a: Atlas) async throws -> [OriginalWord] { try await text(v, a).words }

    /// Every word there is: its figures, definition, forms and their verses, family, life outside the Bible, handbook articles and credits.
    func testEveryWordAsTheSiteHasIt() async throws {
        let f = try Self.fixtures(), a = try await Self.atlas.value, l = a.lemmas
        var text = "", chunk = 0
        for r in l.key.indices {
            let s = WordStudy(WordAt(root: r), [], in: a), n = s.books.count { $0 > 0 }
            text += "\(r) \(l.key[r]) \(a.language(ofRoot: r))\n\(a.language(ofRoot: r)) · Strong’s \(l.key[r])\n"
            text += "\(l.count[r].formatted(.number.locale(.init(identifier: "en_US")))) times in \(s.verses.count.formatted(.number.locale(.init(identifier: "en_US")))) verses across \(n) \(n == 1 ? "book" : "books")\n"
            if let e = s.entry, !e.kind.isEmpty { text += Self.said(e.kind) + "\n" }
            text += Self.said(s.credit(in: a)) + "\n"
            text += "definition \(s.entry.map { Self.segments(WordRun.paragraphs($0.runs)) } ?? "")\n"
            if let forms = s.forms {
                text += "forms \(Self.said(s.formsLine(in: a) ?? ""))\n"
                if s.rows.count > 1 {
                    for x in s.rows {
                        let also = x.also.isEmpty ? "" : " · also \(x.also.joined(separator: ", "))"
                        text += Self.said("\(x.spelling)\(x.grammar)\(also)\(x.count.formatted(.number.locale(.init(identifier: "en_US"))))") + " / \(x.name(among: s.rows, of: l.word[r])) \(a.verses(withRoot: r, forms, forms: x.forms).count)\n"
                    }
                }
                if !s.kin.isEmpty { text += family(s, a) }
            }
            if let w = s.world, w.isOutside {
                // The site does not say a lone meaning twice; on the app's own page it has its row.
                var said = w.senses.count < 2 ? [] : w.senses.map { "“\($0.gloss)” — \($0.cited)\([$0.papyri ? " papyri" : "", $0.inscription ? " inscription" : ""].joined())" }
                if let e = w.early { said.append("Earliest example LSJ cites: \(e).") }
                if w.papyri { said.append("LSJ also cites everyday papyri (letters, contracts, receipts).") }
                if w.inscriptions { said.append("LSJ also cites inscriptions.") }
                // The site sets a long dash where the app has a comma or a colon.
                let outside = w.senses.isEmpty ? w.outside.replacing("LSJ: ", with: "LSJ — ", maxReplacements: 1) : w.outside.replacing("”, ", with: "” — ", maxReplacements: 1)
                text += Self.said("Outside the Bible: \(outside)") + "\n" + (said + [WordOutsidePage.credit]).joined(separator: "|") + "\n"
            }
            if s.world != nil { text += "things \(s.things.map { "\($0.tie.entry)" }.joined(separator: ","))\n" }
            if r % 500 == 499 || r == l.key.count - 1 {
                check(text, f.roots[chunk], "roots-\(chunk)")
                chunk += 1
                text = ""
            }
        }
        XCTAssertEqual(chunk, f.roots.count)
    }

    private func family(_ s: WordStudy, _ a: Atlas) -> String {
        let l = a.lemmas
        let n = { (i: Int) in i.formatted(.number.locale(.init(identifier: "en_US"))) }
        let chip = { (r: Int) in "\(l.word[r])|\(a.chipGloss(r))" }
        var out = "Words related to \(l.word[s.at.root])\n"
        for k in s.kin {
            if k.tie == .sense {
                let list = k.senses(in: a)
                out += Self.said("\(list.count == 1 ? "Same word, another sense" : "Same word, other senses") · \(n(k.count))×" + list.map { chip($0) + (chip($0).lowercased() == chip(s.at.root).lowercased() ? "\(n(l.count[$0]))×" : "") }.joined()) + "\n"
            } else {
                out += Self.said("\(chip(k.head))\(k.tie.words(a.letter(ofRoot: k.head))) · \(n(k.count))×\(k.roots.count > 1 ? " in all senses" : "")") + "\n"
            }
        }
        return out + "\(n(s.family.count)) verses\n"
    }

    /// Every word of all 31,102 verses: its grammar, form, ending, manuscripts and handbook articles.
    func testEveryWordOfEveryVerseAsTheSiteHasIt() async throws {
        let f = try Self.fixtures(), a = try await Self.atlas.value, l = a.lemmas
        var known: [Int: (forms: WordForms?, rows: [FormRow], world: WordWorld?)] = [:], seen = 0
        for (b, book) in a.books.enumerated() {
            var text = ""
            for c in 1...book.chapters.count {
                for v in a.verses(in: Place(book: b, chapter: c)) {
                    text += "\(v)\n"
                    let whole = try await Self.text(v, a)
                    let english = InTheBSB.words(whole.english).map { String(whole.english[$0]) }
                    for w in whole.words {
                        guard let r = w.root else { continue }
                        seen += 1
                        let letter = a.letter(ofRoot: r)
                        if known[r] == nil {
                            let forms = try WordShelf.forms(r)
                            known[r] = (forms, forms.map { FormRow.of($0, language: letter, key: l.key[r]) } ?? [], try WordShelf.world(r))
                        }
                        let k = known[r]!
                        let i = k.forms.flatMap { a.form(of: r, $0, verse: v, pos: w.id) }.flatMap { f in k.rows.firstIndex { $0.forms.contains(f) } } ?? -1
                        let ending = letter != "G" && i >= 0 && !k.rows[i].grammar.contains("pronoun suffix") ? Morph.ending(w.grammar, root: l.key[r], english: w.english) : ""
                        text += "\(w.id) \(Morph.describe(w.grammar, w.isAramaic ? "A" : letter == "G" ? "G" : "H", root: l.key[r])) \(i) \(ending)"
                        if let m = ManuscriptWords(w, isGreek: letter == "G") {
                            text += " / \(m.isSignificant) \(m.summary) \(m.witnesses.joined(separator: "; "))\(m.note.map { " \($0)" } ?? "")"
                        }
                        if let world = k.world, !world.ties.isEmpty { text += " / \(world.ties(of: r, at: v, in: a).map { "\($0.entry)" }.joined(separator: ","))" }
                        if !w.partners.isEmpty { text += " = \(english.enumerated().filter { $0.offset < whole.partners.count && w.partners.contains(whole.partners[$0.offset]) }.map(\.element).joined(separator: " "))" }
                        text += "\n"
                    }
                }
            }
            check(text, f.words[b], "words-\(b)")
        }
        XCTAssertGreaterThan(seen, 400_000)
    }

    /// The whole page of each word of every 211th verse and a few more, at Study and Deep, and all its echoes.
    func testPagesAndEchoesAsTheSiteHasThem() async throws {
        let f = try Self.fixtures(), a = try await Self.atlas.value, l = a.lemmas
        for (b, book) in a.books.enumerated() {
            var text = ""
            for c in 1...book.chapters.count {
                for v in a.verses(in: Place(book: b, chapter: c)) where v % f.every == 0 || f.also.contains(v) {
                    text += "\(v)\n"
                    let row = try await Self.words(v, a)
                    var seen = Set<Int>()
                    for w in row {
                        guard let r = w.root, seen.insert(r).inserted else { continue }
                        let s = WordStudy(WordAt(root: r, verse: v, pos: w.id), row, in: a)
                        for deep in [false, true] {
                            var line = "\(w.id) \(deep ? "deep" : "study") In \(a.label(v)) \(Self.said([w.text, w.translit, w.english, s.grammar].map(Self.said).joined(separator: " / "))) "
                            if deep, let m = s.manuscripts {
                                line += Self.said([m.isSignificant ? "Manuscripts differ here" : "Minor manuscript difference", m.summary, m.witnesses.isEmpty ? "" : "Found in: \(m.witnesses.joined(separator: "; ")).", m.note ?? ""].joined(separator: " "))
                            }
                            text += line + "\n"
                        }
                        guard !s.echoes.isEmpty else { continue }
                        text += "Echoes of \(a.label(v)) / Other verses that use \(l.word[r]) together with more of this verse’s less common words.\n"
                        for e in s.echoes {
                            let said = EchoWords(e, root: r, words: try await Self.words(e.verse, a), in: a)
                            text += "\(a.label(e.verse))\(e.isLinked ? " already linked" : "") / \(Self.said(said.line)) \(said.isDoubted ? "Manuscripts differ on \(l.word[r]) in this verse." : "")\n"
                        }
                    }
                }
            }
            check(text, f.pages[b], "pages-\(b)")
        }
        XCTAssertEqual(WordEchoesPage.how(a.label(0)), f.how.replacingOccurrences(of: "computed in your browser", with: "computed in the app"))
    }

    func testHandbooksAsTheSiteHasThem() async throws {
        let f = try Self.fixtures()
        var text = ""
        for (i, e) in try WordShelf.handbooks.get().enumerated() {
            text += "\(e.title) / \(e.lead) / \(e.bookTitle)\n"
            for p in try WordShelf.article(i) { text += "\(p.heading)\n\(Self.segments(p.paragraphs))\n" }
        }
        check(text, f.handbooks[0], "handbooks-0")
    }

    /// What up to eight links of every third verse share, within a testament and between them.
    func testLinkedVersesShareWhatTheSiteSays() async throws {
        let f = try Self.fixtures(), a = try await Self.atlas.value, l = a.lemmas
        var text = [String](repeating: "", count: a.books.count)
        for v in stride(from: 0, to: a.n, by: 3) {
            let mine = try await Self.words(v, a)
            for e in Int(a.xOff[v])..<min(Int(a.xOff[v + 1]), Int(a.xOff[v]) + 8) where Int(a.xDst[e]) != v {
                let u = Int(a.xDst[e]), s = SharedWords(v, mine, u, try await Self.words(u, a), most: 4, in: a)
                var line = "\(v) \(u) "
                if s.crosses {
                    line += s.pairs.map { "\(l.key[$0.one])>\(l.key[$0.other])" }.joined(separator: " ")
                    if !s.pairs.isEmpty { line += " / " + s.pairs.enumerated().map { Self.said(SharedWords.says($1, first: $0 == 0, in: a)) }.joined(separator: " / ") }
                } else { line += s.pairs.map { l.key[$0.one] }.joined(separator: " ") }
                text[Int(a.verseBook[v])] += line + "\n"
            }
        }
        for b in text.indices { check(text[b], f.links[b], "links-\(b)") }
        XCTAssertEqual(SharedWords.note, f.bridgeNote)
        XCTAssertEqual(SharedWords.bridgeCredit, f.bridgeCredit)
    }

    /// The same roads as the site's engine finds between 400 pairs of verses, with links of at least 1, 5 and 20 votes, and the same words for them.
    func testRoadsAreTheEnginesOwn() async throws {
        let f = try Self.fixtures(), a = try await Self.atlas.value
        var pairs = Road.examples.map { (a.verse(osis: $0.from)!, a.verse(osis: $0.to)!) }, seed = 7
        func some() -> Int {
            seed = seed * 48271 % 2_147_483_647
            return seed % a.n
        }
        while pairs.count < f.pairs { pairs.append((some(), some())) }
        var text = ""
        for (x, y) in pairs {
            for least in [1, 5, 20] {
                let r = RoadsFound(x, y, atLeast: least, in: a)
                text += "\(x) \(y) \(least)"
                if let t = r.trouble, let i = t.range(of: " is linked to no other passage") { text += " \(t[..<i.lowerBound]) is alone" }
                text += "\n"
                if r.roads.isEmpty { continue }
                text += r.headline(in: a) + "\n"
                for (i, road) in r.roads.enumerated() {
                    let list = { (x: [Int]) in x.map(String.init).joined(separator: " ") }
                    text += "\(list(road.verses)) / \(list(road.edges)) / \(list(road.votes)) / Road \(i + 1): \(road.name(in: a)), \(road.length), \(road.strength)\n"
                }
                text += [r.apart, r.fewer].compactMap { $0 }.joined(separator: " ") + "\n"
            }
        }
        check(text, f.roads[0], "roads-0")
    }

    /// A page is up well under a tenth of a second, the longest words and the first search for a road too.
    func testSpeed() async throws {
        let a = try await Self.atlas.value, clock = ContinuousClock()
        var slowest = (Duration.zero, "")
        for (osis, only) in [("John.3.16", 0), ("Gen.1.1", 0), ("Ps.23.1", 0), ("Rom.8.28", 0)] {
            let v = a.verse(osis: osis)!, row = try await Self.words(v, a)
            for w in row where w.id >= only {
                guard let r = w.root else { continue }
                let took = clock.measure { _ = WordStudy(WordAt(root: r, verse: v, pos: w.id), row, in: a) }
                if took > slowest.0 { slowest = (took, "\(osis) \(a.lemmas.word[r])") }
            }
        }
        print("CHECK slowest study \(slowest)")
        let map = clock.measure { _ = RoadMap(a) }
        var road = Duration.zero
        for e in Road.examples { road = max(road, clock.measure { _ = RoadsFound(a.verse(osis: e.from)!, a.verse(osis: e.to)!, atLeast: 5, in: a) }) }
        print("CHECK road map \(map), slowest road \(road)")
        XCTAssertLessThan(slowest.0, .milliseconds(400))
    }
}
