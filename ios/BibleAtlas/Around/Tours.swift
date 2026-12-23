// Guided tours (web/src/data/tours.ts, ui/extras/tours.extra.tsx): a few verses to
// step through in order. A tour shows only Scripture and its title.

import SwiftUI

struct Tour: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    let title: String
    /// Its verses, in order.
    let steps: [Int]
}

/// The tours, read once.
struct Tours: Sendable {
    let all: [Tour]
    /// The tours each verse is a step of.
    let at: [Int: [Tour]]

    init(_ all: [Tour]) {
        self.all = all
        var at: [Int: [Tour]] = [:]
        for t in all { for v in t.steps { at[v, default: []].append(t) } }
        self.at = at
    }

    @MainActor private(set) static var kept: Tours?
    @MainActor private static var made: Task<Tours, Never>?

    @MainActor static func load() async -> Tours {
        if let kept { return kept }
        let t = made ?? Task.detached(priority: .userInitiated) { read() }
        made = t
        kept = await t.value
        return kept!
    }

    /// The file itself, which is very small.
    nonisolated static func read() -> Tours {
        struct File: Decodable { let tours: [Tour] }
        let data = try? Data(contentsOf: Atlas.folder.appendingPathComponent("tours.json"))
        return Tours(data.flatMap { try? JSONDecoder().decode(File.self, from: $0) }?.tours ?? [])
    }

    /// The site's line under a verse.
    func line(_ v: Int) -> String? {
        guard let ts = at[v], let first = ts.first else { return nil }
        return ts.count == 1 ? "On the tour: \(first.title)" : "On \(ts.count) tours: \(first.title) and more"
    }

    /// How a tour's part of the page begins.
    static func count(_ t: Tour, _ i: Int) -> String { "\(t.steps.count) verses. This is step \(i + 1)." }
    static let follow = "Follow it from here"
    static let again = "Start at the beginning"
}

/// A link between two steps of a tour.
struct TourEdge: Hashable, Sendable {
    let from: Int
    /// The passage the link names.
    let to: Int, span: Int
    /// The step within that passage.
    let step: Int
}

extension Atlas {
    /// The links among a tour's verses that readers voted for, as the site's map draws them.
    func edges(among steps: [Int]) -> [TourEdge] {
        var out: [TourEdge] = []
        for v in steps {
            for e in Int(xOff[v])..<Int(xOff[v + 1]) where xVotes[e] > 0 {
                let d = Int(xDst[e]), span = max(1, Int(xSpan[e]))
                for u in steps where u != v && u >= d && u < d + span { out.append(TourEdge(from: v, to: d, span: Int(xSpan[e]), step: u)) }
            }
        }
        return out
    }
}

struct ToursNote: VerseNote {
    let id = "tours", title = "Guided tour", depth = Depth.simple, group = NoteGroup.bible, isCommentary = false
    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? { await Tours.load().line(v) }
    func page(_ v: Int) -> AnyView { AnyView(ToursPage(verse: v)) }
}

/// The tours a verse is on: follow one from here, from its start, or from any step.
private struct ToursPage: View {
    let verse: Int
    @Environment(AppModel.self) private var app
    /// The tours whose stops are shown. With one tour here they always are.
    @Stays("stops") private var open: Set<String> = []

    var body: some View {
        // The line that led here has read them already.
        let all = Tours.kept?.at[verse] ?? []
        NotePage(verse: verse, title: "Guided tour") {
            ForEach(all) { t in tour(t, isOpen: all.count == 1 || open.contains(t.id)) }
        }
    }

    private func tour(_ t: Tour, isOpen: Bool) -> some View {
        let i = t.steps.firstIndex(of: verse) ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(t.title).font(.title3.weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink"))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(Tours.count(t, i)).font(.subheadline).foregroundStyle(Color("Muted"))
            }
            Button { app.follow(t, at: i) } label: { Text(Tours.follow).frame(maxWidth: .infinity) }
                .buttonStyle(BigKey(main: true))
            if i > 0 {
                Button { app.follow(t) } label: { Text(Tours.again).frame(maxWidth: .infinity) }
                    .buttonStyle(BigKey())
            }
            if isOpen {
                TourStops(tour: t, at: i, hint: "Follows the tour from here") { app.follow(t, at: $0) }.padding(.top, 6)
            } else {
                Button { open.insert(t.id) } label: { Text("Show its \(t.steps.count) stops").frame(maxWidth: .infinity) }
                    .buttonStyle(BigKey())
            }
        }
        .padding(.bottom, 10)
    }
}

/// Every stop of a tour, each a key to it, with how its verse begins.
struct TourStops: View {
    let tour: Tour
    let at: Int
    let hint: String
    let go: (Int) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var isLargeType

    var body: some View {
        VStack(spacing: 0) {
            ForEach(tour.steps.indices, id: \.self) { k in
                if k > 0 { Color("Hairline").frame(height: 1).padding(.leading, 52) }
                step(k, isHere: k == at).id(tour.steps[k])
            }
        }
        .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
    }

    private func step(_ k: Int, isHere: Bool) -> some View {
        Button { go(k) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(k + 1)").font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(isHere ? Color.accentColor : Color("Muted"))
                    .frame(minWidth: 24, alignment: .trailing)
                VStack(alignment: .leading, spacing: 2) {
                    let across = isLargeType ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
                    across {
                        Text(app.atlas.label(tour.steps[k])).font(.body.weight(isHere ? .semibold : .medium))
                            .foregroundStyle(isHere ? Color.accentColor : Color("LinkBlue"))
                        if !isLargeType { Spacer(minLength: 0) }
                        if isHere { Text("You are here").font(.footnote).foregroundStyle(Color("Muted")) }
                    }
                    Text(app.atlas.words(tour.steps[k])).font(.subheadline).fontDesign(.serif).foregroundStyle(Color("Muted")).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .buttonStyle(RowStyle(inset: 0))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isHere ? .isSelected : [])
        .accessibilityHint(hint)
    }
}
