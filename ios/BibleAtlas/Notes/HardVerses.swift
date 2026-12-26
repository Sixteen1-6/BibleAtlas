// "Often asked", the questions people most often ask about a verse, each with a
// plain answer; and "Hard passages", links to other websites on the questions
// whose own answers here still wait for a person's review. As
// web/src/ui/extras/hard-verses and hard-passages have them; held to them by LayersTests.

import Foundation
import SwiftUI

struct OftenAskedNote: VerseNote {
    let id = "hard-verses"
    let title = "Often asked"
    let depth = Depth.study
    let group = NoteGroup.writers
    let isCommentary = true

    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? {
        guard depth >= self.depth else { return nil }
        return await HardVerses.kept()?.askedLine(v)
    }

    func page(_ v: Int) -> AnyView { AnyView(OftenAskedPage(verse: v)) }
}

/// Its passages are Scripture and always show; only the answers wait for the notice.
struct HardPassagesNote: VerseNote {
    let id = "hard-passages"
    let title = "Hard passages"
    let depth = Depth.deep
    let group = NoteGroup.writers

    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? {
        guard depth >= self.depth else { return nil }
        return await HardVerses.kept()?.hardLine(v)
    }

    func page(_ v: Int) -> AnyView { AnyView(HardPassagesPage(verse: v)) }
}

/// extras/hard-verses.json: the questions, and the pointers to other websites.
struct HardVerses: Sendable {
    struct Page: Decodable, Sendable { let site: String, title: String, url: String }
    struct Pointer: Decodable, Sendable { let v: Int, end: Int, also: [[Int]], links: [Page] }
    struct Question: Decodable, Sendable { let q: String }
    private struct File: Decodable {
        let questions: [Question], lines: [[Int]]
        let pointers: [Pointer]?, pointer_lines: [[Int]]?
    }

    private let questions: [Question]
    private let pointers: [Pointer]
    /// By verse: its questions, and its pointers.
    let asked: [Int: [Int]]
    let hard: [Int: [Int]]

    init(_ data: Data) throws {
        let f = try JSONDecoder().decode(File.self, from: data)
        func byVerse(_ rows: [[Int]], _ n: Int) -> [Int: [Int]] {
            rows.reduce(into: [:]) { if $1.count == 2, $1[1] < n { $0[$1[0], default: []].append($1[1]) } }
        }
        questions = f.questions
        pointers = f.pointers ?? []
        asked = byVerse(f.lines, questions.count)
        hard = byVerse(f.pointer_lines ?? [], pointers.count)
    }

    private static let file = ReadOnce { try HardVerses(Data(contentsOf: Atlas.folder.appendingPathComponent("extras/hard-verses.json"))) }
    static func kept() async -> HardVerses? { await Task.detached(priority: .userInitiated) { try? file.get() }.value }

    // MARK: Often asked

    func askedLine(_ v: Int) -> String? {
        guard let qs = asked[v] else { return nil }
        return "Often asked: \(questions[qs[0]].q)\(qs.count > 1 ? ", and \(qs.count - 1) more" : "")"
    }

    /// What stands there before the notice: a sentence, and its button.
    func askedClosed(_ v: Int) -> (line: String, button: String)? {
        guard let qs = asked[v] else { return nil }
        let more = qs.count - 1
        return ("People often ask: \(questions[qs[0]].q)\(more > 0 ? " And \(more) more \(more == 1 ? "question" : "questions")." : "")", more > 0 ? "Show the answers" : "Show the answer")
    }

    // MARK: Hard passages

    func hardLine(_ v: Int) -> String? {
        guard let ps = hard[v] else { return nil }
        var sites: [String] = []
        for l in ps.flatMap({ pointers[$0].links }) where !sites.contains(l.site) { sites.append(l.site) }
        return "A hard passage: answers on \(sites.count < 3 ? sites.joined(separator: " and ") : "\(sites[0]) and \(sites.count - 1) more")"
    }

    /// The passages of a verse's pointers, the reader's own first, each once; at most three show.
    func passages(_ v: Int) -> [NoteSpan] {
        var seen = Set<NoteSpan>()
        let all = (hard[v] ?? []).flatMap { spans(pointers[$0].v, pointers[$0].end, pointers[$0].also) }
        return ownFirst(all, v).filter { seen.insert($0).inserted }
    }

    /// The pages that answer them, each once.
    func pages(_ v: Int) -> [Page] {
        var seen = Set<String>()
        return (hard[v] ?? []).flatMap { pointers[$0].links }.filter { seen.insert($0.url).inserted }
    }
}

/// Passages side by side on the site, at most.
private let sideBySide = 3

private func spans(_ v: Int, _ end: Int, _ also: [[Int]]) -> [NoteSpan] { [NoteSpan(from: v, to: end)] + spans(also) }
private func spans(_ rows: [[Int]]) -> [NoteSpan] { rows.compactMap { $0.count == 2 ? NoteSpan(from: $0[0], to: $0[1]) : nil } }
private func ownFirst(_ all: [NoteSpan], _ v: Int) -> [NoteSpan] { all.filter { $0.contains(v) } + all.filter { !$0.contains(v) } }

/// One question with its answer (extras/hard-verses/cards.json).
struct AskedCard: Sendable {
    struct View: Sendable {
        let label: String, strength: String, text: String
        let refs: [NoteSpan]
    }
    let question: String, answer: String
    /// Only in a preview build of the data; the site marks it too.
    let isDraft: Bool
    let passages: [NoteSpan]
    let views: [View]
    let helps: [NoteSpan]
    let pages: [HardVerses.Page]
    let evidence: String?
    let source: String
    let correction: String

    static let source = "Answers written for this app from the Bible (BSB), with pages on other websites to read more."

    private struct File: Decodable {
        struct View: Decodable, Sendable { let label: String, strength: String, text: String, refs: [[Int]] }
        struct Card: Decodable, Sendable {
            let id: String, v: Int, end: Int, also: [[Int]], question: String, answer: String
            let views: [View], helps: [[Int]], read_more: [HardVerses.Page]
            let evidence: String, source: String, draft: Bool
        }
        let cards: [Card]
    }
    private static let file = ReadOnce { try JSONDecoder().decode(File.self, from: Data(contentsOf: Atlas.folder.appendingPathComponent("extras/hard-verses/cards.json"))).cards }

    /// The answers to these questions, for a reader who came from a verse.
    static func of(_ questions: [Int], on v: Int, _ atlas: Atlas) throws -> [AskedCard] {
        let all = try file.get()
        return questions.filter(all.indices.contains).map { k in
            let c = all[k], own = NoteSpan(from: c.v, to: c.end)
            return AskedCard(
                question: c.question, answer: NoteText.smart(c.answer), isDraft: c.draft,
                passages: Array(ownFirst(spans(c.v, c.end, c.also), v).prefix(sideBySide)),
                views: c.views.map { View(label: $0.label, strength: $0.strength, text: NoteText.smart($0.text), refs: spans($0.refs)) },
                helps: spans(c.helps), pages: c.read_more,
                evidence: c.evidence.isEmpty ? nil : NoteText.behind("Behind this answer", c.evidence), source: c.source,
                correction: NoteText.correction(
                    title: "Often asked: \(c.question)",
                    body: "Question: \(c.question) (\(c.id), \(atlas.label(own)))\n\n> \(c.answer)\n\nWhat should change, and why (a verse, a footnote or a source helps):\n"
                )
            )
        }
    }
}

/// Which card on the Sources shelf is about a website, as workFor in web/src/data/shelf.ts finds it.
enum ShelfWorks {
    private struct File: Decodable {
        struct Work: Decodable, Sendable { let id: String, cites: [String]? }
        let works: [Work]
    }
    private static let file = ReadOnce { try JSONDecoder().decode(File.self, from: NotePacks.opened(Atlas.folder.appendingPathComponent("writers/shelf"))).works }

    static func id(for name: String) -> String? {
        (try? file.get())?.first { $0.cites?.contains { Self.names(name, $0) } == true }?.id
    }

    /// The name has these words where a word starts.
    private static func names(_ name: String, _ part: String) -> Bool {
        var from = name.startIndex
        while let r = name.range(of: part, range: from..<name.endIndex) {
            if r.lowerBound == name.startIndex { return true }
            let before = name[name.index(before: r.lowerBound)]
            if !before.isLetter, !before.isNumber { return true }
            from = name.index(after: r.lowerBound)
        }
        return false
    }
}

// MARK: The pages

struct OftenAskedPage: View {
    let verse: Int
    @Environment(AppModel.self) private var app
    @State private var closed: (line: String, button: String)?
    @State private var cards: [AskedCard] = []
    @State private var failed = false
    @State private var tries = 0

    var body: some View {
        NotePage(verse: verse, title: "Often asked", source: Commentary.shared.isOpen ? AskedCard.source : nil) {
            if let closed {
                AfterNotice(line: closed.line, button: closed.button) {
                    ForEach(cards.indices, id: \.self) { i in
                        if i > 0 { Color("Hairline").frame(height: 1).padding(.vertical, 8) }
                        AskedView(card: cards[i])
                    }
                }
            } else if failed {
                Text("The answers could not be loaded just now.").foregroundStyle(Color("Muted"))
                Button { tries += 1 } label: { Text("Try again").frame(maxWidth: .infinity) }.buttonStyle(BigKey(main: true))
            }
        }
        .opensSources()
        .task(id: tries) {
            let v = verse, atlas = app.atlas, all = await HardVerses.kept()
            let got = await Task.detached(priority: .userInitiated) { try? AskedCard.of(all?.asked[v] ?? [], on: v, atlas) }.value
            cards = got ?? []
            failed = cards.isEmpty
            closed = failed ? nil : all?.askedClosed(v)
        }
    }
}

private struct AskedView: View {
    @PageDepth private var depth
    let card: AskedCard
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(card.question + (card.isDraft ? " (draft)" : "")).font(.title2.weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink"))
                .accessibilityAddTraits(.isHeader)
            Text(card.answer).scripture(scale: 0.95).foregroundStyle(Color("Ink"))
            ForEach(card.passages, id: \.self) { PassageWords(span: $0, original: true) }
            if depth >= .study {
                if !card.views.isEmpty {
                    head("How Christians explain it")
                    ForEach(card.views.indices, id: \.self) { view(card.views[$0]) }
                }
                if !card.helps.isEmpty {
                    head("Passages that help")
                    PassageKeys(spans: card.helps, in: card.question)
                }
                if !card.pages.isEmpty {
                    head("Read more")
                    PageLinks(pages: card.pages)
                }
            }
            if depth >= .deep {
                VStack(alignment: .leading, spacing: 8) {
                    if let e = card.evidence { Text(e) }
                    Text(card.source)
                    if let url = URL(string: card.correction) {
                        SwiftUI.Link(destination: url) { Text("Suggest a correction").fontWeight(.medium).foregroundStyle(Color("LinkBlue")).frame(minHeight: 44).contentShape(Rectangle()) }
                    }
                }
                .font(.subheadline).foregroundStyle(Color("Muted"))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func head(_ s: String) -> some View {
        Text(s).font(.headline).foregroundStyle(Color("Ink")).accessibilityAddTraits(.isHeader).padding(.top, 8)
    }

    private func view(_ v: AskedCard.View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(v.label).font(.body.weight(.semibold)).foregroundStyle(Color("Ink"))
                Text(v.strength).font(.subheadline).foregroundStyle(Color("Muted"))
            }
            .accessibilityElement(children: .combine)
            Text(v.text).scripture(scale: 0.9).foregroundStyle(Color("Ink"))
            if !v.refs.isEmpty { PassageKeys(spans: v.refs, in: v.text) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
    }
}

struct HardPassagesPage: View {
    let verse: Int
    @Environment(AppModel.self) private var app
    @State private var passages: [NoteSpan] = []
    @State private var pages: [HardVerses.Page] = []

    static let source = "The passages are from the Berean Standard Bible."
    static let heading = "Answers on other websites"
    static let about = "Each website answers from its own point of view. Nothing from them is copied here."
    static let button = "Show the answers"
    static func lead(many: Bool) -> String {
        "People often find \(many ? "these passages" : "this passage") hard to understand. Below \(many ? "them" : "it") are pages on other websites that answer the questions \(many ? "they raise" : "it raises")."
    }
    static func closed(many: Bool) -> String { "Other websites answer the questions \(many ? "these passages raise" : "this passage raises")." }

    var body: some View {
        let many = passages.count > 1
        NotePage(verse: verse, title: "Hard passages", source: Self.source) {
            if !passages.isEmpty {
                Text(Self.lead(many: many)).scripture(scale: 0.95).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true)
                ForEach(passages.prefix(sideBySide), id: \.self) { PassageWords(span: $0, original: true, most: 80) }
                AfterNotice(line: Self.closed(many: many), button: Self.button) {
                    Text(Self.heading).font(.headline).foregroundStyle(Color("Ink")).accessibilityAddTraits(.isHeader).padding(.top, 8)
                    PageLinks(pages: pages)
                    Text(Self.about).font(.footnote).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .opensSources()
        .task {
            guard let all = await HardVerses.kept() else { return }
            pages = all.pages(verse)
            passages = all.passages(verse)
        }
    }
}

/// Pages on other websites, each with its site, and what that site is.
private struct PageLinks: View {
    let pages: [HardVerses.Page]
    @State private var works: [String: String] = [:]
    @Environment(\.openURL) private var open

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(pages.indices, id: \.self) { i in
                let p = pages[i]
                HStack(spacing: 4) {
                    if let url = URL(string: p.url) {
                        SwiftUI.Link(destination: url) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.title).font(.body.weight(.medium)).foregroundStyle(Color("LinkBlue"))
                                Text(p.site).font(.footnote).foregroundStyle(Color("Muted"))
                            }
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                    }
                    if let id = works[p.site], let about = URL(string: "atlasshelf:\(id)") {
                        Button { open(about) } label: { Image(systemName: "info.circle").font(.title3).foregroundStyle(Color("Muted")).frame(width: 44, height: 44).contentShape(Rectangle()) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("About this source: \(p.site)")
                    }
                }
                .padding(.vertical, 8)
                .overlay(alignment: .top) { if i > 0 { Color("Hairline").frame(height: 1) } }
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
        .task {
            let sites = Set(pages.map(\.site))
            works = await Task.detached(priority: .userInitiated) { sites.reduce(into: [:]) { $0[$1] = ShelfWorks.id(for: $1) } }.value
        }
    }
}
