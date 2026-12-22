// The words two parallel passages share, by the site's rules
// (web/src/ui/extras/parallels/words.ts), and the plain sentences about them (notes.tsx).

import Foundation

enum ParallelWords {
    // MARK: Shared words

    /// English words too common to count as shared.
    private static let common = Set("""
    a an the and or but if of to in on at by for with from into onto upon as is are was were be been being am \
    do does did done have has had having i me my mine we us our ours you your yours he him his she her hers it \
    its they them their theirs this that these those there here then than so not no nor yes all any each every \
    some such who whom whose which what when where why how will would shall should may might can could must also \
    just very only even up down out over under again about against between through before after above below off \
    own same too more most other others both few once because while until unto o oh let lets said says say one two
    """.split(separator: " ").map { Array($0.utf8) })

    /// A word reduced to a form its plural, past and -ing forms share. Lower case letters only.
    private static func stem(_ w: [UInt8]) -> [UInt8] {
        var s = w
        func ends(_ x: String) -> Bool { s.reversed().starts(with: x.utf8.reversed()) }
        let y = UInt8(ascii: "y")
        if s.count >= 5, ends("ies") { s = s.dropLast(3) + [y] } else if s.count >= 4, ends("s"), !ends("ss") { s.removeLast() }
        if s.count >= 5, ends("ied") { s = s.dropLast(3) + [y] } else if s.count >= 6, ends("ing") { s.removeLast(3) } else if s.count >= 5, ends("ed") { s.removeLast(2) }
        if s.count >= 4, ends("e") { s.removeLast() }
        return s
    }

    /// The words of a text that can count as shared, each cut to its stem.
    static func keys(_ text: String) -> [[UInt8]] {
        let plain = text.lowercased().replacingOccurrences(of: "ʼ", with: "'").replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "'s", with: "")
        return plain.utf8.split { !(97...122).contains($0) }.map(Array.init).filter { $0.count > 1 && !common.contains($0) }.map(stem)
    }

    private static func isLetter(_ c: Unicode.Scalar) -> Bool { (65...90).contains(c.value) || (97...122).contains(c.value) || c == "ʼ" || c == "’" || c == "'" }

    /// A verse with the words marked that are among `keys`.
    static func marked(_ text: String, _ keys: Set<[UInt8]>) -> [NoteRun] {
        var out: [NoteRun] = [], plain = ""
        let all = text.unicodeScalars
        var i = all.startIndex
        while i < all.endIndex {
            let isWord = isLetter(all[i])
            let end = all[i...].firstIndex { isLetter($0) != isWord } ?? all.endIndex
            let piece = String(all[i..<end])
            if isWord, Self.keys(piece).contains(where: keys.contains) {
                if !plain.isEmpty { out.append(NoteRun(text: plain)); plain = "" }
                out.append(NoteRun(text: piece, isShared: true))
            } else { plain += piece }
            i = end
        }
        if !plain.isEmpty { out.append(NoteRun(text: plain)) }
        return out
    }

    /// Whether an original word counts: a verb, noun or adjective, by its grammar code.
    static func counts(_ grammar: String) -> Bool {
        let g = Array(grammar.utf8)
        func isMain(_ c: UInt8?) -> Bool { c == UInt8(ascii: "V") || c == UInt8(ascii: "N") || c == UInt8(ascii: "A") }
        if g.count > 1, g[0] == UInt8(ascii: "H") || g[0] == UInt8(ascii: "A"), (65...90).contains(g[1]) || g[1] == UInt8(ascii: "c") {
            return g.dropFirst().split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false).contains { isMain($0.first) }
        }
        return g.prefix { $0 != 32 && $0 != 45 }.count == 1 && isMain(g.first)
    }

    /// The original words a verse shows, and whether they are only in other editions.
    static func shown(_ t: VerseText?, missing: Bool) -> (words: [OriginalWord], isOther: Bool) {
        guard let t, !missing else { return ([], false) }
        let main = t.words.filter { !$0.otherEditionsOnly }
        return main.isEmpty ? (t.words, !t.words.isEmpty) : (main, false)
    }

    /// The roots of a verse's verbs, nouns and adjectives.
    static func roots(_ t: VerseText?, missing: Bool) -> [Int] { shown(t, missing: missing).words.filter { counts($0.grammar) }.compactMap(\.root) }

    // MARK: Names

    /// The shortest name that tells a set's passages apart: the book ("Mark"), else
    /// the chapter ("Psalm 14"), else the passage ("Psalm 106:1").
    static func shortNames(_ g: Parallels.Group, _ atlas: Atlas) -> [String] {
        let books = g.passages.map { Int(atlas.verseBook[$0.lowerBound]) }
        let chapters = g.passages.map { p in
            let a = atlas.place(of: p.lowerBound), b = atlas.place(of: p.upperBound)
            return a.chapter == b.chapter ? atlas.title(a) : "\(atlas.title(a))–\(b.chapter)"
        }
        return g.passages.indices.map { i in
            if books.filter({ $0 == books[i] }).count == 1 { return atlas.books[books[i]].name }
            if chapters.filter({ $0 == chapters[i] }).count == 1 { return chapters[i] }
            return atlas.name(g.passages[i].lowerBound, g.passages[i].upperBound)
        }
    }

    // MARK: The sentence at the top

    static func lead(_ g: Parallels.Group, _ atlas: Atlas) -> String {
        var books: [String] = []
        for p in g.passages { let b = atlas.books[Int(atlas.verseBook[p.lowerBound])].name; if !books.contains(b) { books.append(b) } }
        let names = pieceList(books), n = g.passages.count, one = books.count == 1
        let times = n < 7 ? ["", "once", "twice", "three times", "four times", "five times", "six times"][n] : "\(n) times"
        let both = books.count == 2 ? "both" : "each"
        switch g.kind {
        case .account: return one ? "\(names) tells this \(times), in different words." : "\(names) \(both) tell this, in their own words."
        case .event: return one ? "\(names) tells these events \(times)." : "\(names) \(both) tell these events."
        case .song:
            let whole = g.passages.allSatisfy { atlas.verses(in: atlas.place(of: $0.lowerBound)) == $0.lowerBound..<$0.upperBound + 1 }
            if one { return whole ? "This song is in the book of \(names) \(times)." : "These words appear \(times) in the book of \(names)." }
            return "\(whole ? "This song is" : "These words are") found in \(books.count == 2 ? "both " : "")\(names)."
        case .list: return one ? "\(names) gives this list \(times)." : "\(names) give the same list."
        case .law: return one ? "\(names) gives this law \(times)." : "\(names) give the same law."
        case .prophecy: return one ? "\(names) gives this prophecy \(times)." : "\(names) give much the same prophecy."
        case .letter: return one ? "\(names) says much the same \(times)." : "\(names) say much the same here."
        }
    }

    // MARK: At Deep: what kind of parallel this is

    static func about(_ g: Parallels.Group, _ atlas: Atlas) -> [NoteBlock] {
        let books = Set(g.passages.map { atlas.books[Int(atlas.verseBook[$0.lowerBound])].osis })
        func has(_ ids: String...) -> Bool { ids.contains(where: books.contains) }
        let differ = "scholars differ"
        switch g.kind {
        case .account:
            if books == ["Acts"] { return [.plain("Acts tells this more than once: as it happened, and again in the words of one who was there.")] }
            var out: [NoteBlock] = []
            if ["Matt", "Mark", "Luke"].filter(books.contains).count >= 2 {
                out.append(has("Mark")
                    ? .plain("Matthew, Mark and Luke often tell the same event in much the same words and order. Most think one of them drew on another, but how they are related is still discussed.", unsure: differ)
                    : .plain("Matthew and Luke share much that Mark does not have, above all sayings of Jesus. How they came to share it is still discussed.", unsure: differ))
            }
            if has("John") { out.append(.plain("John tells fewer of the same events than the others, and in his own way.")) }
            if has("Acts") { out.append(.plain("Acts is written, like Luke’s Gospel, to Theophilus (Luke 1:3). It begins where the writer’s “first book” ended, on the day Jesus was taken up, and tells it again (Acts 1:1–11).")) }
            if has("1Cor") { out.append(.plain("Paul passes on the words of Jesus at the Last Supper as he had received them (1 Corinthians 11:23).")) }
            if has("2Pet") { out.append(.plain("Peter recalls being with Jesus on the holy mountain (2 Peter 1:16–18).")) }
            return out
        case .event:
            if has("1Sam", "2Sam", "1Kgs", "2Kgs"), has("1Chr", "2Chr") {
                return [.plain("Chronicles was written after the return from exile. It retells much of the history in Samuel and Kings, often in the same words, and adds some things and leaves others out.")]
            }
            if has("2Kgs"), has("Isa") { return [.plain("These chapters of 2 Kings and Isaiah tell the same events in almost the same words.")] }
            if has("2Kgs"), has("Jer") { return [.plain("2 Kings and Jeremiah tell the last days of Judah, often in the same words.")] }
            if has("2Chr"), has("Ezra") { return [.plain("Chronicles ends with the words that open Ezra: the decree of Cyrus that let the exiles go home.")] }
            if has("Deut") { return [.plain("In Deuteronomy, Moses looks back over the journey and retells these events to the people.")] }
            if has("Josh"), has("Judg") { return [.plain("Judges retells some events from the book of Joshua.")] }
            return [.plain("Two books tell the same events, often in the same words.")]
        case .song:
            if has("2Sam") { return [.plain("David’s song is kept twice: in 2 Samuel 22 and as Psalm 18, with small differences.")] }
            if has("1Chr") { return [.plain("When the ark is brought to Jerusalem, David gives a song of thanks (1 Chronicles 16:7) that matches parts of Psalms 105, 96 and 106.")] }
            return [.plain("Some songs, or parts of songs, appear twice in the book of Psalms, with small differences.")]
        case .list:
            if has("Gen"), has("1Chr") { return [.plain("1 Chronicles opens with family lists that follow Genesis, often shortened to the names alone.")] }
            if has("Ezra"), has("Neh") { return [.plain("Ezra and Nehemiah give the same list of those who came back from exile, with some differences in the numbers.")] }
            return [.plain("The same list is kept in two books, with some differences in the names.")]
        case .law:
            return [.plain("In Deuteronomy, Moses gives the law again to the next generation, at times with changes or reasons added.")]
        case .prophecy:
            return [.plain("The same prophecy is found in two books, in much the same words. Whether one prophet took it from the other, or both from an older prophecy, is not known.", unsure: differ)]
        case .letter:
            if has("Eph"), has("Col") { return [.plain("Ephesians and Colossians share much of their teaching and many of their words. Both send Tychicus with news, in the same words (Ephesians 6:21–22, Colossians 4:7–8).")] }
            if has("2Pet"), has("Jude") { return [.plain("2 Peter and Jude warn against false teachers in much the same words and pictures. Most think one writer used the other, but which came first is still discussed.", unsure: differ)] }
            if has("1Tim"), has("Titus") { return [.plain("The letters to Timothy and Titus give much the same list of what to look for in a church’s leaders.")] }
            if has("2John"), has("3John") { return [.plain("The two short letters from “the elder” open and close in much the same words.")] }
            return [.plain("Two letters say much the same, in many of the same words.")]
        }
    }
}
