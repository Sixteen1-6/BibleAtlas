// Several verses in a row, learned as one. It is kept as the site keeps it
// (web/src/data/mine.ts), under the names of its first verse and its last:
// "Ps.23.1-Ps.23.6". It never leaves its chapter. One verse is a passage of one.

import Foundation

struct Passage: Hashable, Sendable {
    let verse: Int
    var span = 1

    var verses: Range<Int> { verse..<(verse + span) }
}

extension Atlas {
    func osis(_ p: Passage) -> String { p.span > 1 ? "\(osis(p.verse))-\(osis(p.verse + p.span - 1))" : osis(p.verse) }

    func label(_ p: Passage) -> String { label(p.verse, span: p.span) }

    /// The verses of a kept name, or nil when there are none such.
    func passage(named id: String) -> Passage? {
        let ends = id.split(separator: "-", omittingEmptySubsequences: false)
        guard (1...2).contains(ends.count), let from = verse(named: String(ends[0])), let to = verse(named: String(ends.last!)), to >= from, place(of: from) == place(of: to) else { return nil }
        return Passage(verse: from, span: to - from + 1)
    }

    /// The verse or verses a whole line names as the app writes them: "Psalm 23:1–6".
    func passage(labeled s: String) -> Passage? {
        let ends = s.split(separator: "–", omittingEmptySubsequences: false)
        guard let from = verse(labeled: String(ends[0])) else { return nil }
        guard ends.count > 1 else { return Passage(verse: from) }
        let p = place(of: from)
        guard ends.count == 2, let n = Int(ends[1]), n > number(of: from), n <= books[p.book].chapters[p.chapter - 1] else { return nil }
        return Passage(verse: from, span: n - number(of: from) + 1)
    }
}

/// Which kept verses are part of which kept passage, by their names alone.
extension MineKept {
    private struct Reach {
        let chapter: Substring, from: Int, to: Int

        init?(_ id: String) {
            let ends = id.split(separator: "-")
            guard let first = ends.first, let last = ends.last, let dot = first.lastIndex(of: "."), let end = last.lastIndex(of: "."),
                  let from = Int(first[first.index(after: dot)...]), let to = Int(last[last.index(after: end)...]) else { return nil }
            chapter = first[..<dot]
            self.from = from
            self.to = to
        }

        var span: Int { to - from }
        func holds(_ other: Reach) -> Bool { chapter == other.chapter && from <= other.from && other.to <= to && span > other.span }
    }

    /// The kept passage a verse or a shorter passage is part of, if there is one: one already
    /// said in full before one still being learned, and then the longest.
    func whole(of id: String) -> String? {
        guard let me = Reach(id) else { return nil }
        let all = learning.keys.compactMap { id in id.contains("-") ? Reach(id).map { (id: id, reach: $0) } : nil }.filter { $0.reach.holds(me) }.sorted { ($1.reach.span, $0.id) < ($0.reach.span, $1.id) }.map(\.id)
        return all.first { learning[$0]!.step > 0 } ?? all.first
    }

    /// The passage that brings a kept verse back in its place. The verse keeps its own days,
    /// and comes back by itself again if the passage is taken out.
    func cover(of id: String) -> String? { whole(of: id).flatMap { learning[$0]!.step > 0 ? $0 : nil } }
}

extension ByHeart {
    /// The words of a passage with their lines, or as plain words where those cannot be read.
    @MainActor static func load(_ p: Passage, _ atlas: Atlas) async -> ByHeart {
        let place = atlas.place(of: p.verse), book = try? await TextStore.shared.book(atlas.books[place.book].osis)
        let all = p.verses.map { v in
            let n = atlas.number(of: v)
            return (number: n, cut: ByHeart(atlas.bsb[v], book?.chapters[place.chapter - 1][n - 1].lines ?? []))
        }
        return all.count == 1 ? all[0].cut : ByHeart(all)
    }
}
