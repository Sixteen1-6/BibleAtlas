// A tapped word: what it is and means, what it does in its verse, and how often it
// is there. Everything else of its study is a tap further, each on its own page.
// The order and the words are those of web/src/ui/WordStudy.tsx.

import SwiftUI

/// Finds a word's study, or takes it up again.
private struct Studied: ViewModifier {
    let at: WordAt
    @Binding var study: WordStudy?
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content
            .onAppear { if study == nil { study = WordStudy.ready(at) } }
            .task(id: at) { if study?.at != at { study = await WordStudy.of(at, in: app.atlas) } }
    }
}

extension View {
    fileprivate func studied(_ at: WordAt, _ study: Binding<WordStudy?>) -> some View { modifier(Studied(at: at, study: study)) }
}

private func next(_ s: WordStep, @ViewBuilder _ label: () -> some View) -> some View {
    NavigationLink(value: VerseStep.deeper(s), label: label).buttonStyle(CardRowStyle())
}

/// A row in a card, lit while it is pressed.
struct CardRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background { RoundedRectangle(cornerRadius: 18).fill(Color("AccentSoft")).opacity(configuration.isPressed ? 1 : 0) }
    }
}

struct WordStudyPage: View {
    let at: WordAt
    @Environment(AppModel.self) private var app
    @State private var study: WordStudy?
    /// The verse, with the English this word became lit, and that English alone.
    @State private var lit: AttributedString?
    @State private var bsb = ""

    var body: some View {
        let a = app.atlas, l = a.lemmas, r = at.root
        WordFrame(title: "Word") {
            VStack(alignment: .leading, spacing: 4) {
                Text(l.word[r]).font(.largeTitle).fontDesign(.serif).foregroundStyle(Color("Ink"))
                    .accessibilityAddTraits(.isHeader)
                Text([OriginalWords.aloud(l.translit[r]), a.language(ofRoot: r), "Strong’s \(l.key[r])"].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(Color("Muted"))
                Text(OriginalWords.meaning(r, a)).font(.title2).fontDesign(.serif).foregroundStyle(Color("Ink"))
                    .padding(.top, 6)
            }
            .fixedSize(horizontal: false, vertical: true)
            if let s = study {
                if let w = s.word, let v = at.verse { here(w, s, v) }
                places(s)
                further(s)
                Credit(s.credit(in: a) + (lit == nil ? "" : " " + InTheBSB.credit(isGreek: a.letter(ofRoot: r) == "G")))
            }
        } main: {
            if let s = study {
                NavigationLink(value: VerseStep.deeper(.verses(at))) {
                    Text(s.verses.count == 1 ? "Its one verse" : "Its \(s.verses.count.formatted()) verses").frame(maxWidth: .infinity)
                }
                .buttonStyle(BigKey(main: true))
            } else { Color.clear.frame(height: 50) }
        }
        .studied(at, $study)
        .task {
            guard lit == nil, let pos = at.pos, let text = await a.verseText(at.verse), let w = text.words.first(where: { $0.id == pos }) else { return }
            let parts = InTheBSB.parts(of: [w], in: text)
            guard !parts.isEmpty else { return }
            bsb = parts.map { String(text.english[$0]) }.joined(separator: " … ")
            lit = InTheBSB.lit(text.english, parts)
        }
    }

    /// The word in the verse it was tapped in.
    private func here(_ w: OriginalWord, _ s: WordStudy, _ v: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading("In \(app.atlas.label(v))")
            VStack(alignment: .leading, spacing: 2) {
                Text(OriginalWords.script(w.text)).font(.title2).fontDesign(.serif).foregroundStyle(Color("Ink"))
                Text("Sounds like \(OriginalWords.aloud(w.translit))").font(.subheadline).foregroundStyle(Color("Muted"))
            }
            .accessibilityElement(children: .combine)
            FactPiece(name: "Here means") { Text(OriginalWords.english(w)).font(.body).foregroundStyle(Color("Ink")) }
                .accessibilityElement(children: .combine)
            if let lit {
                FactPiece(name: "In the BSB") { Text(lit).scripture(scale: 0.9).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("In the BSB, \(bsb)")
            }
            if !s.grammar.isEmpty {
                FactPiece(name: "Grammar") { Text(s.grammar).font(.body).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true) }
                    .accessibilityElement(children: .combine)
            }
            if let m = s.manuscripts {
                Color("Hairline").frame(height: 1)
                if app.depth >= .deep { ManuscriptBox(words: m) } else {
                    NavigationLink(value: VerseStep.deeper(.manuscripts(at))) {
                        HStack(spacing: 6) {
                            (Text(m.isSignificant ? "Manuscripts differ here. " : "Manuscripts differ slightly here. ").foregroundStyle(Color("Ink"))
                                + Text("See how").foregroundStyle(Color("LinkBlue")).fontWeight(.semibold))
                                .font(.subheadline)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .noteCard()
    }

    private func places(_ s: WordStudy) -> some View {
        let books = s.books.count { $0 > 0 }
        return VStack(alignment: .leading, spacing: 10) {
            Heading("Where it appears")
            Text(OriginalWords.tally(times: app.atlas.lemmas.count[at.root], verses: s.verses.count, others: s.others)
                + (s.verses.count > 1 ? ", across \(books) \(books == 1 ? "book" : "books")" : ""))
                .font(.body).foregroundStyle(Color("Ink"))
                .fixedSize(horizontal: false, vertical: true)
            BookBars(study: s)
            if s.rows.count < 2, let line = s.formsLine(in: app.atlas) { HintPiece(line) }
        }
        .noteCard()
    }

    @ViewBuilder private func further(_ s: WordStudy) -> some View {
        let a = app.atlas
        RowCard {
            if let w = s.world, w.isOutside { next(.outside(at)) { LeadsOn(name: "Outside the Bible", line: w.outside) } }
            if let t = s.things.first {
                next(s.things.count > 1 ? .things(at) : .thing(at, t.tie.entry)) { LeadsOn(name: "In their world: \(t.entry.title)", line: t.entry.lead, count: s.things.count > 1 ? s.things.count : nil) }
            }
            if s.rows.count > 1 {
                next(.forms(at)) { LeadsOn(name: "Every form", line: s.rows.prefix(3).map(\.spelling).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: ", "), count: s.rows.count) }
            }
            if !s.kin.isEmpty {
                let words = s.kin.filter { $0.tie != .sense }
                next(.family(at)) {
                    LeadsOn(name: "Words related to \(a.lemmas.word[at.root])", line: words.isEmpty ? "The same word in other senses" : words.prefix(3).map { "\u{2068}\(a.lemmas.word[$0.head])\u{2069} “\(OriginalWords.plain(a.lemmas.gloss[$0.head]))”" }.joined(separator: ", "))
                }
            }
            if let e = s.entry { next(.meaning(at)) { LeadsOn(name: "Definition", line: e.source == "tbesg" ? "From Abbott-Smith’s lexicon" : "From Brown-Driver-Briggs") } }
            if !s.echoes.isEmpty, let v = at.verse {
                next(.echoes(at)) { LeadsOn(name: "Echoes of \(a.label(v))", line: s.echoes.count == 1 ? "A verse that shares more of its words" : "Verses that share more of its words", count: s.echoes.count) }
            }
        }
    }
}

/// How a word's verses are spread over the books: one bar for each.
private struct BookBars: View {
    let study: WordStudy
    @Environment(AppModel.self) private var app

    var body: some View {
        let books = app.atlas.books, most = max(1, study.books.max() ?? 1), top = study.topBooks(in: app.atlas)
        VStack(spacing: 4) {
            Canvas { c, size in
                let w = size.width / CGFloat(books.count)
                c.fill(Path(CGRect(x: w * 39, y: 0, width: 1, height: size.height)), with: .color(Color("Hairline")))
                for (i, n) in study.books.enumerated() where n > 0 {
                    // One verse still shows beside hundreds.
                    let h = max(2, CGFloat(n) / CGFloat(most) * (size.height - 4))
                    c.fill(Path(CGRect(x: CGFloat(i) * w + 0.5, y: size.height - h, width: max(1.5, w - 1), height: h)), with: .color(MapColor.genre[books[i].genre] ?? .accentColor))
                }
                c.fill(Path(CGRect(x: 0, y: size.height - 1, width: size.width, height: 1)), with: .color(Color("Hairline")))
            }
            .frame(height: 64)
            HStack { Text("Genesis"); Spacer(); Text("Revelation") }
                .font(.caption).foregroundStyle(Color("Muted"))
            Text("Most in \(top.map { "\(books[$0.book].chapterName) (\($0.count.formatted()))" }.joined(separator: ", "))")
                .font(.footnote).foregroundStyle(Color("Muted"))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Spread across the 66 books. Most in \(top.map { "\(books[$0.book].name) (\($0.count.formatted()))" }.joined(separator: ", "))")
    }
}

// MARK: Its verses

struct WordVersesPage: View {
    enum Which { case all, form(Int), family }
    let at: WordAt
    let which: Which
    @Environment(AppModel.self) private var app
    @State private var study: WordStudy?
    @State private var verses: [Int] = []
    @State private var lines = WordLines()

    var body: some View {
        let a = app.atlas, l = a.lemmas
        PassageList(more: "More on this word", address: a.address(root: at.root), ready: !verses.isEmpty) {
            if let s = study, !verses.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    switch which {
                    case .all:
                        Text(l.word[at.root]).font(.title).fontDesign(.serif).foregroundStyle(Color("Ink")).accessibilityAddTraits(.isHeader)
                        Text(OriginalWords.tally(times: l.count[at.root], verses: verses.count, others: s.others))
                        if s.others > 0 {
                            Text("The same word is used \(s.others == 1 ? "once more" : "\(s.others.formatted()) more times") in another sense, or for another person or place.").font(.footnote)
                        }
                    case .form(let i):
                        Text(s.rows[i].name(among: s.rows, of: l.word[at.root])).font(.title2).fontDesign(.serif).foregroundStyle(Color("Ink")).accessibilityAddTraits(.isHeader)
                        Text("\(verses.count.formatted()) of \(s.verses.count.formatted()) \(s.verses.count == 1 ? "verse" : "verses")")
                    case .family:
                        Text("\u{2068}\(l.word[at.root])\u{2069} and related words").font(.title2).fontDesign(.serif).foregroundStyle(Color("Ink")).accessibilityAddTraits(.isHeader)
                        Text("\(verses.count.formatted()) \(verses.count == 1 ? "verse" : "verses")")
                    }
                }
                .font(.subheadline).foregroundStyle(Color("Muted"))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 6)
                let roots = isFamily ? Set([at.root] + (s.forms?.family.map(\.root) ?? [])) : [at.root]
                ForEach(verses, id: \.self) { WordVerseRow(verse: $0, roots: roots, lines: lines) }
            }
        }
        .studied(at, $study)
        .onChange(of: study?.at, initial: true) { find() }
    }

    private var isFamily: Bool { if case .family = which { true } else { false } }

    private func find() {
        guard let s = study, verses.isEmpty else { return }
        switch which {
        case .all: verses = s.verses
        case .form(let i): if let f = s.forms, s.rows.indices.contains(i) { verses = app.atlas.verses(withRoot: at.root, f, forms: s.rows[i].forms) }
        case .family: verses = s.family
        }
    }
}

// MARK: Its forms

struct WordFormsPage: View {
    let at: WordAt
    /// Shown before "Show all", as on the site.
    static let first = 8
    @Environment(AppModel.self) private var app
    @State private var study: WordStudy?
    @Stays("all") private var all = false

    var body: some View {
        WordFrame(title: "Every form") {
            if let s = study {
                WordTitle("Every form (\(s.rows.count.formatted()))")
                Text(OriginalWords.tally(times: app.atlas.lemmas.count[at.root], verses: s.verses.count, others: s.others)).font(.body).foregroundStyle(Color("Ink"))
                if let line = s.formsLine(in: app.atlas) { HintPiece(line) }
                HintPiece("Tap a form for the verses that use it.")
                RowCard {
                    ForEach(s.rows.filter { all || $0.id < Self.first || $0.id == s.here }) { row in
                        next(.form(at, row.id)) { face(row, s) }
                    }
                }
                if !all, s.rows.contains(where: { $0.id >= Self.first && $0.id != s.here }) {
                    Button("Show all \(s.rows.count.formatted()) forms") { all = true }.buttonStyle(PieceKey())
                }
                Credit(s.credit(in: app.atlas))
            }
        }
        .studied(at, $study)
    }

    private func face(_ row: FormRow, _ s: WordStudy) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(row.spelling).font(.title3).fontDesign(.serif).foregroundStyle(Color("Ink"))
                Text(row.grammar + (row.also.isEmpty ? "" : " · also \(row.also.joined(separator: ", "))")).font(.subheadline).foregroundStyle(Color("Muted"))
                if row.id == s.here {
                    Text("this verse" + (s.ending.isEmpty ? "" : ", with the ending “\(s.ending)”")).font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text(row.count.formatted()).font(.subheadline).monospacedDigit().foregroundStyle(Color("Muted"))
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: Its family

struct WordFamilyPage: View {
    let at: WordAt
    static let first = 6, firstSenses = 3
    @Environment(AppModel.self) private var app
    @State private var study: WordStudy?
    @Stays("all") private var all = false
    @Stays("senses") private var allSenses = false

    var body: some View {
        let a = app.atlas, l = a.lemmas
        WordFrame(title: "Related words") {
            WordTitle("Words related to \(l.word[at.root])")
            if let s = study {
                let words = s.kin.filter { $0.tie != .sense }
                HintPiece("Other forms of it and words from the same root. Tap one to study it.")
                if !words.isEmpty {
                    RowCard {
                        ForEach(all ? words : Array(words.prefix(Self.first)), id: \.key) { k in
                            next(.study(WordAt(root: k.head))) {
                                face(k.head, "\(k.tie.words(a.letter(ofRoot: k.head))) · \(k.count.formatted())×\(k.roots.count > 1 ? " in all senses" : "")")
                            }
                        }
                    }
                    if !all, words.count > Self.first { Button("Show all \(words.count.formatted()) related words") { all = true }.buttonStyle(PieceKey()) }
                }
                if let k = s.kin.first(where: { $0.tie == .sense }) { senses(k) }
                NavigationLink(value: VerseStep.deeper(.kin(at))) {
                    Text("Every verse with \(l.word[at.root]) or a related word (\(s.family.count.formatted()))")
                }
                .buttonStyle(PieceKey())
                Credit(s.credit(in: a))
            }
        }
        .studied(at, $study)
    }

    @ViewBuilder private func senses(_ k: KinRow) -> some View {
        let list = k.senses(in: app.atlas)
        Heading("\(list.count == 1 ? "Same word, another sense" : "Same word, other senses") · \(k.count.formatted())×").padding(.top, 6)
        RowCard {
            ForEach(allSenses ? list : Array(list.prefix(Self.firstSenses)), id: \.self) { j in
                next(.study(WordAt(root: j))) { face(j, "\(app.atlas.lemmas.count[j].formatted())×") }
            }
        }
        if !allSenses, list.count > Self.firstSenses { Button("\((list.count - Self.firstSenses).formatted()) more") { allSenses = true }.buttonStyle(PieceKey()) }
    }

    private func face(_ r: Int, _ line: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                WordAndMeaning(root: r, gap: 8, meaning: .body)
                .foregroundStyle(Color("Ink"))
                Text(line).font(.subheadline).foregroundStyle(Color("Muted"))
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension KinRow {
    /// A head can be there twice, tied in two ways.
    var key: String { "\(tie.rawValue)\(head)" }
}

// MARK: Its meaning, and its world

struct WordMeaningPage: View {
    let at: WordAt
    @Environment(AppModel.self) private var app
    @State private var study: WordStudy?

    var body: some View {
        WordFrame(title: "Definition") {
            WordTitle(app.atlas.lemmas.word[at.root])
            if let e = study?.entry {
                if !e.kind.isEmpty { HintPiece("Word type: \(e.kind)") }
                VStack(alignment: .leading, spacing: 10) {
                    let all = WordRun.paragraphs(e.runs)
                    ForEach(all.indices, id: \.self) { RunsText(runs: all[$0]) }
                }
                .noteCard()
                Credit(study!.credit(in: app.atlas))
            }
        }
        .studied(at, $study)
    }
}

struct WordOutsidePage: View {
    let at: WordAt
    @Environment(AppModel.self) private var app
    @State private var study: WordStudy?

    nonisolated static let credit = "Liddell–Scott–Jones Greek–English Lexicon (Perseus Digital Library, CC BY-SA 4.0), via STEPBible TFLSJ (CC BY 4.0); centuries added by Tyndale House. Each meaning gets the earliest century among the passages LSJ cites for it and the first writer LSJ lists from that century; uncertain readings and Greek Bible versions are left out. That is LSJ’s earliest example, not the first time the word was used."

    var body: some View {
        WordFrame(title: "Outside the Bible") {
            WordTitle("\u{2068}\(app.atlas.lemmas.word[at.root])\u{2069} outside the Bible")
            if let w = study?.world {
                RowCard {
                    if w.senses.isEmpty { line("Earliest example in LSJ", w.earliest.map { WordWorld.Sense.cited($0.writer, $0.century) } ?? "", nil) }
                    ForEach(w.senses.indices, id: \.self) { i in
                        let s = w.senses[i]
                        line("“\(s.gloss)”", s.cited, [s.papyri ? "papyri" : nil, s.inscription ? "inscription" : nil].compactMap { $0 }.joined(separator: ", "))
                    }
                }
                if let early = w.early { say("Earliest example LSJ cites: \(early).") }
                if w.papyri { say("LSJ also cites everyday papyri (letters, contracts, receipts).") }
                if w.inscriptions { say("LSJ also cites inscriptions.") }
                Credit(Self.credit)
            }
        }
        .studied(at, $study)
    }

    private func say(_ s: String) -> some View { Text(s).font(.body).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true) }

    private func line(_ top: String, _ cited: String, _ tag: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(top).font(.body.weight(.semibold)).foregroundStyle(Color("Ink"))
            Text([cited, tag].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")).font(.subheadline).foregroundStyle(Color("Muted"))
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .accessibilityElement(children: .combine)
    }
}

/// The things a word names, when the handbooks have more than one article on it.
struct WordThingsPage: View {
    let at: WordAt
    @State private var study: WordStudy?

    var body: some View {
        WordFrame(title: "In their world") {
            WordTitle("In their world")
            if let s = study {
                RowCard {
                    ForEach(s.things, id: \.tie.entry) { t in
                        next(.thing(at, t.tie.entry)) { LeadsOn(name: t.entry.title + (t.tie.isGeneral ? "" : " (in this verse)"), line: t.entry.lead) }
                    }
                }
            }
        }
        .studied(at, $study)
    }
}

struct WordThingPage: View {
    let at: WordAt
    let entry: Int
    @State private var study: WordStudy?
    @State private var parts: [HandbookPart] = []
    @State private var failed = false

    static let onlyHere = "The handbook ties the word to this only in the verses it discusses, this one among them, not everywhere the word is used."
    static func credit(_ e: HandbookEntry) -> String { "From \(e.bookTitle), United Bible Societies (CC BY-SA 4.0), adapted. Linked to this word by the verses it cites." }

    var body: some View {
        WordFrame(title: "In their world") {
            if let t = study?.things.first(where: { $0.tie.entry == entry }) {
                WordTitle(t.entry.title)
                if !t.tie.isGeneral { UnsurePiece("in this verse"); HintPiece(Self.onlyHere) }
                if failed { Text(t.entry.lead).font(.body).fontDesign(.serif).foregroundStyle(Color("Ink")) }
                ForEach(parts.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 10) {
                        if !parts[i].heading.isEmpty { HeadingPiece(parts[i].heading) }
                        ForEach(parts[i].paragraphs.indices, id: \.self) { RunsText(runs: parts[i].paragraphs[$0]) }
                    }
                }
                if !parts.isEmpty || failed { Credit(Self.credit(t.entry)) }
            }
        }
        .studied(at, $study)
        .task {
            let i = entry
            let found = await Task.detached(priority: .userInitiated) { try? WordShelf.article(i) }.value
            if let found { parts = found } else { failed = true }
        }
    }
}

// MARK: Its echoes

/// An echo as its row says it, once its verse has been read.
struct EchoWords: Sendable {
    struct Shared: Sendable { let word: String, gloss: String, here: String?, isDoubted: Bool }
    let shared: [Shared]
    /// The manuscripts differ on the studied word there.
    let isDoubted: Bool

    init(_ e: Echoes.Echo, root: Int, words row: [OriginalWord], in a: Atlas) {
        let l = a.lemmas, words = row.filter { !$0.otherEditionsOnly }
        shared = e.named.map { q in
            let d = Echoes.describe(l.gloss[q], words.first { $0.root == q }, english: a.bsb[e.verse])
            return Shared(word: l.word[q], gloss: d.gloss, here: d.here, isDoubted: Echoes.isDoubted(q, in: row, l.key))
        }
        isDoubted = Echoes.isDoubted(root, in: row, l.key)
    }

    /// also κόσμος “world”, δίδωμι “to give” · here “gave”
    var line: String {
        "also " + shared.map { "\u{2068}\($0.word)\u{2069} “\($0.gloss)”\($0.here.map { " · here “\($0)”" } ?? "")\($0.isDoubted ? " (manuscripts differ here)" : "")" }.joined(separator: ", ")
    }
}

struct WordEchoesPage: View {
    let at: WordAt
    /// Shown first, then after one tap, then all.
    static let first = 3, second = 23
    @Environment(AppModel.self) private var app
    @Environment(\.followVerse) private var follow
    @State private var study: WordStudy?
    @State private var words: [Int: EchoWords] = [:]
    /// How many are up, and how many were asked for.
    @State private var shown = 0
    @Stays("echoes") private var asked = WordEchoesPage.first
    @Stays("how") private var how = false

    nonisolated static func how(_ place: String) -> String {
        "Echoes are verses that use this word together with other, less common words from \(place). They are ranked by how rare the shared words are and computed in the app from STEPBible’s tagged Hebrew and Greek (TAHOT, TAGNT). Words whose reading the manuscripts dispute, and the music words of psalm headings, are left out. A shared word is a clue, not proof that one passage draws on the other."
    }

    var body: some View {
        let a = app.atlas, place = at.verse.map { a.label($0) } ?? ""
        WordFrame(title: "Echoes") {
            WordTitle("Echoes of \(place)")
            Text("Other verses that use \u{2068}\(a.lemmas.word[at.root])\u{2069} together with more of this verse’s less common words.")
                .font(.body).foregroundStyle(Color("Muted"))
                .fixedSize(horizontal: false, vertical: true)
            if let s = study, shown > 0 {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(s.echoes.prefix(shown), id: \.verse) { row($0) }
                }
                let more = min(s.echoes.count, shown < Self.second ? Self.second : s.echoes.count)
                if more > shown { Button("Show \((more - shown).formatted()) more") {
                        asked = more
                        Task { await show(more) }
                    }.buttonStyle(PieceKey()) }
                DisclosureGroup("How are echoes found?", isExpanded: $how) { HintPiece(Self.how(place)).padding(.top, 6) }
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color("Ink")).tint(Color("Muted"))
                    .padding(.top, 8)
            }
        }
        .studied(at, $study)
        .task(id: study?.at) { if shown == 0, study != nil { await show(asked) } }
    }

    /// Reads the verses of the next rows, a book at a time, and then shows them.
    private func show(_ n: Int) async {
        guard let s = study else { return }
        let a = app.atlas, next = Array(s.echoes.prefix(n).dropFirst(shown)), r = at.root
        if n == s.echoes.count, n > Self.second { shown = n }
        for (_, es) in Dictionary(grouping: next, by: { a.verseBook[$0.verse] }).sorted(by: { $0.key < $1.key }) {
            for e in es {
                let row = await a.words(of: e.verse)
                words[e.verse] = EchoWords(e, root: r, words: row, in: a)
            }
        }
        shown = max(shown, min(n, s.echoes.count))
    }

    private func row(_ e: Echoes.Echo) -> some View {
        let a = app.atlas
        return Button { app.open(verse: e.verse, or: follow) } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(a.label(e.verse)).font(.subheadline.weight(.semibold)).foregroundStyle(Color("LinkBlue"))
                    if e.isLinked { Text("already linked").font(.caption).foregroundStyle(Color("Muted")) }
                }
                if let w = words[e.verse] {
                    Text(w.line).font(.subheadline).foregroundStyle(Color("Muted"))
                    if w.isDoubted { Text("Manuscripts differ on \u{2068}\(a.lemmas.word[at.root])\u{2069} in this verse.").font(.footnote).foregroundStyle(Color("Muted")) }
                }
                Text(a.words(e.verse, span: 1)).scripture(scale: 0.85).foregroundStyle(Color("Ink")).lineLimit(a.startsPsalm(e.verse) ? 8 : 4)
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 10)
        }
        .buttonStyle(RowStyle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: Its manuscripts

struct ManuscriptBox: View {
    let words: ManuscriptWords

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(words.isSignificant ? "Manuscripts differ here" : "Minor manuscript difference").font(.body.weight(.semibold)).foregroundStyle(Color("Ink"))
            Text(words.summary).font(.body).foregroundStyle(Color("Ink"))
            if !words.witnesses.isEmpty { HintPiece("Found in: \(words.witnesses.joined(separator: "; ")).") }
            if let n = words.note { HintPiece(n) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct WordManuscriptsPage: View {
    let at: WordAt
    @Environment(AppModel.self) private var app
    @State private var study: WordStudy?

    var body: some View {
        WordFrame(title: "Manuscripts") {
            if let v = at.verse { WordTitle("\u{2068}\(study?.word.map { OriginalWords.script($0.text) } ?? app.atlas.lemmas.word[at.root])\u{2069} in \(app.atlas.label(v))") }
            if let m = study?.manuscripts { ManuscriptBox(words: m).noteCard() }
            if let s = study { Credit("Words and manuscripts: STEPBible \(app.atlas.letter(ofRoot: at.root) == "G" ? "TAGNT" : "TAHOT") (CC BY 4.0).").id(s.at) }
        }
        .studied(at, $study)
    }
}
