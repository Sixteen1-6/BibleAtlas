// What the word studies read: every form of a word and its family, its dictionary
// entry, its life outside the Bible and the handbook article on the thing it names.
// Mirrors web/src/data/forms.ts, lex.ts and world.ts, out of the packs of
// scripts/copy-data.sh.

import Foundation

/// A word to study, and where it was tapped, if it was tapped in a verse.
struct WordAt: Hashable, Codable, Sendable {
    let root: Int
    var verse: Int?
    /// Its place in the verse.
    var pos: Int?
}

/// Words of a dictionary or a handbook, plain or set strong or sloping. Those that name a verse open it.
struct WordRun: Sendable, Equatable {
    let text: String
    var strong = false
    var sloping = false
    var verse: Int?

    init(_ text: String, strong: Bool = false, sloping: Bool = false, verse: Int? = nil) {
        self.text = text
        self.strong = strong
        self.sloping = sloping
        self.verse = verse
    }

    /// One of the site's segments: its text, its style bits and the verse, or -1.
    init?(_ row: Any) {
        guard let r = row as? [Any], r.count >= 3, let text = r[0] as? String, let style = r[1] as? Int, let v = r[2] as? Int else { return nil }
        self.init(text, strong: style & 1 != 0, sloping: style & 2 != 0, verse: v >= 0 ? v : nil)
    }

    /// A line of its own ends a paragraph.
    var isBreak: Bool { text == "\n" && verse == nil }

    static func paragraphs(_ runs: [WordRun]) -> [[WordRun]] {
        runs.split(whereSeparator: \.isBreak).map(Array.init)
    }
}

struct WordForms: Sendable {
    struct Form: Sendable {
        let spelling: String
        let grammar: String
        let count: Int
        /// Other spellings of the same form.
        let also: [String]
    }

    /// How a relative is tied to the word.
    enum Tie: String, Sendable {
        case form = "f", parent = "p", child = "c", sibling = "s", aramaic = "a", sense = "n"

        /// In plain words (relation in web/src/data/forms.ts). `other` is the relative's language letter.
        func words(_ other: Character) -> String {
            switch self {
            case .form: "another form of the same word"
            case .parent: "the word it comes from"
            case .child: "comes from it"
            case .sibling: "shares its root"
            case .aramaic: other == "A" ? "the same word in Aramaic" : "the same word in Hebrew"
            case .sense: "same word, another sense"
            }
        }
    }

    struct Relative: Sendable {
        let root: Int
        let tie: Tie
        /// The root that heads its dictionary word: the senses of one word share it.
        let head: Int
    }

    /// Most used first.
    let forms: [Form]
    /// Which form each use of the word is, in the order of its verses, or -1. Nil when there is one form.
    let uses: [Int]?
    let family: [Relative]
}

struct WordEntry: Sendable {
    /// The dictionary's own code for the kind of word, such as "N-M".
    let kind: String
    /// "tbesg" or "tbesh".
    let source: String
    let runs: [WordRun]
}

/// A word in its world: Greek writers outside the Bible, and the handbooks of the things it names.
struct WordWorld: Sendable {
    struct Sense: Sendable {
        let gloss: String
        let century: String
        /// The writer, or "" where the dictionary names none.
        let writer: String
        let papyri: Bool
        let inscription: Bool

        static func cited(_ writer: String, _ century: String) -> String { writer.isEmpty ? century : "\(writer), \(century)" }
        var cited: String { Self.cited(writer, century) }
    }

    /// A handbook article tied to the word.
    struct Tie: Sendable, Equatable {
        let entry: Int
        /// It cites at least half of the word's verses; otherwise it is about it only in those it cites.
        let isGeneral: Bool
        let verses: [Int]
    }

    let senses: [Sense]
    let earliest: (century: String, writer: String)?
    let papyri: Bool
    let inscriptions: Bool
    /// The dictionary's entry says nothing of what this word meant outside: a word of
    /// grammar, or a related word's entry in its place.
    let isLeftOut: Bool
    let ties: [Tie]

    /// Whether there is a line "Outside the Bible" (hasLsj in WordWorld.tsx).
    var isOutside: Bool { !isLeftOut && (!senses.isEmpty || earliest != nil) }

    /// The earliest example, unless the first line has already said it.
    var early: String? {
        guard let e = earliest, let top = senses.first, e.century != top.century || e.writer != top.writer else { return nil }
        return Sense.cited(e.writer, e.century)
    }

    /// The first line: “love”, Philodemus, 1st century BC.
    var outside: String {
        if let top = senses.first { return "“\(top.gloss)”, \(top.cited)" }
        return "earliest example in LSJ: \(earliest.map { Sense.cited($0.writer, $0.century) } ?? "")"
    }

    /// The articles a study shows, as entriesFor in web/src/data/world.ts: those that cite the
    /// verse, if any do, and otherwise the general ones, fewer verses first.
    func ties(of root: Int, at verse: Int?, in atlas: Atlas) -> [Tie] {
        guard !ties.isEmpty else { return [] }
        let cited = verse.map { v in atlas.holds(v, root: root) ? ties.filter { $0.verses.contains(v) } : [] } ?? []
        let pick = cited.isEmpty ? ties.filter(\.isGeneral) : cited
        return pick.enumerated().sorted { ($0.element.verses.count, $0.offset) < ($1.element.verses.count, $1.offset) }.map(\.element)
    }
}

/// One of the three handbooks' articles, by its place in the index.
struct HandbookEntry: Sendable {
    let book: String
    let title: String
    /// Its first words.
    let lead: String
    /// Those are the whole of it.
    let isWhole: Bool

    /// The handbook's name (HANDBOOK_TITLE).
    var bookTitle: String { ["realia": "Human-made Things in the Bible", "fauna": "Animals in the Bible", "flora": "Plants and Trees in the Bible"][book] ?? "" }
}

struct HandbookPart: Sendable {
    let heading: String
    let paragraphs: [[WordRun]]
}

/// Reads one word's part of the site's files. Slow enough (a few milliseconds) to be kept off the main thread.
enum WordShelf {
    /// Words in one file of forms and lex (meta.lexShard), of world, and articles in one file of its handbooks.
    static let words = 100, worldWords = 500, articles = 40

    /// The file each folder was last read from: words near one another are studied after one another.
    nonisolated(unsafe) private static var last: [String: (file: Int, rows: [Any])] = [:]
    private static let lock = NSLock()

    private static func row(_ folder: String, _ i: Int, of size: Int) throws -> Any? {
        lock.lock()
        defer { lock.unlock() }
        if last[folder]?.file != i / size { last[folder] = (i / size, try StudyPacks.words.json("\(folder)/\(i / size).json") as? [Any] ?? []) }
        guard let all = last[folder]?.rows, all.indices.contains(i % size) else { return nil }
        return all[i % size]
    }

    static func forms(_ root: Int) throws -> WordForms? {
        guard let r = try row("forms", root, of: words) as? [String: Any], let forms = r["f"] as? [[Any]] else { return nil }
        return WordForms(
            forms: forms.compactMap { f in
                guard f.count >= 3, let s = f[0] as? String, let g = f[1] as? String, let n = f[2] as? Int else { return nil }
                return .init(spelling: s, grammar: g, count: n, also: f.count > 3 ? f[3] as? [String] ?? [] : [])
            },
            uses: r["o"] as? [Int],
            family: (r["r"] as? [[Any]] ?? []).compactMap { f in
                guard f.count == 3, let j = f[0] as? Int, let t = (f[1] as? String).flatMap(WordForms.Tie.init), let h = f[2] as? Int else { return nil }
                return .init(root: j, tie: t, head: h)
            }
        )
    }

    static func entry(_ root: Int) throws -> WordEntry? {
        guard let r = try row("lex", root, of: words) as? [String: Any], let runs = r["d"] as? [Any] else { return nil }
        let kind = r["m"] as? String ?? ""
        return WordEntry(kind: ["H:", "A:", "G:"].contains(kind.prefix(2)) ? String(kind.dropFirst(2)) : kind, source: r["s"] as? String ?? "", runs: runs.compactMap(WordRun.init))
    }

    static func world(_ root: Int) throws -> WordWorld? {
        guard let r = try row("world", root, of: worldWords) as? [String: Any] else { return nil }
        let f = r["f"] as? [String]
        return WordWorld(
            senses: (r["l"] as? [[String]] ?? []).filter { $0.count == 4 }.map { .init(gloss: $0[0], century: $0[1], writer: $0[2], papyri: $0[3].contains("p"), inscription: $0[3].contains("i")) },
            earliest: f?.count == 2 ? (f![0], f![1]) : nil,
            papyri: r["p"] != nil, inscriptions: r["i"] != nil, isLeftOut: r["g"] != nil || r["r"] != nil,
            ties: (r["u"] as? [[Any]] ?? []).compactMap { u in
                guard u.count == 3, let e = u[0] as? Int, let g = u[1] as? Int, let vs = u[2] as? [Int] else { return nil }
                return .init(entry: e, isGeneral: g == 1, verses: vs)
            }
        )
    }

    static let handbooks = ReadOnce<[HandbookEntry]> {
        let top = try StudyPacks.words.json("world/ubs.json") as? [String: Any]
        return (top?["entries"] as? [[Any]] ?? []).map { e in
            HandbookEntry(book: e[0] as? String ?? "", title: e[2] as? String ?? "", lead: e[3] as? String ?? "", isWhole: e[4] as? Int == 1)
        }
    }

    static func article(_ i: Int) throws -> [HandbookPart] {
        guard let parts = try row("world/ubs", i, of: articles) as? [[Any]] else { throw AtlasError("There is no article \(i)") }
        return parts.map { p in
            HandbookPart(heading: p.first as? String ?? "", paragraphs: WordRun.paragraphs((p.last as? [Any] ?? []).compactMap(WordRun.init)))
        }
    }
}

extension Atlas {
    /// Where the uses of a root in one verse are, among all its uses.
    private func uses(of root: Int, in v: Int) -> Range<Int> {
        var lo = Int(lOff[root]), hi = Int(lOff[root + 1])
        let end = hi
        while lo < hi {
            let mid = (lo + hi) / 2
            if Int(lVerse[mid]) < v { lo = mid + 1 } else { hi = mid }
        }
        var to = lo
        while to < end, Int(lVerse[to]) == v { to += 1 }
        return lo..<to
    }

    func holds(_ v: Int, root: Int) -> Bool { !uses(of: root, in: v).isEmpty }

    /// Which form the word at `pos` of a verse is, or nil when that use has none.
    func form(of root: Int, _ f: WordForms, verse: Int, pos: Int) -> Int? {
        guard let i = uses(of: root, in: verse).first(where: { Int(lPos[$0]) == pos }) else { return nil }
        guard let uses = f.uses else { return 0 }
        let at = i - Int(lOff[root])
        return uses.indices.contains(at) && uses[at] >= 0 ? uses[at] : nil
    }

    /// The verses where any of these forms of a root is used.
    func verses(withRoot r: Int, _ f: WordForms, forms which: Set<Int>) -> [Int] {
        var out: [Int] = []
        let start = Int(lOff[r])
        for i in start..<Int(lOff[r + 1]) where which.contains(f.uses.map { $0[i - start] } ?? 0) && out.last != Int(lVerse[i]) { out.append(Int(lVerse[i])) }
        return out
    }

    /// The verses where any of these roots is used, in Bible order.
    func verses(withRoots roots: [Int]) -> [Int] {
        var all = Set<Int>()
        for r in roots { for i in Int(lOff[r])..<Int(lOff[r + 1]) { all.insert(Int(lVerse[i])) } }
        return all.sorted()
    }

    /// H, A or G.
    func letter(ofRoot r: Int) -> Character {
        let l = lemmas.lang.utf8
        return Character(UnicodeScalar(l[l.index(l.startIndex, offsetBy: r)]))
    }
}
