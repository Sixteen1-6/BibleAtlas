// Where the reader is, and what is open over the page.

import SwiftUI

@MainActor @Observable
final class AppModel {
    enum Sheet: Identifiable, Equatable {
        case books
        case search
        case ownAudio
        case player
        case listen
        case photos
        case settings
        case explore
        case mine(MinePage)
        /// A note on a whole chapter.
        case chapter(String, Place)
        var id: String {
            switch self {
            case .books: "books"
            case .search: "search"
            case .ownAudio: "ownAudio"
            case .player: "player"
            case .listen: "listen"
            case .photos: "photos"
            case .settings: "settings"
            case .explore: "explore"
            case .mine(let page): page.id
            case .chapter(let id, _): id
            }
        }
    }

    let atlas: Atlas
    /// The tours, the wheel and the guide, and the way back to them.
    let around: Around
    /// What is the reader's own. The small app inside the guide has one of its own.
    let mine: MineStore
    /// The chapter on the page. Kept between visits.
    var place: Place {
        didSet {
            guard place != oldValue else { return }
            left = Spot(place: oldValue, verse: verseOnPage(oldValue))
            top = nil
            reading = nil
            // Two chapters on, the reader has settled in: the way back goes.
            if let landed, place != landed, atlas.chapter(landed, step: 1) != place, atlas.chapter(landed, step: -1) != place { trail = [] }
            // Already there by another way.
            while let last = trail.last, last.place == place, last.search == nil { trail.removeLast() }
            if let d = try? JSONEncoder().encode(place) { defaults.set(d, forKey: "place") }
        }
    }
    var sheet: Sheet? {
        didSet {
            if sheet == .books { focus = nil }
            if sheet != .search { searchBack = nil }
        }
    }
    /// The verse the reader tapped: it stays lit, and the bar is about it.
    private(set) var focus: Int?
    /// What the focused verse is open to.
    var tab = VerseTab.read
    /// How deep the reader has asked to go. Kept between visits.
    var depth: Depth {
        didSet {
            defaults.set(depth.rawValue, forKey: Depth.key)
            if depth < oldValue { asked = [] }
        }
    }
    /// Deeper parts of the verse in focus that were asked for by name. They are open
    /// on this verse only: the level itself changes nowhere but at its own switch.
    private(set) var asked: Set<VerseTab> = []
    /// Counts the taps on the key that is already lit: its screen goes back to its start.
    private(set) var again = 0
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
    struct Spot: Equatable, Codable {
        let place: Place
        let verse: Int?
        /// The verse that was in focus there, and what it was open to.
        var focus: Int?
        var tab = VerseTab.read
        var asked: Set<VerseTab> = []
        /// The page about the whole chapter that was open over it.
        var note: String?
        /// Left when a tour, the wheel or the list had led there: this way back comes before theirs.
        var isAway: Bool?
        /// The search that was open over it.
        var search: Sought?
        /// The list of the reader's own verses and notes was open over it.
        var isList: Bool?
    }

    /// A search a verse was followed from: its words, and the question whose answer was open.
    struct Sought: Equatable, Codable {
        var id = UUID()
        let words: String
        let question: String?
    }

    /// Where on a verse's screens the reader was when a verse was followed from them.
    struct Stay {
        /// The link that was lit, and whether every link was.
        var link: Int?, everyLink = false
        var journey: String?, stop = 0
        var writer: Int?
        /// The pages that were open, one over the other.
        var way: Way?
        /// How deep the list of the verse's notes was unfolded.
        var unfolded: Depth?
    }

    /// By verse: its screens take it up again on the way back.
    @ObservationIgnored var stays: [Int: Stay] = [:]
    /// The pages open on each of the verse's screens.
    @ObservationIgnored var ways: [VerseTab: Way] = [:]
    /// The pages over a verse's links, left by following a verse, with how long the way back then was.
    @ObservationIgnored var walks: [Int: (walk: LinkWalk, trail: Int)] = [:]
    /// The pages open over a chapter: now, by chapter when a verse was followed from them,
    /// and those the next one opens at.
    @ObservationIgnored var chapterWay: Way?
    @ObservationIgnored private var chapterStays: [Place: Way] = [:]
    @ObservationIgnored private(set) var chapterBack: Way?
    /// The search that is open, as it stands; each that a verse was followed from; and the
    /// one the search opens at when it is gone back to.
    @ObservationIgnored var searching: LeftSearch?
    @ObservationIgnored private var searches: [UUID: LeftSearch] = [:]
    @ObservationIgnored private(set) var searchBack: LeftSearch?
    /// The first verse in view on the page. Nothing is drawn from it.
    @ObservationIgnored var top: Int?
    @ObservationIgnored private var left: Spot?
    /// The chapter the last link or search led to.
    @ObservationIgnored private var landed: Place?
    /// Where the reading aloud has gone on to while the page held still under a verse.
    @ObservationIgnored private var reading: Place?
    @ObservationIgnored private let defaults: UserDefaults

    init(atlas: Atlas, defaults: UserDefaults = .standard, mine: MineStore? = nil) {
        self.mine = mine ?? .shared
        self.atlas = atlas
        self.defaults = defaults
        around = Around(defaults: defaults)
        let saved = defaults.data(forKey: "place").flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
        // A first visit opens on John 1, as the site does not hide where to start.
        let john = Place(book: atlas.books.firstIndex { $0.osis == "John" } ?? 0, chapter: 1)
        depth = defaults.string(forKey: Depth.key).flatMap(Depth.init) ?? .simple
        place = saved.flatMap { atlas.isPlace($0) ? $0 : nil } ?? john
        // Open at the line where the reader stopped.
        if let v = defaults.object(forKey: "top") as? Int, atlas.verses(in: place).dropFirst().contains(v) {
            arrival = Arrival(verse: v, quiet: true)
            top = v
        }
        // The phone closes apps by itself: a verse that was lit still is, and leads back.
        if let kept = defaults.data(forKey: "verse").flatMap({ try? JSONDecoder().decode(Kept.self, from: $0) }), kept.here.place == place,
           ([kept.here] + kept.trail).allSatisfy({ s in atlas.isPlace(s.place) && s.focus.map { atlas.verses(in: s.place).contains($0) } != false && s.verse.map { atlas.verses(in: s.place).contains($0) } != false }) {
            focus = kept.here.focus
            asked = kept.here.asked
            tab = shows(kept.here.tab) ? kept.here.tab : .read
            trail = kept.trail
            for i in trail.indices where trail[i].search?.words.isEmpty == true { trail[i].search = nil }
            landed = kept.landed
        }
        #if DEBUG
        // To open at a verse for a look: -debugVerse 26136 -debugTab links
        if let v = defaults.string(forKey: "debugVerse").flatMap(Int.init), v < atlas.n {
            place = atlas.place(of: v)
            arrival = Arrival(verse: v)
            focus = v
            trail = []
            tab = defaults.string(forKey: "debugTab").flatMap(VerseTab.init) ?? .read
            asked = [tab]
        }
        #endif
    }

    /// The verse at the top of the page, or nil at the chapter's start.
    private func verseOnPage(_ p: Place) -> Int? { top.flatMap { atlas.verses(in: p).dropFirst().contains($0) ? $0 : nil } }

    private struct Kept: Codable {
        let here: Spot
        let trail: [Spot]
        let landed: Place?
    }

    /// Remember the line, the verse in focus and the way back, for the next time the app opens.
    func keep() {
        defaults.set(verseOnPage(place), forKey: "top")
        let here = Spot(place: place, verse: nil, focus: focus, tab: tab, asked: asked)
        around.keep()
        defaults.set(focus == nil && trail.isEmpty ? nil : try? JSONEncoder().encode(Kept(here: here, trail: trail, landed: landed)), forKey: "verse")
    }

    // MARK: The verse in focus

    /// A tap on a verse of the page. A second one lets it go.
    func tap(_ v: Int) {
        if focus == v { return closeVerse() }
        tab = .read
        asked = []
        ways = [:]
        // Looked at anew, it starts as every verse does.
        stays[v]?.unfolded = nil
        stays[v]?.way = nil
        walks[v] = nil
        focus = v
    }

    func closeVerse() {
        focus = nil
        tab = .read
        asked = []
        // The reading had gone on, and the page would have gone with it.
        if let reading { swiped(to: reading) }
    }

    /// Whether a part of the verse in focus is open to the reader: by the level, or asked for by name.
    func shows(_ t: VerseTab) -> Bool { depth >= t.depth || asked.contains(t) }

    /// Go to a part of the verse, or back to its start when it is already open.
    func go(_ t: VerseTab) {
        if t == tab { again += 1 }
        if !shows(t) { asked.insert(t) }
        tab = t
    }

    /// The page of one of a verse's notes, from its mark in the text, where its way back leads.
    func open(note id: String, on v: Int) {
        let home = focus == v ? Way.Home.verse : .page
        if focus != v { tap(v) }
        stays[v, default: .init()].way = Way(path: [.note(id, at: .simple)], home: home, tab: .more)
        go(.more)
    }

    /// The page of a note on a whole chapter.
    func open(chapterNote id: String, on p: Place) {
        chapterBack = nil
        sheet = .chapter(id, p)
    }

    // MARK: Going places

    func open(_ p: Place) { show(p, nil) }

    /// Close what is open and show this verse in its chapter. From another verse's
    /// screens, or a search, the reader is looking at verses, so this one is then in focus.
    func open(verse v: Int) {
        if let focus, focus != v, let way = ways[tab], !way.path.isEmpty { stays[focus, default: .init()].way = way }
        var note: String?
        if case .chapter(let id, let p)? = sheet, p == place {
            note = id
            chapterStays[p] = chapterWay
        }
        var search: Sought?
        if sheet == .search, let now = searching {
            let s = Sought(words: now.isHelp ? "" : now.words, question: now.question)
            searches = searches.filter { id, _ in trail.contains { $0.search?.id == id } }
            searches[s.id] = now
            search = s
        }
        let isList = sheet == .mine(.list)
        remember(leavingFor: atlas.place(of: v), verse: v, note: note, search: search, isList: isList)
        show(atlas.place(of: v), Arrival(verse: v), focus: focus == nil && sheet != .search && !isList ? nil : v)
    }

    /// The same for a whole chapter that was searched for.
    func open(found p: Place) {
        remember(leavingFor: p)
        show(p, nil)
    }

    private func show(_ p: Place, _ a: Arrival?, focus v: Int? = nil, tab t: VerseTab = .read, asked names: Set<VerseTab> = []) {
        guard atlas.isPlace(p) else { return }
        if focus != v { ways = [:] }
        focus = v
        asked = names
        tab = shows(t) ? t : .read
        place = p
        arrival = a
        if let a { top = a.verse }
        sheet = nil
        keep()
    }

    private func remember(leavingFor p: Place, verse v: Int? = nil, note: String? = nil, search: Sought? = nil, isList: Bool = false) {
        // In the same chapter only a page over the text is worth a way back: a verse's own, the chapter's, a search, or the reader's list.
        guard p != place || note != nil || search != nil || isList || (focus != nil && focus != v) else { return }
        trail = trail.suffix(9) + [Spot(place: place, verse: verseOnPage(place), focus: focus, tab: tab, asked: asked, note: note, search: search, isList: isList ? true : nil)]
        landed = p
        if around.home != nil { trail[trail.count - 1].isAway = true }
    }

    /// Where the key above the bar leads, unless the reader is at that verse already.
    var back: Spot? { trail.last.flatMap { $0.note == nil && $0.search == nil && $0.isList == nil && $0.focus != nil && $0.focus == focus ? nil : $0 } }

    /// Back to where the last link or search was followed from.
    func goBack() {
        guard let s = trail.popLast() else { return }
        landed = s.place
        show(s.place, s.verse.map { Arrival(verse: $0, quiet: true) }, focus: s.focus, tab: s.tab, asked: s.asked)
        if let note = s.note {
            chapterBack = chapterStays[s.place]
            sheet = .chapter(note, s.place)
        }
        if s.isList == true { sheet = .mine(.list) }
        if let search = s.search {
            // The app was closed since: its words are looked for anew.
            searchBack = searches[search.id] ?? LeftSearch(words: search.words, question: search.question)
            sheet = .search
        }
    }

    func turn(_ step: Int) {
        guard let p = atlas.chapter(place, step: step) else { return }
        // Back in the chapter just left, the page is where it was.
        let verse = left?.place == p ? left?.verse : nil
        show(p, verse.map { Arrival(verse: $0, quiet: true) })
        AccessibilityNotification.Announcement(atlas.title(p)).post()
    }

    /// The reading aloud went on to another chapter, or stopped. The page goes with it
    /// if it was on the chapter being read. A reader who is looking into a verse stays
    /// with it, and the page catches up when they let it go.
    func follow(from old: Place?, to p: Place?) {
        guard let old, let p else { return reading = nil }
        guard old == place || old == reading else { return }
        if focus == nil { swiped(to: p) } else { reading = p }
    }

    func swiped(to p: Place) {
        reading = nil
        closeVerse()
        arrival = nil
        place = p
        keep()
    }

    func arrived(at a: Arrival) { if arrival == a { arrival = nil } }
}
