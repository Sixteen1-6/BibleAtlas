// Ask the Bible, for any question: gather the verses that speak to it, with no
// words of ours. Nothing here interprets or writes; it only finds and ranks. A port
// of web/src/ui/ask/gather.ts, tested against it, which says why each number is
// what it is. Change that file first, then this one.
//
// 1. The question's own words are the concepts, each with its other forms ("die":
//    dies, died) and the words the Bible uses for it ("worry": anxious, troubled).
// 2. The BSB's text, Nave's subjects (as an index) and the prepared questions
//    closest to it point to verses.
// 3. Verses that hold all the concepts, sit in a matching subject, and are
//    cross-referenced by the others come first: the Bible pointing to itself. A
//    verse the question cites comes before them all, then the chapter it names.

import Foundation

struct Gathered: Sendable {
    /// Most direct first.
    var verses: [Int]
    /// The BSB words that carry the question, for highlighting.
    var marks: Set<String>
    /// The question's concepts and the words looked for under each.
    var concepts: [(word: String, forms: [String], found: Int)]
    /// Nave's subjects and prepared questions that pointed to verses.
    var subjects: [String]
    var questions: [String]
}

/// Verses, as a mark for each and how many there are.
private struct VerseSet {
    private(set) var has: [Bool]
    private(set) var count = 0
    init(_ n: Int) { has = [Bool](repeating: false, count: n) }
    mutating func add(_ v: Int) { if !has[v] { has[v] = true; count += 1 } }
    mutating func add(_ rs: [NoteSpan]) { for r in rs { for v in r.from...r.to where count < 4000 { add(v) } } }
    subscript(v: Int) -> Bool { has[v] }
    var all: [Int] { has.indices.filter { has[$0] } }
}

struct AskGather: Sendable {
    let atlas: Atlas
    let index: AskIndex
    let routing: AskRouting
    let quotes: AskQuotes
    let model: AskModel?
    /// The BSB's words, numbered as in atlas.englishWords.
    let base: Lexicon
    let answers: AskAnswers

    // MARK: The site's numbers

    private static let bibleWords: [String: [String]] = AskTables.bibleWords.split(separator: "|").reduce(into: [:]) { out, p in
        let kv = p.split(separator: "=")
        out[String(kv[0])] = kv[1].split(separator: ",").map(String.init)
    }
    private static let instead = AskWords.set(AskTables.instead), two = AskWords.set(AskTables.two)
    private static let filler = AskWords.set(AskTables.filler), times = AskWords.set(AskTables.spans)
    private static let oldSense = AskWords.set(AskTables.oldSense)
    private static let personal = AskPattern(AskTables.personal), why = AskPattern(AskTables.why), reason = AskPattern(AskTables.reason, ignoreCase: true)
    private static let phrases = AskTables.phrases.map { (AskPattern($0.0), $0.1.split(separator: ",").map(String.init)) }

    private static let wideSubject = 1500, most = 400, common = 2000, broad = 600, mostWords = 12
    private static let lean = (said: 0.5, score: 0.45, top: 3, weight: 3.0)
    private static let show = (top: 10, from: 5, parts: 3, pool: 10, meant: 5.8, agree: 2.3, words: 1.0, phrase: 1.2, links: 0.7, teaching: 1.9)
    private static let point = (seeds: 12, votes: 2, least: 2, wider: 3)
    private static let deep = (top: 20, parts: 3), cited = (votes: 5, top: 4), around = 2
    private static let answersWeights: [Double] = [-3.146, -0.3368, 0.9622, 0.0271, -0.029, 0.4689, -0.0481, 1.3681, 0.3167, 0.6776, 0.2496, 0.1724, 2.7034, 2.6248, 0.0153, 0.7915, -0.1078, 0.5738, -0.2234, 0.7936, -0.0095, 1.0914, -0.0302, -1.3242, 0.5741, -1.3416, -0.2142, 0.2064, -1.3089, 0.111, 1.6472]
    private static let offWeights: [Double] = [2.0612, 0.307, -0.9647, -0.4226, -0.1392, -0.8963, 0.0894, -1.4821, -0.1952, -1.04, -0.3081, -0.2528, -4.5293, -3.1625, 0.0608, -1.5675, 0.1491, -0.8418, 0.5623, -0.645, 0.0718, -0.6348, 0.5927, 1.0859, -0.4245, 0.0879, -0.1379, -0.5228, 0.7543, -0.4325, -1.3897]
    private static let offShare = 0.5, fitted = 80

    // MARK: Concepts

    private static let endings = ["", "s", "es", "d", "ed", "ing", "e", "ness", "ly", "ful"], longEndings = endings + ["er", "ers"]

    /// A word and the other forms of it the BSB uses: "die" is die, dies, died, dying.
    private func forms(_ w: String, stems: Bool) -> [String] {
        // "babies" is baby, not "bab"; and a stem only where an ending came off, so "here" does not become "her".
        var roots = [w]
        let st = AskWords.stem(w), cut = String(w.dropFirst(st.count))
        if AskWords.length(w) > 4, AskWords.ends(w, "ied") || AskWords.ends(w, "ies") { roots.append(AskWords.cut(w, 3) + "y") }
        else if stems, AskWords.length(st) >= 3, cut != "e", cut != "y", st != w { roots.append(st) }
        var out: [String] = []
        func add(_ f: String) { if base.find(f) != nil, !out.contains(f) { out.append(f) } }
        for r in roots {
            // "teacher" from "teach", but not "Peter" from "pet".
            for end in AskWords.length(r) >= 5 ? Self.longEndings : Self.endings { add(r + end) }
            if AskWords.ends(r, "e") { add(AskWords.cut(r, 1) + "ing") }
            if AskWords.ends(r, "y") { add(AskWords.cut(r, 1) + "ied") }
            if AskWords.ends(r, "ie") { add(AskWords.cut(r, 2) + "ying") }
        }
        return out
    }

    /// The BSB word a misspelt one was meant to be ("methusela", "freinds"). It must
    /// sound alike, so "anime" does not become "anise", nor "pills" "piles".
    private func meant(_ w: String) -> String? {
        let u = Array(w.utf16)
        if u.count < 5 || u.contains(where: { $0 >= 48 && $0 <= 57 }) { return nil }
        let most = u.count >= 7 ? 2 : 1, outline = AskBooks.skeleton(u)
        var best: String?, slips = most + 1, uses = 0
        for (i, x) in atlas.englishWords.enumerated() {
            guard x.utf16.first == u[0], abs(x.utf16.count - u.count) <= most else { continue }
            let k = Array(x.utf16)
            guard AskBooks.skeleton(k) == outline else { continue }
            let d = AskBooks.slips(u, k), n = Int(atlas.eOff[i + 1] - atlas.eOff[i])
            if d < slips || (d == slips && n > uses) { (best, slips, uses) = (x, d, n) }
        }
        return slips <= most ? best : nil
    }

    private func verses(with forms: [String]) -> VerseSet {
        var out = VerseSet(atlas.n)
        for f in forms {
            guard let i = base.find(f) else { continue }
            for p in Int(atlas.eOff[i])..<Int(atlas.eOff[i + 1]) { out.add(Int(atlas.eVerse[p])) }
        }
        return out
    }

    /// One thing the question asks about.
    private struct Concept {
        let word: String
        /// The BSB words looked for.
        let forms: [String]
        /// Words that name a subject for it, as they are or in another form.
        let names: [[UInt16]]
        /// The Bible's words for it, which name a subject only as they are.
        let exact: Set<[UInt16]>
        /// Its Bible phrases, which name a subject only whole.
        let phrases: [[String]]
        let marks: [String]
        var found: VerseSet
        /// Verses that hold one of its Bible phrases whole.
        let close: VerseSet

        /// Does a word of a subject's name name this? "Pul", a king, is not "pulled".
        func isNamed(_ t: [UInt16]) -> Bool {
            names.contains { t.count <= 3 ? $0 == t : AskIndex.same($0, t) } || exact.contains(t)
        }
    }

    /// Its own word and the Bible's words for it. A Bible word with a space is a phrase, found where all its words are.
    private func concept(_ word: String, _ bible: [String], own: Bool) -> Concept {
        let ownForms = own ? forms(word, stems: true) : []
        var all = ownForms, exact: [String] = [], phrases: [[String]] = []
        for x in bible {
            if x.contains(" ") { phrases.append(x.split(separator: " ").map(String.init)); continue }
            exact.append(x)
            // The Bible's words are chosen as they are, so no stems: "mastered" is not "master".
            all = AskWords.unique(all + forms(x, stems: false))
        }
        var found = verses(with: all), close = VerseSet(atlas.n), marks = all
        for ps in phrases {
            let sets = ps.map { verses(with: [$0]) }
            for v in sets[0].all where sets.allSatisfy({ $0[v] }) {
                found.add(v)
                close.add(v)
            }
            // "love the LORD your God": "love" marks the verse, "God" says little.
            for (p, s) in zip(ps, sets) where s.count < Self.common && !AskWords.content(p).isEmpty { marks.append(p) }
        }
        return Concept(word: word, forms: all, names: (own ? [word] + ownForms : []).map { Array($0.utf16) }, exact: Set(exact.map { Array($0.utf16) }), phrases: phrases, marks: marks, found: found, close: close)
    }

    /// A number as the BSB writes it in words: 40 is "forty", 700 "seven hundred".
    private static func inWords(_ n: Int) -> [String] {
        let ones = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
        let tens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
        if n < 20 { return [ones[n]] }
        if n < 100 { return [tens[n / 10]] + (n % 10 > 0 ? [ones[n % 10]] : []) }
        if n < 1000 { return [ones[n / 100], "hundred"] + (n % 100 > 0 ? inWords(n % 100) : []) }
        if n < 1_000_000 { return inWords(n / 1000) + ["thousand"] + (n % 1000 > 0 ? inWords(n % 1000) : []) }
        return []
    }

    /// 40 is also "forty", and 144000 "144,000".
    private static func said(_ w: String) -> [String] {
        guard AskWords.isNumber(w) else { return [] }
        guard let k = Int(w) else { return [] }
        let thousands = k >= 1000 ? ["\(k / 1000) \(String(repeating: "0", count: 3 - String(k % 1000).count))\(k % 1000)"] : []
        return ([inWords(k).joined(separator: " ")] + thousands).filter { !$0.isEmpty }
    }

    // MARK: Gathering

    func gather(_ asked: AskReading) -> Gathered {
        let a = atlas, n = a.n, question = asked.text, low = question.lowercased()
        var rest = AskBooks.owned(low, god: true)
        var concepts: [Concept] = []
        for (pattern, bible) in Self.phrases {
            guard let m = pattern.taken(from: rest, with: " ") else { continue }
            // A phrase with no Bible words only says how something is asked.
            if !bible.isEmpty { concepts.append(concept(AskWords.trimmed(m.words), bible, own: false)) }
            rest = m.rest
        }
        let phraseCount = concepts.count
        let personal = Self.personal.test(AskWords.joined(low))
        let toks = AskWords.split(AskBooks.marked(rest))
        let (named, used) = AskBooks.named(a, toks)
        rest = toks.enumerated().filter { !used.contains($0.offset) && !AskBooks.isMark($0.element) }.map(\.element).joined(separator: " ")
        let ws = AskWords.unique(AskWords.content(rest))
            // Two letters are a name in the BSB ("Er", "Ai"), not an "er" bill or an "ai" app.
            .filter { w in
                let number = AskWords.isNumber(w)
                return !Self.filler.contains(w) && !(personal && (Self.times.contains(w) || number)) && (AskWords.length(w) > 2 || number || Self.two.contains(w))
            }
            .map { w in Self.bibleWords[w] != nil || Self.instead.contains(w) || !forms(w, stems: true).isEmpty ? w : meant(w) ?? w }
            .prefix(max(0, Self.mostWords - phraseCount))
        for w in ws {
            let said = Self.said(w)
            concepts.append(concept(w, said.isEmpty ? Self.bibleWords[w] ?? Self.bibleWords[AskWords.stem(w)] ?? [] : said, own: !Self.instead.contains(w)))
        }

        // Nave's subjects named by the concepts. One as wide as "God" says little about one question.
        let naming = concepts.map { c in index.topicWords.map(c.isNamed) }
        let phrased = concepts.map { c in c.phrases.map { $0.map { p in index.topicWords.map { AskIndex.same(Array(p.utf16), $0) } } } }
        var subjects: [(topic: Int, covers: [Int])] = []
        for (i, ts) in index.topicNames.enumerated() {
            let t = index.titles.topics[i]
            if ts.isEmpty || ts.count > 2 || t.count > Self.wideSubject || Self.oldSense.contains(t.title) { continue }
            if let whole = phrased.firstIndex(where: { $0.contains { ps in ps.count == ts.count && zip(ps, ts).allSatisfy { $0[$1] } } }) {
                subjects.append((i, [whole]))
                continue
            }
            let covers = ts.map { t in naming.firstIndex { $0[t] } }
            if !covers.contains(nil) { subjects.append((i, AskWords.unique(covers.compactMap { $0 }))) }
        }
        // Those that cover most of the question, then the largest.
        let sizes = subjects.map { index.titles.topics[$0.topic].count }
        let chosen = subjects.indices.sorted { x, y in
            if subjects[x].covers.count != subjects[y].covers.count { return subjects[x].covers.count > subjects[y].covers.count }
            return sizes[x] != sizes[y] ? sizes[x] > sizes[y] : x < y
        }.prefix(4).map { subjects[$0] }

        // The question as the word-meaning model reads it.
        let direction = model?.direction(question)
        let stems = ws.map(AskWords.stem)
        let matching = stems.isEmpty ? [] : index.holding(Array(stems), least: max(1, Int((Double(stems.count) * 0.6).rounded(.up)))).map(\.question)
        // The closest prepared questions, by their words and by what people mean by
        // such words, each once at its higher score.
        var lean: [(question: Int, score: Double)] = routing.routes(question, limit: Self.lean.top)
            .filter { $0.said >= Self.lean.said && $0.score >= Self.lean.score && asked.couldMean($0.question) }.map { ($0.question, $0.score) }
        let likeliest = asked.meanings(max(Self.show.top, Self.deep.top)), nearest = Array(likeliest.prefix(Self.show.top))
        // The first parts of the chains of more of the likeliest prepared questions.
        var likely: [Int: Double] = [:], likelyOrder: [Int] = []
        for (q, p) in likeliest.prefix(Self.deep.top) {
            for r in index.questions[q].chain.prefix(Self.deep.parts) {
                for v in r.from...min(r.to, r.from + 2) where p > likely[v] ?? 0 {
                    if likely[v] == nil { likelyOrder.append(v) }
                    likely[v] = p
                }
            }
        }
        for (q, _) in nearest.prefix(Self.lean.top) {
            if let i = lean.firstIndex(where: { $0.question == q }) { lean[i].score = 1 } else { lean.append((q, 1)) }
        }

        // A verse Nave's lists under a subject holds that subject's concepts, as a verse
        // that says the word does; but not where it uses the subject as a figure.
        var reach = concepts.map(\.found), inTopic = VerseSet(n), cited = VerseSet(n)
        for s in chosen {
            guard let t = answers.topic(s.topic) else { continue }
            var figure = VerseSet(n), lit = VerseSet(n)
            figure.add(t.figures)
            lit.add(t.all)
            for v in lit.all where !figure[v] {
                inTopic.add(v)
                for c in s.covers { reach[c].add(v) }
            }
            cited.add(t.top)
        }
        // A prepared question with these words only leans toward its verses.
        for q in matching {
            guard let set = answers.wider(q) else { continue }
            inTopic.add(set.all)
            cited.add(set.top)
        }

        // How much of the question each verse holds, rarer concepts counting more.
        var usable = concepts.indices.filter { reach[$0].count > 0 && Double(reach[$0].count) < Double(n) * 0.2 }
        // A word the Bible does not use, with only broad words beside it ("is gambling a
        // sin"): verses that hold only "sin" would not answer it.
        if reach.contains(where: { $0.count == 0 }), usable.allSatisfy({ reach[$0].count > Self.broad }) { usable = [] }
        // A phrase is what the person is going through; the words beside it say where.
        let weights = usable.map { log(1 + Double(n) / Double(reach[$0].count)) * ($0 < phraseCount ? 1.5 : 1) }
        let sum = weights.reduce(0, +), mass = sum == 0 ? 1 : sum
        var text = [Double](repeating: 0, count: n)
        for (i, w) in zip(usable, weights) { for v in 0..<n where reach[i][v] { text[v] += w / mass } }
        let holds = usable.isEmpty ? [] : (0..<n).filter { v in usable.contains { reach[$0][v] } }

        // Verses that hold enough of the question (all of it when it has one or two
        // concepts). When too few hold that much, the closest come back.
        var candidates = VerseSet(n), floor = usable.count <= 2 ? 0.99 : 0.75
        while true {
            for v in holds where text[v] >= floor { candidates.add(v) }
            if candidates.count >= 12 || floor < 0.3 { break }
            floor -= 0.2
        }
        // A book or chapter the question names: its verses come first, and when little
        // else is asked ("what is leviticus about"), its best-known verses.
        let chapters = named.filter(\.isChapter)
        func within(_ v: Int, _ bs: [AskBooks.Named]) -> Bool { bs.contains { $0.holds(v) } }
        if !named.isEmpty {
            let scope = chapters.isEmpty ? named : chapters
            var inside = VerseSet(n)
            for v in candidates.all + holds where within(v, scope) { inside.add(v) }
            if inside.count < 12 {
                let pool = scope.flatMap { $0.from..<$0.to }.sorted { a.rank[$0] != a.rank[$1] ? a.rank[$0] > a.rank[$1] : $0 < $1 }
                for v in pool.prefix(40) { inside.add(v) }
            }
            candidates = inside
        }

        // The chains of the prepared questions that come closest: Scripture already
        // gathered for what was asked, or for a life like the one told of.
        var leaning: [Int: Double] = [:]
        for l in lean {
            for (j, r) in index.questions[l.question].chain.enumerated() {
                let s = l.score * (1 - 0.05 * Double(j))
                for v in r.from...min(r.to, r.from + 2) where s > leaning[v] ?? 0 { leaning[v] = s }
            }
        }
        for v in leaning.keys { candidates.add(v) }
        // The most-cited verses of the wider sets of the questions it most likely means.
        var widerTop = VerseSet(n)
        for (q, _) in nearest.prefix(Self.point.wider) { if let set = answers.wider(q) { widerTop.add(set.top) } }
        for v in widerTop.all { candidates.add(v) }

        let marks = Set(usable.flatMap { concepts[$0].marks }), marked = Set(marks.compactMap(base.find))
        let isWhy = Self.why.test(low)
        var known: [Int: (dense: Double, reason: Bool)] = [:]
        /// A verse that is about the question, not one that only mentions it in passing; and whether it gives a reason.
        func read(_ v: Int) -> (dense: Double, reason: Bool) {
            if let k = known[v] { return k }
            var all = 0, hits = 0, t = a.bsb[v]
            t.withUTF8 { Words.each(in: $0) { w, _, _, _ in
                all += 1
                if let id = base.find(w), marked.contains(id) { hits += 1 }
            } }
            let k = (all > 0 ? min(1, Double(hits) / Double(all) * 6) : 0, isWhy && !t.isEmpty && Self.reason.test(t))
            known[v] = k
            return k
        }
        func teaching(_ v: Int) -> Double { AskTables.teaching[a.books[Int(a.verseBook[v])].genre] ?? 0 }
        func isClose(_ v: Int) -> Bool { usable.contains { concepts[$0].close[v] } }
        var score: [Int: Double] = [:]
        func scored(_ v: Int) -> Double {
            let r = read(v)
            let book = within(v, chapters) ? 1.2 : within(v, named) ? 0.8 : 0
            let found = 3.5 * text[v] + (inTopic[v] ? 0.6 : 0) + (cited[v] ? 0.6 : 0) + 0.5 * Double(a.rank[v])
            return found + 0.6 * r.dense + teaching(v) + (r.reason ? 0.4 : 0) + (isClose(v) ? 0.5 : 0) + book + Self.lean.weight * (leaning[v] ?? 0)
        }
        for v in candidates.all { score[v] = scored(v) }
        func ranked() -> [Int] { score.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key) }

        // Verses the best found point to, by the Bible's own cross-references.
        var pointed: [Int: Int] = [:]
        for u in ranked().prefix(Self.point.seeds) {
            var to: Set<Int> = []
            for e in Int(a.xOff[u])..<Int(a.xOff[u + 1]) where Int(a.xVotes[e]) >= Self.point.votes { to.insert(Int(a.xDst[e])) }
            for l in a.linksIn(u) where l.votes >= Self.point.votes { to.insert(l.from) }
            for v in to where v != u { pointed[v, default: 0] += 1 }
        }
        for (v, c) in pointed where c >= Self.point.least && !candidates[v] {
            candidates.add(v)
            score[v] = scored(v)
        }

        // The Bible pointing to itself: links among the best candidates count.
        let best = Array(ranked().prefix(200))
        var inBest = VerseSet(n)
        for v in best { inBest.add(v) }
        func linked(_ v: Int) -> Int {
            var links = 0
            for e in Int(a.xOff[v])..<Int(a.xOff[v + 1]) where a.xVotes[e] >= 2 && inBest[Int(a.xDst[e])] { links += 1 }
            for l in a.linksIn(v) where l.votes >= 2 && inBest[l.from] { links += 1 }
            return min(links, 6)
        }
        for v in best { score[v]! += 0.15 * Double(linked(v)) }
        let found = ranked()

        // For each verse in the closest prepared questions' chains, how sure the matcher
        // is of the surest that holds it, how many hold it, and whether one of the
        // closest holds it among its first parts.
        var held: [Int: (likely: Double, count: Int, isFirst: Bool)] = [:], heldOrder: [Int] = []
        for (k, near) in nearest.enumerated() {
            var seen: Set<Int> = []
            for (j, r) in index.questions[near.0].chain.enumerated() {
                for v in r.from...min(r.to, r.from + 2) where seen.insert(v).inserted {
                    if held[v] == nil { heldOrder.append(v) }
                    var h = held[v] ?? (0, 0, false)
                    h.likely = max(h.likely, near.1)
                    h.count += 1
                    if k < Self.show.from, j < Self.show.parts { h.isFirst = true }
                    held[v] = h
                }
            }
        }
        let pool = AskWords.unique(found.prefix(Self.show.pool) + heldOrder.filter { held[$0]!.isFirst })
        var shown: [Int: Double] = [:]
        for v in pool {
            let h = held[v], first = Self.show.meant * (h?.likely ?? 0) + Self.show.agree * Double(min(h?.count ?? 0, 5)) / 5
            shown[v] = first + Self.show.words * text[v] + Self.show.phrase * (isClose(v) ? 1 : 0) + Self.show.links * Double(linked(v)) / 6 + Self.show.teaching * teaching(v)
        }

        // A verse the question cites comes first, or one it quotes from memory when none
        // is cited; then its strongest links and the verses either side of it.
        func isThere(_ v: Int) -> Bool { !a.bsb[v].isEmpty }
        let verses = named.filter(\.isVerse)
        let quoted = verses.isEmpty ? quotes.verses(in: question) : []
        let cites = (verses.flatMap { $0.from..<$0.to } + quoted).filter(isThere)
        // Not among Solomon's proverbs (Proverbs 10 to 29), where each saying stands alone.
        func isSaying(_ v: Int) -> Bool {
            let p = a.place(of: v)
            return a.books[p.book].name == "Proverbs" && (10...29).contains(p.chapter)
        }
        var around: [Int] = []
        for d in 1...Self.around {
            for b in verses where !isSaying(b.from) { around += [b.to - 1 + d, b.from - d].filter { within($0, chapters) && isThere($0) } }
        }
        for d in 1...Self.around {
            for q in quoted where !isSaying(q) {
                around += [q + d, q - d].filter { $0 >= 0 && $0 < n && a.place(of: $0) == a.place(of: q) && !quoted.contains($0) && isThere($0) }
            }
        }
        var linkedTo: [Int] = []
        if !cites.isEmpty {
            var votes: [Int: Int] = [:]
            let skip = Set(cites + around)
            func add(_ v: Int, _ c: Int) { if c >= Self.cited.votes, c > votes[v] ?? 0, !skip.contains(v), isThere(v) { votes[v] = c } }
            for u in cites {
                for e in Int(a.xOff[u])..<Int(a.xOff[u + 1]) { add(Int(a.xDst[e]), Int(a.xVotes[e])) }
                for l in a.linksIn(u) { add(l.from, l.votes) }
            }
            linkedTo = votes.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(Self.cited.top).map(\.key)
        }
        var first = cites
        for k in 0..<max(linkedTo.count, around.count) { first += linkedTo.dropFirst(k).prefix(1) + around.dropFirst(k).prefix(1) }

        if !named.isEmpty {
            // Its own verses first: the chapter's, then those outside the book. Other
            // chapters of a named book come last, as most were about something else.
            func place(_ v: Int) -> Int { chapters.isEmpty ? (within(v, named) ? 0 : 1) : within(v, chapters) ? 0 : within(v, named) ? 2 : 1 }
            let places = found.map(place)
            for p in 0...2 { first += found.indices.filter { places[$0] == p }.map { found[$0] } }
        } else {
            // Otherwise how likely each is to answer the asker, less half how likely to be off topic.
            let rows = AskWords.unique(pool + found.prefix(Self.fitted) + likelyOrder)
            let firstTen = Set(found.prefix(10)), sure = nearest.first?.1 ?? 0
            let weak: Double = usable.isEmpty || (rows.map { text[$0] }.max() ?? 0) < 0.5 ? 1 : 0
            let fit = rows.map { v -> Double in
                let h = held[v], likelyHeld = h?.likely ?? 0, chains = Double(h?.count ?? 0), words = text[v], phrase: Double = isClose(v) ? 1 : 0
                var near = 0.0
                if let direction, isThere(v), let e = model?.direction(a.bsb[v]) { for d in e.indices { near += direction[d] * e[d] } }
                let r = read(v)
                var x: [Double] = [1, pool.contains(v) ? 1 : 0, words, inTopic[v] ? 1 : 0, cited[v] ? 1 : 0, Double(a.rank[v]), r.dense]
                x += [teaching(v), r.reason ? 1 : 0, phrase, leaning[v] ?? 0, Double(linked(v)) / 6, likelyHeld, min(chains, 5) / 5]
                x += [h?.isFirst == true ? 1 : 0, near, widerTop[v] ? 1 : 0, Double(min(pointed[v] ?? 0, 5)) / 5, (score[v] ?? 0) / 5]
                x += [(shown[v] ?? 0) / 5, firstTen.contains(v) ? 1 : 0, weak * likelyHeld, weak * near, weak * words, sure * likelyHeld, sure, weak]
                x += [h?.isFirst == true ? likelyHeld : 0, near * chains / 5, words * phrase, likely[v] ?? 0]
                func chance(_ w: [Double]) -> Double {
                    var z = 0.0
                    for k in w.indices { z += w[k] * x[k] }
                    return 1 / (1 + exp(-z))
                }
                return chance(Self.answersWeights) - Self.offShare * chance(Self.offWeights)
            }
            first += rows.indices.sorted { fit[$0] != fit[$1] ? fit[$0] > fit[$1] : $0 < $1 }.map { rows[$0] }
        }
        return Gathered(
            verses: Array(AskWords.unique(first + found).prefix(Self.most)),
            marks: marks,
            concepts: concepts.indices.map { (concepts[$0].word, concepts[$0].forms, reach[$0].count) },
            subjects: chosen.map { index.titles.topics[$0.topic].title },
            questions: AskWords.unique((lean.map(\.question) + matching).map { index.questions[$0].title })
        )
    }
}
