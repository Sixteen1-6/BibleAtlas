// Which photo is shown at which hour. The app settles the order and the widget only
// reads it, so that every widget shows the same photo and none needs to remember
// anything. No files here.

import Foundation

/// A photo the app has its own copy of.
struct PhotoCopy: Codable, Sendable, Equatable, Identifiable {
    var id = UUID()
    /// Its name in the reader's folder. Only the app looks at it.
    let name: String
    /// Our copy, in our folder.
    var file: String
    /// The size of the reader's own file, and when it was last changed, to see when it is another one.
    var bytes: Int?
    var changed: Date?
}

/// The order of the photos. `first` is what is left of the round that is going on, an
/// hour each from the hour `from` on. After it come whole rounds, each mixed anew.
struct PhotoPlan: Codable, Sendable, Equatable {
    var from = 0
    var first: [UUID] = []
    var all: [UUID] = []
    var seed: UInt64 = 0

    static func hour(_ t: Date) -> Int { Int((t.timeIntervalSince1970 / 3600).rounded(.down)) }
    static func start(of hour: Int) -> Date { Date(timeIntervalSince1970: Double(hour) * 3600) }

    /// The photo of an hour, and those still to come in its round, in their order.
    private func round(at hour: Int) -> (now: UUID, left: ArraySlice<UUID>)? {
        guard !all.isEmpty else { return nil }
        // A clock that was set back: wait at the start.
        let i = max(0, hour - from)
        if i < first.count { return (first[i], first[(i + 1)...]) }
        let (r, k) = (i - first.count).quotientAndRemainder(dividingBy: all.count)
        let mixed = mix(r)
        return (mixed[k], mixed[(k + 1)...])
    }

    func photo(at hour: Int) -> UUID? { round(at: hour)?.now }

    /// The same every time it is asked. No round begins with the photo the one before it ended with.
    private func mix(_ r: Int) -> [UUID] {
        var mixed = shuffled(r)
        guard mixed.count > 1 else { return mixed }
        // With two photos there is only one way to go on: turn and turn about.
        if mixed.count == 2 {
            let start = first.last.map { last in all.filter { $0 != last } + [last] } ?? shuffled(0)
            return start
        }
        let last = r == 0 ? first.last : shuffled(r - 1).last
        if mixed[0] == last { mixed.swapAt(0, 1) }
        return mixed
    }

    private func shuffled(_ r: Int) -> [UUID] {
        var g = Mixer(state: seed &+ UInt64(r) &* 0x9E37_79B9_7F4A_7C15)
        return all.shuffled(using: &g)
    }

    /// Another set of photos. The one on the screen stays if it is still there, those not
    /// seen in this round and the new ones come next, and the others wait for the next round.
    mutating func change(to ids: [UUID], at hour: Int, using g: inout some RandomNumberGenerator) {
        guard ids != all else { return }
        let now = round(at: hour), there = Set(ids), had = Set(all)
        var next = (now?.left ?? []).filter(there.contains) + ids.filter { !had.contains($0) }
        next.shuffle(using: &g)
        if let n = now?.now, there.contains(n) { next.insert(n, at: 0) }
        self = PhotoPlan(from: hour, first: next, all: ids, seed: g.next())
    }
}

/// Chances that come out the same from the same start (SplitMix64).
private struct Mixer: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
