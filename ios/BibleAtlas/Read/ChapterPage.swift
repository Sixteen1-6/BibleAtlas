// One chapter, a verse to a block as on the site, its poetry set in lines.

import SwiftUI

/// What is lit on a page. Read only by the glow behind each verse, so the
/// chapter's text is not drawn again as the reading goes on.
@MainActor @Observable
final class PageLight {
    /// The verse the reader came to see.
    var arrived: Int?
    /// The verse being read aloud.
    var said: Int?
    /// The verses wholly in view.
    @ObservationIgnored var inView: [Int] = []
    /// The first of them, or the last there was while one long verse fills the page.
    @ObservationIgnored var top: Int?
    /// Until when the reader's own scrolling is left alone.
    @ObservationIgnored var freeUntil = Date.distantPast
    @ObservationIgnored var fade: Task<Void, Never>?
}

/// The books last on the page, at hand without waiting, so that turning a
/// chapter never shows an empty page first.
@MainActor private enum Kept {
    static var books: [(Int, BookText)] = []
    static func book(_ b: Int) -> BookText? { books.first { $0.0 == b }?.1 }
    static func keep(_ b: Int, _ t: BookText) {
        books.removeAll { $0.0 == b }
        books.append((b, t))
        if books.count > 3 { books.removeFirst() }
    }
}

struct ChapterPage: View {
    let place: Place
    @Environment(AppModel.self) private var app
    @State private var light = PageLight()
    @State private var text: BookText?
    /// The book's poetry could not be read: the words are shown without it.
    @State private var plain = false
    @AccessibilityFocusState private var heard: Int?

    private var atlas: Atlas { app.atlas }

    var body: some View {
        let range = atlas.verses(in: place)
        let book = text ?? Kept.book(place.book)
        let rows = book?.chapters[place.chapter - 1]
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ChapterHead(place: place)
                    if rows != nil || plain {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(range, id: \.self) { v in
                                let i = v - range.lowerBound
                                VerseRow(verse: v, number: i + 1, english: atlas.bsb[v], lines: rows?[i].lines ?? [], light: light)
                                    .accessibilityFocused($heard, equals: v)
                            }
                            // Inside, so that it keeps clear of the last verse when the page
                            // opens partway down and the heights above are still guesses.
                            NextChapter(place: place)
                        }
                        .scrollTargetLayout()
                    }
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.9) { seen in
                light.inView = seen
                if let first = seen.min() {
                    light.top = first
                    if app.place == place { app.top = first }
                }
            }
            .onScrollPhaseChange { was, phase in
                if phase == .idle, app.place == place { app.keepTop() }
                // The wait is counted from when the finger and the page have come to rest.
                if phase == .interacting || phase == .decelerating {
                    light.freeUntil = .distantFuture
                } else if was == .interacting || was == .decelerating {
                    light.freeUntil = .now + 8
                }
            }
            .background { Guide(place: place, range: range, light: light, ready: rows != nil || plain, proxy: proxy) { heard = $0 } }
        }
        .background(Color("Page"))
        .task {
            do {
                text = try await Self.load(place.book, atlas)
            } catch { plain = true }
            // A swipe into the next book must find its words ready too.
            for step in [1, -1] {
                if let next = atlas.chapter(place, step: step), next.book != place.book { _ = try? await Self.load(next.book, atlas) }
            }
        }
    }

    private static func load(_ b: Int, _ atlas: Atlas) async throws -> BookText {
        if let t = Kept.book(b) { return t }
        let t = try await TextStore.shared.book(atlas.books[b].osis)
        Kept.keep(b, t)
        return t
    }
}

private struct ChapterHead: View {
    let place: Place
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var isLargeType
    /// Read once: taking the line away under a tap would move the page.
    @State private var hint = !UserDefaults.standard.bool(forKey: VerseRow.tapped)

    var body: some View {
        // Beside very large words the button would have no room for its own.
        let across = isLargeType ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        across {
            VStack(alignment: .leading, spacing: 2) {
                Text(app.atlas.title(place))
                    .font(.largeTitle.weight(.semibold)).fontDesign(.serif)
                    .foregroundStyle(Color("Ink"))
                    .accessibilityAddTraits(.isHeader)
                Text("Berean Standard Bible").font(.footnote).foregroundStyle(Color("Muted"))
                // Nothing else on the page says so. Gone for good once one was tapped.
                if hint {
                    Text("Tap a verse to see what it is linked to.").font(.subheadline).foregroundStyle(Color("Muted")).padding(.top, 8)
                }
            }
            if !isLargeType { Spacer(minLength: 0) }
            ListenButton(place: place)
        }
        .padding(.top, 20)
        .padding(.bottom, 18)
    }
}

private struct NextChapter: View {
    let place: Place
    @Environment(AppModel.self) private var app

    var body: some View {
        if let next = app.atlas.chapter(place, step: 1) {
            Button {
                app.open(next)
                AccessibilityNotification.ScreenChanged().post()
            } label: {
                HStack(spacing: 6) {
                    Text(app.atlas.title(next))
                    Image(systemName: "chevron.right").imageScale(.small)
                }
                .font(.body.weight(.medium))
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 20)
                .frame(minHeight: 48)
                .background(Capsule().strokeBorder(Color("Hairline")))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Next chapter, \(app.atlas.title(next))")
            .frame(maxWidth: .infinity)
            .padding(.top, 28)
            .padding(.bottom, 36)
        } else {
            Color.clear.frame(height: 36)
        }
    }
}

struct VerseRow: View {
    let verse: Int
    let number: Int
    let english: String
    let lines: [PoetryLine]
    let light: PageLight
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var gutter: CGFloat = 23

    var body: some View {
        Button(action: open) {
            Group {
                if typeSize.isAccessibilitySize {
                    // Beside very large words the number's column would take a third of the page.
                    VStack(alignment: .leading, spacing: 2) { count; words }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        count.frame(width: gutter, alignment: .leading)
                        words
                    }
                }
            }
            .padding(.vertical, 6)
        }
        .buttonStyle(RowStyle())
        .background { VerseGlow(verse: verse, light: light) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Verse \(number). \(english.isEmpty ? omittedVerse : english)")
        .accessibilityHint("Opens its links, themes and original words")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
    }

    static let tapped = "tappedVerse"

    private func open() {
        app.sheet = .verse(verse)
        if !UserDefaults.standard.bool(forKey: Self.tapped) { UserDefaults.standard.set(true, forKey: Self.tapped) }
    }

    private var count: some View {
        Text("\(number)")
            .font(.caption.weight(.semibold)).monospacedDigit()
            .foregroundStyle(Color.accentColor)
            .lineLimit(1).fixedSize()
    }

    @ViewBuilder private var words: some View {
        if english.isEmpty {
            Text(omittedVerse).scripture(scale: 0.85).foregroundStyle(Color("Muted"))
        } else if lines.isEmpty {
            Text(english).scripture().foregroundStyle(Color("Ink"))
        } else {
            VerseLines(lines: setLines(english, lines))
        }
    }
}

/// Poetry in the BSB's own lines: one set a step in, a refrain such as "Selah"
/// further in, a psalm's title in italics, and a gap where a stanza starts.
struct VerseLines: View {
    let lines: [SetLine]
    var scale: CGFloat = 1
    @ScaledMetric(relativeTo: .body) private var step: CGFloat = 22

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(lines.indices, id: \.self) { i in
                let l = lines[i]
                Text(l.text.trimmingCharacters(in: .whitespaces))
                    .italic(l.kind == .title)
                    .scripture(scale: scale)
                    .foregroundStyle(Color(l.kind == .title ? "Muted" : "Ink"))
                    .padding(.leading, l.kind == .indent ? step : l.kind == .refrain ? step * 2 : 0)
                    .padding(.top, i > 0 && (l.gap || lines[i - 1].kind == .title) ? 12 : 0)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct VerseGlow: View {
    let verse: Int
    let light: PageLight
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let lit = light.arrived == verse || light.said == verse || app.sheet == .verse(verse)
        RoundedRectangle(cornerRadius: 10)
            .fill(Color("AccentSoft"))
            .padding(.horizontal, -10)
            .opacity(lit ? 1 : 0)
            .animation(still ? nil : .easeInOut(duration: 0.35), value: lit)
    }
}

/// Brings verses into view: the one the reader came for, and the one being
/// read aloud. Draws nothing, so a change here draws nothing else again.
private struct Guide: View {
    let place: Place
    let range: Range<Int>
    let light: PageLight
    let ready: Bool
    let proxy: ScrollViewProxy
    let focus: (Int) -> Void
    @Environment(AppModel.self) private var app
    @Environment(Player.self) private var player
    @Environment(\.accessibilityReduceMotion) private var still

    private struct Reading: Equatable {
        let verse: Int?
        let playing: Bool
        let ready: Bool
    }
    private struct Arrival: Equatable {
        let at: AppModel.Arrival?
        let ready: Bool
    }
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var isLargeType
    @Environment(\.verticalSizeClass) private var height
    @AppStorage(TextSize.key) private var step = TextSize.normal

    /// A verse may be longer than the screen. Then its start goes to the top;
    /// any other lines up a little way down, with what comes before it.
    private func spot(_ y: Double) -> UnitPoint { isLargeType || height == .compact || step > 4 ? .top : UnitPoint(x: 0.5, y: y) }

    var body: some View {
        let number = player.now == place ? player.verse : nil
        let said = number.map { range.lowerBound + $0 - 1 }.flatMap { range.contains($0) ? $0 : nil }
        let arrival = app.place == place ? app.arrival.flatMap { range.contains($0.verse) ? $0 : nil } : nil
        Color.clear
            .onChange(of: Arrival(at: arrival, ready: ready), initial: true) { _, now in
                if now.ready, let a = now.at { arrive(a) }
            }
            // A page swiped to may have been in place, and scrolled, before.
            .onChange(of: app.place == place) { _, here in
                if here, let top = light.top { app.top = top }
            }
            .onChange(of: Reading(verse: said, playing: player.playing, ready: ready), initial: true) { _, now in
                if light.said != now.verse { light.said = now.verse }
                if now.ready, now.playing, let v = now.verse { follow(v) }
            }
    }

    private func arrive(_ a: AppModel.Arrival) {
        let v = a.verse
        light.freeUntil = .now + 8
        light.fade?.cancel()
        light.arrived = a.quiet ? nil : v
        light.fade = Task {
            // The rows have no size until the page is laid out, and their heights are
            // guesses until they are drawn: go there, then go again once they are known.
            for wait in [0, 60, 200] {
                try? await Task.sleep(for: .milliseconds(wait))
                // Another verse was asked for meanwhile: leave the page to it.
                if Task.isCancelled { return }
                proxy.scrollTo(v, anchor: a.quiet ? .top : spot(0.2))
            }
            app.arrived(at: a)
            focus(v)
            try? await Task.sleep(for: .seconds(2.6))
            if !Task.isCancelled { light.arrived = nil }
        }
    }

    private func follow(_ v: Int) {
        guard Date.now >= light.freeUntil else { return }
        // A chapter that has only just come up starts with its title in view.
        if v == range.lowerBound, light.inView.isEmpty { return }
        // Already in view, with more of the chapter under it: leave the page still.
        if light.inView.contains(v), v != light.inView.max() { return }
        withAnimation(still ? nil : .easeInOut(duration: 0.45)) { proxy.scrollTo(v, anchor: spot(0.14)) }
    }
}
