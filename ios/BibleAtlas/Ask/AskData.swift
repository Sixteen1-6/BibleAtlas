// Ask the Bible's files (web/public/data/ask), packed by scripts/copy-data.sh, and
// what answers a question with them. Nothing here is read until search is opened or
// a verse's own line is asked for; the heaviest waits for the first question typed.

import Foundation

/// One part of an answer: whole verses, or `words`, a span of their BSB text word for word.
struct AskPart: Sendable {
    let span: NoteSpan
    let words: String?
    /// It starts after the verse's first word, and ends before its last.
    let isAfterStart: Bool, isBeforeEnd: Bool
    let ties: Ties

    /// What ties a part to the question or to the other parts of its answer, from the
    /// Bible's own data. Other parts are numbered from 0.
    struct Ties: Decodable, Sendable {
        /// The question's words the part holds, and its Nave's subjects the part sits under.
        var w: [String]?, s: [String]?
        /// Parts it shares a link with, that it quotes or that quote it, and of the same passage.
        var x: [Int]?, q: [Int]?, p: [Int]?
        /// [part, root]: the rarest Hebrew or Greek root it shares with that part.
        var r: [[Int]]?
    }
}

/// A subject's verses.
struct AskTopic: Sendable {
    let top: [NoteSpan], all: [NoteSpan]
    /// Verses cited only where Nave's uses the subject as a figure.
    let figures: [NoteSpan]
}

private struct Spans: Decodable {
    let list: [NoteSpan]
    init(from d: Decoder) throws {
        list = try d.singleValueContainer().decode([[Int]].self).map { NoteSpan(from: $0[0], to: $0[1]) }
    }
}

/// The files of answers.
final class AskAnswers: Sendable {
    private let packs = NotePacks("ask")
    private let titles: AskTitles
    private let wide: ReadOnce<[(top: [NoteSpan], all: [NoteSpan])]>

    fileprivate init(_ titles: AskTitles) {
        self.titles = titles
        let packs = packs
        wide = ReadOnce {
            struct Sets: Decodable { let top: Spans, v: Spans }
            let decoder = JSONDecoder()
            var out = [(top: [NoteSpan], all: [NoteSpan])](repeating: ([], []), count: titles.questions.count)
            // In the order the files are packed, so that each pack is opened once.
            for (i, id) in titles.questions.map(\.id).enumerated().sorted(by: { $0.element < $1.element }) {
                let s = try decoder.decode(Sets.self, from: packs.file("q/\(id).json"))
                out[i] = (s.top.list, s.v.list)
            }
            return out
        }
    }

    /// A question's wider set of verses, and the most cited of them.
    func wider(_ q: Int) -> (top: [NoteSpan], all: [NoteSpan])? { try? wide.get()[q] }

    /// Every question's wider set at once, before the first is gathered.
    func warm() { _ = try? wide.get() }

    /// A question's answer in the Bible's own words, with its wider set.
    func answer(_ q: Int) throws -> (parts: [AskPart], all: [NoteSpan]) {
        struct File: Decodable {
            struct Part: Decodable { let r: [Int], w: String?, a: Bool?, z: Bool?, t: AskPart.Ties? }
            let chain: [Part], v: Spans
        }
        let f = try JSONDecoder().decode(File.self, from: packs.file("q/\(titles.questions[q].id).json"))
        return (f.chain.map { AskPart(span: NoteSpan(from: $0.r[0], to: $0.r[1]), words: $0.w, isAfterStart: $0.a ?? false, isBeforeEnd: $0.z ?? false, ties: $0.t ?? .init()) }, f.v.list)
    }

    func topic(_ i: Int) -> AskTopic? {
        struct File: Decodable { let top: Spans, v: Spans, f: Spans? }
        guard let all = try? JSONDecoder().decode([File].self, from: packs.file("topics/\(i / titles.shard).json")), all.indices.contains(i % titles.shard) else { return nil }
        let t = all[i % titles.shard]
        return AskTopic(top: t.top.list, all: t.v.list, figures: t.f?.list ?? [])
    }
}

/// What a question opens: a prepared answer, or the verses gathered for its words.
enum AskFound: Sendable {
    case question(Int)
    case gathered(Gathered)
}

enum AskBook {
    private static let packs = NotePacks("ask")
    private static let titlesRead = ReadOnce { try AskTitles(packs.file("index.json")) }
    private static let verses = ReadOnce { try titlesRead.get().byVerse() }
    private static let indexRead = ReadOnce { try AskIndex(titles: titlesRead.get(), also: JSONDecoder().decode([[String]].self, from: packs.file("also.json"))) }
    private static let answersRead = ReadOnce { try AskAnswers(titlesRead.get()) }
    private static let routing = ReadOnce { try AskRouting(indexRead.get(), signals: (try? JSONDecoder().decode([[String]].self, from: packs.file("signals.json"))) ?? []) }
    /// Weights learned for another list of questions would point to the wrong ones, and a
    /// model made beside other weights would not fit them.
    private static let meaning = ReadOnce<AskMeaning?> {
        let ids = try AskMeaning.fingerprint(titlesRead.get().questions.map(\.id))
        guard let m = try? AskMeaning(NotePacks.opened(Atlas.folder.appendingPathComponent("ask/meaning"))), m.ids == ids else { return nil }
        return m
    }
    private static let model = ReadOnce<AskModel?> {
        guard let words = try meaning.get(), let m = try? AskModel(NotePacks.opened(Atlas.folder.appendingPathComponent("ask/model"))), m.key == words.key, m.ids == words.ids else { return nil }
        return m
    }

    @concurrent private static func away<T: Sendable>(_ work: @Sendable () throws -> T) async -> T? { try? work() }

    static func titles() async -> AskTitles? { await away { try titlesRead.get() } }

    /// The questions whose answers hold a verse, by their places.
    static func questions(on v: Int) async -> [Int] { await away { try verses.get()[v] ?? [] } ?? [] }

    /// The questions and subjects as search matches them.
    static func index() async -> AskIndex? { await away { try indexRead.get() } }

    static func answers() async -> AskAnswers? { await away { try answersRead.get() } }

    /// Everything the first question needs, all at once.
    static func warm(_ a: Atlas) async {
        async let words = SearchEngine.shared(a).words()
        async let routes = away { _ = try routing.get() }
        async let model = away { _ = try model.get() }
        async let wide = away { try answersRead.get().warm() }
        _ = await (words, routes, model, wide)
    }

    private static let gatherer = ReadyGatherer()

    /// The prepared question that plainly answers `text`, else the verses gathered for its words.
    static func find(_ text: String, in a: Atlas) async -> AskFound? {
        await warm(a)
        guard let tools = await gatherer.get(a) else { return nil }
        return await away { try find(text, tools) }
    }

    /// The prepared question that words lead to, when they lead to one.
    static func prepared(for text: String, in a: Atlas) async -> Int? {
        guard let tools = await tools(a) else { return nil }
        return await away { try tools.routing.route(AskReading(text, tools.index, meaning.get(), model.get()), tools.index, tools.atlas, quotes: tools.quotes) } ?? nil
    }

    static func find(_ text: String, _ tools: AskGather) throws -> AskFound {
        let reading = try AskReading(text, tools.index, meaning.get(), model.get())
        if let q = tools.routing.route(reading, tools.index, tools.atlas, quotes: tools.quotes) { return .question(q) }
        return .gathered(tools.gather(reading))
    }

    static func tools(_ a: Atlas) async -> AskGather? {
        await warm(a)
        return await gatherer.get(a)
    }

    private actor ReadyGatherer {
        private var kept: AskGather?
        func get(_ a: Atlas) async -> AskGather? {
            if let kept, kept.atlas === a { return kept }
            let search = await SearchEngine.shared(a).words()
            guard let index = try? indexRead.get(), let routing = try? routing.get(), let answers = try? answersRead.get() else { return nil }
            let g = AskGather(atlas: a, index: index, routing: routing, quotes: AskQuotes(atlas: a, search: search), model: (try? model.get()) ?? nil, base: search.base, answers: answers)
            kept = g
            return g
        }
    }
}
