// The steps inside a word's study, and what its pages share: the frame with the
// way back by the thumb, a key that leads on, and a verse in a list.

import SwiftUI

enum WordStep: Hashable {
    /// The word itself.
    case study(WordAt)
    case verses(WordAt)
    case forms(WordAt)
    /// The verses of one row of its forms.
    case form(WordAt, Int)
    case family(WordAt)
    /// The verses of the word and all its family.
    case kin(WordAt)
    case meaning(WordAt)
    case outside(WordAt)
    case things(WordAt)
    case thing(WordAt, Int)
    case echoes(WordAt)
    case manuscripts(WordAt)
    /// A chain of links, one verse at a time.
    case road(Road)
}

/// The page of a step, in the stack of a verse's screens and in a sheet over the links.
struct WordStepPage: View {
    let step: WordStep

    var body: some View {
        switch step {
        case .study(let at): WordStudyPage(at: at)
        case .verses(let at): WordVersesPage(at: at, which: .all)
        case .form(let at, let i): WordVersesPage(at: at, which: .form(i))
        case .kin(let at): WordVersesPage(at: at, which: .family)
        case .forms(let at): WordFormsPage(at: at)
        case .family(let at): WordFamilyPage(at: at)
        case .meaning(let at): WordMeaningPage(at: at)
        case .outside(let at): WordOutsidePage(at: at)
        case .things(let at): WordThingsPage(at: at)
        case .thing(let at, let i): WordThingPage(at: at, entry: i)
        case .echoes(let at): WordEchoesPage(at: at)
        case .manuscripts(let at): WordManuscriptsPage(at: at)
        case .road(let r): RoadWalkPage(road: r)
        }
    }
}

/// What is done with a verse or a chapter that is tapped, handed down to the pages of a sheet.
struct Taken<T>: Equatable {
    let go: @MainActor (T) -> Void
    init(_ go: @escaping @MainActor (T) -> Void) { self.go = go }
    @MainActor func callAsFunction(_ t: T) { go(t) }
    /// One sheet hands down one of these for as long as it is open.
    static func == (a: Self, b: Self) -> Bool { true }
}

extension EnvironmentValues {
    /// What a tap on a verse does where the pages are in a sheet: put the sheet away first.
    @Entry var followVerse: Taken<Int>?
}

// MARK: The frame

/// A page of a study: its name, its parts, and along the foot the way back and the one main step, if there is one.
struct WordFrame<Content: View, Main: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @ViewBuilder let main: Main

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { content }
                .frame(maxWidth: 640, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
        }
        .keepsPlace()
        .background(Color("Page"))
        .safeAreaInset(edge: .bottom, spacing: 0) { FootKeys { main } }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension WordFrame where Main == EmptyView {
    init(title: String, @ViewBuilder content: () -> Content) { self.init(title: title, content: content) { EmptyView() } }
}

/// Along the foot of a page: the way back, and its main key.
struct FootKeys<Main: View>: View {
    var back = "Back"
    @ViewBuilder let main: Main
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack(spacing: 8) {
            Button { dismiss() } label: { Text(back).frame(maxWidth: Main.self == EmptyView.self ? .infinity : nil) }.buttonStyle(BigKey())
            main
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background { Color("Surface").ignoresSafeArea() }
        .overlay(alignment: .top) { Color("Hairline").frame(height: 1) }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// The large words a page opens with.
struct WordTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.title.weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink"))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Rows in one card, a line between them.
struct RowCard<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { r in
                    if r.id != rows.first?.id { Color("Hairline").frame(height: 1).padding(.leading, 16) }
                    r
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
    }
}

/// A row that leads on, with a line that says what is there.
struct LeadsOn: View {
    let name: String
    var line: String?
    /// How many there are.
    var count: Int?

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.body.weight(.semibold)).foregroundStyle(Color("Ink"))
                if let line { Text(line).font(.subheadline).foregroundStyle(Color("Muted")).lineLimit(2) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if let count { Text(count.formatted()).font(.subheadline).monospacedDigit().foregroundStyle(Color("Muted")) }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct Credit: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.footnote).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
    }
}

// MARK: Verses

extension AppModel {
    /// Open a verse from a study: by the sheet the study is in, or here.
    func open(verse v: Int, or follow: Taken<Int>?) { if let follow { follow(v) } else { open(verse: v) } }
}

/// A dictionary's or a handbook's words. Those that name a verse open it.
struct RunsText: View {
    let runs: [WordRun]
    @Environment(AppModel.self) private var app
    @Environment(\.followVerse) private var follow

    static func set(_ runs: [WordRun]) -> AttributedString {
        runs.reduce(into: AttributedString()) { out, r in
            var a = AttributedString(r.text)
            var how: InlinePresentationIntent = []
            if r.strong { how.insert(.stronglyEmphasized) }
            if r.sloping { how.insert(.emphasized) }
            if !how.isEmpty { a.inlinePresentationIntent = how }
            if let v = r.verse { a.link = WriterText.url(v) }
            out += a
        }
    }

    var body: some View {
        Text(Self.set(runs))
            .font(.body).fontDesign(.serif).lineSpacing(5)
            .foregroundStyle(Color("Ink"))
            .tint(Color("LinkBlue"))
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.openURL, OpenURLAction { url in
                guard let v = WriterText.verse(url) else { return .systemAction }
                app.open(verse: v, or: follow)
                return .handled
            })
    }
}

/// How the verses of a word's list put it, once their books have been read: a row that comes back has it at once.
@MainActor final class WordLines {
    struct Line {
        var english = " "
        var lit: AttributedString?
    }
    var found: [Int: Line] = [:]
}

/// A verse in the list of a word, and how it puts the word there.
struct WordVerseRow: View {
    let verse: Int
    /// The words looked for.
    let roots: Set<Int>
    let lines: WordLines
    @Environment(AppModel.self) private var app
    @Environment(\.followVerse) private var follow
    @Environment(\.steps) private var steps
    @State private var line: WordLines.Line?

    var body: some View {
        let line = line ?? lines.found[verse]
        Button {
            steps.left?.row = verse
            app.open(verse: verse, or: follow)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                // On one line, so that nothing moves when the word comes.
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(app.atlas.label(verse)).font(.subheadline.weight(.semibold)).foregroundStyle(Color("LinkBlue")).layoutPriority(1)
                    Text(line?.english ?? " ").font(.subheadline).foregroundStyle(Color("Muted"))
                }
                .lineLimit(1)
                Text(line?.lit ?? AttributedString(app.atlas.words(verse, span: 1)))
                    .scripture(scale: 0.85).foregroundStyle(Color("Ink"))
                    .lineLimit(app.atlas.startsPsalm(verse) ? 8 : 4)
                    .multilineTextAlignment(.leading)
            }
            .padding(.vertical, 10)
        }
        .buttonStyle(RowStyle())
        .accessibilityElement(children: .combine)
        .task {
            guard line == nil, let text = await app.atlas.verseText(verse) else { return }
            let mine = text.words.filter { !$0.otherEditionsOnly && ($0.root.map(roots.contains) ?? false) }
            let here = mine.map { OriginalWords.bare($0.english) }.filter { !$0.isEmpty }
            var now = WordLines.Line()
            if !here.isEmpty { now.english = here.joined(separator: ", ") }
            let s = app.atlas.words(verse, span: 1)
            if s == text.english { now.lit = InTheBSB.lit(s, InTheBSB.parts(of: mine, in: text)) }
            lines.found[verse] = now
            self.line = now
        }
    }
}

/// A word and what it means: beside it, or under it when the letters are large.
struct WordAndMeaning: View {
    let root: Int, gap: CGFloat, meaning: Font
    @Environment(AppModel.self) private var app

    var body: some View {
        let word = Text(app.atlas.lemmas.word[root]).font(.title3).fontDesign(.serif)
        let means = Text(OriginalWords.meaning(root, app.atlas)).font(meaning)
        ViewThatFits(in: .horizontal) {
            WholePoints { HStack(alignment: .firstTextBaseline, spacing: gap) { word; means }.lineLimit(1) }
            VStack(alignment: .leading, spacing: 2) { word; means }
        }
    }
}

/// Takes its width in whole points. Without it, a line measured at a part of a point could miss fitting in its own width, and fold.
private struct WholePoints: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let s = subviews[0].sizeThatFits(proposal)
        return CGSize(width: s.width.rounded(.up), height: s.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
