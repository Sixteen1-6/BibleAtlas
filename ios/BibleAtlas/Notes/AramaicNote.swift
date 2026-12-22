// Aramaic and Hebrew: where the New Testament keeps a word in Aramaic or Hebrew, and
// the parts of the Old Testament written in Aramaic. Read as the site reads it
// (web/src/ui/extras/aramaic/model.ts and Panel.tsx); the build writes every line.

import SwiftUI

struct AramaicNote: ChapterNote {
    let id = "aramaic", title = "Aramaic and Hebrew"
    let depth = Depth.simple
    let group = NoteGroup.words

    static let data = PieceData { try AramaicData($0) }
    static let deep = PieceData { _ in try AramaicDeep.read() }

    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? { await Self.data.get(atlas)?.verses[v]?.line }
    func page(_ v: Int) -> AnyView { AnyView(AramaicPage(verse: v, title: title, chapter: nil)) }

    func line(_ p: Place, depth: Depth, in atlas: Atlas) async -> String? { await Self.data.get(atlas)?.chapters[p]?.line }
    func page(_ p: Place) -> AnyView { AnyView(AramaicPage(verse: nil, title: title, chapter: p)) }
}

// MARK: Data

struct AramaicData: Sendable {
    /// A word the New Testament keeps. `verses`, `speaker`, `bsb`, `greek` and `mainReading` go side by side.
    struct Entry: Decodable, Sendable {
        let id: String, verses: [Int]
        let word: String, meaning: String, meaningFrom: String
        let speaker: [String], jesus: Bool
        let kind: String, language: String, certainty: String
        let note: PieceText
        let aramaic: String, lettersCaption: String, lettersNote: String
        let bsb: [String], greek: [String], mainReading: [String?]
        let roots: [Int]
    }

    /// A part of the Old Testament written in Aramaic.
    struct Section: Decodable, Sendable {
        let id: String, from: Int, to: Int
        /// Which words (from 1), when only some of its one verse are Aramaic.
        let words: [Int]
        /// The source itself tags the words Aramaic.
        let tahot: Bool
        let note: PieceText
    }

    struct At: Sendable {
        let line: String
        let entries: [Entry]
        let section: Section?
    }

    struct Root: Sendable { let language: String, certainty: String }

    let verses: [Int: At]
    let chapters: [Place: (line: String, section: Section)]
    let roots: [Int: Root]

    init(_ a: Atlas) throws {
        struct File: Decodable {
            struct Verse: Decodable { let v: Int, line: PieceText, entries: [Int]?, section: Int? }
            struct Chapter: Decodable { let book: Int, chapter: Int, line: PieceText, section: Int }
            struct Row: Decodable {
                let root: Int, language: String, certainty: String
                init(from d: Decoder) throws {
                    var c = try d.unkeyedContainer()
                    root = try c.decode(Int.self)
                    language = try c.decode(String.self)
                    certainty = try c.decode(String.self)
                }
            }
            let format: Int, verses: [Verse], chapters: [Chapter], entries: [Entry], sections: [Section], roots: [Row]
        }
        let f = try Atlas.piece("extras/aramaic.json", File.self)
        guard f.format == 1 else { throw AtlasError("extras/aramaic.json is not a file this app reads") }
        func section(_ i: Int?) -> Section? { i.flatMap { f.sections.indices.contains($0) ? f.sections[$0] : nil } }
        var verses: [Int: At] = [:]
        for r in f.verses where (0..<a.n).contains(r.v) {
            let es = (r.entries ?? []).compactMap { f.entries.indices.contains($0) ? f.entries[$0] : nil }.filter { $0.verses.contains(r.v) }
            let s = section(r.section)
            if !es.isEmpty || s != nil { verses[r.v] = At(line: r.line.plain(a), entries: es, section: s) }
        }
        var chapters: [Place: (line: String, section: Section)] = [:]
        for c in f.chapters {
            let p = Place(book: c.book, chapter: c.chapter)
            if a.isPlace(p), let s = section(c.section) { chapters[p] = (c.line.plain(a), s) }
        }
        self.verses = verses
        self.chapters = chapters
        roots = Dictionary(f.roots.map { ($0.root, Root(language: $0.language, certainty: $0.certainty)) }) { $1 }
    }
}

/// What Deep adds.
struct AramaicDeep: Decodable, Sendable {
    struct Entry: Decodable, Sendable { let deep: PieceText, aramaicNote: PieceText, sources: [String] }
    struct Section: Decodable, Sendable { let deep: PieceText, sources: [String] }
    let format: Int
    let entries: [String: Entry]
    let sections: [String: Section]
    /// Why each root counts as Aramaic or Hebrew.
    let roots: [String: String]

    static func read() throws -> AramaicDeep {
        let f = try Atlas.piece("extras/aramaic/deep.json", AramaicDeep.self)
        guard f.format == 1 else { throw AtlasError("extras/aramaic/deep.json is not a file this app reads") }
        return f
    }
}

// MARK: The site's sentences

enum AramaicWords {
    static let hint = "The Greek letters are what the New Testament has. The square letters are how scholars write the word in its own language, marked where that is only a suggestion."
    static let suggested = "a suggested form"
    static let inGreek = "In the Greek text"
    static let followed = "The spelling the English follows", differ = "manuscripts differ"
    static let runsHint = "Hebrew and Aramaic are written from right to left, in the same letters. Tap a word for its word study."
    static let whyTitle = "Why Aramaic?"
    static let whyBody = "Aramaic is a language close to Hebrew and written in the same letters. It became the shared language of the Babylonian and Persian empires."
    static let toStudy = "See the Aramaic words", toDeep = "See the scholarly detail and sources"

    static func source(section: Bool, deep: Bool) -> String {
        switch (section, deep) {
        case (false, true): "Words checked against the Berean Standard Bible (public domain) and STEPBible’s Greek text, TAGNT (CC BY 4.0); their languages rest on STEPBible’s lexicon TBESG (CC BY 4.0) and the scholarly works cited above."
        case (false, false): "From the Berean Standard Bible (public domain) and STEPBible’s Greek and Hebrew texts (CC BY 4.0)."
        case (true, true): "Hebrew and Aramaic: the Leningrad Codex via STEPBible’s TAHOT, with its lexicon TBESH (CC BY 4.0). English and footnotes: the Berean Standard Bible (public domain)."
        case (true, false): "From the Berean Standard Bible (public domain) and STEPBible’s Hebrew text (CC BY 4.0)."
        }
    }

    /// Who wrote each book that keeps a word, as the line names them.
    private static let writers = ["Matt": "Matthew", "Mark": "Mark", "Luke": "Luke", "John": "John", "Acts": "Luke", "Rom": "Paul", "1Cor": "Paul", "Gal": "Paul", "Heb": "the writer of Hebrews", "Rev": "John"]
    private static let number = ["no", "one", "two", "three", "four", "five"]

    static func count(_ n: Int) -> String { number.indices.contains(n) ? number[n] : "\(n)" }
    static func capital(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    // MARK: A kept word

    static func toLetters(_ es: [AramaicData.Entry]) -> String {
        let one = Set(es.map(\.language)).count == 1 ? es[0].language : nil
        return "See \(one != nil && one != "Aramaic or Hebrew" ? "the \(one!)" : "the original words") and the Greek letters"
    }

    static func lead(_ v: Int, _ es: [AramaicData.Entry], _ a: Atlas) -> String {
        let kept = es.count > 1 ? "\(count(es.count)) \(es.allSatisfy(\.jesus) ? "of Jesus’ words" : "words")" : es[0].what
        return "The New Testament was written in Greek, but here \(writers[a.pieceBook(v)] ?? "the writer") keeps the sound of \(kept)."
    }

    /// Why the Greek, and so why these words stand in Greek letters.
    static func why(_ v: Int, _ es: [AramaicData.Entry], _ a: Atlas) -> (title: String, body: String) {
        let osis = a.pieceBook(v), writer = writers[osis] ?? "the writer"
        let gospel = ["Matt", "Mark", "Luke", "John"].contains(osis)
        let written = gospel ? "\(capital(writer))’s Gospel was written in Greek" : ["Rom", "1Cor", "Gal"].contains(osis) ? "Paul wrote this letter in Greek" : "\(a.books[Int(a.verseBook[v])].name) was written in Greek"
        let world = "the shared language of the eastern Roman world"
        let noun = es.count > 1 ? "\(count(es.count)) words" : es[0].noun
        let plural = es.count > 1 || noun == "words"
        let letters = "So the Greek text, and the Greek in this app, spell \(plural ? "them" : "it") in Greek letters."
        let lang = es.allSatisfy { $0.language == es[0].language } ? es[0].language : nil
        if lang == "Hebrew" {
            return ("Why Hebrew here?", "\(written), \(world). Hebrew is the language of most of the Old Testament, and here \(writer) kept the sound of \(plural ? "Hebrew \(noun)" : "a Hebrew \(noun)"). \(letters)")
        }
        // That Jesus taught in Aramaic fits his words in the Gospels, not a name or a place others use.
        let teaching = gospel && es.contains(where: \.jesus)
        let opener = teaching
            ? "Jesus most likely taught in Aramaic, the language most people in Galilee spoke every day."
            : "In Jesus’ time many Jews in Galilee and Judea spoke Aramaic every day, alongside Hebrew and Greek."
        let record = teaching ? "\(written), \(world), and the oldest record we have of his words is in Greek." : "\(written), \(world)."
        let kept: String
        if lang == nil {
            let each = es.map { "\($0.word) \($0.language == "Aramaic or Hebrew" ? "could be Aramaic or Hebrew" : "is \($0.language)")" }
            kept = "Here \(writer) kept the sound of \(noun): \(each.joined(separator: ", and "))."
        } else if lang == "Aramaic" {
            kept = es.allSatisfy { $0.certainty == "widely agreed" } ? "Here \(writer) kept the sound of the Aramaic \(noun)." : "Here \(writer) kept the sound of the \(noun), which most read as Aramaic."
        } else {
            kept = "Here \(writer) kept the sound of the original \(noun), Aramaic or Hebrew: the two languages are close."
        }
        return ("Why is the rest in Greek?", "\(opener) \(record) \(kept) \(letters)")
    }

    // MARK: A part in Aramaic

    static func lead(_ s: AramaicData.Section, _ a: Atlas) -> String {
        s.words.isEmpty
            ? "Most of the Old Testament is in Hebrew, but \(a.pieceName(s.from, to: s.to)) was written in Aramaic."
            : "Most of the Old Testament is in Hebrew, but \(count(s.words.count)) words of \(a.pieceName(s.from)) are Aramaic."
    }

    static func verses(_ s: AramaicData.Section) -> String {
        let n = s.to - s.from + 1
        return n > 1 ? "\(n) verses" : s.words.isEmpty ? "one verse" : "\(count(s.words.count)) words of one verse"
    }

    static func checked(_ s: AramaicData.Section) -> String {
        s.tahot
            ? "The build checks that STEPBible’s TAHOT tags every word here Aramaic, and the verses on either side Hebrew."
            : "TAHOT tags these words Hebrew. The build checks that the lexicon (TBESH) and the BSB’s own footnote call them Aramaic, and that their roots occur nowhere else."
    }

    struct Run: Sendable {
        let aramaic: Bool
        var words: [OriginalWord]
        var name: String { aramaic ? "Aramaic" : "Hebrew" }
    }

    /// The verse's words in runs of Hebrew and Aramaic.
    static func runs(_ s: AramaicData.Section, _ v: Int, _ words: [OriginalWord]) -> [Run] {
        let marked = v == s.from && !s.tahot ? Set(s.words) : []
        var out: [Run] = []
        for w in words where !w.otherEditionsOnly {
            let aramaic = w.isAramaic || marked.contains(w.id + 1)
            if out.last?.aramaic == aramaic { out[out.count - 1].words.append(w) } else { out.append(Run(aramaic: aramaic, words: [w])) }
        }
        return out
    }
}

extension AramaicData.Entry {
    /// "Talitha koum" is several words; "Abba" is one.
    private var isMany: Bool { word.trimmingCharacters(in: .whitespaces).contains { $0 == "," || $0.isWhitespace } }
    private var isNamed: Bool { ["name", "place", "title"].contains(kind) }

    /// What the writer keeps, in plain words.
    var what: String {
        if jesus, kind != "name", kind != "place" { return isMany ? "Jesus’ words" : "a word Jesus used" }
        return ["saying": "a saying", "prayer": "a prayer", "word": "a word", "name": "a name", "place": "a place name", "title": "a title"][kind] ?? "a word"
    }

    var noun: String { ["name": "name", "place": "place name", "title": "title"][kind] ?? (isMany ? "words" : "word") }
    var verb: String { isNamed ? "used by" : "said by" }

    private func at(_ v: Int) -> Int { verses.firstIndex(of: v) ?? 0 }
    func speaker(at v: Int) -> String { speaker.indices.contains(at(v)) ? speaker[at(v)] : speaker.first ?? "" }
    func greek(at v: Int) -> String { greek[at(v)] }
    /// The main text's own word, where the English follows other manuscripts ("" when it has none).
    func main(at v: Int) -> String? { mainReading[at(v)] }

    var means: String { meaningFrom == "verse" ? "“\(meaning)”" : "Meaning: \(meaning)" }
    /// What the English has, where that is a translation or another spelling.
    func english(at v: Int) -> String? {
        let b = bsb[at(v)]
        return b.lowercased() == word.lowercased() ? nil : "The English here has “\(b)”."
    }
    func said(at v: Int) -> String { "\(language) · \(verb) \(speaker(at: v))" }
    func mainLine(at v: Int) -> String? { main(at: v).flatMap { $0.isEmpty ? nil : "The main Greek text, shown under the verse, reads \($0)." } }
    var isUnsure: Bool { certainty == "scholars differ" }

    /// The other verses it is kept in, each a way there.
    func places(from v: Int, _ a: Atlas) -> [WriterRun] {
        var out: [WriterRun] = []
        for (i, x) in verses.enumerated() {
            if i > 0 { out.append(.words(i == verses.count - 1 ? " and " : ", ")) }
            out.append(x == v ? .words(a.pieceName(x)) : .verses(x, x, a.pieceName(x)))
        }
        return out
    }
}

// MARK: The page

private struct AramaicPage: View {
    @PageDepth private var depth
    let verse: Int?
    let title: String
    let chapter: Place?
    @Environment(AppModel.self) private var app
    @State private var data: AramaicData?
    @State private var deep: AramaicDeep?
    @State private var failed = false

    private var section: AramaicData.Section? { chapter.flatMap { data?.chapters[$0]?.section } ?? verse.flatMap { data?.verses[$0]?.section } }
    /// The verse shown: for a chapter, the first of it that is in Aramaic.
    private var at: Int { verse ?? max(section?.from ?? 0, app.atlas.verses(in: chapter!).lowerBound) }

    var body: some View {
        let isDeep = depth >= .deep
        NotePage(verse: at, title: title, chapter: chapter, source: data == nil ? nil : AramaicWords.source(section: section != nil, deep: isDeep)) {
            if let section {
                AramaicSectionView(s: section, verse: at, deep: isDeep ? deep : nil)
            } else if let v = verse, let es = data?.verses[v]?.entries, !es.isEmpty {
                AramaicEntriesView(es: es, verse: v, data: data!, deep: isDeep ? deep : nil)
            } else {
                WaitingPiece(failed: failed)
            }
        }
        .task {
            data = await AramaicNote.data.get(app.atlas)
            failed = data == nil
        }
        .task(id: depth) {
            guard depth >= .deep else { return }
            deep = await AramaicNote.deep.get(app.atlas)
        }
    }
}

private struct AramaicEntriesView: View {
    @PageDepth private var depth
    let es: [AramaicData.Entry]
    let verse: Int
    let data: AramaicData
    let deep: AramaicDeep?
    @Environment(AppModel.self) private var app

    var body: some View {
        let study = depth >= .study, why = AramaicWords.why(verse, es, app.atlas)
        LeadPiece(AramaicWords.lead(verse, es, app.atlas))
        ForEach(es, id: \.id) { e in
            VStack(alignment: .leading, spacing: 14) {
                word(e)
                if study { letters(e) }
            }
            .noteCard()
        }
        if study { HintPiece(AramaicWords.hint) }
        VersePiece(verse)
        HeadingPiece(why.title)
        Text(why.body).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true)
        DeeperPiece(.study, AramaicWords.toLetters(es))
        if study { DeeperPiece(.deep, AramaicWords.toDeep) }
        if let deep { ForEach(es, id: \.id) { more($0, deep) } }
    }

    private func word(_ e: AramaicData.Entry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(e.word).font(.title.weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink")).accessibilityAddTraits(.isHeader)
            if e.isUnsure { UnsurePiece(e.certainty) }
            Text(e.means).font(.body.italic()).fontDesign(.serif).foregroundStyle(Color("Ink"))
            if let english = e.english(at: verse) { Text(english).font(.subheadline).foregroundStyle(Color("Muted")) }
            Text(e.said(at: verse)).font(.subheadline).foregroundStyle(Color("Muted"))
            RunsPiece(runs: e.note.runs(app.atlas)).foregroundStyle(Color("Ink")).padding(.top, 4)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The word in square letters, and as the Greek text spells it.
    private func letters(_ e: AramaicData.Entry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            script(e.lettersCaption.isEmpty ? e.language : e.lettersCaption, unsure: e.lettersCaption.isEmpty && e.isUnsure ? AramaicWords.suggested : nil, e.aramaic, .largeTitle, "he")
            let main = e.main(at: verse)
            script(main == nil ? AramaicWords.inGreek : AramaicWords.followed, unsure: main == nil ? nil : AramaicWords.differ, e.greek(at: verse), .title, "el")
            if !e.lettersNote.isEmpty { HintPiece(e.lettersNote) }
            if let line = e.mainLine(at: verse) { HintPiece(line) }
        }
    }

    private func script(_ caption: String, unsure: String?, _ letters: String, _ size: Font, _ language: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Flow(spacing: 8) {
                Text(caption).font(.footnote).foregroundStyle(Color("Muted"))
                if let unsure { UnsurePiece(unsure) }
            }
            Text(spoken(letters, language)).font(size).fontDesign(.serif).foregroundStyle(Color("Ink"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color("SurfaceRaised")))
        .accessibilityElement(children: .combine)
    }

    // MARK: Deep

    @ViewBuilder private func more(_ e: AramaicData.Entry, _ deep: AramaicDeep) -> some View {
        let d = deep.entries[e.id]
        HeadingPiece("\(e.word): more detail")
        if let d {
            RunsPiece(runs: d.deep.runs(app.atlas)).foregroundStyle(Color("Ink"))
            if !d.aramaicNote.parts.isEmpty { RunsPiece(runs: d.aramaicNote.runs(app.atlas)).font(.footnote).foregroundStyle(Color("Muted")) }
        }
        VStack(alignment: .leading, spacing: 12) {
            FactPiece(name: "Language") { Text(e.language) }
            FactPiece(name: "How sure") { sure(e.certainty) }
            FactPiece(name: AramaicWords.capital(e.verb)) { Text(e.speaker(at: verse)) }
            FactPiece(name: "Kept in") { RunsPiece(runs: e.places(from: verse, app.atlas)).lineSpacing(6) }
        }
        .foregroundStyle(Color("Ink"))
        .noteCard()
        HeadingPiece("Word study")
        ForEach(e.roots.filter(app.atlas.lemmas.key.indices.contains), id: \.self) { root($0, deep.roots["\($0)"]) }
        if let d, !d.sources.isEmpty { AramaicSources(sources: d.sources) }
    }

    @ViewBuilder private func sure(_ c: String) -> some View {
        if c == "widely agreed" { Text(c) } else { UnsurePiece(c) }
    }

    private func root(_ r: Int, _ why: String?) -> some View {
        let l = app.atlas.lemmas
        return VStack(alignment: .leading, spacing: 8) {
            NavigationLink(value: VerseStep.word(r)) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        (Text(l.word[r]).font(.title3).fontDesign(.serif) + Text(" “\(l.gloss[r])”")).foregroundStyle(Color("Ink"))
                        Text("\(app.atlas.language(ofRoot: r)) · \(l.key[r])").font(.footnote).foregroundStyle(Color("Muted"))
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens where else it is used")
            if let c = data.roots[r]?.certainty { sure(c).font(.footnote).foregroundStyle(Color("Muted")) }
            if let why, !why.isEmpty { HintPiece(why) }
        }
        .noteCard()
    }
}

/// The works a note rests on. One that is on the site's Sources shelf opens its card.
struct AramaicSources: View {
    let sources: [String]
    /// By citation, the card it opens.
    @State private var works: [String: String] = [:]
    @State private var open: Card?

    private struct Card: Identifiable { let id: String }

    var body: some View {
        HeadingPiece("Sources")
        VStack(alignment: .leading, spacing: 0) {
            ForEach(sources.indices, id: \.self) { i in
                if i > 0 { Color("Hairline").frame(height: 1) }
                let words = Text(sources[i]).font(.footnote).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                if let work = works[sources[i]] {
                    Button { open = Card(id: work) } label: {
                        HStack(spacing: 10) {
                            words.foregroundStyle(Color("LinkBlue"))
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true)
                        }
                        .padding(.vertical, 12).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("About this source")
                } else {
                    words.foregroundStyle(Color("Muted")).padding(.vertical, 12)
                }
            }
        }
        .padding(.vertical, -10)
        .noteCard()
        .task {
            let all = sources
            works = await Task.detached(priority: .userInitiated) { all.reduce(into: [:]) { $0[$1] = ShelfWorks.id(for: $1) } }.value
        }
        .sheet(item: $open) { WriterBookPage(shelf: $0.id, title: "About this source") }
    }
}

private struct AramaicSectionView: View {
    @PageDepth private var depth
    let s: AramaicData.Section
    let verse: Int
    let deep: AramaicDeep?
    @Environment(AppModel.self) private var app
    @State private var words: [OriginalWord] = []

    var body: some View {
        let a = app.atlas, study = depth >= .study
        LeadPiece(AramaicWords.lead(s, a))
        RunsPiece(runs: s.note.runs(a)).foregroundStyle(Color("Ink"))
        if study {
            HeadingPiece("\(a.pieceName(verse)) in the original")
            ForEach(Array(AramaicWords.runs(s, verse, words).enumerated()), id: \.offset) { run($0.element) }
            HintPiece(AramaicWords.runsHint)
        }
        VersePiece(verse)
            .task { words = await pieceWords(verse, in: a) }
        HeadingPiece(AramaicWords.whyTitle)
        Text(AramaicWords.whyBody).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true)
        DeeperPiece(.study, AramaicWords.toStudy)
        if study { DeeperPiece(.deep, AramaicWords.toDeep) }
        if let deep {
            let d = deep.sections[s.id]
            HeadingPiece("More detail")
            if let d { RunsPiece(runs: d.deep.runs(a)).foregroundStyle(Color("Ink")) }
            VStack(alignment: .leading, spacing: 12) {
                FactPiece(name: "Where") { RunsPiece(runs: [.verses(s.from, s.to, a.pieceName(s.from, to: s.to))]) }
                FactPiece(name: "Verses") { Text(AramaicWords.verses(s)) }
                FactPiece(name: "How it was checked") { Text(AramaicWords.checked(s)).fixedSize(horizontal: false, vertical: true) }
            }
            .foregroundStyle(Color("Ink"))
            .noteCard()
            if let d, !d.sources.isEmpty { AramaicSources(sources: d.sources) }
        }
    }

    private func run(_ r: AramaicWords.Run) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(r.name).font(.footnote.weight(.semibold)).foregroundStyle(Color(r.aramaic ? "Ink" : "Muted"))
            Flow(spacing: 6) {
                ForEach(r.words) { w in
                    let face = VStack(spacing: 2) {
                        Text(OriginalWords.script(w.text)).font(.title2).fontDesign(.serif).foregroundStyle(Color("Ink"))
                        Text(OriginalWords.english(w)).font(.footnote).foregroundStyle(Color("Muted"))
                    }
                    .environment(\.layoutDirection, .leftToRight)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .combine)
                    .accessibilitySortPriority(Double(-w.id))
                    if let root = w.root { NavigationLink(value: VerseStep.word(root)) { face }.buttonStyle(.plain) } else { face }
                }
            }
            .accessibilityElement(children: .contain)
            .environment(\.layoutDirection, .rightToLeft)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(r.aramaic ? "AccentSoft" : "Surface")))
        .overlay { if r.aramaic { RoundedRectangle(cornerRadius: 14).strokeBorder(Color.accentColor.opacity(0.7)) } }
    }
}

/// Letters that VoiceOver reads in their own language.
func spoken(_ s: String, _ language: String) -> AttributedString {
    var out = AttributedString(s)
    out.languageIdentifier = language
    return out
}
