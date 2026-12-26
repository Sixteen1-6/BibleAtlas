// When a chapter happened and when its book was written: one quiet line under
// the chapter's title, and the page behind it. The dates are one reference
// work's views, so they are commentary: until the notice has been finished the
// line says only that scholars date the book, and a tap asks for the notice.

import SwiftUI

struct WhenRow: View {
    let place: Place
    @Environment(AppModel.self) private var app
    @State private var open = false
    @State private var asking = false

    var body: some View {
        // The page waits for its lines (PageNotes), so they are at hand here.
        if let when = Eras.kept.flatMap({ ChapterWhen(place, $0, app.atlas) }) {
            let isOpen = Commentary.shared.isOpen
            ChapterLine(line: when.line(open: isOpen), hint: "More about when this chapter happened and was written") {
                if isOpen { open = true } else { asking = true }
            }
            .commentaryNotice(isPresented: $asking) { finished in if finished { open = true } }
            .sheet(isPresented: $open) { WhenPage(when: when) }
        }
    }
}

struct WhenPage: View {
    let when: ChapterWhen
    @Environment(AppModel.self) private var app
    @State private var all = false
    @State private var proof = false
    @State private var asking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(when.era == nil ? "When it was written" : when.dates.isEmpty ? "When it happened" : "When it happened and was written")
                    .font(.title.weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink"))
                    .accessibilityAddTraits(.isHeader)
                Text(app.atlas.title(when.place)).font(.subheadline).foregroundStyle(Color("Muted")).padding(.top, 4)
                Text(ChapterWhen.framing).font(.subheadline).foregroundStyle(Color("Muted")).padding(.top, 12)
                WhenPicture(timeline: when.timeline).padding(.top, 20)
                if !when.happened.isEmpty {
                    // It is the page's own title when there is only this.
                    if when.dates.isEmpty { Color.clear.frame(height: 20) } else { WhenHead("When it happened") }
                    card { WhenLines(lines: when.happened) }
                }
                if !when.dates.isEmpty { written }
                proofs
                foot
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 640, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
        }
        .background(Color("Page"))
        .safeAreaInset(edge: .bottom, spacing: 0) { BackBar() }
        .presentationDragIndicator(.visible)
        .commentaryNotice(isPresented: $asking)
    }

    @ViewBuilder private var written: some View {
        if when.era == nil { Color.clear.frame(height: 20) } else { WhenHead("When it was written") }
        VStack(spacing: 12) {
            ForEach(Array((all ? when.dates[...] : when.dates.prefix(ChapterWhen.few)).enumerated()), id: \.offset) { _, d in
                card { WhenLines(lines: d.lines) }
            }
        }
        if !all, when.folded > 0 {
            Button { all = true } label: {
                Text("Show \(when.folded) more \(when.folded == 1 ? "view" : "views")").frame(maxWidth: .infinity)
            }
            .buttonStyle(BigKey())
            .padding(.top, 12)
            .accessibilityHint("Of when this book was written")
        }
    }

    /// One tap deeper: where every quotation is from, the chart's rows, and why the chapter is in its era.
    private var proofs: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { proof.toggle() } label: {
                HStack {
                    Text("Sources and evidence").font(.body.weight(.medium)).foregroundStyle(Color("LinkBlue"))
                    Spacer()
                    Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted"))
                        .rotationEffect(.degrees(proof ? 180 : 0)).accessibilityHidden(true)
                }
            }
            .buttonStyle(RowStyle())
            .accessibilityValue(proof ? "Open" : "Closed")
            if proof {
                if !when.proofHappened.isEmpty {
                    Heading("When it happened").padding(.top, 8).padding(.bottom, 8)
                    WhenLines(lines: when.proofHappened, small: true)
                }
                if !when.proofWritten.isEmpty {
                    Heading("When it was written").padding(.top, 18).padding(.bottom, 8)
                    WhenLines(lines: when.proofWritten, small: true)
                }
            }
        }
        .padding(.top, 22)
    }

    private var foot: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color("Hairline").frame(height: 1).padding(.vertical, 12)
            Text("Commentary, not God’s Word").font(.footnote).foregroundStyle(Color("Muted"))
            QuietKey("See the notice again") { asking = true }
            Text(ChapterWhen.source).font(.footnote).foregroundStyle(Color("Muted")).padding(.top, 6)
        }
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
    }
}

private struct WhenHead: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.title3.weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink"))
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 26)
            .padding(.bottom, 10)
    }
}

/// The page's lines, each in the look of its kind. Every quotation is the dictionary's own.
private struct WhenLines: View {
    let lines: [WhenLine]
    var small = false

    var body: some View {
        VStack(alignment: .leading, spacing: small ? 6 : 8) {
            ForEach(lines.indices, id: \.self) { i in
                line(lines[i]).padding(.top, i > 0 && starts(i) ? 8 : 0)
            }
        }
    }

    /// Whether a new date begins here, after another one's citation.
    private func starts(_ i: Int) -> Bool {
        guard small, case .cite = lines[i - 1] else { return false }
        return true
    }

    @ViewBuilder private func line(_ l: WhenLine) -> some View {
        switch l {
        case .era(let name, let years):
            (Text(name).font(.headline).foregroundStyle(Color("Ink")) + Text(years.map { " · \($0)" } ?? "").font(.subheadline).foregroundStyle(Color("Muted")))
        case .quote(let q):
            quote("“\(q)”")
        case .other(let who, let label, let preferred):
            VStack(alignment: .leading, spacing: 2) {
                named(who, label)
                if preferred { liked("The dictionary prefers this view.") }
            }
        case .chapters(let s):
            Text(s).font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted"))
        case .view(let who, let label):
            named(who, label)
        case .preferred(let s):
            liked(s)
        case .cite(let lead, let s):
            (Text(lead.map { "\($0) · " } ?? "").foregroundStyle(Color("Ink")) + Text(s).foregroundStyle(Color("Muted"))).font(.footnote)
        case .end(let k, let s, let hedge):
            (Text("\(k)  ").fontWeight(.semibold) + Text(s) + Text(hedge.map { " \($0)" } ?? "").italic())
                .font(.footnote).foregroundStyle(Color("Muted"))
        case .why(let s, let q):
            VStack(alignment: .leading, spacing: 6) {
                Text(s).font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted"))
                if let q { quote(q) }
            }
        case .row(let header, let cells):
            // The chart's row, each cell under its own column's name.
            VStack(alignment: .leading, spacing: 4) {
                ForEach(cells.indices, id: \.self) { i in
                    let name = header.flatMap { $0.indices.contains(i) ? $0[i] : nil }
                    (Text(name.map { "\($0)  " } ?? "").fontWeight(.semibold).foregroundStyle(Color("Muted")) + Text(cells[i]).foregroundStyle(Color("Ink")))
                        .font(.footnote)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).strokeBorder(Color("Hairline")))
        }
    }

    private func quote(_ s: String) -> some View {
        Text(s)
            .font(small ? .subheadline : .body).fontDesign(.serif)
            .lineSpacing(4)
            .foregroundStyle(Color("Ink"))
            .padding(.leading, 12)
            .overlay(alignment: .leading) { Color("Hairline").frame(width: 3) }
    }

    private func named(_ who: String?, _ label: String) -> some View {
        (Text(who.map { "\($0): " } ?? "").foregroundStyle(Color("Muted")) + Text(label).fontWeight(.semibold).foregroundStyle(Color("Ink")))
            .font(small ? .footnote : .subheadline)
    }

    private func liked(_ s: String) -> some View {
        Text(s).font(.footnote.weight(.semibold)).foregroundStyle(Color.accentColor)
    }
}

/// The eras in a row with this chapter's lit, and under them when it was written.
private struct WhenPicture: View {
    let timeline: WhenTimeline
    @ScaledMetric(relativeTo: .caption) private var line: CGFloat = 16

    private static let band: CGFloat = 24, thin: CGFloat = 5, gap: CGFloat = 5, row: CGFloat = 9

    var body: some View {
        let t = timeline
        let below = (t.views.isEmpty ? 0 : Self.thin + Self.gap) + (t.lanes.isEmpty ? 0 : Self.thin + Self.gap)
        let writing = t.written.isEmpty ? 0 : line + 8 + CGFloat(t.written.count) * Self.row
        Canvas { c, size in
            // Room at each side for a mark that stands on the very end.
            let inset: CGFloat = 2, w = size.width - inset * 2
            func words(_ s: String, _ font: Font, _ color: String, at x: CGFloat, y: CGFloat) {
                let text = c.resolve(Text(s).font(font).foregroundStyle(Color(color)))
                let m = text.measure(in: CGSize(width: size.width, height: line * 2))
                c.draw(text, in: CGRect(x: min(max(x - m.width / 2, 0), size.width - m.width), y: y, width: m.width, height: m.height))
            }
            func middle(_ b: WhenTimeline.Bar) -> CGFloat { inset + (b.at + b.width / 2) * w }
            func draw(_ b: WhenTimeline.Bar, _ y: CGFloat, _ h: CGFloat) {
                let (color, strength) = Self.look(b.kind)
                if b.isTick {
                    return c.fill(Path(roundedRect: CGRect(x: middle(b) - 1.5, y: y - 1.5, width: 3, height: h + 3), cornerRadius: 1.5), with: .color(color.opacity(max(strength, 0.6))))
                }
                let r = CGRect(x: inset + b.at * w, y: y, width: b.width * w, height: h), p = Path(roundedRect: r, cornerRadius: min(3, h / 2))
                let ends: [Color] = b.fade == .left ? [color.opacity(0), color] : b.fade == .right ? [color, color.opacity(0)] : [color, color]
                func shade(_ s: Double) -> GraphicsContext.Shading {
                    .linearGradient(Gradient(colors: ends.map { $0.opacity(s) }), startPoint: CGPoint(x: r.minX, y: 0), endPoint: CGPoint(x: r.maxX, y: 0))
                }
                c.fill(p, with: shade(strength))
                if h == Self.band { c.stroke(p, with: shade(1), lineWidth: 1) }
            }

            if let name = t.current, let b = t.bands.last { words(name, .caption.weight(.semibold), "Ink", at: middle(b), y: 0) } else { words("Eras", .caption.weight(.semibold), "Muted", at: 0, y: 0) }
            var y = line + 6
            for b in t.bands { draw(b, y, Self.band) }
            y += Self.band + Self.gap
            for list in [t.views, t.lanes] where !list.isEmpty {
                for b in list { draw(b, y, Self.thin) }
                y += Self.thin + Self.gap
            }
            if let first = t.written.first {
                words("Written: \(t.lead ?? "")", .caption, "Ink", at: middle(first), y: y)
                y += line + 6
                for b in t.written {
                    draw(b, y, Self.thin)
                    y += Self.row
                }
                y += 2
            }
            c.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(Color("Muted")))
            for k in t.ticks {
                c.fill(Path(CGRect(x: inset + k.at * w, y: y, width: 1, height: 4)), with: .color(Color("Muted")))
                words(k.name, .caption2, "Muted", at: inset + k.at * w, y: y + 6)
            }
        }
        .frame(height: line + 6 + Self.band + Self.gap + below + writing + 6 + line)
        // Larger names would run into one another: the dates are in words below.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement()
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(t.spoken)
    }

    private static func look(_ k: WhenTimeline.Kind) -> (Color, Double) {
        switch k {
        case .band(let other): (Color("Muted"), other ? 0.45 : 0.28)
        case .current: (Color.accentColor, 1)
        case .view: (Color("Ink"), 0.75)
        case .lane: (Color("Muted"), 0.4)
        case .written(let first): (Color("Ink"), first ? 0.9 : 0.5)
        }
    }
}
