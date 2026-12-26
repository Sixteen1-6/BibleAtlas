// The places each verse names and where they were, as the site's Places panel
// has them: web/src/ui/extras/real-map/model.ts, places.ts and journeys.ts.
// Nothing here loads before a verse is tapped, and none of it on the main thread.

import CoreGraphics
import Foundation

/// Whether a verse names a place, for the bar.
enum PlacesIndex {
    static func has(_ v: Int, in atlas: Atlas) async -> Bool {
        guard let names = await PlaceStore.shared.names(atlas), names.byVerse[v] != nil else { return false }
        // The map is then likely to be asked for next.
        Task.detached(priority: .utility) { _ = await PlaceStore.shared.all(atlas) }
        return true
    }
}

actor PlaceStore {
    static let shared = PlaceStore()
    private var names: Task<PlaceNames?, Never>?
    private var full: Task<PlaceAtlas?, Never>?
    /// What is already loaded, so that a map opened again draws on its first frame.
    @MainActor static var ready: PlaceAtlas?

    func names(_ atlas: Atlas) async -> PlaceNames? {
        let n = atlas.n
        if names == nil { names = Task.detached(priority: .userInitiated) { try? PlaceNames(verses: n) } }
        return await names?.value
    }

    func all(_ atlas: Atlas) async -> PlaceAtlas? {
        if let full { return await full.value }
        let task = Task.detached(priority: .userInitiated) { () -> PlaceAtlas? in
            guard let names = await PlaceStore.shared.names(atlas), let all = try? PlaceAtlas(names: names) else { return nil }
            await MainActor.run { PlaceStore.ready = all }
            return all
        }
        full = task
        return await task.value
    }

    fileprivate static func data(_ name: String) throws -> Data {
        try Data(contentsOf: Atlas.folder.appendingPathComponent("extras").appendingPathComponent(name))
    }
}

/// One place, by the name a verse uses for it.
struct Mention: Hashable, Sendable {
    let place: Int
    let name: String
}

/// extras/real-map.json, decoded as decodeIndex does.
struct PlaceNames: Sendable {
    /// Each place's usual name in the BSB.
    let names: [String]
    /// The places each verse names, in reading order, each once.
    let byVerse: [Int: [Mention]]

    init(verses: Int) throws {
        guard let f = try JSONSerialization.jsonObject(with: PlaceStore.data("real-map.json")) as? [String: Any],
              let names = f["names"] as? [String], let alts = f["alts"] as? [[Any]], let at = f["at"] as? [Int] else { throw AtlasError("real-map.json is not a file this app reads") }
        var by: [Int: [Mention]] = [:]
        var v = 0, i = 0
        while i + 1 < at.count {
            v += at[i]
            let k = at[i + 1]
            guard k > 0, i + 2 + k <= at.count, v < verses else { break }
            var here: [Mention] = []
            for tok in at[i + 2..<i + 2 + k] {
                // A place written -(k + 1) is alts[k], called there by another name.
                var m: Mention?
                if tok >= 0 {
                    if tok < names.count { m = Mention(place: tok, name: names[tok]) }
                } else if alts.indices.contains(-tok - 1), let p = alts[-tok - 1].first as? Int, let name = alts[-tok - 1].last as? String, names.indices.contains(p) {
                    m = Mention(place: p, name: name)
                }
                if let m, !here.contains(where: { $0.place == m.place }) { here.append(m) }
            }
            if !here.isEmpty { by[v] = here }
            i += 2 + k
        }
        self.names = names
        byVerse = by
    }
}

/// A site proposed for a place.
struct PlaceSite: Sendable {
    let at: CGPoint
    /// Out of 1000.
    let score: Int
}

struct PlaceInfo: Sendable {
    let kind: String
    /// What it is: "a town about 8 km south of Jerusalem".
    let line: String
    /// "location uncertain", or nil when the site is well established.
    let label: String?
    /// The sites the map can draw, most confident first.
    let sites: [PlaceSite]
    /// Marked by default: a site at least fairly sure that is the strongest proposed.
    let confident: Bool
    /// Marked only by another place's point ("within 8 km of Jerusalem").
    let rough: Bool
    /// The strongest site lies outside the lands on this map (India, Spain).
    let beyond: Bool
    /// Rings to draw when the location is uncertain, by the site's rule (proposals).
    let proposed: [PlaceSite]

    /// A region, river, sea or other area: drawn as a name, not a dot.
    var area: Bool { PlaceInfo.areas.contains(kind) }
    private static let areas: Set = ["region", "river", "body of water", "mountain range", "natural area", "people group", "wadi", "mountain ridge", "forest"]

    /// The place this is only another name for: "Rome" for the Babylon of 1 Peter.
    var otherName: String? { line.firstMatch(of: /^(?:here )?another name for (?:the )?([^,]+)/).map { String($0.1) } }

    /// Its name on the map, with the real place when that says something new: "Babylon (Rome)".
    func mapName(_ name: String) -> String {
        func letters(_ s: String) -> String { s.lowercased().filter(\.isLetter) }
        guard let other = otherName, !letters(name).contains(letters(other)) else { return name }
        return "\(name) (\(other))"
    }

    /// Where a journey marks it: its site, else the strongest one proposed.
    var spot: CGPoint? { confident ? sites.first?.at : proposed.first?.at }

    init?(row: [Any], kinds: [String], sure: Int, box: CGRect) {
        guard row.count >= 12, let k = row[2] as? Int, let line = row[3] as? String, let drawn = row[4] as? [[Any]], let bits = row[8] as? Int, let score = row[11] as? Int else { return nil }
        kind = kinds.indices.contains(k) ? kinds[k] : "place"
        self.line = line
        let label = row[9] as? String ?? ""
        self.label = label.isEmpty ? nil : label
        let all: [PlaceSite] = drawn.compactMap { s in
            guard s.count > 2, let lon = s[0] as? Double, let lat = s[1] as? Double, let c = s[2] as? Int else { return nil }
            return PlaceSite(at: PlaceGeometry.project(lon / 1e4, lat / 1e4), score: c)
        }
        beyond = all.first.map { !box.insetBy(dx: -0.2, dy: -0.2).contains($0.at) } ?? false
        sites = beyond ? [] : all
        rough = bits & 1 != 0
        // The strongest site, when the map may not draw it.
        let off = (row[10] as? [Any])?.last as? Int
        confident = !sites.isEmpty && off == nil && score >= sure
        // None when the strongest cannot be drawn and is likely, since the others
        // would point the wrong way, or when the word is most likely not a place.
        var none = confident || (off ?? 0) >= sure
        if let r = row[5] as? [Any], r.count > 2, r[2] as? Int == 1, let what = r[0] as? String, what == "not_a_place" || what == "not_a_proper_name" { none = true }
        proposed = none ? [] : Array(sites.prefix(4))
    }
}

struct Journey: Decodable, Sendable, Equatable {
    struct Stop: Decodable, Sendable, Equatable {
        let verse: Int
        let place: Int
        let name: String
        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            verse = try c.decode(Int.self)
            place = try c.decode(Int.self)
            name = try c.decode(String.self)
        }
    }
    let id: String
    let title: String
    /// In the order the Bible tells them.
    let stops: [Stop]
}

/// Everything the map draws from, loaded once.
final class PlaceAtlas: @unchecked Sendable {
    let names: PlaceNames
    let places: [PlaceInfo?]
    let geometry: PlaceGeometry
    let journeys: [Journey]
    let jerusalem: Int?
    /// The approximate shapes of regions, by place.
    let shapes: [Int: CGPath]

    init(names: PlaceNames) throws {
        self.names = names
        guard let f = try JSONSerialization.jsonObject(with: PlaceStore.data("real-map/places.json")) as? [String: Any],
              let rows = f["places"] as? [[Any]], let kinds = f["kinds"] as? [String], let sure = f["confident"] as? Int else { throw AtlasError("places.json is not a file this app reads") }
        jerusalem = rows.firstIndex { $0.count > 1 && $0[1] as? String == "jerusalem" }
        geometry = PlaceGeometry(try JSONDecoder().decode(PlaceGeometry.File.self, from: PlaceStore.data("real-map/base.json")))
        let box = geometry.box
        places = rows.map { PlaceInfo(row: $0, kinds: kinds, sure: sure, box: box) }
        struct Journeys: Decodable { let journeys: [Journey] }
        journeys = try JSONDecoder().decode(Journeys.self, from: PlaceStore.data("journeys.json")).journeys
        var shapes: [Int: CGPath] = [:]
        if let f = try JSONSerialization.jsonObject(with: PlaceStore.data("real-map/shapes.json")) as? [String: Any], let list = f["places"] as? [Any] {
            let q = f["q"] as? Double ?? 1000
            for (i, one) in list.enumerated() {
                guard let rings = one as? [[Int]] else { continue }
                let path = CGMutablePath()
                for r in rings {
                    let pts = PlaceGeometry.points(r[...], q)
                    guard pts.count > 2 else { continue }
                    path.addLines(between: pts)
                    path.closeSubpath()
                }
                shapes[i] = path
            }
        }
        self.shapes = shapes
    }

    func info(_ place: Int) -> PlaceInfo? { places.indices.contains(place) ? places[place] : nil }

    /// The journey this verse is a stop on, and which stop: the one at this place if there is
    /// one, else the verse's first, which is then another place than this.
    func journey(at verse: Int, place: Int?) -> (journey: Journey, stop: Int)? {
        for own in [true, false] {
            for j in journeys {
                if let i = j.stops.firstIndex(where: { $0.verse == verse && (!own || $0.place == place) }) { return (j, i) }
            }
        }
        return nil
    }
}

/// The Bible lands from Natural Earth, projected once as view.ts does:
/// x = longitude × cos 32°, y = −latitude.
struct PlaceGeometry: @unchecked Sendable {
    struct File: Decodable {
        let q: Double
        let box: [Double]
        let land: [[Int]]
        let lakes: [[Int]]
        /// [river's name or -1, x0, y0, dx, dy, ...]
        let rivers: [[Int]]
        let riverNames: [String]
        let riverLabels: [[Double]]
        let lakeNames: [Named]
        let seas: [Sea]
    }
    struct Named: Decodable {
        let name: String
        let at: CGPoint
        let rank: Double
        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            name = try c.decode(String.self)
            let lon = try c.decode(Double.self)
            at = PlaceGeometry.project(lon, try c.decode(Double.self))
            rank = try c.decode(Double.self)
        }
    }
    struct Sea: Decodable {
        let name: String
        let rank: Double
        /// Where its name can go, and the open water around each, in degrees.
        let spots: [(at: CGPoint, open: Double)]
        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            name = try c.decode(String.self)
            rank = try c.decode(Double.self)
            spots = try c.decode([[Double]].self).filter { $0.count > 2 }.map { (PlaceGeometry.project($0[0], $0[1]), $0[2]) }
        }
    }
    /// A line and the box it lies in, so that only what is in view is drawn.
    struct Piece {
        let path: CGPath
        let box: CGRect
        init(_ pts: some Collection<CGPoint>) {
            let p = CGMutablePath()
            p.addLines(between: Array(pts))
            path = p
            box = p.boundingBox
        }
    }

    static let k = cos(32 * Double.pi / 180)
    static func project(_ lon: Double, _ lat: Double) -> CGPoint { CGPoint(x: lon * k, y: -lat) }

    let box: CGRect
    /// The coasts at three finenesses, the coarsest first: far out, most of the
    /// points would fall on the same pixel and only slow the drawing.
    let coasts: [Coast]
    struct Coast {
        /// The least distance between two points, in degrees.
        let step: CGFloat
        let land: CGPath
        let lakes: CGPath
        /// Coastlines and lake shores, without the cuts along the map's edge.
        let shore: [Piece]
    }
    /// The coarsest whose loss cannot be seen at this scale, still or moving.
    func coast(_ scale: CGFloat, moving: Bool = false) -> Coast { coasts.first { $0.step * scale <= (moving ? 1.2 : 0.5) } ?? coasts[coasts.count - 1] }
    let rivers: [Piece]
    let namedRivers: [Piece]
    let riverLabels: [(name: String, at: CGPoint)]
    let lakeNames: [Named]
    let seas: [Sea]

    /// A delta-encoded ring or line.
    static func points(_ a: ArraySlice<Int>, _ q: Double) -> [CGPoint] {
        var out: [CGPoint] = []
        out.reserveCapacity(a.count / 2)
        var x = 0, y = 0, i = a.startIndex
        while i + 1 < a.endIndex {
            x += a[i]
            y += a[i + 1]
            out.append(project(Double(x) / q, Double(y) / q))
            i += 2
        }
        return out
    }

    init(_ f: File) {
        let q = f.q
        let nw = Self.project(f.box[0], f.box[3]), se = Self.project(f.box[2], f.box[1])
        let box = CGRect(x: nw.x, y: nw.y, width: se.x - nw.x, height: se.y - nw.y)
        self.box = box
        func onEdge(_ a: CGPoint, _ b: CGPoint) -> Bool {
            func both(_ p: CGFloat, _ r: CGFloat, _ e: CGFloat) -> Bool { abs(p - e) < 1e-6 && abs(r - e) < 1e-6 }
            return both(a.x, b.x, box.minX) || both(a.x, b.x, box.maxX) || both(a.y, b.y, box.minY) || both(a.y, b.y, box.maxY)
        }
        let landRings = f.land.map { Self.points($0[...], q) }, lakeRings = f.lakes.map { Self.points($0[...], q) }
        func thinned(_ pts: [CGPoint], _ step: CGFloat) -> [CGPoint] {
            guard step > 0, pts.count > 8 else { return pts }
            var out = [pts[0]]
            for i in pts.indices.dropFirst() {
                let p = pts[i], a = out[out.count - 1], next = pts[(i + 1) % pts.count]
                // The corners on the map's edge stay, or the edge would show as a coast.
                if hypot(p.x - a.x, p.y - a.y) >= step || onEdge(p, p) || onEdge(next, next) { out.append(p) }
            }
            return out
        }
        func rings(_ list: [[CGPoint]], _ step: CGFloat, _ shore: inout [Piece]) -> CGPath {
            let fill = CGMutablePath()
            for r in list {
                let pts = thinned(r, step)
                guard pts.count > 2 else { continue }
                fill.addLines(between: pts)
                fill.closeSubpath()
                var run: [CGPoint] = []
                var runs: [[CGPoint]] = []
                func end() {
                    if run.count > 1 { runs.append(run) }
                    run = []
                }
                for i in pts.indices {
                    let a = pts[i], b = pts[(i + 1) % pts.count]
                    if onEdge(a, b) { end(); continue }
                    if run.isEmpty { run = [a] }
                    run.append(b)
                    if run.count > 120 { end() }
                }
                end()
                shore += runs.map { Piece($0) }
            }
            return fill
        }
        coasts = [0.05, 0.02, 0].map { step in
            var shore: [Piece] = []
            let land = rings(landRings, step, &shore), lakes = rings(lakeRings, step, &shore)
            return Coast(step: step, land: land, lakes: lakes, shore: shore)
        }
        rivers = f.rivers.filter { $0[0] < 0 }.map { Piece(Self.points($0.dropFirst(), q)) }
        namedRivers = f.rivers.filter { $0[0] >= 0 }.map { Piece(Self.points($0.dropFirst(), q)) }
        riverLabels = f.riverLabels.compactMap { l in
            let i = Int(l[0])
            return f.riverNames.indices.contains(i) ? (f.riverNames[i], Self.project(l[1], l[2])) : nil
        }
        lakeNames = f.lakeNames
        seas = f.seas.sorted { $0.rank < $1.rank }
    }
}
