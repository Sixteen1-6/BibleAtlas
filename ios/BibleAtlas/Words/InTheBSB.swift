// Which words of the BSB's English an original word became. Mirrors
// web/src/data/align.ts and web/src/ui/Pairs.tsx.

import SwiftUI

enum InTheBSB {
    /// The English words of a verse, as the source counts them: letters and digits, joined
    /// over an apostrophe or a hyphen with a letter or a digit on both sides.
    static func words(_ s: String) -> [Range<String.Index>] {
        let u = s.unicodeScalars
        func isLetter(_ c: Unicode.Scalar) -> Bool {
            switch c.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber, .letterNumber, .otherNumber: true
            default: false
            }
        }
        var out: [Range<String.Index>] = [], i = u.startIndex
        while i < u.endIndex {
            guard isLetter(u[i]) else {
                i = u.index(after: i)
                continue
            }
            let start = i
            while i < u.endIndex {
                if isLetter(u[i]) { i = u.index(after: i) } else {
                    let next = u.index(after: i)
                    guard ["'", "’", "-"].contains(u[i]), next < u.endIndex, isLetter(u[next]) else { break }
                    i = next
                }
            }
            out.append(start..<i)
        }
        return out
    }

    /// The parts of a verse's English that these of its words became, neighbors joined.
    static func parts(of words: [OriginalWord], in verse: VerseText) -> [Range<String.Index>] {
        let groups = Set(words.flatMap(\.partners))
        guard !groups.isEmpty else { return [] }
        var out: [Range<String.Index>] = [], last = -2
        for (i, r) in Self.words(verse.english).enumerated() where i < verse.partners.count && groups.contains(verse.partners[i]) {
            if last == i - 1, let l = out.last { out[out.count - 1] = l.lowerBound..<r.upperBound } else { out.append(r) }
            last = i
        }
        return out
    }

    /// A verse with those parts of it lit. No letter changes its width, so nothing moves when they light up.
    static func lit(_ s: String, _ parts: [Range<String.Index>]) -> AttributedString {
        var out = AttributedString(), at = s.startIndex
        for p in parts where p.lowerBound >= at {
            out += AttributedString(s[at..<p.lowerBound])
            var w = AttributedString(s[p])
            w.foregroundColor = Color.accentColor
            w.underlineStyle = .single
            out += w
            at = p.upperBound
        }
        return out + AttributedString(s[at...])
    }

    static func credit(isGreek: Bool) -> String {
        "The words lit in the BSB: links made by hand by \(isGreek ? "the Berean Bible team" : "BiblioNexus"), published by Clear Bible / Biblica (CC BY 4.0)."
    }
}
