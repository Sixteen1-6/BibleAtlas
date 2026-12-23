// The Bible as a wheel, for a thumb: it turns, the book that comes to the foot is
// lit with its ribbons, and the card says which books it talks most with. A key
// steps to the next book, since the shortest are too small to stop at by hand.

import SwiftUI

/// The pages over the wheel: a book, or what two books say to each other.
enum WheelStep: Hashable {
    case book(Int)
    case pair(Int, Int)
    case colors
}

struct WheelScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.verticalSizeClass) private var tall
    @State private var whole = Wheel.kept
    @State private var turn = 0.0
    /// Where the thumb came down, where it is, and whether it has turned the wheel.
    @State private var down: CGPoint?
    @State private var last = CGPoint.zero
    @State private var moved = false

    private var around: Around { app.around }
    private var book: Int { around.book ?? app.place.book }

    var body: some View {
        GeometryReader { g in
            if tall == .compact {
                HStack(spacing: 0) {
                    wheel
                    VStack(alignment: .leading, spacing: 8) {
                        header.padding(.horizontal, 20).padding(.top, 10)
                        Spacer(minLength: 0)
                        card
                    }
                    .frame(width: min(g.size.width * 0.52, 440))
                }
            } else {
                VStack(spacing: 0) {
                    header.padding(.horizontal, 20).padding(.top, 8)
                    wheel
                    card
                }
            }
        }
        .background { WheelSky().ignoresSafeArea() }
        .sensoryFeedback(.selection, trigger: book)
        .sheet(isPresented: Binding(get: { !around.pages.isEmpty }, set: { if !$0, around.screen == .wheel { around.pages = [] } })) {
            if let whole { WheelPages(whole: whole, go: go) }
        }
        .task {
            if whole == nil { whole = await Wheel.of(app.atlas) }
            if let whole { turn = WheelPlan.turn(to: whole.wheel.books[book].middle, from: turn) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { around.screen = nil }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("The Bible as a wheel")
                .font(.system(.title2, design: .serif, weight: .bold))
                .foregroundStyle(MapColor.text)
                .lineLimit(2).minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Text("Turn it with your thumb. The wider a ribbon, the more two books share.").font(.subheadline).foregroundStyle(MapColor.quiet)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var wheel: some View {
        GeometryReader { g in
            let plan = WheelPlan(size: g.size)
            ZStack {
                if let whole {
                    WheelPicture(wheel: whole.wheel, facts: whole.books[book], pair: pair, plan: plan, turn: turn).transition(.opacity)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .contentShape(Rectangle())
            .gesture(thumb(plan))
            .accessibilityElement()
            .accessibilityLabel("The 66 books in a circle")
            .accessibilityValue(spoken)
            .accessibilityHint("Swipe up or down for the next book")
            .accessibilityAdjustableAction { way in
                switch way {
                case .increment: go(book + 1)
                case .decrement: go(book - 1)
                @unknown default: break
                }
            }
            .overlay(alignment: .topTrailing) { colors }
        }
    }

    /// The other book of the pair that is open.
    private var pair: Int? {
        guard case .pair(let i, let j) = around.pages.last else { return nil }
        return i == book ? j : i
    }

    private var spoken: String {
        guard let whole else { return "" }
        let names = whole.books[book].partners.prefix(3).map { "\(app.atlas.books[$0.j].name), \($0.n.formatted()) links" }
        return "\(app.atlas.books[book].name). Talks most with \(names.joined(separator: "; "))"
    }

    private var colors: some View {
        Button { around.pages = [.colors] } label: {
            Text("Colors")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(MapColor.text)
                .padding(.horizontal, 14)
                .frame(minHeight: 34)
                .background(Capsule().fill(MapColor.horizon.opacity(0.9)))
                .overlay(Capsule().strokeBorder(MapColor.quiet.opacity(0.35)))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityLabel("What the colors mean")
        .padding(.trailing, 14)
    }

    @ViewBuilder private var card: some View {
        let b = app.atlas.books[book], f = whole?.books[book]
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle().fill(MapColor.genre[b.genre] ?? Color("Muted")).frame(width: 10, height: 10).accessibilityHidden(true)
                Text(b.name).font(.headline).foregroundStyle(Color("Ink")).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Text(f.map { "\($0.verses.formatted()) verses" } ?? " ").font(.footnote).foregroundStyle(Color("Muted")).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            Text("Talks most with").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).padding(.top, 10)
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { k in partner(f.flatMap { $0.partners.indices.contains(k) ? $0.partners[k] : nil }) }
            }
            .padding(.top, 6)
            HStack(spacing: 8) {
                step("chevron.left", -1)
                Button { around.pages = [.book(book)] } label: { KeyText("More on \(b.name)", or: "More").frame(maxWidth: .infinity) }
                    .accessibilityLabel("More on \(b.name)")
                    .buttonStyle(BigKey(main: true))
                    .disabled(f == nil)
                step("chevron.right", 1)
            }
            .padding(.top, 12)
            Button { around.screen = nil } label: { Text("Done").frame(maxWidth: .infinity) }
                .buttonStyle(BigKey())
                .padding(.top, 8)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .bottomCard()
    }

    private func partner(_ p: WheelPartner?) -> some View {
        Button { if let p { around.pages = [.pair(min(book, p.j), max(book, p.j))] } } label: {
            VStack(spacing: 1) {
                Text(p.map { app.atlas.books[$0.j].name } ?? " ").font(.subheadline.weight(.semibold)).foregroundStyle(Color("Ink"))
                Text(p.map { "\($0.n.formatted()) links" } ?? " ").font(.caption).monospacedDigit().foregroundStyle(Color("Muted"))
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color("SurfaceRaised")))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .disabled(p == nil)
        .accessibilityHint("Shows the verses that join them")
    }

    private func step(_ icon: String, _ by: Int) -> some View {
        let count = app.atlas.books.count
        return Button { go(book + by) } label: { Image(systemName: icon) }
            .buttonStyle(BigKey())
            .buttonRepeatBehavior(.enabled)
            .accessibilityLabel("\(by < 0 ? "Previous" : "Next") book, \(app.atlas.books[(book + by + count) % count].name)")
    }

    // MARK: Turning it

    /// Bring a book to the foot.
    private func go(_ i: Int) {
        let count = app.atlas.books.count, i = (i + count) % count
        around.book = i
        guard let whole else { return }
        withAnimation(still ? nil : .snappy(duration: 0.35)) { turn = WheelPlan.turn(to: whole.wheel.books[i].middle, from: turn) }
    }

    private func thumb(_ plan: WheelPlan) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { d in
                if down != d.startLocation {
                    down = d.startLocation
                    last = d.startLocation
                    moved = false
                }
                guard let whole else { return }
                if !moved, hypot(d.translation.width, d.translation.height) < 8 { return }
                moved = true
                turn += plan.turned(from: last, to: d.location)
                last = d.location
                let i = whole.wheel.book(at: .pi / 2 - turn)
                if i != book { around.book = i }
            }
            .onEnded { d in
                down = nil
                guard let whole else { return }
                if moved {
                    // A flick goes on a little, and comes to rest with a book at the foot.
                    let on = min(max(plan.turned(from: d.location, to: d.predictedEndLocation), -2.2), 2.2)
                    go(whole.wheel.book(at: .pi / 2 - turn - on))
                    return
                }
                let far = hypot(d.location.x - plan.center.x, d.location.y - plan.center.y)
                if far > plan.radius - 4, far < plan.radius + WheelPlan.rim + 50 {
                    go(whole.wheel.book(at: atan2(d.location.y - plan.center.y, d.location.x - plan.center.x) - turn))
                } else if let j = whole.wheel.partner(of: whole.books[book], at: d.location, plan, turn: turn) {
                    around.pages = [.pair(min(book, j), max(book, j))]
                }
            }
    }
}

/// The site's night sky behind the wheel.
private struct WheelSky: View {
    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height * 0.34)
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(Gradient(colors: [MapColor.horizon, MapColor.top]), center: c, startRadius: 0, endRadius: max(size.width, size.height) * 0.62))
        }
        .accessibilityHidden(true)
    }
}

// MARK: The pages over it

/// The pages over the wheel, each kept as it was left while a deeper one is open.
/// The foot leads to the page before, or to the wheel.
private struct WheelPages: View {
    let whole: Wheel.Whole
    let go: (Int) -> Void
    @Environment(AppModel.self) private var app
    /// Kept, so that the page does not go blank while the sheet slides away.
    @State private var first: WheelStep?

    var body: some View {
        NavigationStack(path: Binding(get: { Array(app.around.pages.dropFirst()) }, set: { app.around.pages = app.around.pages.prefix(1) + $0 })) {
            Group { if let root = app.around.pages.first ?? first { page(root, isFirst: true) } }
                .navigationDestination(for: WheelStep.self) { page($0, isFirst: false) }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color("Page"))
        .onAppear { first = app.around.pages.first }
    }

    @ViewBuilder private func page(_ p: WheelStep, isFirst: Bool) -> some View {
        let back = isFirst ? "Back to the wheel" : "Back"
        switch p {
        case .book(let i): BookPage(whole: whole, book: i, go: go, back: back, goBack: pop)
        case .pair(let i, let j): PairPage(wheel: whole.wheel, i: i, j: j, go: go, back: back, goBack: pop)
        case .colors: ColorsPage(back: back, goBack: pop)
        }
    }

    private func pop() { if !app.around.pages.isEmpty { app.around.pages.removeLast() } }
}

private struct BookPage: View {
    let whole: Wheel.Whole
    let book: Int
    let go: (Int) -> Void
    let back: String
    let goBack: () -> Void
    @Environment(AppModel.self) private var app
    @State private var all = false

    var body: some View {
        let f = whole.books[book], b = app.atlas.books[book]
        AroundPage(back: back, goBack: goBack) {
            VStack(alignment: .leading, spacing: 4) {
                WordTitle(b.name)
                Text(whole.wheel.about(f)).font(.subheadline).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true)
            }
            Heading("Most connected verses").padding(.leading, 4).padding(.top, 4)
            ForEach(all ? f.top : Array(f.top.prefix(3)), id: \.self) { AroundPassage(verse: $0, home: .wheel) }
            if !all, f.top.count > 3 {
                Button { all = true } label: { Text("Show \(f.top.count - 3) more").frame(maxWidth: .infinity) }.buttonStyle(BigKey())
            }
            Heading("Talks most with").padding(.leading, 4).padding(.top, 10)
            VStack(spacing: 0) {
                ForEach(f.partners, id: \.j) { p in
                    if p != f.partners.first { Color("Hairline").frame(height: 1).padding(.leading, 16) }
                    partner(p)
                }
            }
            .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
            Text(whole.wheel.reach(f)).font(.subheadline).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true)
            Button {
                app.around.pages = []
                app.around.screen = nil
                app.open(Place(book: book, chapter: 1))
            } label: { Text("Open \(b.name)").frame(maxWidth: .infinity) }
                .buttonStyle(BigKey())
            HowChosen(text: whole.wheel.howBook)
            Text(Wheel.sourceBook).font(.footnote).foregroundStyle(Color("Muted"))
        }
    }

    private func partner(_ p: WheelPartner) -> some View {
        Button { app.around.pages.append(.pair(min(book, p.j), max(book, p.j))) } label: {
            HStack(spacing: 10) {
                Circle().fill(MapColor.genre[app.atlas.books[p.j].genre] ?? Color("Muted")).frame(width: 10, height: 10)
                Text(app.atlas.books[p.j].name).font(.body).foregroundStyle(Color("Ink"))
                Spacer(minLength: 0)
                Text("\(p.n.formatted()) links").font(.subheadline).monospacedDigit().foregroundStyle(Color("Muted"))
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted"))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 50)
        }
        .buttonStyle(RowStyle(inset: 0))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows the verses that join them")
    }
}

private struct PairPage: View {
    let wheel: Wheel
    let i: Int, j: Int
    let go: (Int) -> Void
    let back: String
    let goBack: () -> Void
    @Environment(AppModel.self) private var app
    @State private var found: WheelPassages?
    @State private var all = false

    var body: some View {
        AroundPage(back: back, goBack: goBack) {
            VStack(alignment: .leading, spacing: 4) {
                WordTitle("\(app.atlas.books[i].name) and \(app.atlas.books[j].name)")
                Text(found.map(Wheel.between) ?? " ").font(.subheadline).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true)
            }
            if let p = found {
                Text(p.rows.isEmpty ? Wheel.noVotes : Wheel.strongest).font(.subheadline).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true)
                ForEach(Array((all ? p.rows : Array(p.rows.prefix(3))).enumerated()), id: \.offset) { _, r in
                    VStack(spacing: 0) {
                        AroundPassage(verse: r.a, span: r.aSpan, home: .wheel)
                        Label("\(r.votes.formatted()) votes", systemImage: "link").font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(Color("Muted"))
                            .padding(.vertical, 6)
                        AroundPassage(verse: r.b, span: r.bSpan, home: .wheel)
                    }
                    .padding(.bottom, 14)
                }
                if !all, p.rows.count > 3 {
                    Button { all = true } label: { Text("Show \(p.rows.count - 3) more").frame(maxWidth: .infinity) }.buttonStyle(BigKey())
                }
                HStack(spacing: 8) {
                    about(i)
                    about(j)
                }
                HowChosen(text: wheel.howPair(p))
                Text(Wheel.sourcePair).font(.footnote).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true)
            }
        }
        .task {
            let wheel = wheel, i = i, j = j
            found = await Task.detached(priority: .userInitiated) { wheel.passages(i, j) }.value
        }
    }

    private func about(_ b: Int) -> some View {
        Button {
            go(b)
            app.around.pages.append(.book(b))
        } label: { Text("About \(app.atlas.books[b].name)").frame(maxWidth: .infinity) }
            .buttonStyle(BigKey())
    }
}

/// The site's key to the wheel.
private struct ColorsPage: View {
    let back: String
    let goBack: () -> Void

    var body: some View {
        AroundPage(back: back, goBack: goBack) {
            WordTitle("What the colors mean")
            Text("A ribbon joins two books. Within a Testament it has the color of its earlier book. Between the Testaments it is pale silver.")
                .font(.body).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true)
            Heading("Book colors").padding(.top, 6)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Wheel.genres, id: \.id) { g in
                    HStack(spacing: 14) {
                        Circle().fill(MapColor.genre[g.id] ?? Color("Muted")).frame(width: 14, height: 14)
                        Text(g.name).foregroundStyle(Color("Ink"))
                    }
                    .frame(minHeight: 40)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
