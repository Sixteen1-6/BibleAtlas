// The verse of a day: the same in every widget and in the app, worked out on the
// phone from the date and the region. Nothing is asked for, kept or sent.
//
// daily.json names the verses of each list and of the ordinary days, in an order
// settled beforehand so that none comes back within a year. daily-words.json has
// their words: scripts/daily-words.sh makes it from the site's Bible at each build.
// New verses go in a new edition that starts on a coming January 1, so that no day
// before it changes.

import Foundation

struct DailyVerse: Equatable, Sendable {
    static let kind = "verse-of-the-day"

    /// One verse, or two or three that make one thought.
    struct Passage: Hashable, Sendable {
        /// "Lam.3.22-23"
        let osis: String
        /// "Lamentations 3:22–23"
        let name: String
        let words: String

        /// What a tap opens: the passage's first verse.
        var address: URL { URL(string: "bibleatlas://verse/\(osis.prefix { $0 != "-" })")! }
    }

    let verse: Passage
    /// For the Lock Screen and the small widget. The same as `verse` where that is short enough.
    let short: Passage
    /// "Christmas Day", or nil on most days.
    let day: String?

    /// The verse of the day that is now, for the region the phone is set to.
    static func on(_ date: Date, region: String = Locale.current.region?.identifier ?? "") -> DailyVerse {
        DailyBook.shared.verse(DailyDay(date), region: region)
    }

    /// Now, and then the first moment of each day after it, on this phone's own clock.
    /// Not "midnight": where the clocks change at midnight, that hour does not exist.
    static func starts(from now: Date, count: Int, in zone: TimeZone = .current) -> [Date] {
        let c = DailyDay.calendar(zone), today = c.startOfDay(for: now)
        return [now] + (1..<count).map { c.startOfDay(for: c.date(byAdding: .day, value: $0, to: today)!) }
    }
}

struct DailyBook: Sendable {
    struct Edition: Decodable, Sendable {
        let from: String
        /// A verse, and a short one of the same day where it is too long for the Lock Screen.
        let lists: [String: [[String]]]
        let ordinary: [[String]]

        var start: DailyDay {
            let p = from.split(separator: "-").compactMap { Int($0) }
            return DailyDay(p[0], p[1], p[2])
        }
    }

    /// How many days of a year each list serves.
    static let places = [
        "advent": 20, "bethlehem": 7, "after-christmas": 9, "lent": 5, "holy-week": 3, "easter-week": 6, "thanks-days": 5,
        "justice": 2, "remembrance": 3, "beginnings": 3, "spring": 2, "summer": 2, "autumn": 2, "winter": 2,
    ]

    let editions: [Edition]
    /// Each passage's name and its words.
    let words: [String: [String]]

    /// Both files are made when the app is built, and the build stops when a verse is missing.
    static let shared: DailyBook = {
        struct File: Decodable { let editions: [Edition] }
        func read<T: Decodable>(_ name: String, _ type: T.Type) -> T {
            try! JSONDecoder().decode(type, from: Data(contentsOf: Bundle.main.url(forResource: name, withExtension: "json")!))
        }
        return DailyBook(editions: read("daily", File.self).editions, words: read("daily-words", [String: [String]].self))
    }()

    /// The list a day draws from ("ordinary" for most), its turn there, and the day's name.
    func turn(_ day: DailyDay, region: String) -> (edition: Edition, list: String, turn: Int, name: String?) {
        let e = editions.last { $0.start <= day } ?? editions[0]
        guard let m = DailyCalendar.marked(day, region: region) else {
            return (e, "ordinary", DailyDay.mod(day.n - e.start.n, e.ordinary.count), nil)
        }
        return (e, m.list, DailyDay.mod(m.year * (Self.places[m.list] ?? 1) + m.place, e.lists[m.list]!.count), m.name)
    }

    func verse(_ day: DailyDay, region: String) -> DailyVerse {
        let t = turn(day, region: region), pair = (t.edition.lists[t.list] ?? t.edition.ordinary)[t.turn]
        return DailyVerse(verse: passage(pair[0]), short: passage(pair.last!), day: t.name)
    }

    func passage(_ osis: String) -> DailyVerse.Passage {
        let w = words[osis]!
        return .init(osis: osis, name: w[0], words: w[1])
    }
}
