// A verse's places on a map of the Bible lands, one at a time, and from Study
// the journey it is a stop on, followed from place to place.

import SwiftUI

struct PlacesScreen: View {
    let verse: Int

    var body: some View { PlacesOfVerse(verse: verse).id(verse) }
}

private struct PlacesOfVerse: View {
    let verse: Int
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var isLargeType
    @State private var data: PlaceAtlas? = PlaceStore.ready
    @State private var failed = false
    /// The place in the card: one of `items`.
    @State private var picked = 0
    @State private var journey: Journey?
    @State private var stop = 0
    /// The map was moved away from the place.
    @State private var moved = false
    /// Counts the presses of the key that goes back to it.
    @State private var homing = 0
    @State private var titleBox = CGRect.zero
    @State private var cardBox = CGRect.zero
    @State private var homeBox = CGRect.zero

    private var atlas: Atlas { app.atlas }

    /// A place to show: named by the verse, or fainter, elsewhere in its chapter.
    private struct Item: Equatable {
        let place: Int
        let name: String
        let verse: Int
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            let here = data?.names.byVerse[verse] ?? []
            let items = here.map { Item(place: $0.place, name: $0.name, verse: verse) } + (data.map { others($0, here) } ?? [])
            ZStack(alignment: .bottom) {
                map(items, count: here.count, room: geo.frame(in: .named("places")), wide: wide)
                if wide {
                    HStack(alignment: .bottom, spacing: 0) {
                        VStack(alignment: .leading, spacing: 0) {
                            title(here.count)
                            Spacer(minLength: 0)
                            home.padding(.bottom, 12)
                        }
                        .padding(.leading, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        card(items, count: here.count, most: max(56, geo.size.height - (isLargeType ? 122 : 165)), wide: true)
                            .frame(width: min(420, geo.size.width * 0.52))
                    }
                } else {
                    VStack(spacing: 0) {
                        title(here.count).padding(.horizontal, 12)
                        Spacer(minLength: 0)
                        home.padding(.trailing, 12).padding(.bottom, 10).frame(maxWidth: .infinity, alignment: .trailing)
                        card(items, count: here.count, most: geo.size.height * (isLargeType ? 0.42 : 0.33), wide: false)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        // A space of its own, so that it is right in the guide's small picture too.
        .coordinateSpace(.named("places"))
        .background(Color("Page").ignoresSafeArea())
        .task {
            guard data == nil else { return }
            data = await PlaceStore.shared.all(atlas)
            failed = data == nil
        }
        // Back from a stop that was read on the page: the journey goes on from there.
        .onChange(of: data != nil, initial: true) {
            guard let data, let stay = app.stays[verse], let id = stay.journey else { return }
            app.stays[verse]?.journey = nil
            guard app.depth >= .study, let j = data.journeys.first(where: { $0.id == id }), j.stops.indices.contains(stay.stop) else { return }
            stop = stay.stop
            journey = j
        }
        // The lit key: out of the journey, or back at the first place.
        .onChange(of: app.again) {
            guard app.tab == .places else { return }
            if journey != nil { leave() } else { picked = 0 }
        }
        // Journeys wait for Study.
        .onChange(of: app.depth) { if app.depth < .study { journey = nil } }
        #if DEBUG
        .task {
            // For looking at a journey without a finger: -placesStop 9
            guard let s = UserDefaults.standard.object(forKey: "placesStop") as? String, let n = Int(s), let all = await PlaceStore.shared.all(atlas), let j = all.journey(at: verse, place: nil) else { return }
            journey = j.journey
            stop = min(n, j.journey.stops.count - 1)
        }
        #endif
    }

    /// The chapter's other places, each at the first verse that names it.
    private func others(_ d: PlaceAtlas, _ here: [Mention]) -> [Item] {
        var seen = Set(here.map(\.place)), out: [Item] = []
        for v in atlas.verses(in: atlas.place(of: verse)) {
            for m in d.names.byVerse[v] ?? [] where seen.insert(m.place).inserted { out.append(Item(place: m.place, name: m.name, verse: v)) }
        }
        return out
    }

    // MARK: The map

    private func map(_ items: [Item], count: Int, room: CGRect, wide: Bool) -> some View {
        GeometryReader { full in
            if let data, cardBox.height > 0, titleBox.height > 0 {
                let o = full.frame(in: .named("places")).origin
                let clear = wide
                    ? CGRect(x: room.minX, y: titleBox.maxY + 4, width: cardBox.minX - room.minX, height: room.maxY - titleBox.maxY - 8)
                    : CGRect(x: room.minX, y: titleBox.maxY + 4, width: room.width, height: cardBox.minY - titleBox.maxY - 8)
                PlaceMap(
                    atlas: data,
                    scene: journey.map { PlaceScene.of($0, at: stop, in: data) } ?? scene(items, count, data),
                    covers: ([titleBox, cardBox] + (moved ? [homeBox] : [])).map { $0.offsetBy(dx: -o.x, dy: -o.y) },
                    clear: clear.offsetBy(dx: -o.x, dy: -o.y),
                    moved: $moved,
                    homing: homing
                ) { place in
                    if let j = journey {
                        // A place the journey comes back to steps through each time.
                        let n = j.stops.count
                        if let k = (1...n).first(where: { j.stops[(stop + $0) % n].place == place }) { go(to: (stop + k) % n) }
                    } else if let i = items.firstIndex(where: { $0.place == place }) {
                        pick(i, items)
                    }
                }
            }
        }
        .ignoresSafeArea()
    }

    private func scene(_ items: [Item], _ count: Int, _ d: PlaceAtlas) -> PlaceScene {
        PlaceScene.of(items.prefix(count).map { Mention(place: $0.place, name: $0.name) }, others: items.dropFirst(count).map { Mention(place: $0.place, name: $0.name) }, picked: picked, in: d)
    }

    /// Back to the place, once the map has been moved away from it.
    @ViewBuilder private var home: some View {
        if moved {
            Button { homing += 1 } label: {
                Image(systemName: "scope")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 50, height: 50)
                    .background(Circle().fill(Color("Surface")).shadow(color: .black.opacity(0.12), radius: 6, y: 3))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to the place")
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("places")) } action: { homeBox = $0 }
        }
    }

    // MARK: The title

    private func title(_ count: Int) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(journey?.title ?? atlas.label(verse))
                    .font(.system(.title2, design: .serif).weight(.bold))
                    .foregroundStyle(Color("Ink"))
                    .lineLimit(2).minimumScaleFactor(0.75)
                Text(journey != nil ? "From \(atlas.label(verse))" : count == 1 ? "The place it names" : "The \(count) places it names")
                    .font(.footnote)
                    .foregroundStyle(Color("Muted"))
                    .opacity(count == 0 ? 0 : 1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if journey != nil {
                Button { leave() } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color("Muted"))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color("SurfaceRaised")))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Leave the journey")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: 560, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface").opacity(0.94)))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("places")) } action: { titleBox = $0 }
        .padding(.top, 4)
    }

    // MARK: The card

    private func card(_ items: [Item], count: Int, most: CGFloat, wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            UpTo(height: most) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let journey, let data {
                            stopText(journey, data)
                        } else if let data, items.indices.contains(picked) {
                            placeText(items, count, data)
                        } else {
                            // While the map loads, and if it cannot: the verse itself.
                            VStack(alignment: .leading, spacing: 6) {
                                words(verse)
                                if data != nil || failed { note(failed ? "The map could not be opened." : "This verse names no place.") }
                            }
                        }
                        // The largest words need the credits' room, so there they scroll together.
                        if isLargeType { credits }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
                .fadesWhenLonger()
            }
            if let journey, data != nil {
                stopKeys(journey)
            } else if let data, items.indices.contains(picked) {
                placeKeys(items, count, data, wide: wide)
            }
            if !isLargeType { credits }
        }
        .bottomCard()
        .onGeometryChange(for: CGRect.self) { p in
            let f = p.frame(in: .named("places"))
            return CGRect(x: f.minX + 12, y: f.minY, width: f.width - 24, height: f.height - 12)
        } action: { cardBox = $0 }
    }

    private var credits: some View {
        var says = Self.credit
        if let journey, let data {
            // Said only where the map has such lines.
            let unsure = journey.stops.contains { s in data.info(s.place).map { $0.spot != nil && !$0.confident } ?? false }
            says = "The lines only join the stops; they are not the road taken.\(unsure ? " Dashed: the location is uncertain." : "") \(Self.credit)"
        }
        return Text(says)
            .font(.caption2)
            .foregroundStyle(Color("Muted"))
            .fixedSize(horizontal: false, vertical: true)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    static let credit = "Places: OpenBible.info, CC BY 4.0. Map: Natural Earth. Coastlines are today’s."

    private func heading(_ name: String, _ count: String, said: String, step: @escaping (Int) -> Void) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) { big(name); Spacer(minLength: 0); small(count) }
            VStack(alignment: .leading, spacing: 2) { big(name); small(count) }
        }
        // The largest sizes are kept for the verse, which is what is read here.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(said)
        .accessibilityAddTraits(.isHeader)
        .accessibilityAdjustableAction { step($0 == .increment ? 1 : -1) }
    }

    private func big(_ s: String) -> some View { Text(s).font(.title3.weight(.bold)).foregroundStyle(Color.accentColor) }
    private func small(_ s: String) -> some View { Text(s).font(.footnote).monospacedDigit().foregroundStyle(Color("Muted")) }

    private func note(_ s: String) -> some View {
        Text(s).font(.subheadline).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func words(_ v: Int) -> some View {
        let text = atlas.bsb[v]
        return Text(text.isEmpty ? omittedVerse : text)
            .scripture(scale: 0.85)
            .foregroundStyle(Color(text.isEmpty ? "Muted" : "Ink"))
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: A place

    /// The verse comes after what the place is, but before it in the largest words, where little shows at once.
    private func placeText(_ items: [Item], _ count: Int, _ d: PlaceAtlas) -> some View {
        let it = items[picked], mine = picked < count
        let tally = mine ? (count > 1 ? "\(picked + 1) of \(count)" : "") : atlas.label(it.verse)
        return VStack(alignment: .leading, spacing: 5) {
            heading(it.name, tally, said: tally) { if count > 1 { turn($0, items, count) } }
            if isLargeType { words(it.verse) }
            if let p = d.info(it.place) { note(p.words(shaped: d.shapes[it.place] != nil)) }
            if mine, app.depth >= .study, let j = d.journey(at: verse, place: it.place) {
                let s = j.journey.stops[j.stop], of = "\(j.stop + 1) of \(j.journey.stops.count)"
                // The stop may be another place than the one in the card, and is then named.
                note(s.place == it.place ? "Stop \(of): \(j.journey.title)." : "The verse is stop \(of), \(s.name): \(j.journey.title).")
            }
            if !isLargeType { words(it.verse).padding(.top, 5) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func placeKeys(_ items: [Item], _ count: Int, _ d: PlaceAtlas, wide: Bool) -> some View {
        let it = items[picked]
        let j = app.depth >= .study && picked < count ? d.journey(at: verse, place: it.place) : nil
        if picked >= count {
            Button { pick(0, items) } label: { Text("Back to \(items[0].name)").frame(maxWidth: .infinity) }.buttonStyle(BigKey(main: true))
        } else if count > 1 {
            HStack(spacing: 8) {
                // On its side the phone has no room for a second row.
                if wide, let j { follow(j, short: true) }
                Button("Back") { turn(-1, items, count) }.buttonStyle(BigKey()).disabled(picked == 0)
                Button { if picked + 1 < count { turn(1, items, count) } else { pick(0, items) } } label: {
                    Text(picked + 1 < count ? "Next: \(items[picked + 1].name)" : "Start again").frame(maxWidth: .infinity)
                }
                .buttonStyle(BigKey(main: true))
            }
        }
        if let j, !(wide && count > 1 && picked < count) { follow(j, short: false).buttonStyle(BigKey(main: count == 1)) }
    }

    @ViewBuilder private func follow(_ j: (journey: Journey, stop: Int), short: Bool) -> some View {
        let key = Button { begin(j.journey, at: j.stop) } label: {
            let face = Label("Follow this journey", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
            if short { face.labelStyle(.iconOnly) } else { face.frame(maxWidth: .infinity) }
        }
        .accessibilityLabel("Follow this journey")
        .accessibilityHint(j.journey.title)
        if short { key.buttonStyle(BigKey()) } else { key }
    }

    /// To the next place or the one before. It never goes round: Back at the first is no way on.
    private func turn(_ by: Int, _ items: [Item], _ count: Int) {
        let to = min(picked, count - 1) + by
        if (0..<count).contains(to) { pick(to, items) }
    }

    private func pick(_ i: Int, _ items: [Item]) {
        picked = i
        AccessibilityNotification.Announcement(items[i].name).post()
    }

    // MARK: A journey

    private func stopText(_ j: Journey, _ d: PlaceAtlas) -> some View {
        let s = j.stops[stop]
        return VStack(alignment: .leading, spacing: 5) {
            heading(s.name, "Stop \(stop + 1) of \(j.stops.count)", said: "Stop \(stop + 1) of \(j.stops.count)") { by in
                if j.stops.indices.contains(stop + by) { go(to: stop + by) }
            }
            if isLargeType { words(s.verse) }
            if let doubt = d.info(s.place)?.stopDoubt { note(doubt) }
            if !isLargeType { words(s.verse).padding(.top, 5) }
            Button {
                app.stays[verse, default: .init()].journey = j.id
                app.stays[verse]?.stop = stop
                app.open(verse: s.verse)
            } label: {
                Label("Read \(atlas.label(s.verse)) on the page", systemImage: "book")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(minHeight: 44)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.bottom, -10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stopKeys(_ j: Journey) -> some View {
        let next = j.stops.indices.contains(stop + 1) ? j.stops[stop + 1] : nil
        return HStack(spacing: 8) {
            Button("Back") { go(to: stop - 1) }.buttonStyle(BigKey()).disabled(stop == 0)
            Button { go(to: next == nil ? 0 : stop + 1) } label: {
                Text(next.map { "Next: \($0.name)" } ?? "Start again").frame(maxWidth: .infinity)
            }
            .buttonStyle(BigKey(main: true))
        }
    }

    private func begin(_ j: Journey, at i: Int) {
        stop = i
        journey = j
        AccessibilityNotification.Announcement("\(j.title), stop \(i + 1) of \(j.stops.count)").post()
    }

    private func leave() { journey = nil }

    private func go(to i: Int) {
        guard let j = journey, j.stops.indices.contains(i) else { return }
        stop = i
        AccessibilityNotification.Announcement("\(j.stops[i].name), stop \(i + 1) of \(j.stops.count)").post()
    }
}

/// As tall as what is in it, up to a limit: then it scrolls.
private struct UpTo: Layout {
    let height: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let s = subviews.first else { return .zero }
        let ideal = s.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? ideal.width, height: min(ideal.height, height, proposal.height ?? .infinity))
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: b.origin, proposal: ProposedViewSize(b.size))
    }
}
