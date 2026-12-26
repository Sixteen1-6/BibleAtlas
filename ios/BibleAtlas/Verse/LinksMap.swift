// The links map: the Bible down the left, and an arc to each verse this one is
// linked to, in the site's own colors (web/src/ui/colors.ts) and shapes
// (web/src/gl/arcs.ts, layout.ts) turned on their side.
//
// It is drawn in layers so that sliding redraws only the lit arc: the sky, the
// glow of all links (a picture, see scripts/glow.swift), this verse's arcs and
// the line are each drawn once.

import ImageIO
import SwiftUI

// MARK: The site's colors

enum MapColor {
    /// By the earlier end of a link, Genesis to Revelation.
    static let spectrum: [SIMD3<Double>] = [0xff5f6d, 0xff9a4a, 0xffd34e, 0x8be36f, 0x2fd6c5, 0x4b9bff, 0x8c6dff, 0xe86bff].map(parts)
    static let genre: [String: Color] = [
        "law": hex(0x5b8def), "history": hex(0x2fbfa5), "wisdom": hex(0xe8b44c), "major-prophets": hex(0xf06b8e), "minor-prophets": hex(0xa77bf0),
        "gospels": hex(0xffcf5c), "acts": hex(0x4cc6f0), "pauline": hex(0x5fd38d), "general": hex(0xe5925a), "apocalyptic": hex(0xff6b5a),
    ]
    static let top = hex(0x04060e)
    static let horizon = hex(0x0e1430)
    static let glow = hex(0x2a2350)
    /// The chosen verse, and the ends of its links.
    static let lamp = hex(0xffd27a)
    static let onLamp = hex(0x1c1f30)
    static let text = hex(0xf3eee2)
    static let quiet = hex(0xb9c0dc)

    private static func parts(_ n: Int) -> SIMD3<Double> { SIMD3(Double(n >> 16 & 255), Double(n >> 8 & 255), Double(n & 255)) / 255 }
    static func color(_ c: SIMD3<Double>) -> Color { Color(.sRGB, red: c.x, green: c.y, blue: c.z) }
    static func hex(_ n: Int) -> Color { color(parts(n)) }

    /// A link's color: where verse v is in the canon, with the site's 40 verses' room between books.
    static func arc(_ v: Int, in atlas: Atlas) -> Color {
        let f = (Double(v) + 0.5 + 40 * Double(atlas.verseBook[v])) / Double(atlas.n + 40 * (atlas.books.count - 1)) * 7
        let i = min(Int(f), 6)
        return color(spectrum[i] + (spectrum[i + 1] - spectrum[i]) * (f - Double(i)))
    }
}

// MARK: Where things are

/// Where a verse is on the line, and the shape of an arc, on a map of one size.
struct LinksPlan: Equatable {
    /// The line, from the left edge.
    static let line: CGFloat = 96
    /// The testaments' shares of the line, about half each so that the New is
    /// not squeezed, and how an arc grows with its length. The glow's picture
    /// is drawn with the same numbers (scripts/glow.swift).
    static let old: CGFloat = 0.449, new: CGFloat = 0.522, shape: CGFloat = 0.6

    let size: CGSize
    let matthew: Int
    let n: Int

    /// Room above and below for the name of a verse at either end.
    var top: CGFloat { 30 }
    var length: CGFloat { max(1, size.height - top - 28) }
    /// How far the longest arc reaches from the line.
    var reach: CGFloat { max(1, min(size.width - Self.line - 20, length * 1.25)) }

    /// 0 at Genesis 1:1, 1 at Revelation 22:21.
    func down(_ v: Int) -> CGFloat {
        v < matthew ? Self.old * CGFloat(v) / CGFloat(matthew - 1) : 1 - Self.new + Self.new * CGFloat(v - matthew) / CGFloat(n - 1 - matthew)
    }

    func y(_ v: Int) -> CGFloat { top + length * down(v) }

    func arc(_ a: Int, _ b: Int) -> Path {
        var p = Path()
        p.addLines((0...48).map { point(a, b, CGFloat($0) / 48) })
        return p
    }

    private func point(_ a: Int, _ b: Int, _ t: CGFloat) -> CGPoint {
        let tall = reach * pow(abs(down(b) - down(a)), Self.shape)
        return CGPoint(x: Self.line + tall * sin(.pi * t), y: y(a) + (y(b) - y(a)) * t)
    }

    /// The link a finger at p means: near the line the one that ends nearest,
    /// out among the arcs the one that passes nearest. Nothing when none is close.
    func nearest(to p: CGPoint, from verse: Int, among links: [Link]) -> Int? {
        let ends = p.x < Self.line + 22
        var best: (Int, CGFloat)?
        for (i, l) in links.enumerated() {
            var d = CGFloat.infinity
            if ends {
                d = abs(y(l.verse) - p.y)
            } else {
                var a = point(verse, l.verse, 0)
                for k in 1...24 {
                    let b = point(verse, l.verse, CGFloat(k) / 24)
                    d = min(d, distance(p, a, b))
                    a = b
                }
            }
            if d < best?.1 ?? 30 { best = (i, d) }
        }
        return best?.0
    }

    private func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y, long = dx * dx + dy * dy
        let t = long > 0 ? min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / long, 0), 1) : 0
        return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
    }
}

/// A thumb sliding up or down: one link for each small distance, wherever it began.
struct LinkSlide {
    static let step: CGFloat = 14
    /// A finger that has moved less than this is still a tap.
    static let slack: CGFloat = 8
    /// Where the finger came down.
    var start: CGPoint?
    private var from: (y: CGFloat, at: Int)?
    private(set) var moved = false

    init(start: CGPoint? = nil) { self.start = start }

    /// The link to light for a finger now at `y`.
    mutating func move(to y: CGFloat, at: Int, of count: Int) -> Int {
        guard let start, moved || abs(y - start.y) > Self.slack else { return at }
        moved = true
        let begun = from ?? (start.y + (y > start.y ? Self.slack : -Self.slack), at)
        let want = begun.at + Int((y - begun.y) / Self.step)
        let to = min(max(want, 0), count - 1)
        // Past either end the count starts again, so that turning back answers at once.
        from = want == to ? begun : (y, to)
        return to
    }
}

// MARK: The sky

/// The site's night sky, lightest at the line, with its few faint stars.
struct LinksSky: View, Equatable {
    let line: CGFloat

    var body: some View {
        Canvas { ctx, size in
            let all = CGRect(origin: .zero, size: size)
            // horizon to top, as the seventh tenth power of the distance from the line.
            func mixed(_ t: Double) -> Color { MapColor.horizon.mix(with: MapColor.top, by: pow(t, 0.7), in: .device) }
            let at = line / size.width
            let stops = [Gradient.Stop(color: mixed(0.6), location: 0), .init(color: mixed(0.3), location: at / 2)]
                + (0...8).map { Gradient.Stop(color: mixed(Double($0) / 8), location: at + (1 - at) * CGFloat($0) / 8) }
            ctx.fill(Path(all), with: .linearGradient(Gradient(stops: stops), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
            // Darker over the title, so that the light keeps to the line.
            let dark = Gradient(stops: [.init(color: MapColor.top.opacity(0.8), location: 0), .init(color: MapColor.top.opacity(0.6), location: 0.5), .init(color: MapColor.top.opacity(0), location: 1)])
            ctx.fill(Path(all), with: .linearGradient(dark, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height * 0.24)))
            // The same stars each time.
            var seed: UInt64 = 4
            func next() -> Double {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return Double(seed >> 40) / Double(1 << 24)
            }
            for _ in 0..<Int(size.width * size.height / 1100) {
                let x = next() * size.width, y = next() * size.height, light = 0.08 + 0.34 * pow(next(), 4), near = next()
                if x < line + 24, near < 0.6 { continue }
                let r = 0.7 + light * 1.2
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(Color(red: 0.86, green: 0.9, blue: 1).opacity(light)))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: The glow

/// Every link with 8 or more votes, faint behind the verse's own.
struct LinksGlow: View {
    let plan: LinksPlan
    @State private var picture = LinksGlow.kept
    @MainActor private static var kept: CGImage?

    var body: some View {
        ZStack(alignment: .topLeading) {
            // The light along the line, and only along it.
            LinearGradient(stops: Self.line, startPoint: .leading, endPoint: .trailing)
                .frame(width: 96, height: plan.length + 40)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12), .init(color: .black, location: 0.88), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .offset(x: LinksPlan.line - 48, y: plan.top - 20)
                .blendMode(.plusLighter)
            if let picture {
                Image(decorative: picture, scale: 1)
                    .resizable()
                    .interpolation(.medium)
                    .frame(width: plan.reach, height: plan.length)
                    // The site's sky while a verse is lit.
                    .opacity(0.4)
                    .blendMode(.screen)
                    .offset(x: LinksPlan.line, y: plan.top)
                    .transition(.opacity)
            }
        }
        .frame(width: plan.size.width, height: plan.size.height, alignment: .topLeading)
        .task {
            guard picture == nil else { return }
            let image = await Task.detached(priority: .userInitiated) { Self.load() }.value
            Self.kept = image
            withAnimation(.easeOut(duration: 0.25)) { picture = image }
        }
        .accessibilityHidden(true)
    }

    nonisolated static let address = Bundle.main.url(forResource: "LinksGlow", withExtension: "heic")

    /// Read and unpacked away from the main thread.
    nonisolated static func load() -> CGImage? {
        guard let url = address, let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    private static let line: [Gradient.Stop] = (0...12).map {
        let d = abs(Double($0) - 6) / 6 * 48
        return .init(color: MapColor.glow.opacity(0.35 * (exp(-d / 17) - exp(-48.0 / 17))), location: CGFloat($0) / 12)
    }
}

// MARK: The verse's links

/// An arc for each link, at rest. Those of a kind have its color, and an echo is dashed.
struct LinksArcs: View, Equatable {
    let atlas: Atlas
    let plan: LinksPlan
    let verse: Int
    let links: [Link]
    let kinds: [Int: LinkKind]

    static func == (a: Self, b: Self) -> Bool { a.plan == b.plan && a.verse == b.verse && a.kinds == b.kinds && a.links.elementsEqual(b.links) { $0.verse == $1.verse } }

    var body: some View {
        // Hundreds together are each drawn fainter, as on the site.
        let strength = links.count > 100 ? 0.4 : links.count > 40 ? 0.6 : 0.8
        Canvas { ctx, _ in
            for l in links where kinds[l.verse] == nil {
                ctx.stroke(plan.arc(verse, l.verse), with: .color(MapColor.arc(min(verse, l.verse), in: atlas).opacity(strength)), lineWidth: links.count > 100 ? 1.2 : 1.7)
            }
            // Over the rest, and never fainter for their number.
            for l in links {
                guard let k = kinds[l.verse] else { continue }
                ctx.stroke(plan.arc(verse, l.verse), with: .color(k.onMap.opacity(0.95)), style: StrokeStyle(lineWidth: k.isDashed ? 1.6 : 2, dash: k.isDashed ? [4, 4] : []))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The Bible itself: a bar for each book, the names of its parts, and a dot where each link ends, gold unless it is of a kind.
struct LinksLine: View, Equatable {
    let atlas: Atlas
    let plan: LinksPlan
    let links: [Link]
    let kinds: [Int: LinkKind]

    static func == (a: Self, b: Self) -> Bool { a.plan == b.plan && a.kinds == b.kinds && a.links.elementsEqual(b.links) { $0.verse == $1.verse } }

    private static let names = ["law": "Law", "history": "History", "wisdom": "Poetry", "major-prophets": "Prophets", "minor-prophets": "Prophets", "gospels": "Gospels", "acts": "Acts", "pauline": "Letters", "general": "Letters", "apocalyptic": "Revelation"]

    var body: some View {
        Canvas { ctx, _ in
            let x = LinksPlan.line
            var parts: [(name: String, from: CGFloat, to: CGFloat)] = []
            for (i, b) in atlas.books.enumerated() {
                let last = (i + 1 < atlas.books.count ? atlas.books[i + 1].start : atlas.n) - 1
                let from = plan.y(b.start), to = plan.y(last)
                let bar = CGRect(x: x - 2, y: from + 0.4, width: 4, height: max(0.8, to - from - 0.4))
                ctx.fill(Path(bar), with: .color(MapColor.genre[b.genre] ?? MapColor.quiet))
                let name = Self.names[b.genre] ?? ""
                if parts.last?.name == name { parts[parts.count - 1].to = to } else { parts.append((name, from, to)) }
            }
            var under = -CGFloat.infinity
            for p in parts {
                let text = ctx.resolve(Text(p.name).font(.caption).foregroundStyle(MapColor.quiet))
                let size = text.measure(in: plan.size), y = (p.from + p.to) / 2
                // On a low map a name with no room is left out.
                guard y - size.height / 2 >= under - 3 else { continue }
                ctx.draw(text, at: CGPoint(x: x - 12, y: y), anchor: .trailing)
                under = y + size.height / 2
            }
            let r: CGFloat = links.count > 40 ? 2.8 : 3.6
            // Those of a kind last, or a neighbor's gold would cover them.
            for l in links.filter({ kinds[$0.verse] == nil }) + links.filter({ kinds[$0.verse] != nil }) {
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: plan.y(l.verse) - r, width: 2 * r, height: 2 * r)), with: .color(kinds[l.verse]?.onMap ?? MapColor.lamp))
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityHidden(true)
    }
}

/// The one lit arc, drawn as far as it has grown from the verse.
struct LitArc: View {
    let atlas: Atlas
    let plan: LinksPlan
    let verse: Int
    let to: Int
    let kind: LinkKind?
    let grown: CGFloat

    var body: some View {
        let arc = plan.arc(verse, to), color = kind?.onMap ?? MapColor.arc(min(verse, to), in: atlas), isDashed = kind?.isDashed == true
        ZStack {
            // Set apart from the arcs it lies among.
            Grown(arc: arc, by: grown).stroke(MapColor.top.opacity(0.6), style: StrokeStyle(lineWidth: 7.5, lineCap: .butt, lineJoin: .round))
            // Its light, without a blur to work out at every step.
            ForEach([(13.0, 0.07), (9.0, 0.12), (6.0, 0.22)], id: \.0) { width, light in
                Grown(arc: arc, by: grown).stroke(color.opacity(light), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            Grown(arc: arc, by: grown).stroke(color, style: StrokeStyle(lineWidth: 3.6, lineCap: isDashed ? .butt : .round, lineJoin: .round, dash: isDashed ? [7, 6] : []))
        }
        .accessibilityHidden(true)
    }

    private struct Grown: Shape {
        let arc: Path
        var by: CGFloat
        var animatableData: CGFloat {
            get { by }
            set { by = newValue }
        }
        func path(in rect: CGRect) -> Path { by >= 1 ? arc : arc.trimmedPath(from: 0, to: max(0, by)) }
    }
}

/// The chosen verse in gold, and the lit one named above or below it.
struct LinksNames: View {
    let atlas: Atlas
    let plan: LinksPlan
    let verse: Int
    let lit: Link?
    let kind: LinkKind?
    /// The lit verse is named once its arc has reached it.
    let arrived: Bool
    @ScaledMetric(relativeTo: .subheadline) private var pill: CGFloat = 26
    @ScaledMetric(relativeTo: .subheadline) private var line: CGFloat = 20

    var body: some View {
        let x = LinksPlan.line, y = plan.y(verse), room = plan.size.width - x - 14 - 12
        // The pill stays on the map when the verse is at either end of the Bible.
        let pill = min(pill, 34), line = min(line, 26), half = pill / 2, middle = min(max(y, half), plan.size.height - half)
        ZStack(alignment: .topLeading) {
            if let lit {
                let to = plan.y(lit.verse), above = lit.verse < verse
                // Clear of its own arc, and of the chosen verse's name.
                let at = above ? min(to - 6, middle - half - 3) - line : max(to + 6, middle + half + 3)
                Text(atlas.label(lit.verse, span: lit.span))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(MapColor.text)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .shadow(color: MapColor.top, radius: 2).shadow(color: MapColor.top, radius: 3)
                    .frame(width: room, height: line, alignment: .leading)
                    .offset(x: x + 14, y: at)
                    .opacity(arrived ? 1 : 0)
                dot(kind?.onMap ?? MapColor.arc(min(verse, lit.verse), in: atlas)).offset(x: x - 8.75, y: to - 8.75).opacity(arrived ? 1 : 0)
            }
            dot(MapColor.lamp).offset(x: x - 8.75, y: y - 8.75)
            Text(atlas.label(verse))
                .font(.footnote.weight(.bold))
                .foregroundStyle(MapColor.onLamp)
                .lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 10)
                .frame(height: pill)
                .background(Capsule().fill(MapColor.lamp))
                .frame(width: room, alignment: .leading)
                .offset(x: x + 13, y: middle - half)
        }
        .frame(width: plan.size.width, height: plan.size.height, alignment: .topLeading)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityHidden(true)
    }

    private func dot(_ c: Color) -> some View {
        Circle().fill(c).overlay(Circle().strokeBorder(MapColor.top, lineWidth: 2.5)).frame(width: 17.5, height: 17.5)
    }
}
