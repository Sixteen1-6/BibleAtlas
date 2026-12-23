// Word choice: at Deep, what stands out in the forms of a verse's words, its linking
// words, its verbs and its rare words; and for a chapter, how its thoughts are joined.
// The forms are the text's own. What a form conveys is said only in a grammarian's or
// a Christian writer's own words, after the notice. As
// web/src/ui/extras/grammar/model.ts and Panel.tsx.

import SwiftUI

struct GrammarNote: ChapterNote {
    let id = "grammar", title = "Word choice"
    let depth = Depth.deep
    let group = NoteGroup.words

    nonisolated static let source = "Forms from STEPBible’s tagged Hebrew, Aramaic and Greek texts, with STEPBible’s expansion of each grammar tag, CC BY 4.0. Paragraphs from the Berean Standard Bible."
    static let index = PieceData { _ in try JSONDecoder().decode(GrammarIndex.self, from: DeepPacks.grammar.file("grammar.json")) }
    static let books = DeepFiles<GrammarBook>(DeepPacks.grammar)
    static let codes = DeepFiles<GrammarCodes>(DeepPacks.grammar, most: 2)

    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? {
        guard depth >= .deep else { return nil }
        return await Self.index.get(atlas)?.line(v)
    }

    func page(_ v: Int) -> AnyView { AnyView(DeepPage(verse: v, title: title) { try await Self.plan(v, $0) }) }

    func line(_ p: Place, depth: Depth, in atlas: Atlas) async -> String? {
        guard depth >= .deep, let i = await Self.index.get(atlas) else { return nil }
        return Self.line(p, i, atlas)
    }

    nonisolated static func line(_ p: Place, _ i: GrammarIndex, _ a: Atlas) -> String? {
        i.outlined(Int(a.bookChapterStart[p.book]) + p.chapter - 1) ? "Word choice: how this chapter’s thoughts are joined" : nil
    }

    func page(_ p: Place) -> AnyView { AnyView(DeepPage(chapter: p, title: title) { try await Self.plan(p, $0) }) }

    static func plan(_ v: Int, _ a: Atlas) async throws -> DeepPlan {
        let b = Int(a.verseBook[v])
        guard let index = await index.get(a) else { throw AtlasError("The forms could not be read") }
        let book = try await books.get("grammar/\(a.books[b].osis).json"), codes = try await codes.get("grammar/codes-\(a.isOld(v) ? "h" : "g").json")
        let text = try await a.deepText(around: v)
        return try await Task.detached(priority: .userInitiated) {
            let who = book.notes?["\(v)"] == nil ? nil : try WriterShelf.shared.index()
            return GrammarPlan(verse: v, index: index, book: book, codes: codes.codes, a: a, text: text) { who?.writer($0, book: b) }.plan
        }.value
    }

    static func plan(_ p: Place, _ a: Atlas) async throws -> DeepPlan {
        guard let index = await index.get(a) else { throw AtlasError("The forms could not be read") }
        let book = try await books.get("grammar/\(a.books[p.book].osis).json"), text = try await a.deepText(around: a.verses(in: p).lowerBound)
        return outline(p, index, book, a, text)
    }
}

// MARK: Data

struct GrammarIndex: Decodable, Sendable {
    struct Work: Decodable, Sendable { let id: String, writer: String, about: String, title: String, written: String, site: String, shelf: String }
    struct Say: Decodable, Sendable { let work: String, quote: String, page: String, url: String, read: String }
    struct Term: Decodable, Sendable { let id: String, name: String, fact: String, plain: String?, care: String?, says: [Say]? }
    struct Link: Decodable, Sendable { let id: String, name: String, plain: String }

    let works: [Work], terms: [Term], links: [Link]
    private let lines: [String], at: String, chapters: String

    private static let alphabet: [UInt8: Int] = Dictionary(uniqueKeysWithValues:
        "!#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[]^_`abcdefghijklmnopqrstuvwxyz{|}~".utf8.enumerated().map { ($1, $0) })

    private static func byte(_ s: String, _ i: Int) -> UInt8? {
        let u = s.utf8
        return i >= 0 && i < u.count ? u[u.index(u.startIndex, offsetBy: i)] : nil
    }

    func line(_ v: Int) -> String? {
        guard let i = Self.byte(at, v).flatMap({ Self.alphabet[$0] }), i > 0, i < lines.count, !lines[i].isEmpty else { return nil }
        return "Word choice: \(lines[i])"
    }

    /// Whether the chapter, counted through the whole Bible, has an outline.
    func outlined(_ chapter: Int) -> Bool { Self.byte(chapters, chapter) == UInt8(ascii: "1") }
}

/// A word's place: its verse, and where it stands among the verse's words.
struct GrammarAt: Decodable, Sendable {
    let verse: Int, word: Int
    init(verse: Int, word: Int) { self.verse = verse; self.word = word }
    init(from d: Decoder) throws {
        var c = try d.unkeyedContainer()
        verse = try c.decode(Int.self)
        word = try c.decode(Int.self)
    }
}

struct GrammarBook: Decodable, Sendable {
    enum Point: Decodable, Sendable {
        /// A verb and its forms, or a construction and its words.
        case verb(Int, [Int]), made(Int, [Int])
        /// A linking word, and the verses it looks back to.
        case link(Int, Int, back: ClosedRange<Int>?)
        /// A word used once or twice, and its other verse.
        case rare(Int, uses: Int, other: Int?)
        case chain(Int), list(Int)

        init(from d: Decoder) throws {
            var c = try d.unkeyedContainer()
            let kind = try c.decode(String.self), first = try c.decode(Int.self)
            switch kind {
            case "v": self = .verb(first, try c.decode([Int].self))
            case "x": self = .made(first, try c.decode([Int].self))
            case "j":
                let link = try c.decode(Int.self)
                let from = try c.isAtEnd ? nil : c.decode(Int.self), to = try c.isAtEnd ? nil : c.decode(Int.self)
                self = .link(first, link, back: from.flatMap { f in to.flatMap { $0 >= f ? f...$0 : nil } })
            case "r": self = .rare(first, uses: try c.decode(Int.self), other: try c.isAtEnd ? nil : c.decode(Int.self))
            case "c": self = .chain(first)
            case "l": self = .list(first)
            default: throw AtlasError("A point of a kind this app does not know: \(kind)")
            }
        }
    }

    struct Chain: Decodable, Sendable {
        let term: Int, words: [GrammarAt]
        init(from d: Decoder) throws {
            var c = try d.unkeyedContainer()
            term = try c.decode(Int.self)
            words = try c.decode([GrammarAt].self)
        }
    }

    /// A Christian writer's own sentence on the verse's words.
    struct Note: Decodable, Sendable {
        let work: Int
        /// Where the word stands, or -1.
        let word: Int
        let terms: [Int], words: String, link: Int?
        init(from d: Decoder) throws {
            var c = try d.unkeyedContainer()
            work = try c.decode(Int.self)
            word = try c.decode(Int.self)
            terms = try c.decode([Int].self)
            words = try c.decode(String.self)
            link = try c.isAtEnd ? nil : c.decode(Int.self)
        }
    }

    let v: [String: [Point]]
    let notes: [String: [Note]]?
    let chains: [Chain], lists: [[GrammarAt]], starts: [Int]
}

/// STEPBible's expansion of each verb tag: the form in words, what it means, an example.
struct GrammarCodes: Decodable, Sendable { let codes: [String: [String]] }

// MARK: The page

struct GrammarPlan {
    let verse: Int, index: GrammarIndex, book: GrammarBook, codes: [String: [String]], a: Atlas, text: DeepText
    /// Who wrote a work's notes on this book, where the work has several writers.
    let by: (Int) -> String?

    private var old: Bool { a.isOld(verse) }
    private var bible: String { old ? "Old Testament" : "New Testament" }

    private static let ending = DeepSay.regex("[.,;·:!?׃]+$"), stop = DeepSay.regex("[.,;:!?]+$"), space = DeepSay.regex("\\s+")

    /// The word-by-word English without its marks: "certainly <to die>" is "certainly to die".
    static func english(_ s: String) -> String {
        let plain = DeepSay.swap(s.filter { !"<>[]".contains($0) }, space, " ").trimmingCharacters(in: .whitespaces)
        return DeepSay.swap(plain, stop, "").trimmingCharacters(in: .whitespaces)
    }

    private func word(_ at: GrammarAt) -> DeepWord? {
        let words = text(at.verse)
        guard words.indices.contains(at.word) else { return nil }
        let w = words[at.word]
        return DeepWord(text: DeepSay.swap(w.text, Self.ending, ""), english: Self.english(w.english), root: w.root)
    }
    private func here(_ i: Int) -> DeepWord? { word(GrammarAt(verse: verse, word: i)) }

    private func names(_ ids: [Int]) -> String { ids.compactMap { index.terms.indices.contains($0) ? index.terms[$0].name : nil }.joined(separator: " · ") }

    var plan: DeepPlan {
        let points = book.v["\(verse)"] ?? [], notes = book.notes?["\(verse)"] ?? []
        guard !points.isEmpty else { return DeepPlan(blocks: [], source: GrammarNote.source) }
        let verbs = points.compactMap { p -> (word: Int, terms: [Int])? in if case .verb(let w, let t) = p { (w, t) } else { nil } }
        let made = points.compactMap { p -> (term: Int, words: [Int])? in if case .made(let t, let w) = p { (t, w) } else { nil } }
        let links = points.compactMap { p -> (word: Int, link: Int, back: ClosedRange<Int>?)? in if case .link(let w, let l, let b) = p { (w, l, b) } else { nil } }
        let rare = points.compactMap { p -> (word: Int, uses: Int, other: Int?)? in if case .rare(let w, let u, let o) = p { (w, u, o) } else { nil } }
        let chains = points.compactMap { p in if case .chain(let i) = p { book.chains[i] } else { nil } }
        let lists = points.compactMap { p in if case .list(let i) = p { book.lists[i] } else { nil } }

        // Every term the verse shows, in the order the reader meets them.
        var shown: [Int] = []
        func show(_ i: Int?) { if let i, index.terms.indices.contains(i), !shown.contains(i) { shown.append(i) } }
        let listTerm = index.terms.firstIndex { $0.id == "list" }
        made.forEach { show($0.term) }
        chains.forEach { show($0.term) }
        if !lists.isEmpty { show(listTerm) }
        verbs.forEach { $0.terms.forEach(show) }
        if !rare.isEmpty { show(index.terms.firstIndex { $0.id == "rare" }) }

        var out: [DeepBlock] = [
            .say("What the forms of this verse’s own words show. Each point sits on a word; tap the word for its meaning.", .lead),
            .passage(verse, verse, note: nil),
        ]
        if made.count + chains.count + lists.count > 0 { out.append(.say("What stands out", .title)) }
        for m in made {
            out.append(.card([.say(index.terms[m.term].name, .name), .words(m.words.compactMap(here), old: old), .say(index.terms[m.term].fact)]))
        }
        for c in chains {
            var name: [DeepRun] = [.strong("\(index.terms[c.term].name): \(c.words.count)")]
            if let first = c.words.first?.verse, let last = c.words.last?.verse, first != last { name.append(.quiet("across \(a.deepName(first, last))")) }
            out.append(.card([.line(name, .name), .words(c.words.compactMap(word), old: old), .say(index.terms[c.term].fact)]))
        }
        for l in lists {
            out.append(.card([.say("A list of \(l.count)", .name), .words(l.compactMap(word), old: old), .say("\(listTerm.map { index.terms[$0].fact } ?? "") Tap a word for its meaning.")]))
        }

        if !links.isEmpty { out.append(.say("Linking words", .title)) }
        for l in links where index.links.indices.contains(l.link) {
            guard let w = here(l.word) else { continue }
            let link = index.links[l.link]
            var said: [DeepBlock] = [.line([.strong("\(link.name)."), .words(" \(link.plain)")], .body)]
            if let b = l.back {
                let what = book.starts.contains(verse) ? "paragraph before it" : b.count == 1 ? "verse before it in this paragraph" : "verses before it in this paragraph"
                said.append(.line([.words("It opens this verse, so it looks back to "), .verse(b.lowerBound, a.deepName(b.lowerBound, b.upperBound)), .words(", the \(what)."), .unsure("how far back is a judgment")], .body))
            }
            out.append(.beside(w, old: old, said))
        }
        if links.contains(where: { $0.back != nil }) {
            out.append(.aside("The paragraphs are the Berean Standard Bible’s. How far back a linking word reaches is for the reader to weigh."))
        }

        if !verbs.isEmpty { out.append(.say(verbs.count == 1 ? "The verb" : "The verbs", .title)) }
        for v in verbs {
            guard let w = here(v.word) else { continue }
            let code = Self.code(text(verse)[v.word].grammar)
            var tag: [DeepRun] = [.quiet(code)]
            if let step = codes[code], let form = step.first { tag.append(.words(" \(form)\(step.count > 1 && !step[1].isEmpty ? ": “\(step[1])”" : "")")) }
            out.append(.beside(w, old: old, [.say(names(v.terms), .name), .line(tag, .credit)]))
        }
        if !verbs.isEmpty {
            out.append(.line([.words("Under each verb: its tag, then "), .work("STEPBible’s expansion of each grammar tag", shelf: "step-morph"), .words(", word for word.")], .credit))
        }

        if !rare.isEmpty { out.append(.say(rare.count == 1 ? "A rare word" : "Rare words", .title)) }
        for r in rare {
            guard let w = here(r.word) else { continue }
            var runs: [DeepRun] = [.words(r.uses == 1 ? "Used only here in the \(bible)." : "Used only twice in the \(bible).")]
            if let o = r.other { runs += [.words(" The other place is "), .verse(o, a.deepName(o)), .words(".")] }
            out.append(.beside(w, old: old, [.line(runs, .body)]))
        }

        if !shown.isEmpty { out.append(.say("What these forms are", .title)) }
        for i in shown { out.append(.card([.say(index.terms[i].name, .name), .say(index.terms[i].fact.replacingOccurrences(of: "{where}", with: bible))])) }

        let said = shown.filter { index.terms[$0].plain?.isEmpty == false && index.terms[$0].says?.isEmpty == false }
        if said.count + notes.count > 0 { out += conveyed(notes, said) }
        return DeepPlan(blocks: out, source: GrammarNote.source)
    }

    /// People's words about the words, after the notice.
    private func conveyed(_ notes: [GrammarBook.Note], _ said: [Int]) -> [DeepBlock] {
        var words: [DeepBlock] = []
        if !notes.isEmpty { words.append(.say("On this verse", .small)) }
        words += notes.compactMap(note)
        if !notes.isEmpty, !said.isEmpty { words.append(.say("On these forms in general", .small)) }
        words += said.compactMap { says(index.terms[$0]) }
        let line = notes.isEmpty ? "A grammarian’s own sentences on these forms, each with the page it was read on."
            : said.isEmpty ? "A Christian writer’s own words on this verse’s wording, from his note on the passage."
            : "A Christian writer’s own words on this verse’s wording, and a grammarian’s on what such forms convey."
        return [
            .say(notes.isEmpty ? "What these forms convey" : "What these words and forms convey", .title),
            .notice(line: line, button: notes.isEmpty ? "Show the grammarian’s words" : "Show their words", words),
        ]
    }

    private func note(_ n: GrammarBook.Note) -> DeepBlock? {
        guard WriterWork.all.indices.contains(n.work) else { return nil }
        let work = WriterWork.all[n.work], who = by(n.work)
        var head = names(n.terms)
        if let l = n.link, index.links.indices.contains(l) { head = "Linking word: \(index.links[l].name.lowercased())" }
        if head.isEmpty { head = "Why this word" }
        let from = who != nil || n.work != WriterWork.finished ? "From \(who ?? work.short)’s note on this passage." : "From the note of \(work.short) on this passage."
        let name: [DeepBlock] = [.say(head, .name)]
        return .card((n.word >= 0 ? here(n.word).map { [.beside($0, old: old, name)] } ?? name : name) + [
            .say("“\(n.words)”", .quote),
            .line([.words("\(from) \(work.book). "), .writer("Read the whole note", work: n.work), .words(" · "), .work("Where it was read", shelf: work.shelf)], .credit),
        ])
    }

    /// What a form conveys, in a grammarian's own words, each with its page.
    private func says(_ t: GrammarIndex.Term) -> DeepBlock? {
        let says = t.says ?? [], works = index.works.filter { w in says.contains { $0.work == w.id } }
        guard let plain = t.plain, !works.isEmpty else { return nil }
        var out: [DeepBlock] = [.say(t.name, .name), .say(plain)]
        for w in works {
            let mine = says.filter { $0.work == w.id }
            var days: [String] = []
            for s in mine where !days.contains(s.read) { days.append(s.read) }
            out += mine.map { .line([.words("“\($0.quote)” "), .page("page \($0.page)", url: $0.url)], .quote) }
            out.append(.line([.words("\(w.writer), \(w.about): "), .work(w.title, shelf: w.shelf), .words(" (\(w.written)). Read at \(w.site) on \(days.map(Self.day).joined(separator: " and ")).")], .credit))
        }
        if let care = t.care, !care.isEmpty { out.append(.say(care)) }
        return .card(out)
    }

    /// The tag STEPBible expands: a Greek word's whole tag, or a Hebrew or Aramaic
    /// word's verb part with its language letter ("HVqw3ms").
    static func code(_ tag: String) -> String {
        guard let l = tag.first, l == "H" || l == "A", !tag.hasPrefix("A-"), !tag.hasPrefix("ADV") else { return tag }
        return tag.dropFirst().split(separator: "/", omittingEmptySubsequences: false).first { $0.first == "V" }.map { "\(l)\($0)" } ?? tag
    }

    /// "3 Sept 2026" from "2026-09-03".
    static func day(_ iso: String) -> String {
        let p = iso.split(separator: "-").compactMap { Int($0) }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "June", "July", "Aug", "Sept", "Oct", "Nov", "Dec"]
        guard p.count == 3, months.indices.contains(p[1] - 1), p[2] > 0 else { return iso }
        return "\(p[2]) \(months[p[1] - 1]) \(p[0])"
    }
}

// MARK: A chapter's outline

extension GrammarNote {
    /// Paragraph by paragraph, the verses with a linking word, a chain or a list.
    nonisolated static func outline(_ p: Place, _ index: GrammarIndex, _ book: GrammarBook, _ a: Atlas, _ text: DeepText) -> DeepPlan {
        let range = a.verses(in: p), starts = Set(book.starts)
        var paras: [(from: Int, to: Int, rungs: [DeepRung])] = [], used = Set<Int>()
        for v in range {
            if v == range.lowerBound || starts.contains(v) { paras.append((v, v, [])) }
            paras[paras.count - 1].to = v
            let words = text(v)
            var marks: [DeepRun] = []
            for point in book.v["\(v)"] ?? [] {
                switch point {
                case .link(let w, let l, _):
                    used.insert(l)
                    if index.links.indices.contains(l), words.indices.contains(w), !words[w].otherEditionsOnly { marks.append(.strong(index.links[l].name)) }
                case .chain(let i):
                    let c = book.chains[i]
                    guard c.words.first?.verse == v else { continue }
                    let name = index.terms[c.term].name, plain = name.hasPrefix("A ") ? String(name.dropFirst(2)) : name
                    marks.append(.words("\(plain.prefix(1).uppercased())\(plain.dropFirst()) (\(c.words.count))"))
                case .list(let i): marks.append(.words("List of \(book.lists[i].count)"))
                default: break
                }
            }
            guard !marks.isEmpty else { continue }
            let runs = marks.enumerated().flatMap { i, m in i > 0 ? [.words(" · "), m] : [m] }
            paras[paras.count - 1].rungs.append(DeepRung(number: (v, "\(a.number(of: v))"), runs: runs + [.quiet(opening(a.bsb[v]))]))
        }
        paras.removeAll { $0.rungs.isEmpty }
        guard !paras.isEmpty else { return DeepPlan(blocks: [], source: source) }
        var out: [DeepBlock] = [.say("How this chapter’s thoughts are joined: its linking words, chains and lists, paragraph by paragraph. Tap a verse to read it.", .lead)]
        for q in paras { out += [.say(a.deepName(q.from, q.to), .small), .ladder(q.rungs, lights: "")] }
        out.append(.say("What the linking words do", .title))
        for (i, l) in index.links.enumerated() where used.contains(i) { out.append(.card([.say(l.name, .name), .say(l.plain)])) }
        return DeepPlan(blocks: out, source: source)
    }

    /// The first words of a verse.
    private nonisolated static func opening(_ s: String) -> String {
        guard DeepSay.length(s) > 46 else { return s }
        let cut = DeepSay.slice(s, 0, 46), last = (cut as NSString).range(of: " ", options: .backwards).location
        return "\(DeepSay.slice(cut, 0, max(last == NSNotFound ? -1 : last, 20)))…"
    }
}
