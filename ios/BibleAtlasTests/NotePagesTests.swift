import SwiftUI
import XCTest
@testable import BibleAtlas

/// The notes' own pages, put on the screen and read as VoiceOver reads them. The other
/// tests hold their words to the site's; these hold the pages to showing them: all of
/// them at their level, none from a deeper one, and no commentary before its notice.
@MainActor final class NotePagesTests: PageTestCase {
    /// A page of the site, from the fixtures the other tests use: its lines at a level.
    private struct Page {
        let id: String, verse: Int, depth: Depth
        var lines: [String]
        /// The line and the button in its place before the notice.
        var closed: [String]?
    }

    private static func read<T: Decodable>(_ name: String, _ of: T.Type) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(contentsOf: Bundle(for: NotePagesTests.self).url(forResource: name, withExtension: "json")!))
    }

    private static func pages() throws -> [Page] {
        struct Words: Decodable {
            struct Page: Decodable { let id: String, verse: Int, level: String, lines: [String] }
            let pages: [Page]
        }
        struct Layers: Decodable {
            struct Kept: Decodable { let kept: [String: String] }
            let layers: Kept, asked: Kept
        }
        struct Study: Decodable { let pages: [String: [String]] }
        var out = try read("notes-words-fixtures", Words.self).pages.map { Page(id: $0.id, verse: $0.verse, depth: Depth(rawValue: $0.level)!, lines: $0.lines) }
        let l = try read("layers-fixtures", Layers.self)
        for (id, kept) in [("layers", l.layers.kept), ("hard-verses", l.asked.kept)] {
            for (key, text) in kept {
                let k = key.split(separator: " ")
                guard let d = Depth(rawValue: String(k[1])) else { continue }
                out.append(Page(id: id, verse: Int(k[0])!, depth: d, lines: text.split(separator: "\n").map(String.init)))
            }
        }
        for (key, lines) in try read("study-fixtures", Study.self).pages {
            let k = key.split(separator: " ")
            guard k.count == 2, let v = Int(k[1]), let study = lines.firstIndex(of: "study"), let deep = lines.firstIndex(of: "deep") else { continue }
            let closed = lines[0].dropFirst("closed\t".count).components(separatedBy: " | ")
            out.append(Page(id: String(k[0]), verse: v, depth: .study, lines: Array(lines[(study + 1)..<deep]), closed: closed))
            out.append(Page(id: String(k[0]), verse: v, depth: .deep, lines: Array(lines[(deep + 1)...]), closed: closed))
        }
        return out.sorted { ($0.id, $0.verse, $0.depth) < ($1.id, $1.verse, $1.depth) }
    }

    /// Letters and numbers only: how they are set out differs.
    private static func letters(_ s: some StringProtocol) -> String {
        String(String.UnicodeScalarView(s.lowercased().unicodeScalars.filter { u in
            switch u.properties.generalCategory {
            case .lowercaseLetter, .uppercaseLetter, .otherLetter, .decimalNumber: true
            default: false
            }
        }))
    }

    /// The words of a line, without what kind it is and where its links lead: each part of
    /// them that has to be on the page as it is.
    private static func words(_ line: String, _ a: Atlas) -> [String] {
        guard let tab = line.firstIndex(of: "\t") else { return [] }
        let kind = line[..<tab], rest = String(line[line.index(after: tab)...])
        func plain(_ s: String) -> String { s.replacingOccurrences(of: #"[\[{<][^\[\]{}<>|]*\|(Read [^|\]]*\|)?"#, with: " ", options: .regularExpression) }
        let out: [String] = switch kind {
        // The walk has a page of its own here, and a person's verses are not marked on the map but drawn.
        case "walk", "closed", "button", "more": []
        case "passage": Int(rest.prefix { $0.isNumber }).map { [a.label($0), a.bsb[$0]] } ?? []
        case "count": [String(rest.prefix { $0 != "[" })]
        case "family", "verse": plain(rest).components(separatedBy: CharacterSet(charactersIn: "]:·"))
        case "person": [String(rest.dropFirst("[set|".count).prefix { $0 != "(" })]
        case "deeper": [String(rest.drop { $0 != " " })]
        case "ref": [rest.components(separatedBy: "|").last!]
        case "word": [String(rest.components(separatedBy: "|").last!.prefix { $0 != " " })]
        case "kind": plain(rest).components(separatedBy: "|")
        case "p": [plain(rest.replacingOccurrences(of: #"\^[a-z] ?"#, with: "", options: .regularExpression))]
        case "item": rest.components(separatedBy: " | ")
        default: [plain(rest)]
        }
        return out.map(letters).filter { !$0.isEmpty }
    }

    /// The lines that are open when the page comes up: what is folded away is not.
    private static func open(_ lines: [String]) -> [String] {
        var out: [String] = [], isShut = false
        for l in lines {
            let kind = l.prefix { $0 != "\t" }
            if !["p", "ul"].contains(kind) { isShut = kind == "fold closed" }
            if !isShut || kind == "fold closed" { out.append(l) }
        }
        return out
    }

    /// Everything on the page once its words have come.
    private func settled() async throws -> [String] {
        var last: [String] = [], same = 0
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(60))
            let now = said().map { [$0.accessibilityLabel, $0.accessibilityValue].compactMap { $0 }.joined(separator: " ") }
            same = now == last && now.count > 3 ? same + 1 : 0
            last = now
            if same == 4 { break }
        }
        return last
    }

    /// The words of a note's page, with what the app has a tap away and the site under one another.
    private func screen(_ id: String, _ v: Int, _ d: Depth) async throws -> String {
        _ = try await show(XCTUnwrap(VerseNotes.note(id)).page(v), d)
        var out = try await settled()
        if id == "customs", d == .deep {
            while isThere("Read all") {
                try await press("Read all")
                out += try await settled()
            }
        }
        if id == "people" {
            let a = try await AtlasTests.atlas(), data = await PeopleNote.data.get(a)
            for i in try XCTUnwrap(data?.at[v]) {
                _ = try await show(PersonPage(index: i, verse: v), d)
                out += try await settled()
            }
        }
        return Self.letters(out.joined(separator: " "))
    }

    /// Word for word at its level, and at a level before it nothing of what only a deeper one has.
    func testAPageShowsAllOfItsLevelAndNothingDeeper() async throws {
        Commentary.shared.finish()
        let a = try await AtlasTests.atlas(), pages = try Self.pages()
        XCTAssertEqual(Set(pages.map(\.id)), ["layers", "hard-verses", "aramaic", "readings", "people", "wordplay", "dictionary", "notes", "customs"])
        var held = 0, kept = 0
        for (key, own) in Dictionary(grouping: pages, by: { "\($0.id) \($0.verse)" }).sorted(by: { $0.key < $1.key }) {
            for p in own {
                let on = try await screen(p.id, p.verse, p.depth)
                let missing = Self.open(p.lines).filter { l in !Self.words(l, a).allSatisfy(on.contains) }
                XCTAssertEqual(missing, [], "\(key) at \(p.depth.name) does not show")
                held += p.lines.count
                let mine = Self.letters(p.lines.flatMap { Self.words($0, a) }.joined())
                for deeper in own where deeper.depth > p.depth {
                    let only = deeper.lines.filter { l in l.count > 20 && !Self.words(l, a).allSatisfy(mine.contains) }
                    kept += only.count
                    XCTAssertEqual(only.filter { l in Self.words(l, a).contains { $0.count > 12 && !mine.contains($0) && on.contains($0) } }, [], "\(key) at \(p.depth.name) shows what is for \(deeper.depth.name)")
                }
            }
        }
        // The site's words at Study are not in the fixtures for these two.
        for p in pages where ["people", "readings"].contains(p.id) {
            let on = try await screen(p.id, p.verse, .study)
            for l in p.lines where l.hasPrefix("how\t") || l.hasPrefix("foot\t") {
                kept += 1
                XCTAssertFalse(Self.words(l, a).contains(where: on.contains), "\(p.id) \(a.label(p.verse)) at Study shows \(l)")
            }
        }
        XCTAssertGreaterThan(held, 800)
        XCTAssertGreaterThan(kept, 80)
    }

    /// Before the notice a page of commentary is its title, the verse, the site's closed line,
    /// where it is from, and two keys. Anything more would be the commentary itself.
    func testNoCommentaryBeforeTheNotice() async throws {
        let a = try await AtlasTests.atlas()
        Commentary.shared.close()
        var sources = [WordplayWords.source, StudyNotes.source, Customs.source, OldDictionary.source, OldDictionary.credit]
        // The verse itself, where a page has it, is Scripture and not kept back.
        func closed(_ page: some View, _ title: String, _ under: String, _ line: String, _ button: String, verse: Int, _ of: String) async throws {
            _ = try await show(page, .deep)
            let on = try await settled().filter { !sources.contains($0) && $0 != a.bsb[verse] }
            XCTAssertEqual(on, [title, under, line, button, "Back"], of)
        }
        var seen: Set<String> = []
        for p in try Self.pages() where p.depth == .deep {
            let note = try XCTUnwrap(VerseNotes.note(p.id))
            guard note.isCommentary else { continue }
            seen.insert(p.id)
            let words: [String]
            switch p.id {
            case "layers": words = [LayerIndex.line, LayerIndex.button]
            case "wordplay":
                let data = await WordplayNote.data.get(a), c = WordplayWords.closed(try XCTUnwrap(data?.plays[p.verse]))
                words = [c.line, c.button]
            case "hard-verses": words = ["closed\t", "button\t"].map { k in p.lines.first { $0.hasPrefix(k) }.map { String($0.dropFirst(k.count)) } ?? "" }
            default: words = try XCTUnwrap(p.closed)
            }
            try await closed(note.page(p.verse), note.title, a.label(p.verse), words[0], words[1], verse: p.verse, "\(p.id) \(p.verse)")
        }
        // The notes of Deep, each on two of its verses.
        struct Deep: Decodable { struct Page: Decodable { let id: String, verse: Int }; let pages: [Page] }
        let deep = try Self.read("deep-fixtures", Deep.self).pages
        let plans: [(any VerseNote, (Int, Atlas) async throws -> DeepPlan)] = [
            (FiguresNote(), { try await FiguresNote.plan($0, $1) }), (StructureNote(), { try await StructureNote.plan($0, $1) }),
            (PatternsNote(), { try await PatternsNote.plan($0, $1) }), (SeenNote(), { try await SeenNote.plan($0, $1) }),
        ]
        for (note, plan) in plans {
            for v in deep.filter({ $0.id == note.id }).map(\.verse).prefix(2) {
                seen.insert(note.id)
                let p = try await plan(v, a), c = try XCTUnwrap(p.closed)
                sources.append(c.source)
                try await closed(note.page(v), note.title, a.label(v), c.line, c.button, verse: v, "\(note.id) \(v)")
            }
        }
        // A page of commentary that is added needs a page to be tried on here.
        XCTAssertEqual(seen, Set(VerseNotes.all.filter(\.isCommentary).map(\.id)))

        try await closed(LayersPage(verse: 1), "Layers of meaning", a.label(1), LayerIndex.line, LayerIndex.button, verse: 1, "the layers of another verse")
        let easton = try OldDictionary.index.get().books[0]
        _ = try await show(DictionaryEntryPage(book: easton, slug: "quails", name: "Quails"), .deep)
        let entry = try await settled().filter { !sources.contains($0) }
        XCTAssertEqual(entry, ["Quails", "\(easton.title), \(easton.year)", easton.from, "Also in Smith's Bible Dictionary, Quails", "Read on in, Easton's Bible Dictionary", "Show the entry", "Back"])
        // On the walk the verse itself is there too: it is Scripture.
        let data = await WordplayNote.data.get(a), walk = try XCTUnwrap(data), first = walk.walk[0], c = WordplayWords.closed(try XCTUnwrap(walk.stops[first]))
        _ = try await show(WordplayWalkPage(from: 0), .deep)
        let on = try await settled()
        XCTAssertEqual(on, ["Wordplay walk", a.label(first), "1 of \(walk.walk.count)", "\(a.label(first)), \(a.bsb[first])", "The Hebrew of \(a.label(first)), word by word", c.line, WordplayWords.source, c.button, "Back"])
    }

    /// The dates of a book are scholars' views: its line keeps them back, and a tap asks for the notice.
    func testTheDatesWaitForTheNotice() async throws {
        let a = try await AtlasTests.atlas(), place = Place(book: 0, chapter: 1)
        await PageNotes.shared.load(a)
        let when = try XCTUnwrap(Eras.kept.flatMap { ChapterWhen(place, $0, a) })
        XCTAssertNotEqual(when.line(open: false), when.line(open: true))
        Commentary.shared.close()
        _ = try await show(WhenRow(place: place))
        _ = try await find(when.line(open: false))
        XCTAssertFalse(isThere(when.line(open: true)))
        try await press(when.line(open: false))
        _ = try await find(NoticeWords.title[0])
        XCTAssertFalse(isThere(ChapterWhen.framing))
        Commentary.shared.finish()
        _ = try await show(WhenRow(place: place))
        try await press(when.line(open: true))
        _ = try await find(ChapterWhen.framing)
    }
}
