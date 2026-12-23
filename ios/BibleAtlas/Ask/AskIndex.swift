// Ask the Bible: the prepared questions and Nave's subjects, and which of them a
// search could be asking. A port of web/src/ui/ask/ask.ts, tested against it.

import Foundation

/// A prepared question. `chain` is the verses of its answer.
struct AskQuestion: Sendable {
    let id: String
    let title: String
    /// How many verses its wider set holds.
    let count: Int
    let chain: [NoteSpan]
}

/// What is asked.
enum Asked: Hashable, Sendable {
    /// A prepared question, by its place in the index.
    case question(Int)
    /// A Nave's subject, by its place.
    case topic(Int)
    /// Any other question, answered with the verses gathered for it.
    case live(String)
    /// Someone asking about ending their life: whole verses of hope, and nothing else.
    case care
}

/// The questions and the subjects' names (ask/index.json): all a verse's own line needs.
struct AskTitles: Sendable {
    let questions: [AskQuestion]
    let topics: [(title: String, count: Int)]
    /// Subjects in each of the topic files.
    let shard: Int

    private struct File: Decodable {
        struct Question: Decodable {
            let id: String, q: String, n: Int
            let r: [[Int]]
        }
        struct Topic: Decodable {
            let title: String, n: Int
            init(from d: Decoder) throws {
                var c = try d.unkeyedContainer()
                title = try c.decode(String.self)
                n = try c.decode(Int.self)
            }
        }
        let questions: [Question], topics: [Topic], shard: Int
    }

    init(_ json: Data) throws {
        let f = try JSONDecoder().decode(File.self, from: json)
        questions = f.questions.map { .init(id: $0.id, title: $0.q, count: $0.n, chain: $0.r.map { NoteSpan(from: $0[0], to: $0[1]) }) }
        topics = f.topics.map { ($0.title, $0.n) }
        shard = f.shard
    }

    /// The questions whose answers hold each verse, in the index's order. One that
    /// holds it in two parts is there twice, as on the site (ask.extra.tsx).
    func byVerse() -> [Int: [Int]] {
        var out: [Int: [Int]] = [:]
        for (i, q) in questions.enumerated() { for s in q.chain { for v in s.from...s.to { out[v, default: []].append(i) } } }
        return out
    }
}

/// The same with each question's other phrasings, ready to be matched as someone types.
struct AskIndex: Sendable {
    let titles: AskTitles
    /// Each question's other phrasings.
    let also: [[String]]
    var questions: [AskQuestion] { titles.questions }

    /// The questions that say a stem in any phrasing, and in their own wording.
    private let saying: [String: [Int32]]
    private let owning: [String: [Int32]]
    /// The question each wording opens: a question's own, else a phrasing only one of them uses.
    private let opens: [String: Int]

    /// The words of the subjects' names, each once, and for each subject its words' places here.
    let topicWords: [[UInt16]]
    let topicNames: [[Int]]
    private let topicsNamed: [String: [Int]]
    /// Every word the questions are asked in, and how often. Read only when a word is misspelt.
    private let spelling: ReadOnce<[String: Int]>

    /// The longest question kept: room for a few sentences of what happened.
    static let longest = 400

    private static let keep = AskWords.set(AskTables.keep)
    private static let telling = AskWords.set(AskTables.telling)
    private static let about = AskPattern(AskTables.about, ignoreCase: true)

    init(titles: AskTitles, also: [[String]]) {
        self.titles = titles
        self.also = also
        spelling = ReadOnce {
            var out: [String: Int] = [:]
            for w in AskWords.stop { out[w] = 1 }
            for s in titles.questions.map(\.title) + also.joined() { for w in AskWords.words(s) { out[w, default: 0] += 1 } }
            return out
        }
        var stems: [String: String] = [:]
        func stem(_ w: String) -> String {
            if let s = stems[w] { return s }
            let s = AskWords.stem(w)
            stems[w] = s
            return s
        }
        var saying: [String: [Int32]] = [:], owning: [String: [Int32]] = [:]
        /// Who says each wording, in the order they come.
        var said: [String: [Int]] = [:], titled: [String: [Int]] = [:]
        for (i, q) in titles.questions.enumerated() {
            for (k, phrase) in ([q.title] + (i < also.count ? also[i] : [])).enumerated() {
                let ws = AskWords.words(phrase)
                for w in ws where !AskWords.stop.contains(w) {
                    let s = stem(w)
                    if saying[s]?.last != Int32(i) { saying[s, default: []].append(Int32(i)) }
                    if k == 0, owning[s]?.last != Int32(i) { owning[s, default: []].append(Int32(i)) }
                }
                let key = Self.key(phrase, words: ws)
                if key.isEmpty { continue }
                if said[key]?.last != i { said[key, default: []].append(i) }
                if k == 0 { titled[key, default: []].append(i) }
            }
        }
        var opens = said.compactMapValues { $0.count == 1 ? $0[0] : nil }
        // Of two titles with the same words, "What does the Bible say about work?"
        // asks about the thing itself; "How should I treat the people who work for me?" does not.
        for (k, qs) in titled {
            if qs.count == 1 { opens[k] = qs[0]; continue }
            let about = qs.filter { Self.about.test(titles.questions[$0].title) }
            if about.count == 1 { opens[k] = about[0] }
        }
        self.saying = saying
        self.owning = owning
        self.opens = opens

        var places: [String: Int] = [:], words: [[UInt16]] = [], names: [[Int]] = [], named: [String: [Int]] = [:]
        for (i, t) in titles.topics.enumerated() {
            let ws = AskWords.content(t.title)
            names.append(ws.map { w in
                if let p = places[w] { return p }
                places[w] = words.count
                words.append(Array(w.utf16))
                return words.count - 1
            })
            if !ws.isEmpty { named[ws.joined(separator: " "), default: []].append(i) }
        }
        topicWords = words
        topicNames = names
        topicsNamed = named
    }

    // MARK: Words

    /// The words that must match for a question to open a prepared answer.
    static func key(_ s: String) -> String { key(s, words: AskWords.words(s)) }

    private static func key(_ s: String, words: [String]) -> String {
        func kept(_ ws: [String]) -> String { ws.filter { !AskWords.stop.contains($0) || keep.contains($0) }.joined(separator: " ") }
        // "What did Jesus say about himself" asks about Jesus.
        if words.count > 3, words[0] == "what" || words[0] == "how" {
            let t = String(String.UnicodeScalarView(s.unicodeScalars.map { $0 == "\u{2019}" || $0 == "\u{2018}" ? "'" : $0 }))
            if let rest = about.taken(from: t, with: "")?.rest {
                let k = kept(AskWords.words(rest))
                if !k.isEmpty { return k }
            }
        }
        return kept(words)
    }

    private static let inflections = Set(AskTables.inflect.split(separator: " ").map { Array($0.utf16) })
    private static let e = UInt16(UInt8(ascii: "e")), y = UInt16(UInt8(ascii: "y"))
    private static let ed = Array("ed".utf16), ing = Array("ing".utf16), er = Array("er".utf16), ers = Array("ers".utf16)
    private static let ies = Array("ies".utf16), ied = Array("ied".utf16)

    /// The same word or a plain form of it: prayer and prayers, sin and sinned,
    /// baby and babies, love and loving. Not treat and treaty, or let and letters.
    static func same(_ a: [UInt16], _ b: [UInt16]) -> Bool {
        let (s, l) = a.count <= b.count ? (a, b) : (b, a)
        guard s.first == l.first else { return false }
        if a == b { return true }
        guard s.count >= 3, l.starts(with: s.dropLast()) else { return false }
        if s.last == l[s.count - 1] {
            let rest = Array(l[s.count...])
            // teach -> teacher, but not moth -> mother or pet -> Peter.
            if rest == er || rest == ers { return s.count >= 5 }
            // sin -> sinned, sinning: the last letter doubled before the ending (not let -> letters).
            return inflections.contains(rest) || (rest.first == s.last && (rest.dropFirst().elementsEqual(ed) || rest.dropFirst().elementsEqual(ing)))
        }
        let rest = l[(s.count - 1)...]
        if s.last == e { return rest.elementsEqual(ing) }
        if s.last == y { return rest.elementsEqual(ies) || rest.elementsEqual(ied) }
        return false
    }

    static func same(_ a: String, _ b: String) -> Bool { same(Array(a.utf16), Array(b.utf16)) }

    /// True when the reader is asking rather than quoting: "why do we suffer", "is anger a sin?".
    static func looksLikeQuestion(_ q: String) -> Bool {
        let ws = AskWords.words(q)
        return AskWords.trimmed(q).hasSuffix("?") || (ws.count >= 2 && AskWords.question.contains(ws[0]))
    }

    /// True when the reader tells what is happening rather than asking: "my dad has dementia".
    /// A line that a verse holds word for word (`quoted`) is a verse being looked for.
    static func looksLikeTelling(_ q: String, quoted: Bool) -> Bool {
        !quoted && AskWords.content(q).count >= 2 && AskWords.words(q).contains(where: telling.contains)
    }

    /// True when `text`, a verse, holds the query's words in order: "my grace is sufficient for you".
    static func holds(_ text: String, words query: String) -> Bool {
        let q = AskWords.words(query)
        return q.count >= 3 && " \(AskWords.words(text).joined(separator: " ")) ".contains(" \(q.joined(separator: " ")) ")
    }

    /// The questions that hold at least `least` of these stems in their phrasings, with how many, in the index's order.
    func holding(_ stems: [String], least: Int) -> [(question: Int, hits: Int)] {
        let hits = count(stems, in: saying)
        return hits.indices.filter { hits[$0] >= least }.map { ($0, hits[$0]) }
    }

    private func count(_ stems: [String], in table: [String: [Int32]]) -> [Int] {
        var out = [Int](repeating: 0, count: questions.count)
        for s in stems { for q in table[s] ?? [] { out[Int(q)] += 1 } }
        return out
    }

    /// The prepared question asked in so many words, by its place.
    func exact(_ query: String) -> Int? {
        let k = Self.key(query)
        return k.isEmpty ? nil : opens[k]
    }

    // MARK: Matching

    /// What a search for `query` could be asking: questions first, then subjects. A
    /// query that reads as a question, or tells what someone is going through, gets up
    /// to `limit`; any other only an exact match, so a phrase from a verse is not
    /// crowded out. `quoted`: the best verse found holds the query word for word.
    func match(_ query: String, limit: Int = 3, quoted: Bool = false) -> [Asked] {
        if SearchEngine.isAboutEndingLife(query) { return [.care] }
        let ws = AskWords.content(query)
        if ws.isEmpty { return [] }
        let asking = Self.looksLikeQuestion(query) || Self.looksLikeTelling(query, quoted: quoted)
        let live = Asked.live(AskWords.first(AskWords.trimmed(query), Self.longest))
        // A few sentences of what happened: the verses gathered for them.
        if ws.count > 12 { return asking ? [live] : [] }
        let stems = ws.map(AskWords.stem), n = Double(stems.count)
        let opened = exact(query)
        var scored: [(asked: Asked, score: Double)] = []
        // Words in the question itself beat words only in its other phrasings.
        let own = count(stems, in: owning).map { Double($0) / n * 5 }
        // Most of the reader's words, and at least one.
        let hits = count(stems, in: saying), least = max(1, Int((n * 0.6).rounded(.up)))
        for q in questions.indices {
            if q == opened { scored.append((.question(q), 100 + own[q])) }
            else if asking, hits[q] >= least { scored.append((.question(q), 10 + Double(hits[q]) / n * 10 + own[q])) }
        }
        let whole = topicsNamed[ws.joined(separator: " ")] ?? []
        let named = asking ? topicWordsNamed(by: ws.map { Array($0.utf16) }) : []
        for i in asking ? Array(topicNames.indices) : whole {
            let t = topicNames[i]
            if t.isEmpty { continue }
            let exact = whole.contains(i)
            // A subject named by the reader's words, and covering at least half of them,
            // so "does God hear prayer" does not offer all of "God".
            guard exact || (t.count * 2 >= ws.count && t.allSatisfy { named[$0] }) else { continue }
            scored.append((.topic(i), (exact ? 50 : 5) + Double(t.count) + Double(min(titles.topics[i].count, 500)) / 1000))
        }
        let order = scored.indices.sorted { scored[$0].score != scored[$1].score ? scored[$0].score > scored[$1].score : $0 < $1 }
        var out = order.prefix(asking ? limit : min(limit, 2)).map { scored[$0].asked }
        // Any question at all: the verses gathered for the reader's own words, unless
        // a prepared question already says it exactly.
        if asking, !(order.first.map { scored[$0].score >= 100 } ?? false) { out.insert(live, at: 0) }
        return out
    }

    /// What a search offers to ask, beside its verses. A place that was typed is not a question.
    @concurrent func asked(for answer: SearchAnswer) async -> [Asked] {
        let q = answer.query
        if q.isEmpty || (answer.destination != nil && q.utf8.contains { $0 >= 48 && $0 <= 57 }) { return [] }
        // Search shows the verses for someone in danger itself.
        if SearchEngine.isAboutEndingLife(q) { return [] }
        let best = answer.rows.first.map { $0.pieces.map(\.text).joined() } ?? ""
        let rows = match(q, quoted: Self.holds(best, words: q))
        return answer.strange.isEmpty ? rows : again(q, misspelt: answer.strange, rows)
    }

    private static func isPrepared(_ asked: Asked) -> Bool { if case .question = asked { true } else { false } }

    // MARK: Misspelt

    /// What the words ask once their slips are put right, before what they ask as they
    /// stand. The site looks for them only as they stand.
    func again(_ query: String, misspelt: [String], _ rows: [Asked] = []) -> [Asked] {
        let readings = readings(query, misspelt: misspelt)
        // Someone in danger comes first, and only for a word that also sounds the same.
        if readings.contains(where: { $0.isClose && SearchEngine.isAboutEndingLife($0.text) }) { return [.care] + rows }
        guard !rows.contains(where: Self.isPrepared) else { return rows }
        let asks = readings.filter { !SearchEngine.isAboutEndingLife($0.text) }
        guard let first = asks.first else { return rows }
        if let opened = asks.lazy.compactMap({ exact($0.text) }).first {
            // The words with their slips would only ask the same once more.
            return [.question(opened)] + rows.filter { if case .live = $0 { false } else { true } }
        }
        // Short words are too easily read as others ("wifi" as wife) for anything less than a whole question.
        guard misspelt.allSatisfy({ AskWords.length($0) > 4 }) else { return rows }
        let more = match(first.text).filter { !rows.contains($0) }
        let prepared = more.filter(Self.isPrepared)
        return prepared.isEmpty && rows.isEmpty ? more : prepared + rows
    }

    /// The words as they may have been meant, the likeliest first.
    private func readings(_ query: String, misspelt: [String]) -> [(text: String, isClose: Bool)] {
        guard let known = try? spelling.get() else { return [] }
        var out: [(words: [String], isClose: Bool)] = [([], true)], changed = false
        for w in AskWords.words(query) {
            let near = misspelt.contains(w) && known[w] == nil ? Self.near(w, known) : []
            if !near.isEmpty { changed = true }
            out = near.isEmpty ? out.map { ($0.words + [w], $0.isClose) } : Array(near.flatMap { n in out.map { ($0.words + [n.word], $0.isClose && n.isClose) } }.prefix(9))
        }
        let end = AskWords.trimmed(query).hasSuffix("?") ? "?" : ""
        return changed ? out.map { ($0.words.joined(separator: " ") + end, $0.isClose) } : []
    }

    /// The words a slip or two away, as search finds them: those that sound alike first, then the most used.
    private static func near(_ w: String, _ known: [String: Int]) -> [(word: String, isClose: Bool)] {
        let typed = Array(w.utf16), limit = typed.count >= 7 ? 2 : 1, outline = AskBooks.skeleton(typed)
        guard typed.count >= 3, !w.contains(where: \.isNumber) else { return [] }
        var hits: [(word: String, isClose: Bool, far: Double, uses: Int)] = []
        for (word, uses) in known where word.utf8.first == w.utf8.first {
            let x = Array(word.utf16)
            guard abs(x.count - typed.count) <= limit else { continue }
            let slips = slips(typed, x)
            guard slips <= limit else { continue }
            let isClose = AskBooks.skeleton(x) == outline
            hits.append((word, isClose, Double(slips) - (isClose ? 0.5 : 0), uses))
        }
        guard let best = hits.map(\.far).min() else { return [] }
        return hits.filter { $0.far == best }.sorted { ($1.uses, $0.word) < ($0.uses, $1.word) }.prefix(3).map { ($0.word, $0.isClose) }
    }

    /// Letters left out, put in, changed, or swapped with the one beside them.
    private static func slips(_ a: [UInt16], _ b: [UInt16]) -> Int {
        var two: [Int] = [], one = Array(0...b.count)
        for i in 1...a.count {
            var now = [i]
            for j in stride(from: 1, through: b.count, by: 1) {
                var v = min(one[j] + 1, now[j - 1] + 1, one[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { v = min(v, two[j - 2] + 1) }
                now.append(v)
            }
            (two, one) = (one, now)
        }
        return one[b.count]
    }

    /// Return opens an answer when the words ask something; a plain word may only be looked for.
    static func opensOnReturn(_ asked: Asked) -> Bool { if case .topic = asked { false } else { true } }

    /// Which words of the subjects' names are one of `ws` or a form of it.
    func topicWordsNamed(by ws: [[UInt16]]) -> [Bool] {
        topicWords.map { t in ws.contains { Self.same($0, t) } }
    }

    // MARK: Names

    /// How a search row names what it would open: the words, and a quiet note.
    func label(_ asked: Asked) -> (title: String, note: String) {
        switch asked {
        case .question(let q): (questions[q].title, Self.verses(questions[q].count))
        case .topic(let t): (titles.topics[t].title, Self.verses(titles.topics[t].count))
        case .care: ("Help, and hope", "verses for this")
        case .live(let text): (text, "the verses on it")
        }
    }

    static func verses(_ n: Int) -> String { "\(n.formatted(commas)) verse\(n == 1 ? "" : "s")" }

    /// 1,234, wherever the phone is from, as the rest of the app's words are English.
    static let commas = IntegerFormatStyle<Int>(locale: Locale(identifier: "en_US"))
}
