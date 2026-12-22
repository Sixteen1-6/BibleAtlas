// What else there is on a tapped verse: its themes, how deep to go, and the
// website's fuller page.

import SwiftUI

struct MoreScreen: View {
    let verse: Int
    @Environment(AppModel.self) private var app
    @State private var themes: [Int] = []
    /// What there is at every level, whichever is on.
    @State private var all: VerseCounts?
    @State private var site = false

    var body: some View {
        GeometryReader { screen in
            VerseSteps(verse: verse, tab: .more) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        VerseTitle(verse: verse)
                        let text = app.atlas.bsb[verse]
                        Text(text.isEmpty ? omittedVerse : text)
                            .scripture(scale: 0.85)
                            .foregroundStyle(Color(text.isEmpty ? "Muted" : "Ink"))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 20)
                            .padding(.top, 6)
                        if !themes.isEmpty {
                            ThemeKeys(themes: themes)
                                .padding(.horizontal, 20)
                                .padding(.top, 18)
                        }
                        Spacer(minLength: 24)
                        card.frame(maxWidth: .infinity)
                    }
                    // The card is by the thumb when there is room, and scrolls with the rest when not.
                    .frame(minHeight: screen.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                .background(Color("Page"))
            }
        }
        .sheet(isPresented: $site) { FullAtlas(name: "More on the website", address: app.atlas.address(verse)) }
        .task {
            themes = await VerseFacts.of(verse, in: app.atlas).themes
            all = await VerseCounts.of(verse, tabs: VerseItems.order, in: app.atlas)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            Heading("How deep to go").padding(.bottom, 4)
            DepthSwitch(counts: all)
            // A deeper part of this verse, by name: it opens on this verse, and the level stays.
            let deeper = [VerseTab.words, .writers].filter { !app.shows($0) && all?.has($0) == true }
            if !deeper.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { keys(deeper) }
                    VStack(spacing: 8) { keys(deeper) }
                }
                .padding(.top, 10)
            }
            Button { site = true } label: { Text("More on the website").frame(maxWidth: .infinity) }
                .buttonStyle(BigKey())
                .padding(.top, 8)
                .accessibilityHint("Study notes and more on this verse, from everyversemap.com")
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

/// Simple, Study or Deep, each with what it adds. In Settings and on a verse.
struct DepthSwitch: View {
    /// What there is on the verse it is shown with, to say so when a level adds nothing to it.
    var counts: VerseCounts?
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
                            Text(d.about + (isBare(d) ? " None wrote on this verse." : ""))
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

    private func isBare(_ d: Depth) -> Bool { d == .deep && counts?.writers == 0 }
}
