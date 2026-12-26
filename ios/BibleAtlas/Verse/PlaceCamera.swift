// Where the map looks. All of it is worked out for the part of the screen the
// card and the title leave free, so the lit place is never under either.

import CoreGraphics

struct PlaceCamera: Equatable {
    /// The middle of the screen, in the map's own units.
    var center: CGPoint
    /// Points on the screen for one degree of latitude.
    var scale: CGFloat

    func screen(_ p: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: (p.x - center.x) * scale + size.width / 2, y: (p.y - center.y) * scale + size.height / 2)
    }

    func map(_ p: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: center.x + (p.x - size.width / 2) / scale, y: center.y + (p.y - size.height / 2) / scale)
    }

    /// Part of the way to another view; the zoom goes evenly to the eye.
    func toward(_ b: PlaceCamera, _ t: CGFloat) -> PlaceCamera {
        let s = exp(log(scale) + (log(b.scale) - log(scale)) * t)
        return PlaceCamera(center: CGPoint(x: center.x + (b.center.x - center.x) * t, y: center.y + (b.center.y - center.y) * t), scale: s)
    }
}

struct PlaceFrame: Equatable {
    /// The whole view.
    var size: CGSize
    /// What the card and the title leave free.
    var clear: CGRect
    /// The land the map holds.
    var box: CGRect

    static let maxScale: CGFloat = 1200
    /// A little past the map's edge, for the few places that lie on it.
    private func reach(_ s: CGFloat) -> CGRect {
        let d = min(0.3, min(clear.width, clear.height) / 4 / s)
        return box.insetBy(dx: -d, dy: -d)
    }
    var minScale: CGFloat { max(clear.width / box.width, clear.height / box.height) }

    /// The free part of the screen always shows the map.
    func held(_ c: PlaceCamera) -> PlaceCamera {
        let s = min(Self.maxScale, max(minScale, c.scale))
        let r = reach(s)
        let x0 = r.minX - (clear.minX - size.width / 2) / s, x1 = r.maxX - (clear.maxX - size.width / 2) / s
        let y0 = r.minY - (clear.minY - size.height / 2) / s, y1 = r.maxY - (clear.maxY - size.height / 2) / s
        return PlaceCamera(center: CGPoint(x: min(max(c.center.x, x0), max(x0, x1)), y: min(max(c.center.y, y0), max(y0, y1))), scale: s)
    }

    /// Zoomed about a point on the screen.
    func zoomed(_ c: PlaceCamera, by f: CGFloat, about p: CGPoint) -> PlaceCamera {
        let m = c.map(p, in: size)
        let s = min(Self.maxScale, max(minScale, c.scale * f))
        return held(PlaceCamera(center: CGPoint(x: m.x - (p.x - size.width / 2) / s, y: m.y - (p.y - size.height / 2) / s), scale: s))
    }

    /// These points in the free part of the screen, at least `span` degrees
    /// from side to side. When they lie too far apart, the ones farthest from `lit` are let go.
    func fit(_ points: [CGPoint], lit: CGPoint?, span: CGFloat) -> PlaceCamera {
        let l = lit ?? points.first ?? CGPoint(x: box.midX, y: box.midY)
        var pts = points.sorted { hypot($0.x - l.x, $0.y - l.y) < hypot($1.x - l.x, $1.y - l.y) }
        if pts.isEmpty { pts = [l] }
        // Room for the names around the places.
        let inner = clear.insetBy(dx: min(48, clear.width * 0.14), dy: min(40, clear.height * 0.16))
        while true {
            let xs = pts.map(\.x), ys = pts.map(\.y)
            let x0 = xs.min()!, x1 = xs.max()!, y0 = ys.min()!, y1 = ys.max()!
            let s = min(Self.maxScale, inner.width / max(x1 - x0, span), inner.height / max(y1 - y0, span * 0.55))
            if s < minScale, pts.count > 1 { pts.removeLast(); continue }
            func looking(_ s: CGFloat) -> PlaceCamera {
                PlaceCamera(center: CGPoint(x: (x0 + x1) / 2 - (inner.midX - size.width / 2) / s, y: (y0 + y1) / 2 - (inner.midY - size.height / 2) / s), scale: s)
            }
            let near = held(looking(max(s, minScale)))
            // Rather no edge of the map in sight at all, if the places stay in view.
            let hw = size.width / 2 / near.scale, hh = size.height / 2 / near.scale
            guard hw * 2 <= box.width, hh * 2 <= box.height else { return near }
            let full = PlaceCamera(center: CGPoint(x: min(max(near.center.x, box.minX + hw), box.maxX - hw), y: min(max(near.center.y, box.minY + hh), box.maxY - hh)), scale: near.scale)
            return pts.allSatisfy { inner.contains(full.screen($0, in: size)) } ? full : near
        }
    }
}
