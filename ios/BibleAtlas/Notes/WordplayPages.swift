// The pages behind the wordplay lines: a verse's plays and names, the walk
// through every one in the Bible, and an alphabet poem.

import SwiftUI

struct WordplayPage: View {
    let verse: Int
    let title: String
    @Environment(AppModel.self) private var app
    @State private var data: WordplayData?
    @State private var failed = false

    var body: some View {
        NotePage(verse: verse, title: title, source: data == nil ? nil : WordplayWords.source) {
            if let data {
                let plays = data.plays[verse] ?? []
                WordplayNotes(plays: plays, here: verse, data: data) {
                    if let stop = data.start(from: verse) {
                        NavigationLink(value: VerseStep.walk(stop)) { NoteLinkRow(name: "Wordplay walk: all \(data.walk.count) places, one by one") }.buttonStyle(.plain)
                    }
                }
            } else {
                WaitingPiece(failed: failed)
            }
        }
        .task {
            data = await WordplayNote.data.get(app.atlas)
            failed = data == nil
        }
    }
}

/// The plays of a verse, once the commentary notice has been finished.
private struct WordplayNotes<More: View>: View {
    let plays: [WordplayData.Play]
    let here: Int
    let data: WordplayData
    /// The verse's own words are over them.
    var isShown = false
    @ViewBuilder let more: More

    var body: some View {
        let closed = WordplayWords.closed(plays), langs = data.said.languages(plays)
        AfterNotice(line: closed.line, button: closed.button) {
            LeadPiece(WordplayWords.lead(plays, data.said))
            ForEach(plays, id: \.id) { WordplayCard(play: $0, here: here, sounds: data.said, shown: isShown) }
            if !langs.isEmpty { DeeperPiece(.study, "See the \(pieceList(langs)) words") }
            more
        }
    }
}

/// The walk through every play on words in the Bible, a verse at a time. Its keys stand
/// still at the foot, so a thumb can tap on.
struct WordplayWalkPage: View {
    @Stays private var stop: Int
    @Environment(AppModel.self) private var app
    @Environment(\.steps) private var steps
    @State private var data: WordplayData?

    init(from: Int) { _stop = Stays(wrappedValue: from, "stop") }

    var body: some View {
        if let data {
            let here = data.walk[stop], to = data.around(here, stop: stop)
            NotePage(verse: here, title: "Wordplay walk", source: WordplayWords.source) {
                HintPiece("\(to.number) of \(data.walk.count)")
                VersePiece(here)
                WordplayNotes(plays: data.stops[here] ?? [], here: here, data: data, isShown: true) { EmptyView() }
            } keys: {
                HStack(spacing: 8) {
                    key("Previous", to.before, data)
                    key("Next", to.after, data)
                }
            }
            // Each stop starts at the top of its page.
            .id(stop)
        } else {
            Color("Page").ignoresSafeArea()
                .toolbar(.hidden, for: .navigationBar)
                .task { data = await WordplayNote.data.get(app.atlas) }
        }
    }

    private func key(_ name: String, _ to: Int?, _ data: WordplayData) -> some View {
        Button {
            guard let to else { return }
            steps.left?.toTop()
            stop = to
        } label: { Text(name).frame(maxWidth: .infinity) }
            .buttonStyle(BigKey())
            .disabled(to == nil)
            .accessibilityHint(to.map { app.atlas.label(data.walk[$0]) } ?? "")
    }
}

/// One play: what kind and how sure, the note, its words, and the verses they are in.
private struct WordplayCard: View {
    @PageDepth private var depth
    let play: WordplayData.Play
    let here: Int
    let sounds: WordplaySounds
    /// The verse being read is on the page already.
    let shown: Bool
    @Environment(AppModel.self) private var app
    /// By verse, the original words there.
    @State private var rows: [Int: [OriginalWord]] = [:]

    var body: some View {
        let study = depth >= .study
        VStack(alignment: .leading, spacing: 12) {
            Flow(spacing: 8) {
                Text(play.kind).font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted"))
                if play.isUnsure { UnsurePiece(play.strength) } else if study { Text(play.strength).font(.footnote).foregroundStyle(Color("Muted")) }
            }
            Text(play.text).font(.body).lineSpacing(4).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true)
            if study, !play.roots.isEmpty {
                Flow(spacing: 8) { ForEach(play.roots, id: \.self, content: word) }
            }
            if depth >= .deep, !play.evidence.isEmpty { HintPiece("Behind this note: \(play.evidence).") }
        }
        .noteCard()
        .task(id: study) {
            guard study else { return }
            var got: [Int: [OriginalWord]] = [:]
            for v in Set(play.roots.map(\.verse)) { got[v] = await pieceWords(v, in: app.atlas) }
            rows = got
        }
        if study { ForEach(play.beside(here).filter { !shown || $0 != here }, id: \.self) { VersePiece($0) } }
    }

    private func word(_ w: WordplayData.Word) -> some View {
        let said = sounds.say(w.root), greek = sounds.isGreek(w.root)
        return NavigationLink(value: VerseStep.word(w.root)) {
            VStack(spacing: 2) {
                Text(lit(w, greek ? "el" : "he")).font(greek ? .title2 : .title).fontDesign(.serif).foregroundStyle(Color("Ink"))
                Text(said).font(.body.italic().weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink"))
                Text(rows[w.verse].flatMap { WordplayWords.english($0, w) } ?? app.atlas.lemmas.gloss[w.root]).font(.footnote).foregroundStyle(Color("Muted"))
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(minWidth: 84, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color("SurfaceRaised")))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color("Hairline")))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens where else it is used")
    }

    /// The word with the letters it shares lit.
    private func lit(_ w: WordplayData.Word, _ language: String) -> AttributedString {
        var out = AttributedString()
        for c in WordplayLetters.of(w, in: play, sounds) {
            var s = spoken(c.text, language)
            if c.isShared { s.foregroundColor = Color.accentColor; s.backgroundColor = Color("AccentSoft") }
            out += s
        }
        return out
    }
}

/// An alphabet poem: its letters from aleph to tav, each with the verse its part starts at.
struct PoemPage: View {
    @PageDepth private var depth
    let chapter: Place
    let title: String
    @Environment(AppModel.self) private var app
    @State private var data: WordplayData?
    @State private var failed = false
    @ScaledMetric(relativeTo: .body) private var least: CGFloat = 78

    var body: some View {
        NotePage(verse: app.atlas.verses(in: chapter).lowerBound, title: title, chapter: chapter, source: data?.poems[chapter] == nil ? nil : WordplayWords.poemSource) {
            if let data, let p = data.poems[chapter] { poem(p, data) } else { WaitingPiece(failed: failed) }
        }
        .task {
            data = await WordplayNote.data.get(app.atlas)
            failed = data?.poems[chapter] == nil
        }
    }

    static func parts(_ p: WordplayData.Poem, _ depth: Depth) -> [WordplayData.Poem.Part] { p.parts.filter { depth >= .study || !$0.isExtra } }

    @ViewBuilder private func poem(_ p: WordplayData.Poem, _ data: WordplayData) -> some View {
        let parts = Self.parts(p, depth)
        LeadPiece(WordplayWords.poemLead)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: least), spacing: 8, alignment: .top)], spacing: 8) {
            ForEach(parts.indices, id: \.self) { letter(parts[$0], data) }
        }
        if let m = WordplayWords.missing(p) { Text(m).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true) }
        HintPiece(WordplayWords.poemHint)
        DeeperPiece(.deep, WordplayWords.deeper(p))
        if depth >= .deep {
            if !p.note.isEmpty { Text(WordplayData.smart(p.note)).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true) }
            VStack(alignment: .leading, spacing: 12) {
                FactPiece(name: "Verses") { Text("\(app.atlas.label(p.from)) to \(app.atlas.label(p.to))") }
                FactPiece(name: "How checked") { Text(WordplayWords.poemChecked).fixedSize(horizontal: false, vertical: true) }
            }
            .foregroundStyle(Color("Ink"))
            .noteCard()
        }
    }

    private func letter(_ x: WordplayData.Poem.Part, _ data: WordplayData) -> some View {
        let name = WordplaySounds.letterNames[x.letter], number = app.atlas.number(of: x.verse)
        return Button { app.open(verse: x.verse) } label: {
            VStack(spacing: 2) {
                Text(data.letters[x.letter]).font(.title).fontDesign(.serif).foregroundStyle(Color("Ink"))
                Text(name).font(.footnote.weight(.semibold)).foregroundStyle(Color("Ink"))
                Text("v. \(number)").font(.footnote).foregroundStyle(Color("Muted"))
                if x.isInOtherCopies { UnsurePiece("other copies") }
                if x.isExtra { UnsurePiece("extra") }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .padding(.vertical, 8).padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color("Surface")))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), verse \(number)\(x.isInOtherCopies ? ", in other copies" : x.isExtra ? ", extra" : "")")
        .accessibilityHint("Opens it on the page")
        .accessibilityAddTraits(.isButton)
    }
}
