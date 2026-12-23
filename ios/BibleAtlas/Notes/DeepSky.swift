// A small night sky with the pairs of a note drawn as arcs over the words or verses
// they join, as web/src/ui/extras/figures/Strip.tsx: arcs side by side for lines
// said again, a broken arc for lines set opposite, arcs inside arcs for a mirror,
// steps for lines that build, a dashed arc between two people. The night is the
// same in light and dark, as on the links map.

import SwiftUI

enum DeepColor {
    /// The violet of these notes, on the page and in the night.
    static let ink = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.843, green: 0.627, blue: 1, alpha: 1) : UIColor(red: 0.49, green: 0.235, blue: 0.596, alpha: 1) })
    static let tint = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.843, green: 0.627, blue: 1, alpha: 0.2) : UIColor(red: 0.49, green: 0.235, blue: 0.596, alpha: 0.13) })
    static let arc = Color(red: 0.843, green: 0.627, blue: 1)
    static let base = Color(red: 0.627, green: 0.675, blue: 0.922).opacity(0.35)
    static let label = Color(red: 0.953, green: 0.933, blue: 0.886)
}

/// Where everything stands, worked out from the width and the size of the words.
struct DeepSkyPlan {
    static let sky: CGFloat = 112, line: CGFloat = 112 * 0.8, side: CGFloat = 22
    enum Fit { case one, two, letters }

    let strip: DeepStrip
    let width: CGFloat
    /// How much larger than the site's the words are.
    let scale: CGFloat
    let fit: Fit

    init(_ strip: DeepStrip, width: CGFloat, scale: CGFloat, wide: (DeepStrip.Tick) -> CGFloat) {
        self.strip = strip
        self.width = width
        self.scale = scale
        let n = strip.ticks.count, inner = max(1, width - 2 * Self.side), wides = strip.ticks.map(wide)
        // Where each tick's words start and end: the first and the last are set from the edges in.
        let spans = wides.indices.map { i -> (CGFloat, CGFloat) in
            let x = Self.side + (n <= 1 ? inner / 2 : CGFloat(i) / CGFloat(n - 1) * inner)
            if n > 1, i == 0 { return (x - 8, x - 8 + wides[i]) }
            if n > 1, i == n - 1 { return (x + 8 - wides[i], x + 8) }
            return (x - wides[i] / 2, x + wides[i] / 2)
        }
        /// In so many rows no words touch the next in their row, or the edge.
        func clear(_ rows: Int) -> Bool {
            spans.allSatisfy { $0.0 >= 4 && $0.1 <= width - 4 } && spans.indices.dropFirst(rows).allSatisfy { spans[$0].0 - spans[$0 - rows].1 >= 7 }
        }
        fit = clear(1) ? .one : clear(2) ? .two : .letters
    }

    var inner: CGFloat { max(1, width - 2 * Self.side) }
    var bars: CGFloat { strip.bars.isEmpty ? 0 : CGFloat(strip.bars.count) * 26 * scale + 2 }
    var height: CGFloat { Self.line + bars + 34 * scale + (fit == .two ? 15 * scale : 0) }

    func x(_ i: Double) -> CGFloat { Self.side + (strip.ticks.count <= 1 ? inner / 2 : CGFloat(i) / CGFloat(strip.ticks.count - 1) * inner) }

    func rise(_ a: DeepStrip.Arc) -> CGFloat {
        let r = abs(x(a.to) - x(a.from)) / 2
        return max(14, 0.8 * Self.line * 0.95 * pow(min(1, r / (inner / 2)), 0.6))
    }

    func point(_ a: DeepStrip.Arc, _ t: CGFloat) -> CGPoint {
        CGPoint(x: x(a.from) + (x(a.to) - x(a.from)) * t, y: Self.line - rise(a) * sin(.pi * t))
    }

    func path(_ a: DeepStrip.Arc, _ from: CGFloat = 0, _ to: CGFloat = 1) -> Path {
        Path { p in p.addLines((0...32).map { point(a, from + (to - from) * CGFloat($0) / 32) }) }
    }

    /// Whether a tick's letter or number is written when only those are: as many as stand clear, and always the last.
    func numbered(_ i: Int) -> Bool {
        let last = strip.ticks.count - 1
        guard fit == .letters, last > 0 else { return true }
        let every = max(1, Int((22 * scale / (inner / CGFloat(last))).rounded(.up)))
        return i == last || i % every == 0 && last - i >= every
    }

    /// The pair whose arc, or whose tick, is nearest a finger.
    func pair(at p: CGPoint) -> Int? {
        var best: (Int, CGFloat)?
        for a in strip.arcs {
            for k in 0...32 {
                let q = point(a, CGFloat(k) / 32), d = hypot(p.x - q.x, p.y - q.y)
                if d < best?.1 ?? 30 { best = (a.pair, d) }
            }
        }
        if best == nil, p.y > Self.line {
            for a in strip.arcs { for end in [a.from, a.to] where abs(x(end) - p.x) < best?.1 ?? 22 { best = (a.pair, abs(x(end) - p.x)) } }
        }
        return best?.0
    }
}

struct DeepSky: View {
    let strip: DeepStrip
    /// The pair that is lit.
    @Binding var lit: Int?
    @ScaledMetric(relativeTo: .caption) private var text: CGFloat = 12
    @State private var width: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var still

    /// The strip keeps its shape at the largest sizes: its words are all under it too.
    private var scale: CGFloat { min(max(text / 12, 1), 1.35) }

    private func set(_ t: DeepStrip.Tick, words: Bool) -> Text {
        let letter = t.letter.map { Text($0).font(.system(size: (words ? 10.5 : 12) * scale, weight: .semibold)).foregroundStyle(DeepColor.arc).baselineOffset(words ? 3 * scale : 0) }
        guard words || letter == nil else { return letter! }
        let name = Text(t.label).font(.system(size: 12 * scale, weight: .medium)).foregroundStyle(DeepColor.label.opacity(0.88))
        // The space is set like the words: left alone it would be as large as the page's own letters.
        return letter.map { Text("\(name)\(Text(" ").font(.system(size: 10.5 * scale)))\($0)") } ?? name
    }

    var body: some View {
        // Measured once by the system's own letters, so that what fits is known before it is drawn.
        let font = UIFont.systemFont(ofSize: 12 * scale, weight: .medium), small = UIFont.systemFont(ofSize: 10.5 * scale, weight: .semibold)
        let plan = DeepSkyPlan(strip, width: width, scale: scale) { t in
            (t.label as NSString).size(withAttributes: [.font: font]).width + (t.letter.map { (" \($0)" as NSString).size(withAttributes: [.font: small]).width } ?? 0)
        }
        Canvas { ctx, size in if size.width > 0 { draw(&ctx, size, plan) } }
            .frame(height: plan.height)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .contentShape(Rectangle())
            .onTapGesture { p in
                guard let pair = plan.pair(at: p) else { return lit = nil }
                withAnimation(still ? nil : .easeOut(duration: 0.15)) { lit = lit == pair ? nil : pair }
            }
            .accessibilityElement()
            .accessibilityLabel(strip.label)
            .accessibilityAddTraits(.isImage)
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, _ p: DeepSkyPlan) {
        let line = DeepSkyPlan.line, last = strip.ticks.count - 1
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
            Gradient(stops: [.init(color: MapColor.top, location: 0), .init(color: MapColor.horizon, location: 0.8 * line / size.height), .init(color: MapColor.glow, location: line / size.height), .init(color: MapColor.top, location: 1)]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        ctx.stroke(Path { $0.move(to: CGPoint(x: DeepSkyPlan.side - 8, y: line)); $0.addLine(to: CGPoint(x: size.width - DeepSkyPlan.side + 8, y: line)) }, with: .color(DeepColor.base), lineWidth: 1)

        for (i, b) in strip.bars.enumerated() {
            let y = line + 10 + CGFloat(i) * 26 * scale, x0 = p.x(b.from), x1 = max(p.x(b.to), x0 + 3)
            ctx.stroke(Path { $0.move(to: CGPoint(x: x0, y: y)); $0.addLine(to: CGPoint(x: x1, y: y)) }, with: .color(DeepColor.arc.opacity(0.6)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            let name = ctx.resolve(set(.init(label: b.label), words: true)), wide = name.measure(in: size).width
            // The name under its bar, from where the bar starts, kept inside the sky.
            ctx.draw(name, at: CGPoint(x: max(8, min(x0, size.width - 8 - wide)), y: y + 4), anchor: .topLeading)
        }

        var night = ctx
        night.addFilter(.shadow(color: DeepColor.arc.opacity(0.55), radius: 3))
        if strip.stair, last > 0 {
            let step = min(16, (line - 22) / CGFloat(last))
            night.stroke(Path { q in
                q.move(to: CGPoint(x: p.x(0), y: line))
                q.addLine(to: CGPoint(x: p.x(0), y: line - 14))
                for i in 0..<last {
                    q.addLine(to: CGPoint(x: p.x(Double(i + 1)), y: line - 14 - CGFloat(i) * step))
                    q.addLine(to: CGPoint(x: p.x(Double(i + 1)), y: line - 14 - CGFloat(i + 1) * step))
                }
            }, with: .color(DeepColor.arc), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        }
        for a in strip.arcs {
            let on = lit == a.pair, shade = GraphicsContext.Shading.color(DeepColor.arc.opacity(lit == nil || on ? 1 : 0.3))
            let pen = StrokeStyle(lineWidth: on ? 2.8 : 1.6, lineCap: .round, dash: a.style == .dashed ? [5, 4] : [])
            if a.style == .broken {
                // A gap at the top: the second line turns the first.
                night.stroke(p.path(a, 0, 0.42), with: shade, style: pen)
                night.stroke(p.path(a, 0.58, 1), with: shade, style: pen)
            } else { night.stroke(p.path(a), with: shade, style: pen) }
        }
        if let c = strip.centre {
            // Under the smallest arc over it when there is room, and else over that arc.
            let low = strip.arcs.filter { p.x($0.from) < p.x(c) && p.x($0.to) > p.x(c) }.map { line - p.point($0, (p.x(c) - p.x($0.from)) / (p.x($0.to) - p.x($0.from))).y }.min() ?? 100
            let under = low >= 20 * scale
            ctx.draw(Text("turn").font(.system(size: 11 * scale)).foregroundStyle(DeepColor.arc), at: CGPoint(x: p.x(c), y: under ? line - 2 : line - low - 3), anchor: .bottom)
        }
        for (i, t) in strip.ticks.enumerated() {
            let x = p.x(Double(i)), r: CGFloat = t.here ? 3.6 : 2.8
            if t.here { ctx.stroke(Path(ellipseIn: CGRect(x: x - 7, y: line - 7, width: 14, height: 14)), with: .color(DeepColor.label.opacity(0.9)), lineWidth: 1.4) }
            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: line - r, width: 2 * r, height: 2 * r)), with: .color(t.here ? MapColor.lamp : DeepColor.arc))
            let words = p.fit != .letters || t.letter == nil
            guard p.numbered(i), !(words && t.label.isEmpty && t.letter == nil) else { continue }
            let y = line + 10 + p.bars + (p.fit == .two && i % 2 == 1 ? 15 * scale : 0)
            let ends = last > 0 && words && !t.label.isEmpty
            ctx.draw(set(t, words: words), at: CGPoint(x: ends && i == 0 ? x - 8 : ends && i == last ? x + 8 : x, y: y), anchor: ends && i == 0 ? .topLeading : ends && i == last ? .topTrailing : .top)
        }
    }
}
