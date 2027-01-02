// What there is to explore apart from the page and its verses: the guided tours,
// the most connected verses, the wheel of books, and the first look around the app.
//
// The tour and the wheel are screens over the whole page, so the page under them
// stays as the reader left it. A verse read from one of them opens on the page,
// with one key above the bar that leads back.

import SwiftUI

@MainActor @Observable
final class Around {
    enum Screen { case tour, wheel, guide }
    /// Where a verse on the page was opened from.
    enum Home { case tour, hubs, wheel }

    /// What is open over the whole page.
    var screen: Screen?
    private(set) var home: Home?

    /// The tour being followed, and its step.
    private(set) var tour: Tour?
    private(set) var at = 0
    /// The verse each tour was left at before its end, by its name.
    private var stops: [String: Int]

    /// The book at the foot of the wheel, and the pages open over it.
    var book: Int?
    var pages: [WheelStep] = []

    /// The Explore sheet's pages, and the row of the most connected verses that was followed.
    var path: [ExploreStep] = []
    var hub: Int?
    var everyHub = false
    /// What Study adds to the sheet was asked for at Simple.
    var unfolded = false

    /// This is the small app inside the guide, not the reader's own.
    @ObservationIgnored var isPicture = false

    /// The offer to be shown around, on a first visit.
    private(set) var offers: Bool
    @ObservationIgnored private let defaults: UserDefaults
    static let guided = "guide", guideStop = "guide.at"
    private static let walk = "tour", places = "tour.stops"

    init(defaults: UserDefaults) {
        self.defaults = defaults
        offers = defaults.string(forKey: Self.guided) != "done"
        stops = defaults.dictionary(forKey: Self.places) as? [String: Int] ?? [:]
        #if DEBUG
        // A look at one verse is not a first visit.
        if defaults.object(forKey: "debugVerse") != nil { offers = false }
        if defaults.object(forKey: "debugVerse") != nil || defaults.object(forKey: "debugAround") != nil { return }
        #endif
        // The phone closes apps by itself: a tour that was being followed still is.
        if let was = defaults.data(forKey: Self.walk).flatMap({ try? JSONDecoder().decode(Walk.self, from: $0) }),
           let t = Tours.read().all.first(where: { $0.id == was.tour }), let i = t.steps.firstIndex(of: was.verse) {
            (tour, at) = (t, i)
            if was.isOpen { screen = .tour } else { home = .tour }
        }
    }

    /// The tour being followed, by its stop's verse: a tour may grow with a new version.
    private struct Walk: Codable {
        let tour: String, verse: Int
        /// Whether the tour itself was on the screen, or a verse read from it.
        let isOpen: Bool
    }

    /// Remember the tour, for the next time the app opens.
    func keep() {
        let walk = tour.flatMap { t in screen == .tour || home == .tour ? Walk(tour: t.id, verse: t.steps[at], isOpen: screen == .tour) : nil }
        defaults.set(walk.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.walk)
    }

    /// The offer was answered, or the guide was opened another way.
    func answered() {
        guard offers else { return }
        defaults.set("done", forKey: Self.guided)
        offers = false
    }

    /// The stop the reader left the guide at, to carry on from.
    var left: String? {
        get { defaults.string(forKey: Self.guideStop) }
        set { defaults.set(newValue, forKey: Self.guideStop) }
    }

    // MARK: The tour

    fileprivate func begin(_ t: Tour, _ i: Int) {
        tour = t
        at = min(max(i, 0), t.steps.count - 1)
        home = nil
        screen = .tour
        mark()
    }

    func step(_ by: Int) { go(to: at + by) }

    func go(to i: Int) {
        guard let tour, tour.steps.indices.contains(i) else { return }
        at = i
        mark()
    }

    /// The stop a tour was left at, to carry on from. None at its start.
    func stopped(_ t: Tour) -> Int? { stops[t.id].flatMap(t.steps.firstIndex).flatMap { $0 > 0 ? $0 : nil } }

    private func mark() {
        guard let tour else { return }
        stops[tour.id] = at > 0 ? tour.steps[at] : nil
        defaults.set(stops, forKey: Self.places)
        keep()
    }

    /// Leave it. It carries on from this stop another time, unless that is its last.
    func endTour() {
        if let tour, at == tour.steps.count - 1 {
            stops[tour.id] = nil
            defaults.set(stops, forKey: Self.places)
        }
        tour = nil
        at = 0
        if screen == .tour { screen = nil }
        if home == .tour { home = nil }
        keep()
    }

    // MARK: Away, and back

    fileprivate func leave(for h: Home?) {
        home = h
        screen = nil
    }

    /// The reader has no more use for the way back.
    func settle() { if home == .tour { endTour() } else { home = nil } }

    fileprivate func comeBack() -> Bool {
        defer { home = nil }
        switch home {
        case .tour: screen = .tour
        case .wheel: screen = .wheel
        case .hubs: return true
        case nil: break
        }
        return false
    }
}

extension AppModel {
    /// Follow a tour, from its start or from one of its steps.
    func follow(_ t: Tour, at i: Int = 0) {
        sheet = nil
        around.begin(t, i)
    }

    func openWheel() {
        sheet = nil
        // The book on the page is the one at the foot.
        around.book = place.book
        around.pages = []
        around.screen = .wheel
    }

    func openGuide() {
        sheet = nil
        around.answered()
        around.screen = .guide
    }

    /// Open a verse on the page, lit and with its bar, and keep the way back.
    func read(_ v: Int, from h: Around.Home) {
        // The page that was under it comes before this way back, not after it.
        around.leave(for: nil)
        if h == .hubs { around.hub = v }
        open(verse: v)
        if focus != v { tap(v) }
        around.leave(for: h)
    }

    func comeBack() { if around.comeBack() { sheet = .explore } }
}

// MARK: Over the page

extension View {
    /// The screens that cover the page, and what is under them out of the way.
    func aroundScreens() -> some View { modifier(AroundScreens()) }
}

private struct AroundScreens: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    /// The page is out of VoiceOver's way. Not while a sheet still slides away over it: the page's keys then stay unreachable after.
    @State private var isUnder = false

    func body(content: Content) -> some View {
        let screen = app.around.screen
        content
            .accessibilityHidden(true, isEnabled: screen != nil && isUnder)
            .overlay {
                ZStack {
                    switch screen {
                    case .tour: TourWalk().transition(.opacity)
                    case .wheel: WheelScreen().transition(.opacity)
                    case .guide: GuideScreen().transition(.opacity)
                    case nil: EmptyView()
                    }
                }
                .animation(still ? nil : .easeOut(duration: 0.2), value: screen)
            }
            .onChange(of: screen) { AccessibilityNotification.ScreenChanged().post() }
            .task(id: screen == nil) {
                isUnder = false
                guard screen != nil else { return }
                try? await Task.sleep(for: .milliseconds(700))
                isUnder = !Task.isCancelled
            }
            #if DEBUG
            // To open one for a look: -debugAround tour, wheel, hubs, daily, explore, practice, mine or guide
            .task {
                let d = UserDefaults.standard
                guard !app.around.isPicture, let what = d.string(forKey: "debugAround"), app.around.screen == nil else { return }
                switch what {
                case "tour": if let t = await Tours.load().all.first(where: { $0.id == d.string(forKey: "debugTour") ?? "lamb" }) { app.follow(t, at: d.integer(forKey: "debugStep")) }
                case "wheel":
                    app.openWheel()
                    if d.object(forKey: "debugBook") != nil { app.around.book = d.integer(forKey: "debugBook") }
                case "hubs": app.around.path = [.hubs]; app.sheet = .explore
                case "daily": app.around.path = [.daily]; app.sheet = .explore
                case "explore": app.sheet = .explore
                case "practice": if let v = app.focus { app.sheet = .mine(.practice([Passage(verse: v, span: max(d.integer(forKey: "debugSpan"), 1))])) }
                case "mine": app.sheet = .mine(.list)
                case "guide": app.around.left = d.string(forKey: "debugStop"); app.openGuide()
                default: break
                }
            }
            #endif
    }
}

/// On the page, above the bar: back to the tour, the list or the wheel a verse was opened from.
struct HomeKey: View {
    let home: Around.Home
    @Environment(AppModel.self) private var app

    private var name: String {
        switch home {
        case .tour: "Back to the tour"
        case .hubs: "Back to the list"
        case .wheel: "Back to the wheel"
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            Button { app.comeBack() } label: {
                Label(name, systemImage: "arrow.uturn.backward")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color("Ink"))
                    .lineLimit(1)
                    .padding(.leading, 18)
                    .padding(.trailing, 6)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            Button { app.around.settle() } label: {
                Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted"))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(home == .tour ? "Leave the tour" : "Put this key away")
        }
        .buttonStyle(.plain)
        .background(Capsule().fill(Color("SurfaceRaised")))
        .overlay(Capsule().strokeBorder(Color("Hairline")))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.vertical, 6)
        // Some chapters on, the reader has settled in, and the key goes. A tour waits until it is ended.
        .onChange(of: app.place) { if home != .tour, app.trail.isEmpty { app.around.settle() } }
    }
}

// MARK: A verse in one of the lists

/// A passage with its words, on a card that opens it on the page.
struct AroundPassage: View {
    let verse: Int
    var span = 1
    /// Its place in a list, and what is said of it at the other end of the line.
    var number: Int?
    var note: String?
    let home: Around.Home
    @Environment(AppModel.self) private var app

    var body: some View {
        Button { app.read(verse, from: home) } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text((number.map { "\($0). " } ?? "") + app.atlas.label(verse, span: span)).font(.headline).foregroundStyle(Color("LinkBlue"))
                    Spacer(minLength: 0)
                    if let note { Text(note).font(.footnote).monospacedDigit().foregroundStyle(Color("Muted")) }
                }
                Text(app.atlas.words(verse, span: span)).scripture(scale: 0.85).foregroundStyle(Color("Ink"))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens it on the page")
    }
}

/// A page inside a sheet: its words, and the way back by the thumb.
struct AroundPage<Content: View>: View {
    let back: String
    let goBack: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) { content() }
                .frame(maxWidth: 640, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity)
        }
        // Words never slide under the handle.
        .padding(.top, 18)
        .background(Color("Page").ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button(action: goBack) { Text(back).frame(maxWidth: .infinity) }
                .buttonStyle(BigKey())
                .frame(maxWidth: 640)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .background { Color("Page").ignoresSafeArea() }
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// How a list was made: closed until it is asked for, as on the site.
struct HowChosen: View {
    let text: String
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { open.toggle() } label: {
                HStack(spacing: 6) {
                    Text("How these are chosen").font(.subheadline.weight(.medium))
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold)).rotationEffect(.degrees(open ? 180 : 0)).accessibilityHidden(true)
                }
                .foregroundStyle(Color("Muted"))
            }
            .buttonStyle(RowStyle())
            .accessibilityValue(open ? "Open" : "Closed")
            if open { Text(text).font(.subheadline).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true) }
        }
    }
}
