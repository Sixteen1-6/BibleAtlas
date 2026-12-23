// Grammar codes in plain English, as web/src/data/morph.ts has them.
// Hebrew and Aramaic: the codes of STEPBible's TAHOT, such as "HVqp3ms".
// Greek: the codes of its TAGNT, such as "V-AAI-3S".

import Foundation

enum Morph {
    private typealias Names = [Character: String]

    private static let hebrewStem: Names = [
        "q": "Qal", "N": "Niphal", "p": "Piel", "P": "Pual", "h": "Hiphil", "H": "Hophal", "t": "Hithpael", "o": "Polel", "O": "Polal",
        "r": "Hithpolel", "m": "Poel", "M": "Poal", "k": "Palel", "K": "Pulal", "Q": "Qal passive", "l": "Pilpel", "L": "Polpal",
        "f": "Hithpalpel", "D": "Nithpael", "j": "Pealal", "i": "Pilel", "u": "Hothpaal", "c": "Tiphil", "v": "Hishtaphel",
        "w": "Nithpalel", "y": "Nithpoel", "z": "Hithpoel",
    ]
    private static let aramaicStem: Names = [
        "q": "Peal", "Q": "Peil", "u": "Hithpeel", "p": "Pael", "P": "Ithpaal", "M": "Hithpaal", "a": "Aphel", "h": "Haphel", "s": "Saphel",
        "e": "Shaphel", "H": "Hophal", "i": "Ithpeel", "t": "Hishtaphel", "v": "Ishtaphel", "w": "Hithaphel", "o": "Polel", "z": "Ithpoel",
        "r": "Hithpolel", "f": "Hithpalpel", "b": "Hephal", "c": "Tiphel", "m": "Poel", "l": "Palpel", "L": "Ithpalpel", "O": "Ithpolel",
        "G": "Ittaphal",
    ]
    private static let verbForm: Names = [
        "p": "perfect", "q": "sequential perfect", "i": "imperfect", "w": "sequential imperfect", "h": "cohortative", "j": "jussive",
        "v": "imperative", "r": "active participle", "s": "passive participle", "a": "infinitive absolute", "c": "infinitive construct",
        "u": "imperfect with plain \"and\" (not sequential)",
    ]
    private static let person: Names = ["1": "1st person", "2": "2nd person", "3": "3rd person"]
    private static let gender: Names = ["m": "masculine", "f": "feminine", "b": "both genders", "c": "common gender", "n": "neuter"]
    private static let number: Names = ["s": "singular", "p": "plural", "d": "dual"]
    private static let state: Names = ["a": "absolute", "c": "construct", "d": "determined"]

    /// Words the source tags as numbers ("Ac") though they are adverbs or
    /// prepositions, such as אַחַר, after. Their forms say no word class.
    static let notNumbers: Set<String> = [
        "H0310A", "H0383", "H0996G", "H0996H", "H1004A", "H1107", "H1157", "H2270", "H2962", "H3426", "H3520A",
        "H3795", "H3966", "H4295", "H4605", "H5048", "H5227", "H5750", "H6941", "H7317", "H7946", "H8602A",
    ]

    private static func at(_ s: [Character], _ i: Int, _ names: Names) -> String? { s.indices.contains(i) ? names[s[i]] : nil }

    /// Person, gender and number from `i` on; the person may be missing.
    private static func pgn(_ s: [Character], _ i: Int) -> [String] {
        let p = at(s, i, person), j = p == nil ? i - 1 : i
        return [p, at(s, j + 1, gender), at(s, j + 2, number)].compactMap { $0 }
    }

    private static func hebrew(_ seg: [Character], aramaic: Bool, root: String?) -> String {
        let t = seg[0], rest = Array(seg.dropFirst()), first = rest.first
        func noun(_ kind: String?) -> String { [kind, at(rest, 1, gender), at(rest, 2, number), at(rest, 3, state)].compactMap { $0 }.joined(separator: ", ") }
        func named(_ kinds: Names, _ other: String) -> String { first.flatMap { kinds[$0] } ?? other }
        if t == "A" || t == "N", first == "c", let root, notNumbers.contains(root) { return noun(nil) }
        switch t {
        case "A": return noun(named(["a": "adjective", "c": "number", "g": "gentilic adjective", "o": "ordinal number"], "adjective"))
        case "C": return "conjunction"
        case "c": return "conjunction (vav)"
        case "D": return "adverb"
        case "N": return first == "p" ? "proper name" : noun(named(["g": "gentilic noun"], "noun"))
        case "P":
            let kind = named(["d": "demonstrative pronoun", "f": "indefinite pronoun", "i": "interrogative pronoun", "p": "personal pronoun", "r": "relative pronoun"], "pronoun")
            return ([kind] + pgn(rest, 1)).joined(separator: ", ")
        case "R": return first == "d" ? "preposition with article" : "preposition"
        case "S":
            if first == "d" { return "directional ending" }
            if first == "h" || first == "n" { return "paragogic ending" }
            return (["pronoun suffix"] + pgn(rest, 1)).joined(separator: ", ")
        case "T":
            // Aramaic writes "the" as an ending, which TAHOT tags "Ta".
            if aramaic, first == "a" { return "definite article (the ending ־א)" }
            return named(["a": "affirmation particle", "d": "definite article", "e": "exhortation particle", "i": "interrogative particle", "j": "interjection",
                          "m": "demonstrative particle", "n": "negative particle", "o": "object marker", "r": "relative particle"], "particle")
        case "V":
            let stem = named(aramaic ? aramaicStem : hebrewStem, "verb")
            let kind = rest.count > 1 ? rest[1] : nil, hasPerson = at(rest, 2, person) != nil
            // Only a Qal (Peal) participle is plainly active; a Niphal one is passive.
            let form = kind == "c" && hasPerson ? "cohortative" : kind == "r" && first != "q" ? "participle" : kind.flatMap { verbForm[$0] } ?? ""
            var parts = ["verb, \(stem)\(form.isEmpty ? "" : " " + form)"]
            if kind == "r" || kind == "s" {
                parts += [at(rest, 2, gender), at(rest, 3, number), at(rest, 4, state)].compactMap { $0 }
            } else if kind != "a", kind != "c" || hasPerson {
                parts += pgn(rest, 2)
            }
            return parts.joined(separator: ", ")
        default: return String(seg)
        }
    }

    private static let greekCase: Names = ["N": "nominative", "G": "genitive", "D": "dative", "A": "accusative", "V": "vocative"]
    private static let greekNumber: Names = ["S": "singular", "P": "plural"]
    private static let greekGender: Names = ["M": "masculine", "F": "feminine", "N": "neuter"]
    private static let owner = ["1S": "my", "1P": "our", "2S": "your (one person)", "2P": "your (more than one)"]
    private static let tense: Names = ["P": "present", "I": "imperfect", "F": "future", "A": "aorist", "R": "perfect", "L": "pluperfect", "X": "no tense stated"]
    private static let voice: Names = ["A": "active", "M": "middle", "P": "passive", "E": "middle or passive", "D": "middle deponent", "O": "passive deponent", "N": "middle or passive deponent"]
    private static let mood: Names = ["I": "indicative", "S": "subjunctive", "O": "optative", "M": "imperative", "N": "infinitive", "P": "participle", "R": "imperative participle"]
    private static let kinds = [
        "A": "adjective", "C": "reciprocal pronoun", "CONJ": "conjunction", "COND": "conditional", "D": "demonstrative pronoun", "F": "reflexive pronoun",
        "I": "interrogative pronoun", "K": "correlative pronoun", "N": "noun", "P": "personal pronoun", "PREP": "preposition", "PRT": "particle",
        "Q": "correlative pronoun", "R": "relative pronoun", "S": "possessive pronoun", "T": "article", "X": "indefinite pronoun", "ADV": "adverb",
        "INJ": "interjection", "HEB": "Hebrew word", "ARAM": "Aramaic word", "V": "verb",
    ]

    /// Case, number and gender.
    private static func cng(_ s: ArraySlice<Character>) -> [String] {
        let s = Array(s)
        return [at(s, 0, greekCase), at(s, 1, greekNumber), at(s, 2, greekGender)].compactMap { $0 }
    }

    /// Whether a code has these kinds of letters in this order, and no more. The last may be left out.
    private static func fits(_ x: [Character], _ kinds: [String], last: String? = nil) -> Bool {
        guard x.count == kinds.count || (last != nil && x.count == kinds.count + 1) else { return false }
        return zip(x, kinds + (last.map { [$0] } ?? [])).allSatisfy { $1.contains($0) }
    }

    private static func greek(_ code: String) -> String {
        let p = code.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        let part = { (i: Int) in p.count > i && !p[i].isEmpty ? Array(p[i]) : nil }
        let name = kinds[p[0]] ?? code
        if p[0] == "V", let a = part(1) {
            let second = a.first == "2", t = second ? Array(a.dropFirst()) : a
            let when = (second ? "2nd " : "") + (at(t, 0, tense) ?? "")
            var parts = ["verb, " + [when, at(t, 1, voice) ?? "", at(t, 2, mood) ?? ""].filter { !$0.isEmpty }.joined(separator: " ")]
            if let b = part(2) {
                if let who = at(b, 0, person) { parts += [who] + [at(b, 1, greekNumber)].compactMap { $0 } } else { parts += cng(b[...]) }
            }
            return parts.joined(separator: ", ")
        }
        let who = "123", num = "SP", cases = "NGDAV", gen = "MFN"
        var parts = [name]
        for x in [part(1), part(2), part(3)].compactMap({ $0 }) {
            if fits(x, [who, num]) { parts += [person[x[0]]!, greekNumber[x[1]]!] }
            else if fits(x, [who, num, cases, num], last: gen) { parts += [owner[String(x[..<2])] ?? ""] + cng(x[2...]) }
            else if fits(x, [who, cases, num], last: gen) { parts += [person[x[0]]!] + cng(x[1...]) }
            else if fits(x, [cases, num], last: gen) { parts += cng(x[...]) }
            else if x == ["P"] { parts[0] = "proper name" }
            else if let more = ["C": "comparative", "S": "superlative", "L": "place", "T": "title"][String(x)] { parts.append(more) }
        }
        return parts.joined(separator: ", ")
    }

    /// A grammar code in plain words. `language` is the word's letter (H, A or G), for the
    /// code alone does not tell; `root` is its number, for words the source mislabels.
    static func describe(_ code: String, _ language: Character, root: String? = nil) -> String {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines)
        if c.isEmpty { return "" }
        if language != "G" {
            let segs = c.dropFirst().split(separator: "/").map(Array.init)
            return segs.enumerated().map { i, s in
                // "Rd" before a pronoun ending is a preposition: the article cannot take one.
                s == ["R", "d"] && i + 1 < segs.count && segs[i + 1].first == "S" ? "preposition" : hebrew(s, aramaic: c.first == "A", root: root)
            }.joined(separator: " + ")
        }
        // Two words run together: "CONJ + G1565=D".
        return c.components(separatedBy: " + ").map { part in greek(part.contains("=") ? part.components(separatedBy: "=")[1] : part) }.joined(separator: " + ")
    }

    /// The pronoun a Hebrew word's ending adds ("his", "him"), or "" (ending in WordStudy.tsx).
    static func ending(_ code: String, root: String, english: String) -> String {
        let segs = code.dropFirst().split(separator: "/", omittingEmptySubsequences: false).map(Array.init)
        guard let i = segs.firstIndex(where: { $0.starts(with: ["S", "p"]) }), i >= 1, segs[i].count > 4 else { return "" }
        let s = segs[i], k = String([s[2], s[4]]), f = s[3] == "f", host = segs[i - 1]
        let own = ["1s": "my", "2s": "your", "3s": f ? "her/its" : "his/its", "1p": "our", "2p": "your", "3p": "their"]
        let object = ["1s": "me", "2s": "you", "3s": f ? "her/it" : "him/it", "1p": "us", "2p": "you", "3p": "them"]
        // A finite verb or a preposition takes the pronoun as its object; a noun,
        // adjective or participle as its owner ("my shepherd").
        if host.first == "R" || (host.first == "V" && host.count > 2 && "pqiwuhjv".contains(host[2])) { return object[k] ?? "" }
        let free = host.first == "V" || host.first == "T" || host.first == "D" || notNumbers.contains(root) || root == "H0369"
        if !free { return own[k] ?? "" }
        // An infinitive, or a word like "he is not", can take it either way: the verse's own English says which.
        let all = [
            "1s": ["my", "me", "i"], "2s": ["your", "you"], "3s": f ? ["her", "she", "its", "it"] : ["his", "him", "he", "its", "it"],
            "1p": ["our", "us", "we"], "2p": ["your", "you"], "3p": ["their", "them", "they"],
        ][k] ?? []
        if let said = english.lowercased().split(whereSeparator: { !("a"..."z").contains($0) }).map(String.init).first(where: all.contains) { return said == "i" ? "I" : said }
        return all.filter { !["i", "its", "it"].contains($0) }.joined(separator: "/")
    }
}
