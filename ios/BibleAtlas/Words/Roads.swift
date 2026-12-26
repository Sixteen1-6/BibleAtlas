// Chains of links that join two verses. The search is the site's own engine
// (crates/atlas-core/src/graph.rs), step for step, so the app finds the same roads;
// the words are those of web/src/ui/Roads.tsx.

import Foundation

/// One chain: its verses in order, and the link that led to each after the first.
struct Road: Sendable, Hashable {
    let verses: [Int]
    let edges: [Int]
    /// The votes of each link.
    let votes: [Int]
    var steps: Int { verses.count - 1 }
    var weakest: Int { votes.min() ?? 0 }
}

/// Every link with a vote for it, both ways.
final class RoadMap: @unchecked Sendable {
    private let n: Int
    private var off: [Int32]
    private var nbr: [Int32]
    private var votes: [Int16]
    private var edge: [Int32]
    static let most = 3

    nonisolated(unsafe) private static var made: RoadMap?
    private static let lock = NSLock()

    /// Made on first use, away from the main thread.
    static func shared(_ a: Atlas) -> RoadMap {
        lock.lock()
        defer { lock.unlock() }
        if let made { return made }
        let m = RoadMap(a)
        made = m
        return m
    }

    init(_ a: Atlas) {
        n = a.n
        off = [Int32](repeating: 0, count: n + 1)
        for v in 0..<n {
            for e in Int(a.xOff[v])..<Int(a.xOff[v + 1]) where a.xVotes[e] > 0 && Int(a.xDst[e]) != v {
                off[v + 1] += 1
                off[Int(a.xDst[e]) + 1] += 1
            }
        }
        for i in 0..<n { off[i + 1] += off[i] }
        let m = Int(off[n])
        var next = off
        nbr = [Int32](repeating: 0, count: m)
        votes = [Int16](repeating: 0, count: m)
        edge = nbr
        for v in 0..<n {
            for e in Int(a.xOff[v])..<Int(a.xOff[v + 1]) where a.xVotes[e] > 0 && Int(a.xDst[e]) != v {
                let d = Int(a.xDst[e])
                for (from, to) in [(v, d), (d, v)] {
                    let at = Int(next[from])
                    nbr[at] = Int32(to)
                    votes[at] = a.xVotes[e]
                    edge[at] = Int32(e)
                    next[from] += 1
                }
            }
        }
    }

    /// Whether a verse is linked to anything at all.
    func isLinked(_ v: Int) -> Bool { off[v + 1] > off[v] }

    /// A step counts 1, plus up to 3 more when its link has few votes, in thousandths.
    static func cost(_ votes: Int) -> Int32 { 1000 + 3000 / Int32(1 + (Int.bitWidth - 1 - max(votes, 1).leadingZeroBitCount)) }

    /// Up to `k` roads, each the cheapest that shares no verse with those before it but the two ends.
    func roads(_ a: Int, _ b: Int, atLeast least: Int, most k: Int = RoadMap.most) -> [Road] {
        guard a != b else { return [] }
        var banned = [Bool](repeating: false, count: n), direct = false, out: [Road] = []
        while out.count < k, let r = cheapest(a, b, least, banned, direct) {
            if r.verses.count == 2 { direct = true }
            for v in r.verses.dropFirst().dropLast() { banned[v] = true }
            out.append(r)
        }
        return out
    }

    /// Dijkstra's search. The lowest cost comes first, and of equal ones the earlier verse.
    private func cheapest(_ a: Int, _ b: Int, _ least: Int, _ banned: [Bool], _ direct: Bool) -> Road? {
        var dist = [Int32](repeating: .max, count: n), from = [Int32](repeating: -1, count: n), by = from
        var heap: [Int64] = []
        func push(_ x: Int64) {
            heap.append(x)
            var i = heap.count - 1
            while i > 0, heap[(i - 1) / 2] > heap[i] {
                heap.swapAt(i, (i - 1) / 2)
                i = (i - 1) / 2
            }
        }
        func pop() -> Int64? {
            guard let top = heap.first else { return nil }
            let last = heap.removeLast()
            if !heap.isEmpty {
                heap[0] = last
                var i = 0
                while true {
                    var least = i
                    for c in [2 * i + 1, 2 * i + 2] where c < heap.count && heap[c] < heap[least] { least = c }
                    if least == i { break }
                    heap.swapAt(i, least)
                    i = least
                }
            }
            return top
        }
        dist[a] = 0
        push(Int64(a))
        while let top = pop() {
            let d = Int32(top >> 32), v = Int(top & 0xffff_ffff)
            if d > dist[v] { continue }
            if v == b { break }
            for i in Int(off[v])..<Int(off[v + 1]) where Int(votes[i]) >= least {
                let u = Int(nbr[i])
                if u != b && banned[u] || direct && (v == a && u == b || v == b && u == a) { continue }
                let nd = d + Self.cost(Int(votes[i]))
                guard nd < dist[u] else { continue }
                dist[u] = nd
                from[u] = Int32(v)
                by[u] = Int32(i)
                push(Int64(nd) << 32 | Int64(u))
            }
        }
        guard dist[b] != .max else { return nil }
        var verses = [b], links: [Int] = []
        while verses.last! != a {
            links.append(Int(by[verses.last!]))
            verses.append(Int(from[verses.last!]))
        }
        links.reverse()
        return Road(verses: verses.reversed(), edges: links.map { Int(edge[$0]) }, votes: links.map { Int(votes[$0]) })
    }
}

/// What two verses have between them, and what is said of it.
struct RoadsFound: Sendable, Equatable {
    let from: Int
    let to: Int
    /// The fewest votes a link needed.
    let least: Int
    let roads: [Road]
    /// Said in place of the roads when there are none.
    let trouble: String?
    /// Whether every link was not yet tried.
    let canTryAll: Bool

    static func find(_ a: Int, _ b: Int, atLeast least: Int, in atlas: Atlas) async -> RoadsFound {
        await Task.detached(priority: .userInitiated) { RoadsFound(a, b, atLeast: least, in: atlas) }.value
    }

    init(_ a: Int, _ b: Int, atLeast least: Int, in atlas: Atlas) {
        from = a
        to = b
        self.least = least
        let map = RoadMap.shared(atlas)
        var said: String?
        // A verse linked to nothing can be reached by no road, with every link or not.
        if a == b { said = "“\(atlas.label(a))” and “\(atlas.label(b))” are the same verse. Pick two different verses." }
        else if let lone = [a, b].first(where: { !map.isLinked($0) }) { said = "\(atlas.label(lone)) is linked to no other passage, so no road can reach it. Pick another verse." }
        roads = said == nil ? map.roads(a, b, atLeast: least) : []
        canTryAll = said == nil && roads.isEmpty && least > 1
        if said == nil, roads.isEmpty {
            let ends = "\(atlas.label(a)) and \(atlas.label(b))"
            said = least > 1 ? "No chain of links with at least \(SharedWords.votes(least)) joins \(ends)." : "No chain of cross-references joins \(ends)."
        }
        trouble = said
    }

    /// "Three roads from Genesis 3:15 to Revelation 12:9"
    func headline(in a: Atlas) -> String {
        "\(["No", "One", "Two", "Three"][min(roads.count, 3)]) \(roads.count == 1 ? "road" : "roads") from \(a.label(from)) to \(a.label(to))"
    }

    /// That the roads share only their ends.
    var apart: String? {
        roads.count < 2 ? nil : roads.count == 2 ? "The two roads share no verse except the two ends." : "Each road shares no verse with the others except the two ends."
    }

    /// Why there are fewer than three.
    var fewer: String? {
        guard !roads.isEmpty, roads.count < RoadMap.most else { return nil }
        if roads.count == 1, roads[0].verses.count <= 2 { return least > 1 ? "No other chain of links with at least \(SharedWords.votes(least)) joins them." : "No other chain of cross-references joins them." }
        return "Every other road\(least > 1 ? " with links of at least \(SharedWords.votes(least))" : "") meets \(roads.count == 1 ? "this one" : "one of these") along the way."
    }
}

extension Road {
    /// Its best-known verse between the ends, of equals the earlier.
    func via(in a: Atlas) -> Int? { verses.dropFirst().dropLast().min { (-a.rank[$0], $0) < (-a.rank[$1], $1) } }

    func name(in a: Atlas) -> String { via(in: a).map { "via \(a.label($0))" } ?? "Direct link" }
    var length: String { "\(steps) \(steps == 1 ? "step" : "steps")" }
    /// One link has no weakest link: it simply has its votes.
    var strength: String { steps == 1 ? SharedWords.votes(weakest) : "weakest link \(SharedWords.votes(weakest))" }

    /// Pairs worth trying, as the site offers them.
    static let examples: [(from: String, to: String, name: String)] = [
        ("Gen.3.15", "Rev.12.9", "The serpent crushed"),
        ("Gen.22.8", "John.1.29", "The lamb God provides"),
        ("Isa.7.14", "Matt.1.23", "God with us"),
        ("Exod.12.13", "1Cor.5.7", "The Passover lamb"),
        ("Ps.110.1", "Heb.1.13", "At God’s right hand"),
    ]

    static let credit = "Roads found by the app’s own engine in OpenBible.info’s reader-voted cross-references. Each road after the first avoids every verse the earlier roads pass through."
    static let about = "Votes come from OpenBible.info readers. Roads prefer strong links: each step counts 1, plus up to 3 more when its link has few votes. A lower number finds more roads; a higher one keeps to the most-voted links. The search is Dijkstra’s algorithm, run by the app itself."
}

extension Atlas {
    /// The verse of an address such as "John.3.16".
    func verse(osis s: String) -> Int? {
        let p = s.split(separator: ".")
        guard p.count == 3, let b = books.firstIndex(where: { $0.osis == p[0] }), let c = Int(p[1]), let v = Int(p[2]), isPlace(Place(book: b, chapter: c)) else { return nil }
        let all = verses(in: Place(book: b, chapter: c))
        return v >= 1 && v <= all.count ? all.lowerBound + v - 1 : nil
    }
}
