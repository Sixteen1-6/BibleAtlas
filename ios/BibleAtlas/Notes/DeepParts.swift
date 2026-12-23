// What the notes of the Deep level share: a page as a list of its parts, worked out
// away from the main thread from the site's data (web/src/ui/extras), the parts that
// show who says a thing, and the packs the data comes in. DeepPage.swift draws the
// parts; DeepTests holds them to the site's own panels.

import Foundation

// MARK: The parts of a page

/// Part of a line.
enum DeepRun: Sendable, Equatable {
    case words(String), strong(String)
    /// Words the note points at.
    case mark(String)
    /// A word that another one answers, or that answers it. The two have one letter.
    case pair(String, Int, answers: Bool)
    /// Set apart from the rest of the line.
    case quiet(String)
    /// A label for what is not certain.
    case unsure(String)
    /// Words that open a verse, a page elsewhere, a work on the Sources shelf, or a writer's whole note.
    case verse(Int, String)
    case page(String, url: String)
    case work(String, shelf: String)
    case writer(String, work: Int)

    /// "A" for the first pair; what answers it is "A′".
    static func letter(_ pair: Int, answers: Bool) -> String { "\(UnicodeScalar(UInt8(65 + pair % 26)))\(answers ? "′" : "")" }
}

enum DeepStyle: Sendable {
    /// The plain sentence of a note.
    case lead
    /// A heading over sections, one over a few lines, and a name in a card.
    case title, small, name
    case body, scripture, quote, credit
    /// A verse's name by itself: a key to it.
    case ref
}

/// The arcs of a note on a small night sky (figures/Strip.tsx).
struct DeepStrip: Sendable {
    struct Tick: Sendable {
        let label: String
        var letter: String?
        /// The verse the page was opened from.
        var here = false
    }

    enum Style: String, Sendable { case solid, broken, dashed }

    struct Arc: Sendable {
        let from: Double, to: Double
        var style = Style.solid
        /// Which pair it is, to light it with its words.
        let pair: Int
    }

    struct Bar: Sendable { let from: Double, to: Double, label: String }

    var ticks: [Tick]
    var arcs: [Arc] = []
    /// Lines that build: steps in place of arcs.
    var stair = false
    /// Bars under the line, for two people's verses.
    var bars: [Bar] = []
    /// Where a mirror turns.
    var centre: Double?
    /// What it shows, in words.
    let label: String
}

/// A line of the passage as the note sets it out.
struct DeepRung: Sendable {
    /// How far it is set in.
    var step = 0
    var number: (verse: Int, words: String)?
    var mark: String?
    /// The pair its mark belongs to.
    var pair: Int?
    /// The verses it is in, over the words.
    var ref: (verse: Int, words: String)?
    let runs: [DeepRun]
}

/// A Hebrew, Aramaic or Greek word.
struct DeepWord: Sendable {
    let text: String
    var english = ""
    let root: Int?
    var marked = false
}

/// Something that opens in its place.
struct DeepFold: Sendable {
    let id: String
    /// What its key says while it is closed, and while it is open if that is something else.
    let show: String
    var hide: String?
    /// What it is about, after the key's words.
    var on: String?
    var blocks: [DeepBlock]
}

indirect enum DeepBlock: Sendable {
    /// The notes of a long page by name.
    case jump([(name: String, id: String)])
    /// A note's name, how widely it is held, and a label for what is not certain.
    case head(String, quiet: String?, unsure: String?, id: String)
    case line([DeepRun], DeepStyle)
    /// What the site says when a mouse rests on a label.
    case aside(String)
    /// `lights` is the note whose pairs light with it.
    case strip(DeepStrip, lights: String)
    case ladder([DeepRung], lights: String)
    /// A verse in the original, some of its words marked.
    case original(Int, [DeepWord])
    /// Words of the original by their roots, each a way to its page.
    case roots([Int])
    /// The way to one word's page.
    case study(Int)
    case words([DeepWord], old: Bool)
    /// A word of the original beside what is said of it.
    case beside(DeepWord, old: Bool, [DeepBlock])
    case card([DeepBlock])
    /// Where in the passage, from 0 to 1.
    case bar(from: Double, width: Double)
    case passage(Int, Int, note: String?)
    case fold(DeepFold)
    /// More of a list, then its key.
    case rest(DeepFold)
    case facts([(name: String, runs: [DeepRun])])
    /// A scene's parts, and each telling of it.
    case scene([(id: String, name: String)], [DeepTelling])
    case syriac(name: String, String, latin: String, unsure: String)
    /// People's words, in the midst of a page that is not: closed until the notice is finished.
    case notice(line: String, button: String, [DeepBlock])

    static func say(_ s: String, _ style: DeepStyle = .body) -> DeepBlock { .line([.words(s)], style) }
}

struct DeepTelling: Sendable {
    let who: String, verse: Int, ref: String
    /// By the part's id.
    let words: [String: (verse: Int, words: String)]
}

/// What stands in the place of people's words until the notice is finished.
struct DeepClosed: Sendable {
    let line: String, button: String, source: String
}

/// All of a page. `closed` is there when the page is people's words.
struct DeepPlan: Sendable {
    var blocks: [DeepBlock]
    var closed: DeepClosed?
    let source: String
}

// MARK: The site's files

/// Files of one of the packs, decoded away from the main thread. The last few are kept.
@MainActor final class DeepFiles<T: Decodable & Sendable> {
    private let packs: NotePacks, most: Int
    private var kept: [(name: String, task: Task<T, Error>)] = []

    init(_ packs: NotePacks, most: Int = 3) {
        self.packs = packs
        self.most = most
    }

    func get(_ name: String) async throws -> T {
        if let had = kept.first(where: { $0.name == name }) { return try await had.task.value }
        let packs = packs
        let task = Task.detached(priority: .userInitiated) { try JSONDecoder().decode(T.self, from: packs.file(name)) }
        kept.append((name, task))
        if kept.count > most { kept.removeFirst() }
        do { return try await task.value } catch {
            kept.removeAll { $0.name == name }
            throw error
        }
    }
}

enum DeepPacks {
    static let figures = NotePacks("deep/figures")
    static let seen = NotePacks("deep/seen")
    /// Structures and patterns.
    static let built = NotePacks("deep/built")
    static let grammar = NotePacks("deep/grammar")
    static let peshitta = NotePacks("deep/peshitta")
}

/// A verse's words in the original, as the site's text files have them.
typealias DeepText = @Sendable (Int) -> [OriginalWord]

extension Atlas {
    /// The words of every verse of the book that `v` is in.
    func deepText(around v: Int) async throws -> DeepText {
        let b = Int(verseBook[v]), book = try await TextStore.shared.book(books[b].osis)
        return { v in
            guard v >= 0, v < self.n, Int(self.verseBook[v]) == b else { return [] }
            return book.chapters[self.place(of: v).chapter - 1][self.number(of: v) - 1].words
        }
    }

    /// "Mark.3"
    func deepChapter(_ v: Int) -> String {
        let p = place(of: v)
        return "\(books[p.book].osis).\(p.chapter)"
    }

    /// "Mark 2:1–12"
    func deepName(_ from: Int, _ to: Int? = nil) -> String { label(from, span: max(1, (to ?? from) - from + 1)) }

    /// Whether a root goes by one of these Strong's numbers ("H1870", "H5315J").
    func deepNames(_ root: Int, _ strong: Set<String>) -> Bool {
        let key = lemmas.key[root]
        if strong.contains(key) { return true }
        guard let last = key.last, last.isASCII, last.isUppercase else { return false }
        return strong.contains(String(key.dropLast()))
    }

    func isOld(_ v: Int) -> Bool { books[Int(verseBook[v])].isOldTestament }
}

// MARK: Text as JavaScript handles it

/// Offsets here are the site's: UTF-16 units.
enum DeepSay {
    static func slice(_ s: String, _ from: Int, _ to: Int? = nil) -> String {
        let t = s as NSString, end = min(to ?? t.length, t.length), start = min(max(from, 0), end)
        return t.substring(with: NSRange(location: start, length: end - start))
    }

    static func length(_ s: String) -> Int { s.utf16.count }

    static func swap(_ s: String, _ r: NSRegularExpression, _ with: String) -> String {
        r.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: length(s)), withTemplate: with)
    }

    static func regex(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: o) }

    private static let opens = regex("(^|[\\s(\\[—–-])\""), opensOne = regex("(^|[\\s(\\[—–-])'")

    /// Curly quotes and apostrophes, as figures/Panel.tsx sets them.
    static func smart(_ s: String) -> String {
        guard s.contains("\"") || s.contains("'") else { return s }
        let double = swap(s, opens, "$1“").replacingOccurrences(of: "\"", with: "”")
        return swap(double, opensOne, "$1‘").replacingOccurrences(of: "'", with: "’")
    }

    static func primed(_ s: String) -> String { s.replacingOccurrences(of: "'", with: "′") }

    /// `text` with these words of it marked, each found where it is said to be.
    static func marked(_ text: String, _ at: [(at: Int, words: String)]) -> [DeepRun] {
        var out: [DeepRun] = [], from = 0
        for m in at.sorted(by: { $0.at < $1.at }) {
            let end = m.at + length(m.words)
            guard m.at >= from, slice(text, m.at, end) == m.words else { continue }
            out += [.words(slice(text, from, m.at)), .mark(m.words)]
            from = end
        }
        return out + [.words(slice(text, from))]
    }

    static func offset(of words: String, in text: String) -> Int? {
        let r = (text as NSString).range(of: words, options: .literal)
        return r.location == NSNotFound ? nil : r.location
    }
}

// MARK: Who says so

/// A writer's words, checked against his text.
struct DeepCite: Decodable, Sendable {
    let name: String
    let by: String?, work: String?, when: String?, on: String?, at: String?, url: String?, quote: String?, read: String?, retrieved: String?

    fileprivate var parts: [DeepBlock] {
        var credit: [DeepRun] = [.words((by.map { "\($0), " } ?? "") + (at ?? work.map { w in w + (when.map { " (\($0))" } ?? "") } ?? name))]
        if let url { credit += [.words(" · "), .page("Read it", url: url)] }
        return [.say("“\(quote ?? "")”", .quote), .line(credit, .credit)] + DeepWho.read(read, retrieved)
    }
}

/// What a form is, in its source's words.
struct DeepDefined: Decodable, Sendable {
    let quote: String, at: String, url: String
    let by: String?, read: String?, retrieved: String?

    var parts: [DeepBlock] {
        [.say("“\(quote)”", .quote), .line([.words("\(by ?? "E. W. Bullinger"), "), .page(at, url: url)], .credit)] + DeepWho.read(read, retrieved)
    }
}

enum DeepWho {
    static func read(_ read: String?, _ day: String?) -> [DeepBlock] {
        read.map { [.say("Read in \($0)\(day.map { ", \($0)" } ?? "").", .credit)] } ?? []
    }

    static func strength(_ s: String, _ writers: Int) -> String { "\(s) · \(writers) \(writers == 1 ? "writer" : "writers")" }
    static func unsure(_ s: String) -> String? { s == "some interpreters" ? "a pattern some readers see" : nil }

    /// "Who says so": each writer in his own words, where they differ, and how they were read.
    static func parts(_ id: String, _ all: [DeepCite], limit: String?, evidence: String?) -> [DeepBlock] {
        let cites = all.filter { !($0.quote ?? "").isEmpty }
        var out: [DeepBlock] = [.say("Who says so", .small), .say("Named by \(pieceList(cites.map(\.name))).")]
        if cites.count == 1, let c = cites.first {
            out.append(.line([.strong(c.name)] + (c.on.map { [.quiet("on \($0)")] } ?? []), .name))
            out += c.parts
        } else {
            for (i, c) in cites.enumerated() {
                out.append(.fold(DeepFold(id: "\(id):\(c.name):\(i)", show: "Show what \(c.name) wrote", hide: "Hide what \(c.name) wrote", on: c.on.map { "on \($0)" }, blocks: c.parts)))
            }
        }
        if let limit { out += [.say("Where writers differ, or what this does not claim", .small), .say(DeepSay.smart(limit))] }
        if let evidence { out.append(.fold(DeepFold(id: "\(id)/read", show: "How the writers were read", blocks: [.say(DeepSay.smart(evidence))]))) }
        return out
    }

    static func checked(_ day: String?, _ what: String) -> String { "Checked against the source\(day.map { " on \($0)" } ?? ""): \(what)" }
}

/// A form's or a kind's plain name, and one sentence on what it is.
struct DeepKind: Decodable, Sendable { let label: String, about: String }

/// Where the notes of an index stand (structure.json, patterns.json).
struct DeepIndex: Decodable, Sendable {
    struct Row: Decodable, Sendable { let id: String, kind: String, short: String, r: [[Int]], b: [String] }
    let kinds: [String: DeepKind]
    let rows: [Row]
    /// The rows over each verse.
    let at: [Int: [Int]]

    private enum Key: CodingKey { case kinds, rows }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        kinds = try c.decode([String: DeepKind].self, forKey: .kinds)
        rows = try c.decode([Row].self, forKey: .rows)
        at = rows.enumerated().reduce(into: [:]) { out, row in
            for r in row.element.r where r.count == 2 && r[0] <= r[1] {
                for v in r[0]...r[1] where out[v]?.contains(row.offset) != true { out[v, default: []].append(row.offset) }
            }
        }
    }

    func rows(over v: Int) -> [Row] { (at[v] ?? []).map { rows[$0] } }

    static func line(_ rows: [Row]) -> String? {
        rows.first.map { rows.count > 1 ? "\($0.short), and \(rows.count - 1) more" : $0.short }
    }
}
