// People: the people a verse names, every other verse that names them, and their
// families. Read as the site reads it (web/src/ui/extras/people/model.ts and
// Panel.tsx). Facts from the text and the data only: no one's words about them.

import SwiftUI

struct PeopleNote: VerseNote {
    let id = "people", title = "People"
    let depth = Depth.study
    let group = NoteGroup.people

    static let data = PieceData { _ in try PeopleData() }

    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? { depth < self.depth ? nil : await Self.data.get(atlas)?.line(v) }
    func page(_ v: Int) -> AnyView { AnyView(PeoplePage(verse: v, title: title)) }
}

struct PeopleData: Sendable {
    struct Person: Sendable {
        let name: String
        let verses: [Int]
        /// Father, mother, partners, children, siblings: people by their place in the list.
        let family: [[Int]]
        /// The Bible's own words on a tie in that family.
        let said: [Said]

        /// Without what tells two of one name apart: "Jacob", not "Jacob (Israel)".
        var short: String {
            guard name.hasSuffix(")"), let r = name.range(of: " (") else { return name }
            return String(name[..<r.lowerBound])
        }
        /// "Named in 760 verses."
        var count: String { "Named in \(verses.count.formatted(.number.locale(Locale(identifier: "en_US")))) \(verses.count == 1 ? "verse" : "verses")." }

        /// The verses shown first, and the rest: not the one being read.
        func others(than v: Int) -> (first: [Int], rest: [Int]) {
            let all = verses.filter { $0 != v }
            return (Array(all.prefix(3)), Array(all.dropFirst(3)))
        }
        func every(_ rest: String) -> String { "Every verse that names \(short) (\(rest) more)" }

        /// The family as it is named, only what there is.
        var kin: [(name: String, people: [Int])] { zip(PeopleData.kinds, family).filter { !$1.isEmpty }.map { ($0, $1) } }
    }

    /// Where the Bible says it, whom it speaks of, and its words.
    struct Said: Decodable, Sendable, Equatable {
        let verse: Int, whom: String, words: String
        init(from d: Decoder) throws {
            var c = try d.unkeyedContainer()
            verse = try c.decode(Int.self)
            whom = try c.decode(String.self)
            words = try c.decode(String.self)
        }
        var line: String { "says of \(whom), “\(words).”" }
    }

    static let kinds = ["Father", "Mother", "Married to", "Children", "Brothers and sisters"]
    /// The line stays under this many characters.
    private static let most = 64

    let people: [Person]
    /// The people each verse names, the one the Bible names most often first.
    let at: [Int: [Int]]

    init() throws {
        /// A name, the verses as steps from one to the next, the family.
        struct Row: Decodable {
            let name: String, steps: [Int], family: [[Int]]
            init(from d: Decoder) throws {
                var c = try d.unkeyedContainer()
                name = try c.decode(String.self)
                steps = try c.decode([Int].self)
                family = try c.decode([[Int]].self)
            }
        }
        /// A person, and what is said.
        struct Notes: Decodable {
            let who: Int, said: [Said]
            init(from d: Decoder) throws {
                var c = try d.unkeyedContainer()
                who = try c.decode(Int.self)
                said = try c.decode([Said].self)
            }
        }
        struct File: Decodable { let people: [Row], notes: [Notes] }
        let file = try Atlas.piece("extras/people.json", File.self)
        let said = Dictionary(uniqueKeysWithValues: file.notes.map { ($0.who, $0.said) })
        let people = file.people.enumerated().map { i, r in
            var v = 0
            return Person(name: r.name, verses: r.steps.map { v += $0; return v }, family: r.family, said: said[i] ?? [])
        }
        var at: [Int: [Int]] = [:]
        for (i, p) in people.enumerated() { for v in p.verses { at[v, default: []].append(i) } }
        for (v, l) in at where l.count > 1 { at[v] = l.sorted { (people[$1].verses.count, $0) < (people[$0].verses.count, $1) } }
        self.people = people
        self.at = at
    }

    func line(_ v: Int) -> String? {
        guard let names = at[v]?.map({ people[$0].name }), !names.isEmpty else { return nil }
        func line(_ n: Int) -> String { "People: \(names.prefix(n).joined(separator: ", "))\(names.count > n ? " and \(names.count - n) more" : "")" }
        var shown = 1
        while shown < names.count, line(shown + 1).utf16.count <= Self.most { shown += 1 }
        return line(shown)
    }
}

enum PeopleWords {
    static let source = "People and their families from Theographic Bible Metadata by Robert Rouse (viz.bible), CC BY-SA 4.0, kept only in the verses whose Berean Standard Bible words use one of their names. God, the Holy Spirit and Satan are not listed."
    static let how = "A person is listed in a verse only where the Berean Standard Bible’s own words there use one of their names, so verses that speak of them only as “he” or “she” are not counted."
    static let about = "About this data"
    static func lead(_ place: String) -> String { "The people \(place) names, and the other verses that name them." }
}
