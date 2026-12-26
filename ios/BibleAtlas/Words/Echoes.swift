// Echoes of a verse: the other verses that use the studied word together with more
// of its less common words. Mirrors web/src/data/echoes.ts and the part of
// web/src/ui/WordSky.tsx that names them.

import Foundation

enum Echoes {
    /// A word rarer than this (in fewer verses) counts whatever its kind.
    static let rare = 300
    /// A word in this many verses or more never counts, and is never studied.
    static let most = 1500
    /// The lowest score that makes an echo.
    static let threshold = 4.0

    struct Echo: Sendable {
        let verse: Int
        let score: Double
        /// The counted words this verse also holds, rarest first.
        let shared: [Int]
        /// The two of them that are named.
        let named: [Int]
        /// Readers have linked the two verses too.
        let isLinked: Bool
    }

    // MARK: What may count

    /// The first letter is a capital: a name.
    static func isProper(_ gloss: String) -> Bool { gloss.unicodeScalars.first { $0.properties.isAlphabetic && isLetter($0) }?.properties.generalCategory == .uppercaseLetter }

    private static func isLetter(_ s: Unicode.Scalar) -> Bool {
        switch s.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: true
        default: false
        }
    }

    /// Whether a code is Greek and of a part of speech with more after it: "N-NSM".
    private static func greekKind(_ g: String) -> String? {
        guard let dash = g.firstIndex(of: "-"), dash > g.startIndex, g[..<dash].allSatisfy({ ("A"..."Z").contains($0) }) else { return nil }
        return String(g[..<dash])
    }

    private static func parts(_ g: String) -> [[Character]] { g.dropFirst().split(separator: "/", omittingEmptySubsequences: false).map(Array.init) }
    private static func isNoun(_ p: [Character]) -> Bool { p.first == "N" || (p.first == "A" && !(p.count > 1 && (p[1] == "c" || p[1] == "o"))) }

    /// A noun or a verb, or in Hebrew an adjective that is not a number.
    static func isContent(_ g: String) -> Bool {
        if let k = greekKind(g) { return k == "N" || k == "V" }
        guard g.hasPrefix("H") || g.hasPrefix("A") else { return false }
        return parts(g).contains { isNoun($0) || $0.first == "V" }
    }

    private static func isNounOrAdjective(_ g: String) -> Bool {
        if let k = greekKind(g) { return k == "N" || k == "A" }
        guard g.hasPrefix("H") || g.hasPrefix("A") else { return false }
        let p = parts(g)
        return !p.contains { $0.first == "V" } && p.contains(where: isNoun)
    }

    /// The music and worship words of the psalms' headings, which stand in a psalm's first verse.
    private static let headings: Set<String> = ["H4210", "H5329", "H5058", "H7799", "H7892A", "H4609B"]

    /// Strong's codes named in a reading note: the other reading's words.
    private static func noteKeys(_ w: OriginalWord) -> [String] {
        (w.note?["v"] ?? "").matches(of: /[HG][0-9]{4}[A-Za-z]?/).map { String($0.0) }
    }

    /// The manuscripts differ in meaning here, and the other reading is not this same word.
    static func isDisputed(_ w: OriginalWord, _ keys: [String]) -> Bool {
        guard w.flags & 8 != 0 else { return false }
        guard let r = w.root else { return true }
        return !noteKeys(w).contains(keys[r])
    }

    /// A Hebrew ending that has a number of its own: grammar, not a word.
    private static func isAffix(_ k: String) -> Bool { k.hasPrefix("H9") && k.utf8.dropFirst(2).prefix(3).count { $0 >= 48 && $0 <= 57 } == 3 }

    /// The verse has the word in its main text, in a reading no manuscript disputes.
    static func holds(_ words: [OriginalWord], _ root: Int, _ keys: [String]) -> Bool {
        words.contains { $0.root == root && !$0.otherEditionsOnly && !isDisputed($0, keys) }
    }

    static func countable(_ words: [OriginalWord], _ keys: [String], opensPsalm: Bool) -> [OriginalWord] {
        words.filter { w in
            guard let k = w.root.map({ keys[$0] }) else { return !isDisputed(w, keys) }
            return !isDisputed(w, keys) && !isAffix(k) && !(opensPsalm && headings.contains(k))
        }
    }

    // MARK: Finding them

    /// The echoes of a verse by one of its words, best first; empty when the word is too common or there are none.
    static func of(_ verse: Int, root: Int, words row: [OriginalWord], in a: Atlas) -> [Echo] {
        let keys = a.lemmas.key
        guard holds(row, root, keys) else { return [] }
        let own = a.verses(withRoot: root)
        guard own.count < most else { return [] }
        let p = a.place(of: verse)
        let words = countable(row, keys, opensPsalm: a.books[p.book].osis == "Ps" && a.number(of: verse) == 1)

        var counted: [Int: [Int]] = [:], content: Set<Int> = []
        for w in words {
            guard let q = w.root, !w.otherEditionsOnly else { continue }
            if isContent(w.grammar) { content.insert(q) }
            // A word is in no more verses than it has uses; the commonest are not worth listing.
            guard q != root, counted[q] == nil, !isProper(a.lemmas.gloss[q]) else { continue }
            let vs = a.verses(withRoot: q)
            guard vs.count < most else { continue }
            if vs.count < rare || isContent(w.grammar) { counted[q] = vs }
        }
        var score: [Int: Double] = [:], shared: [Int: [Int]] = [:]
        for c in own where c != verse { score[c] = 0 }
        for q in counted.keys.sorted() {
            let vs = counted[q]!, weight = log(Double(a.n) / Double(vs.count))
            for c in vs {
                guard let s = score[c] else { continue }
                score[c] = s + weight
                shared[c, default: []].append(q)
            }
        }
        let isFirst = { (q: Int) in content.contains(q) && counted[q]!.count < rare }
        return score.filter { $0.value >= threshold }
            .sorted { ($1.value, a.rank[$1.key], $0.key) < ($0.value, a.rank[$0.key], $1.key) }
            .map { v, s in
                let all = shared[v]!.sorted { (counted[$0]!.count, $0) < (counted[$1]!.count, $1) }
                return Echo(verse: v, score: s, shared: all, named: Array((all.filter(isFirst) + all.filter { !isFirst($0) }).prefix(2)), isLinked: a.isLinked(verse, v))
            }
    }

    // MARK: How a shared word reads

    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }

    /// Cut from either end of a word's English in a verse: the original's own prefixes and endings, or English tense.
    private static let lead = set("""
        a according am an and are as at be been being but by did do does even for from had has have he her his i in into is it its let
        like may might must my nor o of oh on or our shall she should so that the their them then these they this those to upon was we
        were what when which who whom will with would you your
        """.replacingOccurrences(of: "\n", with: " "))
    private static let trail = set("a and be by for from her him his in is it its me my of on our the their them to toward towards us was were with you your")
    private static let irregular = Dictionary(uniqueKeysWithValues: """
        arose:arise ate:eat began:begin begun:begin bore:bear born:bear borne:bear bought:buy bound:bind brethren:brother broke:break
        broken:break brought:bring built:build calves:calf came:come caught:catch children:child chose:choose chosen:choose dealt:deal
        did:do done:do drank:drink drew:draw drawn:draw drunk:drink dug:dig dwelt:dwell eaten:eat fallen:fall fed:feed feet:foot fell:fall
        felt:feel fled:flee flew:fly forgave:forgive forgiven:forgive fought:fight found:find gave:give given:give gone:go grew:grow
        grown:grow heard:hear held:hold hid:hide hidden:hide hung:hang kept:keep knew:know known:know laid:lay lain:lie led:lead
        left:leave lives:life loaves:loaf lost:lose made:make men:man met:meet oxen:ox paid:pay ran:run risen:rise rode:ride rose:rise
        said:say sang:sing sank:sink sat:sit saw:see seen:see sent:send shook:shake slain:slay slept:sleep slew:slay smote:strike
        sold:sell sought:seek spoke:speak spoken:speak stole:steal stolen:steal stood:stand struck:strike sung:sing swore:swear
        sworn:swear taken:take taught:teach teeth:tooth thought:think threw:throw thrown:throw told:tell took:take tore:tear torn:tear
        went:go wept:weep wives:wife women:woman wore:wear written:write wrote:write
        """.split(whereSeparator: \.isWhitespace).map { p in
            let two = p.split(separator: ":")
            return (String(two[0]), String(two[1]))
        })

    /// A dictionary meaning without the source's own marks.
    static func plain(_ g: String) -> String {
        let t = (g.components(separatedBy: ": ").first ?? g)
            .replacing(/(\p{L})\([^)]*\)/.matchingSemantics(.unicodeScalar)) { $0.1 }
            .filter { !"()[]".contains($0) }
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return t.isEmpty ? g : t
    }

    /// How one verse puts a word: "they have surrounded me" is "surrounded".
    static func sense(_ raw: String) -> String {
        var t = raw.replacingOccurrences(of: "i<es>", with: "y")
            .replacing(/<[^>]*>/, with: " ")
            .filter { !"[]“”\"¶".contains($0) }
            .split { $0.isWhitespace || ",.;:!?·".contains($0) }.map(String.init)
        while let f = t.first, lead.contains(f.lowercased()) { t.removeFirst() }
        while let l = t.last, trail.contains(l.lowercased()) { t.removeLast() }
        return t.joined(separator: " ")
    }

    /// A word without its English ending, at least three letters of it kept.
    private static func stem(_ word: String) -> String {
        var t = irregular[word] ?? word
        for end in ["ies", "ied"] where t.hasSuffix(end) && t.dropLast(3).suffix(3).filter(\.isLetter).count == 3 { t = t.dropLast(3) + "y" }
        guard let end = ["ness", "ings", "ing", "ly", "ed", "es", "s"].first(where: t.hasSuffix), t.count - end.count >= 3 else { return t }
        return String(t.dropLast(end.count))
    }

    private static func stems(_ g: String) -> [String] {
        g.lowercased().split { !$0.isLetter }.map(String.init).filter { $0.count > 1 && !lead.contains($0) && !trail.contains($0) }.map(stem)
    }

    static func sameSense(_ a: String, _ b: String) -> Bool {
        let x = stems(a), y = stems(b)
        if x.isEmpty || y.isEmpty { return true }
        return y.contains { s in x.contains { t in s == t || (min(s.count, t.count) >= 3 && (s.hasPrefix(t) || t.hasPrefix(s))) } }
    }

    /// A shared word's meaning, and how this verse puts it when that is another sense.
    static func describe(_ dictionary: String, _ w: OriginalWord?, english: String?) -> (gloss: String, here: String?) {
        let both = dictionary.components(separatedBy: ": "), general = both[0], narrow = both.count > 1 ? both[1] : nil
        let gloss = plain(general)
        guard let w else { return (gloss, nil) }
        let here = sense(w.english)
        if here.isEmpty || sameSense(general, here) { return (gloss, nil) }
        if let narrow, !narrow.isEmpty, sameSense(narrow, here) {
            let s = plain(narrow)
            return (gloss.hasPrefix("to ") && !s.hasPrefix("to ") && !s.hasPrefix("be ") ? "to \(s)" : s, nil)
        }
        return (gloss, isNounOrAdjective(w.grammar) && !(english.map { !$0.isEmpty && sameSense(general, $0) } ?? false) ? here : nil)
    }

    /// The root stands in a verse only in a reading the manuscripts dispute.
    static func isDoubted(_ root: Int, in words: [OriginalWord], _ keys: [String]) -> Bool {
        let ws = words.filter { $0.root == root && !$0.otherEditionsOnly }
        return !ws.isEmpty && ws.allSatisfy { isDisputed($0, keys) }
    }
}

extension Atlas {
    /// Whether readers have linked two verses, in either direction.
    func isLinked(_ u: Int, _ v: Int) -> Bool {
        (Int(xOff[u])..<Int(xOff[u + 1])).contains { Int(xDst[$0]) == v && xVotes[$0] > 0 } || (Int(xOff[v])..<Int(xOff[v + 1])).contains { Int(xDst[$0]) == u && xVotes[$0] > 0 }
    }
}
