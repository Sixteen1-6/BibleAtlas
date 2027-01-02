// Choosing where a passage ends: the chapter itself, and a tap on the last verse wanted.
// A tap above the first verse starts there instead.

import SwiftUI

struct ChoosePassage: View {
    let now: Passage
    /// With the verses chosen, or nil when they are to stay as they were.
    let done: (Passage?) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.verticalSizeClass) private var height
    @State private var ends: ClosedRange<Int>
    @AccessibilityFocusState private var at: Int?
    /// Each verse by its number, as one run of words.
    @State private var verses: [(verse: Int, text: String)] = []

    init(now: Passage, done: @escaping (Passage?) -> Void) {
        self.now = now
        self.done = done
        _ends = State(initialValue: now.verse...(now.verse + now.span - 1))
    }

    private static let what = "Tap the last verse you want. Everything up to it is learned as one."

    /// The ends after a tap on a verse.
    static func ends(_ old: ClosedRange<Int>, tapped v: Int) -> ClosedRange<Int> { v < old.lowerBound ? v...old.upperBound : old.lowerBound...v }

    var body: some View {
        let chosen = Passage(verse: ends.lowerBound, span: ends.count)
        ScrollViewReader { to in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(verses, id: \.verse) { v in row(v.verse, v.text).id(v.verse).accessibilityFocused($at, equals: v.verse) }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: verses.count) {
                to.scrollTo(now.verse, anchor: .top)
                guard UIAccessibility.isVoiceOverRunning else { return }
                Task {
                    // The row comes with the scroll; what to do is said after it is read.
                    try? await Task.sleep(for: .milliseconds(300))
                    at = now.verse
                    try? await Task.sleep(for: .milliseconds(300))
                    AccessibilityNotification.Announcement(Self.what).post()
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            StatusLine(sign: nil, say: Self.what).pinned().padding(.bottom, 10).background(Color("Page"))
                // The verses need the room more.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .background(Color("Page"))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            let all = height == .compact ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 8))
            all {
                Button { done(chosen) } label: { 
                    // Where a long name has no room, the verses alone: the chapter is the title.
                    ViewThatFits(in: .horizontal) {
                        Text("Memorize \(app.atlas.label(chosen))")
                        Text("Memorize \(app.atlas.number(of: ends.lowerBound))\(ends.count > 1 ? "–\(app.atlas.number(of: ends.upperBound))" : "")")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(BigKey(main: true))
                .accessibilityLabel("Memorize \(app.atlas.label(chosen))")
                Button { done(nil) } label: { Text("Back").frame(maxWidth: .infinity) }.buttonStyle(BigKey())
            }
            .padding(.horizontal, 24)
            .padding(.top, 10)
            .padding(.bottom, 12)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .background(Color("Page"))
        }
        .navigationTitle(app.atlas.title(app.atlas.place(of: now.verse)))
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: ends)
        .onChange(of: ends) { _, e in AccessibilityNotification.Announcement("\(app.atlas.label(Passage(verse: e.lowerBound, span: e.count))) chosen").post() }
        .task {
            let all = app.atlas.verses(in: app.atlas.place(of: now.verse)), cut = await ByHeart.load(Passage(verse: all.lowerBound, span: all.count), app.atlas)
            // A chapter of one verse has nothing to add, and its verse has no number.
            verses = cut.parts.map { p in
                (all.lowerBound + (p.number ?? 1) - 1, cut.lines[p.lines].filter { !$0.isTitle }.map { $0.pieces.map(\.text).joined() }.joined(separator: " "))
            }
        }
    }

    private func row(_ v: Int, _ text: String) -> some View {
        let isIn = ends.contains(v), number = app.atlas.number(of: v)
        return Button { ends = Self.ends(ends, tapped: v) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(number)").font(.footnote.weight(.semibold)).foregroundStyle(isIn ? Color.accentColor : Color("Muted")).frame(minWidth: 22, alignment: .trailing)
                Text(text).scripture().foregroundStyle(Color(isIn ? "Ink" : "Muted")).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(minHeight: 44)
            // One band over all that is chosen, round at its ends.
            .background {
                if isIn {
                    UnevenRoundedRectangle(topLeadingRadius: v == ends.lowerBound ? 12 : 0, bottomLeadingRadius: v == ends.upperBound ? 12 : 0, bottomTrailingRadius: v == ends.upperBound ? 12 : 0, topTrailingRadius: v == ends.lowerBound ? 12 : 0).fill(Color("AccentSoft"))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Verse \(number). \(text)")
        .accessibilityAddTraits(isIn ? .isSelected : [])
    }
}
