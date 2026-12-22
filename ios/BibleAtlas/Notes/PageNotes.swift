// What a page has besides its chapter's words: a quiet mark on the verses that have
// layers of meaning, and under the title when the chapter happened and what kind of
// chapter it is. Read once, away from the main thread, before the first page is
// drawn, so that no line moves afterwards.

import SwiftUI

@MainActor @Observable
final class PageNotes {
    static let shared = PageNotes()
    private(set) var isReady = false
    /// The verses with the site's "Layers" mark.
    @ObservationIgnored private(set) var marks: Set<Int> = []
    /// The chapters that are an alphabet poem, or partly in Aramaic: the note, and its line.
    @ObservationIgnored private(set) var lines: [Place: (note: String, line: String)] = [:]

    func load(_ atlas: Atlas) async {
        guard !isReady else { return }
        async let eras = try? Eras.load()
        async let layers = LayersNote.index()
        async let aramaic = AramaicNote.data.get(atlas)
        async let poems = WordplayNote.poems.get(atlas)
        let (_, l, a, p) = await (eras, layers, aramaic, poems)
        marks = l?.marks ?? []
        lines = (a?.chapters ?? [:]).mapValues { (AramaicNote().id, $0.line) }
        for (place, poem) in p?.poems ?? [:] { lines[place] = (WordplayNote().id, poem.line) }
        isReady = true
    }
}

/// The lines under a chapter's title, two at most.
struct ChapterLines: View {
    let place: Place
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WhenRow(place: place)
            if let l = PageNotes.shared.lines[place] {
                ChapterLine(line: l.line, hint: "More about how this chapter is written") { app.open(chapterNote: l.note, on: place) }
            }
        }
        .padding(.top, -12)
        .padding(.bottom, 8)
    }
}

/// One quiet line about a chapter, which opens its page.
struct ChapterLine: View {
    let line: String, hint: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                // A size smaller sooner than a second line.
                ViewThatFits(in: .horizontal) {
                    Text(line).lineLimit(1)
                    Text(line).font(.caption).lineLimit(1)
                    Text(line).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).accessibilityHidden(true)
            }
            .font(.footnote)
            .foregroundStyle(Color("Muted"))
        }
        .buttonStyle(RowStyle())
        .accessibilityLabel(line)
        .accessibilityHint(hint)
    }
}

/// The page of a note on a whole chapter, over the page.
struct ChapterSheet: View {
    let id: String
    let place: Place
    @Environment(AppModel.self) private var app
    @State private var way: Way

    init(id: String, place: Place, way: Way) {
        self.id = id
        self.place = place
        _way = State(initialValue: way)
    }

    var body: some View {
        let verse = app.atlas.verses(in: place).lowerBound
        StepStack(verse: verse, way: $way) { StepPage(step: .chapter(id, place), verse: verse, way: $way) }
            .onChange(of: way, initial: true) { app.chapterWay = way }
            .presentationDragIndicator(.visible)
    }
}

/// The site's mark on the first verse of a passage with layers of meaning. A tap opens them.
struct LayersMark: View {
    let verse: Int
    @Environment(AppModel.self) private var app

    var body: some View {
        Button { app.open(note: LayersNote().id, on: verse) } label: {
            Text("Layers ›").font(.footnote.weight(.medium)).foregroundStyle(Color("Muted"))
                .frame(minWidth: 44, minHeight: 26, alignment: .leading)
                // Taller to a thumb than to the eye.
                .contentShape(Rectangle().inset(by: -9))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("This verse has layers of meaning")
        .accessibilityHint("Opens them")
    }
}
