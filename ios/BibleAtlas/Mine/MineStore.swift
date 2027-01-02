// The reader's own things while the app is open. Every change is on the page at once
// and in the file right after; nothing here is ever sent anywhere.

import SwiftUI

@MainActor @Observable
final class MineStore {
    static let shared = MineStore(file: .home)

    private(set) var kept: MineKept {
        didSet {
            let now = kept.highlights.mapValues(\.color), with = Set(kept.notes.keys)
            if colors != now { colors = now }
            if written != with { written = with }
        }
    }
    /// What the page shows of it: the color of a verse, and which have a note. By themselves,
    /// so that a letter typed in a note does not draw every verse of the page again.
    private(set) var colors: [String: String] = [:]
    private(set) var written: Set<String> = []
    /// Today, by the reader's clock, also when the app was left open overnight.
    private(set) var today: String
    /// False once the phone has refused to keep something, as when it is full.
    private(set) var keeps = true
    /// The file that could not all be read. It was put aside, not thrown away.
    private(set) var aside: URL?
    /// What was last taken out, or changed all at once, so that it can be put back.
    private(set) var undo: Undo?
    /// Whether the colors and keys for the verse in focus are open.
    var isMarking = false

    struct Undo: Equatable {
        let words: String
        /// Each entry as it was; nil where there was none.
        var learning: [String: MineKept.Learning?] = [:]
        var notes: [String: MineKept.Note?] = [:]
        var highlights: [String: MineKept.Highlight?] = [:]
    }

    /// What the small app inside the guide shows as kept. It is written nowhere.
    @ObservationIgnored private var isPicture = false
    @ObservationIgnored private let file: MineFile
    @ObservationIgnored private let clock: () -> Date
    /// The phone would not give the file. Until it does, nothing is written over it.
    @ObservationIgnored private var isShut = false
    @ObservationIgnored private var needsAside = false
    @ObservationIgnored private var changed = false
    @ObservationIgnored private var writing: Task<Void, Never>?

    init(file: MineFile, clock: @escaping () -> Date = Date.init) {
        self.file = file
        self.clock = clock
        kept = MineKept()
        today = MineDays.name(clock())
        open()
        for name in [UIApplication.didBecomeActiveNotification, UIApplication.significantTimeChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.wake() }
            }
        }
    }

    /// For a picture of the app.
    init(picture: MineKept) {
        isPicture = true
        file = MineFile(url: URL.temporaryDirectory.appendingPathComponent("guide-picture.json"))
        clock = Date.init
        kept = picture
        colors = picture.highlights.mapValues(\.color)
        written = Set(picture.notes.keys)
        today = MineDays.name(.now)
    }

    private func open() {
        switch file.read() {
        case .shut:
            isShut = true
        case .kept(let found, let whole):
            isShut = false
            needsAside = !whole
            aside = whole ? file.lastAside : file.url
            // What was changed while the file was shut stands over what it holds.
            kept = MineKept(
                learning: found.learning.merging(kept.learning) { $1 },
                notes: found.notes.merging(kept.notes) { $1 },
                highlights: found.highlights.merging(kept.highlights) { $1 }
            )
        }
    }

    func wake() {
        let now = MineDays.name(clock())
        if today != now { today = now }
        if isShut {
            open()
            if !isShut, !keeps { save() }
        } else if !keeps {
            save()
        }
    }

    private func save() {
        guard !isPicture else { return }
        changed = true
        guard writing == nil else { return }
        writing = Task {
            // Typing changes a note faster than a file is written: the last state is what counts.
            while changed {
                changed = false
                if isShut { open() }
                guard !isShut else {
                    keeps = false
                    break
                }
                let now = kept, old = needsAside, file = file
                let done = await Task.detached(priority: .userInitiated) { Result { try file.write(now, aside: old) } }.value
                switch done {
                case .success(let put):
                    needsAside = false
                    if let put { aside = put }
                    if !keeps { keeps = true }
                case .failure:
                    keeps = false
                }
            }
            writing = nil
        }
    }

    /// Once everything so far is in the file.
    func settled() async { await writing?.value }

    private func change(_ make: (inout MineKept) -> Void) {
        make(&kept)
        save()
    }

    private var now: String { clock().formatted(.iso8601.year().month().day().dateSeparator(.dash).time(includingFractionalSeconds: true).timeSeparator(.colon)) + "Z" }

    // MARK: Highlights

    func highlight(_ id: String, _ color: String) {
        guard kept.highlights[id]?.color != color else { return }
        undo = nil
        change { $0.highlights[id] = .init(color: color, at: now) }
    }

    func removeHighlight(_ id: String) {
        guard let was = kept.highlights[id] else { return }
        undo = Undo(words: "Highlight removed.", highlights: [id: was])
        change { $0.highlights[id] = nil }
    }

    // MARK: Notes

    /// Keep a note as it now reads; an empty one is taken out.
    func write(_ id: String, _ text: String) {
        let isEmpty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard isEmpty ? kept.notes[id] != nil : kept.notes[id]?.text != text else { return }
        undo = nil
        change { $0.notes[id] = isEmpty ? nil : .init(text: text, at: now) }
    }

    /// Take a note out. `was` is how it read before the reader began to erase it by hand.
    func removeNote(_ id: String, was: MineKept.Note? = nil) {
        guard let was = was ?? kept.notes[id] else { return }
        undo = Undo(words: "Note deleted.", notes: [id: was])
        if kept.notes[id] != nil { change { $0.notes[id] = nil } }
    }

    // MARK: Learning by heart

    /// The verses and passages to practice today, the longest waiting first. What is part of
    /// a passage that was said in full waits with it.
    var due: [String] {
        let isDue = MineDays.isDue(today)
        return kept.learning.filter { isDue($0.value.due) && kept.cover(of: $0.key) == nil }.sorted { ($0.value.due, $0.key) < ($1.value.due, $1.key) }.map(\.key)
    }

    /// Begin learning a verse or a passage. It waits for today until it has been said once.
    func startLearning(_ id: String) {
        guard kept.learning[id] == nil else { return }
        undo = nil
        change { $0.learning[id] = .init(step: 0, due: MineDays.name(clock())) }
    }

    /// The reader has said the verse, by heart or not quite. Returns the day it comes back.
    @discardableResult func said(_ id: String, byHeart: Bool) -> String {
        let now = clock(), was = kept.learning[id] ?? .init(step: 0, due: MineDays.name(now))
        // Practice ahead of its day is welcome, and leaves the day as it was.
        if byHeart, !MineDays.isDue(MineDays.name(now))(was.due) { return was.due }
        undo = nil
        let step = byHeart ? was.step + 1 : min(was.step, 1)
        let due = MineDays.name(now, ahead: byHeart ? MineDays.back[min(was.step, MineDays.back.count - 1)] : 1)
        change { $0.learning[id] = .init(step: step, due: due) }
        return due
    }

    func removeLearning(_ id: String) {
        guard let was = kept.learning[id] else { return }
        undo = Undo(words: "Taken off your list.", learning: [id: was])
        change { $0.learning[id] = nil }
    }

    // MARK: Putting back

    func putBack() {
        guard let u = undo else { return }
        undo = nil
        change { k in
            for (id, was) in u.learning { k.learning[id] = was }
            for (id, was) in u.notes { k.notes[id] = was }
            for (id, was) in u.highlights { k.highlights[id] = was }
        }
    }

    func forgetUndo() { undo = nil }

    /// Add what a saved copy holds. Nothing that is here is lost: two notes on one verse are
    /// both kept, one under the other. Returns how many verses it changed something on.
    @discardableResult func bringBack(_ copy: MineKept) -> Int {
        var next = kept, was = Undo(words: "")
        for (id, l) in copy.learning {
            let here = kept.learning[id]
            guard here.map({ ($0.step, $0.due) < (l.step, l.due) }) ?? true else { continue }
            next.learning[id] = l
            was.learning[id] = .some(here)
        }
        for (id, n) in copy.notes {
            let here = kept.notes[id], text = n.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, here?.text.contains(text) != true else { continue }
            next.notes[id] = here.map { text.contains($0.text.trimmingCharacters(in: .whitespacesAndNewlines)) ? n : .init(text: "\($0.text)\n\n\(text)", at: now) } ?? n
            was.notes[id] = .some(here)
        }
        for (id, h) in copy.highlights {
            let here = kept.highlights[id]
            // A copy with no time on it did not say the color either: what is here stands.
            guard here.map({ $0.color != h.color && $0.at < h.at }) ?? true else { continue }
            next.highlights[id] = h.at.isEmpty ? .init(color: h.color, at: now) : h
            was.highlights[id] = .some(here)
        }
        let verses = Set(was.learning.keys).union(was.notes.keys).union(was.highlights.keys).count
        guard verses > 0 else { return 0 }
        undo = Undo(words: was.learning.keys.contains { $0.contains("-") } ? "Your copy was brought back." : verses == 1 ? "Brought back on 1 verse." : "Brought back on \(verses) verses.", learning: was.learning, notes: was.notes, highlights: was.highlights)
        change { $0 = next }
        return verses
    }
}

/// Days as the site names and counts them.
enum MineDays {
    /// Days until a verse comes back, by how many times it has been said: the next
    /// day, a few days later, a week later, then once a month.
    static let back = [1, 3, 7, 30]

    private static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    /// The day `n` days from a time, by the reader's clock: "2026-12-25".
    static func name(_ now: Date, ahead n: Int = 0) -> String {
        let c = calendar, d = c.dateComponents([.year, .month, .day], from: c.date(byAdding: .day, value: n, to: now) ?? now)
        return String(format: "%04d-%02d-%02d", d.year!, d.month!, d.day!)
    }

    /// Whether a day has come. No verse is ever put off for more than a month, so one that
    /// is further away was written while the phone's clock was wrong: it is ready too,
    /// or it would not be seen again until then.
    static func isDue(_ today: String) -> (_ due: String) -> Bool {
        let last = date(today).map { name($0, ahead: back.last! + 2) } ?? "9999"
        return { $0 <= today || $0 > last }
    }

    static func date(_ day: String) -> Date? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        // At noon, so that no change of the clocks moves it to another day.
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
    }

    /// When a verse comes back, in words: "today", "tomorrow", "in 3 days", "on January 21".
    static func words(_ due: String, today: String) -> String {
        guard due > today, let a = date(today), let b = date(due) else { return "today" }
        let n = calendar.dateComponents([.day], from: a, to: b).day ?? 0
        if n == 1 { return "tomorrow" }
        if n < 7 { return "in \(n) days" }
        if n == 7 { return "in a week" }
        var style = Date.FormatStyle(locale: Locale(identifier: "en_US"), calendar: calendar)
        style.timeZone = .current
        return "on \(b.formatted(style.month(.wide).day()))"
    }
}

extension Atlas {
    /// The verse of a name the reader's things are kept by ("John.3.16"), if there is one.
    func verse(named id: String) -> Int? {
        let p = id.split(separator: ".", omittingEmptySubsequences: false)
        guard p.count == 3, let b = books.firstIndex(where: { $0.osis == p[0] }), let c = Int(p[1]), let n = Int(p[2]), c >= 1, c <= books[b].chapters.count, n >= 1, n <= books[b].chapters[c - 1] else { return nil }
        return verse(Place(book: b, chapter: c), n)
    }
}
