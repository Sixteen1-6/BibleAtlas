// Old Bible dictionaries: the entries in Easton's (1897) and Smith's (1884) that
// cite a verse, as web/src/ui/extras/dictionary.extra.tsx and dictionary/ have
// them, and the entries themselves, as web/src/data/shelf.ts reads them.

import SwiftUI

struct DictionaryNote: VerseNote {
    let id = "dictionary", title = "Old Bible dictionaries"
    let depth = Depth.study, group = NoteGroup.writers, isCommentary = true

    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? {
        guard depth >= self.depth else { return nil }
        return await Task.detached(priority: .userInitiated) { try? OldDictionary.line(v, atlas) }.value
    }

    func page(_ v: Int) -> AnyView { AnyView(DictionaryPage(verse: v)) }
}

/// One of the two dictionaries.
struct DictionaryBook: Sendable, Hashable, Identifiable {
    let id: String, title: String, when: String
    /// "1884" from "1884 (first published 1860–1863)".
    let year: String

    /// "This entry is from Smith’s Bible Dictionary, 1884."
    var from: String { "This entry is from \(title.replacingOccurrences(of: "'", with: "’")), \(year)." }
    var sub: String { "Bible dictionary, \(year)" }
}

enum OldDictionary {
    static let source = "Easton’s Bible Dictionary (1897) and Smith’s Bible Dictionary (1884), both public domain, in the Christian Classics Ethereal Library’s transcription, by way of Jon Craton’s CCEL Paragraphs (CC BY-SA 4.0) and NEUU’s Bible Dictionary Dataset (CC BY 4.0)."

    // MARK: Which entries are on a verse

    /// An entry that cites a verse.
    struct Listing: Sendable, Identifiable {
        let book: DictionaryBook
        let slug: String, name: String
        var id: String { "\(book.id)/\(slug)" }
        /// "Smith's Bible Dictionary, 1884"
        var from: String { "\(book.title), \(book.year)" }
    }

    /// The dictionaries, and the verses that have entries.
    static let index = ReadOnce { () throws -> (books: [DictionaryBook], has: Set<Int>) in
        let f = try StudyPacks.list("dictionary.json")
        guard f["format"] as? Int == 1, let books = f["dictionaries"] as? [[String: String]], let verses = f["verses"] as? [Int] else { throw AtlasError("dictionary.json could not be read") }
        return (books.compactMap { b in
            guard let id = b["id"], let title = b["title"], let when = b["when"] else { return nil }
            return DictionaryBook(id: id, title: title, when: when, year: when.firstMatch(of: /\d{4}/).map { String($0.0) } ?? when)
        }, Set(verses))
    }

    private final class Lists: Sendable {
        let on: [Int: [Listing]]
        init(_ on: [Int: [Listing]]) { self.on = on }
    }

    /// By book of the Bible, the last few that were read.
    private static let lists: NSCache<NSNumber, Lists> = {
        let c = NSCache<NSNumber, Lists>()
        c.countLimit = 6
        return c
    }()

    /// The entries that cite a verse, the likeliest first.
    static func listings(_ v: Int, _ atlas: Atlas) throws -> [Listing] {
        let (books, has) = try index.get()
        guard has.contains(v) else { return [] }
        let b = Int(atlas.verseBook[v])
        if let had = lists.object(forKey: b as NSNumber) { return had.on[v] ?? [] }
        guard let f = try StudyPacks.dictionary.json("extras/dictionary/\(b).json") as? [String: [[String]]] else { throw AtlasError("The entries on this book could not be read") }
        var on: [Int: [Listing]] = [:]
        for (k, list) in f {
            guard let v = Int(k), has.contains(v) else { continue }
            on[v] = list.compactMap { x in
                guard x.count == 3, let book = books.first(where: { $0.id == x[0] }) else { return nil }
                return Listing(book: book, slug: x[1], name: x[2])
            }
        }
        lists.setObject(Lists(on), forKey: b as NSNumber)
        return on[v] ?? []
    }

    static func line(_ v: Int, _ atlas: Atlas) throws -> String? {
        let list = try listings(v, atlas)
        guard !list.isEmpty else { return nil }
        // Each name once: "Quails" is in both dictionaries.
        var seen = Set<String>()
        let names = list.map(\.name).filter { seen.insert($0.lowercased()).inserted }
        let lead = "In old Bible dictionaries"
        return StudyLine.naming(lead, names) ?? "\(lead): \(names.count == 1 ? "one entry" : "\(names.count) entries")"
    }

    /// What is said before the commentary notice.
    static func closed(_ list: [Listing], _ place: String) -> (line: String, button: String) {
        if list.count == 1 { return ("An entry in an old Bible dictionary names \(place).", "Show the entry") }
        let one = Set(list.map(\.book)).count == 1
        return ("\(list.count) entries in \(one ? "an old Bible dictionary" : "old Bible dictionaries") name \(place).", "Show the entries")
    }

    static func lead(_ list: [Listing], _ place: String) -> String {
        let one = list.count == 1
        return "\(one ? "An entry" : "Entries") in \(Set(list.map(\.book)).count == 1 ? "an old Bible dictionary" : "old Bible dictionaries") for \(place). \(one ? "It was written in the 1800s, so some of what it says" : "They were written in the 1800s, so some of what they say") is out of date."
    }

    static func facts(_ list: [Listing]) -> [StudyFact] {
        [
            StudyFact("Dictionaries", ((try? index.get())?.books ?? []).map { "\($0.title), \($0.when)" }.joined(separator: "; ")),
            StudyFact("How entries are matched", "An entry is listed under each verse it cites: every verse of a passage of up to ten verses, and the first verse of a longer one. An entry with next to nothing of its own, such as only a reference, is not listed, and one that only sends the reader to another (“See Agriculture”) is listed as that entry. Entries named in the verse come first, then those that cite it most narrowly."),
            StudyFact("Entries here", "\(list.count)"),
        ]
    }

    // MARK: The entries

    struct Entry: Sendable {
        let name: String
        /// Two meanings of one term are paragraphs of their own.
        let text: [[WriterRun]]
        /// The verses and passages it cites, first and last.
        let refs: [(from: Int, to: Int)]
        /// The other dictionary's entry on the same term.
        let twin: (book: DictionaryBook, row: Row)?

        /// "All 3 verses and passages it cites"
        var refsName: String { refs.count == 1 ? "The verse it cites" : "All \(refs.count) verses and passages it cites" }
    }

    static func entry(_ slug: String, in book: DictionaryBook, _ atlas: Atlas) throws -> Entry {
        // The file of the entries that begin with the same two characters (shards.rs).
        let two = slug.count == 1 ? "\(slug)_" : String(slug.prefix(2))
        guard let f = try StudyPacks.dictionary.json("dict/\(book.id)/\(two).json") as? [String: [String: Any]], let e = f[slug], let name = e["name"] as? String else {
            throw AtlasError("\(book.title) has no \(slug)")
        }
        let runs: [WriterRun] = if let s = e["text"] as? String { [.words(s)] } else {
            (e["text"] as? [Any] ?? []).compactMap { p in
                if let s = p as? String { return .words(s) }
                guard let p = p as? [String: Any], let v = p["verse"] as? Int else { return nil }
                let to = p["to"] as? Int ?? v
                return .verses(v, to, p["text"] as? String ?? atlas.label(v, span: to - v + 1))
            }
        }
        let refs = (e["refs"] as? [Any] ?? []).compactMap { r -> (Int, Int)? in
            if let v = r as? Int { return (v, v) }
            guard let r = r as? [Int], r.count == 2 else { return nil }
            return (r[0], r[1])
        }
        let other = try index.get().books.first { $0.id != book.id }
        let twin = try other.flatMap { o in try names(of: o).first { $0.slug == slug }.map { (o, $0) } }
        return Entry(name: name, text: WriterNote.paragraphs(runs), refs: refs, twin: twin)
    }

    /// The words of a paragraph, and the passages it names by a verse's number alone, as
    /// "John 3:16, 17, 18" does. A number is too small for a thumb and does not say which
    /// chapter it is of, so it stays plain words, and its passage is a key under them.
    static func keyed(_ runs: [WriterRun]) -> (words: [WriterRun], spans: [NoteSpan]) {
        var spans: [NoteSpan] = []
        let words = runs.map { r -> WriterRun in
            guard case .verses(let from, let to, let s) = r, s.allSatisfy({ $0.isNumber || $0 == "-" || $0 == "–" }) else { return r }
            let span = NoteSpan(from: from, to: max(from, to))
            if !spans.contains(span) { spans.append(span) }
            return .words(s)
        }
        return (words, spans)
    }

    // MARK: Finding one

    /// An entry in a dictionary's list of names.
    struct Row: Sendable, Identifiable {
        let name: String, slug: String, letter: String
        /// As a search reads it: the name in plain small letters, and its words.
        let folded: String
        let words: [String]
        var id: String { slug }
    }

    private static let rows = ["easton": ReadOnce { try read("easton") }, "smith": ReadOnce { try read("smith") }]

    static func names(of book: DictionaryBook) throws -> [Row] { try rows[book.id]?.get() ?? [] }

    private static func read(_ id: String) throws -> [Row] {
        guard let f = try StudyPacks.dictionary.json("dict/\(id)/index.json") as? [[String]] else { throw AtlasError("The names in this dictionary could not be read") }
        return f.filter { $0.count == 3 }.map { Row(name: $0[0], slug: $0[1], letter: $0[2], folded: fold($0[0]), words: words(fold($0[0]))) }
    }

    /// Small letters without their marks. Read by scalar, as the site does.
    private static func fold(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for c in s.decomposedStringWithCanonicalMapping.unicodeScalars where !(0x300...0x36F).contains(c.value) && c != "’" && c != "'" { out.append(c) }
        return String(out).lowercased()
    }

    /// "1 Corinthians" is filed as "Corinthians, First Epistle to the".
    private static let ordinals = ["1": "first", "2": "second", "3": "third", "1st": "first", "2nd": "second", "3rd": "third"]

    private static func words(_ folded: String) -> [String] {
        folded.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.map { ordinals[String($0)] ?? String($0) }
    }

    /// The most a search shows.
    static let most = 60

    /// Names that start with the query first, then names with a word that does, then names with
    /// a word for each of its words in any order, then names that hold it: searchIndex() in shelf.ts.
    static func search(_ rows: [Row], _ query: String) -> [Row] {
        let q = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !q.isEmpty else { return [] }
        let qw = words(q)
        var found: [[Row]] = [[], [], [], []]
        for r in rows {
            if r.folded.hasPrefix(q) { found[0].append(r) }
            else if r.words.contains(where: { $0.hasPrefix(q) }) { found[1].append(r) }
            else if !qw.isEmpty, qw.allSatisfy({ x in r.words.contains { $0.hasPrefix(x) } }) { found[2].append(r) }
            else if r.folded.contains(q) { found[3].append(r) }
        }
        return Array(found.joined().prefix(most))
    }

    /// Entries to try, before the reader has searched.
    static let tries = ["manna", "jerusalem", "passover", "quails"]
    static let credit = "Free to read (public domain). Written in the 1800s, so some of it is out of date. The text is the Christian Classics Ethereal Library’s transcription, by way of Jon Craton’s CCEL Paragraphs (CC BY-SA 4.0) and NEUU’s Bible Dictionary Dataset (CC BY 4.0)."

    static func sub(_ book: DictionaryBook, entries: Int) -> String {
        "\(book.sub) · \(entries.formatted(.number.locale(Locale(identifier: "en_US")))) entries · Free to read and share (public domain)"
    }

    /// How many names a search or a letter has.
    static func count(_ n: Int, query: String, letter: String?) -> String {
        if query.isEmpty { return "\(n) entries under \((letter ?? "").uppercased())" }
        if n == 0 { return "No entry matches “\(query)”." }
        return "\(n == most ? "The first \(most)" : "\(n)") \(n == 1 ? "entry" : "entries")"
    }
}

// MARK: The entries on a verse

struct DictionaryPage: View {
    @PageDepth private var depth
    let verse: Int
    @Environment(AppModel.self) private var app
    @State private var got: Result<[OldDictionary.Listing], Error>?
    @State private var tries = 0

    var body: some View {
        NotePage(verse: verse, title: "Old Bible dictionaries", source: OldDictionary.source) {
            StudyLoading(got: got) { tries += 1 } content: { list in
                let place = app.atlas.label(verse), closed = OldDictionary.closed(list, place)
                AfterNotice(line: closed.line, button: closed.button) {
                    StudyLead(words: OldDictionary.lead(list, place))
                    VStack(spacing: 0) {
                        ForEach(list) { l in
                            if l.id != list.first?.id { Color("Hairline").frame(height: 1).padding(.leading, 16) }
                            NavigationLink(value: VerseStep.entry(l.book, slug: l.slug, name: l.name)) { row(l) }
                                .buttonStyle(RowStyle(inset: 0))
                        }
                    }
                    .background(Color("Surface"))
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    if depth == .deep { StudyFacts(rows: OldDictionary.facts(list)) }
                }
            }
        }
        .task(id: tries) {
            let v = verse, atlas = app.atlas
            got = await Task.detached(priority: .userInitiated) { Result { try OldDictionary.listings(v, atlas) } }.value
        }
    }

    private func row(_ l: OldDictionary.Listing) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(l.name).font(.system(.body, design: .serif, weight: .semibold)).foregroundStyle(Color("Ink"))
                Text(l.from).font(.footnote).foregroundStyle(Color("Muted"))
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}
