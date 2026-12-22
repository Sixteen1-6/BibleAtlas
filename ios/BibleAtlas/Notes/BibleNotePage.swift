// The page of a note where the Bible points to itself: the passages one above the
// other, with what the site says of them. A tap on a passage's name opens it.

import SwiftUI

/// The three notes, by name: a page that held its maker instead could not be compared,
/// and would be drawn again whenever the screen around it was.
enum BibleNote: Sendable, Hashable {
    case quotes, prophecies, parallels

    var title: String {
        switch self {
        case .quotes: "Quotations"
        case .prophecies: "Prophecy and fulfilment"
        case .parallels: "Parallel passages"
        }
    }

    /// What a page is from, short of Deep: the site's line also names what only Deep shows.
    func credit(_ source: String) -> String {
        source.range(of: ", and at Deep").map { source[..<$0.lowerBound] + "." } ?? source
    }

    /// The page's parts, without the original words or, at Deep, with them.
    func blocks(_ v: Int, _ how: NoteReading, _ atlas: Atlas, words: Bool) async throws -> [NoteBlock] {
        switch self {
        case .quotes: try await QuotesPage.blocks(v, how, atlas, words: words)
        case .prophecies: try await PropheciesPage.blocks(v, how, atlas, words: words)
        case .parallels: try await ParallelsPage.blocks(v, how, atlas, words: words)
        }
    }
}

struct BibleNotePage: View {
    let note: BibleNote
    let verse: Int
    @PageDepth private var depth
    @Environment(\.steps) private var steps
    @Environment(AppModel.self) private var app
    @State private var blocks: [NoteBlock] = []
    /// Nothing of it is left at this level, or with commentary closed again.
    @State private var gone = false
    /// More has one row for the quotation and its fulfilment: this page then leads to the other.
    @State private var isFulfilled = false
    @State private var failed = false
    @State private var tries = 0
    @State private var asking = false

    private struct Need: Equatable {
        let note: BibleNote, verse: Int, how: NoteReading, tries: Int
    }

    private var source: String? {
        for case .source(let s) in blocks { return depth >= .deep ? s : note.credit(s) }
        return nil
    }

    var body: some View {
        NotePage(verse: verse, title: note.title, source: source) {
            if failed {
                Text("This could not be opened.").foregroundStyle(Color("Ink"))
                Button { tries += 1 } label: { Text("Try again").frame(maxWidth: .infinity) }.buttonStyle(BigKey(main: true))
            }
            ForEach(blocks.indices, id: \.self) { i in
                NoteBlockView(block: blocks[i], next: steps.deepen, ask: { asking = true })
            }
            if isFulfilled {
                NavigationLink(value: VerseStep.note(PropheciesNote().id, at: depth)) { NoteLinkRow(name: BibleNote.prophecies.title) }.buttonStyle(.plain)
            }
        }
        .modifier(NoteLinks())
        .background { if gone { GoBack() } }
        .commentaryNotice(isPresented: $asking)
        .task(id: Need(note: note, verse: verse, how: NoteReading(depth: depth, isOpen: Commentary.shared.isOpen), tries: tries)) { await load() }
    }

    private func load() async {
        let how = NoteReading(depth: depth, isOpen: Commentary.shared.isOpen), atlas = app.atlas, note = note, v = verse
        for words in how.depth >= .deep ? [false, true] : [false] {
            let made = await Task.detached(priority: .userInitiated) { try? await note.blocks(v, how, atlas, words: words) }.value
            guard !Task.isCancelled else { return }
            failed = made == nil
            guard let made else { return }
            guard !made.isEmpty else { gone = true; return }
            blocks = made
        }
        guard note == .quotes, let quoted = await QuotesNote().line(v, depth: how.depth, in: atlas), let fulfilled = await PropheciesNote().line(v, depth: how.depth, in: atlas) else { return }
        isFulfilled = VerseMore.one(quoted, fulfilled) != nil
    }
}

/// Where the words of a page lead.
private struct NoteLinks: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.steps) private var steps

    func body(content: Content) -> some View {
        content
            .environment(\.openURL, OpenURLAction { url in
                if let v = WriterText.verse(url) { app.open(verse: v); return .handled }
                if let r = NoteStyle.root(url) { steps.openWord(r); return .handled }
                return .systemAction
            })
    }
}

/// Leaves a page that has nothing more to show.
private struct GoBack: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View { Color.clear.onAppear { dismiss() } }
}

// MARK: How its words are set

enum NoteStyle {
    /// The link an original word carries, to where else it is used.
    static func url(root r: Int) -> URL { URL(string: "atlasword:\(r)")! }
    static func root(_ url: URL) -> Int? { url.scheme == "atlasword" ? Int(url.absoluteString.dropFirst("atlasword:".count)) : nil }

    /// A verse's English: its number, and the shared words washed or underlined.
    static func english(_ v: NoteVerse, underlined: Bool) -> AttributedString {
        var out = AttributedString()
        if let n = v.number {
            var number = AttributedString("\(n)\u{00A0}")
            number.font = .caption.weight(.semibold)
            number.foregroundColor = Color.accentColor
            number.baselineOffset = 5
            out += number
        }
        if v.isMissing {
            var gap = AttributedString(NoteVerse.missing)
            gap.foregroundColor = Color("Muted")
            return out + gap
        }
        for r in v.runs {
            var s = AttributedString(r.text)
            if r.isAround { s.foregroundColor = Color("Muted") }
            if r.isShared {
                if underlined { s.underlineStyle = Text.LineStyle(pattern: .solid, color: .accentColor) } else { s.backgroundColor = Color("AccentSoft") }
            }
            out += s
        }
        return out
    }

    /// Its Hebrew or Greek. A word is a way to where else it is used.
    static func original(_ words: [NoteWord]) -> AttributedString {
        var out = AttributedString()
        for w in words {
            var s = AttributedString(w.isOther ? "[\(OriginalWords.script(w.text))]" : OriginalWords.script(w.text))
            // The lists of verses do not count words that are only in other editions.
            if let r = w.root, !w.isOther { s.link = url(root: r) }
            s.foregroundColor = Color(w.isOther ? "Muted" : "Ink")
            if w.isShared { s.underlineStyle = Text.LineStyle(pattern: .solid, color: .accentColor) }
            out += s + AttributedString(" ")
        }
        return out
    }
}

/// A verse of a passage, and at Deep its original words under it.
struct NoteVerseView: View {
    let verse: NoteVerse
    var underlined = false
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(NoteStyle.english(verse, underlined: underlined)).scripture(scale: 0.9).foregroundStyle(Color("Ink"))
                .fixedSize(horizontal: false, vertical: true)
            if let words = verse.words, !words.isEmpty {
                let hebrew = !app.atlas.isNewTestament(verse.id)
                Text(NoteStyle.original(words))
                    .scripture(scale: hebrew ? 1.1 : 0.9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .environment(\.layoutDirection, hebrew ? .rightToLeft : .leftToRight)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The site's color for a kind of link: a ring where its line on the map is dashed.
struct KindDot: View {
    let kind: LinkKind
    var onMap = false
    @ScaledMetric(relativeTo: .footnote) private var size: CGFloat = 9

    var body: some View {
        let color = onMap ? kind.onMap : kind.onPage
        Group {
            if kind.isDashed { Circle().strokeBorder(color, lineWidth: 2) } else { Circle().fill(color) }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A passage's name, which opens it.
struct PassageName: View {
    let name: String
    let verse: Int
    @Environment(AppModel.self) private var app

    var body: some View {
        Button { app.open(verse: verse) } label: {
            HStack(spacing: 6) {
                Text(name).font(.headline).multilineTextAlignment(.leading)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).accessibilityHidden(true)
            }
            .foregroundStyle(Color("LinkBlue"))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens it on the page")
    }
}

// MARK: The parts

private struct NoteBlockView: View {
    let block: NoteBlock
    let next: (Depth) -> Void
    let ask: () -> Void

    var body: some View {
        switch block {
        case .lead(let s):
            Text(s).scripture(scale: 0.95).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true)
        case .hint(let s): hint(AttributedString(s))
        case .markedHint: hint(Self.marked)
        case .card(let c): NoteCardView(card: c)
        case .compare(let t): ParallelTextsView(texts: t, next: next)
        case .says(let v, let name, let words):
            Text(WriterText.set([.verses(v, v, name), .words(": \(words)")], cut: false)).scripture(scale: 0.9).tint(Color("LinkBlue"))
                .foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true)
        case .writers(let how, let cites):
            VStack(alignment: .leading, spacing: 14) {
                Text(how).font(.subheadline).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true)
                ForEach(cites.indices, id: \.self) { cite(cites[$0]) }
            }
        case .closed(let line, let key):
            VStack(alignment: .leading, spacing: 12) {
                Text(line).font(.body).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true)
                Button(action: ask) { Text(key).frame(maxWidth: .infinity) }.buttonStyle(BigKey(main: true))
            }
            .noteCard()
        case .commentaryFoot:
            VStack(alignment: .leading, spacing: 0) {
                Text("Commentary, not God’s Word").font(.footnote).foregroundStyle(Color("Muted"))
                QuietKey("See the notice again", act: ask)
            }
        case .heading(let s, let unsure):
            VStack(alignment: .leading, spacing: 6) {
                Text(s).font(.system(.title3, design: .serif, weight: .semibold)).foregroundStyle(Color("Ink")).accessibilityAddTraits(.isHeader)
                if let unsure { UnsurePiece(unsure) }
            }
            .padding(.top, 14)
        case .sub(let s): Text(s).font(.subheadline.weight(.semibold)).foregroundStyle(Color("Ink")).accessibilityAddTraits(.isHeader)
        case .text(let runs, let unsure):
            VStack(alignment: .leading, spacing: 6) {
                Text(WriterText.set(runs, cut: false)).font(.body).lineSpacing(3).foregroundStyle(Color("Ink")).tint(Color("LinkBlue")).fixedSize(horizontal: false, vertical: true)
                if let unsure { UnsurePiece(unsure) }
            }
        case .pairs(let p): WordPairsView(pairs: p)
        case .facts(let f):
            VStack(alignment: .leading, spacing: 12) {
                ForEach(f.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f[i].name).font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted"))
                        ForEach(f[i].lines.indices, id: \.self) { Text(f[i].lines[$0]).font(.subheadline).foregroundStyle(Color("Ink")) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }
            }
            .noteCard()
        case .items(let items): NoteItemsView(items: items)
        case .list(let name, let lists): NoteListView(name: name, lists: lists)
        case .deeper(let d, let s): QuietKey(s) { next(d) }.accessibilityHint("Shows more on this page")
        // NotePage has it, at the very end.
        case .source: EmptyView()
        }
    }

    private func hint(_ s: AttributedString) -> some View {
        Text(s).font(.footnote).lineSpacing(2).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true)
    }

    private static var marked: AttributedString {
        var word = AttributedString("Marked")
        word.backgroundColor = Color("AccentSoft")
        word.foregroundColor = Color("Ink")
        return word + AttributedString(" words are in both passages.")
    }

    /// A writer's own words, set apart from Scripture and from the app's.
    private func cite(_ c: WriterCite) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(c.quote).scripture(scale: 0.85).foregroundStyle(Color("Ink"))
            Text(c.credit).font(.footnote).foregroundStyle(Color("Muted"))
            if let url = URL(string: c.url) {
                SwiftUI.Link(destination: url) {
                    Text("Read it").font(.subheadline.weight(.medium)).foregroundStyle(Color("LinkBlue")).frame(minHeight: 44).contentShape(Rectangle())
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 14)
        .overlay(alignment: .leading) { Color("Hairline").frame(width: 3) }
    }
}

private struct NoteCardView: View {
    let card: NoteCard

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PassageName(name: card.name, verse: card.from)
            ForEach(card.notes.indices, id: \.self) { i in
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    if i == 0, let k = card.kind { KindDot(kind: k) }
                    Text(card.notes[i]).font(.subheadline).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.bottom, i == card.notes.count - 1 ? 8 : 2)
            }
            VStack(alignment: .leading, spacing: 10) { ForEach(card.verses) { NoteVerseView(verse: $0) } }
        }
        .padding(.top, -8)
        .noteCard()
    }
}

private struct WordPairsView: View {
    let pairs: [WordPair]
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        // At the largest sizes one above the other, or the words would break.
        let pair = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        VStack(alignment: .leading, spacing: 0) {
            ForEach(pairs.indices, id: \.self) { i in
                if i > 0 { Color("Hairline").frame(height: 1) }
                pair {
                    word(pairs[i].greek)
                    Text("=").font(.subheadline).foregroundStyle(Color("Muted")).accessibilityLabel("stands for")
                    word(pairs[i].hebrew, often: pairs[i].isOften)
                }
                .padding(.vertical, 8)
                .accessibilityElement(children: .contain)
            }
        }
        .noteCard()
    }

    @ViewBuilder private func word(_ w: (text: String, root: Int?, gloss: String)?, often: Bool = false) -> some View {
        let face = VStack(alignment: .leading, spacing: 2) {
            Text(OriginalWords.script(w?.text ?? "")).font(.title3).fontDesign(.serif).foregroundStyle(Color("Ink"))
            Text(w?.gloss ?? "").font(.footnote).foregroundStyle(Color("Muted"))
            if often { Text("often").font(.footnote.italic()).foregroundStyle(Color("Muted")) }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        if let r = w?.root {
            NavigationLink(value: VerseStep.word(r)) { face }.buttonStyle(.plain).accessibilityElement(children: .combine)
        } else { face.accessibilityElement(children: .combine) }
    }
}

private struct NoteItemsView: View {
    let items: [NoteItem]

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                Text(WriterText.set(items[i].runs, cut: false)).font(.subheadline).lineSpacing(3).foregroundStyle(Color("Ink")).tint(Color("LinkBlue"))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.vertical, 2)
                    .background { if items[i].isHere { RoundedRectangle(cornerRadius: 10).fill(Color("AccentSoft")).padding(.horizontal, -8) } }
                    .accessibilityAddTraits(items[i].isHere ? .isSelected : [])
            }
        }
    }
}

/// A long list behind its name.
private struct NoteListView: View {
    let name: String
    let lists: [NoteList]
    @Stays("list") private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { isOpen.toggle() } label: {
                HStack {
                    Text(name).font(.body.weight(.medium)).multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).rotationEffect(.degrees(isOpen ? 180 : 0)).accessibilityHidden(true)
                }
                .foregroundStyle(Color("LinkBlue"))
            }
            .buttonStyle(RowStyle())
            .accessibilityValue(isOpen ? "Open" : "Closed")
            if isOpen {
                ForEach(lists.indices, id: \.self) { i in
                    if let h = lists[i].heading { Heading(h).padding(.top, 14) }
                    NoteItemsView(items: lists[i].items)
                }
            }
        }
    }
}

// MARK: Parallel passages

/// The verse being read and what it lines up with, one above the other; the rest
/// of the passage is one tap away.
private struct ParallelTextsView: View {
    let texts: ParallelTexts
    let next: (Depth) -> Void
    @Stays("at") private var at = 0
    @Stays("whole") private var isWhole = false

    var body: some View {
        let other = texts.others.indices.contains(at) ? texts.others[at] : texts.others.first
        VStack(alignment: .leading, spacing: 12) {
            if texts.others.count > 1 { pick }
            if let other {
                // Side by side where there is room for both.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 24) { name(texts.home); name(other.side) }
                    VStack(alignment: .leading, spacing: 0) { name(texts.home); name(other.side) }
                }
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(other.rows.filter { isWhole || $0.isHere }) { row($0, other.side) }
                }
                if other.rows.count > 1 {
                    Button { isWhole.toggle() } label: { Text(isWhole ? "Show only this verse" : "Show the whole passage").frame(maxWidth: .infinity) }
                        .buttonStyle(BigKey())
                }
            }
            ForEach(texts.plain) { NoteCardView(card: $0) }
            if let hint = texts.hint { Text(hint).font(.footnote).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true) }
            if let d = texts.deeper { QuietKey(d.words) { next(d.to) }.accessibilityHint("Shows more on this page") }
        }
    }

    private var pick: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Compare \(texts.home.short) with").font(.subheadline).foregroundStyle(Color("Muted"))
            Flow(spacing: 8) {
                ForEach(texts.others.indices, id: \.self) { i in
                    let on = i == at
                    Button { at = i } label: {
                        Text(texts.others[i].side.short)
                            .font(.subheadline.weight(on ? .semibold : .medium)).foregroundStyle(Color("Ink"))
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .background(Capsule().fill(Color(on ? "AccentSoft" : "Surface")))
                            .overlay(Capsule().strokeBorder(on ? Color.accentColor : Color("Hairline")))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .sensoryFeedback(.selection, trigger: at)
    }

    private func name(_ s: ParallelTexts.Side) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            PassageName(name: s.name, verse: s.from)
            if s.isDoubted { UnsurePiece(ParallelTexts.unsure).padding(.bottom, 8) }
        }
    }

    private func row(_ r: ParallelTexts.Row, _ other: ParallelTexts.Side) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if !r.mine.isEmpty { side(texts.home.short, r.mine, nil) }
            if !r.mine.isEmpty, !r.theirs.isEmpty || r.isHere { Color("Hairline").frame(height: 1) }
            if !r.theirs.isEmpty { side(other.short, r.theirs, texts.kind) } else if r.isHere {
                VStack(alignment: .leading, spacing: 6) {
                    label(other.short, texts.kind)
                    Text(ParallelTexts.nothing).font(.subheadline.italic()).foregroundStyle(Color("Muted"))
                }
            }
        }
        .noteCard()
        // The reader's own verse, among the rest.
        .overlay { if isWhole, r.isHere { RoundedRectangle(cornerRadius: 18).strokeBorder(Color.accentColor, lineWidth: 2) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isWhole && r.isHere ? "The verse you are reading" : "")
    }

    private func side(_ name: String, _ verses: [NoteVerse], _ kind: LinkKind?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            label(name, kind)
            ForEach(verses) { NoteVerseView(verse: $0, underlined: true) }
        }
    }

    private func label(_ name: String, _ kind: LinkKind?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            if let kind { KindDot(kind: kind) }
            Text(name).font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted"))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
