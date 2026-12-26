// One Hebrew, Aramaic or Greek word: all its study shows, found once and kept a
// little while. Mirrors web/src/ui/WordStudy.tsx.

import Foundation

/// A row of "Every form": a spelling and its grammar, which may gather several of the
/// data's forms that read the same.
struct FormRow: Sendable, Identifiable {
    /// Its place among the rows, most used first.
    var id = 0
    let spelling: String
    let grammar: String
    var count = 0
    var forms: Set<Int> = []
    /// Other spellings of the same form.
    var also: [String] = []

    static func of(_ f: WordForms, language: Character, key: String) -> [FormRow] {
        struct Name: Hashable { let spelling: [UInt8], grammar: String }
        var rows: [Name: FormRow] = [:], order: [Name] = []
        for (i, form) in f.forms.enumerated() {
            var grammar = Morph.describe(form.grammar, language == "G" ? "G" : "H", root: key)
            // A Hebrew word used in an Aramaic passage, or the other way round.
            if language == "H", form.grammar.first == "A" { grammar += " (Aramaic)" }
            if language == "A", form.grammar.first == "H" { grammar += " (Hebrew)" }
            // Letters are compared as they are written: two orders of the same marks are two spellings.
            let name = Name(spelling: Array(form.spelling.utf8), grammar: grammar)
            if rows[name] == nil { order.append(name) }
            var row = rows[name] ?? FormRow(spelling: form.spelling, grammar: grammar)
            row.count += form.count
            row.forms.insert(i)
            for x in form.also where !x.isWritten(as: form.spelling) && !row.also.contains(where: { $0.isWritten(as: x) }) { row.also.append(x) }
            rows[name] = row
        }
        return order.enumerated().map { ($0.offset, rows[$0.element]!) }.sorted { ($1.1.count, $0.0) < ($0.1.count, $1.0) }.enumerated().map { i, r in
            var row = r.1
            row.id = i
            return row
        }
    }

    /// What tells it from the others spelled the same way, or "" when its spelling is its own.
    private func telling(_ rows: [FormRow]) -> String {
        let same = rows.filter { $0.id != id && $0.spelling.isWritten(as: spelling) }
        if same.isEmpty { return "" }
        let parts = Self.parts(grammar), differ = parts.filter { p in same.contains { !Self.parts($0.grammar).contains(p) } }
        return (differ.isEmpty ? parts : differ).joined(separator: ", ")
    }

    private static func parts(_ g: String) -> [String] { g.components(separatedBy: " + ").flatMap { $0.components(separatedBy: ", ") } }

    /// Its spelling and what tells it from the others, or the word it is a form of (formCaption).
    func name(among rows: [FormRow], of word: String) -> String {
        let tell = telling(rows)
        if !tell.isEmpty { return "\(spelling), \(tell)" }
        if !spelling.isWritten(as: word) { return "\(spelling) (\(word))" }
        let parts = grammar.components(separatedBy: ", ")
        return "\(spelling), \((parts.count > 1 ? Array(parts.dropFirst()) : parts).joined(separator: ", "))"
    }
}

/// A row of the family: a dictionary word, all its senses, and how it is related.
struct KinRow: Sendable, Identifiable {
    let tie: WordForms.Tie
    let head: Int
    var roots: [Int] = []
    var count = 0
    var id: Int { head }

    static func of(_ family: [WordForms.Relative], in a: Atlas) -> [KinRow] {
        var out: [KinRow] = []
        for r in family {
            // Senses of the studied word itself are one row, whatever heads them.
            let i = out.firstIndex { $0.tie == r.tie && (r.tie == .sense || $0.head == r.head) } ?? out.count
            if i == out.count { out.append(KinRow(tie: r.tie, head: r.head)) }
            out[i].roots.append(r.root)
            out[i].count += a.lemmas.count[r.root]
        }
        return out
    }

    /// Its senses, one for each word and meaning, most used first.
    func senses(in a: Atlas) -> [Int] {
        var seen: Set<[UInt8]> = []
        return roots.enumerated().sorted { (a.lemmas.count[$1.element], $0.offset) < (a.lemmas.count[$0.element], $1.offset) }.map(\.element)
            .filter { seen.insert(Array("\(a.lemmas.word[$0])|\(a.chipGloss($0).lowercased())".utf8)).inserted }
    }
}

extension String {
    /// The same letters and marks in the same order.
    func isWritten(as other: String) -> Bool { utf8.elementsEqual(other.utf8) }
}

extension Atlas {
    /// A word's meaning as the site's small keys have it.
    func chipGloss(_ r: Int) -> String { lemmas.gloss[r].replacingOccurrences(of: "`", with: "") }
}

/// Everything a study shows but the words of its verses.
struct WordStudy: Sendable {
    let at: WordAt
    /// The word as it stands in the verse it was tapped in.
    let word: OriginalWord?
    let verses: [Int]
    let others: Int
    /// By book: how many verses.
    let books: [Int]
    let forms: WordForms?
    let rows: [FormRow]
    /// The row of the tapped word.
    let here: Int?
    /// The pronoun its ending adds, when its row does not say it.
    let ending: String
    let kin: [KinRow]
    /// How many verses hold the word or one of its family.
    let family: [Int]
    let entry: WordEntry?
    let world: WordWorld?
    /// The handbooks' articles for this word in this verse.
    let things: [(tie: WordWorld.Tie, entry: HandbookEntry)]
    let echoes: [Echoes.Echo]
    let manuscripts: ManuscriptWords?
    /// The word's grammar in the verse, in plain words.
    let grammar: String

    private final class Kept: @unchecked Sendable { let study: WordStudy; init(_ s: WordStudy) { study = s } }
    private final class Key: NSObject {
        let at: WordAt
        init(_ at: WordAt) { self.at = at }
        override var hash: Int { at.hashValue }
        override func isEqual(_ o: Any?) -> Bool { (o as? Key)?.at == at }
    }
    nonisolated(unsafe) private static let kept: NSCache<Key, Kept> = {
        let c = NSCache<Key, Kept>()
        c.countLimit = 12
        return c
    }()

    /// Kept, so that a page of it that is opened next is there at once.
    static func ready(_ at: WordAt) -> WordStudy? { kept.object(forKey: Key(at))?.study }

    static func of(_ at: WordAt, in a: Atlas) async -> WordStudy {
        if let had = ready(at) { return had }
        let row = await a.words(of: at.verse)
        let made = await Task.detached(priority: .userInitiated) { WordStudy(at, row, in: a) }.value
        kept.setObject(Kept(made), forKey: Key(at))
        return made
    }

    init(_ at: WordAt, _ row: [OriginalWord], in a: Atlas) {
        self.at = at
        let r = at.root, key = a.lemmas.key[r], letter = a.letter(ofRoot: r), isGreek = letter == "G"
        let word = at.pos.flatMap { p in row.first { $0.id == p && $0.root == r } }
        self.word = word
        verses = a.verses(withRoot: r)
        others = a.timesInOtherSenses(ofRoot: r)
        var books = [Int](repeating: 0, count: a.books.count)
        for v in verses { books[Int(a.verseBook[v])] += 1 }
        self.books = books
        // Each part stands alone: one that cannot be read leaves the rest.
        let forms = try? WordShelf.forms(r)
        self.forms = forms
        rows = forms.map { FormRow.of($0, language: letter, key: key) } ?? []
        var here: Int?
        if let forms, word != nil, let v = at.verse, let pos = at.pos, let f = a.form(of: r, forms, verse: v, pos: pos) { here = rows.firstIndex { $0.forms.contains(f) } }
        self.here = here
        ending = !isGreek && here != nil && !rows[here!].grammar.contains("pronoun suffix") ? Morph.ending(word?.grammar ?? "", root: key, english: word?.english ?? "") : ""
        kin = KinRow.of(forms?.family ?? [], in: a)
        family = kin.isEmpty ? [] : a.verses(withRoots: [r] + forms!.family.map(\.root))
        entry = try? WordShelf.entry(r)
        let world = try? WordShelf.world(r)
        self.world = world
        let ties = world?.ties(of: r, at: at.verse, in: a) ?? []
        let books3 = ties.isEmpty ? [] : (try? WordShelf.handbooks.get()) ?? []
        things = ties.compactMap { t in books3.indices.contains(t.entry) ? (t, books3[t.entry]) : nil }
        echoes = at.verse.map { Echoes.of($0, root: r, words: row, in: a) } ?? []
        manuscripts = word.flatMap { ManuscriptWords($0, isGreek: isGreek) }
        grammar = word.map { Morph.describe($0.grammar, $0.isAramaic ? "A" : isGreek ? "G" : "H", root: key) } ?? ""
    }

    // MARK: What is said of the forms

    /// The line over the forms: how they differ, or how else the one form is spelled. Nil when there is nothing to say.
    func formsLine(in a: Atlas) -> String? {
        guard rows.count > 1 else {
            // One form, written more than one way. The headword may carry accents or two spellings that the forms do not.
            guard let only = rows.first, !only.also.isEmpty else { return nil }
            let heads = a.lemmas.word[at.root].components(separatedBy: ",").map(Self.bare)
            let other = ([only.spelling] + only.also).filter { x in !heads.contains { $0.isWritten(as: Self.bare(x)) } }
            return other.isEmpty ? nil : "It is also spelled \(other.joined(separator: ", ")), counted above."
        }
        if rows.allSatisfy({ $0.spelling.isWritten(as: rows[0].spelling) }) {
            return "It is always spelled \(rows[0].spelling), but it is used \(rows.count) ways in a sentence, all counted above."
        }
        return "Its spelling changes with how it is used in a sentence, so it appears in \(rows.count) forms, all counted above."
    }

    private static func bare(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars where !(0x0591...0x05AF).contains(u.value) { out.append(u.value == 0x05C7 ? "\u{05B8}" : u) }
        return String(out).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The books with the most of its verses: "Most in 1 John 18 · Psalm 12".
    func topBooks(in a: Atlas) -> [(book: Int, count: Int)] {
        books.enumerated().filter { $0.element > 0 }.sorted { ($1.element, $0.offset) < ($0.element, $1.offset) }.prefix(3).map { ($0.offset, $0.element) }
    }

    /// Where the words, the counts and the family come from, as the site credits them.
    func credit(in a: Atlas) -> String {
        let greek = a.letter(ofRoot: at.root) == "G"
        return (forms?.family.isEmpty == false ? "Related words: from the derivations in Strong's dictionaries (1890, public domain; JSON by Open Scriptures, CC BY-SA) and the senses, spellings and Aramaic twins in STEPBible's TBESH and TBESG (CC BY 4.0). " : "")
            + "Definition: STEPBible \(entry?.source == "tbesg" ? "TBESG, abridged from Abbott-Smith" : "TBESH, abridged from Brown-Driver-Briggs") (CC BY 4.0). "
            + "Words, forms and grammar: STEPBible \(greek ? "TAGNT" : "TAHOT"). Counts are computed from the base text (\(greek ? "Nestle-Aland family" : "Leningrad Codex"))."
    }
}

extension Atlas {
    /// Every word of a verse, those only in other editions too, as the site's files have them.
    func words(of v: Int?) async -> [OriginalWord] { await verseText(v)?.words ?? [] }

    func verseText(_ v: Int?) async -> VerseText? {
        guard let v else { return nil }
        let p = place(of: v)
        guard let book = try? await TextStore.shared.book(books[p.book].osis) else { return nil }
        return book.chapters[p.chapter - 1][number(of: v) - 1]
    }
}
