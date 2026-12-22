// Where the reader is, and what is open over the page.

import SwiftUI

@MainActor @Observable
final class AppModel {
    enum Sheet: Identifiable, Equatable {
        case books
        case search
        case verse(Int)
        case ownAudio
        case player
        case settings
        var id: String {
            switch self {
            case .books: "books"
            case .search: "search"
            case .verse: "verse"
            case .ownAudio: "ownAudio"
            case .player: "player"
            case .settings: "settings"
            }
        }
    }

    let atlas: Atlas
    /// The chapter on the page. Kept between visits.
    var place: Place {
        didSet {
            guard place != oldValue else { return }
            left = Spot(place: oldValue, verse: verseOnPage(oldValue))
            top = nil
            // Two chapters on, the reader has settled in: the way back goes.
            if let landed, place != landed, atlas.chapter(landed, step: 1) != place, atlas.chapter(landed, step: -1) != place { trail = [] }
            // Already there by another way.
            while trail.last?.place == place { trail.removeLast() }
            if let d = try? JSONEncoder().encode(place) { defaults.set(d, forKey: "place") }
        }
    }
    var sheet: Sheet?
    /// A verse the page should bring into view, once: the reader clears it.
    private(set) var arrival: Arrival?
    /// Where the reader was before following a link or a search, the last one last.
    private(set) var trail: [Spot] = []

    struct Arrival: Equatable {
        let verse: Int
        /// Back where the reader was: at the top of the page, and not lit.
        var quiet = false
    }

    /// A chapter, and the verse at the top of the page unless that is its start.
    struct Spot: Equatable {
        let place: Place
        let verse: Int?
    }

    /// The first verse in view on the page. Nothing is drawn from it.
    @ObservationIgnored var top: Int?
    @ObservationIgnored private var left: Spot?
    /// The chapter the last link or search led to.
    @ObservationIgnored private var landed: Place?
    @ObservationIgnored private let defaults: UserDefaults

    init(atlas: Atlas, defaults: UserDefaults = .standard) {
        self.atlas = atlas
        self.defaults = defaults
        let saved = defaults.data(forKey: "place").flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
        // A first visit opens on John 1, as the site does not hide where to start.
        let john = Place(book: atlas.books.firstIndex { $0.osis == "John" } ?? 0, chapter: 1)
        place = saved.flatMap { atlas.isPlace($0) ? $0 : nil } ?? john
        // Open at the line where the reader stopped.
        if let v = defaults.object(forKey: "top") as? Int, atlas.verses(in: place).dropFirst().contains(v) {
            arrival = Arrival(verse: v, quiet: true)
            top = v
        }
    }

    /// The verse at the top of the page, or nil at the chapter's start.
    private func verseOnPage(_ p: Place) -> Int? { top.flatMap { atlas.verses(in: p).dropFirst().contains($0) ? $0 : nil } }

    /// Remember the line, for the next time the app opens.
    func keepTop() { defaults.set(verseOnPage(place), forKey: "top") }

    func open(_ p: Place) { show(p, nil) }

    /// Close what is open and show this verse in its chapter.
    func open(verse v: Int) {
        remember(leavingFor: atlas.place(of: v))
        show(atlas.place(of: v), Arrival(verse: v))
    }

    /// The same for a whole chapter that was searched for.
    func open(found p: Place) {
        remember(leavingFor: p)
        show(p, nil)
    }

    private func show(_ p: Place, _ a: Arrival?) {
        guard atlas.isPlace(p) else { return }
        place = p
        arrival = a
        if let a { top = a.verse }
        sheet = nil
        keepTop()
    }

    private func remember(leavingFor p: Place) {
        guard p != place else { return }
        trail = trail.suffix(9) + [Spot(place: place, verse: verseOnPage(place))]
        landed = p
    }

    /// Back to where the last link or search was followed from.
    func goBack() {
        guard let s = trail.popLast() else { return }
        landed = s.place
        show(s.place, s.verse.map { Arrival(verse: $0, quiet: true) })
    }

    func turn(_ step: Int) {
        guard let p = atlas.chapter(place, step: step) else { return }
        // Back in the chapter just left, the page is where it was.
        let verse = left?.place == p ? left?.verse : nil
        show(p, verse.map { Arrival(verse: $0, quiet: true) })
        AccessibilityNotification.Announcement(atlas.title(p)).post()
    }

    /// The page went on by itself, or by a swipe.
    func follow(to p: Place) {
        arrival = nil
        place = p
        keepTop()
    }

    func arrived(at a: Arrival) { if arrival == a { arrival = nil } }
}
