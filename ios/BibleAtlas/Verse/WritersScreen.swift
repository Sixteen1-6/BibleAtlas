// What Christians have written about a verse: the verse above, and one writer
// to a card under the thumb, oldest first. Closed until the commentary notice
// has been finished once. Never shown as the app's own words, or as Scripture.

import SwiftUI

struct WritersScreen: View {
    let verse: Int
    @Environment(AppModel.self) private var app
    @Environment(\.verticalSizeClass) private var tall
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var got: Found?
    @State private var tries = 0
    @State private var asking = false
    @State private var sheet: WriterSheet?
    /// What to do once an open sheet has gone.
    @State private var after: (() -> Void)?
    /// The writer whose card is up.
    @State private var at: Int?
    @AccessibilityFocusState private var spoken: Int?

    /// What there is for a verse, so that one verse never shows another's.
    private struct Found {
        let verse: Int
        var line = ""
        var cards: [WriterCard]?
        var failed = false
    }

    private struct Need: Equatable {
        let verse: Int, isOpen: Bool, tries: Int
    }

    private var found: Found? { got?.verse == verse ? got : nil }
    private var isOpen: Bool { Commentary.shared.isOpen }

    var body: some View {
        let side = tall == .compact
        HeadAndCard(side: side) {
            head
            Group {
                if !isOpen { closed } else if let cards = found?.cards, !cards.isEmpty { pager(cards) } else { waiting }
            }
        }
        .background(Color("Page").ignoresSafeArea())
        .task(id: Need(verse: verse, isOpen: isOpen, tries: tries)) { await load() }
        // Another key of the verse can lead here to one writer.
        .onChange(of: app.tab) { if app.tab == .writers { turnToNamed() } }
        .sheet(item: $sheet, onDismiss: { after?(); after = nil }) { s in
            Group {
                switch s {
                case .whole(let w): if let c = found?.cards?.first(where: { $0.id == w }) { WriterPage(card: c, place: app.atlas.label(verse)) }
                case .book(let w): WriterBookPage(shelf: WriterWork.all[w].shelf)
                case .about:
                    WritersAbout(verse: verse) { asking in
                        after = { if asking { ask() } else { Commentary.shared.close() } }
                        sheet = nil
                    }
                }
            }
            .environment(\.openURL, opener)
        }
        .commentaryNotice(isPresented: $asking) { finished in
            // VoiceOver goes on at the start of what was asked for.
            if finished { spoken = found?.cards?.first?.id }
        }
        .environment(\.openURL, opener)
    }

    private func ask() { asking = true }

    /// A verse named in a note opens that verse; anything else is a page elsewhere.
    private var opener: OpenURLAction {
        OpenURLAction { url in
            guard let v = WriterText.verse(url) else { return .systemAction }
            let go = {
                app.stays[verse, default: .init()].writer = at
                app.open(verse: v)
            }
            if sheet == nil { go() } else {
                after = go
                sheet = nil
            }
            return .handled
        }
    }

    private func load() async {
        let v = verse, atlas = app.atlas
        if found == nil {
            let line = await Task.detached(priority: .userInitiated) { (try? WriterShelf.shared.index())?.line(on: v, book: Int(atlas.verseBook[v])) ?? "" }.value
            guard !Task.isCancelled else { return }
            got = Found(verse: v, line: line)
            at = nil
        }
        guard isOpen, found?.cards == nil else { return }
        let cards = await Task.detached(priority: .userInitiated) { try? await WriterShelf.shared.cards(v, in: atlas) }.value
        guard !Task.isCancelled, got?.verse == v else { return }
        got?.failed = cards == nil
        got?.cards = cards
        at = cards?.first?.id
        turnToNamed()
    }

    /// The writer whose words led to another verse, or whose whole note was asked for.
    private func turnToNamed() {
        guard let cards = found?.cards, let named = app.stays[verse]?.writer else { return }
        app.stays[verse]?.writer = nil
        if cards.contains(where: { $0.id == named }) { at = named }
    }

    // MARK: The verse

    private var head: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text(app.atlas.label(verse))
                    .font(.system(.title, design: .serif, weight: .bold))
                    .foregroundStyle(Color("Ink"))
                    .accessibilityAddTraits(.isHeader)
                let text = app.atlas.bsb[verse]
                Text(text.isEmpty ? omittedVerse : text)
                    .scripture(scale: 0.8)
                    .foregroundStyle(Color(text.isEmpty ? "Muted" : "Ink"))
                Text("What Christians have written about this verse, oldest first. Their words, not Scripture.")
                    .font(.footnote)
                    .foregroundStyle(Color("Muted"))
                    .padding(.top, 6)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 560, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, alignment: tall == .compact ? .leading : .center)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    // MARK: Before the notice

    private var closed: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let line = found?.line, !line.isEmpty {
                let who = Text("\(line.prefix(1).uppercased())\(line.dropFirst()) wrote about \(app.atlas.label(verse)).")
                    .scripture(scale: 0.9)
                    .foregroundStyle(Color("Ink"))
                    .fixedSize(horizontal: false, vertical: true)
                // The largest text scrolls, so that the key is always there.
                ViewThatFits(in: .vertical) { who; ScrollView { who } }
            }
            Button { ask() } label: { Text("Show what they wrote").frame(maxWidth: .infinity) }
                .buttonStyle(BigKey(main: true))
            QuietKey("Sources, and how these are chosen") { sheet = .about }
        }
        .bottomCard()
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    // MARK: The writers

    @ViewBuilder private var waiting: some View {
        if let found, found.failed || found.cards != nil {
            VStack(alignment: .leading, spacing: 14) {
                Text(found.failed ? "What they wrote could not be opened." : "None of these writers has a note on this verse.").foregroundStyle(Color("Ink"))
                if found.failed {
                    Button { tries += 1 } label: { Text("Try again").frame(maxWidth: .infinity) }.buttonStyle(BigKey(main: true))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .bottomCard()
            .frame(maxHeight: .infinity, alignment: .bottom)
        } else {
            // A blink: an empty card, where the first one is about to be.
            WriterFace { Color.clear }
                .padding(.leading, 12)
                .padding(.trailing, 26)
                .padding(.bottom, 12)
                .accessibilityLabel("Loading what they wrote")
        }
    }

    private func pager(_ cards: [WriterCard]) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 8) {
                ForEach(cards) { c in
                    let k = cards.firstIndex { $0.id == c.id } ?? 0
                    WriterFace { card(c, k, cards) }
                        .containerRelativeFrame(.horizontal)
                        .accessibilityElement(children: .contain)
                        // Only the card that is up is read out.
                        .accessibilityHidden(true, isEnabled: c.id != (at ?? cards.first?.id))
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.leading, 12, for: .scrollContent)
        .contentMargins(.trailing, cards.count > 1 ? 26 : 12, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        .scrollPosition(id: $at, anchor: .leading)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .mask {
            // On its side, the cards go behind the verse rather than over it.
            HStack(spacing: 0) {
                if tall == .compact { LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 12) }
                Color.black
            }
            .padding(.vertical, -40)
            .padding(.trailing, -100)
        }
        .padding(.bottom, 12)
    }

    private func card(_ c: WriterCard, _ k: Int, _ cards: [WriterCard]) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    WriterHead(card: c).accessibilityFocused($spoken, equals: c.id)
                    WriterLines(lines: c.folded) { sheet = .whole(c.id) }
                    WriterFoot(hasBook: c.book != nil) { sheet = .book(c.id) } about: { sheet = .about } notice: { ask() }
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
            }
            .overlay(alignment: .bottom) {
                // The words run on: they fade, never stop short.
                LinearGradient(colors: [Color("Surface").opacity(0), Color("Surface")], startPoint: .top, endPoint: .bottom)
                    .frame(height: 22).allowsHitTesting(false)
            }
            if c.isFolded {
                Button { sheet = .whole(c.id) } label: { Text("Read all").frame(maxWidth: .infinity) }
                    .buttonStyle(BigKey())
                    .accessibilityHint("Everything \(c.name) wrote here, in full")
                    .padding(.horizontal, 20)
                    .padding(.top, 6)
            }
            if cards.count > 1 {
                WriterDots(k: k, names: cards.map(\.name)) { step in
                    let next = min(max(k + step, 0), cards.count - 1)
                    guard next != k else { return }
                    withAnimation(still ? nil : .snappy) { at = cards[next].id }
                    // Once it is there to be read.
                    Task {
                        try? await Task.sleep(for: .milliseconds(400))
                        spoken = cards[next].id
                    }
                }
            } else {
                Color.clear.frame(height: 16)
            }
        }
    }
}

enum WriterSheet: Identifiable {
    /// By work: its words in full, and what the book is.
    case whole(Int), book(Int)
    case about
    var id: String {
        switch self {
        case .whole(let w): "whole\(w)"
        case .book(let w): "book\(w)"
        case .about: "about"
        }
    }
}

/// The verse above and the card below; side by side with the phone on its
/// side. The verse takes what it needs, up to a share, and scrolls past that.
private struct HeadAndCard: Layout {
    let side: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        if side {
            let w = b.width * 0.4
            subviews[0].place(at: b.origin, proposal: ProposedViewSize(width: w, height: b.height))
            subviews[1].place(at: CGPoint(x: b.minX + w, y: b.minY + 8), proposal: ProposedViewSize(width: b.width - w, height: b.height - 8))
        } else {
            let h = min(subviews[0].sizeThatFits(ProposedViewSize(width: b.width, height: nil)).height, b.height * 0.38)
            subviews[0].place(at: b.origin, proposal: ProposedViewSize(width: b.width, height: h))
            subviews[1].place(at: CGPoint(x: b.minX, y: b.minY + h), proposal: ProposedViewSize(width: b.width, height: b.height - h))
        }
    }
}

/// A card that fills its place, in the shape of bottomCard().
private struct WriterFace<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 24).fill(Color("Surface")).shadow(color: .black.opacity(0.1), radius: 12, y: 6))
            .clipShape(RoundedRectangle(cornerRadius: 24).inset(by: -30))
    }
}

/// Where the reader is among the writers. A swipe turns the cards; VoiceOver
/// and Switch Control get keys as well.
private struct WriterDots: View {
    let k: Int
    let names: [String]
    let step: (Int) -> Void
    @Environment(\.accessibilityVoiceOverEnabled) private var voice
    @Environment(\.accessibilitySwitchControlEnabled) private var switches

    var body: some View {
        HStack(spacing: 0) {
            if voice || switches { key("chevron.left", "Earlier writer", -1).disabled(k == 0) }
            HStack(spacing: 6) {
                ForEach(names.indices, id: \.self) { i in
                    Capsule().fill(i == k ? Color.accentColor : Color("Muted").opacity(0.3)).frame(width: i == k ? 20 : 8, height: 8)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 40)
            .accessibilityElement()
            .accessibilityLabel("Writer")
            .accessibilityValue("\(k + 1) of \(names.count), \(names[k])")
            .accessibilityAdjustableAction { step($0 == .increment ? 1 : -1) }
            if voice || switches { key("chevron.right", "Later writer", 1).disabled(k == names.count - 1) }
        }
        .padding(.horizontal, 12)
    }

    private func key(_ icon: String, _ name: String, _ by: Int) -> some View {
        Button { step(by) } label: { Image(systemName: icon).font(.body.weight(.semibold)).frame(width: 48, height: 44).contentShape(Rectangle()) }
            .accessibilityLabel(name)
    }
}
