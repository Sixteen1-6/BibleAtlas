// Roads between two verses: up to three chains of links, and a walk along one of
// them, a verse at a time. The words are those of web/src/ui/Roads.tsx and the
// Paths panel of web/src/ui/Explore.tsx.

import SwiftUI

struct RoadsPage: View {
    @Bindable var walk: LinkWalk
    @Environment(AppModel.self) private var app
    @Environment(\.steps) private var steps
    @State private var choosing = false
    @Stays("fine") private var fine = false
    /// Counts the answers for other verses: each is read from its top.
    @State private var answers = 0
    /// The votes asked for while the slider is moved.
    @State private var votes = 5.0

    private struct Asked: Equatable { let from: Int, to: Int, least: Int }

    var body: some View {
        let a = app.atlas, found = walk.found
        WordFrame(title: "Paths") {
            if let f = found {
                WordTitle(f.roads.isEmpty ? "\(a.label(f.from)) and \(a.label(f.to))" : f.headline(in: a))
                if let t = f.trouble { say(t) }
                if f.canTryAll { Button("Try with every link") { walk.least = 1 }.buttonStyle(PieceKey()) }
                ForEach(f.roads.indices, id: \.self) { card(f.roads[$0], $0) }
                if let s = f.apart { HintPiece(s) }
                if let s = f.fewer {
                    HintPiece(s)
                    if f.least > 1 { Button("Try with every link") { walk.least = 1 }.buttonStyle(PieceKey()) }
                }
                HeadingPiece("Or try")
                RowCard {
                    ForEach(Road.examples, id: \.name) { e in
                        Button { if let x = a.verse(osis: e.from), let y = a.verse(osis: e.to) { (walk.from, walk.to) = (x, y) } } label: {
                            LeadsOn(name: e.name, line: a.verse(osis: e.from).flatMap { x in a.verse(osis: e.to).map { "\(a.label(x)) to \(a.label($0))" } })
                        }
                        .buttonStyle(CardRowStyle())
                    }
                }
                DisclosureGroup("Use links with at least \(SharedWords.votes(Int(votes)))", isExpanded: $fine) {
                    VStack(alignment: .leading, spacing: 6) {
                        Slider(value: $votes, in: 1...60, step: 1) { Text("Fewest votes a link needs to be used") } onEditingChanged: { if !$0 { walk.least = Int(votes) } }
                            .accessibilityValue(SharedWords.votes(Int(votes)))
                        HintPiece(Road.about)
                    }
                    .padding(.top, 6)
                }
                .font(.subheadline.weight(.medium)).foregroundStyle(Color("Ink")).tint(Color.accentColor)
                .padding(.top, 8)
                Credit(Road.credit)
            } else { Text("Finding roads…").foregroundStyle(Color("Muted")) }
        } main: {
            Button { choosing = true } label: { Text("To another verse").frame(maxWidth: .infinity) }.buttonStyle(BigKey(main: true))
        }
        .id(answers)
        .sheet(isPresented: $choosing) {
            VersePicker(from: walk.verse) {
                (walk.from, walk.to) = (walk.verse, $0)
                choosing = false
            }
        }
        .onChange(of: walk.least, initial: true) { votes = Double(walk.least) }
        // VoiceOver moves a slider by steps, with no end to a drag.
        .onChange(of: votes) { if UIAccessibility.isVoiceOverRunning { walk.least = Int(votes) } }
        .task(id: Asked(from: walk.from, to: walk.to, least: walk.least)) {
            let had = walk.found
            if let had, had.from == walk.from, had.to == walk.to, had.least == walk.least { return }
            let now = await RoadsFound.find(walk.from, walk.to, atLeast: walk.least, in: a)
            guard !Task.isCancelled else { return }
            walk.found = now
            if let had, had.from != now.from || had.to != now.to {
                steps.left?.toTop()
                answers += 1
            }
            if had != nil { AccessibilityNotification.Announcement(now.trouble ?? "\(now.headline(in: a)).").post() }
        }
    }

    private func say(_ s: String) -> some View { Text(s).font(.body).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true) }

    private func card(_ r: Road, _ i: Int) -> some View {
        NavigationLink(value: VerseStep.deeper(.road(r))) {
            VStack(alignment: .leading, spacing: 0) {
                RoadSky(road: r, color: RoadSky.gold[i % 3]).frame(height: 56)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.name(in: app.atlas)).font(.body.weight(.semibold)).foregroundStyle(Color("Ink"))
                        Text("\(r.length) · \(r.strength)").font(.subheadline).foregroundStyle(Color("Muted"))
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true)
                }
                .padding(16)
            }
            .background(Color("Surface"))
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Road \(i + 1): \(r.name(in: app.atlas)), \(r.length), \(r.strength)")
        .accessibilityHint("Walks it one verse at a time")
    }
}

/// A road on its own small night sky: the Bible from left to right, an arc for each link.
struct RoadSky: View {
    let road: Road
    let color: Color
    /// The verse that is up, on a walk.
    var at: Int?
    @Environment(AppModel.self) private var app

    /// The golds of the site's three roads (ROAD_GOLD in web/src/ui/colors.ts).
    static let gold = [MapColor.hex(0xffe3a3), MapColor.hex(0xffd27a), MapColor.hex(0xffb36b)]

    var body: some View {
        Canvas { c, size in
            let a = app.atlas, pad: CGFloat = 12, base = size.height - 14, width = size.width - 2 * pad
            // With room between books, as the map has it (verseX in web/src/gl/layout.ts).
            let x = { (v: Int) in pad + width * (CGFloat(v) + 0.5 + 40 * CGFloat(a.verseBook[v])) / CGFloat(a.n + 40 * (a.books.count - 1)) }
            c.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(stops: [.init(color: MapColor.top, location: 0), .init(color: MapColor.horizon, location: 0.7), .init(color: MapColor.glow, location: 0.8), .init(color: MapColor.top, location: 1)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            c.fill(Path(CGRect(x: pad, y: base, width: width, height: 1)), with: .color(MapColor.quiet.opacity(0.5)))
            for b in a.books.dropFirst() {
                let first = b.osis == "Matt"
                c.fill(Path(CGRect(x: x(b.start) - 1, y: base - (first ? 3 : 0), width: 1, height: first ? 8 : 4)), with: .color(MapColor.quiet.opacity(first ? 0.9 : 0.35)))
            }
            for (i, pair) in zip(road.verses, road.verses.dropFirst()).enumerated() {
                let from = x(pair.0), to = x(pair.1), tall = max(5, (base - 6) * pow(min(1, abs(to - from) / width), 0.6))
                var p = Path()
                p.move(to: CGPoint(x: from, y: base))
                for k in 1...32 { p.addLine(to: CGPoint(x: from + (to - from) * CGFloat(k) / 32, y: base - tall * sin(.pi * CGFloat(k) / 32))) }
                let lit = at == nil || at == i + 1 || at == i
                c.stroke(p, with: .color(color.opacity(lit ? 0.25 : 0.1)), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                c.stroke(p, with: .color(color.opacity(lit ? 1 : 0.4)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            }
            for (i, v) in road.verses.enumerated() {
                let r: CGFloat = at == i ? 5 : 3
                c.fill(Path(ellipseIn: CGRect(x: x(v) - r, y: base - r, width: 2 * r, height: 2 * r)), with: .color(at == i ? MapColor.lamp : color))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A road one verse at a time, with what joins each to the one before it.
struct RoadWalkPage: View {
    let road: Road
    @Environment(AppModel.self) private var app
    @Environment(LinkWalk.self) private var walk: LinkWalk?
    @Environment(\.followVerse) private var follow
    @State private var at = 0
    @State private var shared: [Int: SharedWords] = [:]
    @AccessibilityFocusState private var onName: Bool

    private var isLast: Bool { at == road.verses.count - 1 }

    var body: some View {
        let a = app.atlas, v = road.verses[at]
        VStack(spacing: 0) {
            RoadSky(road: road, color: RoadSky.gold[0], at: at).frame(height: 64)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if at > 0 {
                        Text("\(SharedWords.votes(road.votes[at - 1])) for this link").font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline) { name(v); Spacer(minLength: 8); place }
                            VStack(alignment: .leading, spacing: 0) { name(v); place }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityFocused($onName)
                        let text = a.bsb[v]
                        Text(text.isEmpty ? omittedVerse : text).scripture().foregroundStyle(Color("Ink"))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if at > 0, let s = shared[at], !s.pairs.isEmpty {
                        HeadingPiece("\(s.crosses ? "The words behind both" : "Words in both"), here and in \(a.label(road.verses[at - 1]))")
                        ForEach(s.pairs, id: \.self) { SharedPair(pair: $0, isFirst: $0 == s.pairs[0], from: road.verses[at - 1], to: v) }
                        if s.crosses { Credit(SharedWords.bridgeCredit) }
                    }
                    Button("Read it in its chapter") { app.open(verse: v, or: follow) }.buttonStyle(PieceKey()).padding(.top, 4)
                }
                .frame(maxWidth: 640, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity)
            }
            // Each verse starts at its first line.
            .id(at)
        }
        .background(Color("Page"))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            FootKeys(back: "Back") {
                Button { go(-1) } label: { Image(systemName: "chevron.left") }.buttonStyle(BigKey()).disabled(at == 0).accessibilityLabel("Previous verse")
                Button { go(1) } label: { Text(isLast ? "The end" : "Next verse").frame(maxWidth: .infinity) }
                    .buttonStyle(BigKey(main: true)).disabled(isLast)
            }
        }
        .navigationTitle("\(road.length), \(road.name(in: a))")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: at)
        .onAppear { at = min(walk?.stops[road] ?? 0, road.verses.count - 1) }
        .task(id: at) {
            guard at > 0, shared[at] == nil else { return }
            let i = at, s = await SharedWords.of(road.verses[i - 1], road.verses[i], most: 3, in: a)
            shared[i] = s
        }
    }

    private func name(_ v: Int) -> some View { Text(app.atlas.label(v)).font(.title2.weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink")) }
    private var place: some View { Text("\(at + 1) of \(road.verses.count)").font(.footnote).monospacedDigit().foregroundStyle(Color("Muted")) }

    private func go(_ by: Int) {
        at = min(max(at + by, 0), road.verses.count - 1)
        walk?.stops[road] = at
        onName = true
    }
}

// MARK: Choosing a verse

extension EnvironmentValues {
    /// Where the book picker gives the chapter that was tapped, when it is not to be opened.
    @Entry var pickChapter: Taken<Place>?
}

extension AppModel {
    /// The chapter goes to whoever asked for one, or opens.
    func open(_ p: Place, or pick: Taken<Place>?) { if let pick { pick(p) } else { open(p) } }
}

/// The app's own book picker, and then the verse.
struct VersePicker: View {
    /// The verse the road starts from, which cannot be its end.
    let from: Int
    let choose: (Int) -> Void
    @State private var place: Place?

    var body: some View {
        if let place { VerseGrid(place: place, from: from, back: { self.place = nil }, choose: choose) } else { BookPicker().environment(\.pickChapter, Taken { place = $0 }) }
    }
}

private struct VerseGrid: View {
    let place: Place
    let from: Int
    let back: () -> Void
    let choose: (Int) -> Void
    @Environment(AppModel.self) private var app
    @ScaledMetric(relativeTo: .body) private var least: CGFloat = 48

    var body: some View {
        let all = app.atlas.verses(in: place)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WordTitle("Which verse of \(app.atlas.title(place))?")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: min(least, 90)), spacing: 6)], spacing: 6) {
                    ForEach(all, id: \.self) { v in
                        Button { choose(v) } label: {
                            Text("\(v - all.lowerBound + 1)")
                                .font(.body).monospacedDigit()
                                .foregroundStyle(Color("Ink"))
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(RoundedRectangle(cornerRadius: 10).fill(Color("SurfaceRaised")))
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color("Hairline")))
                                .opacity(v == from ? 0.35 : 1)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(v == from)
                        .accessibilityLabel(app.atlas.label(v))
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 26)
            .padding(.bottom, 20)
        }
        .background(Color("Surface"))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button { back() } label: { Text("Another chapter").frame(maxWidth: .infinity) }.buttonStyle(BigKey())
                .padding(.horizontal, 20).padding(.vertical, 8)
                .background { Color("Surface").ignoresSafeArea() }
        }
        .presentationDetents([.fraction(0.72), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color("Surface"))
    }
}
