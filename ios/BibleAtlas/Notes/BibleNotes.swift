// What the notes where the Bible points to itself share: the site's own files,
// read once and kept, and the parts a page is made of. The pages are made here
// away from the main thread and drawn by BibleNotePage; the words are those of
// the site's panels (web/src/ui/extras/{quotes,prophecies,parallels}), held to
// them by BibleNotesTests.

import Foundation

/// A part of a page, in the order it shows.
enum NoteBlock: Sendable {
    /// The plain sentence at the top.
    case lead(String)
    case hint(String)
    /// "Marked words are in both passages.", with its first word marked.
    case markedHint
    case card(NoteCard)
    case compare(ParallelTexts)
    /// The New Testament's own words that say so.
    case says(verse: Int, name: String, words: String)
    /// How many writers say so, and what each wrote.
    case writers(String, [WriterCite])
    /// Commentary before the notice: a line and its key.
    case closed(line: String, key: String)
    /// The reminder at the end, once commentary is open.
    case commentaryFoot
    case heading(String, unsure: String?)
    case sub(String)
    case text([WriterRun], unsure: String?)
    /// Greek words and the Hebrew words they stand for.
    case pairs([WordPair])
    case facts([NoteFact])
    case items([NoteItem])
    /// A long list, closed until it is asked for.
    case list(String, [NoteList])
    /// One level down, by name.
    case deeper(Depth, String)
    case source(String)

    static func plain(_ s: String, unsure: String? = nil) -> NoteBlock { .text([.words(s)], unsure: unsure) }
}

/// A run of a verse's English.
struct NoteRun: Sendable, Equatable {
    let text: String
    /// In both passages.
    var isShared = false
    /// Around the quotation, not of it.
    var isAround = false
}

/// A Hebrew or Greek word under a verse.
struct NoteWord: Sendable {
    let text: String
    let root: Int?
    var isShared = false
    /// Only in other editions: the main text has not got the verse.
    var isOther = false
    var isVariant = false
}

struct NoteVerse: Sendable, Identifiable {
    let id: Int
    /// The number before it, where there is more than one.
    let number: String?
    let runs: [NoteRun]
    /// At Deep, once the book has been read.
    var words: [NoteWord]?
    /// The BSB leaves it to a footnote.
    var isMissing = false
    /// The site's words in its place.
    static let missing = "Some manuscripts add a verse here."
}

/// A passage: its name, what is said of it, and its words.
struct NoteCard: Sendable, Identifiable {
    let from: Int
    let name: String
    var notes: [String] = []
    var kind: LinkKind?
    let verses: [NoteVerse]
    /// More than one card can be of the same passage.
    var id = 0
}

/// A writer's own words, and where they are from.
struct WriterCite: Sendable {
    let quote: String
    let credit: String
    let url: String
}

struct WordPair: Sendable {
    let greek: (text: String, root: Int?, gloss: String)?
    let hebrew: (text: String, root: Int?, gloss: String)?
    let isOften: Bool
}

struct NoteFact: Sendable {
    let name: String
    let lines: [String]
    init(_ name: String, _ lines: [String]) { self.name = name; self.lines = lines }
    init(_ name: String, _ line: String) { self.init(name, [line]) }
}

struct NoteItem: Sendable {
    let runs: [WriterRun]
    /// It is of the verse the reader came from.
    var isHere = false
}

struct NoteList: Sendable {
    let heading: String?
    let items: [NoteItem]
}

/// How a page is being read.
struct NoteReading: Sendable, Equatable {
    var depth: Depth
    /// The commentary notice has been finished.
    var isOpen: Bool
}

/// A book's text by the book's index, once read.
typealias NoteTexts = [Int: BookText]

// MARK: The site's files

actor BibleNotes {
    static let shared = BibleNotes()
    private var keptQuotes: QuoteLinks?, keptQuoteNotes: [QuoteEvidence]?
    private var keptProphecies: Prophecies?, keptProphecyNotes: [ProphecyEvidence]?
    private var keptParallels: Parallels?, keptDetails: [Int: [Int: ParallelDetail]] = [:]

    private func read<T: Decodable>(_ file: String, _ type: T.Type) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(contentsOf: Atlas.folder.appendingPathComponent("extras/\(file).json")))
    }

    func quotes(_ atlas: Atlas) throws -> QuoteLinks {
        if let keptQuotes { return keptQuotes }
        let q = QuoteLinks(try read("quotes", QuoteLinks.File.self), atlas)
        keptQuotes = q
        return q
    }

    /// The evidence for each link, in the same order; none if the file is of other links.
    func quoteNotes(_ atlas: Atlas) throws -> [QuoteEvidence] {
        if let keptQuoteNotes { return keptQuoteNotes }
        let n = try read("quotes/notes", QuoteEvidence.File.self).notes
        guard n.count == (try quotes(atlas).count) else { return [] }
        keptQuoteNotes = n
        return n
    }

    func prophecies(_ atlas: Atlas) throws -> Prophecies {
        if let keptProphecies { return keptProphecies }
        let p = Prophecies(try read("prophecies", Prophecies.File.self), atlas)
        keptProphecies = p
        return p
    }

    func prophecyNotes() throws -> [ProphecyEvidence] {
        if let keptProphecyNotes { return keptProphecyNotes }
        let n = try read("prophecies/notes", ProphecyEvidence.File.self).notes
        keptProphecyNotes = n
        return n
    }

    func parallels(_ atlas: Atlas) throws -> Parallels {
        if let keptParallels { return keptParallels }
        let p = try Parallels(try read("parallels", Parallels.File.self), atlas)
        keptParallels = p
        return p
    }

    /// Every set with a passage in a book, by the set's number.
    func details(ofBook b: Int, _ atlas: Atlas) throws -> [Int: ParallelDetail] {
        if let d = keptDetails[b] { return d }
        let d = try read("parallels/\(atlas.books[b].osis)", ParallelDetail.File.self).sets
        if keptDetails.count > 7 { keptDetails.removeAll() }
        keptDetails[b] = d
        return d
    }

    /// The original words of the books some verses are in. A book that cannot be read is left out.
    static func texts(of verses: some Sequence<Int>, in atlas: Atlas) async -> NoteTexts {
        await withTaskGroup(of: (Int, BookText?).self) { group in
            for b in Set(verses.map { Int(atlas.verseBook[$0]) }) {
                group.addTask { (b, try? await TextStore.shared.book(atlas.books[b].osis)) }
            }
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
    }
}

// MARK: Names and verses

extension Atlas {
    /// A passage by its first and last verse, as refName on the site.
    func name(_ from: Int, _ to: Int) -> String { to <= from ? label(from) : label(from, span: to - from + 1) }

    func isNewTestament(_ v: Int) -> Bool { !books[Int(verseBook[v])].isOldTestament }

    /// Mark 16:9 to 20 and John 7:53 to 8:11: in the BSB, but not in the Greek text
    /// this app has. Tested against every verse, so that no book need be read to know.
    private static let later = [24_882...24_893, 26_381...26_392]
    func isInOtherEditionsOnly(_ v: Int) -> Bool { Self.later.contains { $0.contains(v) } }

    func text(of v: Int, in texts: NoteTexts?) -> VerseText? {
        guard let b = texts?[Int(verseBook[v])] else { return nil }
        return b.chapters[place(of: v).chapter - 1][number(of: v) - 1]
    }
}


enum PassageText {
    /// The most verses one passage shows, as on the site.
    static let most = 80

    /// A passage's plain words.
    static func card(_ from: Int, _ to: Int, notes: [String] = [], kind: LinkKind? = nil, id: Int = 0, _ atlas: Atlas, _ texts: NoteTexts?) -> NoteCard {
        let end = min(max(from, to), from + most - 1, atlas.n - 1)
        return NoteCard(from: from, name: atlas.name(from, to), notes: notes, kind: kind, verses: (from...end).map { v in
            NoteVerse(
                id: v, number: to > from ? "\(atlas.number(of: v))" : nil, runs: [NoteRun(text: atlas.bsb[v])],
                words: words(v, atlas, texts) { _ in false }, isMissing: atlas.bsb[v].isEmpty
            )
        }, id: id)
    }

    /// The main text's words of a verse, or nil where there are none to show or they are not read yet.
    static func words(_ v: Int, _ atlas: Atlas, _ texts: NoteTexts?, shared: (OriginalWord) -> Bool) -> [NoteWord]? {
        guard let all = atlas.text(of: v, in: texts)?.words, !all.isEmpty else { return nil }
        return all.filter { !$0.otherEditionsOnly }.map { NoteWord(text: $0.text, root: $0.root, isShared: shared($0), isVariant: $0.isVariant) }
    }

    /// A verse's English cut where words start and stop being shared or quoted. The
    /// places are UTF-16 units, as the site counts. Without `quoted` all of it is.
    static func runs(_ text: String, shared: [Range<Int>], quoted: [Range<Int>]?) -> [NoteRun] {
        let units = text.utf16, n = units.count
        guard !shared.isEmpty || quoted != nil else { return [NoteRun(text: text)] }
        var cuts: Set<Int> = [0, n]
        for r in shared + (quoted ?? []) { cuts.insert(min(r.lowerBound, n)); cuts.insert(min(r.upperBound, n)) }
        let at = cuts.sorted()
        var out: [(from: Int, to: Int, shared: Bool, around: Bool)] = []
        for (s, e) in zip(at, at.dropFirst()) {
            let isShared = shared.contains { $0.contains(s) }, isAround = quoted.map { !$0.contains { $0.contains(s) } } ?? false
            if let last = out.last, last.shared == isShared, last.around == isAround { out[out.count - 1].to = e } else { out.append((s, e, isShared, isAround)) }
        }
        return out.map { r in
            let a = units.index(units.startIndex, offsetBy: r.from), b = units.index(units.startIndex, offsetBy: r.to)
            return NoteRun(text: String(text[a..<b]), isShared: r.shared, isAround: r.around)
        }
    }
}

extension OriginalWord {
    /// The manuscripts differ here (FLAG.variant on the site).
    var isVariant: Bool { flags & 4 != 0 }
}
