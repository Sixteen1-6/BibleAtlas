// Wordplay: where the Hebrew or Greek plays on words, or a name carries a meaning,
// and the alphabet poems. Worked out as the site does it
// (web/src/ui/extras/wordplay/model.ts and Panel.tsx). The notes on plays and names
// are people's words, so a verse's page opens only after the commentary notice; the
// alphabet poems are the text's own, so a chapter's page is always open.

import SwiftUI

struct WordplayNote: ChapterNote {
    let id = "wordplay", title = "Wordplay"
    let depth = Depth.simple
    let group = NoteGroup.words
    let isCommentary = true

    static let data = PieceData { try WordplayData($0) }
    /// The poems alone: a small file, for the line under a chapter's title.
    static let poems = PieceData { _ in try WordplayPoems() }

    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? { await Self.data.get(atlas)?.lines[v] }
    func page(_ v: Int) -> AnyView { AnyView(WordplayPage(verse: v, title: title)) }

    /// Whether the play that its line names is one of the verse's layers of meaning: the same
    /// note, word for word. The layers' page then leads on to the plays.
    static func isInLayers(_ v: Int, _ atlas: Atlas) async -> Bool {
        guard let plays = await data.get(atlas)?.plays[v], let here = await LayersNote.index()?.passage(at: v) else { return false }
        return plays.first?.home == here.span.from
    }

    func line(_ p: Place, depth: Depth, in atlas: Atlas) async -> String? { await Self.poems.get(atlas)?.poems[p]?.line }
    func page(_ p: Place) -> AnyView { AnyView(PoemPage(chapter: p, title: title)) }
}

// MARK: Data

struct WordplayPoems: Sendable {
    let letters: [String]
    let poems: [Place: WordplayData.Poem]

    init() throws {
        struct File: Decodable { let letters: [String], acrostics: [WordplayData.Poem] }
        let f = try Atlas.piece("extras/wordplay.json", File.self)
        letters = f.letters
        poems = Dictionary(f.acrostics.map { (Place(book: $0.book, chapter: $0.chapter), $0) }) { $1 }
    }
}

struct WordplayData: Sendable {
    /// A word a note rests on: its verse, its place there, its root.
    struct Word: Decodable, Sendable, Hashable {
        let verse: Int, at: Int, root: Int
        init(from d: Decoder) throws {
            var c = try d.unkeyedContainer()
            verse = try c.decode(Int.self)
            at = try c.decode(Int.self)
            root = try c.decode(Int.self)
        }
    }

    /// One play on words, or a name's meaning, from a layered passage.
    struct Play: Sendable {
        /// Its place among all of them.
        let id: Int
        /// The passage it is from.
        let home: Int
        let isName: Bool
        let strength: String, text: String, evidence: String
        /// The verses its line shows under.
        let verses: [Int]
        /// Where the walk stops for it.
        let anchor: Int
        let words: [Word]
        /// The first of each different word: one card each.
        let roots: [Word]

        var kind: String { isName ? "Name" : "Wordplay" }
        var isUnsure: Bool { strength == "some interpreters" }

        /// The verses side by side: the one being read first, at most three, and none when it is alone.
        func beside(_ here: Int) -> [Int] {
            var out = [here]
            for w in words where !out.contains(w.verse) && out.count < 3 { out.append(w.verse) }
            return out.count > 1 ? out : []
        }
    }

    struct Poem: Decodable, Sendable {
        struct Part: Decodable, Sendable {
            /// The letter (0 is aleph), its verse, and what is special about it.
            let letter: Int, verse: Int, mark: Int
            var isExtra: Bool { mark == 1 }
            var isInOtherCopies: Bool { mark == 2 }
            init(from d: Decoder) throws {
                var c = try d.unkeyedContainer()
                letter = try c.decode(Int.self)
                verse = try c.decode(Int.self)
                _ = try c.decode(Int.self)
                mark = try c.decode(Int.self)
            }
        }
        let book: Int, chapter: Int, from: Int, to: Int
        let line: String, note: String
        let parts: [Part]
        let missing: [Int]
    }

    let letters: [String]
    let poems: [Place: Poem]
    /// The plays whose line shows under each verse, the one that leads first.
    let plays: [Int: [Play]]
    /// The walk: each play's anchor, in Bible order, once each.
    let walk: [Int]
    let stops: [Int: [Play]]
    let lines: [Int: String]
    let said: WordplaySounds

    init(_ a: Atlas) throws {
        struct Passage: Decodable {
            struct Layer: Decodable { let kind: String, strength: String, words: [Word], text: String, evidence: String? }
            let v: Int, layers: [Layer]
        }
        let poems = try WordplayPoems()
        letters = poems.letters
        self.poems = poems.poems
        let said = WordplaySounds(a)
        self.said = said

        var plays: [Int: [Play]] = [:], stops: [Int: [Play]] = [:], n = 0
        for p in try Atlas.piece("extras/wordplay/notes.json", [Passage].self) {
            for l in p.layers {
                var seen: Set<[UInt8]> = [], roots: [Word] = []
                for w in l.words where seen.insert(said.letters(w.root)).inserted { roots.append(w) }
                let own = Set(l.words.map(\.verse)), verses = own.isEmpty ? [p.v] : own.sorted()
                let play = Play(
                    id: n, home: p.v, isName: l.kind == "name meaning", strength: l.strength, text: Self.smart(l.text), evidence: Self.smart(Self.withoutStop(l.evidence ?? "")),
                    verses: verses, anchor: verses.contains(p.v) ? p.v : verses[0], words: l.words, roots: roots
                )
                n += 1
                for v in verses { plays[v, default: []].append(play) }
                stops[play.anchor, default: []].append(play)
            }
        }
        var lines: [Int: String] = [:]
        for (v, ps) in plays {
            // The play with the most of its words in this verse leads, then one from this verse's own passage.
            let order = ps.enumerated().sorted { x, y in
                let fx = said.fit(x.element, v), fy = said.fit(y.element, v)
                if fx != fy { return fx > fy }
                let hx = x.element.home == v, hy = y.element.home == v
                return hx != hy ? hx : x.offset < y.offset
            }.map(\.element)
            plays[v] = order
            let first = said.line(order[0], v)
            lines[v] = order.count > 1 ? "\(first), and \(order.count - 1) more" : first
        }
        self.plays = plays
        self.stops = stops
        self.lines = lines
        walk = stops.keys.sorted()
    }

    /// The stop the walk starts at from a verse: its own, or the next one.
    func start(from v: Int) -> Int? { walk.firstIndex(of: v) ?? around(v, stop: nil).after ?? around(v, stop: nil).before }

    /// Where the walk goes from here. `stop` is the one that is up, or nil on a verse's
    /// own plays, from which a stop that would show the same plays again is passed over.
    func around(_ v: Int, stop: Int?) -> (before: Int?, after: Int?, number: Int) {
        if let s = stop { return (s > 0 ? s - 1 : nil, s < walk.count - 1 ? s + 1 : nil, s + 1) }
        let shown = Set((plays[v] ?? []).map(\.id))
        func isFresh(_ i: Int) -> Bool { (stops[walk[i]] ?? []).contains { !shown.contains($0.id) } }
        return (
            walk.indices.last { walk[$0] < v && isFresh($0) }, walk.indices.first { walk[$0] > v && isFresh($0) },
            (walk.firstIndex(of: v) ?? -1) + 1
        )
    }

    /// Curly quotes and apostrophes, as the site shows them.
    static func smart(_ s: String) -> String {
        guard s.utf8.contains(where: { $0 == 34 || $0 == 39 }) else { return s }
        var c = Array(s.unicodeScalars)
        var open: Int?
        for i in c.indices where c[i] == "\"" {
            if let from = open {
                c[from] = "“"
                c[i] = "”"
                open = nil
            } else { open = i }
        }
        func isWord(_ x: Unicode.Scalar) -> Bool { x.isASCII && (x.properties.isAlphabetic || ("0"..."9").contains(x) || x == "_") }
        // The letter after one apostrophe is not also the letter before the next.
        var free = 0
        for i in c.indices.dropFirst().dropLast() where c[i] == "'" && i - 1 >= free && isWord(c[i - 1]) && isWord(c[i + 1]) {
            c[i] = "’"
            free = i + 2
        }
        var out = String.UnicodeScalarView()
        out.append(contentsOf: c)
        return String(out)
    }

    /// Without its last full stop: the page adds one.
    private static func withoutStop(_ s: String) -> String {
        let end = s.lastIndex { !$0.isWhitespace }
        return end.map { s[$0] == "." ? String(s[..<$0]) : s } ?? s
    }
}

/// How the words sound and which are names, worked out once for each root.
struct WordplaySounds: Sendable {
    static let letterNames = ["Aleph", "Bet", "Gimel", "Dalet", "He", "Vav", "Zayin", "Het", "Tet", "Yod", "Kaf", "Lamed", "Mem", "Nun", "Samekh", "Ayin", "Pe", "Tsade", "Qof", "Resh", "Shin", "Tav"]

    private let words: [String], translit: [String], gloss: [String]
    /// H, A or G for each root.
    private let lang: [UInt8]

    init(_ a: Atlas) {
        words = a.lemmas.word
        translit = a.lemmas.translit
        gloss = a.lemmas.gloss
        lang = Array(a.lemmas.lang.utf8)
    }

    /// The word's letters exactly, so that two that only look alike stay two.
    func letters(_ r: Int) -> [UInt8] { Array(words[r].utf8) }
    func word(_ r: Int) -> String { words[r] }
    func isGreek(_ r: Int) -> Bool { lang[r] == UInt8(ascii: "G") }

    /// "Hebrew", "Aramaic", "Greek": those the plays' words are in.
    func languages(_ plays: [WordplayData.Play]) -> [String] {
        let got = Set(plays.flatMap { $0.words.map { lang[$0.root] } })
        return [("H", "Hebrew"), ("A", "Aramaic"), ("G", "Greek")].filter { got.contains($0.0.utf8.first!) }.map(\.1)
    }

    /// The name a root's meaning gives ("Jacob"), when it is a person's or a place's.
    func name(_ r: Int) -> String? {
        let g = String(gloss[r].prefix { $0 != ":" && $0 != "(" }).trimmingCharacters(in: .whitespaces)
        return Self.isName(Array(g.utf8)) && !Self.isGod(g) ? g : nil
    }

    /// "Jacob", "No Mercy", "Beth-le-aphrah": /^[A-Z][a-z]+(?:(?: [A-Z]|-[A-Za-z])[a-z]*)*$/
    private static func isName(_ s: [UInt8]) -> Bool {
        func big(_ c: UInt8) -> Bool { (65...90).contains(c) }
        func small(_ c: UInt8) -> Bool { (97...122).contains(c) }
        guard s.count > 1, big(s[0]), small(s[1]) else { return false }
        var i = 1
        while i < s.count {
            if small(s[i]) { i += 1; continue }
            guard i + 1 < s.count, s[i] == 32 ? big(s[i + 1]) : s[i] == 45 && (big(s[i + 1]) || small(s[i + 1])) else { return false }
            i += 2
        }
        return true
    }

    /// Meanings that start with a capital but name God.
    private static func isGod(_ g: String) -> Bool {
        let s = g.lowercased(), rest = s.hasPrefix("the ") ? String(s.dropFirst(4)) : s
        for w in ["lord", "god"] where rest.hasPrefix(w) {
            guard let next = rest.dropFirst(w.count).unicodeScalars.first else { return true }
            if !(next.isASCII && (next.properties.isAlphabetic || ("0"..."9").contains(next) || next == "_")) { return true }
        }
        return ["yhwh", "most high", "almighty"].contains { s.hasPrefix($0) }
    }

    /// A root as a reader would say it: "a.da.mah" is "adamah", "me.at" is "me’at".
    func say(_ r: Int) -> String {
        var t = String(translit[r].prefix { $0 != "," }).trimmingCharacters(in: .whitespaces)
        if !isGreek(r) {
            // The divine name as the verses give it.
            t = t.replacingOccurrences(of: "ye.ho.vah", with: "Yahweh").replacingOccurrences(of: "ye.ho.vih", with: "Yahweh")
            // A later syllable that starts with a vowel began with aleph or ayin, if the word has one
            // after its first letter. A last "ach" is only the vowel before a final het.
            if words[r].unicodeScalars.dropFirst().contains(where: { $0 == "\u{05D0}" || $0 == "\u{05E2}" }) {
                var out = "", part = ""
                func end() {
                    let all = part.components(separatedBy: ".")
                    for (i, s) in all.enumerated() {
                        out += i > 0 && s.first.map { "aeiou".contains($0) } == true && !(i == all.count - 1 && s == "ach") ? "’\(s)" : s
                    }
                    part = ""
                }
                for c in t {
                    if c == " " || c == "-" { end(); out.append(c) } else { part.append(c) }
                }
                end()
                t = out
            }
        }
        t = t.replacingOccurrences(of: ".", with: "")
        return name(r) != nil ? t.prefix(1).uppercased() + t.dropFirst() : t
    }

    /// How well a play's line fits a verse: two of its words here, one, or none.
    func fit(_ p: WordplayData.Play, _ v: Int) -> Int { min(2, Set(p.words.filter { $0.verse == v }.map { letters($0.root) }).count) }

    /// The line for one play under a verse, the words in the verse first.
    func line(_ p: WordplayData.Play, _ v: Int) -> String {
        let here = p.words.filter { $0.verse == v }.map(\.root)
        let langs = Set(here.map { lang[$0] })
        var seen: Set<[UInt8]> = []
        let roots = (here + p.roots.map(\.root).filter { langs.contains(lang[$0]) }).filter { seen.insert(letters($0)).inserted }
        if p.isName {
            let names = Self.once(roots.compactMap { here.contains($0) ? name($0) : nil })
            if !names.isEmpty { return "What a name means: \(pieceList(Array(names.prefix(2))))" }
            return roots.lazy.compactMap { name($0) }.first.map { "What a name means: \($0)" } ?? "What a name means here"
        }
        let said = Self.once(roots.map(say).filter { !$0.isEmpty })
        if said.count >= 2 { return "A play on words: \(pieceList(Array(said.prefix(3))))" }
        // One word, used again and again.
        if roots.count == 1, let s = said.first, p.words.filter({ letters($0.root) == letters(roots[0]) }).count > 1 { return "A word repeated: \(s)" }
        return "A play on words here"
    }

    private static func once(_ s: [String]) -> [String] {
        var out: [String] = []
        for x in s where !out.contains(x) { out.append(x) }
        return out
    }
}

// MARK: The site's sentences

enum WordplayWords {
    static let source = "Notes from this app's Layers of meaning, checked against STEPBible's Hebrew and Greek, CC BY 4.0."
    static let poemLead = "Each part of this poem starts with the next letter of the Hebrew alphabet, from aleph to tav, like a poem written from A to Z."
    static let poemHint = "Tap a letter to read its verse. English cannot keep the pattern, so a translation hides it."
    static let poemChecked = "Each letter is the first letter of its line in the Hebrew text of STEPBible’s TAHOT, checked when the app is built."
    static let poemSource = "Hebrew text from STEPBible’s TAHOT, CC BY 4.0."

    static func lead(_ plays: [WordplayData.Play], _ s: WordplaySounds) -> String {
        if plays.allSatisfy(\.isName) { return "A name here carries a meaning that English does not show." }
        let langs = s.languages(plays)
        if langs.contains("Greek"), langs.count > 1 { return "Hebrew and Greek words echo each other here. English hides it." }
        return langs.isEmpty ? "Words here play on each other. English hides it." : "Words here play on each other in the \(pieceList(langs)). English hides it."
    }

    /// What a verse's page says before the commentary notice has been finished.
    static func closed(_ plays: [WordplayData.Play]) -> (line: String, button: String) {
        (plays.allSatisfy(\.isName) ? "Writers note what a name here means." : "Writers note a play on words here.", plays.count > 1 ? "Show the notes" : "Show the note")
    }

    static func missing(_ p: WordplayData.Poem) -> String? {
        p.missing.isEmpty ? nil : "No line here starts with \(pieceList(p.missing.map { WordplaySounds.letterNames[$0].lowercased() }, "or"))."
    }

    static func deeper(_ p: WordplayData.Poem) -> String { p.note.isEmpty ? "How this was checked" : "What is unusual in this poem" }

    /// A word's English in its verse, without the source's marks.
    static func english(_ words: [OriginalWord], _ w: WordplayData.Word) -> String? {
        guard words.indices.contains(w.at), words[w.at].root == w.root else { return nil }
        let s = words[w.at].english.filter { !"[]<>".contains($0) }
            .replacing(/\s+([!?.,;:])/, with: { "\($0.output.1)" })
            .replacing(/[,;:.]+$/, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }
}

/// The letters a word shares with the others of its play.
enum WordplayLetters {
    private static let final: [Unicode.Scalar: Unicode.Scalar] = ["ך": "כ", "ם": "מ", "ן": "נ", "ף": "פ", "ץ": "צ", "ς": "σ"]

    /// Each letter with its vowel points and accents.
    static func clusters(_ word: String) -> [String] {
        var out: [String.UnicodeScalarView] = []
        for s in word.unicodeScalars {
            switch s.properties.generalCategory {
            case .nonspacingMark, .spacingMark, .enclosingMark: if !out.isEmpty { out[out.count - 1].append(s) }
            default: out.append(String.UnicodeScalarView([s]))
            }
        }
        return out.map { String($0) }
    }

    private static func isLetter(_ c: String) -> Bool {
        guard let s = c.unicodeScalars.first?.value else { return false }
        return (0x05D0...0x05EA).contains(s) || (0x0370...0x03FF).contains(s) || (0x1F00...0x1FFF).contains(s)
    }

    /// Without its marks, a final form as the usual one.
    private static func bare(_ c: String) -> Unicode.Scalar {
        let s = String(c.decomposedStringWithCanonicalMapping.unicodeScalars.first!).lowercased().unicodeScalars.first!
        return final[s] ?? s
    }

    /// Which of a word's clusters are in a run it shares: two Hebrew letters in a row, or three Greek.
    static func shared(_ word: String, with others: [String], least: Int) -> Set<Int> {
        let mine = clusters(word).enumerated().filter { isLetter($0.element) }.map { ($0.offset, bare($0.element)) }
        var lit: Set<Int> = []
        for o in others {
            let theirs = clusters(o).filter(isLetter).map(bare)
            for i in mine.indices {
                for j in theirs.indices {
                    var k = 0
                    while i + k < mine.count, j + k < theirs.count, mine[i + k].1 == theirs[j + k] { k += 1 }
                    if k >= least { for m in 0..<k { lit.insert(mine[i + m].0) } }
                }
            }
        }
        return lit
    }

    /// The clusters of a play's word, and which are shared.
    static func of(_ w: WordplayData.Word, in p: WordplayData.Play, _ s: WordplaySounds) -> [(text: String, isShared: Bool)] {
        let greek = s.isGreek(w.root)
        let others = p.roots.filter { $0 != w && s.isGreek($0.root) == greek }.map { s.word($0.root) }
        let lit = shared(s.word(w.root), with: others, least: greek ? 3 : 2)
        return clusters(s.word(w.root)).enumerated().map { ($0.element, lit.contains($0.offset)) }
    }
}
