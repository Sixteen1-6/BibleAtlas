// English search over the BSB: a port of web/src/data/search.ts, tested against
// it (search-fixtures.json). Change that file first, then this one.
//
// Two stages. The index finds every verse that holds any query word (or a close
// form of it), scored by how much of the query it covers, rare words counting
// more. Then the best few hundred are ranked by word order, so the verse whose
// wording matches the phrase someone typed comes first.
//
// A word also matches its other forms ("loved" finds "love"), King James
// wording, small typos ("shepard"), words translations swap for one another at
// a lower weight, and, for the word still being typed, any word it starts.
// With `ExtraIndex`, KJV and ASV wording counts too, and numbers and joined
// words match however they are written.

import Foundation

struct SearchResult: Sendable {
    /// First verse of each result.
    var verses: [Int] = []
    /// How many verses each covers: 1, or 2 when the words were spread over a verse and the next.
    var spans: [Int] = []
    /// The translation whose wording matched best, when it was not the BSB.
    var via: [String?] = []
    /// How many verses hold every query word (or a form of it).
    var total = 0
    /// Every word that matched, for marking.
    var words: Set<String> = []
    /// Query words that matched nothing at all.
    var unknown: [String] = []
    /// Typos read as other words: "shepard", ["shepherd"].
    var guesses: [(typed: String, read: [String])] = []
}

struct EnglishSearch: Sendable {
    let atlas: Atlas
    /// The BSB's words, numbered as in atlas.englishWords.
    let base: Lexicon
    /// KJV and ASV wording: search works without it and gets better with it.
    var extra: ExtraIndex?

    init(atlas: Atlas) {
        self.atlas = atlas
        var words = Lexicon(capacity: atlas.englishWords.count)
        for w in atlas.englishWords { _ = words.add(w) }
        base = words
    }

    private var lexicon: Lexicon { extra?.lexicon ?? base }

    // MARK: Word lists

    /// King James (and other older) wording -> the words the BSB uses.
    private static let older: [String: [String]] = [
        "thou": ["you"], "thee": ["you"], "ye": ["you"], "thy": ["your"], "thine": ["your", "yours"], "thyself": ["yourself"],
        "shalt": ["shall", "will"], "wilt": ["will"], "hath": ["has", "have"], "hast": ["have", "has"], "hadst": ["had"], "doth": ["does"],
        "dost": ["do"], "didst": ["did"], "art": ["are"], "canst": ["can"], "unto": ["to"], "saith": ["says", "said"], "spake": ["spoke"],
        "shew": ["show"], "whosoever": ["whoever", "everyone"], "whatsoever": ["whatever"], "wherefore": ["therefore"], "begat": ["fathered"],
        "brethren": ["brothers"], "ere": ["before"], "nay": ["no"], "yea": ["yes"], "verily": ["truly"], "charity": ["love"], "ghost": ["spirit"],
        "kill": ["murder"], "sufficeth": ["sufficient", "enough"], "peradventure": ["perhaps"], "lest": ["so"], "vanity": ["futility"],
        "vanities": ["futilities"], "mansions": ["rooms"], "labour": ["labor"], "neighbour": ["neighbor"], "honour": ["honor"], "saviour": ["savior"],
    ]

    /// Small words left unmarked in results.
    private static let quiet = Set("a an and are as at be but by for from had has have he her him his i in is it its me my no not of on or our she so that the their them they this to us was we were who will with you your".split(separator: " ").map(String.init))

    /// Words translations use for one another. Each group's words stand in for
    /// each other at a lower weight than a word's own forms.
    private static let swapGroups: [[String]] = [
        ["look", "looks", "see", "sees", "behold"],
        ["steadfast", "lovingkindness", "unfailing", "devotion", "mercy", "kindness"],
        ["anxious", "anxiety", "worry", "worried", "careful"],
        ["afraid", "fear", "fearful", "dismayed", "terrified"],
        ["everlasting", "eternal", "forever"],
        ["compassion", "mercy", "pity"],
        ["jehovah", "lord"],
        ["wrath", "anger", "fury"],
        ["glad", "joy", "rejoice", "joyful"],
        ["trouble", "tribulation", "distress", "affliction"],
        ["perish", "destroyed", "die"],
        ["strong", "mighty", "strength"],
        ["courage", "courageous"],
        ["savior", "saviour", "deliverer", "redeemer"],
        ["save", "deliver", "rescue"],
        ["iniquity", "iniquities", "sin", "sins", "transgression", "transgressions"],
        ["righteous", "just", "upright"],
        ["wicked", "evil", "ungodly"],
        ["weary", "tired", "faint"],
        ["heavy", "burdened", "laden"],
        ["rest", "repose"],
        ["children", "sons", "offspring"],
        ["faithful", "trustworthy"],
        ["trust", "rely", "hope"],
        ["abide", "remain", "dwell", "live"],
        ["grace", "favor", "favour"],
        ["comfort", "console", "encourage"],
        ["seek", "search", "look"],
        ["heaven", "heavens", "sky"],
        ["nations", "gentiles", "peoples"],
        ["meek", "humble", "gentle"],
        ["labor", "labour", "work", "toil"],
        ["spirit", "ghost"],
        ["spoke", "said", "spake"],
        ["gift", "present", "offering"],
        ["worry", "troubled"],
    ]
    private static let swaps: [String: Set<String>] = {
        var out: [String: Set<String>] = [:]
        for g in swapGroups { for w in g { out[w, default: []].formUnion(g.filter { $0 != w }) } }
        return out
    }()

    // MARK: Forms and typos

    private static let suffixes = ["eth", "est", "ing", "ed", "es", "s", "d", "ly"]
    private static let endings = ["", "s", "es", "d", "ed", "ing", "eth", "est"]

    /// Other forms of a word that are in the text: "loved" -> love, loves, loving.
    private func forms(_ w: String, _ lexicon: Lexicon) -> [Int] {
        var stems: Set<String> = [w]
        for s in Self.suffixes where w.utf16.count - s.utf16.count >= 3 && w.hasSuffix(s) {
            let stem = String(w.dropLast(s.count))
            stems.insert(stem)
            stems.insert(stem + "e")
            // "begged" -> "beg"
            let units = Array(stem.utf16.suffix(2))
            if stem.utf16.count >= 4, units[0] == units[1] { stems.insert(String(stem.dropLast())) }
        }
        var out: [Int] = []
        for stem in stems {
            for s in Self.endings {
                let f = stem + s
                if f != w, let id = lexicon.find(f) { out.append(id) }
            }
            if stem.hasSuffix("e") {
                let f = stem.dropLast() + "ing"
                if f != w, let id = lexicon.find(String(f)) { out.append(id) }
            }
        }
        return out
    }

    /// Edit distance with adjacent swaps, giving up once it exceeds `limit`.
    private static func distance(_ a: [UInt8], _ b: UnsafeBufferPointer<UInt8>, _ limit: Int, _ d: inout [Int]) -> Int {
        let n = a.count, m = b.count, w = m + 1
        if abs(n - m) > limit { return limit + 1 }
        if d.count < (n + 1) * w { d = [Int](repeating: 0, count: (n + 1) * w) }
        for j in 0..<w { d[j] = j }
        for i in 1...n {
            d[i * w] = i
            var least = i
            for j in 1..<w {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                var v = min(d[(i - 1) * w + j] + 1, d[i * w + j - 1] + 1, d[(i - 1) * w + j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { v = min(v, d[(i - 2) * w + j - 2] + 1) }
                d[i * w + j] = v
                least = min(least, v)
            }
            if least > limit { return limit + 1 }
        }
        return d[n * w + m]
    }

    /// Consonant outline: "shepard" and "shepherd" both read "shprd".
    private static func skeleton(_ w: some Collection<UInt8>) -> [UInt8] {
        var out = [w.first!]
        for c in w.dropFirst() where !"aeiouyh".utf8.contains(c) {
            // Repeats collapse, but never into the first letter.
            if out.count > 1, out.last == c { continue }
            out.append(c)
        }
        return out
    }

    /// BSB words within one or two typos of `w` ("shepard" -> shepherd). Among
    /// equally close words, ones that sound alike win, then common ones.
    private func nearWords(_ word: String) -> [Int] {
        // Every BSB word is plain ASCII, so any other letter counts as one that matches none.
        let w = word.utf16.map { $0 < 128 ? UInt8($0) : 255 }
        func isDigit(_ c: UInt8) -> Bool { c >= 48 && c <= 57 }
        if w.count < 4 || w.contains(where: isDigit) { return [] }
        let limit = w.count >= 7 ? 2 : 1
        let outline = Self.skeleton(w)
        var hits: [(id: Int, d: Double, uses: Int)] = []
        var scratch: [Int] = []
        base.withBytes { bytes, ends in
            for id in 0..<base.count {
                let x = UnsafeBufferPointer(rebasing: bytes[Int(ends[id])..<Int(ends[id + 1])])
                if abs(x.count - w.count) > limit || x.contains(where: isDigit) { continue }
                let typos = Self.distance(w, x, limit, &scratch)
                if typos > limit { continue }
                // Sounding alike counts as half a typo closer.
                hits.append((id, Double(typos) - (Self.skeleton(x) == outline ? 0.5 : 0), Int(atlas.eOff[id + 1] - atlas.eOff[id])))
            }
        }
        guard let best = hits.map(\.d).min() else { return [] }
        // The Bible does not name itself, so "bibel" would be read as Babel. The site still does.
        if w.first == UInt8(ascii: "b"), Array("bible".utf8).withUnsafeBufferPointer({ Self.distance(w, $0, 1, &scratch) }) <= 1 { return [] }
        return hits.filter { $0.d == best }.sorted { ($1.uses, $0.id) < ($0.uses, $1.id) }.prefix(3).map(\.id)
    }

    // MARK: Reading the query

    private struct Term {
        /// The word as typed (normalized).
        let text: String
        /// Word -> how well it stands for the typed word, in hundredths (100 = exactly).
        var alts: [Int: UInt8] = [:]
        /// Read as a typo of these words.
        var guessed: [Int] = []
        /// The words as typed, when folding changed them ("seven thousand").
        let typed: String?

        mutating func put(_ id: Int, _ weight: UInt8) { alts[id] = max(alts[id] ?? 0, weight) }
    }

    /// Where `key` is or would be among the BSB's words, which are in order.
    private func lowerBound(_ key: String) -> Int {
        let words = atlas.englishWords
        var lo = 0, hi = words.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if words[mid].utf8.lexicographicallyPrecedes(key.utf8) { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    /// `raw` is the word as typed when folding changed it ("honour" for honor).
    private func term(_ w: String, typing: Bool, raw: String? = nil) -> Term {
        let lexicon = lexicon
        var t = Term(text: w, typed: raw)
        if let id = lexicon.find(w) { t.put(id, 100) }
        let isNumber = w.hasPrefix("#")
        // Until the extra index is ready, the folded form may not be found yet.
        // After, "three" still finds "three thousand", below verses that say three.
        if let raw, !raw.contains(" "), extra == nil || isNumber {
            if let id = lexicon.find(raw) { t.put(id, extra == nil ? 100 : 60) }
            // "thousand" finds "thousands".
            if isNumber { for id in forms(raw, lexicon) { t.put(id, extra == nil ? 80 : 48) } }
        }
        let older = (Self.older[w] ?? [])
        for x in older { if let id = lexicon.find(x) { t.put(id, 95) } }
        for id in forms(w, lexicon) { t.put(id, 80) }
        for x in older { for id in forms(x, lexicon) { t.put(id, 70) } }
        for x in Self.swaps[w] ?? [] { if let id = lexicon.find(x) { t.put(id, 60) } }
        let start = raw ?? w
        if typing, start.utf16.count >= 2 {
            var i = lowerBound(start), k = 0
            while i < atlas.englishWords.count, k < 64, atlas.englishWords[i].utf8.starts(with: start.utf8) {
                t.put(i, 85)
                i += 1
                k += 1
            }
        }
        if t.alts.isEmpty {
            t.guessed = nearWords(w)
            for id in t.guessed { t.put(id, 70) }
        }
        return t
    }

    /// Spoken short forms the Bible writes out ("it's" is "it is", not "it").
    /// A letter just before or after means a longer word.
    private static let spokenForms: [(NSRegularExpression, String)] = [
        ("(it|that|there|here|he|she|what|who|where|how)['’]s", "$1 is"),
        ("(i|you|we|they|he|she|it)['’]ll", "$1 will"),
        ("i['’]m", "i am"),
        ("(you|we|they)['’]re", "$1 are"),
        ("(i|you|we|they)['’]ve", "$1 have"),
        ("won['’]t", "will not"),
        ("let['’]s", "let us"),
    ].map { (try! NSRegularExpression(pattern: "(?<![A-Za-z0-9_])\($0.0)(?![A-Za-z0-9_])", options: .caseInsensitive), $0.1) }

    private static func spoken(_ q: String) -> String {
        guard q.contains(where: { $0 == "'" || $0 == "’" }) else { return q }
        return spokenForms.reduce(q) { s, form in
            form.0.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: form.1)
        }
    }

    /// A word that can be half of one typed in two parts ("peace makers").
    static func isPlainWord(_ w: String) -> Bool {
        w.utf16.count >= 3 && !quiet.contains(w) && w.utf16.first! > 57
    }

    /// The one word that two typed words make in the Bible, which never writes them apart.
    private func joined(_ x: String, _ y: String, _ extra: ExtraIndex) -> String? {
        guard Self.isPlainWord(x), Self.isPlainWord(y), extra.lexicon.find(x + y) != nil else { return nil }
        if let a = extra.lexicon.find(x), let b = extra.lexicon.find(y), extra.isApart(a, b) { return nil }
        return x + y
    }

    private func terms(of query: String) -> [Term] {
        let (words, breaks) = Words.list(Self.spoken(query))
        guard let last = words.last else { return [] }
        // A last word that spoken() wrote out ("it's") is finished, not being typed.
        let tail = String(query.reversed().prefix { !$0.isWhitespace }.reversed())
        let typing = !tail.isEmpty && Self.spoken(tail) == tail

        var out: [Term] = []
        let spans = Fold.spans(words, breaks: breaks)
        var k = 0
        while k < spans.count {
            let f = spans[k]
            if let extra, k + 1 < spans.count, case let g = spans[k + 1], f.count == 1, g.count == 1, !breaks[g.from], let w = joined(words[f.from], words[g.from], extra) {
                out.append(term(w, typing: typing && g.to == words.count))
                k += 2
                continue
            }
            let isLast = typing && f.to == words.count
            let text = Fold.text(f, in: words)
            if f.count > 1 {
                // Folded forms of several words are only in the extra index. Until it
                // is ready, or when no verse has that number ("forty and four thousand"
                // is part of 144,000), look for the words one by one.
                if let extra, extra.lexicon.find(text) != nil {
                    out.append(term(text, typing: false, raw: words[f.from..<f.to].joined(separator: " ")))
                } else {
                    for i in f.from..<f.to { out.append(term(words[i], typing: isLast && i == f.to - 1)) }
                }
            } else {
                let raw = words[f.from]
                out.append(term(text, typing: isLast, raw: raw != text ? raw : nil))
            }
            k += 1
        }

        // A number still being typed ("seven thous"): the last word also stands for
        // the numbers it could finish. The words before it still count on their own.
        if let extra, typing, words.count >= 2, last.utf16.count >= 2, !breaks[words.count - 1], !Fold.numberWords.contains(last) {
            for c in Fold.numberWords where c.hasPrefix(last) {
                let whole = Array(words.dropLast()) + [c]
                guard let f = Fold.spans(whole, breaks: breaks).last, f.count >= 2, case .number = f.kind, let id = extra.lexicon.find(Fold.text(f, in: whole)) else { continue }
                // So does the start of that number ("seven" in "seven thous").
                let before = Set(words[f.from..<(words.count - 1)])
                for u in 0..<(out.count - 1) where out[u].text.hasPrefix("#") {
                    if let typed = out[u].typed, typed.split(separator: " ").allSatisfy({ before.contains(String($0)) }) { out[u].put(id, 90) }
                }
                out[out.count - 1].put(id, 90)
            }
        }
        return out
    }

    // MARK: Word order

    /// The words each query word matches, by a small number for each matching
    /// word (0 is any other word), so a verse is read once and then compared by number.
    private struct Match {
        let terms: Int
        /// Word number -> small number.
        var small: [UInt16]
        private var isNumber: [Bool] = [false]
        /// Small number * terms + query word -> whether it stands for it.
        private var stands: [Bool]

        init(_ terms: [Term], _ lexicon: Lexicon) {
            self.terms = terms.count
            small = [UInt16](repeating: 0, count: lexicon.count)
            stands = [Bool](repeating: false, count: terms.count)
            for (q, t) in terms.enumerated() {
                for id in t.alts.keys {
                    if small[id] == 0 {
                        small[id] = UInt16(isNumber.count)
                        isNumber.append(lexicon.word(id).hasPrefix("#"))
                        stands.append(contentsOf: repeatElement(false, count: terms.count))
                    }
                    stands[Int(small[id]) * terms.count + q] = true
                }
            }
        }

        /// How closely a run of words reads like the query: the longest stretch
        /// matching query words in order, plus how many neighboring query word
        /// pairs appear side by side.
        func order(_ toks: [UInt16]) -> Double {
            toks.withUnsafeBufferPointer { toks in
                stands.withUnsafeBufferPointer { stands in
                    let all = terms, n = toks.count
                    @inline(__always) func has(_ q: Int, _ t: UInt16) -> Bool { stands[Int(t) * all + q] }
                    // Skipping a query word ("eye for an eye" vs "eye for eye") or swapping
                    // one ("walk in the light" vs "walk into the light") costs half a word.
                    var run = 0.0
                    for i in 0..<n where toks[i] != 0 {
                        for q in 0..<all where has(q, toks[i]) {
                            var got = 1.0
                            var qi = q
                            // One number can stand for several query words ("seven thous"
                            // while "seven thousand" is being typed).
                            func spread(_ t: UInt16) {
                                guard isNumber[Int(t)] else { return }
                                while qi + 1 < all, has(qi + 1, t) {
                                    qi += 1
                                    got += 1
                                }
                            }
                            spread(toks[i])
                            var j = i + 1
                            while j < n {
                                spread(toks[j - 1])
                                if qi + 1 < all, has(qi + 1, toks[j]) {
                                    qi += 1
                                    got += 1
                                } else if qi + 2 < all, has(qi + 2, toks[j]) {
                                    qi += 2
                                    got += 0.5
                                } else if qi + 2 < all, j + 1 < n, has(qi + 2, toks[j + 1]) {
                                    // A different word in the same place ("into" for "in").
                                    qi += 2
                                    j += 1
                                    got += 1.5
                                } else {
                                    break
                                }
                                j += 1
                            }
                            run = max(run, got)
                        }
                    }
                    var pairs = 0
                    for q in 0..<all - 1 {
                        for i in 0..<n where toks[i] != 0 && has(q, toks[i]) {
                            if (i + 1 < n && has(q + 1, toks[i + 1])) || (isNumber[Int(toks[i])] && has(q + 1, toks[i])) {
                                pairs += 1
                                break
                            }
                        }
                    }
                    return run / Double(all) + Double(pairs) / Double(all - 1)
                }
            }
        }
    }

    /// Adds a verse's words, as small numbers, to `out`.
    private func read(_ v: Int, text t: Int, _ match: Match, into out: inout [UInt16]) {
        if let text = extra?.texts[t] {
            for i in Int(text.start[v])..<Int(text.start[v + 1]) { out.append(match.small[Int(text.words[i])]) }
        } else {
            var line = atlas.bsb[v]
            line.withUTF8 { Words.each(in: $0) { w, _, _, _ in out.append(base.find(w).map { match.small[$0] } ?? 0) } }
        }
    }

    // MARK: Search

    private struct Unit {
        let v: Int
        let span: Int
        let cover: Double
        let rank: Double
        var fine = 0.0
        /// The text whose wording matched best: 0 is the BSB.
        var text = 0
    }

    /// Best verses for an English query, or nil when the task asking was cancelled.
    func search(_ query: String, limit: Int = 30) -> SearchResult? {
        let terms = terms(of: query)
        var result = SearchResult()
        guard !terms.isEmpty else { return result }
        if Task.isCancelled { return nil }
        let n = atlas.n, all = terms.count
        // The site keeps scores as 32-bit numbers, and equal scores decide the order.
        var score = [Float](repeating: 0, count: n)
        var hits = [UInt8](repeating: 0, count: n)
        var idf: [Double] = []
        // Best weight of each verse for each term, in any translation, in hundredths.
        var bests: [[UInt8]] = []
        let lexicon = lexicon
        for t in terms {
            var best = [UInt8](repeating: 0, count: n)
            var size = 0
            best.withUnsafeMutableBufferPointer { best in
                for (id, weight) in t.alts {
                    func add(_ v: Int) {
                        if best[v] == 0 { size += 1 }
                        if best[v] < weight { best[v] = weight }
                    }
                    if id < base.count { for p in Int(atlas.eOff[id])..<Int(atlas.eOff[id + 1]) { add(Int(atlas.eVerse[p])) } }
                    if let extra { for p in Int(extra.start[id])..<Int(extra.start[id + 1]) { add(Int(extra.verses[p])) } }
                }
            }
            if size == 0 { result.unknown.append(t.typed ?? t.text) }
            // Mark the words that carry the query, not every "the" and "is".
            if !Self.quiet.contains(t.text) || all == 1 { for id in t.alts.keys { result.words.insert(lexicon.word(id)) } }
            let f = log(1 + Double(n) / Double(max(1, size)))
            idf.append(f)
            let worth = (0...100).map { f * Self.weight(UInt8($0)) }
            for v in 0..<n where best[v] > 0 {
                score[v] = Float(Double(score[v]) + worth[Int(best[v])])
                if best[v] >= 70, hits[v] < 255 { hits[v] += 1 }
            }
            bests.append(best)
            if Task.isCancelled { return nil }
        }
        result.guesses = terms.filter { !$0.guessed.isEmpty }.map { t in (t.typed ?? t.text, t.guessed.map(lexicon.word)) }
        var mass = idf.reduce(0, +)
        if mass == 0 { mass = 1 }
        let need = UInt8(min(all, 255))
        if all <= 255 { result.total = hits.reduce(0) { $0 + ($1 >= need ? 1 : 0) } }

        // Short queries must match fully; long ones (quotes from memory) may miss a few words.
        let floor = (all <= 2 ? 0.99 : all <= 4 ? 0.6 : 0.45) * 0.999
        var units: [Unit] = []
        func unit(_ v: Int, _ span: Int, _ cover: Double) { units.append(Unit(v: v, span: span, cover: cover, rank: Double(atlas.rank[v]))) }
        for v in 0..<n where score[v] > 0 {
            let cover = Double(score[v]) / mass
            // (Fully: each word or a form of it, or the start of the word being typed.)
            if cover >= floor || (all <= 2 && hits[v] >= need) { unit(v, 1, cover) }
            // Words remembered from around a verse: a verse and the next, together,
            // when together they hold clearly more of the query than either alone.
            let w = v + 1
            guard all >= 3, w < n, atlas.verseBook[w] == atlas.verseBook[v], score[w] > 0 else { continue }
            var sum = 0.0
            for t in 0..<all { sum += idf[t] * Self.weight(max(bests[t][v], bests[t][w])) }
            let both = sum / mass
            if both >= floor, both >= Double(max(score[v], score[w])) / mass + 0.2 { unit(v, 2, both - 0.05) }
        }
        if units.isEmpty { for v in 0..<n where score[v] > 0 { unit(v, 1, Double(score[v]) / mass) } }
        units.sort {
            if $0.cover != $1.cover { return $0.cover > $1.cover }
            if $0.rank != $1.rank { return $0.rank > $1.rank }
            return ($0.v, $0.span) < ($1.v, $1.span)
        }

        if all >= 2 {
            units = Array(units.prefix(600))
            let match = Match(terms, lexicon)
            var toks: [UInt16] = []
            for i in units.indices {
                if i & 63 == 0, Task.isCancelled { return nil }
                let u = units[i]
                var order = -1.0
                var length = 0
                for t in 0..<(extra?.texts.count ?? 1) {
                    toks.removeAll(keepingCapacity: true)
                    for k in 0..<u.span { read(u.v + k, text: t, match, into: &toks) }
                    if t == 0 { length = toks.count }
                    let o = match.order(toks)
                    // Another translation's wording wins only when it reads clearly closer.
                    if o > order + (t == 0 ? 0 : 0.25) {
                        // Name it only when that wording really reads like the query.
                        units[i].text = o >= 0.8 ? t : 0
                        order = o
                    }
                }
                // Shorter verses that are mostly the query read as the quote itself.
                let focus = min(1, Double(all) / Double(max(1, length)))
                units[i].fine = u.cover * 4 + order * 2 + focus * 0.5 + u.rank * 0.5
            }
            // The order so far settles a verse that ties with itself and the next.
            units = units.enumerated().sorted {
                if $0.element.fine != $1.element.fine { return $0.element.fine > $1.element.fine }
                return ($0.element.v, $0.offset) < ($1.element.v, $1.offset)
            }.map(\.element)
        }

        // A verse shows once: drop results that overlap a better one.
        var taken: Set<Int> = []
        for u in units {
            if result.verses.count >= limit { break }
            if taken.contains(u.v) || (u.span == 2 && taken.contains(u.v + 1)) { continue }
            result.verses.append(u.v)
            result.spans.append(u.span)
            result.via.append(u.text > 0 ? ExtraIndex.names[u.text - 1] : nil)
            for k in 0..<u.span { taken.insert(u.v + k) }
        }
        return result
    }

    /// Hundredths back to the site's own weights. 0.6 * 0.8 as it works it out there.
    @inline(__always) private static func weight(_ w: UInt8) -> Double { w == 48 ? 0.6 * 0.8 : Double(w) / 100 }

    // MARK: Marking

    struct Piece: Sendable, Equatable {
        var text: String
        var mark: Bool
    }

    /// Split text into pieces for showing a verse with `words` (from a search)
    /// marked, reading it the way search does: "seven thousand" is marked when
    /// the search was for 7,000.
    static func markWords(_ text: String, _ words: Set<String>) -> [Piece] {
        var spots: [(from: Int, to: Int)] = [], list: [String] = [], breaks: [Bool] = []
        var text = text
        return text.withUTF8 { bytes in
            Words.each(in: bytes) { w, from, to, stop in
                spots.append((from, to))
                list.append(String(decoding: w, as: UTF8.self))
                breaks.append(stop)
            }
            var marked = list.map(words.contains)
            // Whether the mark runs on over the space or comma after word k ("7,000").
            var runsOn = [Bool](repeating: false, count: list.count)
            for f in Fold.spans(list, breaks: breaks) where words.contains(Fold.text(f, in: list)) {
                for k in f.from..<f.to {
                    marked[k] = true
                    if k + 1 < f.to { runsOn[k] = true }
                }
            }
            var out: [Piece] = []
            func add(_ from: Int, _ to: Int, _ mark: Bool) {
                guard from < to else { return }
                let s = String(decoding: bytes[from..<to], as: UTF8.self)
                if out.last?.mark == mark { out[out.count - 1].text += s } else { out.append(Piece(text: s, mark: mark)) }
            }
            var at = 0
            for (k, s) in spots.enumerated() {
                add(at, s.from, k > 0 && runsOn[k - 1])
                add(s.from, s.to, marked[k])
                at = s.to
            }
            add(at, bytes.count, false)
            return out
        }
    }
}
