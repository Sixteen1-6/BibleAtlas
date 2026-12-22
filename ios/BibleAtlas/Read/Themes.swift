// A verse's themes: the rule of web/src/data/themes.ts and thread.ts at the
// site's Simple level, tested against it.
//
// A theme's verses are those whose main-edition words include one of its
// words, less those holding a skipWith word. A verse's own themes come with
// the one most of its strongest links share first, then the rarer.

import Foundation

final class ThemeIndex: Sendable {
    let atlas: Atlas
    /// Each theme's verses, in Bible order.
    let verses: [[Int]]
    /// Themes of verse v: theme[off[v]..<off[v + 1]], in the order of themes.json.
    private let off: [Int]
    private let theme: [Int]
    private let rule: Rule

    private struct Rule: Decodable, Sendable {
        /// Fewest votes a link needs, and how many of the strongest are read.
        let votes: Int
        let top: Int
    }
    private struct Rules: Decodable { let themeLinks: Rule? }

    @MainActor private static var made: Task<ThemeIndex, Never>?

    /// Built once, away from the main thread.
    @MainActor static func of(_ atlas: Atlas) async -> ThemeIndex {
        if let made { return await made.value }
        let t = Task.detached(priority: .userInitiated) { ThemeIndex(atlas) }
        made = t
        return await t.value
    }

    init(_ atlas: Atlas) {
        self.atlas = atlas
        let sets = atlas.themes.map { t -> [Int] in
            var mask = [Bool](repeating: false, count: atlas.n)
            for r in t.roots { for v in atlas.verses(withRoot: r) { mask[v] = true } }
            for r in t.skipWith ?? [] { for v in atlas.verses(withRoot: r) { mask[v] = false } }
            return mask.indices.filter { mask[$0] }
        }
        var off = [Int](repeating: 0, count: atlas.n + 1)
        for set in sets { for v in set { off[v + 1] += 1 } }
        for v in 0..<atlas.n { off[v + 1] += off[v] }
        var next = off
        var theme = [Int](repeating: 0, count: off[atlas.n])
        for (j, set) in sets.enumerated() {
            for v in set {
                theme[next[v]] = j
                next[v] += 1
            }
        }
        verses = sets
        self.off = off
        self.theme = theme
        let meta = try? Data(contentsOf: Atlas.folder.appendingPathComponent("meta.json"))
        rule = meta.flatMap { try? JSONDecoder().decode(Rules.self, from: $0).themeLinks } ?? Rule(votes: 3, top: 10)
    }

    private func has(_ v: Int, _ j: Int) -> Bool { theme[off[v]..<off[v + 1]].contains(j) }

    /// The themes the verse's own words carry, as indices into Atlas.themes.
    /// Broad words, which the site keeps for its Study level, are left out.
    func themes(of v: Int, links: [Link]) -> [Int] {
        let own = theme[off[v]..<off[v + 1]].filter { atlas.themes[$0].level != "study" }
        guard own.count > 1 else { return Array(own) }
        let strongest = links.filter { $0.votes >= rule.votes }.prefix(rule.top)
        return own
            .map { j in (j, strongest.filter { has($0.verse, j) }.count) }
            .sorted { p, q in (q.1, verses[p.0].count, p.0) < (p.1, verses[q.0].count, q.0) }
            .map(\.0)
    }
}

/// What a verse's page shows beside its words.
struct VerseFacts: Sendable {
    let links: [Link]
    let themes: [Int]

    static func of(_ v: Int, in atlas: Atlas) async -> VerseFacts {
        let index = await ThemeIndex.of(atlas)
        return await Task.detached(priority: .userInitiated) {
            let links = atlas.links(of: v)
            return VerseFacts(links: links, themes: index.themes(of: v, links: links))
        }.value
    }
}
