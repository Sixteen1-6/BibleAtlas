// The pages behind the wordplay lines: a verse's plays and names, with the walk
// through every one in the Bible, and an alphabet poem.

import SwiftUI

struct WordplayPage: View {
    let verse: Int
    let title: String
    @Environment(AppModel.self) private var app
    @State private var data: WordplayData?
    @State private var failed = false
    @State private var asking = false
    /// The walk's stop that is up, or nil for this verse's own plays.
    @State private var stop: Int?

    var body: some View {
        ScrollViewReader { scroll in
            NotePage(verse: here, title: title, source: data == nil ? nil : WordplayWords.source) {
                if let data {
                    if Commentary.shared.isOpen { notes(data) } else { closed(data) }
                } else {
                    WaitingPiece(failed: failed)
                }
            }
            // A stop on the walk starts at the top of its page.
            .onChange(of: stop) { scroll.scrollTo(here, anchor: .bottom) }
        }
        .commentaryNotice(isPresented: $asking)
        .task {
            data = await WordplayNote.data.get(app.atlas)
            failed = data == nil
        }
    }

    private var here: Int { stop.flatMap { data?.walk[$0] } ?? verse }

    @ViewBuilder private func closed(_ data: WordplayData) -> some View {
        let words = WordplayWords.closed(data.plays[verse] ?? [])
        LeadPiece(words.line)
        Button { asking = true } label: { Text(words.button).frame(maxWidth: .infinity) }.buttonStyle(BigKey(main: true))
    }

    @ViewBuilder private func notes(_ data: WordplayData) -> some View {
        let plays = (stop == nil ? data.plays[verse] : data.stops[here]) ?? []
        // On the walk, the verse itself comes first: the reader has not seen it yet.
        if stop != nil { VersePiece(here).id(here) }
        LeadPiece(WordplayWords.lead(plays, data.said))
        ForEach(plays, id: \.id) { p in
            WordplayCard(play: p, here: here, sounds: data.said, shown: stop != nil)
        }
        let langs = data.said.languages(plays)
        if !langs.isEmpty { DeeperPiece(.study, "See the \(pieceList(langs)) words") }
        walk(data)
        VStack(alignment: .leading, spacing: 0) {
            Text(WordplayWords.foot).font(.footnote).foregroundStyle(Color("Muted"))
            QuietKey("See the notice again") { asking = true }
        }
        .padding(.top, 6)
    }

    private func walk(_ data: WordplayData) -> some View {
        let w = data.around(verse, stop: stop)
        return VStack(spacing: 8) {
            Text("Wordplay walk\(w.number > 0 ? ": \(w.number) of \(data.walk.count)" : "")").font(.footnote).foregroundStyle(Color("Muted"))
            HStack(spacing: 10) {
                key("Previous", w.before, data)
                key("Next", w.after, data)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 14)
        .overlay(alignment: .top) { Color("Hairline").frame(height: 1) }
        .padding(.top, 6)
    }

    private func key(_ name: String, _ to: Int?, _ data: WordplayData) -> some View {
        Button { if let to { stop = to } } label: { Text(name).frame(maxWidth: .infinity) }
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
