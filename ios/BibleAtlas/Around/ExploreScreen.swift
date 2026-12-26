// Explore: the tours, the most connected verses, the wheel and the first look
// around, in one short list by the thumb. The list and the wheel are the site's
// Study (web/src/App.tsx, TABS), so at Simple one row holds them and opens in place.

import SwiftUI

enum ExploreStep: Hashable { case hubs, daily }

struct ExploreScreen: View {
    @Environment(AppModel.self) private var app
    @State private var tours = Tours.kept?.all ?? []

    var body: some View {
        @Bindable var around = app.around
        NavigationStack(path: $around.path) {
            AroundPage(back: "Done") { app.sheet = nil } content: {
                WordTitle("Explore")
                if !tours.isEmpty {
                    Heading("Guided tours").padding(.leading, 4).padding(.top, 4)
                    card(tours) { t in
                        let left = app.around.stopped(t)
                        row(t.title, left.map { "You stopped at \($0 + 1) of \(t.steps.count), \(app.atlas.label(t.steps[$0]))" } ?? "\(t.steps.count) verses, from \(app.atlas.label(t.steps[0])) to \(app.atlas.label(t.steps.last!))") { app.follow(t, at: left ?? 0) }
                    }
                }
                Heading("The whole Bible").padding(.leading, 4).padding(.top, 8)
                if app.depth >= .study || app.around.unfolded {
                    card(["hubs", "wheel"].map(Named.init)) { x in
                        if x.id == "hubs" {
                            row("Most connected verses", "The verses the rest of the Bible leans on most") {
                                app.around.path.append(.hubs)
                            }
                        } else {
                            row("The Bible as a wheel", "Which books speak to each other most") { app.openWheel() }
                        }
                    }
                } else {
                    deeper
                }
                Heading("This app").padding(.leading, 4).padding(.top, 8)
                card(["guide", "daily"].map(Named.init)) { x in
                    if x.id == "guide" {
                        row("Show me around", "A short look at what the app can do") { app.openGuide() }
                    } else {
                        row("Verse of the day", "On your Home Screen or Lock Screen") { app.around.path.append(.daily) }
                    }
                }
            }
            .navigationDestination(for: ExploreStep.self) { if $0 == .hubs { HubsPage() } else { DailyPage() } }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color("Page"))
        .task { tours = await Tours.load().all }
        .onDisappear { if app.around.home != .hubs { (app.around.path, app.around.unfolded) = ([], false) } }
    }

    private struct Named: Identifiable { let id: String }

    private func card<T: Identifiable>(_ all: [T], @ViewBuilder _ row: @escaping (T) -> some View) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(all.enumerated()), id: \.element.id) { i, x in
                if i > 0 { Color("Hairline").frame(height: 1).padding(.leading, 16) }
                row(x)
            }
        }
        .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
    }

    private func row(_ name: String, _ about: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.body.weight(.medium)).foregroundStyle(Color("Ink"))
                    Text(about).font(.footnote).foregroundStyle(Color("Muted"))
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .frame(minHeight: 56)
        }
        .buttonStyle(RowStyle(inset: 0))
        .accessibilityElement(children: .combine)
    }

    /// Opens the two here, and leaves the level as it is: that changes only at its own switch.
    private var deeper: some View {
        Button {
            app.around.unfolded = true
            AccessibilityNotification.Announcement("Two more are shown").post()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Study has two more").font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
                    Text("The most connected verses, and the Bible as a wheel").font(.footnote).foregroundStyle(Color("Muted"))
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.accentColor).accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .frame(minHeight: 56)
        }
        .buttonStyle(RowStyle(inset: 0))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Color("Hairline")) }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows them here")
    }
}

// MARK: The most connected verses

struct Hub: Sendable, Identifiable, Equatable {
    let verse: Int
    let links: Int
    var id: Int { verse }
}

/// The site's list (web/src/ui/Explore.tsx, Hubs), worked out once.
struct Hubs: Sendable {
    static let count = 50, first = 10
    static let why = "A verse ranks high when strongly linked verses point to it, the same idea search engines use for pages."
    let list: [Hub]
    /// Where the ranking is from, in the site's words.
    let source: String

    init(_ atlas: Atlas) {
        let top = (0..<atlas.n).sorted { (atlas.rank[$1], $0) < (atlas.rank[$0], $1) }.prefix(Self.count)
        list = top.map { Hub(verse: $0, links: atlas.links(of: $0).count) }
        struct Rank: Decodable { struct Numbers: Decodable { let damping: Double, iterations: Int }; let pagerank: Numbers }
        let r = (try? Data(contentsOf: Atlas.folder.appendingPathComponent("meta.json"))).flatMap { try? JSONDecoder().decode(Rank.self, from: $0) }?.pagerank
        let how = r.map { " (damping \($0.damping.formatted(.number.precision(.fractionLength(0...2)))), \($0.iterations) iterations)" } ?? ""
        source = "PageRank\(how) computed at build time in Rust over positively voted links, weighted by votes."
    }

    @MainActor private(set) static var kept: Hubs?
    @MainActor static func of(_ atlas: Atlas) async -> Hubs {
        if let kept { return kept }
        let h = await Task.detached(priority: .userInitiated) { Hubs(atlas) }.value
        kept = h
        return h
    }
}

private struct HubsPage: View {
    @Environment(AppModel.self) private var app
    @State private var hubs = Hubs.kept

    var body: some View {
        ScrollViewReader { proxy in
            AroundPage(back: "Back") { if !app.around.path.isEmpty { app.around.path.removeLast() } } content: {
                WordTitle("Most connected verses")
                Text(Hubs.why).font(.subheadline).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true)
                if let hubs {
                    ForEach(app.around.everyHub ? hubs.list : Array(hubs.list.prefix(Hubs.first))) { h in
                        let i = hubs.list.firstIndex(of: h)! + 1
                        AroundPassage(verse: h.verse, number: i, note: "\(h.links.formatted()) links", home: .hubs)
                            .id(h.verse)
                    }
                    if !app.around.everyHub {
                        Button { app.around.everyHub = true } label: { Text("Show all \(hubs.list.count)").frame(maxWidth: .infinity) }
                            .buttonStyle(BigKey())
                    }
                    Text("Links: OpenBible.info cross-references (CC BY 4.0). \(hubs.source)")
                        .font(.footnote).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                }
            }
            .task {
                if hubs == nil { hubs = await Hubs.of(app.atlas) }
                // Back from a verse of the list: at that verse.
                guard let v = app.around.hub else { return }
                app.around.hub = nil
                for wait in [0, 60, 200] {
                    try? await Task.sleep(for: .milliseconds(wait))
                    proxy.scrollTo(v, anchor: .center)
                }
            }
        }
    }
}
