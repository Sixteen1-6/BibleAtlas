// The map itself, drawn from the app's own data as web/src/ui/extras/real-map/view.ts
// draws it: no map service, so it works with no connection. Drag, pinch, double
// tap to go in, two fingers tapped to go out, or a second tap held and slid for
// a thumb alone.

import SwiftUI
import UIKit

/// What the map shows.
struct PlaceScene: Equatable {
    struct Marker: Equatable {
        enum Tier: Int { case lit, near, far }
        let place: Int
        let label: String
        let at: CGPoint
        let tier: Tier
        /// A region, river or other area: its name, without a dot.
        var area = false
        /// A dashed ring: one of the sites proposed, or marked only roughly.
        var ring = false
    }
    struct Leg: Equatable {
        let from: CGPoint
        let to: CGPoint
        /// The road so far, or the road ahead.
        let done: Bool
        /// An end whose location is uncertain: never drawn as a solid line.
        var unsure = false
    }
    var markers: [Marker] = []
    var legs: [Leg] = []
    /// Regions to shade, the lit one stronger.
    var shades: [(place: Int, lit: Bool)] = []
    /// What the camera should hold, and the smallest stretch of land it shows, in degrees.
    var fit: [CGPoint] = []
    var span: CGFloat = 0.8
    /// The chapter's other places, each a touch away on the map.
    var others: [Mention] = []
    /// Read out in place of the picture.
    var name = ""

    var lit: CGPoint? { markers.first { $0.tier == .lit }?.at }

    static func == (a: Self, b: Self) -> Bool {
        a.markers == b.markers && a.legs == b.legs && a.fit == b.fit && a.span == b.span && a.name == b.name && a.others == b.others && a.shades.elementsEqual(b.shades) { $0 == $1 }
    }
}

struct PlaceMap: UIViewRepresentable {
    let atlas: PlaceAtlas
    let scene: PlaceScene
    /// On the whole screen: the title, the card, and a key on the map.
    let covers: [CGRect]
    /// What those leave free.
    let clear: CGRect
    @Binding var moved: Bool
    /// Goes up when the map should go back to the place.
    let homing: Int
    let onTap: (Int) -> Void

    func makeUIView(context: Context) -> PlaceMapView { PlaceMapView(atlas: atlas) }

    func updateUIView(_ map: PlaceMapView, context: Context) {
        map.onTap = onTap
        map.onMove = { if moved != $0 { moved = $0 } }
        map.show(scene, clear: clear, covers: covers)
        if homing != map.homing {
            map.homing = homing
            map.goHome()
        }
    }
}

final class PlaceMapView: UIView, UIGestureRecognizerDelegate {
    private let atlas: PlaceAtlas
    private(set) var scene = PlaceScene()
    private(set) var camera = PlaceCamera(center: PlaceGeometry.project(35.4, 31.6), scale: 60)
    private var clear = CGRect.zero
    private var covers: [CGRect] = []
    /// The reader has moved the map away from what it was fitted to.
    private(set) var moved = false
    var homing = 0
    var onTap: (Int) -> Void = { _ in }
    var onMove: (Bool) -> Void = { _ in }

    private var fitted = false
    private var waiting = false
    private var link: CADisplayLink?
    private var ease: (from: PlaceCamera, to: PlaceCamera, start: CFTimeInterval, time: CFTimeInterval)?
    private var glide: CGPoint?
    private var last: CFTimeInterval = 0
    private var hits: [(place: Int, at: CGPoint, label: CGRect?)] = []
    /// Which side of its place each name was last on.
    private var sides: [Int: Int] = [:]
    /// Names already drawn, so that a moving map only has to place them.
    private var lines: [String: (picture: CGImage?, size: CGSize)] = [:]

    init(atlas: PlaceAtlas) {
        self.atlas = atlas
        super.init(frame: .zero)
        isOpaque = true
        contentMode = .redraw
        isMultipleTouchEnabled = true
        isAccessibilityElement = true
        accessibilityTraits = [.image, .adjustable]
        accessibilityHint = "Swipe up or down to zoom."

        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned))
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched))
        let twice = UITapGestureRecognizer(target: self, action: #selector(tappedTwice))
        twice.numberOfTapsRequired = 2
        let out = UITapGestureRecognizer(target: self, action: #selector(tappedWithTwo))
        out.numberOfTouchesRequired = 2
        let slide = UILongPressGestureRecognizer(target: self, action: #selector(slid))
        slide.numberOfTapsRequired = 1
        slide.minimumPressDuration = 0.16
        slide.allowableMovement = 30
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.require(toFail: twice)
        tap.require(toFail: slide)
        for g in [pan, pinch, twice, out, slide, tap] {
            g.delegate = self
            addGestureRecognizer(g)
        }
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self]) { (map: PlaceMapView, _: UITraitCollection) in
            map.lines = [:]
            map.setNeedsDisplay()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private var frameNow: PlaceFrame { PlaceFrame(size: bounds.size, clear: clear, box: atlas.geometry.box) }
    private var target: PlaceCamera { frameNow.fit(scene.fit, lit: scene.lit, span: scene.span) }

    // MARK: What to show

    func show(_ new: PlaceScene, clear c: CGRect, covers: [CGRect]) {
        let other = new.fit != scene.fit || new.lit != scene.lit || new.span != scene.span
        let room = c != clear
        guard other || room || new != scene || covers != self.covers else { return }
        if other || room { sides = [:] }
        scene = new
        clear = c
        self.covers = covers
        accessibilityLabel = new.name
        // What a finger does by touching a faint place.
        accessibilityCustomActions = new.others.isEmpty ? nil : new.others.map { m in
            UIAccessibilityCustomAction(name: "Show \(m.name)") { [weak self] _ in
                self?.onTap(m.place)
                return true
            }
        }
        setNeedsDisplay()
        if other { setMoved(false) }
        if other || (room && !moved) { refit() } else if room { camera = frameNow.held(camera) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if !fitted { refit() }
    }

    /// The card grows or shrinks just after a step, so the camera waits for it.
    private func refit() {
        guard bounds.width > 0, clear.width > 40, clear.height > 40 else { return }
        if !fitted {
            fitted = true
            camera = target
            setNeedsDisplay()
            return
        }
        guard !waiting else { return }
        waiting = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            waiting = false
            if !moved { go(target) }
        }
    }

    /// Straight to a view, for the tests.
    func look(_ c: PlaceCamera) {
        camera = c
        setNeedsDisplay()
    }

    func goHome() {
        setMoved(false)
        go(target)
    }

    private func setMoved(_ m: Bool) {
        guard m != moved else { return }
        moved = m
        DispatchQueue.main.async { [weak self] in self.map { $0.onMove($0.moved) } }
    }

    // MARK: Moving

    private func go(_ to: PlaceCamera, time: CFTimeInterval = 0.75) {
        glide = nil
        ease = nil
        guard to != camera else { return }
        if UIAccessibility.isReduceMotionEnabled || window == nil {
            camera = to
            setNeedsDisplay()
        } else {
            ease = (camera, to, CACurrentMediaTime(), time)
            run()
        }
    }

    private var moving: Bool { link != nil || touching }
    private var touching = false {
        didSet { if !touching { setNeedsDisplay() } }
    }

    private func run() {
        guard link == nil else { return }
        last = CACurrentMediaTime()
        link = CADisplayLink(target: self, selector: #selector(step))
        link?.add(to: .main, forMode: .common)
    }

    private func halt() {
        ease = nil
        glide = nil
        link?.invalidate()
        link = nil
    }

    @objc private func step(_ l: CADisplayLink) {
        let now = l.targetTimestamp
        if let e = ease {
            let t = min(1, max(0, (now - e.start) / e.time))
            camera = e.from.toward(e.to, t * t * (3 - 2 * t))
            if t >= 1 { ease = nil }
        } else if let v = glide {
            let dt = CGFloat(max(0, now - last))
            var c = camera
            c.center.x -= v.x * dt / c.scale
            c.center.y -= v.y * dt / c.scale
            camera = frameNow.held(c)
            let slow = pow(0.02, dt)
            glide = hypot(v.x, v.y) > 12 ? CGPoint(x: v.x * slow, y: v.y * slow) : nil
        }
        last = now
        setNeedsDisplay()
        if ease == nil, glide == nil { halt() }
    }

    override func willMove(toWindow w: UIWindow?) {
        super.willMove(toWindow: w)
        guard w == nil else { return }
        if let e = ease { camera = e.to }
        halt()
    }

    // MARK: Touch

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        halt()
        super.touchesBegan(touches, with: event)
    }

    func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool {
        (a is UIPanGestureRecognizer && b is UIPinchGestureRecognizer) || (a is UIPinchGestureRecognizer && b is UIPanGestureRecognizer)
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        let d = g.translation(in: self)
        g.setTranslation(.zero, in: self)
        touching = g.state == .began || g.state == .changed
        camera = frameNow.held(PlaceCamera(center: CGPoint(x: camera.center.x - d.x / camera.scale, y: camera.center.y - d.y / camera.scale), scale: camera.scale))
        setMoved(true)
        setNeedsDisplay()
        if g.state == .ended, !UIAccessibility.isReduceMotionEnabled {
            let v = g.velocity(in: self)
            if hypot(v.x, v.y) > 120 { glide = v; run() }
        }
    }

    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        touching = g.state == .began || g.state == .changed
        guard g.numberOfTouches > 1 else { return }
        camera = frameNow.zoomed(camera, by: g.scale, about: g.location(in: self))
        g.scale = 1
        setMoved(true)
        setNeedsDisplay()
    }

    @objc private func tappedTwice(_ g: UITapGestureRecognizer) { zoom(2, about: g.location(in: self)) }
    @objc private func tappedWithTwo(_ g: UITapGestureRecognizer) { zoom(0.5, about: g.location(in: self)) }

    private func zoom(_ f: CGFloat, about p: CGPoint) {
        setMoved(true)
        go(frameNow.zoomed(camera, by: f, about: p), time: 0.3)
    }

    private var slide: (y: CGFloat, at: CGPoint, camera: PlaceCamera)?
    /// A second tap held: down goes in, up goes out.
    @objc private func slid(_ g: UILongPressGestureRecognizer) {
        let p = g.location(in: self)
        if g.state == .began { slide = (p.y, p, camera) }
        guard g.state == .changed, let s = slide, abs(p.y - s.y) > 2 else { return }
        camera = frameNow.zoomed(s.camera, by: exp((p.y - s.y) / 110), about: s.at)
        setMoved(true)
        setNeedsDisplay()
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        let p = g.location(in: self)
        func far(_ h: (place: Int, at: CGPoint, label: CGRect?)) -> CGFloat {
            if let l = h.label, l.insetBy(dx: -4, dy: -6).contains(p) { return 0 }
            return hypot(p.x - h.at.x, p.y - h.at.y)
        }
        if let best = hits.min(by: { far($0) < far($1) }), far(best) <= 26 { onTap(best.place) }
    }

    override func accessibilityIncrement() { zoom(1.6, about: CGPoint(x: clear.midX, y: clear.midY)) }
    override func accessibilityDecrement() { zoom(1 / 1.6, about: CGPoint(x: clear.midX, y: clear.midY)) }

    // MARK: Names

    /// A name and where it goes.
    struct Name {
        let marker: Int
        let text: String
        let style: Style
        let rect: CGRect
        let ink: UIColor
    }

    enum Style: String {
        case lit, near, far, areaLit, area, water, river
        var font: UIFont {
            let f: UIFont = switch self {
            case .lit: .systemFont(ofSize: 18, weight: .bold)
            case .near: .systemFont(ofSize: 13, weight: .medium)
            case .far: .systemFont(ofSize: 12, weight: .medium)
            case .areaLit: .systemFont(ofSize: 15, weight: .bold)
            case .area: .systemFont(ofSize: 11, weight: .semibold)
            case .water: .italicSystemFont(ofSize: 11.5)
            case .river: .italicSystemFont(ofSize: 11)
            }
            return UIFontMetrics.default.scaledFont(for: f, maximumPointSize: f.pointSize * 1.6)
        }
        var spacing: CGFloat { self == .area || self == .areaLit || self == .water ? 1.2 : 0 }
    }

    /// Room around a drawn name for its halo.
    private static let rim: CGFloat = 3

    private func line(_ text: String, _ style: Style, ink: UIColor, halo: UIColor) -> (picture: CGImage?, size: CGSize) {
        // The same words are only ever drawn in one ink per style.
        let key = "\(style.rawValue)|\(text)"
        if let l = lines[key] { return l }
        let font = style.font
        let plain = NSAttributedString(string: text, attributes: [.font: font, .kern: style.spacing, .foregroundColor: ink])
        let edge = NSAttributedString(string: text, attributes: [.font: font, .kern: style.spacing, .strokeColor: halo, .strokeWidth: 340 / font.pointSize])
        let z = plain.size(), size = CGSize(width: ceil(z.width), height: ceil(z.height))
        let format = UIGraphicsImageRendererFormat(for: traitCollection)
        format.opaque = false
        let paper = UIGraphicsImageRenderer(size: CGSize(width: size.width + Self.rim * 2, height: size.height + Self.rim * 2), format: format)
        let picture = paper.image { c in
            c.cgContext.setLineJoin(.round)
            let at = CGPoint(x: Self.rim, y: Self.rim)
            edge.draw(at: at)
            plain.draw(at: at)
        }
        let made = (picture.cgImage, size)
        lines[key] = made
        return made
    }

    static func radius(_ m: PlaceScene.Marker) -> CGFloat {
        if m.area, !m.ring { return 0 }
        switch m.tier {
        case .lit: return m.ring ? 10 : 9
        case .near: return m.ring ? 6.5 : 4.5
        case .far: return m.ring ? 5.5 : 3.2
        }
    }

    /// Every name in the free part of the screen, none over another, the lit one first.
    func names() -> [Name] {
        let size = bounds.size
        let c = Colors(traitCollection)
        let room = clear.insetBy(dx: 4, dy: 4)
        let at = scene.markers.map { camera.screen($0.at, in: size) }
        var taken = covers
        for (m, p) in zip(scene.markers, at) {
            let r = Self.radius(m) + 1
            if r > 1 { taken.append(CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)) }
        }
        let legs = scene.legs.map { (camera.screen($0.from, in: size), camera.screen($0.to, in: size)) }
        func over(_ a: CGRect, _ b: CGRect) -> CGFloat {
            let i = a.intersection(b)
            return i.isNull || i.width <= 1 || i.height <= 1 ? 0 : i.width * i.height
        }
        func free(_ r: CGRect) -> Bool { room.contains(r) && !taken.contains { over($0, r) > 0 } }
        func onRoad(_ r: CGRect) -> Bool { legs.contains { crosses(r, $0.0, $0.1) } }

        var out: [Name] = []
        // Names beside dots first, then regions, which can sit anywhere near their point.
        let order = scene.markers.indices.sorted {
            let a = scene.markers[$0], b = scene.markers[$1]
            return (a.tier.rawValue, a.area ? 1 : 0, $0) < (b.tier.rawValue, b.area ? 1 : 0, $1)
        }
        for i in order {
            let m = scene.markers[i], p = at[i], lit = m.tier == .lit
            guard !m.label.isEmpty, lit || room.contains(p) else { continue }
            let area = m.area && !m.ring
            let text = area ? m.label.uppercased() : m.label
            let style: Style = area ? (lit ? .areaLit : .area) : lit ? .lit : m.tier == .near ? .near : .far
            let ink = lit ? c.accent : m.tier == .far || area ? c.muted : c.ink
            let s = line(text, style, ink: ink, halo: c.halo).size
            let r = Self.radius(m)
            var spots: [CGRect] = []
            func add(_ dx: CGFloat, _ dy: CGFloat) { spots.append(CGRect(x: p.x + dx - s.width / 2, y: p.y + dy - s.height / 2, width: s.width, height: s.height)) }
            let w = s.width / 2, h = s.height / 2
            if area {
                add(0, 0)
                for k in 1...3 { add(0, -CGFloat(k) * s.height); add(0, CGFloat(k) * s.height) }
                for dy in [0, -s.height, s.height] { add(-w - 12, dy); add(w + 12, dy) }
            } else {
                if lit { add(0, -r - 5 - h) }
                add(r + 5 + w, 0)
                add(-r - 5 - w, 0)
                add(r + 2 + w, r + h - 1)
                add(-r - 2 - w, r + h - 1)
                add(r + 2 + w, -r - h + 1)
                add(-r - 2 - w, -r - h + 1)
                add(0, -r - 3 - h)
                add(0, r + 3 + h)
            }
            // Where it was a moment ago if that is still free, so that names do not hop as the map moves.
            let was = sides[m.place].flatMap { spots.indices.contains($0) && free(spots[$0]) && !onRoad(spots[$0]) ? $0 : nil }
            let side = was ?? spots.firstIndex { free($0) && !onRoad($0) } ?? spots.firstIndex(where: free)
            sides[m.place] = side
            var spot = side.map { spots[$0] }
            if spot == nil, lit {
                // The lit place always has its name, in the least crowded spot in view.
                let within = spots.map { r -> CGRect in
                    CGRect(x: min(max(r.minX, room.minX), max(room.minX, room.maxX - r.width)), y: min(max(r.minY, room.minY), max(room.minY, room.maxY - r.height)), width: r.width, height: r.height)
                }
                spot = within.min { a, b in taken.reduce(0) { $0 + over($1, a) } < taken.reduce(0) { $0 + over($1, b) } }
            }
            guard let spot else { continue }
            taken.append(spot)
            out.append(Name(marker: i, text: text, style: style, rect: spot, ink: ink))
        }

        // Waters, where there is room.
        let s = camera.scale, g = atlas.geometry
        func water(_ text: String, _ style: Style, _ place: (CGSize) -> CGRect?) {
            let size = line(text, style, ink: c.waterInk, halo: style == .water ? c.water : c.land).size
            guard let r = place(size), free(r), !onRoad(r) else { return }
            taken.append(r)
            out.append(Name(marker: -1, text: text, style: style, rect: r, ink: c.waterInk))
        }
        func around(_ p: CGPoint, _ z: CGSize) -> CGRect { CGRect(x: p.x - z.width / 2, y: p.y - z.height / 2, width: z.width, height: z.height) }
        for sea in g.seas {
            water(sea.name.uppercased(), .water) { z in
                sea.spots.lazy.filter { $0.open * s >= z.width * 0.42 }.map { around(self.camera.screen($0.at, in: size), z) }.first(where: free)
            }
        }
        for l in g.lakeNames where s >= (l.rank <= 5 ? 140 : 60) { water(l.name, .water) { around(self.camera.screen(l.at, in: size), $0) } }
        if s > 70 {
            var seen: [String: [CGPoint]] = [:]
            for l in g.riverLabels {
                let p = camera.screen(l.at, in: size)
                if seen[l.name, default: []].contains(where: { hypot($0.x - p.x, $0.y - p.y) < 220 }) { continue }
                let had = out.count
                water(l.name, .river) { CGRect(x: p.x + 6, y: p.y - $0.height / 2, width: $0.width, height: $0.height) }
                if out.count > had { seen[l.name, default: []].append(p) }
            }
        }
        return out
    }

    /// Whether a line runs through a box.
    private func crosses(_ r: CGRect, _ a: CGPoint, _ b: CGPoint) -> Bool {
        var t0: CGFloat = 0, t1: CGFloat = 1
        for (from, d, lo, hi) in [(a.x, b.x - a.x, r.minX, r.maxX), (a.y, b.y - a.y, r.minY, r.maxY)] {
            if abs(d) < 1e-9 {
                if from < lo || from > hi { return false }
            } else {
                let u = (lo - from) / d, v = (hi - from) / d
                t0 = max(t0, min(u, v))
                t1 = min(t1, max(u, v))
            }
        }
        return t0 <= t1
    }

    // MARK: Drawing

    /// The colours of real-map.css, light and dark.
    struct Colors {
        let water, land, shore, river, waterInk, halo, dot, ink, muted, accent, page: UIColor
        init(_ t: UITraitCollection) {
            func hex(_ light: UInt32, _ dark: UInt32) -> UIColor {
                let h = t.userInterfaceStyle == .dark ? dark : light
                return UIColor(red: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1)
            }
            func app(_ name: String) -> UIColor { (UIColor(named: name) ?? .label).resolvedColor(with: t) }
            water = hex(0xdbe4e6, 0x0a1222)
            land = hex(0xf8f3e8, 0x182033)
            shore = hex(0xb3a991, 0x3a4562)
            river = hex(0x86a8bc, 0x3e6190)
            waterInk = hex(0x587687, 0x7a90b5)
            halo = hex(0xfbf7ef, 0x131a2c)
            dot = hex(0xfffcf6, 0x0e1324)
            ink = app("Ink")
            muted = app("Muted")
            accent = app("AccentColor")
            page = app("Page")
        }
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let c = Colors(traitCollection), g = atlas.geometry, size = bounds.size, s = camera.scale
        // Water, land, lakes and rivers, in the map's own units.
        ctx.saveGState()
        ctx.translateBy(x: size.width / 2 - camera.center.x * s, y: size.height / 2 - camera.center.y * s)
        ctx.scaleBy(x: s, y: s)
        let nw = camera.map(.zero, in: size)
        let view = CGRect(x: nw.x, y: nw.y, width: size.width / s, height: size.height / s)
        if !g.box.contains(view) {
            ctx.setFillColor(c.page.cgColor)
            ctx.fill(view)
            ctx.clip(to: g.box)
        }
        let coast = g.coast(s, moving: moving)
        ctx.setFillColor(c.water.cgColor)
        ctx.fill(view)
        ctx.addPath(coast.land)
        ctx.setFillColor(c.land.cgColor)
        ctx.fillPath(using: .evenOdd)
        ctx.addPath(coast.lakes)
        ctx.setFillColor(c.water.cgColor)
        ctx.fillPath(using: .evenOdd)
        if !scene.shades.isEmpty { shade(ctx, c) }
        // Bevelled: at a point wide the corners look the same, in half the time.
        ctx.setLineJoin(.bevel)
        ctx.setLineCap(.butt)
        func stroke(_ list: [PlaceGeometry.Piece], _ color: UIColor, _ width: CGFloat) {
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(width / s)
            for p in list where p.box.intersects(view) {
                ctx.addPath(p.path)
                ctx.strokePath()
            }
        }
        if s > 40 { stroke(g.rivers, c.river, 0.9) }
        stroke(g.namedRivers, c.river, min(2.4, 1 + s / 300))
        stroke(coast.shore, c.shore, 1)
        ctx.restoreGState()
        fade(ctx, c)

        // The road ahead dotted, the road so far on top of it: solid, or dashed where an end is uncertain.
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for (done, unsure) in [(false, false), (false, true), (true, true), (true, false)] {
            let path = CGMutablePath()
            var end: CGPoint?
            for l in scene.legs where l.done == done && l.unsure == unsure {
                if end != l.from { path.move(to: camera.screen(l.from, in: size)) }
                path.addLine(to: camera.screen(l.to, in: size))
                end = l.to
            }
            guard !path.isEmpty else { continue }
            ctx.setStrokeColor(c.accent.withAlphaComponent(done ? 1 : 0.6).cgColor)
            ctx.setLineWidth(done ? 3.5 : 2)
            ctx.setLineDash(phase: 0, lengths: !done ? [2, 6] : unsure ? [6, 8] : [])
            ctx.addPath(path)
            ctx.strokePath()
        }
        ctx.setLineDash(phase: 0, lengths: [])

        let names = names()
        hits = scene.markers.enumerated().map { i, m in (m.place, camera.screen(m.at, in: size), names.first { $0.marker == i }?.rect) }
        // The least important first, so that the lit one is on top.
        for m in scene.markers.sorted(by: { $0.tier.rawValue > $1.tier.rawValue }) {
            let p = camera.screen(m.at, in: size), r = Self.radius(m)
            guard r > 0, bounds.insetBy(dx: -20, dy: -20).contains(p) else { continue }
            let circle = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
            if m.ring {
                ctx.setFillColor(c.halo.withAlphaComponent(0.8).cgColor)
                ctx.fillEllipse(in: circle)
                if m.tier == .lit {
                    ctx.setFillColor(c.accent.withAlphaComponent(0.22).cgColor)
                    ctx.fillEllipse(in: circle)
                }
                ctx.setLineCap(.butt)
                ctx.setLineDash(phase: 0, lengths: [3, 2.5])
                ctx.setLineWidth(m.tier == .lit ? 2.6 : 1.7)
                ctx.setStrokeColor((m.tier == .far ? c.muted : c.accent).cgColor)
                ctx.strokeEllipse(in: circle)
                ctx.setLineDash(phase: 0, lengths: [])
            } else {
                ctx.setFillColor(c.dot.cgColor)
                ctx.fillEllipse(in: circle.insetBy(dx: -2, dy: -2))
                ctx.setFillColor((m.tier == .lit ? c.accent : m.tier == .near ? c.ink : c.muted).cgColor)
                ctx.fillEllipse(in: circle)
            }
        }
        for n in names {
            guard let picture = line(n.text, n.style, ink: n.ink, halo: c.halo).picture else { continue }
            let r = n.rect.insetBy(dx: -Self.rim, dy: -Self.rim)
            // Core Graphics draws a picture from its foot up.
            ctx.saveGState()
            ctx.translateBy(x: r.minX, y: r.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(picture, in: CGRect(origin: .zero, size: r.size))
            ctx.restoreGState()
        }
    }

    /// Regions, on land only and softly: their edges are approximate.
    private func shade(_ ctx: CGContext, _ c: Colors) {
        ctx.saveGState()
        ctx.addPath(atlas.geometry.coast(camera.scale).land)
        ctx.clip(using: .evenOdd)
        let s = camera.scale
        for sh in scene.shades.sorted(by: { !$0.lit && $1.lit }) {
            guard let path = atlas.shapes[sh.place] else { continue }
            ctx.addPath(path)
            ctx.setFillColor(c.accent.withAlphaComponent(sh.lit ? 0.16 : 0.08).cgColor)
            ctx.fillPath(using: .evenOdd)
            ctx.addPath(path)
            ctx.setStrokeColor(c.accent.withAlphaComponent(sh.lit ? 0.8 : 0.4).cgColor)
            ctx.setLineWidth((sh.lit ? 1.5 : 1.1) / s)
            ctx.setLineDash(phase: 0, lengths: [5 / s, 4 / s])
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    /// The map's own edge runs out softly into the page.
    private func fade(_ ctx: CGContext, _ c: Colors) {
        let b = atlas.geometry.box, size = bounds.size
        let a = camera.screen(b.origin, in: size), z = camera.screen(CGPoint(x: b.maxX, y: b.maxY), in: size)
        guard let g = CGGradient(colorsSpace: nil, colors: [c.page.cgColor, c.page.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1]) else { return }
        let w: CGFloat = 36
        if a.x > 0 { ctx.drawLinearGradient(g, start: a, end: CGPoint(x: a.x + w, y: a.y), options: []) }
        if a.y > 0 { ctx.drawLinearGradient(g, start: a, end: CGPoint(x: a.x, y: a.y + w), options: []) }
        if z.x < size.width { ctx.drawLinearGradient(g, start: z, end: CGPoint(x: z.x - w, y: z.y), options: []) }
        if z.y < size.height { ctx.drawLinearGradient(g, start: z, end: CGPoint(x: z.x, y: z.y - w), options: []) }
    }
}
