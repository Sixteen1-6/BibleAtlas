// What else there is on a tapped verse: its notes, its themes, what the next level
// has, and the website's fuller page. As on the site (VerseExtras.tsx), the
// strongest links in the Bible come first as whole lines, then the rest by group.

import SwiftUI

struct MoreScreen: View {
    let verse: Int
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var isLargeType
    @State private var more: VerseMore?
    /// The level whose notes were asked for on this verse, past the reader's own.
    @State private var unfolded: Depth?
    @State private var site = false
    @State private var levels = false

    var body: some View {
        VerseSteps(verse: verse, tab: .more) {
            VStack(spacing: 0) {
                GeometryReader { room in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            head.fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 18)
                            // All at once: no row moves under a thumb. Its rows are never pressed together.
                            if let more { notes(more).fixedSize(horizontal: false, vertical: true) }
                        }
                        // By the thumb when there is room.
                        .frame(minHeight: room.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .keepsPlace()
                }
                foot
            }
            .background(Color("Page"))
        }
        .sheet(isPresented: $site) { FullAtlas(name: "More on the website", address: app.atlas.address(verse)) }
        .sheet(isPresented: $levels) { DepthSheet() }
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
                // The reader has just come from it: at the largest sizes it would fill the screen.
                .lineLimit(isLargeType ? 2 : nil)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 20)
                .padding(.top, 6)
        }
        .frame(maxWidth: 640, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    // MARK: The notes

    private func notes(_ m: VerseMore) -> some View {
        let steps = m.steps(past: app.depth)
        return VStack(alignment: .leading, spacing: 20) {
            if !m.lead.isEmpty || m.link != nil {
                VStack(alignment: .leading, spacing: 8) {
                    Heading(NoteGroup.bible.name).padding(.leading, 4)
                    ForEach(m.lead) { r in key(r, lead: true).background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface"))) }
                    if let l = m.link { strongest(l) }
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
            if app.depth >= .study, let naves = m.naves { NavesKeys(row: naves, depth: app.depth) }
            ForEach(steps.filter { $0.depth <= unfolded ?? .simple }, id: \.depth) { s in
                VStack(alignment: .leading, spacing: 0) {
                    Button { unfold(steps.last { $0.depth < s.depth }?.depth) } label: {
                        HStack(spacing: 8) {
                            Heading("More at \(s.depth.name)")
                            Image(systemName: "chevron.up").font(.caption.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true)
                        }
                        .padding(.leading, 4)
                    }
                    .buttonStyle(RowStyle(inset: 0))
                    .accessibilityHint("Folds it again")
                    card(s.rows, tab: s.tab, m.counts)
                    if s.depth == .study, let naves = m.naves { NavesKeys(row: naves, depth: s.depth).padding(.top, 12) }
                }
            }
            if let next = steps.first(where: { $0.depth > unfolded ?? .simple }) { deeper(next) }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .frame(maxWidth: 640, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    /// `tab` is the key of the bar that comes with these notes' level: it opens on this verse.
    private func card(_ rows: [NoteRow], tab: VerseTab? = nil, _ counts: VerseCounts? = nil) -> some View {
        VStack(spacing: 0) {
            if let tab {
                Button { app.go(tab) } label: { face(nil, tab == .words ? "Its original words, one by one" : counts?.writers == 1 ? "What a Christian writer wrote" : "What \(counts?.writers ?? 0) Christian writers wrote") }
                    .buttonStyle(RowStyle(inset: 0))
            }
            ForEach(rows) { r in
                if tab != nil || r.id != rows.first?.id { Color("Hairline").frame(height: 1).padding(.leading, 16) }
                key(r, lead: false)
            }
        }
        .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
    }

    /// People's words about the Bible wait on their own page, behind the notice.
    private func key(_ r: NoteRow, lead: Bool) -> some View {
        NavigationLink(value: VerseStep.note(r.id, at: r.depth)) { face(r.name, r.line, lead: lead) }
            .buttonStyle(RowStyle(inset: 0))
            .accessibilityElement(children: .combine)
    }

    private func face(_ name: String?, _ line: String, lead: Bool = false) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if let name { Text(name).font(.footnote).foregroundStyle(Color("Muted")) }
                Text(line)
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

    /// Where no note leads to another passage, the one most linked with the verse, in its own words.
    private func strongest(_ l: Link) -> some View {
        Button { app.open(verse: l.verse) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Its strongest link").font(.footnote).foregroundStyle(Color("Muted"))
                Text(app.atlas.label(l.verse, span: l.span)).font(.headline).foregroundStyle(Color("LinkBlue"))
                Text(VerseLinks.words(l, in: app.atlas)).scripture(scale: 0.85).foregroundStyle(Color("Ink")).lineLimit(isLargeType ? 3 : 6)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .noteCard()
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens it on the page")
    }

    /// One quiet row for what the next level has on this verse, its words and writers with
    /// it. A tap shows it here, on this verse only: the level itself changes at its own switch.
    private func deeper(_ s: VerseMore.Step) -> some View {
        Button { unfold(s.depth) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(s.depth.name) has more on this verse").font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
                    Text(s.names).font(.footnote).foregroundStyle(Color("Muted"))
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

    /// One quiet line that holds still under the list, whatever the list does.
    private var foot: some View {
        HStack(spacing: 8) {
            Button { levels = true } label: {
                HStack(spacing: 6) {
                    Text("Level: \(app.depth.name)")
                    Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).accessibilityHidden(true)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityHint("How deep to go")
            Spacer(minLength: 0)
            Button { site = true } label: { Text("More on the website").frame(minHeight: 44).contentShape(Rectangle()) }
                .accessibilityHint("This verse on everyversemap.com")
        }
        .buttonStyle(.plain)
        .font(.subheadline.weight(.medium))
        .foregroundStyle(Color("Muted"))
        .lineLimit(1).minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 20)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) { Color("Hairline").frame(height: 1) }
    }
}

/// The level's switch, one tap from the list it changes.
private struct DepthSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 400

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("How deep to go").font(.title2.weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink")).accessibilityAddTraits(.isHeader)
                DepthSwitch()
                Button { dismiss() } label: { Text("Done").frame(maxWidth: .infinity) }.buttonStyle(BigKey())
            }
            .frame(maxWidth: 640)
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color("Surface"))
    }
}

/// Simple, Study or Deep, each with what it adds: the one place the level changes. In Settings, and one tap from More.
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
