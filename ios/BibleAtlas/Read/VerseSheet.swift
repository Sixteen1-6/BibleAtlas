// The steps inside a verse's screens: a word, a theme or a note, and the verses that hold it.

import SwiftUI

enum VerseStep: Hashable {
    case theme(Int)
    /// A Hebrew or Greek word everywhere, by its root.
    case word(Int)
    /// A verse word by word.
    case words(Int)
    /// A note on the verse, by its id, and the level it was opened at.
    case note(String, at: Depth)
    /// The walk through every play on words in the Bible, from one of its stops.
    case walk(Int)
    /// A note on a whole chapter.
    case chapter(String, Place)
    /// The layers of another verse, which lead to this one.
    case layers(Int)
    /// A person by their place in the list, and every verse that names them.
    case person(Int), people(Int)
    case entry(DictionaryBook, slug: String, name: String), dictionary(DictionaryBook)
    /// A page of a word's study, or a walk along a chain of links.
    case deeper(WordStep)
    /// An answer of Ask the Bible, or its verses.
    case ask(AskStep)
}

/// Where the reader is among the steps of a screen.
struct Way: Equatable {
    /// Where the first page was opened from, when that was the text: its way back leads there.
    enum Home { case page, verse }

    /// Opened anew, a page starts as it always does.
    var path: [VerseStep] = [] { didSet { Set(oldValue).subtracting(path).forEach(left.forget) } }
    /// The pages that were taken deeper than the reader's level.
    var asked: [VerseStep: Depth] = [:]
    var home: Home?
    /// The key of the bar these pages are under.
    var tab: VerseTab?
    /// How each of the pages was left. It goes with the way, so a page that is gone back to is as it was.
    let left = LeftPages()

    static func == (a: Self, b: Self) -> Bool { a.path == b.path && a.asked == b.asked && a.home == b.home && a.left === b.left }
}

/// A verse's screen with steps inside it. The way back is at the foot of each, and
/// the key that is lit in the bar goes back to the start.
struct VerseSteps<Start: View>: View {
    let verse: Int
    let tab: VerseTab
    @ViewBuilder let start: Start
    @Environment(AppModel.self) private var app
    @State private var way = Way()

    var body: some View {
        StepStack(verse: verse, way: $way) { start }
            .onChange(of: way, initial: true) {
                app.ways[tab] = way
                app.ways[tab]?.tab = tab
            }
            .onChange(of: app.again) { if app.tab == tab { way = Way() } }
            // Opened from the text, the first page leads back to the text.
            .onChange(of: way.path) { old, new in
                guard let home = way.home, new.isEmpty, !old.isEmpty else { return }
                way = Way()
                if home == .verse { app.tab = .read } else { app.closeVerse() }
            }
            // Back from a verse that was followed from a page: it is open where it was.
            .onChange(of: app.tab, initial: true) {
                guard app.tab == tab, let kept = app.stays[verse]?.way, kept.tab ?? tab == tab else { return }
                app.stays[verse]?.way = nil
                withTransaction(\.disablesAnimations, true) { way = kept }
            }
    }
}

/// Pages that lead on to one another, for a verse or a chapter.
struct StepStack<Start: View>: View {
    let verse: Int
    @Binding var way: Way
    @ViewBuilder let start: Start
    @Environment(AppModel.self) private var app

    var body: some View {
        GeometryReader { g in
            let end = AboveBar(end: g.frame(in: .global).maxY)
            NavigationStack(path: $way.path) {
                start
                    .environment(\.steps, StepKeys(way: $way, left: way.left.start))
                    // A swipe back to the text does not show the list on its way.
                    .opacity(way.home == nil ? 1 : 0)
                    .modifier(end)
                    .toolbar(.hidden, for: .navigationBar)
                    .background { SwipesBack() }
                    .navigationDestination(for: VerseStep.self) {
                        // On each page too: one that is opened at once comes up without the start ever being seen.
                        StepPage(step: $0, verse: verse, way: $way).modifier(end).background { SwipesBack() }
                    }
            }
        }
        .onChange(of: way.path) { app.followed($0, $1) }
    }
}

struct StepPage: View {
    let step: VerseStep
    let verse: Int
    @Binding var way: Way
    /// Its own from when it opens, also while it is on its way out.
    @State private var left: LeftPage

    init(step: VerseStep, verse: Int, way: Binding<Way>) {
        self.step = step
        self.verse = verse
        _way = way
        _left = State(initialValue: way.wrappedValue.left.page(step))
    }

    var body: some View {
        page
            .environment(\.asked, way.asked[step] ?? opened)
            .environment(\.steps, StepKeys(step: step, way: $way, left: left))
            // The way back is at the foot, by the thumb, and by a swipe from the edge.
            .navigationBarBackButtonHidden()
    }

    private var opened: Depth { if case .note(_, let d) = step { d } else { .simple } }

    @ViewBuilder private var page: some View {
        switch step {
        case .theme(let j): ThemePage(theme: j)
        case .word(let r): WordStudyPage(at: WordAt(root: r))
        case .words(let v):
            OriginalWordsPage(verse: v)
                .safeAreaInset(edge: .top, spacing: 0) { WordsTitle(verse: v) }
                .safeAreaInset(edge: .bottom, spacing: 0) { BackBar(color: "Surface") }
                .toolbar(.hidden, for: .navigationBar)
        case .note(let id, _): VerseNotes.note(id)?.page(verse)
        case .walk(let i): WordplayWalkPage(from: i)
        case .chapter(ChapterNotesPage.id, let p): ChapterNotesPage(place: p)
        case .chapter(let id, let p): (VerseNotes.note(id) as? any ChapterNote)?.page(p)
        case .layers(let v): LayersPage(verse: v)
        case .person(let i): PersonPage(index: i, verse: verse)
        case .people(let i): PersonVerses(index: i)
        case .entry(let b, let slug, let name): DictionaryEntryPage(book: b, slug: slug, name: name)
        case .dictionary(let b): DictionaryBookPage(book: b)
        case .deeper(let s): WordStepPage(step: s)
        case .ask(let s): AskStepPage(step: s)
        }
    }
}

/// A stack reaches under the bar and tells its pages of the phone's own edge only, so
/// each finds for itself how much of it the bar covers.
private struct AboveBar: ViewModifier {
    /// Where the bar begins.
    let end: CGFloat
    @State private var foot: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .safeAreaPadding(.bottom, max(0, foot - end))
            .background { Color.clear.onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { foot = $0 } }
    }
}

/// A swipe from the edge goes back on the pages without a bar at their top too:
/// hiding that bar turns the phone's own gesture off.
struct SwipesBack: UIViewControllerRepresentable {
    final class Probe: UIViewController, UIGestureRecognizerDelegate {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let swipe = navigationController?.interactivePopGestureRecognizer else { return }
            swipe.delegate = self
            swipe.isEnabled = true
        }
        func gestureRecognizerShouldBegin(_: UIGestureRecognizer) -> Bool {
            guard let n = navigationController else { return false }
            return n.viewControllers.count > 1 && n.transitionCoordinator == nil
        }
    }
    func makeUIViewController(context: Context) -> Probe { Probe() }
    func updateUIViewController(_: Probe, context: Context) {}
}

/// What a word or a theme is, over the verses that hold it.
struct PassageList<Content: View>: View {
    /// The name and the address of the site's own page on it.
    var more: String?, address: URL?
    /// Whether every row is there to be gone back to.
    let ready: Bool
    @ViewBuilder let content: Content
    @Environment(\.steps) private var steps

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) { content }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 20)
            }
            .onChange(of: ready, initial: true) {
                guard ready, let row = steps.left?.row else { return }
                steps.left?.row = nil
                Task {
                    // The heights above are guesses until they are drawn, so it goes there more than once.
                    for wait in [0, 60, 200] {
                        try? await Task.sleep(for: .milliseconds(wait))
                        proxy.scrollTo(row, anchor: .center)
                    }
                }
            }
        }
        .background(Color("Surface"))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let more, let address { SiteBar(name: more, address: address) } else { BackBar(color: "Surface") }
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// A verse's themes, each a key to the verses that share it.
struct ThemeKeys: View {
    let themes: [Int]
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Heading("Themes")
            Flow(spacing: 8) {
                ForEach(themes, id: \.self) { j in
                    NavigationLink(value: VerseStep.theme(j)) {
                        Text(app.atlas.themes[j].name)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color("Ink"))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(Capsule().fill(Color("AccentSoft")))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct CopyKey: View {
    let text: String
    @State private var copied = 0
    @State private var done = false

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            copied += 1
            UIAccessibility.post(notification: .announcement, argument: "Copied")
        } label: {
            Image(systemName: done ? "checkmark" : "doc.on.doc").font(.title3).frame(width: 48, height: 48).contentShape(Rectangle())
        }
        .accessibilityLabel(done ? "Copied" : "Copy")
        .sensoryFeedback(.success, trigger: copied)
        .task(id: copied) {
            guard copied > 0 else { return }
            done = true
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { done = false }
        }
    }
}

struct Heading: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color("Muted"))
            .accessibilityAddTraits(.isHeader)
    }
}

/// A verse in the list of a word or a theme. A tap opens it on its page, where the bar
/// is about it, and the way back leads to this row.
struct PassageRow: View {
    let verse: Int
    /// Its name in the list, when that is not the verse itself.
    var row: Int?
    @Environment(AppModel.self) private var app
    @Environment(\.steps) private var steps

    var body: some View {
        Button {
            steps.left?.row = row ?? verse
            app.open(verse: verse)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(app.atlas.label(verse)).font(.subheadline.weight(.semibold)).foregroundStyle(Color("LinkBlue"))
                Text(app.atlas.words(verse))
                    .scripture(scale: 0.85).foregroundStyle(Color("Ink"))
                    // A psalm's title comes before its first verse, and can fill four lines alone.
                    .lineLimit(app.atlas.startsPsalm(verse) ? 8 : 4)
                    .multilineTextAlignment(.leading)
            }
            .padding(.vertical, 10)
        }
        .buttonStyle(RowStyle())
        .accessibilityElement(children: .combine)
    }
}
