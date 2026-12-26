// "Show me around": the app's own screens above, one thing said about them in the
// card, and one large key by the thumb. The first part is all a newcomer needs, and
// it ends by offering to stop there. Every stop has a way out. It opens only when
// it is asked for: from the offer of a first visit, from Settings or from Explore.

import SwiftUI

struct GuideScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.verticalSizeClass) private var tall
    /// The stop on screen, by its place in the whole guide; before the first it is the welcome.
    @State private var at: Int?
    @State private var choosing = false
    @State private var resume: Int?
    @State private var place = ScrollPosition(edge: .top)
    @AccessibilityFocusState private var heard: Bool
    @ScaledMetric(relativeTo: .body) private var line: CGFloat = 22

    private var all: [(part: GuidePart, stop: GuideStop, k: Int)] { GuideStops.all }
    private var here: (part: GuidePart, stop: GuideStop, k: Int)? { at.map { all[$0] } }
    private var stop: GuideStop { here?.stop ?? GuideStops.hello }
    private var isLast: Bool { at == all.count - 1 }
    /// The end of the first part, where a newcomer may well stop.
    private var isPause: Bool { at == GuideStops.parts[0].stops.count - 1 }

    var body: some View {
        GeometryReader { g in
            if tall == .compact {
                HStack(spacing: 0) {
                    GuideStage(atlas: app.atlas, scene: stop.scene).padding(.vertical, 10).padding(.leading, 12)
                    card(room: nil).padding(.top, 10).frame(width: min(g.size.width * 0.58, 460))
                }
            } else {
                VStack(spacing: 0) {
                    GuideStage(atlas: app.atlas, scene: stop.scene).padding(.top, 8).padding(.bottom, 14).padding(.horizontal, 20)
                    card(room: g.size.height)
                }
            }
        }
        .background(Color("Page").ignoresSafeArea())
        .sheet(isPresented: $choosing) { parts }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { leave() }
        .onAppear {
            resume = app.around.left.flatMap { id in all.firstIndex { $0.stop.id == id } }.flatMap { $0 > 0 ? $0 : nil }
            #if DEBUG
            if UserDefaults.standard.object(forKey: "debugStop") != nil { at = resume }
            #endif
        }
        .onDisappear { GuideVoices.one?.stop() }
    }

    private func card(room: CGFloat?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(here?.part.name ?? " ").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                if let here { dots(here.part.stops.count, here.k) }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            // One height at every stop, so that Next never moves under the thumb.
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    Text(stop.title).font(.title2.weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink"))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityLabel(here.map { "\($0.stop.title), step \($0.k + 1) of \($0.part.stops.count) in \($0.part.name)" } ?? stop.title)
                        .accessibilityFocused($heard)
                    Text(stop.body).font(.body).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollPosition($place)
            .fadesWhenLonger()
            .frame(height: room.map { min(line * 9.2, $0 * 0.34) })
            .padding(.top, 6)
            keys.padding(.top, 14)
        }
        .bottomCard()
    }

    /// Always two keys, in the same places: the way on at the right.
    private var keys: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                if isPause {
                    Button { leave() } label: { Text("Start reading").frame(maxWidth: .infinity) }.buttonStyle(BigKey())
                } else if let at {
                    Button { show(at == 0 ? nil : at - 1) } label: { Image(systemName: "chevron.left") }.buttonStyle(BigKey()).accessibilityLabel("Back")
                } else if let resume {
                    Button { show(resume) } label: { Text("Carry on").frame(maxWidth: .infinity) }.buttonStyle(BigKey())
                }
                Button { next() } label: {
                    Text(at == nil ? (resume == nil ? "Show me around" : "Start again") : isLast ? "Start reading" : isPause ? "Keep going" : "Next").frame(maxWidth: .infinity)
                }
                .buttonStyle(BigKey(main: true))
            }
            HStack(spacing: 8) {
                Button { choosing = true } label: { Text("All parts").frame(maxWidth: .infinity) }
                Button { leave() } label: { Text("Leave").frame(maxWidth: .infinity) }
            }
            .buttonStyle(BigKey())
        }
    }

    private func dots(_ count: Int, _ k: Int) -> some View {
        HStack(spacing: 5) {
            ForEach(0..<count, id: \.self) { i in
                Capsule().fill(i == k ? Color.accentColor : Color(i < k ? "Muted" : "Hairline")).frame(width: i == k ? 16 : 7, height: 7)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: The parts

    private var parts: some View {
        AroundPage(back: "Back") { choosing = false } content: {
            WordTitle("Everything in the tour")
            VStack(spacing: 0) {
                ForEach(GuideStops.parts) { p in
                    if p != GuideStops.parts.first { Color("Hairline").frame(height: 1).padding(.leading, 16) }
                    let on = here?.part == p
                    Button {
                        choosing = false
                        show(all.firstIndex { $0.part == p })
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name).font(.body.weight(.semibold)).foregroundStyle(on ? Color.accentColor : Color("Ink"))
                            Text(p.about).font(.footnote).foregroundStyle(Color("Muted"))
                        }
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                    }
                    .buttonStyle(RowStyle(inset: 0))
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color("Page"))
    }

    // MARK: Going on

    private func show(_ i: Int?) {
        at = i
        place.scrollTo(edge: .top)
        app.around.left = here?.stop.id ?? app.around.left
        heard = true
        GuideVoices.one?.read(stop)
    }

    private func next() {
        guard let at else { return show(0) }
        if isLast {
            app.around.left = nil
            leave()
        } else {
            show(at + 1)
        }
    }

    private func leave() { app.around.screen = nil }
}

/// The offer of a first visit, above the bar. It covers nothing, waits for an
/// answer, and stands aside while a verse is open.
struct GuideOffer: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var isLargeType
    @State private var shown = false

    var body: some View {
        // Always there, so that its wait begins even while it shows nothing.
        VStack(spacing: 0) {
            if shown {
                VStack(alignment: .leading, spacing: 4) {
                    Text(GuideStops.hello.title).font(.headline).foregroundStyle(Color("Ink")).accessibilityAddTraits(.isHeader)
                    Text("See what the app can do. The basics take a minute.").font(.subheadline).foregroundStyle(Color("Muted"))
                        .fixedSize(horizontal: false, vertical: true)
                    // Side by side, very large words would be cut short.
                    let across = isLargeType ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                    across {
                        Button { app.around.answered() } label: { Text("Not now").frame(maxWidth: .infinity) }.buttonStyle(BigKey())
                        Button { app.openGuide() } label: { Text("Show me around").frame(maxWidth: .infinity) }.buttonStyle(BigKey(main: true))
                    }
                    .padding(.top, 8)
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .bottomCard()
                .transition(still ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        // A moment after the page, as on the site, so that the page is seen first.
        .task {
            try? await Task.sleep(for: .milliseconds(900))
            if !Task.isCancelled { withAnimation(still ? nil : .snappy(duration: 0.3)) { shown = true } }
        }
    }
}
