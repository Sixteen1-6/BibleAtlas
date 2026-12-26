// The notes a verse can have: each is one of the site's extras
// (web/src/ui/extras), with its line under the verse and its page.

import SwiftUI

/// Where a note stands in the list, as the site groups them.
enum NoteGroup: CaseIterable {
    /// The Bible pointing to itself: quotations, fulfilments, the same event told again.
    case bible
    /// The verse's own words.
    case words
    /// Who and when.
    case people
    /// People's words about the Bible: behind the commentary notice.
    case writers

    var name: String {
        switch self {
        case .bible: "In the Bible"
        case .words: "The words"
        case .people: "People and times"
        case .writers: "From writers"
        }
    }
}

@MainActor protocol VerseNote {
    /// The site's extra id, such as "quotes".
    var id: String { get }
    /// The site's title for it, such as "Quotations".
    var title: String { get }
    /// The level it appears at, as on the site.
    var depth: Depth { get }
    var group: NoteGroup { get }
    /// Opens only after the commentary notice, as on the site.
    var isCommentary: Bool { get }
    /// The site's line for the verse at this level, word for word, or nil when there is
    /// nothing to say. Loads its data on first use, away from the main thread.
    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String?
    /// The page behind the line. It uses NotePage for its frame.
    func page(_ v: Int) -> AnyView
}

extension VerseNote {
    var isCommentary: Bool { false }
}

/// A note that also has a line and a page for a whole chapter, as the site shows under the chapter's heading.
@MainActor protocol ChapterNote: VerseNote {
    func line(_ p: Place, depth: Depth, in atlas: Atlas) async -> String?
    func page(_ p: Place) -> AnyView
}

/// How deep the page this is on goes: the reader's own level, or deeper where they
/// asked for more on that page. The level itself changes only at its own switch.
@MainActor @propertyWrapper struct PageDepth: DynamicProperty {
    @Environment(AppModel.self) private var app
    @Environment(\.asked) private var asked
    var wrappedValue: Depth { max(app.depth, asked) }
}

extension EnvironmentValues {
    /// The level a page was opened at, or has been taken to since.
    @Entry var asked = Depth.simple
    @Entry var steps = StepKeys()
}

/// What a page can do in the stack it stands in.
struct StepKeys: Equatable {
    var step: VerseStep?
    var way: Binding<Way>?
    /// How this page was left, to come back to.
    var left: LeftPage?

    /// Takes this page to a deeper level.
    func deepen(_ d: Depth) { if let step { way?.wrappedValue.asked[step] = d } }
    /// Goes on to a Hebrew or Greek word from inside a text.
    func openWord(_ r: Int) { way?.wrappedValue.path.append(.word(r)) }

    static func == (a: Self, b: Self) -> Bool { a.step == b.step && (a.way == nil) == (b.way == nil) && a.left === b.left }
}

/// The way back at the foot of a page, by the thumb. On its own, so that a page is
/// not made again each time the way back is.
struct BackBar<Keys: View>: View {
    var color = "Page"
    /// The page's own keys, over it.
    @ViewBuilder var keys: Keys
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 8) {
            keys
            Button { dismiss() } label: { Text("Back").frame(maxWidth: .infinity) }
                .buttonStyle(BigKey())
        }
        .frame(maxWidth: 640)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background { Color(color).ignoresSafeArea() }
    }
}

extension BackBar where Keys == EmptyView {
    init(color: String = "Page") { self.init(color: color) { EmptyView() } }
}

extension View {
    /// The foot of a note's page: the way back, and over it the key to the commentary
    /// notice while the page waits for it (AfterNotice).
    func noteFoot() -> some View { noteFoot { EmptyView() } }
    func noteFoot(@ViewBuilder keys: @escaping () -> some View) -> some View { modifier(NoteFoot(keys: keys)) }
}

private struct NoteFoot<Keys: View>: ViewModifier {
    let keys: () -> Keys
    @State private var closed: String?
    @State private var asking = false

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(ClosedKey.self) { name in MainActor.assumeIsolated { closed = name } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                BackBar {
                    if let closed {
                        Button { asking = true } label: { Text(closed).frame(maxWidth: .infinity) }.buttonStyle(BigKey(main: true))
                    } else { keys() }
                }
            }
            .commentaryNotice(isPresented: $asking)
    }
}

/// The frame of every note's page: the verse, the note, and its source at the end.
/// The way back stays by the thumb.
struct NotePage<Content: View, Keys: View>: View {
    let verse: Int
    let title: String
    /// The chapter, when the page is about all of it.
    var chapter: Place?
    var source: String?
    @ViewBuilder let content: () -> Content
    /// Keys of its own over the way back.
    @ViewBuilder let keys: () -> Keys
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.title.weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink"))
                        .accessibilityAddTraits(.isHeader)
                    Text(chapter.map(app.atlas.title) ?? app.atlas.label(verse)).font(.subheadline).foregroundStyle(Color("Muted"))
                }
                .fixedSize(horizontal: false, vertical: true)
                content()
                if let source {
                    Text(source).font(.footnote).foregroundStyle(Color("Muted"))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .keepsPlace()
        .background(Color("Page"))
        .noteFoot(keys: keys)
        .toolbar(.hidden, for: .navigationBar)
    }
}

extension NotePage where Keys == EmptyView {
    init(verse: Int, title: String, chapter: Place? = nil, source: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.init(verse: verse, title: title, chapter: chapter, source: source, content: content) { EmptyView() }
    }
}

/// A verse or passage with its words, in a card. A tap opens it on the page.
struct NotePassage: View {
    let verse: Int
    var span = 1
    /// What it is to the verse the reader came from, such as "Quoted here".
    var kind: String?
    var color = Color.accentColor
    @Environment(AppModel.self) private var app

    var body: some View {
        Button { app.open(verse: verse) } label: {
            VStack(alignment: .leading, spacing: 4) {
                if let kind { Text(kind).font(.footnote.weight(.semibold)).foregroundStyle(color) }
                Text(app.atlas.label(verse, span: span)).font(.headline).foregroundStyle(Color("LinkBlue"))
                Text(app.atlas.words(verse, span: span)).scripture(scale: 0.85).foregroundStyle(Color("Ink"))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens it on the page")
    }
}
