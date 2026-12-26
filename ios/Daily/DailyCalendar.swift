// Which days of the year have verses of their own: the great days of the church,
// family days, the seasons. Worked out from the date and the phone's region alone,
// in whole days, so no clock or time zone can move one.

import Foundation

/// A day by the calendar on the wall: no hour, no time zone.
struct DailyDay: Hashable, Comparable, Sendable {
    /// Days after January 1, 1970.
    let n: Int

    init(n: Int) { self.n = n }

    init(_ year: Int, _ month: Int, _ day: Int) {
        let y = month > 2 ? year : year - 1, era = (y >= 0 ? y : y - 399) / 400, inEra = y - era * 400
        let ofYear = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        n = era * 146_097 + inEra * 365 + inEra / 4 - inEra / 100 + ofYear - 719_468
    }

    /// The reader's own day at this moment, whatever calendar the phone is set to.
    init(_ date: Date, in zone: TimeZone = .current) {
        let c = DailyDay.calendar(zone).dateComponents([.year, .month, .day], from: date)
        self.init(c.year!, c.month!, c.day!)
    }

    static func calendar(_ zone: TimeZone) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        return c
    }

    var year: Int {
        let z = n + 719_468, era = (z >= 0 ? z : z - 146_096) / 146_097, inEra = z - era * 146_097
        let y = (inEra - inEra / 1460 + inEra / 36_524 - inEra / 146_096) / 365 + era * 400
        // The count above starts its years in March.
        return self >= DailyDay(y + 1, 1, 1) ? y + 1 : y
    }

    /// Monday is 0.
    var weekday: Int { DailyDay.mod(n + 3, 7) }

    /// Never negative, also for days before the count began.
    static func mod(_ a: Int, _ b: Int) -> Int { ((a % b) + b) % b }
    static func < (a: DailyDay, b: DailyDay) -> Bool { a.n < b.n }
    static func + (a: DailyDay, by: Int) -> DailyDay { DailyDay(n: a.n + by) }
    static func - (a: DailyDay, by: Int) -> DailyDay { DailyDay(n: a.n - by) }
}

enum DailyCalendar {
    /// A day that has a list of verses of its own.
    struct Marked: Equatable, Sendable {
        let list: String
        /// Its place among the days of that list in one year.
        let place: Int
        /// The name shown with the verse. Tender days have none: the verse is simply kind.
        let name: String?
        /// The year its season began: January 2 belongs to the Christmas before it.
        let year: Int
    }

    /// Easter of the western churches.
    static func easter(_ y: Int) -> DailyDay {
        let a = y % 19, b = y / 100, c = y % 100, d = b / 4, e = b % 4, f = (b + 8) / 25, g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30, i = c / 4, k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451, n = h + l - 7 * m + 114
        return DailyDay(y, n / 31, n % 31 + 1)
    }

    /// The first (1), second ... of a weekday in a month, or its last (-1). Monday is 0.
    static func nth(_ y: Int, _ month: Int, _ weekday: Int, _ n: Int) -> DailyDay {
        if n < 0 {
            let end = (month == 12 ? DailyDay(y + 1, 1, 1) : DailyDay(y, month + 1, 1)) - 1
            return end - DailyDay.mod(end.weekday - weekday, 7)
        }
        let first = DailyDay(y, month, 1)
        return first + DailyDay.mod(weekday - first.weekday, 7) + 7 * (n - 1)
    }

    /// Where the seasons are turned about.
    static let south: Set<String> = Set("AU NZ ZA LS SZ NA BW AR CL UY PY".split(separator: " ").map(String.init))
    /// Where there are no four seasons to speak of.
    static let middle: Set<String> = Set("AO BF BI BJ BN BO BR CD CF CG CI CM CO CR CU DO EC ET FJ GA GF GH GM GN GP GQ GT GW GY HN HT ID JM KE KH KI KM LA LK LR MG MH ML MM MQ MR MU MV MW MY MZ NE NG NI NR PA PE PG PH PR PW RE RW SB SC SD SG SL SN SO SR SS ST SV TD TG TH TL TO TT TV TZ UG VE VN VU WS YE YT ZM ZW HK MO TW GU AS VI KY AW CW BB BS BZ DM GD LC VC AG KN".split(separator: " ").map(String.init))

    private static let sundays = ["First", "Second", "Third", "Fourth"].map { "\($0) Sunday of Advent" }

    /// The marked days whose season begins in this year, the strongest first.
    static func beginning(in y: Int, region r: String) -> [(day: DailyDay, marked: Marked)] {
        var out: [(DailyDay, Marked)] = []
        func add(_ day: DailyDay, _ list: String, _ place: Int = 0, _ name: String? = nil) {
            out.append((day, Marked(list: list, place: place, name: name, year: y)))
        }
        let e = easter(y), advent = DailyDay(y, 11, 27) + DailyDay.mod(6 - DailyDay(y, 11, 27).weekday, 7)
        let isUS = r == "US", isCanada = r == "CA", isBritain = r == "GB" || r == "IE", isPacific = r == "AU" || r == "NZ"

        // The great days.
        add(DailyDay(y, 12, 24), "christmas-eve", 0, "Christmas Eve")
        add(DailyDay(y, 12, 25), "christmas-day", 0, "Christmas Day")
        add(e - 7, "palm-sunday", 0, "Palm Sunday")
        for i in 0..<3 { add(e - (6 - i), "holy-week", i) }
        add(e - 3, "maundy-thursday", 0, "Maundy Thursday")
        add(e - 2, "good-friday", 0, "Good Friday")
        add(e - 1, "holy-saturday", 0, "Holy Saturday")
        add(e, "easter", 0, "Easter")

        // Single days of the church, the year and thanks.
        add(e - 46, "ash-wednesday", 0, "Ash Wednesday")
        add(e + 39, "ascension", 0, "Ascension Day")
        add(e + 49, "pentecost", 0, "Pentecost")
        add(DailyDay(y, 1, 1), "new-years-day", 0, "New Year’s Day")
        add(DailyDay(y, 1, 6), "epiphany", 0, "Epiphany")
        add(DailyDay(y, 12, 31), "new-years-eve", 0, "New Year’s Eve")
        let thanks = isUS ? nth(y, 11, 3, 4) : isCanada ? nth(y, 10, 0, 2) : nil
        if let thanks { add(thanks, "thanksgiving", 0, "Thanksgiving") }

        // Family, then country.
        if isUS || isCanada || isPacific { add(nth(y, 5, 6, 2), "mothers-day") }
        if isBritain { add(e - 21, "mothers-day") }
        if isUS || isCanada || isBritain { add(nth(y, 6, 6, 3), "fathers-day") }
        if isPacific { add(nth(y, 9, 6, 1), "fathers-day") }
        if isUS || isCanada || isBritain || isPacific { add(DailyDay(y, 2, 14), "love", 0, "Valentine’s Day") }
        if isUS {
            add(nth(y, 1, 0, 3), "justice", 0, "Martin Luther King Jr. Day")
            add(DailyDay(y, 6, 19), "justice", 1, "Juneteenth")
            add(DailyDay(y, 7, 4), "country", 0, "Independence Day")
            add(nth(y, 5, 0, -1), "remembrance", 0)
            add(DailyDay(y, 9, 11), "remembrance", 1)
            add(DailyDay(y, 11, 11), "remembrance", 2)
        }
        if isCanada {
            add(DailyDay(y, 7, 1), "country", 0, "Canada Day")
            add(DailyDay(y, 11, 11), "remembrance", 2)
        }
        if r == "GB" { add(nth(y, 11, 6, 2), "remembrance", 2) }
        if isPacific {
            add(DailyDay(y, 4, 25), "remembrance", 0)
            add(DailyDay(y, 11, 11), "remembrance", 2)
        }
        if isUS || isCanada { add(nth(y, 9, 0, 1), "work", 0, isUS ? "Labor Day" : "Labour Day") }
        add(e + 56, "trinity", 0, "Trinity Sunday")

        // The seasons of the church, and the days round Thanksgiving.
        if let thanks { for (i, k) in [-3, -2, -1, 1, 2].enumerated() { add(thanks + k, "thanks-days", i) } }
        func sunday(_ day: DailyDay) -> String? { (day.n - advent.n) % 7 == 0 ? sundays[(day.n - advent.n) / 7] : nil }
        for i in 0..<(DailyDay(y, 12, 17).n - advent.n) { add(advent + i, "advent", i, sunday(advent + i)) }
        for i in 0..<7 { add(DailyDay(y, 12, 17 + i), "bethlehem", i, sunday(DailyDay(y, 12, 17 + i))) }
        for i in 0..<5 { add(DailyDay(y, 12, 26 + i), "after-christmas", i) }
        for i in 0..<4 { add(DailyDay(y + 1, 1, 2 + i), "after-christmas", 5 + i) }
        for k in 0..<5 { add(e + (7 * k - 42), "lent", k) }
        for i in 0..<6 { add(e + (1 + i), "easter-week", i) }

        // Beginnings and ends.
        add(DailyDay(y, 1, 7) + DailyDay.mod(-DailyDay(y, 1, 7).weekday, 7), "beginnings", 0)
        if isUS { add(nth(y, 8, 0, 3), "beginnings", 1) }
        if isUS || isCanada || isBritain { add(nth(y, 9, 0, 1) + 1, "beginnings", 2) }
        if isPacific { add(nth(y, 2, 0, 1), "beginnings", 1) }
        if isUS { add(nth(y, 6, 4, 1), "endings") }
        if isCanada || isBritain { add(nth(y, 6, 4, -1), "endings") }

        // Two days in each season, on dates that move from year to year.
        if !r.isEmpty, !middle.contains(r) {
            for (name, north) in [("spring", 3), ("summer", 6), ("autumn", 9), ("winter", 12)] {
                let m = south.contains(r) ? (north + 5) % 12 + 1 : north
                for k in 0..<2 { add(DailyDay(y, m, 1) + (42 * k + (11 * y + 17 * k + 5 * m) % 42), name, k) }
            }
        }
        return out
    }

    /// What this day is, or nil for an ordinary one. Where two meet, the stronger has it.
    static func marked(_ day: DailyDay, region: String) -> Marked? {
        let y = day.year
        return (y - 1...y).flatMap { beginning(in: $0, region: region).enumerated().filter { $0.element.day == day } }
            .min { $0.offset < $1.offset }?.element.marked
    }
}
