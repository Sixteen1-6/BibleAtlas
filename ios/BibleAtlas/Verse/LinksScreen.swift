// What a verse is linked to: the map above, and the lit link's words in the
// card. A thumb sliding anywhere on the map lights one link after another.

import SwiftUI

/// The links a verse's screen steps through.
enum VerseLinks {
    /// How many are lit, strongest first, before the rest are asked for. At
    /// Simple as many as the site's map names, at Study as many as its list
    /// opens on, and at Deep every one.
    static func first(_ depth: Depth) -> Int {
        switch depth {
        case .simple: 14
        case .study: 40
        case .deep: .max
        }
    }

    /// The strongest `count`, and those of a kind however strong, in Bible order, and
    /// where the strongest of all is among them.
    static func steps(_ all: [Link], _ count: Int, kinds: [Int: LinkKind] = [:]) -> (links: [Link], strongest: Int) {
        let links = all.enumerated().filter { $0.offset < count || kinds[$0.element.verse] != nil }.map(\.element).sorted { $0.verse < $1.verse }
        return (links, links.firstIndex { $0.verse == all.first?.verse } ?? 0)
    }

    /// Every link of a verse, strongest first, then the passages that only its kinds name
    /// (where the same thing is told again is often no cross-reference). A passage of a
    /// kind is whole: "Mark 2:1–12", not its first verse.
    static func of(_ v: Int, depth: Depth, in atlas: Atlas) async -> (all: [Link], kinds: [Int: LinkKind]) {
        let found = await LinkKinds.passages(v, depth: depth, in: atlas)
        let list = await Task.detached(priority: .userInitiated) { atlas.links(of: v) }.value
        let spans = Dictionary(uniqueKeysWithValues: found.map { ($0.passage.lowerBound, $0.passage.count) }), linked = Set(list.map(\.verse))
        let all = list.map { l in spans[l.verse].map { $0 <= l.span ? l : Link(verse: l.verse, span: $0, votes: l.votes, voted: l.span) } ?? l }
            + found.filter { !linked.contains($0.passage.lowerBound) }.map { Link(verse: $0.passage.lowerBound, span: $0.passage.count, votes: 0) }
        return (all, Dictionary(uniqueKeysWithValues: found.map { ($0.passage.lowerBound, $0.kind) }))
    }

    /// A passage's words, whole unless it is very long.
    static func words(_ l: Link, in atlas: Atlas) -> String {
        let last = min(l.verse + max(l.span, 1), atlas.n), cut = min(last, l.verse + 12)
        let text = atlas.bsb[l.verse..<cut].filter { !$0.isEmpty }.joined(separator: " ")
        return text.isEmpty ? omittedVerse : cut < last ? text + " …" : text
    }
}

struct LinksScreen: View {
    let verse: Int
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.verticalSizeClass) private var tall
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var isLargeType
    /// Every link of `of`, strongest first; nothing until they are found.
    @State private var all: [Link]?
    @State private var of: Int?
    /// Those with a color of their own: quoted here, the same event and so on.
    @State private var kinds: [Int: LinkKind] = [:]
    @State private var links: [Link] = []
    /// How many are lit before the rest are asked for.
    @State private var few = 0
    @State private var at = 0
    @State private var everything = false
    @State private var grown: CGFloat = 0
    @State private var slide = LinkSlide()
    @State private var ticks = 0
    @GestureState private var down = false

    private var atlas: Atlas { app.atlas }
    private var found: [Link]? { of == verse ? all : nil }
    private var lit: Link? { found != nil && links.indices.contains(at) ? links[at] : nil }

    var body: some View {
        GeometryReader { g in
            if tall == .compact {
                HStack(spacing: 0) {
                    map.padding(.top, 4)
                    VStack(alignment: .leading, spacing: 8) {
                        header.padding(.horizontal, 20).padding(.top, 10)
                        if found?.isEmpty == true { Spacer(minLength: 0) }
                        LinkCard(verse: verse, links: found == nil ? [] : links, kinds: found == nil ? [:] : kinds, fromNew: atlas.isNewTestament(verse), at: at, none: found?.isEmpty == true, room: nil, step: step, read: read)
                    }
                    .frame(width: min(g.size.width * 0.48, 420))
                }
            } else {
                VStack(spacing: 0) {
                    header.padding(.horizontal, 20).padding(.top, 8)
                    map
                    LinkCard(verse: verse, links: found == nil ? [] : links, kinds: found == nil ? [:] : kinds, fromNew: atlas.isNewTestament(verse), at: at, none: found?.isEmpty == true, room: g.size.height, step: step, read: read)
                }
            }
        }
        .background {
            GeometryReader { g in
                LinksSky(line: g.safeAreaInsets.leading + LinksPlan.line).equatable().ignoresSafeArea()
            }
        }
        .sensoryFeedback(.selection, trigger: ticks)
        .task(id: verse) { await find() }
        .onChange(of: NoteReading(depth: app.depth, isOpen: Commentary.shared.isOpen)) { Task { await findAgain() } }
    }

    // MARK: The parts

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(atlas.label(verse))
                .font(.system(.title, design: .serif, weight: .bold))
                .foregroundStyle(MapColor.text)
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            // Beside the map, the largest words of the card need this room.
            if !(tall == .compact && isLargeType) {
                Text(about).accessibilityHidden(true, isEnabled: found == nil).font(.subheadline).foregroundStyle(MapColor.quiet)
                    .lineLimit(isLargeType ? 2 : 1).minimumScaleFactor(0.8)
                    .opacity(found == nil ? 0 : 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var about: String {
        // Until they are found the line keeps its place, unseen, so that the map does not move.
        let n = found?.count ?? .max
        switch n {
        case 0: return "Where it is in the Bible."
        case 1: return "1 linked verse."
        case links.count: return "\(n) linked verses. Slide your thumb to light each one."
        // Those of a kind are lit too, however strong.
        case _ where found != nil && links.count > VerseLinks.first(app.depth): return "\(links.count) of its \(n) links. Slide your thumb to light each one."
        default: return "\(found == nil ? 14 : links.count) strongest links. Slide your thumb to light each one."
        }
    }

    private var map: some View {
        GeometryReader { g in
            let plan = LinksPlan(size: g.size, matthew: atlas.books.first { !$0.isOldTestament }!.start, n: atlas.n)
            let mine = found == nil ? [] : links
            ZStack(alignment: .topLeading) {
                LinksGlow(plan: plan)
                LinksArcs(atlas: atlas, plan: plan, verse: verse, links: mine, kinds: kinds).equatable().opacity(grown >= 1 ? 1 : 0)
                if let lit { LitArc(atlas: atlas, plan: plan, verse: verse, to: lit.verse, kind: kinds[lit.verse], grown: grown) }
                LinksLine(atlas: atlas, plan: plan, links: mine, kinds: kinds).equatable()
                LinksNames(atlas: atlas, plan: plan, verse: verse, lit: lit, kind: lit.flatMap { kinds[$0.verse] }, arrived: grown >= 1)
            }
            .contentShape(Rectangle())
            .gesture(touch(plan))
            .accessibilityElement()
            .accessibilityLabel("Links of \(atlas.label(verse)), on a map of the whole Bible")
            .accessibilityValue(spoken)
            .accessibilityHint(links.count > 1 ? "Swipe up or down to light another link" : "")
            .accessibilityAdjustableAction { way in
                switch way {
                case .increment: step(1)
                case .decrement: step(-1)
                @unknown default: break
                }
            }
            .overlay(alignment: .bottomTrailing) { if links.count > 1 { ThumbRing(down: down) } }
            // Up here a thumb that starts to slide does not meet it.
            .overlay(alignment: .topTrailing) { more }
        }
    }

    private var spoken: String {
        guard found != nil else { return "" }
        guard let lit else { return "No linked verses" }
        return "\(atlas.label(lit.verse, span: lit.span)), \(kinds[lit.verse].map { "\($0.words(fromNew: atlas.isNewTestament(verse))), " } ?? "")\(at + 1) of \(links.count). \(VerseLinks.words(lit, in: atlas))"
    }

    /// The rest of the links, one tap away, as under the site's list.
    @ViewBuilder private var more: some View {
        if let n = found?.count, n > few {
            Button {
                everything.toggle()
                gather(keeping: lit?.verse)
            } label: {
                Text(everything ? "Strongest" : "All \(n)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(MapColor.text)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(MapColor.horizon.opacity(0.9)))
                    .overlay(Capsule().strokeBorder(MapColor.quiet.opacity(0.35)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityLabel(everything ? "Only the strongest links" : "All \(n) links")
            .padding(.trailing, 14)
            .padding(.top, 8)
        }
    }

    // MARK: What a thumb does

    private func touch(_ plan: LinksPlan) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($down) { _, down, _ in down = true }
            .onChanged { d in
                // A touch the phone broke off never says that it ended.
                if slide.start != d.startLocation { slide = LinkSlide(start: d.startLocation) }
                guard lit != nil else { return }
                light(slide.move(to: d.location.y, at: at, of: links.count))
            }
            .onEnded { d in
                if !slide.moved, abs(d.translation.width) < 12, lit != nil, let i = plan.nearest(to: d.location, from: verse, among: links) { light(i) }
                slide = LinkSlide()
            }
    }

    private func step(_ by: Int) { light(min(max(at + by, 0), links.count - 1)) }

    private func read(_ l: Link) {
        app.stays[verse, default: .init()].link = l.verse
        app.stays[verse]?.everyLink = everything
        app.used("link")
        app.open(verse: l.verse)
    }

    private func light(_ i: Int) {
        guard i != at, links.indices.contains(i) else { return }
        at = i
        ticks += 1
        // A thumb is quicker than the first arc's growing.
        if grown < 1 { withTransaction(Transaction(animation: nil)) { grown = 1 } }
    }

    // MARK: Finding them

    private func find() async {
        guard of != verse else { return }
        let v = verse, atlas = atlas
        let list = await VerseLinks.of(v, depth: app.depth, in: atlas)
        guard !Task.isCancelled else { return }
        grown = still ? 1 : 0
        // Back from a link that was followed: the map is as it was left.
        let stay = app.stays[v]
        app.stays[v]?.link = nil
        everything = stay?.link != nil && stay?.everyLink == true
        (all, kinds) = list
        of = v
        gather(keeping: stay?.link)
        guard !still else { return }
        // The arc has to be there, not yet grown, before it can grow.
        try? await Task.sleep(for: .milliseconds(40))
        withAnimation(.easeOut(duration: 0.55)) { grown = 1 }
    }

    /// The level changed, or commentary was opened: there may be more kinds of link.
    private func findAgain() async {
        let v = verse, list = await VerseLinks.of(v, depth: app.depth, in: atlas)
        guard of == v, v == verse else { return }
        (all, kinds) = list
        gather(keeping: lit?.verse)
    }

    /// Light as many as are asked for, staying on the same link when it is still among them.
    private func gather(keeping lit: Int?) {
        let s = VerseLinks.steps(all ?? [], everything ? .max : VerseLinks.first(app.depth), kinds: kinds)
        few = everything ? VerseLinks.steps(all ?? [], VerseLinks.first(app.depth), kinds: kinds).links.count : s.links.count
        links = s.links
        at = lit.flatMap { v in s.links.firstIndex { $0.verse == v } } ?? s.strongest
    }
}

/// Where a thumb rests, and which way it slides. The whole map answers to it: this only shows it.
private struct ThumbRing: View {
    let down: Bool

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "chevron.up")
            Circle()
                .fill(MapColor.quiet.opacity(down ? 0.4 : 0.22))
                .overlay(Circle().strokeBorder(MapColor.quiet.opacity(down ? 0.8 : 0.45)))
                .frame(width: 54, height: 54)
            Image(systemName: "chevron.down")
        }
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(MapColor.quiet)
        .padding(.trailing, 13)
        .padding(.bottom, 14)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: The card

/// The lit link: its name, its words and the keys. It keeps one height, so the
/// map above it never moves.
private struct LinkCard: View {
    let verse: Int
    let links: [Link]
    let kinds: [Int: LinkKind]
    /// The verse these are links of is in the New Testament.
    let fromNew: Bool
    let at: Int
    let none: Bool
    /// The screen's height, or nil beside the map, where the card fills its side.
    let room: CGFloat?
    let step: (Int) -> Void
    let read: (Link) -> Void
    @Environment(AppModel.self) private var app
    @ScaledMetric(relativeTo: .body) private var base: CGFloat = 20
    @AppStorage(TextSize.key) private var size = TextSize.normal

    var body: some View {
        let lit = none || !links.indices.contains(at) ? nil : links[at]
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { name(lit); Spacer(minLength: 8); count(lit) }
                VStack(alignment: .leading, spacing: 0) { name(lit); count(lit) }
            }
            .accessibilityElement(children: .combine)
            // One line for every link of a verse that has any, so that the card keeps its height.
            if !kinds.isEmpty { kind(lit).padding(.top, 2) }
            words(lit).padding(.top, 6)
            if !none {
                HStack(spacing: 8) {
                    Button { if let lit { read(lit) } } label: {
                        Text(lit.map { "Read \(app.atlas.title(app.atlas.place(of: $0.verse)))" } ?? " ").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(BigKey(main: true))
                    .disabled(lit == nil)
                    if links.count != 1 {
                        key("arrow.up", "Previous link", -1).disabled(at == 0)
                        key("arrow.down", "Next link", 1).disabled(at >= links.count - 1)
                    }
                }
                .padding(.top, 14)
                LinkDeeper(verse: verse, lit: lit).padding(.top, 8)
            }
        }
        .bottomCard()
    }

    @ViewBuilder private func name(_ lit: Link?) -> some View {
        Text(none ? "No links yet" : lit.map { app.atlas.label($0.verse, span: $0.span) } ?? " ")
            .font(.headline).foregroundStyle(Color.accentColor)
            .lineLimit(1).minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    /// What the passage is to this verse, in its arc's color.
    private func kind(_ lit: Link?) -> some View {
        let k = lit.flatMap { kinds[$0.verse] }
        return HStack(alignment: .firstTextBaseline, spacing: 7) {
            if let k { KindDot(kind: k) }
            Text(lit == nil ? " " : k?.words(fromNew: fromNew) ?? "Linked passage").font(.subheadline).foregroundStyle(Color(k == nil ? "Muted" : "Ink"))
                .lineLimit(1).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func count(_ lit: Link?) -> some View {
        if lit != nil, links.count > 1 {
            Text("\(at + 1) of \(links.count)").font(.footnote).monospacedDigit().foregroundStyle(Color("Muted"))
                .lineLimit(1)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
    }

    @ViewBuilder private func words(_ lit: Link?) -> some View {
        if none {
            Text("No other passage has been linked to this verse. The verses around it may have some.")
                .font(.body).foregroundStyle(Color("Ink"))
                .fixedSize(horizontal: false, vertical: true)
        } else {
            // Four lines at the reader's own size, or as many as leave the map its room.
            let line = min(base * TextSize.factor(size), 60) * 0.85 * 1.5
            LinkWords(text: lit.map { VerseLinks.words($0, in: app.atlas) } ?? "")
                .frame(height: room.map { min(line * 4, $0 * 0.26) })
        }
    }

    private func key(_ icon: String, _ name: String, _ by: Int) -> some View {
        Button {
            step(by)
            // The key has the focus, so the new link is said for it.
            guard UIAccessibility.isVoiceOverRunning, links.indices.contains(at + by) else { return }
            let l = links[at + by]
            let k = kinds[l.verse].map { "\($0.words(fromNew: fromNew)). " } ?? ""
            AccessibilityNotification.Announcement("\(app.atlas.label(l.verse, span: l.span)). \(k)\(VerseLinks.words(l, in: app.atlas))").post()
        } label: { Image(systemName: icon) }
            .buttonStyle(BigKey())
            .buttonRepeatBehavior(.enabled)
            .accessibilityLabel(name)
    }
}

/// Words that scroll in their place when they are long, fading where more follow.
private struct LinkWords: View {
    let text: String
    @State private var place = ScrollPosition(edge: .top)

    var body: some View {
        ScrollView {
            Text(text)
                .scripture(scale: 0.85)
                .foregroundStyle(Color("Ink"))
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollPosition($place)
        // The next link's words start at their beginning.
        .onChange(of: text) { place.scrollTo(edge: .top) }
        .fadesWhenLonger()
    }
}
