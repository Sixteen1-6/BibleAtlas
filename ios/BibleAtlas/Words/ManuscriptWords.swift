// What the source's codes say about manuscripts and editions, as
// web/src/data/variants.ts puts it.

import Foundation

struct ManuscriptWords: Sendable, Equatable {
    /// One sentence.
    let summary: String
    /// The editions or sources that have this word as it is printed.
    let witnesses: [String]
    /// The difference changes the meaning, and not only the spelling or the order.
    let isSignificant: Bool
    /// The other reading, as the source writes it.
    var note: String?

    private static let editions = [
        "NA28": "Nestle-Aland 28th edition", "NA27": "Nestle-Aland 27th edition", "Tyn": "Tyndale House Greek New Testament",
        "SBL": "SBL Greek New Testament", "WH": "Westcott and Hort (1881)", "Treg": "Tregelles (1879)",
        "TR": "Textus Receptus (Scrivener 1894), the Greek behind the KJV", "Byz": "Byzantine text (Robinson-Pierpont 2005)",
    ]
    private static let families: [Character: String] = [
        "N": "the Nestle-Aland text used by most modern translations", "K": "the Textus Receptus used by the KJV", "O": "other major editions",
    ]
    private static let hebrew: [Character: String] = [
        "L": "the Leningrad Codex", "Q": "the Qere (the scribes’ marginal reading)", "K": "the Ketiv (the consonants as written)",
        "R": "text restored from a parallel passage", "X": "text reconstructed from the Greek Septuagint", "A": "the Aleppo Codex",
        "B": "Biblia Hebraica Stuttgartensia", "C": "the Cairo Codex", "D": "a Dead Sea Scroll or other Judean Desert manuscript",
        "E": "a scholarly emendation", "F": "a different word division or pointing", "H": "the Ben Chaim Rabbinic Bible",
        "P": "different punctuation in major manuscripts", "S": "scribal traditions", "V": "another ancient version",
    ]

    /// The letters of a kind, those in brackets apart, each once and in capitals.
    private static func split(_ kind: String) -> (outside: [Character], inside: [Character]) {
        var out: [Character] = [], inner: [Character] = [], depth = 0
        for c in kind {
            if c == "(" { depth += 1 } else if c == ")" { depth -= 1 } else if c.isASCII, c.isLetter {
                let u = Character(c.uppercased())
                if depth > 0 { if !inner.contains(u) { inner.append(u) } } else if !out.contains(u) { out.append(u) }
            }
        }
        return (out, inner)
    }

    private static func capital(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    /// Nil when nothing is said of the word. `isGreek` is of the word itself.
    init?(_ w: OriginalWord, isGreek: Bool) {
        guard w.flags & 4 != 0, let n = w.note, let kind = n["k"] else { return nil }
        self.init(kind: kind, editions: n["e"], isGreek: isGreek, isSignificant: w.flags & 8 != 0)
        note = n["v"].map { Self.plain($0, isGreek: isGreek) }
    }

    init(kind: String, editions e: String?, isGreek: Bool, isSignificant: Bool) {
        let (outside, inside) = Self.split(kind)
        self.isSignificant = isSignificant
        let joined = { (cs: [Character], names: [Character: String]) in cs.compactMap { names[$0] }.joined(separator: " and ") }
        var s: String
        if isGreek {
            let listed = (e ?? "").split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            witnesses = listed.map { Self.editions[$0] ?? $0 }
            let present = outside.filter { Self.families[$0] != nil }, varies = inside.filter { Self.families[$0] != nil }
            let absent = (["N", "K", "O"] as [Character]).filter { !outside.contains($0) && !inside.contains($0) }
            let kjv = present.contains("K") ? "has it" : varies.contains("K") ? "has it in a different form" : "does not have it"
            // Why the first two are said so is told in variants.ts.
            if !present.contains("N"), listed.contains("NA27") {
                s = "Nestle-Aland prints this word in double brackets [[ ]], which its editors use for very early passages they judge were not part of the original text. The Greek text behind the KJV \(kjv)."
            } else if !present.contains("N"), listed.contains("NA28") {
                s = "STEPBible’s data lists this word in Nestle-Aland’s 28th edition but not the 27th. The Greek text behind the KJV \(kjv)."
            } else if !present.contains("N") {
                s = "This word is not in \(Self.families["N"]!). It comes from \(joined(present, Self.families))."
            } else if !absent.isEmpty {
                s = "This word is missing from \(joined(absent, Self.families))."
            } else if !varies.isEmpty {
                s = "\(joined(varies, Self.families)) \(isSignificant ? "has a different word here" : "spells or orders this word differently")."
            } else { s = "The editions agree on this word." }
        } else {
            witnesses = outside.compactMap { Self.hebrew[$0] }
            let differ = joined(inside, Self.hebrew)
            switch outside.first ?? "L" {
            case "Q": s = "Read as the Qere, the scribes’ marginal correction. The written consonants (Ketiv) \(isSignificant ? "give a different word" : "differ only in spelling")."
            case "X": s = "Not in the Leningrad Codex; reconstructed from the Greek Septuagint, as in the BHS apparatus."
            case "R": s = "Missing from the Leningrad Codex and restored from a parallel passage."
            default: s = differ.isEmpty ? "From the Leningrad Codex." : "\(differ) \(isSignificant ? "has a different reading here" : "differs only slightly here")."
            }
        }
        summary = Self.capital(s)
    }

    private static let codes = try! NSRegularExpression(pattern: "\\s*\\([HG][0-9]{4}[A-Za-z]?=[^)]*\\)")
    private static let letters = try! NSRegularExpression(pattern: "(^|[;¦]\\s*)([A-Z])=\\s*")

    /// `D= ka.'a.Ru (כָּ֝אֲרוּ) "they dug"` in plain words, without its tagging codes (describeVariantNote).
    static func plain(_ note: String, isGreek: Bool) -> String {
        var s = codes.stringByReplacingMatches(in: note, range: NSRange(location: 0, length: note.utf16.count), withTemplate: "")
        if isGreek { return s }
        for m in letters.matches(in: s, range: NSRange(location: 0, length: s.utf16.count)).reversed() {
            guard let all = Range(m.range, in: s), let pre = Range(m.range(at: 1), in: s), let l = Range(m.range(at: 2), in: s), let from = hebrew[s[l].first!] else { continue }
            s.replaceSubrange(all, with: "\(s[pre])In \(from): ")
        }
        return s
    }
}
