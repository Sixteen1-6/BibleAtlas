// The wheel itself. The ribbons and the rim are drawn once and then only turned;
// the book at the foot, with its own ribbons, is drawn again when it changes; the
// names stay upright at every turn.

import SwiftUI

/// Where the wheel is on a picture of one size.
struct WheelPlan: Equatable {
    /// Room beside the rim for a name, over it, and under it for the gold one.
    static let side: CGFloat = 54, over: CGFloat = 26, under: CGFloat = 50
    static let rim: CGFloat = 13
    let size: CGSize

    var radius: CGFloat { max(40, min((size.width - 2 * Self.side) / 2, (size.height - Self.over - Self.under) / 2) - Self.rim) }
    var center: CGPoint {
        let tall = 2 * (radius + Self.rim), spare = size.height - Self.over - Self.under - tall
        return CGPoint(x: size.width / 2, y: Self.over + max(0, spare) * 0.55 + tall / 2)
    }
    /// The square the wheel is drawn in.
    var square: CGFloat { 2 * (radius + Self.rim + 1) }

    /// How far to turn the wheel for a book to stand at the foot, going the short way round.
    static func turn(to middle: Double, from now: Double) -> Double {
        let want = Double.pi / 2 - middle
        return want + ((now - want) / Wheel.full).rounded() * Wheel.full
    }

    /// The turn of a thumb that moved from p to q. Near the middle a small move is not a wild one.
    func turned(from p: CGPoint, to q: CGPoint) -> Double {
        let x = p.x - center.x, y = p.y - center.y, far = max(hypot(x, y), radius * 0.45)
        return Double((x * (q.y - p.y) - y * (q.x - p.x)) / (far * far))
    }
}

/// Paths on a wheel of one size, before it is turned.
private struct WheelPaths {
    let c: CGFloat, r: CGFloat
    init(_ plan: WheelPlan) { c = plan.square / 2; r = plan.radius }

    func at(_ a: Double, _ r: CGFloat) -> CGPoint { CGPoint(x: c + cos(a) * r, y: c + sin(a) * r) }

    func ribbon(_ p: Wheel.Arc, _ q: Wheel.Arc) -> Path {
        var path = Path()
        let c = CGPoint(x: c, y: c)
        path.move(to: at(p.from, r))
        path.addArc(center: c, radius: r, startAngle: .radians(p.from), endAngle: .radians(p.to), clockwise: false)
        path.addQuadCurve(to: at(q.from, r), control: c)
        path.addArc(center: c, radius: r, startAngle: .radians(q.from), endAngle: .radians(q.to), clockwise: false)
        path.addQuadCurve(to: at(p.from, r), control: c)
        return path
    }

    func rim(_ a: Wheel.Arc) -> Path {
        var path = Path()
        let c = CGPoint(x: c, y: c)
        path.addArc(center: c, radius: r + 2, startAngle: .radians(a.from), endAngle: .radians(a.to), clockwise: false)
        path.addArc(center: c, radius: r + WheelPlan.rim, startAngle: .radians(a.to), endAngle: .radians(a.from), clockwise: true)
        path.closeSubpath()
        return path
    }

    /// The middle of a ribbon, from end to end.
    func spine(_ p: Wheel.Arc, _ q: Wheel.Arc) -> Path {
        var path = Path()
        path.move(to: at(p.middle, r))
        path.addQuadCurve(to: at(q.middle, r), control: CGPoint(x: c, y: c))
        return path
    }

    /// A thin thread for two books too small for a ribbon: through the middle when far apart.
    func thread(_ p: Double, _ q: Double) -> Path {
        var d = (q - p).truncatingRemainder(dividingBy: Wheel.full)
        if d > .pi { d -= Wheel.full }
        if d < -.pi { d += Wheel.full }
        let k = 0.82 * pow(1 - abs(d) / .pi, 2)
        var path = Path()
        path.move(to: at(p, r))
        path.addQuadCurve(to: at(q, r), control: at(p + d / 2, r * k))
        return path
    }
}

extension Wheel {
    /// Ribbons between the Testaments are pale silver, since every color of a kind of book is taken.
    static let across = MapColor.hex(0xe6e9ff)

    func color(_ i: Int) -> Color { MapColor.genre[atlas.books[i].genre] ?? MapColor.quiet }
    func color(_ i: Int, _ j: Int) -> Color { atlas.books[i].isOldTestament != atlas.books[j].isOldTestament ? Self.across : color(min(i, j)) }

    /// The ribbon of a book that a finger is on, as the partner at its other end.
    func partner(of f: WheelBook, at p: CGPoint, _ plan: WheelPlan, turn: Double) -> Int? {
        let book = f.i
        let x = p.x - plan.center.x, y = p.y - plan.center.y, paths = WheelPaths(plan)
        let q = CGPoint(x: paths.c + x * cos(turn) + y * sin(turn), y: paths.c - x * sin(turn) + y * cos(turn))
        if let k = byBook[book].first(where: { paths.ribbon(ends[$0].0, ends[$0].1).contains(q) }) { return top[k].i == book ? top[k].j : top[k].i }
        // A ribbon is thinner than a finger: one of those drawn wide counts from close by.
        for wide in [10, 24] as [CGFloat] {
            for p in f.partners {
                let line = ribbon(book, p.j).map { paths.spine(ends[$0].0, ends[$0].1) } ?? paths.thread(books[book].middle, books[p.j].middle)
                if line.strokedPath(StrokeStyle(lineWidth: wide)).contains(q) { return p.j }
            }
        }
        return nil
    }
}

struct WheelPicture: View, Animatable {
    let wheel: Wheel
    let facts: WheelBook
    /// The other book, while the verses that join two are open.
    let pair: Int?
    let plan: WheelPlan
    var turn: Double

    var animatableData: Double {
        get { turn }
        set { turn = newValue }
    }

    var body: some View {
        ZStack {
            Group {
                Ribbons(wheel: wheel, plan: plan).equatable()
                Lit(wheel: wheel, plan: plan, facts: facts, pair: pair).equatable()
            }
            .frame(width: plan.square, height: plan.square)
            .rotationEffect(.radians(turn))
            .position(plan.center)
            Names(wheel: wheel, plan: plan, facts: facts, pair: pair, turn: turn)
        }
        .frame(width: plan.size.width, height: plan.size.height)
        .accessibilityHidden(true)
    }

    /// Every ribbon and book, quiet behind the chosen one's.
    private struct Ribbons: View, Equatable {
        let wheel: Wheel
        let plan: WheelPlan
        static func == (a: Self, b: Self) -> Bool { a.plan == b.plan }

        var body: some View {
            Canvas { ctx, _ in
                let paths = WheelPaths(plan), most = Double(wheel.top.first?.n ?? 1)
                for (i, a) in wheel.books.enumerated() { ctx.fill(paths.rim(a), with: .color(wheel.color(i).opacity(0.5))) }
                ctx.blendMode = .screen
                for (k, p) in wheel.top.enumerated() {
                    ctx.fill(paths.ribbon(wheel.ends[k].0, wheel.ends[k].1), with: .color(wheel.color(p.i, p.j).opacity(0.42 * (0.18 + 0.6 * Double(p.n) / most))))
                }
            }
            .drawingGroup()
        }
    }

    /// The book at the foot, its ribbons, and the books it talks most with.
    private struct Lit: View, Equatable {
        let wheel: Wheel
        let plan: WheelPlan
        let facts: WheelBook
        let pair: Int?
        static func == (a: Self, b: Self) -> Bool { a.plan == b.plan && a.facts.i == b.facts.i && a.pair == b.pair }

        var body: some View {
            Canvas { ctx, _ in
                let paths = WheelPaths(plan), most = Double(wheel.top.first?.n ?? 1), i = facts.i
                let partners = pair.map { [WheelPartner(j: $0, n: wheel.total(i, $0))] } ?? facts.partners
                for j in [i] + partners.map(\.j) { ctx.fill(paths.rim(wheel.books[j]), with: .color(wheel.color(j))) }
                var on = ctx
                on.blendMode = .screen
                for k in pair.map({ [wheel.ribbon(i, $0)].compactMap { $0 } }) ?? wheel.byBook[i] {
                    let p = wheel.top[k]
                    on.fill(paths.ribbon(wheel.ends[k].0, wheel.ends[k].1), with: .color(wheel.color(p.i, p.j).opacity(pair != nil ? 0.95 : 0.42 + 0.58 * Double(p.n) / most)))
                }
                // On a phone most ribbons are hairlines, so those of the books it talks most with are given a body.
                let first = Double(partners.first?.n ?? 1)
                for p in partners {
                    let much = sqrt(Double(p.n) / first), color = wheel.color(i, p.j)
                    if let k = wheel.ribbon(i, p.j) {
                        ctx.stroke(paths.spine(wheel.ends[k].0, wheel.ends[k].1), with: .color(color.opacity(0.55 + 0.4 * much)), style: StrokeStyle(lineWidth: 0.8 + 4 * much * much, lineCap: .butt))
                    } else {
                        ctx.stroke(paths.thread(wheel.books[i].middle, wheel.books[p.j].middle), with: .color(color.opacity(0.7)), style: StrokeStyle(lineWidth: 0.8 + 0.8 * much, lineCap: .round))
                    }
                }
            }
            .drawingGroup()
        }
    }

    /// The book at the foot in gold, and the names of the books its ribbons reach.
    private struct Names: View {
        let wheel: Wheel
        let plan: WheelPlan
        let facts: WheelBook
        let pair: Int?
        let turn: Double

        var body: some View {
            Canvas { ctx, size in
                let c = plan.center, r = plan.radius + WheelPlan.rim, books = wheel.atlas.books
                var foot = Path()
                foot.addLines([CGPoint(x: c.x, y: c.y + r + 2), CGPoint(x: c.x - 9, y: c.y + r + 15), CGPoint(x: c.x + 9, y: c.y + r + 15)])
                foot.closeSubpath()
                ctx.fill(foot, with: .color(MapColor.lamp))
                let name = ctx.resolve(Text(books[facts.i].name).font(.subheadline.weight(.bold)).foregroundStyle(MapColor.onLamp))
                let n = name.measure(in: size), pill = CGRect(x: c.x - n.width / 2 - 12, y: c.y + r + 14, width: n.width + 24, height: n.height + 8)
                ctx.fill(Path(roundedRect: pill, cornerRadius: pill.height / 2), with: .color(MapColor.lamp))
                ctx.draw(name, at: CGPoint(x: pill.midX, y: pill.midY))

                var taken = [pill.insetBy(dx: -4, dy: -1)]
                for j in pair.map({ [$0] }) ?? facts.partners.map(\.j) {
                    let a = wheel.books[j].middle + turn
                    func text(_ s: String) -> GraphicsContext.ResolvedText { ctx.resolve(Text(s).font(.caption.weight(.medium)).foregroundStyle(MapColor.text)) }
                    // The short name, as the site writes it, where the whole one has no room.
                    let osis = books[j].osis, short = osis.first?.isNumber == true ? "\(osis.prefix(1)) \(osis.dropFirst())" : osis
                    // Close to its book, off the rim and off other names. Where there is no room it is left to the card.
                    placing: for s in books[j].name == short ? [short] : [books[j].name, short] {
                        let t = text(s), m = t.measure(in: size)
                        for far in [5, 12, 19] as [CGFloat] {
                            for aside in [0, 0.06, -0.06, 0.12, -0.12] {
                                let x = cos(a + aside), y = sin(a + aside)
                                let at = CGRect(x: c.x + x * (r + far) - m.width * (0.5 - 0.5 * x), y: c.y + y * (r + far) - m.height * (0.5 - 0.5 * y), width: m.width, height: m.height)
                                let near = hypot(min(max(c.x, at.minX), at.maxX) - c.x, min(max(c.y, at.minY), at.maxY) - c.y)
                                guard near > r + 1, at.minX >= 3, at.maxX <= size.width - 3, !taken.contains(where: { $0.intersects(at) }) else { continue }
                                taken.append(at.insetBy(dx: -3, dy: 0))
                                ctx.draw(t, in: at)
                                break placing
                            }
                        }
                    }
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
    }
}
