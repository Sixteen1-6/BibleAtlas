// The page, with everything a thumb needs along the bottom, and the screens
// of a tapped verse over it.

import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(Player.self) private var player
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var still
    /// What the focused verse's bar holds. The chapter's bar stays until it is known.
    @State private var items: VerseItems?

    var body: some View {
        @Bindable var app = app
        let verse = items == nil ? nil : app.focus
        let covered = app.focus != nil && app.tab != .read
        ZStack {
            // Alive under a verse's screens, so that Read is back at once and at the same line.
            ReaderScreen().accessibilityHidden(true, isEnabled: covered)
            if let v = app.focus { VerseScreens(verse: v).id(v) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if !covered {
                    if let back = app.back, app.around.home == nil || back.isAway == true { BackKey(to: back) } else if let home = app.around.home { HomeKey(home: home) }
                }
                if app.focus == nil, app.around.offers { GuideOffer() }
                if !covered, app.sheet == nil { UndoRow() }
                if !covered, let verse { FocusRow(verse: verse).transition(move) }
                if !covered, let verse, app.mine.isMarking { MarkRow(verse: verse).transition(move) }
                if Listen.shared.isShown { ListenBar() } else if player.now != nil { MiniPlayer() }
                ZStack {
                    if verse != nil, let items { VerseBar(items: items).transition(move) } else { BottomBar().transition(.opacity) }
                }
                .background { Color("Surface").ignoresSafeArea(edges: [.bottom, .horizontal]) }
            }
            .animation(still ? nil : .snappy(duration: 0.25), value: verse == nil)
        }
        .background(Color("Page").ignoresSafeArea())
        .background { StatusBar(isLight: !app.around.isPicture && app.sheet == nil && (app.around.screen.map { $0 != .guide } ?? (app.focus != nil && app.tab == .links))) }
        .aroundScreens()
        .countedForInsights()
        .accessibilityAction(.escape) { if covered { app.tab = .read } else { app.closeVerse() } }
        .task(id: Asked(verse: app.focus, depth: app.depth, names: app.asked, isOpen: Commentary.shared.isOpen)) { await fill() }
        .onChange(of: phase) {
            guard phase == .active else { return app.keep() }
            DailyVerse.refresh()
            Listen.shared.refresh()
            PhotoAlbum.shared.refresh()
        }
        // A zip or a recording opened from Files or Mail goes straight to the reader's own audio.
        .onOpenURL { url in
            if !app.around.isPicture, let v = DailyVerse.verse(in: url, of: app.atlas) { return app.arrive(at: v) }
            if url == PhotoCard.page, !app.around.isPicture { return app.openPhotos() }
            guard url.isFileURL, !app.around.isPicture else { return }
            player.adder?.add([url])
            app.sheet = .ownAudio
        }
        .sheet(item: $app.sheet) { sheet in
            switch sheet {
            case .books: BookPicker()
            case .search: SearchScreen(left: app.searchBack)
            case .ownAudio: OwnAudioScreen()
            case .player: FullPlayer()
            case .listen: ListenScreen()
            case .photos: PhotoScreen()
            case .settings: SettingsScreen()
            case .explore: ExploreScreen()
            case .mine(let page): MineSheet(page: page)
            case .chapter(let id, let place): ChapterSheet(id: id, place: place, way: app.chapterBack ?? Way())
            }
        }
    }

    private var move: AnyTransition { still ? .opacity : .move(edge: .bottom).combined(with: .opacity) }

    private struct Asked: Equatable {
        let verse: Int?
        let depth: Depth
        let names: Set<VerseTab>
        /// Some links are there only once commentary is open.
        let isOpen: Bool
    }

    /// The bar comes in whole. If something is slow to load, it comes with a place kept
    /// for every key, and those that turn out empty stay dim: no key moves under a thumb.
    private func fill() async {
        guard let v = app.focus else { return items = nil }
        let tabs = VerseItems.order.filter(app.shows), atlas = app.atlas
        let slow = Task {
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled, items?.verse != v { items = VerseItems(waitingFor: v, tabs: tabs) }
        }
        let counts = await VerseCounts.of(v, tabs: tabs, depth: app.depth, in: atlas)
        slow.cancel()
        guard !Task.isCancelled else { return }
        if let had = items, had.verse == v, had.counts == nil, had.tabs == tabs {
            items?.counts = counts
        } else {
            items = VerseItems(counts, tabs: tabs)
        }
        // More opens complete.
        MoreFinder.shared.prepare(v, depth: app.depth, in: atlas)
        // The page has its own copy of the book, so nothing else says that this is the one in use.
        _ = try? await TextStore.shared.book(atlas.books[atlas.place(of: v).book].osis)
    }
}

/// A verse's screens over the page. One that was opened stays as it was left
/// while the same verse is in focus.
private struct VerseScreens: View {
    let verse: Int
    @Environment(AppModel.self) private var app
    @State private var opened: Set<VerseTab> = []

    var body: some View {
        let tab = app.tab
        ZStack {
            ForEach([VerseTab.links, .places, .writers, .words, .more], id: \.self) { t in
                if t == tab || opened.contains(t) {
                    screen(t)
                        .opacity(t == tab ? 1 : 0)
                        .allowsHitTesting(t == tab)
                        .accessibilityHidden(true, isEnabled: t != tab)
                }
            }
        }
        .onChange(of: tab, initial: true) { old, new in
            opened.insert(new)
            // A tap on a verse leaves the reader on the page, at the verse.
            if old != .read || new != .read { AccessibilityNotification.ScreenChanged().post() }
        }
    }

    @ViewBuilder private func screen(_ t: VerseTab) -> some View {
        switch t {
        case .read: EmptyView()
        case .links: LinksScreen(verse: verse)
        case .places: PlacesScreen(verse: verse)
        case .writers: WritersScreen(verse: verse)
        case .words: WordsScreen(verse: verse)
        case .more: MoreScreen(verse: verse)
        }
    }
}

/// The way back after a link or a search led somewhere else.
private struct BackKey: View {
    let to: AppModel.Spot
    @Environment(AppModel.self) private var app

    private var name: String {
        if let s = to.search { return s.question == nil ? "the results" : "the answer" }
        if to.isList == true { return "your verses and notes" }
        return to.note.flatMap { VerseNotes.note($0)?.title } ?? to.focus.map { app.atlas.label($0) } ?? app.atlas.title(to.place)
    }

    var body: some View {
        Button { app.goBack() } label: {
            Label("Back to \(name)", systemImage: "arrow.uturn.backward")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color("Ink"))
                .lineLimit(1)
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .background(Capsule().fill(Color("SurfaceRaised")))
                .overlay(Capsule().strokeBorder(Color("Hairline")))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.vertical, 6)
    }
}

/// The links are drawn on a night sky in either appearance, so the clock over them
/// is light. SwiftUI has no word for that, short of turning the whole app dark: a
/// clear window over the app's own is asked instead.
private struct StatusBar: UIViewRepresentable {
    let isLight: Bool

    final class Probe: UIView {
        var sky: UIWindow?
        var isLight = false { didSet { if isLight != oldValue { update() } } }
        override func didMoveToWindow() { update() }

        private func update() {
            guard isLight, let scene = window?.windowScene else { return sky = nil }
            let w = sky ?? UIWindow(windowScene: scene)
            w.rootViewController = Light()
            w.isUserInteractionEnabled = false
            w.windowLevel = .normal + 1
            w.backgroundColor = .clear
            w.accessibilityElementsHidden = true
            w.isHidden = false
            sky = w
        }
    }

    final class Light: UIViewController {
        override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
        override func viewDidLoad() { view.backgroundColor = .clear }
    }

    func makeUIView(context: Context) -> Probe {
        let v = Probe()
        v.isUserInteractionEnabled = false
        return v
    }
    func updateUIView(_ v: Probe, context: Context) { v.isLight = isLight }
}
