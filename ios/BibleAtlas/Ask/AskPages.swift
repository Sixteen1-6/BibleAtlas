// The pages of Ask the Bible: a question's answer in the Bible's own words, the
// verses of a subject, and every verse of either under its book. They open over
// search, and over a verse's More, with the way back by the thumb.

import SwiftUI

enum AskStep: Hashable {
    case asked(Asked)
    /// Every verse of an answer, and what they are of.
    case verses([NoteSpan], count: Int, of: String)
}

struct AskStepPage: View {
    let step: AskStep

    var body: some View {
        switch step {
        case .asked(let asked): AskAnswerPage(asked: asked)
        case .verses(let spans, let count, let name): AskVersesPage(spans: spans, count: count, name: name)
        }
    }
}

/// The frame of every page here, as NotePage has it, for what is asked rather than for a verse.
private struct AskFrame<Content: View>: View {
    let title: String
    let at: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    // What a reader typed can be a few sentences long.
                    Text(title).font((title.count > 90 ? Font.title3 : .title).weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink"))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(at).font(.subheadline).foregroundStyle(Color("Muted"))
                }
                content()
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .keepsPlace()
        .background(Color("Page"))
        .safeAreaInset(edge: .bottom, spacing: 0) { BackBar() }
        .toolbar(.hidden, for: .navigationBar)
    }
}

// MARK: An answer

struct AskAnswerPage: View {
    let asked: Asked
    @Environment(AppModel.self) private var app
    @State private var title: String?
    @State private var read: Read?
    @State private var failed = false

    /// What was read for it. The level then says how much of it shows.
    private enum Read {
        case question(AskQuestion, parts: [AskPart], all: [NoteSpan], typed: Bool)
        case gathered(Gathered)
        case topic(String, Int, AskTopic)
    }

    private var isLive: Bool { if case .live = asked { true } else { false } }
    private var name: String { if case .live(let text) = asked { text } else { title ?? "" } }

    var body: some View {
        AskFrame(title: name, at: "Ask the Bible") {
            if let prepared = page?.prepared { LeadPiece(prepared) }
            AskListenNote()
            if let page {
                ForEach(page.blocks.indices, id: \.self) { block(page.blocks[$0]) }
            } else if failed {
                LeadPiece(AskPage.failed)
            } else if isLive {
                LeadPiece(AskPage.looking).foregroundStyle(Color("Muted"))
            }
        }
        .task(id: asked) { if read == nil { await find() } }
    }

    private var page: AskPage? {
        switch read {
        case .question(let q, let parts, let all, let typed): .question(q, parts: parts, all: all, typed: typed, depth: app.depth, in: app.atlas)
        case .gathered(let g): .gathered(g, depth: app.depth, in: app.atlas)
        case .topic(let title, let count, let t): .topic(title, count: count, t, depth: app.depth)
        case nil: nil
        }
    }

    private func find() async {
        let got = await Self.read(asked, in: app.atlas)
        guard !Task.isCancelled else { return }
        title = got.title
        read = got.read
        failed = got.read == nil
        if isLive { AccessibilityNotification.Announcement(failed ? AskPage.failed : "The verses are here").post() }
    }

    @concurrent private static func read(_ asked: Asked, in a: Atlas) async -> (title: String?, read: Read?) {
        guard let titles = await AskBook.titles(), let answers = await AskBook.answers() else { return (nil, nil) }
        func question(_ i: Int, typed: Bool) -> Read? {
            guard let x = try? answers.answer(i) else { return nil }
            return .question(titles.questions[i], parts: x.parts, all: x.all, typed: typed)
        }
        switch asked {
        case .question(let i): return (titles.questions[i].title, question(i, typed: false))
        case .topic(let i): return (titles.topics[i].title, answers.topic(i).map { .topic(titles.topics[i].title, titles.topics[i].count, $0) })
        case .live(let text):
            switch await AskBook.find(text, in: a) {
            case .question(let i): return (nil, question(i, typed: AskWords.words(text) != AskWords.words(titles.questions[i].title)))
            case .gathered(let g): return (nil, .gathered(g))
            case nil: return (nil, nil)
            }
        // Search shows these verses itself.
        case .care: return (AskPage.help, nil)
        }
    }

    @ViewBuilder private func block(_ b: AskPage.Block) -> some View {
        switch b {
        case .lead(let s): LeadPiece(s)
        case .part(let p): AskPartCard(part: p)
        case .found(let v, let pieces): AskPassage(span: NoteSpan(from: v, to: v), pieces: pieces)
        case .passage(let s): PassageWords(span: s, original: true, most: s.count)
        case .all(let spans, let count):
            NavigationLink(value: VerseStep.ask(.verses(spans, count: count, of: name))) { NoteLinkRow(name: "See all \(count.formatted(AskIndex.commas)) verses") }
                .buttonStyle(.plain)
        case .why(let list):
            HeadingPiece(AskPage.why)
            ForEach(list.indices, id: \.self) { i in
                (Text(list[i].name).font(.footnote.weight(.semibold)).foregroundStyle(Color("Ink")) + Text(": \(list[i].ties)").font(.footnote).foregroundStyle(Color("Muted")))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .how(let list):
            HeadingPiece(AskPage.how)
            ForEach(list, id: \.self) { HintPiece($0).lineSpacing(3) }
        case .source(let s): HintPiece(s).padding(.top, 4)
        }
    }
}

/// The author's own words, quiet and set apart from the verses.
struct AskListenNote: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(AskListen.first)
            ForEach(AskListen.ways, id: \.self) { way in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("•").accessibilityHidden(true)
                    Text(way)
                }
            }
            Text(AskListen.last)
        }
        .font(.footnote)
        .foregroundStyle(Color("Muted"))
        .lineSpacing(2)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 14)
        .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 1.5).fill(Color("AccentSoft")).frame(width: 3) }
        .accessibilityElement(children: .combine)
    }
}

extension AskPart {
    /// Only some of the words of its verses are shown.
    var isCut: Bool { words != nil && (isAfterStart || isBeforeEnd) }
}

/// Verses with a mark on the words that carry the question. A tap opens them on the page.
struct AskPassage: View {
    static let missing = "Some manuscripts add a verse here."
    static let whole = "read the whole verse", part = "show the part"

    let span: NoteSpan
    let pieces: [EnglishSearch.Piece]
    @Environment(AppModel.self) private var app

    var body: some View {
        Button { app.open(verse: span.from) } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(app.atlas.label(span)).font(.headline).foregroundStyle(Color("LinkBlue"))
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true)
                }
                if pieces.isEmpty { Text(Self.missing).foregroundStyle(Color("Muted")) } else {
                    Text(marked).scripture(scale: 0.85).foregroundStyle(Color("Ink"))
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens it on the page")
    }

    private var marked: AttributedString {
        pieces.reduce(into: AttributedString()) { out, p in
            var s = AttributedString(p.text)
            // Weight as well as colour, as in search.
            if p.mark {
                s.backgroundColor = Color("AccentSoft")
                s.inlinePresentationIntent = .stronglyEmphasized
            }
            out += s
        }
    }
}

/// One part of a prepared answer: the Bible's words, then where they are from.
private struct AskPartCard: View {
    let part: AskPart
    @Stays private var whole: Bool
    @Environment(AppModel.self) private var app

    init(part: AskPart) {
        self.part = part
        _whole = Stays(wrappedValue: false, "whole \(part.span.from) \(part.words ?? "")")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(words).scripture(scale: 0.95).foregroundStyle(Color("Ink"))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { app.open(verse: part.span.from) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(app.atlas.label(part.span)).font(.headline).foregroundStyle(Color("LinkBlue")).multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens it on the page")
            if part.isCut {
                Button { whole.toggle() } label: {
                    Text(whole ? AskPassage.part : AskPassage.whole)
                        .font(.subheadline).foregroundStyle(Color("Muted")).underline(color: Color("Hairline"))
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 6)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
    }

    private var words: AttributedString {
        let a = app.atlas
        if let w = part.words, !whole { return AttributedString("\(part.isAfterStart ? "… " : "")\(w)\(part.isBeforeEnd ? " …" : "")") }
        return (part.span.from...part.span.to).reduce(into: AttributedString()) { out, v in
            if v > part.span.from { out += AttributedString(" ") }
            if part.span.count > 1 {
                var n = AttributedString("\(a.number(of: v))\u{a0}")
                n.font = .footnote.weight(.semibold)
                n.foregroundColor = Color("Muted")
                out += n
            }
            out += AttributedString(a.bsb[v].isEmpty ? AskPassage.missing : a.bsb[v])
        }
    }
}

// MARK: Every verse

/// Every verse of an answer, under its book. A tap shows its words there, so the reader
/// keeps the place; a tap on the words opens them on the page.
struct AskVersesPage: View {
    let spans: [NoteSpan]
    let count: Int
    let name: String
    @Environment(AppModel.self) private var app
    @Stays("open") private var open: NoteSpan? = nil

    var body: some View {
        let books = AskPage.books(spans, in: app.atlas)
        AskFrame(title: AskIndex.verses(count), at: name) {
            ForEach(books.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 8) {
                    Text(books[i].name).font(.headline).foregroundStyle(Color("Ink")).accessibilityAddTraits(.isHeader)
                    Flow(spacing: 8) {
                        ForEach(books[i].spans, id: \.span) { key($0.span, $0.place) }
                    }
                    if let open, books[i].spans.contains(where: { $0.span == open }) {
                        PassageWords(span: open, fill: "SurfaceRaised").id(open)
                    }
                }
                .padding(.top, 6)
            }
        }
    }

    private func key(_ s: NoteSpan, _ place: String) -> some View {
        let on = open == s
        return Button { open = on ? nil : s } label: {
            Text(place).font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(Color("LinkBlue"))
                .padding(.horizontal, 13)
                .frame(minWidth: 52, minHeight: 44)
                .background(Capsule().fill(Color(on ? "AccentSoft" : "Surface")))
                .overlay(Capsule().strokeBorder(Color(on ? "Muted" : "Hairline")))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(app.atlas.label(s))
        .accessibilityHint(on ? "Puts its words away" : "Shows its words here")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: Under a verse

/// The questions whose answers hold a verse.
struct AskNotePage: View {
    let verse: Int
    @State private var questions: [(place: Int, title: String)] = []

    var body: some View {
        NotePage(verse: verse, title: "Ask the Bible") {
            LeadPiece(AskNote.lead)
            ForEach(questions, id: \.place) { q in
                NavigationLink(value: VerseStep.ask(.asked(.question(q.place)))) { NoteLinkRow(name: q.title) }
                    .buttonStyle(.plain)
            }
        }
        .task(id: verse) {
            guard let titles = await AskBook.titles() else { return }
            questions = await AskBook.questions(on: verse).map { ($0, titles.questions[$0].title) }
        }
    }
}

/// The Nave's subjects that list a verse no theme reaches, from Study on. Each opens its verses.
struct NavesKeys: View {
    let row: NavesRow
    let depth: Depth
    @Environment(AppModel.self) private var app
    @Stays("naves") private var all = false
    @State private var about = false

    var body: some View {
        let runs = row.runs(all: all, in: app.atlas)
        VStack(alignment: .leading, spacing: 8) {
            if case .words(let s)? = runs.first {
                Text(s.trimmingCharacters(in: .whitespaces)).font(.subheadline).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true)
            }
            Flow(spacing: 8) {
                ForEach(Array(runs.enumerated().dropFirst()), id: \.offset) { run($0.element) }
            }
            if depth >= .deep {
                HintPiece(NavesRow.source)
                QuietKey("About this source") { about = true }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 4)
        .sheet(isPresented: $about) { WriterBookPage(shelf: "naves", title: "About this source") }
    }

    @ViewBuilder private func run(_ r: NavesRow.Run) -> some View {
        switch r {
        // The keys stand apart already.
        case .words(let s):
            if !s.contains("·"), s != " " {
                Text(s.trimmingCharacters(in: .whitespaces)).font(.subheadline).foregroundStyle(Color("Muted")).frame(minHeight: 44)
            }
        case .topic(let t): NavigationLink(value: VerseStep.ask(.asked(.topic(t.index)))) { key(t.title) }.buttonStyle(.plain)
        case .more(let n): Button { all = true } label: { key("+\(n) more") }.buttonStyle(.plain)
        }
    }

    private func key(_ s: String) -> some View {
        Text(s).font(.subheadline.weight(.medium)).foregroundStyle(Color("LinkBlue"))
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 22).fill(Color("Surface")))
            .contentShape(RoundedRectangle(cornerRadius: 22))
    }
}
