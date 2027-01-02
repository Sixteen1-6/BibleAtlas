// Deeper into the lit link, from the card on the links screen: why the two are
// linked, and other roads between them. Both open over the links, in a sheet, so the
// map stays as it is; a verse that is followed from them leads back to them.

import SwiftUI

/// Where the reader is in the pages over a verse's links.
@MainActor @Observable final class LinkWalk {
    enum Page { case why, roads }
    let page: Page
    let link: Link
    var way = Way()
    /// The reader's own verse, which every road to another verse starts from.
    let verse: Int
    // The roads, and what they were asked between.
    var from: Int
    var to: Int
    var least = 5
    var found: RoadsFound?
    /// The verse a road was walked to.
    var stops: [Road: Int] = [:]

    init(_ page: Page, from verse: Int, _ link: Link) {
        self.page = page
        self.link = link
        self.verse = verse
        from = verse
        to = link.verse
    }
}

/// The two keys under a lit link's words, from Study on, as on the site.
struct LinkDeeper: View {
    let verse: Int
    let lit: Link?
    @Environment(AppModel.self) private var app
    @State private var walk: LinkWalk?

    var body: some View {
        if app.depth >= .study {
            HStack(spacing: 8) {
                key("Why linked", "Shows the words the two verses share", .why)
                key("Paths", "Finds chains of links that join two verses", .roads)
            }
            .disabled(lit == nil)
            .sheet(isPresented: Binding { walk != nil } set: { if !$0 { walk = nil } }) {
                if let walk { LinkSheet(verse: verse, walk: walk) { follow($0) } }
            }
            .onAppear { takeUp() }
            .onChange(of: app.tab) { if app.tab == .links { takeUp() } }
        }
    }

    private func key(_ name: String, _ hint: String, _ page: LinkWalk.Page) -> some View {
        Button {
            guard let lit else { return }
            walk = LinkWalk(page, from: verse, lit)
            app.used(page == .why ? "why" : "path")
        } label: { Text(name).frame(maxWidth: .infinity) }
            .buttonStyle(SmallKey())
            .accessibilityHint(hint)
    }

    /// The pages as they were left, once the way back leads here again.
    private func takeUp() {
        guard let had = app.walks.removeValue(forKey: verse), app.trail.count < had.trail else { return }
        walk = had.walk
    }

    private func follow(_ v: Int) {
        let had = walk
        walk = nil
        // The way back lights the same link.
        app.stays[verse, default: .init()].link = had?.link.verse
        app.open(verse: v)
        // The verse itself has no way back of its own: its Links lead here again.
        if let had { app.walks[verse] = (had, app.trail.count + (v == verse ? 1 : 0)) }
    }
}

/// A key a step quieter than BigKey, still as tall as a thumb needs.
struct SmallKey: ButtonStyle {
    @Environment(\.isEnabled) private var on
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Capsule().strokeBorder(Color("Hairline")))
            .opacity(on ? (configuration.isPressed ? 0.6 : 1) : 0.35)
            .contentShape(Capsule())
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

private struct LinkSheet: View {
    let verse: Int
    @Bindable var walk: LinkWalk
    let follow: @MainActor (Int) -> Void

    var body: some View {
        NavigationStack(path: $walk.way.path) {
            Group {
                switch walk.page {
                case .why: WhyLinkedPage(verse: verse, link: walk.link)
                case .roads: RoadsPage(walk: walk)
                }
            }
            .environment(\.steps, StepKeys(way: $walk.way, left: walk.way.left.start))
            .background { SwipesBack() }
            .navigationDestination(for: VerseStep.self) { StepPage(step: $0, verse: verse, way: $walk.way) }
        }
        .environment(\.followVerse, Taken(follow))
        .environment(walk)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color("Page"))
    }
}

/// A passage in a card. A tap opens it in its chapter, unless it is the verse the reader is on.
struct FollowPassage: View {
    let verse: Int
    var span = 1
    @Environment(AppModel.self) private var app
    @Environment(\.followVerse) private var follow

    var body: some View {
        if verse == app.focus { face(leads: false).accessibilityElement(children: .combine) } else {
            Button { app.open(verse: verse, or: follow) } label: { face(leads: true).contentShape(RoundedRectangle(cornerRadius: 18)) }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens it in its chapter")
        }
    }

    private func face(leads: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(app.atlas.label(verse, span: span)).font(.headline).foregroundStyle(Color(leads ? "LinkBlue" : "Ink"))
                if leads {
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true)
                }
            }
            Text(VerseLinks.words(Link(verse: verse, span: span, votes: 1), in: app.atlas)).scripture(scale: 0.9).foregroundStyle(Color("Ink"))
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .noteCard()
    }
}

// MARK: Why two verses are linked

struct WhyLinkedPage: View {
    let verse: Int
    let link: Link
    @Environment(AppModel.self) private var app
    @State private var shared: SharedWords?

    var body: some View {
        WordFrame(title: "Why these are linked") {
            FollowPassage(verse: verse)
            // A passage that only its kind names, such as the same event told again, has none.
            if link.votes > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "link").font(.footnote.weight(.semibold)).accessibilityHidden(true)
                    Text("\(SharedWords.votes(link.votes)) for \(link.voted.map { "the link to \(app.atlas.label(link.verse, span: $0))" } ?? "this link")").font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(Color.accentColor)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
            FollowPassage(verse: link.verse, span: link.span)
            if let s = shared {
                if s.pairs.isEmpty {
                    Text(s.crosses ? "The Septuagint is not known to translate a less common word of one with a word of the other."
                        : "They share no less common word in the \(app.atlas.books[Int(app.atlas.verseBook[verse])].isOldTestament ? "Hebrew" : "Greek").")
                        .font(.body).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                } else {
                    HeadingPiece(s.crosses ? "The words behind both" : "Words in both")
                    ForEach(s.pairs, id: \.self) { SharedPair(pair: $0, isFirst: $0 == s.pairs[0], from: verse, to: link.verse) }
                    if s.crosses { HintPiece(SharedWords.note) }
                }
                Credit("\(link.votes > 0 ? "\(SharedWords.votesNote) " : "")\(SharedWords.credit)\(s.crosses && !s.pairs.isEmpty ? " \(SharedWords.bridgeCredit)" : "")")
            }
        }
        .task { shared = await SharedWords.of(verse, link.verse, in: app.atlas) }
    }
}

/// A word of both verses, or a Hebrew word and the Greek one it is sometimes translated with. Each opens its study.
struct SharedPair: View {
    let pair: SharedWords.Pair
    var isFirst = true
    let from: Int
    let to: Int
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if pair.isBridge {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { chip(pair.one); arc; chip(pair.other) }
                    VStack(alignment: .leading, spacing: 8) { chip(pair.one); chip(pair.other) }
                }
                Text(SharedWords.says(pair, first: isFirst, in: app.atlas)).font(.body).foregroundStyle(Color("Ink"))
                    .fixedSize(horizontal: false, vertical: true)
            } else { chip(pair.one) }
            if !pair.here.isEmpty, !pair.there.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(app.atlas.label(from)): “\(pair.here)”")
                    Text("\(app.atlas.label(to)): “\(pair.there)”")
                }
                .font(.subheadline).foregroundStyle(Color("Muted"))
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .noteCard()
    }

    private var arc: some View {
        Path { p in
            p.move(to: CGPoint(x: 3, y: 14))
            p.addCurve(to: CGPoint(x: 31, y: 14), control1: CGPoint(x: 9, y: 1), control2: CGPoint(x: 25, y: 1))
        }
        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        .frame(width: 34, height: 16)
        .accessibilityHidden(true)
    }

    private func chip(_ r: Int) -> some View { WordChip(root: r) }
}

/// A word and its meaning, as a key to its study.
struct WordChip: View {
    let root: Int
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationLink(value: VerseStep.deeper(.study(WordAt(root: root)))) {
            WordAndMeaning(root: root, gap: 7, meaning: .subheadline)
            .lineLimit(2)
            .foregroundStyle(Color("Ink"))
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .frame(minHeight: 44)
            .background(Capsule().fill(Color("AccentSoft")))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens its study")
    }
}
