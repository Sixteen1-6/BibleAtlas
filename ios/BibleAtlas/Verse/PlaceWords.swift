// What the map says and shows about a place, never surer than the data is
// (web/src/ui/extras/real-map/places.ts, MapPanel.tsx and Journeys.tsx).

import CoreGraphics

extension PlaceInfo {
    /// "A town about 8 km south of Jerusalem. Location uncertain: ..."
    func words(shaped: Bool) -> String {
        var out = line.prefix(1).uppercased() + line.dropFirst() + "."
        if let doubt { out += " \(doubt)" } else if rough, !area { out += " The map marks it only roughly." }
        if shaped, !beyond { out += " The shaded area is approximate." }
        return out
    }

    /// The same on a journey, where only the strongest site proposed is marked.
    var stopDoubt: String? { !confident && !proposed.isEmpty ? "Location uncertain. The ring is the strongest site proposed." : doubt }

    /// Why its mark is not to be leaned on, or nil when the site is well established.
    var doubt: String? {
        let said = label.map { $0.prefix(1).uppercased() + $0.dropFirst() }
        if beyond { return label == "location uncertain" ? "Location uncertain. The strongest site proposed lies beyond the edge of this map." : "It lies beyond the edge of this map." }
        if confident { return said.map { $0 + "." } }
        guard !proposed.isEmpty else { return label == "not on this map" ? "It is not marked on this map." : [said, "It is not marked on this map"].compactMap { $0 }.joined(separator: ". ") + "." }
        return "\(said ?? "Location uncertain"). The map marks only \(proposed.count == 1 ? "a site that has" : "sites that have") been proposed."
    }
}

extension PlaceScene {
    /// The land around Jerusalem, when there is nothing else to look at.
    private static let homeland = [PlaceGeometry.project(33.9, 33.5), PlaceGeometry.project(36.9, 29.6)]

    /// A verse's places, the picked one lit, with its chapter's others fainter.
    static func of(_ here: [Mention], others: [Mention], picked: Int, in d: PlaceAtlas) -> PlaceScene {
        var scene = PlaceScene()
        let all = here + others
        let lit = all.indices.contains(picked) ? all[picked].place : -1
        for (i, m) in all.enumerated() {
            guard let p = d.info(m.place) else { continue }
            let mine = i < here.count
            let tier: Marker.Tier = m.place == lit ? .lit : mine ? .near : .far
            if mine || tier == .lit, !p.beyond, d.shapes[m.place] != nil { scene.shades.append((m.place, tier == .lit)) }
            if p.confident, let site = p.sites.first {
                scene.markers.append(Marker(place: m.place, label: p.mapName(m.name), at: site.at, tier: tier, area: p.area, ring: p.rough && !p.area))
            } else if tier == .lit {
                for (k, s) in p.proposed.enumerated() {
                    scene.markers.append(Marker(place: m.place, label: k == 0 ? "\(m.name)?" : "", at: s.at, tier: k == 0 ? .lit : .near, ring: true))
                }
            }
        }
        scene.others = others.filter { m in m.place != lit && scene.markers.contains { $0.place == m.place } }
        // Jerusalem, faintly, so there is always somewhere to get one's bearings.
        if let j = d.jerusalem, !scene.markers.contains(where: { $0.place == j }), let at = d.info(j)?.sites.first?.at {
            scene.markers.append(Marker(place: j, label: d.names.names[j], at: at, tier: .far))
        }
        // The verse's places that are fairly sure, and all that is known of the picked one.
        var fit = here.compactMap { m in d.info(m.place).flatMap { $0.confident ? $0.sites.first?.at : nil } }
        if let p = d.info(lit) {
            fit += p.confident ? [p.sites[0].at] : p.proposed.map(\.at)
            if !p.beyond, let box = d.shapes[lit]?.boundingBox.intersection(d.geometry.box), !box.isNull { fit += [box.origin, CGPoint(x: box.maxX, y: box.maxY)] }
        }
        scene.fit = fit.isEmpty ? homeland : fit
        // Land enough around them to be found by: more of it, the farther from Jerusalem.
        let xs = scene.fit.map(\.x), ys = scene.fit.map(\.y), home = PlaceGeometry.project(35.23, 31.78)
        let away = scene.fit.map { hypot($0.x - home.x, $0.y - home.y) }.min()!
        scene.span = max(2.4, min(9, away * 0.5), max(xs.max()! - xs.min()!, ys.max()! - ys.min()!) * 1.3)
        scene.name = "Map of \(here.map(\.name).prefix(6).formatted(.list(type: .and)))"
        return scene
    }

    /// A journey with one stop lit: the road so far solid, or dashed where an end of it
    /// is uncertain, and the road ahead dotted.
    static func of(_ j: Journey, at stop: Int, in d: PlaceAtlas) -> PlaceScene {
        var scene = PlaceScene()
        let spots = j.stops.map { d.info($0.place)?.spot }
        let next = spots.indices.first { $0 > stop && spots[$0] != nil && j.stops[$0].place != j.stops[stop].place }
        let before = spots.indices.last { $0 < stop && spots[$0] != nil && j.stops[$0].place != j.stops[stop].place }
        // One mark for each place, however often the journey comes back to it.
        var seen = Set<Int>()
        for i in [stop] + spots.indices.sorted(by: { abs($0 - stop) < abs($1 - stop) }) {
            guard let at = spots[i], seen.insert(j.stops[i].place).inserted else { continue }
            let sure = d.info(j.stops[i].place)?.confident == true
            scene.markers.append(Marker(place: j.stops[i].place, label: sure ? j.stops[i].name : "\(j.stops[i].name)?", at: at, tier: i == stop ? .lit : .near, ring: !sure))
        }
        var last: (at: CGPoint, sure: Bool)?
        for (i, at) in spots.enumerated() {
            guard let at else { continue }
            let sure = d.info(j.stops[i].place)?.confident == true
            if let last, last.at != at { scene.legs.append(Leg(from: last.at, to: at, done: i <= stop, unsure: !last.sure || !sure)) }
            last = (at, sure)
        }
        scene.fit = [stop, next, before].compactMap { $0.flatMap { spots[$0] } }
        // Wide enough to see where on the journey this is, and near enough to tell its places apart.
        let all = spots.compactMap { $0 }
        if let x0 = all.map(\.x).min(), let x1 = all.map(\.x).max(), let y0 = all.map(\.y).min(), let y1 = all.map(\.y).max() {
            scene.span = max(0.8, 0.4 * max(x1 - x0, y1 - y0))
        }
        scene.name = "Map of \(j.title), stop \(stop + 1) of \(j.stops.count): \(j.stops[stop].name)"
        return scene
    }
}
