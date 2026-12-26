// Parallel passages: where the Bible tells the same event, teaching, song, list,
// law or prophecy more than once (web/src/ui/extras/parallels). The sets come from
// the BSB's section headings.

import SwiftUI

struct ParallelsNote: VerseNote {
    let id = "parallels", title = BibleNote.parallels.title
    let depth = Depth.simple, group = NoteGroup.bible

    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? { (try? await BibleNotes.shared.parallels(atlas))?.line(v, atlas) }

    func page(_ v: Int) -> AnyView { AnyView(BibleNotePage(note: .parallels, verse: v)) }
}

struct Parallels: Sendable {
    struct File: Decodable { let format: Int, kinds: [String], sets: [[Int]], alone: [Int]? }

    enum Kind: String, Sendable { case account, event, song, list, law, prophecy, letter }

    struct Group: Sendable {
        /// Its place in the file, which the books' files use too.
        let id: Int
        let kind: Kind
        /// In the order of the Bible.
        let passages: [ClosedRange<Int>]

        /// The passage that holds a verse.
        func home(_ v: Int) -> Int? { passages.firstIndex { $0.contains(v) } }
    }

    let groups: [Int: Group]
    private var at: [Int: [Int]] = [:]
    /// Verses that line up with none of the other passages.
    private var alone: Set<Int> = []

    init(_ f: File, _ atlas: Atlas) throws {
        guard f.format == 1 else { throw AtlasError("parallels.json is not a file this app reads") }
        var groups: [Int: Group] = [:]
        for (id, r) in f.sets.enumerated() {
            guard let first = r.first, f.kinds.indices.contains(first), let kind = Kind(rawValue: f.kinds[first]), r.count % 2 == 1, r.count >= 5 else { continue }
            let ends = stride(from: 1, to: r.count, by: 2).map { (r[$0], r[$0 + 1]) }
            guard ends.allSatisfy({ $0.0 >= 0 && $0.0 <= $0.1 && $0.1 < atlas.n }) else { continue }
            let g = Group(id: id, kind: kind, passages: ends.map { $0.0...$0.1 })
            groups[id] = g
            for v in g.passages.joined() where at[v]?.contains(id) != true { at[v, default: []].append(id) }
        }
        self.groups = groups
        let runs = f.alone ?? []
        for i in stride(from: 0, to: runs.count - 1, by: 2) where runs[i] <= runs[i + 1] { alone.formUnion(runs[i]...runs[i + 1]) }
    }

    func on(_ v: Int) -> [Group] { (at[v] ?? []).compactMap { groups[$0] } }

    private static func says(_ k: Kind, alone: Bool) -> String {
        switch k {
        case .account, .event: alone ? "This passage is also told in " : "Also told in "
        case .song: alone ? "This song is also sung in " : "Also sung in "
        case .list: alone ? "This list is also given in " : "Also listed in "
        case .law: alone ? "This law is also given in " : "Also given in "
        case .prophecy: alone ? "Much the same prophecy is in " : "Much the same prophecy in "
        case .letter: alone ? "This passage is much the same in " : "Much the same in "
        }
    }

    /// "Also told in Mark 2:1–12 and Luke 5:17–26".
    func line(_ v: Int, _ atlas: Atlas) -> String? {
        let mine = on(v)
        guard let first = mine.first else { return nil }
        let others = QuoteLinks.distinct(mine.flatMap { g in g.passages.enumerated().filter { $0.offset != g.home(v) }.map(\.element) })
            .enumerated().sorted { ($0.element.lowerBound, $0.offset) < ($1.element.lowerBound, $1.offset) }.map(\.element)
        guard !others.isEmpty else { return nil }
        let head = Self.says(first.kind, alone: alone.contains(v)), names = others.map { atlas.name($0.lowerBound, $0.upperBound) }
        var n = names.count > 3 ? 2 : names.count
        func length(_ n: Int) -> Int { head.utf16.count + names.prefix(n).reduce(0) { $0 + $1.utf16.count + 2 } + (n < names.count ? 12 : 0) }
        while n > 1, length(n) > 70 { n -= 1 }
        return head + (n < names.count ? "\(names.prefix(n).joined(separator: ", ")) and \(names.count - n) more" : pieceList(names))
    }
}

/// How the passages of a set compare, from the file of a book.
struct ParallelDetail: Decodable, Sendable {
    struct File: Decodable {
        let sets: [Int: ParallelDetail]
    }

    struct Pair: Decodable, Sendable {
        let i: Int, j: Int
        /// Of a hundred: the original words and the English words in common.
        let original: Int, english: Int
        /// How many verses of each stand in each row: i, j, i, j and so on.
        let rows: [Int]
        init(from d: Decoder) throws {
            var c = try d.unkeyedContainer()
            i = try c.decode(Int.self)
            j = try c.decode(Int.self)
            original = try c.decode(Int.self)
            english = try c.decode(Int.self)
            rows = try c.decode([Int].self)
        }
    }

    struct Apart: Decodable, Sendable {
        let from: Int, to: Int, why: String
        init(from d: Decoder) throws {
            var c = try d.unkeyedContainer()
            from = try c.decode(Int.self)
            to = try c.decode(Int.self)
            why = try c.decode(String.self)
        }
    }

    /// The BSB's heading over each passage, and whether the headings name it with another of its set.
    let titles: [String], listed: [Bool]
    let pairs: [Pair]
    let apart: [Apart]

    private func pair(_ i: Int, _ j: Int) -> Pair? { pairs.first { ($0.i == i && $0.j == j) || ($0.i == j && $0.j == i) } }

    func shares(_ i: Int, _ j: Int) -> (original: Int, english: Int)? { pair(i, j).map { ($0.original, $0.english) } }

    /// The verses of passages i and j that tell the same thing, row by row, or nil if they do not add up.
    func rows(_ g: Parallels.Group, _ i: Int, _ j: Int) -> [(mine: Range<Int>, theirs: Range<Int>)]? {
        guard let p = pair(i, j) else { return nil }
        var a = g.passages[i].lowerBound, b = g.passages[j].lowerBound
        var out: [(Range<Int>, Range<Int>)] = []
        for k in stride(from: 0, to: p.rows.count - 1, by: 2) {
            let (x, y) = p.i == i ? (p.rows[k], p.rows[k + 1]) : (p.rows[k + 1], p.rows[k])
            guard x >= 0, y >= 0 else { return nil }
            out.append((a..<a + x, b..<b + y))
            a += x
            b += y
        }
        return a == g.passages[i].upperBound + 1 && b == g.passages[j].upperBound + 1 ? out : nil
    }
}

/// The passage being read beside each of the others, verse by verse.
struct ParallelTexts: Sendable, Identifiable {
    struct Row: Sendable, Identifiable {
        let id: Int
        let mine: [NoteVerse], theirs: [NoteVerse]
        /// It holds the verse the reader came from.
        let isHere: Bool
    }

    struct Side: Sendable {
        /// The shortest name that tells it apart: "Mark".
        let short: String
        let name: String, from: Int
        /// It has verses that some early manuscripts do not.
        let isDoubted: Bool
    }

    struct Other: Sendable, Identifiable {
        let id: Int
        let side: Side
        let rows: [Row]
    }

    let id: Int
    let kind: LinkKind
    let hint: String?
    /// "Underline the words they share", at the levels above it.
    var deeper: (to: Depth, words: String)?
    let home: Side
    let others: [Other]
    /// The passages as they are, where the rows are not to be trusted.
    let plain: [NoteCard]

    static let unsure = "not in some early manuscripts"
    static let nothing = "Nothing here lines up closely."
}

enum ParallelsPage {
    static let source = "Parallels named in the section headings of the Berean Standard Bible (public domain), with a few added by hand."

    static func blocks(_ v: Int, _ how: NoteReading, _ atlas: Atlas, words: Bool) async throws -> [NoteBlock] {
        let all = try await BibleNotes.shared.parallels(atlas)
        let details = try? await BibleNotes.shared.details(ofBook: Int(atlas.verseBook[v]), atlas)
        let texts = words && how.depth >= .deep ? await BibleNotes.texts(of: all.on(v).flatMap { $0.passages.map(\.lowerBound) }, in: atlas) : nil
        return build(v, how, all, details, atlas, texts)
    }

    static func build(_ v: Int, _ how: NoteReading, _ all: Parallels, _ details: [Int: ParallelDetail]?, _ atlas: Atlas, _ texts: NoteTexts?) -> [NoteBlock] {
        // In more than one set: the closest first, the one whose passage around this verse is shortest.
        let groups = all.on(v).enumerated().sorted { a, b in
            func long(_ g: Parallels.Group) -> Int { g.home(v).map { g.passages[$0].count } ?? 0 }
            return (long(a.element), a.offset) < (long(b.element), b.offset)
        }.map(\.element)
        guard !groups.isEmpty else { return [] }
        let study = how.depth >= .study, deep = how.depth >= .deep
        let language = atlas.isNewTestament(v) ? "Greek" : "Hebrew"
        var out: [NoteBlock] = [], last: String?
        for (k, g) in groups.enumerated() {
            let says = ParallelWords.lead(g, atlas)
            if says != last { out.append(.lead(says)) }
            last = says
            var t = compare(g, v, how, details?[g.id], atlas, deep ? texts : nil)
            if k == 0 { t.deeper = !study ? (.study, "Underline the words they share") : !deep ? (.deep, "See the \(language) words they share") : nil }
            out.append(.compare(t))
            if deep { out += deeper(g, v, details?[g.id], language, atlas) }
        }
        if deep {
            out.append(.heading("How these were found", unsure: nil))
            out.append(.plain("The section headings of the Berean Standard Bible name the passages that tell the same thing. These sets keep the clear ones, checked against the text, with a few added by hand. A computer lines each pair up verse by verse, by the Hebrew or Greek and the English words their verses share, rare words counting for more, so now and then a row may be off by a verse. A verse on its own has no close partner in the other passage. “Words in common” counts how many of the shorter passage’s words the other also uses; in the Hebrew and Greek, rare words count for more."))
            if let details, let l = inBook(Int(atlas.verseBook[v]), all, details, current: Set(groups.map(\.id)), atlas) { out.append(l) }
        }
        out.append(.source(source))
        return out
    }

    // MARK: The texts

    private static func compare(_ g: Parallels.Group, _ v: Int, _ how: NoteReading, _ d: ParallelDetail?, _ atlas: Atlas, _ texts: NoteTexts?) -> ParallelTexts {
        let home = g.home(v) ?? 0, names = ParallelWords.shortNames(g, atlas), study = how.depth >= .study
        func side(_ i: Int) -> ParallelTexts.Side {
            let p = g.passages[i]
            return .init(short: names[i], name: atlas.name(p.lowerBound, p.upperBound), from: p.lowerBound, isDoubted: p.contains(where: atlas.isInOtherEditionsOnly))
        }
        let others = g.passages.indices.filter { $0 != home }
        let rows = others.map { d?.rows(g, home, $0) }
        guard !rows.contains(where: { $0 == nil }) else {
            return ParallelTexts(id: g.id, kind: .parallel(g.kind), hint: nil, home: side(home), others: [], plain: g.passages.enumerated().map {
                PassageText.card($1.lowerBound, $1.upperBound, id: $0, atlas, texts)
            })
        }
        func verse(_ u: Int, in p: ClosedRange<Int>, with others: Range<Int>) -> NoteVerse {
            let number = atlas.number(of: u), text = atlas.bsb[u]
            let keys = study && !others.isEmpty ? Set(others.flatMap { ParallelWords.keys(atlas.bsb[$0]) }) : []
            let isMissing = text.allSatisfy(\.isWhitespace)
            var words: [NoteWord]?
            if texts != nil {
                let roots = study ? Set(others.flatMap { ParallelWords.roots(atlas.text(of: $0, in: texts), missing: atlas.bsb[$0].isEmpty) }) : []
                let (shown, isOther) = ParallelWords.shown(atlas.text(of: u, in: texts), missing: isMissing)
                if !shown.isEmpty {
                    words = shown.map { w in
                        NoteWord(text: w.text, root: w.root, isShared: w.root.map(roots.contains) == true && ParallelWords.counts(w.grammar), isOther: isOther, isVariant: w.isVariant)
                    }
                }
            }
            return NoteVerse(
                id: u, number: number == 1 && u != p.lowerBound ? "\(atlas.place(of: u).chapter):1" : "\(number)",
                runs: isMissing ? [] : keys.isEmpty ? [NoteRun(text: text)] : ParallelWords.marked(text, keys), words: words, isMissing: isMissing
            )
        }
        let hint = study ? "Underlined: words both passages use\(how.depth >= .deep ? ", in the English and in the original" : "")." : nil
        return ParallelTexts(id: g.id, kind: .parallel(g.kind), hint: hint, home: side(home), others: zip(others, rows).map { o, rows in
            ParallelTexts.Other(id: o, side: side(o), rows: rows!.enumerated().map { k, r in
                .init(
                    id: k, mine: r.mine.map { verse($0, in: g.passages[home], with: r.theirs) }, theirs: r.theirs.map { verse($0, in: g.passages[o], with: r.mine) },
                    isHere: r.mine.contains(v)
                )
            })
        }, plain: [])
    }

    // MARK: Deep

    /// "about 7 in 10", in plain words.
    private static func share(_ pct: Int) -> String {
        pct >= 95 ? "almost all" : pct < 5 ? "almost none" : "about \(min(9, max(1, (pct + 5) / 10))) in 10"
    }

    /// What kind of parallel, how the passages compare, and what was left out.
    private static func deeper(_ g: Parallels.Group, _ v: Int, _ d: ParallelDetail?, _ language: String, _ atlas: Atlas) -> [NoteBlock] {
        let home = g.home(v) ?? 0, names = g.passages.map { atlas.name($0.lowerBound, $0.upperBound) }
        var out: [NoteBlock] = [.heading("What kind of parallel", unsure: nil)] + ParallelWords.about(g, atlas)
        for (i, p) in g.passages.enumerated() where p.contains(where: atlas.isInOtherEditionsOnly) { out.append(.plain("Some of the earliest manuscripts do not have \(names[i]).")) }
        guard let d else { return out }
        var facts: [NoteFact] = []
        let shares = names.indices.compactMap { o in
            o == home ? nil : d.shares(home, o).map { "\(names[o]): \(language) \(share($0.original)), English \(share($0.english))" }
        }
        if !shares.isEmpty { facts.append(NoteFact("Words in common", shares)) }
        for (name, isListed) in [("Named in the BSB headings", true), ("Added by hand", false)] {
            let of = names.indices.filter { d.listed.indices.contains($0) && d.listed[$0] == isListed }.map { names[$0] }
            if !of.isEmpty { facts.append(NoteFact(name, pieceList(of))) }
        }
        let titles = names.indices.filter { d.titles.indices.contains($0) && !d.titles[$0].isEmpty }.map { "\(names[$0]): \(d.titles[$0])" }
        if !titles.isEmpty { facts.append(NoteFact("BSB headings", titles)) }
        if !facts.isEmpty { out += [.heading("How they compare", unsure: nil), .facts(facts)] }
        if !d.apart.isEmpty {
            out += [.heading("Not counted here", unsure: nil), .items(d.apart.map { NoteItem(runs: [.verses($0.from, $0.to, atlas.name($0.from, $0.to)), .words(": \($0.why).")]) })]
        }
        return out
    }

    /// Every parallel with a passage in this book, in order.
    private static func inBook(_ b: Int, _ all: Parallels, _ details: [Int: ParallelDetail], current: Set<Int>, _ atlas: Atlas) -> NoteBlock? {
        var items: [(from: Int, item: NoteItem)] = []
        for (id, d) in details.sorted(by: { $0.key < $1.key }) {
            guard let g = all.groups[id] else { continue }
            let short = ParallelWords.shortNames(g, atlas)
            for (i, p) in g.passages.enumerated() where Int(atlas.verseBook[p.lowerBound]) == b {
                let title = d.titles.indices.contains(i) && !d.titles[i].isEmpty ? " \(d.titles[i])" : ""
                let also = pieceList(short.enumerated().filter { $0.offset != i }.map(\.element))
                items.append((p.lowerBound, NoteItem(runs: [.verses(p.lowerBound, p.upperBound, atlas.name(p.lowerBound, p.upperBound)), .words("\(title) · also in \(also)")], isHere: current.contains(id))))
            }
        }
        guard !items.isEmpty else { return nil }
        let sorted = items.enumerated().sorted { ($0.element.from, $0.offset) < ($1.element.from, $1.offset) }.map(\.element.item)
        return .list("Every parallel in \(atlas.books[b].name) (\(items.count))", [NoteList(heading: nil, items: sorted)])
    }
}
