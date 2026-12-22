// The page of a verse's layers. Simple opens on one note with the rest a tap
// away, under it; Study shows every one with its Hebrew or Greek words; Deep adds what is
// behind each, the writers it rests on and where to read them.

import SwiftUI

struct LayersPage: View {
    @PageDepth private var depth
    let verse: Int
    @Environment(AppModel.self) private var app
    @State private var index: LayerIndex?
    @State private var passage: LayerPassage?
    @State private var failed = false
    @State private var tries = 0
    /// At Simple: every note was asked for.
    @Stays("all") private var all = false
    /// The line of the verse's plays on words, when they are among its layers.
    @State private var plays: String?

    private struct Need: Equatable { let isOpen: Bool, tries: Int }

    private var shown: [LayerCard] { passage?.shown(all: all, depth) ?? [] }

    var body: some View {
        let isOpen = Commentary.shared.isOpen
        NotePage(verse: verse, title: "Layers of meaning", source: isOpen && depth >= .deep ? passage?.about(shown) : nil) {
            let text = app.atlas.bsb[verse]
            Text(text.isEmpty ? omittedVerse : text).scripture().foregroundStyle(Color(text.isEmpty ? "Muted" : "Ink"))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 6)
            if let index {
                if index.passage(at: verse) != nil {
                    AfterNotice(line: LayerIndex.line, button: LayerIndex.button) { notes }
                } else {
                    ForEach(index.leading(to: verse), id: \.self) { v in
                        NavigationLink(value: VerseStep.layers(v)) { NoteLinkRow(name: LayerIndex.leads(v, app.atlas)) }.buttonStyle(.plain)
                    }
                }
            } else if failed { trouble }
        }
        .opensSources()
        .task(id: Need(isOpen: isOpen, tries: tries)) { await load(isOpen) }
    }

    private func load(_ isOpen: Bool) async {
        if index == nil { index = await LayersNote.index() }
        guard let m = index?.passage(at: verse) else { return failed = index == nil }
        guard isOpen, passage == nil else { return }
        let atlas = app.atlas
        let got = await Task.detached(priority: .userInitiated) { try? LayerShelf.passage(m, atlas) }.value
        guard !Task.isCancelled else { return }
        if await WordplayNote.isInLayers(verse, atlas) { plays = await WordplayNote().line(verse, depth: depth, in: atlas) }
        passage = got
        failed = got == nil
    }

    @ViewBuilder private var notes: some View {
        if let passage {
            if passage.isDraft { Text("Draft").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")) }
            let cards = shown
            ForEach(cards.indices, id: \.self) { LayerView(card: cards[$0]) }
            if cards.count < passage.cards.count {
                Button { all = true } label: { Text("See all \(passage.cards.count) layers").frame(maxWidth: .infinity) }
                    .buttonStyle(BigKey(main: true))
            } else if let plays {
                NavigationLink(value: VerseStep.note(WordplayNote().id, at: .simple)) { NoteLinkRow(name: plays) }.buttonStyle(.plain)
            }
        } else if failed { trouble }
    }

    private var trouble: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("The notes could not be loaded just now.").foregroundStyle(Color("Muted"))
            Button { tries += 1 } label: { Text("Try again").frame(maxWidth: .infinity) }.buttonStyle(BigKey(main: true))
        }
    }
}

private struct LayerView: View {
    @PageDepth private var depth
    let card: LayerCard
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Text(card.kind).font(.headline).foregroundStyle(Color.accentColor))  \(Text(card.strength + (card.isDraft ? " · Draft" : "")).font(.subheadline).foregroundStyle(Color("Muted")))")
                    .accessibilityLabel("\(card.kind), \(card.strength)")
                    .accessibilityAddTraits(.isHeader)
                if let about = card.about { Text(about).font(.footnote).foregroundStyle(Color("Muted")) }
            }
            Text(card.text).scripture(scale: 0.9).foregroundStyle(Color("Ink"))
            let words = depth >= .study ? card.roots : []
            if !card.refs.isEmpty || !words.isEmpty {
                PassageKeys(keys: card.refs, in: card.text) { ForEach(words, id: \.self) { WordKey(root: $0) } }
            }
            if depth >= .deep { deep }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var deep: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let e = card.evidence { Text(e) }
            if !card.credits.isEmpty {
                Heading("Sources").padding(.top, 2)
                ForEach(card.credits.indices, id: \.self) { Text(NoteText.set(card.credits[$0])).lineSpacing(3) }
            }
            if let url = URL(string: card.correction) {
                SwiftUI.Link(destination: url) { Text("Suggest a correction").fontWeight(.medium).foregroundStyle(Color("LinkBlue")).frame(minHeight: 44).contentShape(Rectangle()) }
            }
        }
        .font(.subheadline)
        .foregroundStyle(Color("Muted"))
        .tint(Color("LinkBlue"))
        .padding(.top, 4)
    }
}

/// A Hebrew or Greek word a note rests on. It opens the word everywhere.
private struct WordKey: View {
    let root: Int
    @Environment(AppModel.self) private var app

    var body: some View {
        let l = app.atlas.lemmas
        NavigationLink(value: VerseStep.word(root)) {
            HStack(spacing: 8) {
                Text(l.word[root]).font(.title3).fontDesign(.serif).foregroundStyle(Color("Ink"))
                Text(l.translit[root].isEmpty ? l.gloss[root] : OriginalWords.aloud(l.translit[root])).font(.footnote).foregroundStyle(Color("Muted"))
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(Capsule().fill(Color("SurfaceRaised")))
            .overlay(Capsule().strokeBorder(Color("Hairline")))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows where else this word is used")
    }
}
