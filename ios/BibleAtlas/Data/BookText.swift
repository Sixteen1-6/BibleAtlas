// A book's verses with their original words, from data/text/<book>.json.
// Mirrors web/src/data/text.ts. The English alone is in Atlas.bsb, at once.

import Foundation

struct OriginalWord: Sendable, Identifiable {
    /// Its place in the verse.
    let id: Int
    let text: String
    let translit: String
    /// The English of this word here.
    let english: String
    /// Index into Lemmas, or nil.
    let root: Int?
    let grammar: String
    let flags: Int
    /// What the source notes of the manuscripts here: the kind, the editions and its words, or nil.
    var note: [String: String]?
    /// The groups of English words it became.
    var partners: [Int] = []

    var isAramaic: Bool { flags & 1 != 0 }
    /// Only in other Greek editions, not the main text.
    var otherEditionsOnly: Bool { flags & 2 != 0 }
}

/// A line of poetry: where it starts in the verse's text (UTF-16 units), and how it is set.
struct PoetryLine: Sendable {
    enum Kind: Int, Sendable { case line = 1, indent, refrain, prose, title }
    let start: Int
    let kind: Kind
    /// A stanza gap comes before it.
    let gap: Bool
}

struct VerseText: Sendable {
    let english: String
    let words: [OriginalWord]
    let lines: [PoetryLine]
    /// The group of each English word, or -1.
    var partners: [Int] = []
}

struct BookText: Sendable {
    /// By chapter (from 0), then verse (from 0).
    let chapters: [[VerseText]]
}

actor TextStore {
    static let shared = TextStore()
    private var kept: [String: Task<BookText, Error>] = [:]
    private var order: [String] = []

    /// A book's text, kept in memory for the few books last read.
    func book(_ osis: String) async throws -> BookText {
        if let t = kept[osis] {
            order.removeAll { $0 == osis }
            order.append(osis)
            return try await t.value
        }
        let t = Task.detached(priority: .userInitiated) { try TextStore.read(osis) }
        kept[osis] = t
        order.append(osis)
        if order.count > 6 { kept[order.removeFirst()] = nil }
        do { return try await t.value } catch {
            kept[osis] = nil
            order.removeAll { $0 == osis }
            throw error
        }
    }

    private static func read(_ osis: String) throws -> BookText {
        let data = try Data(contentsOf: Atlas.folder.appendingPathComponent("text/\(osis).json"))
        guard let top = try JSONSerialization.jsonObject(with: data) as? [String: Any], let chapters = top["chapters"] as? [[[Any]]] else {
            throw AtlasError("text/\(osis).json could not be read")
        }
        let lines = top["lines"] as? [String: [[Int]]] ?? [:]
        return BookText(chapters: chapters.enumerated().map { c, verses in
            verses.enumerated().map { v, row in
                let words = (row.count > 1 ? row[1] as? [[Any]] : nil) ?? []
                let pairs = row.count > 2 ? row[2] as? [String: [Any]] : nil, became = pairs?["w"] ?? []
                return VerseText(
                    english: row.first as? String ?? "",
                    words: words.enumerated().compactMap { i, w in
                        guard w.count >= 6 else { return nil }
                        let root = w[3] as? Int ?? -1
                        return OriginalWord(id: i, text: w[0] as? String ?? "", translit: w[1] as? String ?? "", english: w[2] as? String ?? "", root: root >= 0 ? root : nil, grammar: w[4] as? String ?? "", flags: w[5] as? Int ?? 0, note: w.count > 6 ? w[6] as? [String: String] : nil,
                                            partners: (i < became.count ? became[i] as? Int ?? -1 : -1) >= 0 ? [became[i] as! Int] : ((i < became.count ? became[i] as? [[Any]] : nil) ?? []).compactMap { $0.last as? Int }.filter { $0 >= 0 })
                    },
                    lines: (lines["\(c + 1).\(v + 1)"] ?? []).compactMap { l in
                        guard l.count == 2, let kind = PoetryLine.Kind(rawValue: l[1] & 7) else { return nil }
                        return PoetryLine(start: l[0], kind: kind, gap: l[1] & 8 != 0)
                    },
                    partners: pairs?["e"] as? [Int] ?? []
                )
            }
        })
    }
}
