// Ask the Bible: which prepared question answers what someone typed. A port of
// web/src/ui/ask/route.ts, tested against it.
//
// Every prepared question comes with the ways people ask it, and the everyday
// words people use about it (layoffs, severance). A question opens when one of its
// ways of asking is said, nearly whole, in what was typed, and it covers most of
// that. First, though, the meaning matcher opens the question people plainly mean;
// and a question the words point to but the matcher all but rules out stays shut.

import Foundation

struct AskRouting: Sendable {
    /// What must be met for a route to open its question.
    private static let said = 0.75, covers = 0.5, score = 0.6, margin = 0.08
    /// How sure the meaning matcher must be, with the word-meaning model and without.
    private static let meantByModel = 0.3, meantByWords = 0.35, unmeant = 0.15

    struct Route: Sendable {
        let question: Int
        /// How much of its best way of asking was said, and of what was typed it covers, by weight (0 to 1).
        let said: Double, covers: Double, score: Double
    }

    /// One way of asking: its terms, and what all of them weigh.
    private struct Way: Sendable {
        let from: Int32, to: Int32
        let weight: Double
        /// Too few of its terms are words to count unless `alone` allows it.
        let isOne: Bool
        /// How many questions use its one word.
        let uses: Int32
    }

    private let places: [String: Int32]
    /// How much each term weighs; one that no question uses weighs `unknown`.
    private let weights: [Double]
    private let unknown: Double
    private let terms: [Int32]
    private let ways: [Way]
    /// For each question, its ways of asking and then its everyday words.
    private let spans: [(from: Int, own: Int, to: Int)]
    /// The questions that use each term, and that have it in their title.
    private let using: [[Int32]], titled: [[Int32]]

    init(_ ix: AskIndex, signals: [[String]]) {
        var places: [String: Int32] = [:], isAsking: [Bool] = []
        func place(_ t: String) -> Int32 {
            if let p = places[t] { return p }
            let p = Int32(places.count)
            places[t] = p
            isAsking.append(AskWords.isAsking(t))
            return p
        }
        // The same few thousand words come over and over.
        var known: [String: Int32] = [:]
        func read(_ s: String) -> [Int32] {
            var out: [Int32] = []
            for w in AskWords.words(s) {
                let p = known[w] ?? AskWords.term(w).map(place) ?? -1
                known[w] = p
                if p >= 0, !out.contains(p) { out.append(p) }
            }
            for a in AskWords.asking(s) { out.append(place(a)) }
            return out
        }
        var terms: [Int32] = [], ends: [(from: Int, to: Int)] = [], spans: [(from: Int, own: Int, to: Int)] = []
        var using: [[Int32]] = [], titled: [[Int32]] = []
        func use(_ list: inout [[Int32]], _ t: Int32, _ q: Int) {
            while list.count <= Int(t) { list.append([]) }
            if list[Int(t)].last != Int32(q) { list[Int(t)].append(Int32(q)) }
        }
        for (i, q) in ix.questions.enumerated() {
            let from = ends.count
            var own = from
            for (k, s) in ([q.title] + (i < ix.also.count ? ix.also[i] : [])).enumerated() {
                let ts = read(s)
                if k == 0 { for t in ts { use(&titled, t, i) } }
                if ts.isEmpty { continue }
                ends.append((terms.count, terms.count + ts.count))
                terms += ts
            }
            own = ends.count
            for s in i < signals.count ? signals[i] : [] {
                let ts = read(s)
                if ts.isEmpty { continue }
                ends.append((terms.count, terms.count + ts.count))
                terms += ts
            }
            for w in from..<ends.count { for t in terms[ends[w].from..<ends[w].to] { use(&using, t, i) } }
            spans.append((from, own, ends.count))
        }
        while using.count < places.count { using.append([]) }
        while titled.count < places.count { titled.append([]) }
        let n = Double(ix.questions.count)
        let weights = using.map { $0.isEmpty ? 0 : log(1 + n / Double($0.count)) }
        ways = ends.map { from, to in
            let words = terms[from..<to].filter { !isAsking[Int($0)] }
            return Way(from: Int32(from), to: Int32(words.isEmpty ? from : to), weight: terms[from..<to].reduce(0) { $0 + weights[Int($1)] },
                       isOne: words.count == 1, uses: words.count == 1 ? Int32(using[Int(words[0])].count) : 0)
        }
        self.places = places
        self.weights = weights
        unknown = log(1 + n)
        self.terms = terms
        self.spans = spans
        self.using = using
        self.titled = titled
    }

    /// Prepared questions for `text`, best first.
    func routes(_ text: String, limit: Int = 3) -> [Route] {
        let typed = AskWords.terms(text).map { (place: places[$0], isAsking: AskWords.isAsking($0)) }
        let words = typed.filter { !$0.isAsking }.count
        guard words > 0 else { return [] }
        func weight(_ p: Int32?) -> Double { p.map { weights[Int($0)] } ?? unknown }
        let total = typed.reduce(0) { $0 + weight($1.place) }
        var isTyped = [Bool](repeating: false, count: weights.count)
        var covered = [Double](repeating: 0, count: spans.count), own = covered
        for t in typed {
            guard let p = t.place else { continue }
            isTyped[Int(p)] = true
            for q in using[Int(p)] { covered[Int(q)] += weights[Int(p)] }
            for q in titled[Int(p)] { own[Int(q)] += weights[Int(p)] }
        }
        var out: [(Int, Double)] = [], all: [Int: Route] = [:]
        for (q, span) in spans.enumerated() where covered[q] > 0 {
            var said = 0.0, most = 0.0
            for k in span.from..<span.to {
                let way = ways[k]
                // One word says too little ("is God angry with me" is not "is it wrong
                // to be angry"), unless it is all that was typed and few questions use
                // it. An everyday word counts alone when it points here only: "severance".
                if way.from == way.to || (way.isOne && (k < span.own ? words > 1 || way.uses > 20 : way.uses > 1)) { continue }
                var hit = 0.0
                for t in terms[Int(way.from)..<Int(way.to)] where isTyped[Int(t)] { hit += weights[Int(t)] }
                let part = hit / way.weight
                if part > said || (part == said && hit > most) { (said, most) = (part, hit) }
            }
            if said == 0 { continue }
            // Of two that say it equally, the one whose title says it.
            let covers = covered[q] / total, score = said * (0.4 + 0.6 * covers) + 0.1 * (own[q] / total)
            out.append((q, score))
            all[q] = Route(question: q, said: said, covers: covers, score: score)
        }
        return AskTop.of(out, limit).map { all[$0.0]! }
    }

    /// The prepared question that plainly answers what was typed, by its place, or
    /// nil. One that cites a verse, names a chapter or quotes a verse opens only an
    /// answer that holds it, and gathering shows the verse first.
    func route(_ asked: AskReading, _ ix: AskIndex, _ a: Atlas, quotes: AskQuotes) -> Int? {
        // Asked as one of its ways, word for word.
        if let exact = ix.exact(asked.text) { return exact }
        let named = AskBooks.named(a, in: asked.text)
        let verses = named.filter(\.isVerse).flatMap { $0.from..<$0.to }
        let cited = verses.isEmpty ? quotes.verses(in: asked.text) : verses
        let chapters = cited.isEmpty ? named.filter(\.isChapter) : []
        func fits(_ q: Int) -> Bool {
            let chain = ix.questions[q].chain
            if !cited.isEmpty { return chain.contains { s in cited.contains(where: s.contains) } }
            return chapters.isEmpty || chapters.contains { c in chain.contains { $0.from < c.to && $0.to >= c.from } }
        }
        // Plainly what people mean by such words ("they took my car because I missed payments": debt).
        if let sense = asked.meanings(1).first, sense.1 >= (asked.byModel ? Self.meantByModel : Self.meantByWords) { return fits(sense.0) ? sense.0 : nil }
        let two = routes(asked.text, limit: 2)
        guard let best = two.first, best.said >= Self.said, best.covers >= Self.covers, best.score >= Self.score else { return nil }
        if two.count > 1, best.score - two[1].score < Self.margin, two[1].said >= Self.said { return nil }
        return asked.couldMean(best.question) && fits(best.question) ? best.question : nil
    }

    fileprivate static func isUnmeant(_ p: Double) -> Bool { p < unmeant }
}

/// What was typed, and how likely each prepared question is what it means.
struct AskReading: Sendable {
    let text: String
    private let likely: [Double]?
    /// The word-meaning model had its say.
    let byModel: Bool

    init(_ text: String, _ ix: AskIndex, _ meaning: AskMeaning?, _ model: AskModel?) {
        self.text = text
        let w = meaning?.weigh(text, ix.questions.count, model: model)
        likely = w?.likely
        byModel = w?.byModel ?? false
    }

    /// The prepared questions it most likely means, likeliest first.
    func meanings(_ limit: Int) -> [(Int, Double)] { likely.map { AskTop.of($0.enumerated().lazy.map { ($0.offset, $0.element) }, limit) } ?? [] }

    /// Could it mean this question? Yes, too, when the matcher cannot tell.
    func couldMean(_ q: Int) -> Bool { likely.map { !AskRouting.isUnmeant($0[q]) } ?? true }
}
