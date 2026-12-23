// Learning a verse by heart, in the site's own steps: it is read in full, then a few of
// its words are hidden, then more, until all are. The reader says it out loud and taps a
// blank to peek. Nothing listens and nothing is graded: the reader says whether they had
// it, and that decides the day it comes back (MineStore.said).

import SwiftUI

struct PracticePage: View {
    /// The one being practiced, and those waiting after it.
    @State private var verses: [Int]
    @Environment(\.dismiss) private var dismiss

    init(verses: [Int]) { _verses = State(initialValue: verses) }

    var body: some View {
        if let v = verses.first {
            Practice(verse: v, next: verses.dropFirst().first) { if verses.count > 1 { verses.removeFirst() } else { dismiss() } }.id(v)
        }
    }
}

private struct Practice: View {
    let verse: Int
    let next: Int?
    /// On to the next verse, or away.
    let done: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.verticalSizeClass) private var height
    @State private var cut: ByHeart?
    @State private var order: [Int] = []
    @State private var round = 0
    @State private var peeked: Set<Int> = []
    @State private var checking = false
    @State private var back: (day: String, had: Bool)?
    @State private var spot = ScrollPosition(edge: .top)
    @AccessibilityFocusState private var said: Bool

    private var mine: MineStore { app.mine }
    private var id: String { app.atlas.osis(verse) }

    var body: some View {
        let steps = ByHeart.rounds(cut?.words ?? 0), last = steps.count - 1, now = min(round, last)
        let hidden = Set(checking || back != nil ? [] : order.prefix(steps[now]))
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(say(now, last))
                    .font(.body).foregroundStyle(Color("Muted"))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityFocused($said)
                if let cut {
                    HeartVerse(cut: cut, hidden: hidden, peeked: peeked) { w in
                        if peeked.remove(w) == nil { peeked.insert(w) }
                    }
                    Text("Berean Standard Bible").font(.footnote).foregroundStyle(Color("Muted"))
                }
                if !mine.keeps { WhereKept() }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollPosition($spot)
        .background(Color("Page"))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 12) {
                if last > 0 { dots(now, steps.count) }
                let all = height == .compact ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 8))
                all { keys(now, last) }
            }
            .padding(.horizontal, 24)
            .padding(.top, 10)
            .padding(.bottom, 12)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .background(Color("Page"))
            // A long verse fades where more of it follows.
            .overlay(alignment: .top) {
                LinearGradient(colors: [Color("Page").opacity(0), Color("Page")], startPoint: .top, endPoint: .bottom).frame(height: 24).offset(y: -24).allowsHitTesting(false)
            }
            // They come with the verse, not before it.
            .opacity(cut == nil ? 0 : 1)
            .accessibilityHidden(cut == nil)
        }
        .navigationTitle(app.atlas.label(verse))
        .navigationBarTitleDisplayMode(.inline)
        .presentationDragIndicator(.visible)
        .task {
            // Without its lines a poem is still its words.
            let p = app.atlas.place(of: verse), book = try? await TextStore.shared.book(app.atlas.books[p.book].osis)
            let made = ByHeart(app.atlas.bsb[verse], book?.chapters[p.chapter - 1][app.atlas.number(of: verse) - 1].lines ?? [])
            order = ByHeart.hidingOrder(made.words, verse: verse)
            // A verse that has come back starts with every word hidden.
            round = (mine.kept.learning[id]?.step ?? 0) > 0 ? .max : 0
            cut = made
        }
    }

    private func say(_ now: Int, _ last: Int) -> String {
        if let back { return "\(back.had ? "Well done." : "That is all right. It takes time.") It comes back \(MineDays.words(back.day, today: mine.today))." }
        if checking { return "Did you have it?" }
        if now == 0 { return "Read it out loud, once or twice." }
        return now == last ? "Now all of it, out loud. Tap a blank if you are stuck." : "Say it out loud. Tap a blank to see the word."
    }

    private func dots(_ now: Int, _ count: Int) -> some View {
        HStack(spacing: 8) {
            ForEach(0..<count, id: \.self) { i in
                Circle().strokeBorder(Color.accentColor).background { if i <= now { Circle().fill(Color.accentColor) } }.frame(width: 8, height: 8)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(now + 1) of \(count)")
    }

    @ViewBuilder private func keys(_ now: Int, _ last: Int) -> some View {
        if back != nil {
            main(next.map { "Next: \(app.atlas.label($0))" } ?? "Done", done)
            second("Practice again") {
                back = nil
                checking = false
                to(0)
            }
        } else if checking {
            main("I had it") { finish(true) }
            second("Not yet") { finish(false) }
        } else {
            if now == last {
                main("Check it") {
                    checking = true
                    toTheTop()
                }
            } else {
                main(now == 0 ? "Hide a few words" : now == last - 1 ? "Hide them all" : "Hide more words") {
                    // The first blanks are where learning begins, so just looking keeps nothing.
                    mine.startLearning(id)
                    to(now + 1)
                }
            }
            // Its place is kept, so that the main key never moves under the thumb.
            second("Show more words") { to(now - 1) }.opacity(now > 0 ? 1 : 0).disabled(now == 0).accessibilityHidden(now == 0)
        }
    }

    private func main(_ name: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(name).frame(maxWidth: .infinity) }.buttonStyle(BigKey(main: true))
    }

    private func second(_ name: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(name).frame(maxWidth: .infinity) }.buttonStyle(BigKey())
    }

    private func to(_ r: Int) {
        withAnimation(still ? nil : .easeInOut(duration: 0.2)) {
            round = r
            peeked = []
        }
        toTheTop()
    }

    /// What to do next is said over the verse, which may be longer than the screen.
    private func toTheTop() {
        spot.scrollTo(edge: .top)
        said = true
    }

    private func finish(_ had: Bool) {
        mine.startLearning(id)
        back = (mine.said(id, byHeart: had), had)
        toTheTop()
    }
}

/// The verse, with some of its words gone. A hidden word keeps its place and its length;
/// only its letters are gone, and a tap shows it.
struct HeartVerse: View {
    let cut: ByHeart
    let hidden: Set<Int>
    let peeked: Set<Int>
    let peek: (Int) -> Void
    @ScaledMetric(relativeTo: .body) private var step: CGFloat = 22
    @ScaledMetric(relativeTo: .body) private var space: CGFloat = 5.5

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(cut.lines.indices, id: \.self) { i in
                let line = cut.lines[i]
                if line.isTitle {
                    Text(line.pieces.map(\.text).joined()).italic().scripture(scale: 0.85).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true).accessibilityHidden(true)
                } else {
                    RunsOn(space: space) { ForEach(Self.runs(line)) { run($0) } }.padding(.leading, line.isIndented ? step : 0)
                }
            }
        }
        // Read as a whole first; then each blank is a key of its own, where it stands.
        .background { Color.clear.accessibilityElement().accessibilityLabel(spoken).accessibilitySortPriority(1) }
        .accessibilityElement(children: .contain)
    }

    /// What stands between two spaces: a word and the marks on it, never parted at a line's end.
    struct Run: Identifiable {
        let id: Int
        var pieces: [ByHeart.Piece]
    }

    static func runs(_ line: ByHeart.Line) -> [Run] {
        var out = [Run(id: 0, pieces: [])]
        for p in line.pieces {
            guard p.word == nil else {
                out[out.count - 1].pieces.append(p)
                continue
            }
            for (i, part) in p.text.split(separator: " ", omittingEmptySubsequences: false).enumerated() {
                if i > 0 { out.append(Run(id: out.count, pieces: [])) }
                if !part.isEmpty { out[out.count - 1].pieces.append(.init(text: String(part), word: nil)) }
            }
        }
        return out.filter { !$0.pieces.isEmpty }
    }

    private func run(_ r: Run) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            ForEach(r.pieces.indices, id: \.self) { i in
                let p = r.pieces[i]
                if let w = p.word, hidden.contains(w) { blank(p.text, w) } else { Text(p.text).scripture(scale: 1.1).foregroundStyle(Color("Ink")).accessibilityHidden(true) }
            }
        }
    }

    private func blank(_ text: String, _ w: Int) -> some View {
        let seen = peeked.contains(w)
        return Button { peek(w) } label: {
            Text(text).scripture(scale: 1.1)
                .foregroundStyle(seen ? Color.accentColor : .clear)
                .background { if !seen { RoundedRectangle(cornerRadius: 3).fill(Color("AccentSoft")) } }
                .overlay(alignment: .bottom) { Rectangle().fill(seen ? Color.accentColor : Color("Muted")).frame(height: 2) }
                // A short word is a small thing to hit.
                .contentShape(Rectangle().inset(by: -5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(seen ? text : name(w))
        .accessibilityHint(seen ? "Hides it again" : "Shows it")
    }

    private func isBlank(_ p: ByHeart.Piece) -> Bool { p.word.map { hidden.contains($0) && !peeked.contains($0) } ?? false }

    private var spoken: String { cut.lines.map { $0.pieces.map { isBlank($0) ? "blank" : $0.text }.joined() }.joined(separator: " ") }

    /// A blank by the word before it.
    private func name(_ w: Int) -> String {
        let before = cut.lines.flatMap(\.pieces).last { $0.word.map { $0 < w } == true && !isBlank($0) }
        return before.map { "Hidden word, after \($0.text)" } ?? "Hidden word"
    }
}

/// Words side by side, a space apart, that run on to the next line as they do in a book.
private struct RunsOn: Layout {
    let space: CGFloat

    private func place(_ width: CGFloat, _ subviews: Subviews, _ put: (Int, CGPoint, CGSize) -> Void) -> CGSize {
        var x: CGFloat = 0, y: CGFloat = 0, tall: CGFloat = 0, wide: CGFloat = 0
        for (i, s) in subviews.enumerated() {
            let size = s.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width {
                x = 0
                y += tall + space * 1.8
                tall = 0
            }
            put(i, CGPoint(x: x, y: y), size)
            x += size.width + space
            wide = max(wide, x - space)
            tall = max(tall, size.height)
        }
        return CGSize(width: min(wide, width), height: y + tall)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(proposal.width ?? .infinity, subviews) { _, _, _ in }
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        _ = place(bounds.width, subviews) { i, p, size in subviews[i].place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: ProposedViewSize(size)) }
    }
}
