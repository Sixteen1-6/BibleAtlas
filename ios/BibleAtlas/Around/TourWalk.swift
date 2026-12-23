// A guided tour as a walk: where the stop is in the Bible above, its words in the
// card, and one large Next by the thumb. The page under it stays where it was.

import SwiftUI

struct TourWalk: View {
    @Environment(AppModel.self) private var app
    @Environment(\.verticalSizeClass) private var tall
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var edges: [TourEdge] = []
    @State private var choosing = false

    private var around: Around { app.around }

    var body: some View {
        Group {
            if let tour = around.tour {
                let v = tour.steps[around.at]
                GeometryReader { g in
                    if tall == .compact {
                        HStack(spacing: 0) {
                            map(tour)
                            VStack(alignment: .leading, spacing: 8) {
                                header(tour).padding(.horizontal, 20).padding(.top, 10)
                                TourCard(tour: tour, at: around.at, verse: v, room: nil) { choosing = true }
                            }
                            .frame(width: min(g.size.width * 0.52, 440))
                        }
                    } else {
                        VStack(spacing: 0) {
                            header(tour).padding(.horizontal, 20).padding(.top, 8)
                            map(tour)
                            TourCard(tour: tour, at: around.at, verse: v, room: g.size.height) { choosing = true }
                        }
                    }
                }
                .sensoryFeedback(.selection, trigger: around.at)
                .task(id: tour.id) { edges = app.atlas.edges(among: tour.steps) }
                .sheet(isPresented: $choosing) { stops(tour) }
            }
        }
        .background {
            GeometryReader { g in LinksSky(line: g.safeAreaInsets.leading + LinksPlan.line).equatable().ignoresSafeArea() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { around.endTour() }
    }

    /// The whole walk, to go to any stop of it.
    private func stops(_ t: Tour) -> some View {
        ScrollViewReader { proxy in
            AroundPage(back: "Back") { choosing = false } content: {
                WordTitle(t.title)
                TourStops(tour: t, at: around.at, hint: "Goes to this stop") {
                    around.go(to: $0)
                    choosing = false
                }
            }
            .task {
                for wait in [0, 60, 200] {
                    try? await Task.sleep(for: .milliseconds(wait))
                    if around.at > 3 { proxy.scrollTo(t.steps[around.at], anchor: .center) }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color("Page"))
    }

    private func header(_ t: Tour) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t.title)
                .font(.system(.title2, design: .serif, weight: .bold))
                .foregroundStyle(MapColor.text)
                .lineLimit(2).minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Text("A walk through \(t.steps.count) verses.").font(.subheadline).foregroundStyle(MapColor.quiet)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func map(_ t: Tour) -> some View {
        let v = t.steps[around.at]
        return GeometryReader { g in
            let plan = LinksPlan(size: g.size, matthew: app.atlas.books.first { !$0.isOldTestament }!.start, n: app.atlas.n)
            ZStack(alignment: .topLeading) {
                LinksGlow(plan: plan)
                TourArcs(plan: plan, edges: edges, lit: v).equatable()
                LinksLine(atlas: app.atlas, plan: plan, links: t.steps.map { Link(verse: $0, span: 1, votes: 1) }, kinds: [:]).equatable()
                TourMark(name: app.atlas.label(v), y: plan.y(v), size: g.size)
                    .animation(still ? nil : .snappy(duration: 0.35), value: v)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("The stops on a map of the whole Bible")
        .accessibilityValue("You are at \(app.atlas.label(v)), stop \(around.at + 1) of \(t.steps.count)")
    }
}

/// The links among the stops, in the gold the site draws a tour in. Those of the stop being read are brighter.
private struct TourArcs: View, Equatable {
    let plan: LinksPlan
    let edges: [TourEdge]
    let lit: Int

    var body: some View {
        Canvas { ctx, _ in
            for pass in [false, true] {
                for e in edges where (e.from == lit || e.step == lit) == pass {
                    ctx.stroke(plan.arc(e.from, e.step), with: .color(MapColor.lamp.opacity(pass ? 0.95 : 0.28)), lineWidth: pass ? 2.2 : 1.4)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The stop being read, named on the line. It moves along as the walk goes on.
private struct TourMark: View {
    let name: String
    let y: CGFloat
    let size: CGSize
    @ScaledMetric(relativeTo: .subheadline) private var pill: CGFloat = 26

    var body: some View {
        let x = LinksPlan.line, pill = min(pill, 34), middle = min(max(y, pill / 2), size.height - pill / 2)
        ZStack(alignment: .topLeading) {
            Circle().fill(MapColor.lamp).overlay(Circle().strokeBorder(MapColor.top, lineWidth: 2.5)).frame(width: 19, height: 19)
                .offset(x: x - 9.5, y: y - 9.5)
            Text(name)
                .font(.footnote.weight(.bold))
                .foregroundStyle(MapColor.onLamp)
                .lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 10)
                .frame(height: pill)
                .background(Capsule().fill(MapColor.lamp))
                .frame(width: max(0, size.width - x - 26), alignment: .leading)
                .contentTransition(.identity)
                .offset(x: x + 14, y: middle - pill / 2)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityHidden(true)
    }
}

/// The stop's own words and the keys. It keeps one height, so Next never moves under the thumb.
private struct TourCard: View {
    let tour: Tour
    let at: Int
    let verse: Int
    /// The screen's height, or nil beside the map, where the card fills its side.
    let room: CGFloat?
    /// Opens the list of all its stops.
    let choose: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    @ScaledMetric(relativeTo: .body) private var base: CGFloat = 20
    @AppStorage(TextSize.key) private var size = TextSize.normal
    @State private var place = ScrollPosition(edge: .top)

    var body: some View {
        let last = at == tour.steps.count - 1
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(app.atlas.label(verse)).font(.headline).foregroundStyle(Color.accentColor).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Button(action: choose) {
                    HStack(spacing: 6) {
                        Text("\(at + 1) of \(tour.steps.count)").monospacedDigit()
                        Image(systemName: "list.bullet").accessibilityHidden(true)
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor).lineLimit(1)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(Color("SurfaceRaised")))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stop \(at + 1) of \(tour.steps.count). All stops")
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            way.padding(.top, 10)
            words.padding(.top, 10)
            HStack(spacing: 8) {
                Button { go(-1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(BigKey())
                    .disabled(at == 0)
                    .accessibilityLabel("Back one stop")
                Button { if last { app.around.endTour() } else { go(1) } } label: { Text(last ? "Finish" : "Next").frame(maxWidth: .infinity) }
                    .buttonStyle(BigKey(main: true))
            }
            .padding(.top, 14)
            HStack(spacing: 8) {
                Button { app.read(verse, from: .tour) } label: { Text("Read chapter").frame(maxWidth: .infinity) }
                    .accessibilityInputLabels(["Read chapter"])
                    .accessibilityLabel("Read \(app.atlas.title(app.atlas.place(of: verse)))")
                    .accessibilityHint("Opens the chapter at this verse. A key leads back to the tour")
                Button { app.around.endTour() } label: { Text("Leave tour").frame(maxWidth: .infinity) }
                    .accessibilityHint("Explore carries on from this stop")
            }
            .buttonStyle(BigKey())
            .padding(.top, 8)
        }
        .bottomCard()
    }

    /// How far along the walk is.
    private var way: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color("Hairline"))
                Capsule().fill(Color.accentColor).frame(width: g.size.width * CGFloat(at + 1) / CGFloat(tour.steps.count))
            }
        }
        .frame(height: 5)
        .animation(still ? nil : .snappy(duration: 0.25), value: at)
        .accessibilityHidden(true)
    }

    private var words: some View {
        // Five lines at the reader's own size, or as many as leave the map its room.
        let line = min(base * TextSize.factor(size), 60) * 0.85 * 1.5
        let text = app.atlas.bsb[verse]
        return ScrollView {
            Text(text.isEmpty ? omittedVerse : text)
                .scripture(scale: 0.85)
                .foregroundStyle(Color("Ink"))
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollPosition($place)
        .onChange(of: verse) { place.scrollTo(edge: .top) }
        .fadesWhenLonger()
        .frame(height: room.map { min(line * 5, $0 * 0.27) })
    }

    private func go(_ by: Int) {
        app.around.step(by)
        guard UIAccessibility.isVoiceOverRunning, let t = app.around.tour else { return }
        // The key has the focus, so the new stop is said for it.
        let v = t.steps[app.around.at]
        AccessibilityNotification.Announcement("\(app.atlas.label(v)), \(app.around.at + 1) of \(t.steps.count). \(app.atlas.bsb[v])").post()
    }
}
