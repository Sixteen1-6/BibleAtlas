// Where the study notes, the customs and the old dictionaries come from.

import Foundation

enum StudyPacks {
    static let notes = NotePacks("study/notes"), customs = NotePacks("study/customs"), dictionary = NotePacks("study/dictionary"), words = NotePacks("study/words")

    /// A small list that is in the app as it is.
    static func list(_ name: String) throws -> [String: Any] {
        let data = try Data(contentsOf: Atlas.folder.appendingPathComponent("extras/\(name)"))
        guard let top = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw AtlasError("\(name) could not be read") }
        return top
    }
}

enum StudyLine {
    /// "In Bible times: Feet Washing and 2 more": up to three names, while the line stays
    /// short, as customs.extra.tsx and dictionary.extra.tsx write it. Nil when not one name fits.
    static func naming(_ lead: String, _ names: [String]) -> String? {
        func line(_ shown: Int) -> String {
            let rest = names.count - shown
            return "\(lead): \(names.prefix(shown).joined(separator: ", "))\(rest > 0 ? " and \(rest) more" : "")"
        }
        var shown = 0
        while shown < min(3, names.count), line(shown + 1).utf16.count <= 64 { shown += 1 }
        return shown == 0 ? nil : line(shown)
    }
}
