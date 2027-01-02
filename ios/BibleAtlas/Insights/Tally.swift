// What the reader has opened, and how long they were here, counted as the site counts it
// in a browser (web/src/data/insights.ts) and under the same names:
//   v.John.3.16 verse opened    c.John.3 chapter opened   t.John.3 seconds there
//   f.search    feature used    h.lamb   theme opened     w.G0026  word studied
//   s.visits, s.secs, s.listen  in all
// Nothing a reader types is ever a name. It is one file on this iPhone, and it is never
// sent anywhere.

import SwiftUI

struct Tally: Codable, Equatable, Sendable {
    struct Day: Codable, Equatable, Sendable {
        var secs = 0
        var visits = 0
    }

    struct Opened: Codable, Equatable, Sendable {
        let id: String
        let at: Date
    }

    /// The day the first of it was kept: "2026-12-29".
    var since: String
    /// When the reader was last here.
    var last = Date.distantPast
    var n: [String: Int] = [:]
    var days: [String: Day] = [:]
    /// The verses opened last, the latest first.
    var recent: [Opened] = []

    /// The counts of one kind ("v" for verses), the largest first.
    func most(_ kind: String) -> [(id: String, n: Int)] {
        n.compactMap { k, n in k.hasPrefix("\(kind).") ? (id: String(k.dropFirst(kind.count + 1)), n: n) : nil }
            .sorted { ($1.n, $0.id) < ($0.n, $1.id) }
    }

    /// Both together: what was counted while the phone would not give the file, and the file.
    func adding(_ new: Tally) -> Tally {
        var out = self
        out.since = min(since, new.since)
        out.last = max(last, new.last)
        out.n.merge(new.n, uniquingKeysWith: +)
        out.days.merge(new.days) { Day(secs: $0.secs + $1.secs, visits: $0.visits + $1.visits) }
        out.recent = new.recent + recent.filter { r in !new.recent.contains { $0.id == r.id } }
        out.recent = Array(out.recent.prefix(Insights.recent))
        return out
    }
}

@MainActor @Observable
final class Insights {
    static let shared = Insights(file: URL.applicationSupportDirectory.appendingPathComponent("Insights/insights.json"))

    /// Kept so far. Nil until there is something.
    private(set) var kept: Tally?
    /// Whether the reader wants it kept.
    private(set) var isKeeping: Bool

    /// Away this long, and coming back is another visit.
    nonisolated static let gap: TimeInterval = 30 * 60
    /// Nothing opened and the page not moved for this long, and the clock stops: long
    /// enough for a slow page, and not a phone left lying open.
    nonisolated static let still: TimeInterval = 10 * 60
    nonisolated static let recent = 30
    private static let off = "insights.off"

    @ObservationIgnored private let file: URL
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let clock: () -> Date
    /// What the small app inside the guide shows. It is written nowhere.
    @ObservationIgnored private var isPicture = false
    /// The phone would not give the file. Until it does, nothing is written over it.
    @ObservationIgnored private var isShut = false
    @ObservationIgnored private var changed = false
    /// The app is on the screen.
    @ObservationIgnored private var isHere = false
    @ObservationIgnored private var lastTick: Date
    /// When the reader last opened something or moved the page, and where the page was.
    @ObservationIgnored private var lastDone: Date
    @ObservationIgnored private var lastTop: Int?
    /// Parts of a second not yet counted.
    @ObservationIgnored private var rest = 0.0
    @ObservationIgnored private var restHeard = 0.0

    init(file: URL, defaults: UserDefaults = .standard, clock: @escaping () -> Date = Date.init) {
        self.file = file
        self.defaults = defaults
        self.clock = clock
        isKeeping = !defaults.bool(forKey: Self.off)
        (lastTick, lastDone) = (clock(), clock())
        if isKeeping { open() }
    }

    /// For a picture of the app.
    convenience init(picture: Tally) {
        self.init(file: URL.temporaryDirectory.appendingPathComponent("insights-picture.json"), defaults: UserDefaults(suiteName: "guide.picture") ?? .standard)
        isPicture = true
        isKeeping = true
        kept = picture
    }

    // MARK: The file

    private func open() {
        do {
            let data = try Data(contentsOf: file)
            isShut = false
            guard let was = try? JSONDecoder().decode(Tally.self, from: data) else { return }
            kept = kept.map(was.adding) ?? was
        } catch CocoaError.fileReadNoSuchFile {
            isShut = false
        } catch {
            isShut = true
        }
    }

    /// Put what is new in the file. If the phone will not have it, it is tried again.
    func keep() {
        guard changed, !isPicture else { return }
        if isShut { open() }
        guard !isShut, let kept else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(kept).write(to: file, options: .atomic)
            changed = false
        } catch {}
    }

    func erase() {
        kept = nil
        changed = false
        (rest, restHeard) = (0, 0)
        if !isPicture { try? FileManager.default.removeItem(at: file) }
        // The reader is still here: this visit is the first of the new count.
        if isKeeping, isHere { visit(clock()) }
    }

    /// Keep it from now on, or stop and take away what is kept.
    func setKeeping(_ on: Bool) {
        isKeeping = on
        if !isPicture { defaults.set(!on, forKey: Self.off) }
        if on { (lastTick, lastDone) = (clock(), clock()) } else { erase() }
    }

    private func change(_ make: (inout Tally) -> Void) {
        guard isKeeping else { return }
        if kept == nil { kept = Tally(since: MineDays.name(clock())) }
        make(&kept!)
        changed = true
    }

    // MARK: What was opened

    func count(_ key: String, _ n: Int = 1) {
        lastDone = clock()
        change { $0.n[key, default: 0] += n }
    }

    func used(_ feature: String) { count("f.\(feature)") }

    func opened(verse id: String) {
        count("v.\(id)")
        let at = clock()
        change { t in t.recent = Array(([.init(id: id, at: at)] + t.recent.filter { $0.id != id }).prefix(Self.recent)) }
    }

    /// The chapter on the page. One the app only opened at again counts if it never has.
    func opened(chapter id: String, isNew: Bool) {
        if isNew || kept?.n["c.\(id)"] == nil { count("c.\(id)") }
    }

    // MARK: The clock

    func came() {
        guard !isHere else { return }
        isHere = true
        (lastTick, lastDone) = (clock(), clock())
        visit(lastTick)
    }

    func left(_ place: String, isListening: Bool) {
        guard isHere else { return }
        tick(place, top: lastTop, isListening: isListening)
        isHere = false
        keep()
    }

    private func visit(_ now: Date) {
        change { t in
            if now.timeIntervalSince(t.last) > Self.gap {
                t.n["s.visits", default: 0] += 1
                t.days[MineDays.name(now), default: .init()].visits += 1
            }
            t.last = now
        }
    }

    /// Every few seconds: the time since the last one, for the chapter on the page. `top`
    /// is the verse at the top of the page, so that reading on counts as being here.
    func tick(_ place: String, top: Int?, isListening: Bool) {
        let now = clock(), gone = max(0, now.timeIntervalSince(lastTick))
        lastTick = now
        if isListening {
            // Playing goes on with the phone locked, where the app is woken only now and then.
            restHeard += min(gone, 90)
            let secs = Int(restHeard)
            restHeard -= Double(secs)
            if secs > 0 { change { $0.n["s.listen", default: 0] += secs } }
        }
        if top != lastTop { (lastTop, lastDone) = (top, now) }
        guard isHere, now.timeIntervalSince(lastDone) <= Self.still else { return }
        visit(now)
        rest += min(gone, 10)
        let secs = Int(rest)
        rest -= Double(secs)
        guard secs > 0 else { return }
        change { t in
            t.n["s.secs", default: 0] += secs
            t.n["t.\(place)", default: 0] += secs
            t.days[MineDays.name(now), default: .init()].secs += secs
        }
    }
}
