// A verse's words as the page sets them, and as the reader takes them away.

import Foundation

/// In place of the words of a verse the BSB leaves to a footnote (Matthew 17:21), as on the site.
let omittedVerse = "The BSB does not include this verse in its main text; some manuscripts add it."

/// One line of a verse of poetry.
struct SetLine: Equatable, Sendable {
    let kind: PoetryLine.Kind
    let gap: Bool
    let text: String
}

/// A verse cut into its lines. The starts are counted in UTF-16 units, as the
/// browser counts (poetry_lines.rs), so the cuts are made there too.
func setLines(_ text: String, _ lines: [PoetryLine]) -> [SetLine] {
    let units = text.utf16
    return lines.enumerated().map { i, l in
        let from = i == 0 ? 0 : l.start
        let to = i + 1 < lines.count ? lines[i + 1].start : units.count
        let a = units.index(units.startIndex, offsetBy: min(from, units.count))
        let b = units.index(units.startIndex, offsetBy: min(max(to, from), units.count))
        return SetLine(kind: l.kind, gap: l.gap, text: String(text[a..<b]))
    }
}

extension Atlas {
    func startsPsalm(_ v: Int) -> Bool { books[Int(verseBook[v])].osis == "Ps" && number(of: v) == 1 }

    /// What Copy and Share give: the words, where they are, and the translation.
    func quotation(_ v: Int) -> String { "\(bsb[v])\n\(label(v)) (BSB)" }

    /// The site at this verse.
    func address(_ v: Int) -> URL { URL(string: "https://everyversemap.com/#v=\(osis(v))&tab=connections")! }

    /// The site at a word or a theme: its full study.
    func address(root r: Int) -> URL { URL(string: "https://everyversemap.com/#w=\(lemmas.key[r])&tab=word")! }
    func address(theme j: Int) -> URL { URL(string: "https://everyversemap.com/#t=\(themes[j].id)&tab=themes")! }

    /// The words of a passage, its first verses when it is long.
    func words(_ v: Int, span: Int = 1) -> String {
        let text = bsb[v..<min(v + min(max(span, 1), 3), n)].filter { !$0.isEmpty }.joined(separator: " ")
        return text.isEmpty ? omittedVerse : text
    }
}
