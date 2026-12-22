// A verse and what it is joined to. Every step inside keeps a way back.

import SwiftUI

enum VerseStep: Hashable {
    case verse(Int)
    case theme(Int)
    case words(Int)
    case word(Int)
}

struct VerseSheet: View {
    let verse: Int
    @Environment(AppModel.self) private var app
    @State private var path: [VerseStep] = []

    var body: some View {
        NavigationStack(path: $path) {
            VersePage(verse: verse, isFirst: true)
                .toolbar { done }
                .navigationDestination(for: VerseStep.self) { step in
                    Group {
                        switch step {
                        case .verse(let v): VersePage(verse: v, isFirst: false)
                        case .theme(let j): ThemePage(theme: j)
                        case .words(let v): OriginalWordsPage(verse: v)
                        case .word(let r): WordPage(root: r)
                        }
                    }
                    .toolbar { done }
                }
        }
        // Another verse in the same sheet starts over.
        .onChange(of: verse) { path = [] }
        .id(verse)
        .presentationDetents([.medium, .large])
        // A drag moves the list; the handle makes the sheet taller.
        .presentationContentInteraction(.scrolls)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color("Surface"))
    }

    /// With the phone on its side there is no handle and nothing outside to tap.
    private var done: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { app.sheet = nil } }
    }
}

private struct VersePage: View {
    let verse: Int
    /// The verse that was tapped on the page, which needs no way to its chapter.
    let isFirst: Bool
    @Environment(AppModel.self) private var app
    @State private var facts: VerseFacts?
    @State private var words: [OriginalWord] = []
    @State private var lines: [PoetryLine] = []
    @State private var all = false
    @State private var atlasOpen = false

    /// How many links show before the rest are asked for, as on the site.
    private static let few = 5
    private var atlas: Atlas { app.atlas }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                let text = atlas.bsb[verse]
                Group {
                    if lines.first?.kind != .title {
                        Text(text.isEmpty ? omittedVerse : text)
                            .scripture(scale: 0.95)
                            .foregroundStyle(Color(text.isEmpty ? "Muted" : "Ink"))
                    } else {
                        // Set apart as on the page, so that a psalm's title does not read as its first words.
                        VerseLines(lines: setLines(text, lines), scale: 0.95)
                    }
                }
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                    .padding(.bottom, 12)
                if !isFirst {
                    Button { app.open(verse: verse) } label: {
                        Label("Read it in \(atlas.title(atlas.place(of: verse)))", systemImage: "book")
                            .font(.body.weight(.medium)).foregroundStyle(Color("LinkBlue"))
                    }
                    .buttonStyle(RowStyle())
                }
                if let facts {
                    if !facts.themes.isEmpty { themes(facts.themes) }
                    if !words.isEmpty { originalWords }
                    if !facts.links.isEmpty { links(facts.links) }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .background(Color("Surface"))
        .safeAreaInset(edge: .bottom, spacing: 0) { actions }
        .navigationTitle(atlas.label(verse))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: verse) {
            async let found = VerseFacts.of(verse, in: atlas)
            let p = atlas.place(of: verse)
            lines = (try? await TextStore.shared.book(atlas.books[p.book].osis))?.chapters[p.chapter - 1][atlas.number(of: verse) - 1].lines ?? []
            words = await OriginalWords.of(verse, in: atlas)
            facts = await found
        }
        .sheet(isPresented: $atlasOpen) { FullAtlas(name: "Notes and maps", address: atlas.address(verse)) }
    }

    private func themes(_ list: [Int]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Heading("Themes")
            Flow(spacing: 8) {
                ForEach(list, id: \.self) { j in
                    NavigationLink(value: VerseStep.theme(j)) {
                        Text(atlas.themes[j].name)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color("Ink"))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(Capsule().fill(Color("AccentSoft")))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.bottom, 10)
    }

    private var originalWords: some View {
        NavigationLink(value: VerseStep.words(verse)) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Original words").font(.body.weight(.medium)).foregroundStyle(Color("Ink"))
                    Text("The \(OriginalWords.language(words, atlas, verse)), word by word").font(.footnote).foregroundStyle(Color("Muted"))
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted"))
            }
            .padding(.vertical, 8)
        }
        .buttonStyle(RowStyle())
        .overlay(alignment: .top) { Color("Hairline").frame(height: 1) }
        .overlay(alignment: .bottom) { Color("Hairline").frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func links(_ list: [Link]) -> some View {
        Heading("Linked passages").padding(.top, 14)
        Text("Chosen by readers of the Bible, strongest first.").font(.footnote).foregroundStyle(Color("Muted")).padding(.top, 2)
        ForEach(all ? list : Array(list.prefix(Self.few))) { l in
            PassageRow(verse: l.verse, span: l.span)
        }
        if !all, list.count > Self.few {
            Button { all = true } label: {
                Text("Show all \(list.count.formatted())").font(.body.weight(.medium)).foregroundStyle(Color("LinkBlue"))
            }
            .buttonStyle(RowStyle())
        }
    }

    private var actions: some View {
        HStack(spacing: 4) {
            SiteKey(name: "Notes and maps") { atlasOpen = true }
            .accessibilityHint("Study notes, places and more on this verse, from everyversemap.com")
            if !atlas.bsb[verse].isEmpty {
                CopyKey(text: atlas.quotation(verse))
                ShareLink(item: atlas.quotation(verse)) {
                    Image(systemName: "square.and.arrow.up").font(.title3).frame(width: 48, height: 48).contentShape(Rectangle())
                }
                .accessibilityLabel("Share")
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .padding(.vertical, 8)
        .background { Color("Surface").ignoresSafeArea() }
        .overlay(alignment: .top) { Color("Hairline").frame(height: 1) }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

private struct CopyKey: View {
    let text: String
    @State private var copied = 0
    @State private var done = false

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            copied += 1
            UIAccessibility.post(notification: .announcement, argument: "Copied")
        } label: {
            Image(systemName: done ? "checkmark" : "doc.on.doc").font(.title3).frame(width: 48, height: 48).contentShape(Rectangle())
        }
        .accessibilityLabel(done ? "Copied" : "Copy")
        .sensoryFeedback(.success, trigger: copied)
        .task(id: copied) {
            guard copied > 0 else { return }
            done = true
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { done = false }
        }
    }
}

struct Heading: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color("Muted"))
            .accessibilityAddTraits(.isHeader)
    }
}

/// A passage with its words; a tap opens it in the sheet.
struct PassageRow: View {
    let verse: Int
    var span = 1
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationLink(value: VerseStep.verse(verse)) {
            VStack(alignment: .leading, spacing: 4) {
                Text(app.atlas.label(verse, span: span)).font(.subheadline.weight(.semibold)).foregroundStyle(Color("LinkBlue"))
                Text(app.atlas.words(verse, span: span))
                    .scripture(scale: 0.85).foregroundStyle(Color("Ink"))
                    // A psalm's title comes before its first verse, and can fill four lines alone.
                    .lineLimit(app.atlas.startsPsalm(verse) ? 8 : 4)
                    .multilineTextAlignment(.leading)
            }
            .padding(.vertical, 10)
        }
        .buttonStyle(RowStyle())
        .accessibilityElement(children: .combine)
    }
}
