// Search, made for one hand: the field sits just above the keyboard, and what a
// thumb wants next is right above the field.
//
// Results read best first from the top, as any list does, so nothing has to be
// read upward. A short list settles at the bottom, by the thumb, and a typed
// reference is a button directly over the field: the one tap that is certain.

import SwiftUI

/// A search as it was left, for the way back from a verse that was followed from it.
struct LeftSearch {
    var words: String
    /// The title of the question whose answer is open over the results.
    var question: String?
    /// Someone in danger: the words are kept nowhere but here.
    var isHelp: Bool { answer?.isHelp == true }
    fileprivate var answer: SearchAnswer?
    fileprivate var answered: SearchScreen.Ask?
    fileprivate var asks: [Asked] = []
    fileprivate var index: AskIndex?
    fileprivate var way = Way()

    init(words: String, question: String?) { (self.words, self.question) = (words, question) }
}

struct SearchScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// At the largest sizes, icons that only decorate make way for words.
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var isLargeType
    @State private var text = ""
    @State private var answer: SearchAnswer?
    /// What `answer` is for.
    @State private var answered: Ask?
    @State private var isPrepared = false
    @State private var recent = RecentSearches.all
    @FocusState private var typing: Bool
    /// What the words could be asking the Bible, in the site's order, for `answer`.
    @State private var asks: [Asked] = []
    @State private var askIndex: AskIndex?
    /// The answers open over the results.
    @State private var way = Way()
    /// A question sent before its answer was on the screen: it opens when it is.
    @State private var sent: String?
    @State private var hasBegun = false
    /// The answer to open again, by its question's title, when only the words were kept.
    @State private var wanted: String?

    init(left: LeftSearch? = nil) {
        guard let left else { return }
        _text = State(initialValue: left.words)
        _answer = State(initialValue: left.answer)
        _answered = State(initialValue: left.answered)
        _isPrepared = State(initialValue: left.answered?.isPrepared ?? false)
        _asks = State(initialValue: left.asks)
        _askIndex = State(initialValue: left.index)
        _way = State(initialValue: left.way)
        _hasBegun = State(initialValue: true)
        _wanted = State(initialValue: left.answer == nil ? left.question : nil)
    }

    /// Each of these finds its verse, with or without the KJV and ASV. One is a question, to show that those can be asked.
    static let examples = ["the lord is my shepherd", "do not be anxious", "in the beginning", "who is jesus", "John 3:16"]

    private var isBlank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack(path: $way.path) {
            search
                .toolbar(.hidden, for: .navigationBar)
                .background { SwipesBack() }
                .environment(\.steps, StepKeys(way: $way, left: way.left.start))
                .navigationDestination(for: VerseStep.self) {
                    StepPage(step: $0, verse: app.atlas.verses(in: app.place).lowerBound, way: $way)
                        // Its words never slide under the handle either.
                        .padding(.top, 18)
                        .background(Color("Page"))
                }
        }
        .onChange(of: way, initial: true) { note() }
        .onChange(of: way.path) { app.followed($0, $1) }
        .onChange(of: answered) { note() }
        .onChange(of: asks) { note() }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color("Page"))
    }

    private var search: some View {
        VStack(spacing: 0) {
            Group {
                if isBlank {
                    suggestions
                } else if asks.isEmpty, let nothing = answer?.nothing {
                    bottomAligned {
                        Text(nothing)
                            .foregroundStyle(Color("Muted"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(20)
                    }
                } else {
                    results
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Words never slide under the handle.
            .padding(.top, 18)
            if !isBlank, let d = answer?.destination { goTo(d) }
            field
        }
        .background(Color("Page").ignoresSafeArea())
        // Not on the way back from an answer: the results are what was wanted.
        .onAppear {
            if !hasBegun { typing = true }
            hasBegun = true
        }
        // A new letter cancels the search for the last one.
        .task(id: Ask(text: text, isPrepared: isPrepared)) {
            let ask = Ask(text: text, isPrepared: isPrepared)
            if isBlank {
                answer = nil
                answered = nil
                asks = []
            } else if answered == ask {
                // As it was left.
            } else if let a = await SearchEngine.shared(app.atlas).answer(text), !Task.isCancelled {
                if askIndex == nil { askIndex = await AskBook.index() }
                let rows = await askIndex?.asked(for: a) ?? []
                if Task.isCancelled { return }
                way.left.start.toTop()
                asks = rows
                answer = a
                answered = ask
                if let title = wanted, let askIndex {
                    wanted = nil
                    if let again = rows.first(where: { askIndex.label($0).title == title }) { way.path = [.ask(.asked(again))] }
                } else if sent == a.query, let first = rows.first, AskIndex.opensOnReturn(first) {
                    open(first)
                }
                sent = nil
                await settle(rows)
            }
        }
        .task {
            await SearchEngine.shared(app.atlas).prepare()
            isPrepared = true
        }
    }

    /// For the way back from a verse.
    private func note() {
        var now = LeftSearch(words: answered?.text ?? text, question: nil)
        if case .ask(.asked(let asked))? = way.path.first { now.question = askIndex?.label(asked).title }
        (now.answer, now.answered, now.asks, now.index, now.way) = (answer, answered, asks, askIndex, way)
        app.searching = now
    }

    /// Once the reader rests: a question that leads to a prepared one listed under it is
    /// that one, in the same place, and not both.
    private func settle(_ rows: [Asked]) async {
        guard let live = rows.first(where: { if case .live = $0 { true } else { false } }), case .live(let words) = live else { return }
        // The heaviest files, only once something is being asked.
        Task { await AskBook.warm(app.atlas) }
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled, let q = await AskBook.prepared(for: words, in: app.atlas).map(Asked.question), !Task.isCancelled else { return }
        if rows.contains(q), way.path.isEmpty { asks = rows.filter { $0 != q }.map { $0 == live ? q : $0 } }
    }

    /// Ask again when the words change, and once more when older wording is ready.
    fileprivate struct Ask: Hashable {
        let text: String
        let isPrepared: Bool
    }

    // MARK: Before typing

    private var suggestions: some View {
        bottomAligned {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(recent.isEmpty ? "Try" : "Recent")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color("Muted"))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if !recent.isEmpty {
                        Button("Clear") {
                            RecentSearches.clear()
                            recent = []
                        }
                        .font(.subheadline)
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                        .contentShape(.rect)
                        .accessibilityLabel("Clear recent searches")
                    }
                }
                .frame(minHeight: 44)
                .padding(.horizontal, 20)
                ForEach(recent.isEmpty ? Self.examples : recent, id: \.self) { s in
                    Button { text = s } label: {
                        HStack(spacing: 14) {
                            if !isLargeType {
                                Image(systemName: recent.isEmpty ? "magnifyingglass" : "clock.arrow.circlepath")
                                    .foregroundStyle(Color("Muted"))
                                    .accessibilityHidden(true)
                            }
                            Text(s).foregroundStyle(Color("Ink")).multilineTextAlignment(.leading).lineLimit(2)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                        .frame(minHeight: 48)
                        .contentShape(.rect)
                    }
                    .buttonStyle(ResultStyle())
                }
            }
            .padding(.bottom, 8)
        }
    }

    /// Short content sits by the thumb; long content starts at its top.
    private func bottomAligned(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView { content() }
            .defaultScrollAnchor(.bottom, for: .alignment)
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
    }

    // MARK: Results

    private var results: some View {
        GeometryReader { space in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let askIndex {
                        ForEach(asks, id: \.self) { asked in
                            Button { open(asked) } label: { AskRow(label: askIndex.label(asked)) }
                                .buttonStyle(ResultStyle())
                            Rectangle().fill(Color("Hairline")).frame(height: 1).padding(.leading, 20)
                        }
                    }
                    if let note = answer?.note ?? answer?.nothing {
                        Text(note)
                            .font(.subheadline)
                            .foregroundStyle(Color("Muted"))
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                    }
                    ForEach(answer?.rows ?? []) { row in
                        Button {
                            remember(answer?.query)
                            app.open(verse: row.verse)
                        } label: { ResultRow(row: row) }
                            .buttonStyle(ResultStyle())
                            .accessibilityHint("Opens the verse in its chapter")
                        Rectangle().fill(Color("Hairline")).frame(height: 1).padding(.leading, 20)
                    }
                    if answer?.isHelp == true { AskListenNote().padding(20) }
                }
                // Not a bottom scroll anchor: with one, a list that arrives while the
                // keyboard is leaving ends up with its best match above the top.
                .frame(minHeight: space.size.height, alignment: .bottom)
            }
            .keepsPlace()
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.immediately)
        }
        .overlay(alignment: .bottom) {
            if answer?.rows.isEmpty == false { Rectangle().fill(Color("Hairline")).frame(height: 1) }
        }
        // Every new answer starts at its best match. Otherwise a better one that older
        // wording finds a moment later would be added out of sight, above the top.
        .id(answered)
    }

    private func goTo(_ d: SearchAnswer.Destination) -> some View {
        Button { go(d) } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Go to \(d.label)")
                        .font(.headline)
                        .foregroundStyle(Color.accentColor)
                        .fixedSize(horizontal: false, vertical: true)
                    if !isLargeType {
                        Text(d.opening)
                            .font(.subheadline)
                            .fontDesign(.serif)
                            .foregroundStyle(Color("Ink"))
                            .lineLimit(2)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "arrow.right")
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }
            .padding(16)
            .frame(minHeight: 60)
            .background(Color("AccentSoft"), in: .rect(cornerRadius: 16))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.top, 8)
        // Read out before the results, though it is drawn under them.
        .accessibilitySortPriority(1)
    }

    // MARK: The field

    private var field: some View {
        HStack(spacing: 4) {
            HStack(spacing: 8) {
                if !isLargeType {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Color("Muted"))
                        .accessibilityHidden(true)
                }
                TextField("Words or a place", text: $text, prompt: Text("Words, a question, or John 3:16").foregroundStyle(Color("Muted")))
                    .foregroundStyle(Color("Ink"))
                    .focused($typing)
                    // Names like "Elias" and short forms like "jn" are not mistakes.
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .onSubmit(submit)
                    .accessibilityLabel("Search the Bible")
                    .frame(minHeight: 48)
                if !text.isEmpty {
                    Button {
                        text = ""
                        typing = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color("Muted"))
                            .frame(width: 44, height: 48)
                            .contentShape(.rect)
                    }
                    .accessibilityLabel("Clear the search")
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, text.isEmpty ? 14 : 0)
            .background(Color("Surface"), in: .rect(cornerRadius: 24))
            .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(Color("Hairline")) }
            Button("Cancel") { dismiss() }
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 8)
                .frame(minHeight: 48)
                .contentShape(.rect)
        }
        // The keyboard leaves one line for this, so it stops growing before the results do.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 8)
    }

    /// Return opens a reference. Otherwise it puts the keyboard away, so the results have the room.
    private func submit() {
        // The answer on screen may still be for the letters before the last.
        let typed = String(text.prefix(SearchEngine.longestQuery)).trimmingCharacters(in: .whitespacesAndNewlines)
        let hasDigit = typed.contains { $0.isASCII && $0.isNumber }
        if hasDigit, let r = Reference(typed, in: app.atlas) {
            go(.init(reference: r, label: r.label(in: app.atlas), opening: ""))
        } else if let answer, answer.query == typed, let first = asks.first, AskIndex.opensOnReturn(first) {
            open(first)
        } else if answer?.query != typed, !typed.isEmpty {
            sent = typed
        } else if let answer, answer.query == typed, answer.nothing == nil {
            // A search that found nothing is not worth offering again.
            remember(typed)
            if let best = answer.rows.first { say("Best match, \(best.label)") }
        } else if let answer, answer.query == typed, let nothing = answer.nothing {
            say(nothing)
        }
    }

    private func open(_ asked: Asked) {
        typing = false
        if case .care = asked {
            guard let query = answer?.query else { return }
            asks = []
            Task { answer = await SearchEngine.shared(app.atlas).help(query) }
            return
        }
        remember(answer?.query)
        way.path.append(.ask(.asked(asked)))
    }

    private func go(_ d: SearchAnswer.Destination) {
        remember(d.label)
        // A place that was typed is no list to go back to.
        app.searching = nil
        if let chapter = d.reference.chapter(in: app.atlas) { app.open(found: chapter) } else { app.open(verse: d.reference.first) }
    }

    /// For those who cannot see that the results have come.
    private func say(_ s: String) { AccessibilityNotification.Announcement(s).post() }

    private func remember(_ query: String?) {
        guard let query, answer?.isHelp != true, !SearchEngine.isAboutEndingLife(query) else { return }
        RecentSearches.add(query)
        recent = RecentSearches.all
    }
}

/// A question, or a subject, that Ask the Bible answers.
private struct AskRow: View {
    let label: (title: String, note: String)

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Ask").font(.footnote.weight(.semibold)).foregroundStyle(Color.accentColor)
                Text(label.title).font(.body.weight(.semibold)).foregroundStyle(Color("Ink")).lineLimit(4)
                Text(label.note).font(.footnote).foregroundStyle(Color("Muted"))
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct ResultRow: View {
    let row: SearchAnswer.Row

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(row.label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.accentColor)
            if !row.pieces.isEmpty {
                Text(marked)
                    .font(.body)
                    .fontDesign(.serif)
                    .foregroundStyle(Color("Ink"))
                    .lineSpacing(3)
            }
            if let note = row.note {
                Text(note).font(.footnote).foregroundStyle(Color("Muted"))
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var marked: AttributedString {
        row.pieces.reduce(into: AttributedString()) { out, p in
            var s = AttributedString(p.text)
            // Weight as well as colour, for those who cannot tell the colour apart.
            if p.mark {
                s.backgroundColor = Color("AccentSoft")
                s.inlinePresentationIntent = .stronglyEmphasized
            }
            out += s
        }
    }
}

/// A row that answers a touch with a change of colour only.
private struct ResultStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(configuration.isPressed ? Color("SurfaceRaised") : .clear)
    }
}

/// The last few searches that led somewhere, newest first. Kept on this device only.
enum RecentSearches {
    private static let key = "recentSearches"

    static var all: [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }

    static func add(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        UserDefaults.standard.set(Array(([q] + all.filter { $0.caseInsensitiveCompare(q) != .orderedSame }).prefix(6)), forKey: key)
    }

    static func clear() { UserDefaults.standard.removeObject(forKey: key) }
}
