// The steps inside a verse's screens: a word or a theme, and the verses that hold it.

import SwiftUI

enum VerseStep: Hashable {
    case theme(Int)
    case word(Int)
}

/// A verse's screen with steps inside it. The way back is at the foot of each, and
/// the key that is lit in the bar goes back to the start.
struct VerseSteps<Start: View>: View {
    let verse: Int
    let tab: VerseTab
    @ViewBuilder let start: Start
    @Environment(AppModel.self) private var app
    @State private var path: [VerseStep] = []

    var body: some View {
        GeometryReader { g in
            let end = AboveBar(end: g.frame(in: .global).maxY)
            NavigationStack(path: $path) {
                start
                    .modifier(end)
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: VerseStep.self) { step in
                        Group {
                            switch step {
                            case .theme(let j): ThemePage(theme: j)
                            case .word(let r): WordPage(root: r)
                            }
                        }
                        .modifier(end)
                    }
            }
        }
        .onChange(of: app.again) { if app.tab == tab { path = [] } }
        // Back from a verse that was followed from a list: the list is open where it was.
        .onAppear {
            guard let step = app.stays[verse]?.step, app.tab == tab else { return }
            app.stays[verse]?.step = nil
            withTransaction(\.disablesAnimations, true) { path = [step] }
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

/// What a word or a theme is, over the verses that hold it.
struct PassageList<Content: View>: View {
    let title: String
    /// The name and the address of the site's own page on it.
    let more: String, address: URL
    /// Whether every row is there to be gone back to.
    let ready: Bool
    @ViewBuilder let content: Content
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) { content }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
            }
            .onChange(of: ready, initial: true) {
                guard ready, let v = app.focus, let row = app.stays[v]?.row else { return }
                app.stays[v]?.row = nil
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
        .safeAreaInset(edge: .bottom, spacing: 0) { SiteBar(name: more, address: address) }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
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
    let step: VerseStep
    /// Its name in the list, when that is not the verse itself.
    var row: Int?
    @Environment(AppModel.self) private var app

    var body: some View {
        Button { app.open(verse: verse, from: step, row: row ?? verse) } label: {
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
