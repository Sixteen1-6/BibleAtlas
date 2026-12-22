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
        didSet { if let d = try? JSONEncoder().encode(place) { UserDefaults.standard.set(d, forKey: "place") } }
    }
    var sheet: Sheet?
    /// A verse the page should bring into view and light, once: the reader clears it.
    var arriveAt: Int?

    init(atlas: Atlas) {
        self.atlas = atlas
        let saved = UserDefaults.standard.data(forKey: "place").flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
        // A first visit opens on John 1, as the site does not hide where to start.
        let john = Place(book: atlas.books.firstIndex { $0.osis == "John" } ?? 0, chapter: 1)
        place = saved.flatMap { atlas.isPlace($0) ? $0 : nil } ?? john
    }

    func open(_ p: Place) {
        guard atlas.isPlace(p) else { return }
        arriveAt = nil
        place = p
        sheet = nil
    }

    /// Close what is open and show this verse in its chapter.
    func open(verse v: Int) {
        place = atlas.place(of: v)
        arriveAt = v
        sheet = nil
    }

    func turn(_ step: Int) {
        if let p = atlas.chapter(place, step: step) {
            arriveAt = nil
            place = p
        }
    }
}
