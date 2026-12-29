// Everyone's totals, as the counts server adds them up for the site (server/counts), and
// the words both sides of Insights use for names and numbers, the site's own
// (web/src/ui/insights/View.tsx).
//
// The app only asks for the totals, when the reader opens them. It sends nothing.

import Foundation

struct Everyone: Decodable, Sendable {
    /// A name and how many times: ["John.3.16", 14] in the file.
    struct Count: Decodable, Sendable {
        let id: String
        let n: Int
        init(from d: Decoder) throws {
            var c = try d.unkeyedContainer()
            id = try c.decode(String.self)
            n = try c.decode(Int.self)
        }
    }

    /// ["2026-12-29", visits, devices, seconds]
    struct Day: Decodable, Sendable {
        let day: String
        let visits: Int
        let secs: Int
        init(from d: Decoder) throws {
            var c = try d.unkeyedContainer()
            day = try c.decode(String.self)
            visits = try c.decode(Int.self)
            _ = try c.decode(Int.self)
            secs = try c.decode(Int.self)
        }
    }

    struct Sums: Decodable, Sendable {
        let n: [String: Int]
        /// The most opened verses (v), chapters by time (t), themes (h) and words (w).
        let top: [String: [Count]]
        /// How many different ones of a kind, and how many times in all.
        let sum: [String: [Int]]

        func total(_ kind: String) -> Int { sum[kind]?.last ?? 0 }
        var visits: Int { n["s.visits"] ?? 0 }
        var secs: Int { n["s.secs"] ?? 0 }
        /// Every button together.
        var pressed: Int { n.reduce(0) { $0 + ($1.key.hasPrefix("k.") ? $1.value : 0) } }
    }

    /// The first day counted, or nil before there is one.
    let since: String?
    let today: String
    let days: [Day]
    let all: Sums
    let month: Sums

    static let server = URL(string: "https://atlas-counts.sixteen1-6.workers.dev/")!
    static let site = URL(string: "https://everyversemap.com/insights")!

    static func load() async throws -> Everyone {
        var ask = URLRequest(url: server, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        ask.httpShouldHandleCookies = false
        let (data, reply) = try await URLSession.shared.data(for: ask)
        guard (reply as? HTTPURLResponse)?.statusCode == 200 else { throw AtlasError("The totals did not come.") }
        return try JSONDecoder().decode(Everyone.self, from: data)
    }
}

/// What each feature and button is called: the site's own lists, put in the app when it is
/// built (scripts/copy-data.sh), and what only the app has.
struct InsightNames: Decodable, Sendable {
    let features: [String: String]
    let buttons: [String: String]

    static let own = ["explore": "Explore", "daily": "Verse of the day", "talks": "Listen"]
    static let here: InsightNames = (try? JSONDecoder().decode(InsightNames.self, from: Data(contentsOf: Atlas.folder.appendingPathComponent("insights.json")))) ?? InsightNames(features: [:], buttons: [:])

    /// Every one there is, the most used first and then those not used yet.
    static func every(_ names: [String: String], _ kind: String, in n: [String: Int]) -> [(id: String, name: String, n: Int)] {
        names.map { (id: $0.key, name: $0.value, n: n["\(kind).\($0.key)"] ?? 0) }.sorted { ($1.n, $0.name) < ($0.n, $1.name) }
    }
}

enum InsightWords {
    static func many(_ n: Int, _ one: String, _ more: String? = nil) -> String { "\(n.formatted()) \(n == 1 ? one : more ?? "\(one)s")" }

    static func time(_ secs: Int) -> String {
        if secs < 60 { return many(secs, "second") }
        let min = Int((Double(secs) / 60).rounded())
        if min < 60 { return many(min, "minute") }
        let h = min / 60
        return min % 60 > 0 && h < 100 ? "\(many(h, "hour")) \(min % 60) min" : many(h, "hour")
    }

    /// "2.4", or "14" from ten on.
    static func average(_ n: Int, _ visits: Int) -> String {
        let each = Double(n) / Double(max(visits, 1))
        return each < 10 ? each.formatted(.number.precision(.fractionLength(0...1))) : Int(each.rounded()).formatted()
    }

    /// "2.4 a visit", or "once in 25 visits" for what is seldom used.
    static func perVisit(_ n: Int, _ visits: Int) -> String {
        let each = Double(n) / Double(max(visits, 1))
        return each >= 0.1 ? "\(average(n, visits)) a visit" : "once in \(Int((1 / each).rounded()).formatted()) visits"
    }

    /// "2026-12-29" as "December 29", with its year when that is not this one.
    static func day(_ name: String, short: Bool = false, now: Date = .now) -> String {
        guard let d = MineDays.date(name) else { return name }
        var style = Date.FormatStyle(locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian)).month(short ? .abbreviated : .wide).day()
        if name.prefix(4) != MineDays.name(now).prefix(4) { style = style.year() }
        return d.formatted(style)
    }

    /// "today, 9:41 AM"
    static func when(_ at: Date, now: Date = .now) -> String {
        let name = MineDays.name(at)
        let day = name == MineDays.name(now) ? "today" : name == MineDays.name(now, ahead: -1) ? "yesterday" : day(name, now: now)
        return "\(day), \(at.formatted(Date.FormatStyle(locale: Locale(identifier: "en_US")).hour().minute()))"
    }

    static func country(_ code: String) -> String { Locale(identifier: "en_US").localizedString(forRegionCode: code) ?? code }

    static func hour(_ h: Int) -> String {
        func at(_ n: Int) -> String { "\(n % 12 == 0 ? 12 : n % 12) \(n % 24 < 12 ? "AM" : "PM")" }
        return "\(at(h)) to \(at(h + 1))"
    }

    /// What the visits are counted by, and what the site calls each kind.
    static let kinds: [(kind: String, title: String, names: [String: String])] = [
        ("d", "Phone or computer", ["phone": "Phone", "tablet": "Tablet", "computer": "Computer"]),
        ("a", "Browser", ["chrome": "Chrome", "safari": "Safari", "firefox": "Firefox", "edge": "Edge", "samsung": "Samsung Internet", "other": "Another browser"]),
        ("n", "Light or dark", ["light": "Light", "dark": "Dark"]),
        ("l", "Simple, Study or Deep", ["simple": "Simple", "study": "Study", "deep": "Deep"]),
        ("b", "Translation", ["BSB": "Berean Standard Bible", "NET": "NET Bible", "ESV": "English Standard Version"]),
        ("r", "Where people came from", ["none": "Opened it directly", "other": "Another site", "google": "Google", "bing": "Bing", "duckduckgo": "DuckDuckGo", "yahoo": "Yahoo", "facebook": "Facebook", "instagram": "Instagram", "x": "X", "reddit": "Reddit", "youtube": "YouTube", "whatsapp": "WhatsApp", "github": "GitHub"]),
    ]
}
