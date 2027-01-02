// The small screen of the guide: the app itself, with a place, a verse and a level
// of its own, drawn smaller and out of reach. Nothing the reader has set or opened
// is touched by it, so leaving the guide leaves everything as it was.

import SwiftUI

struct GuideStage: View {
    let atlas: Atlas
    let scene: GuideScene
    /// The small phone, as wide as a small real one.
    private static let width: CGFloat = 375

    var body: some View {
        GeometryReader { g in
            let tall = min(max(Self.width * g.size.height / max(g.size.width, 1), 640), 700)
            // Never so small that nothing on it can be made out: with less room, a part of it shows.
            let scale = min(max(g.size.height / tall, 0.54), g.size.width / Self.width)
            let seen = min(tall, g.size.height / scale)
            Small(atlas: atlas, scene: scene)
                .frame(width: Self.width, height: tall)
                .frame(height: seen, alignment: scene.light == nil ? .top : .bottom)
                .clipShape(RoundedRectangle(cornerRadius: 36))
                .overlay { RoundedRectangle(cornerRadius: 36).strokeBorder(Color("Hairline"), lineWidth: 1.5 / scale) }
                .scaleEffect(scale)
                .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                .frame(width: g.size.width, height: g.size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private struct Small: UIViewControllerRepresentable {
        let atlas: Atlas
        let scene: GuideScene

        func makeUIViewController(context: Context) -> Holder { Holder() }
        func updateUIViewController(_ h: Holder, context: Context) { h.show(scene, atlas) }
    }

    /// Holds the small app at a phone's own size, and fades from one scene to the next.
    final class Holder: UIViewController {
        private var shown: GuideScene?
        private var page: UIViewController?

        override func viewDidLoad() {
            super.viewDidLoad()
            // Its keys are a picture of keys, and VoiceOver passes them by.
            view.accessibilityElementsHidden = true
            view.accessibilityElements = []
            view.automationElements = []
        }

        func show(_ scene: GuideScene, _ atlas: Atlas) {
            guard scene != shown else { return }
            shown = scene
            let next = UIHostingController(rootView: GuideStage.root(scene, atlas))
            // It has no clock or home line of its own to keep clear of, only its rounded corners.
            next.safeAreaRegions = .container
            next.additionalSafeAreaInsets.top = 14
            next.view.backgroundColor = UIColor(named: "Page")
            next.view.isUserInteractionEnabled = false
            addChild(next)
            // The words of the guide follow the phone's text size. The picture of a phone does not.
            next.traitOverrides.preferredContentSizeCategory = .large
            next.traitOverrides.horizontalSizeClass = .compact
            next.traitOverrides.verticalSizeClass = .regular
            next.view.frame = view.bounds
            next.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(next.view)
            next.didMove(toParent: self)
            let old = page
            page = next
            guard let old else { return }
            next.view.layoutIfNeeded()
            old.willMove(toParent: nil)
            next.view.alpha = 0
            UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.2, delay: 0.05) { next.view.alpha = 1 } completion: { _ in
                old.view.removeFromSuperview()
                old.removeFromParent()
            }
        }
    }

    // MARK: What it shows

    /// What a reader may have kept, for the stops about that.
    static var kept: MineKept {
        let at = "2026-01-01T00:00:00.000Z"
        return MineKept(learning: ["John.3.16": .init(step: 1, due: MineDays.name(.now, ahead: 3))],
                        notes: ["John.3.16": .init(text: "We read this one together at breakfast.", at: at)],
                        highlights: ["John.3.16": .init(color: MineColors.ready[0].color, at: at), "Ps.23.1": .init(color: MineColors.ready[4].color, at: at)])
    }

    /// And what they may have opened.
    static var tally: Tally {
        let minutes = [12, 0, 25, 8, 31, 0, 0, 14, 22, 9, 40, 18, 0, 6, 27, 33, 11, 0, 19, 24, 7, 45, 16, 29, 0, 21, 38, 13, 26]
        var t = Tally(since: MineDays.name(.now, ahead: -minutes.count))
        for (i, m) in minutes.enumerated() where m > 0 { t.days[MineDays.name(.now, ahead: i - minutes.count)] = .init(secs: m * 60, visits: 1) }
        t.n = ["s.secs": minutes.reduce(0, +) * 60, "s.visits": 31, "f.links": 31, "f.search": 22, "f.x-real-map": 9]
        for (k, id) in ["John.3.16", "Ps.23.1", "Isa.53.5", "Rom.8.28", "Gen.1.1", "Phil.4.6", "John.1.1", "Matt.5.3", "Heb.11.1", "Ps.119.105", "Rom.5.8", "1John.4.9"].enumerated() { t.n["v.\(id)"] = 14 - k }
        for (k, id) in ["Isa.53", "John.3", "Ps.23", "Rom.8", "Gen.1", "John.1", "Matt.5", "Heb.11"].enumerated() {
            t.n["c.\(id)"] = 9 - k
            t.n["t.\(id)"] = 5600 - k * 600
        }
        return t
    }

    /// An app of its own at the scene's place. It keeps nothing.
    @MainActor static func model(_ s: GuideScene, _ atlas: Atlas) -> AppModel {
        let name = "guide.picture"
        let own = UserDefaults(suiteName: name)!
        own.removePersistentDomain(forName: name)
        own.set("done", forKey: Around.guided)
        // The reader's own highlights and notes are neither shown here nor changed from here.
        let mine = MineStore(picture: s.isMine ? kept : MineKept())
        mine.isMarking = s.light == .marks
        let app = AppModel(atlas: atlas, defaults: own, mine: mine)
        app.around.isPicture = true
        app.depth = s.depth
        if let from = s.from.flatMap(atlas.verse(osis:)) {
            app.closeVerse()
            app.open(atlas.place(of: from))
        }
        if let v = (s.verse ?? s.chapter).flatMap(atlas.verse(osis:)) {
            if s.from == nil { app.closeVerse(); app.open(atlas.place(of: v)) }
            if s.verse != nil {
                app.open(verse: v)
                if app.focus != v { app.tap(v) }
                if s.tab != .read { app.go(s.tab) }
            }
        }
        return app
    }

    @MainActor private static func root(_ s: GuideScene, _ atlas: Atlas) -> AnyView {
        let app = model(s, atlas)
        return AnyView(
            Stage(scene: s)
                .environment(app).environment(Player.shared)
                .tint(Color.accentColor)
                .dynamicTypeSize(.large)
                .background(Color("Page"))
                .accessibilityHidden(true)
        )
    }

    private struct Stage: View {
        let scene: GuideScene
        @Environment(AppModel.self) private var app

        var body: some View {
            switch scene.page {
            case .app:
                RootView().overlay(alignment: .bottom) { if let l = scene.light { line(l) } }
            case .settings: SettingsScreen()
            case .sources: NavigationStack { SourcesPage() }
            case .theme(let id):
                if let j = app.atlas.themes.firstIndex(where: { $0.id == id }) { NavigationStack { ThemePage(theme: j) } }
            case .ask(let id): Answer(id: id)
            case .hubs: ExploreScreen().onAppear { app.around.path = [.hubs] }
            case .daily: ExploreScreen().onAppear { app.around.path = [.daily] }
            case .tour:
                RootView().task { if let t = await Tours.load().all.first { app.follow(t, at: 4) } }
            case .wheel:
                RootView().onAppear { app.openWheel() }
            case .ownNote: if let v = app.focus { NavigationStack { OwnNotePage(verse: v) } }
            case .practice: if let v = app.focus { NavigationStack { PracticePage(passages: [Passage(verse: v)]) } }
            case .mine: MineList()
            case .insights: NavigationStack { InsightsPage(insights: Insights(picture: GuideStage.tally)) }
            case .picture: if let v = app.focus { ShareSheet(verse: v) }
            }
        }

        /// An answer of Ask the Bible, by the name of its question.
        private struct Answer: View {
            let id: String
            @State private var asked: Asked?

            var body: some View {
                NavigationStack { if let asked { AskStepPage(step: .asked(asked)) } else { Color("Page") } }
                    .task { asked = await AskBook.index()?.questions.firstIndex { $0.id == id }.map(Asked.question) }
            }
        }

        /// The bars are 60 points tall, and the name of the open verse stands on them in 48.
        private func line(_ l: GuideScene.Light) -> some View {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.accentColor, lineWidth: 4)
                .frame(height: l == .bar ? 66 : l == .row ? 52 : 118)
                .padding(.horizontal, 3)
                .padding(.bottom, l == .bar ? 0 : 60)
        }
    }
}
