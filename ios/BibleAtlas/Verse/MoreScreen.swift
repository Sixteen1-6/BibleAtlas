// What else there is on a tapped verse: its notes, its themes, how deep to go,
// and the website's fuller page. As on the site (VerseExtras.tsx), the
// strongest links in the Bible come first as whole lines, then the rest by group.

import SwiftUI

struct MoreScreen: View {
    let verse: Int
    @Environment(AppModel.self) private var app
    @State private var more: VerseMore?
    /// The level whose notes were asked for on this verse, past the reader's own.
    @State private var unfolded: Depth?
    @State private var site = false

    var body: some View {
        GeometryReader { screen in
            VerseSteps(verse: verse, tab: .more) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        head
                        // All at once: no row moves under a thumb.
                        if let more {
                            notes(more)
                            Spacer(minLength: 24)
                            card(more).frame(maxWidth: .infinity)
                        }
                    }
                    // The card is by the thumb when there is room, and scrolls with the rest when not.
                    .frame(minHeight: screen.size.height, alignment: .top)
                }
                .scrollBounceBehavior(.basedOnSize)
                .background(Color("Page"))
            }
        }
        .sheet(isPresented: $site) { FullAtlas(name: "More on the website", address: app.atlas.address(verse)) }
        .onAppear {
            if more == nil { more = MoreFinder.shared.kept(verse, app.depth) }
            unfolded = app.stays[verse]?.unfolded
        }
        .onChange(of: app.depth) { unfold(nil) }
        // Some notes say more once commentary is open.
        .task(id: MoreFinder.Key(verse, app.depth)) {
            let now = await MoreFinder.shared.find(verse, depth: app.depth, in: app.atlas)
            if !Task.isCancelled { more = now }
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 0) {
            VerseTitle(verse: verse)
            let text = app.atlas.bsb[verse]
            Text(text.isEmpty ? omittedVerse : text)
                .scripture(scale: 0.85)
                .foregroundStyle(Color(text.isEmpty ? "Muted" : "Ink"))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 20)
                .padding(.top, 6)
        }
        .frame(maxWidth: 640, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    // MARK: The notes

    private func notes(_ m: VerseMore) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            if !m.lead.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Heading(NoteGroup.bible.name).padding(.leading, 4)
                    ForEach(m.lead) { r in key(r, lead: true).background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface"))) }
                }
            }
            ForEach(m.groups, id: \.group) { g, rows in
                VStack(alignment: .leading, spacing: 8) {
                    // The rest of the Bible's own follow the first of them, under the same name.
                    if g != .bible { Heading(g.name).padding(.leading, 4) }
                    card(rows)
                }
                .padding(.top, g == .bible ? -12 : 0)
            }
            if !m.themes.isEmpty { ThemeKeys(themes: m.themes).padding(.leading, 4) }
            ForEach(m.deeper.filter { $0.depth <= unfolded ?? .simple }, id: \.depth) { d, rows in
                VStack(alignment: .leading, spacing: 8) {
                    Heading("More at \(d.name)").padding(.leading, 4)
                    card(rows)
                }
            }
            if let next = m.deeper.first(where: { $0.depth > unfolded ?? .simple }) { deeper(next.depth, next.rows.map(\.title)) }
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .frame(maxWidth: 640, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    private func card(_ rows: [NoteRow]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows) { r in
                if r.id != rows.first?.id { Color("Hairline").frame(height: 1).padding(.leading, 16) }
                key(r, lead: false)
            }
        }
        .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
    }

    /// People's words about the Bible wait on their own page, behind the notice.
    private func key(_ r: NoteRow, lead: Bool) -> some View {
        NavigationLink(value: VerseStep.note(r.id, at: r.depth)) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    if let name = r.name { Text(name).font(.footnote).foregroundStyle(Color("Muted")) }
                    Text(r.line)
                        .font(lead ? .body.weight(.semibold) : .body)
                        .foregroundStyle(Color("Ink"))
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 56)
        }
        .buttonStyle(RowStyle(inset: 0))
        .accessibilityElement(children: .combine)
    }

    /// One quiet row for what the next level has on this verse. A tap shows it here, on
    /// this verse only: the level itself changes at its own switch.
    private func deeper(_ d: Depth, _ names: [String]) -> some View {
        Button { unfold(d) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(d.name) has more on this verse").font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
                    Text(VerseMore.list(names)).font(.footnote).foregroundStyle(Color("Muted"))
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.accentColor).accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 52)
        }
        .buttonStyle(RowStyle(inset: 0))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Color("Hairline")) }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows it here, on this verse only")
    }

    private func unfold(_ d: Depth?) {
        unfolded = d
        app.stays[verse, default: .init()].unfolded = d
    }

    // MARK: How deep, and the website

    private func card(_ m: VerseMore) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Heading("How deep to go").padding(.bottom, 8)
            DepthKeys(counts: m.counts)
            // A deeper part of this verse, by name: it opens on this verse, and the level stays.
            let deeper = [VerseTab.words, .writers].filter { !app.shows($0) && m.counts.has($0) }
            if !deeper.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { keys(deeper) }
                    VStack(spacing: 8) { keys(deeper) }
                }
                .padding(.top, 12)
            }
            Button { site = true } label: { Text("More on the website").frame(maxWidth: .infinity) }
                .buttonStyle(BigKey())
                .padding(.top, 8)
                .accessibilityHint("This verse on everyversemap.com")
        }
        .bottomCard()
    }

    private func keys(_ tabs: [VerseTab]) -> some View {
        ForEach(tabs, id: \.self) { t in
            Button { app.go(t) } label: {
                Text(t == .words ? "See its words" : "See its writers").frame(maxWidth: .infinity)
            }
            .buttonStyle(BigKey())
        }
    }
}

/// Simple, Study and Deep side by side, with what the one that is on adds.
private struct DepthKeys: View {
    let counts: VerseCounts
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                ForEach(Depth.allCases, id: \.self) { d in
                    let on = app.depth == d
                    Button { app.depth = d } label: {
                        Text(d.name)
                            .font(.body.weight(on ? .semibold : .medium)).lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(on ? Color.accentColor : Color("Muted"))
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background { if on { Capsule().fill(Color("AccentSoft")) } }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityHint(d.about)
                }
            }
            .padding(3)
            .background(Capsule().fill(Color("SurfaceRaised")))
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            Text(app.depth.about + (app.depth == .deep && counts.writers == 0 ? " None wrote on this verse." : ""))
                .font(.subheadline).foregroundStyle(Color("Muted"))
                .fixedSize(horizontal: false, vertical: true)
        }
        .sensoryFeedback(.selection, trigger: app.depth)
    }
}

/// Simple, Study or Deep, each with what it adds. In Settings.
struct DepthSwitch: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Depth.allCases, id: \.self) { d in
                let on = app.depth == d
                Button { app.depth = d } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(on ? Color.accentColor : Color("Muted"))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(d.name).font(.body.weight(.semibold)).foregroundStyle(Color("Ink"))
                            Text(d.about)
                                .font(.subheadline).foregroundStyle(Color("Muted"))
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 7)
                }
                .buttonStyle(RowStyle())
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: app.depth)
    }
}
