// Which words of a verse were in what the phone heard. The phone mishears names, drops
// small words and writes numbers its own way, so a word counts when it sounds near
// enough. This is there to help and never to grade: when unsure, the reader had it.

import Foundation

struct HeardWords: Sendable {
    struct Found: Equatable, Sendable {
        var words: Set<Int> = []
        /// How far into the verse the reader is: the word they last came to, or -1.
        var reached = -1
        /// The last words said follow one another in the verse, so the reader is saying it, if only again.
        var isOnIt = false
        /// The verse was said to its last word, and is not being said once more from an earlier place.
        var isOver = false
    }

    private struct Unit: Sendable {
        let word: Int
        let sound: String
        let bones: String
        let isName: Bool
        let groups: Set<Int>
    }

    /// How near a heard word is to each of the verse. Kept, since all that was heard is laid
    /// along the verse again at each new word.
    private final class Known: @unchecked Sendable {
        private let lock = NSLock()
        private var rows: [String: [Double]] = [:]

        func row(_ word: String, _ make: () -> [Double]) -> [Double] {
            if let r = lock.withLock({ rows[word] }) { return r }
            let r = make()
            lock.withLock { rows[word] = r }
            return r
        }
    }

    private let known = Known()
    private let units: [Unit]
    let count: Int

    init(_ words: [String]) {
        count = words.count
        // A name has a capital in the middle of a sentence. God, He and the like are heard well.
        let plain: Set<String> = ["i", "god", "lord", "he", "him", "his", "my", "me", "you", "your", "son", "father", "spirit", "who", "whom"]
        units = words.enumerated().flatMap { i, w in
            let parts = Self.sounds(w)
            let isName = i > 0 && w.first?.isUppercase == true && !plain.contains(parts.first ?? "")
            return parts.map { Unit(word: i, sound: $0, bones: Self.frame($0), isName: isName, groups: Self.groups[$0] ?? []) }
        }
    }

    /// Lay what was heard along the verse, in order, so that the most of it fits. The reader
    /// may go back and say a part again: that is another pass over the same words.
    func find(_ heard: String) -> Found {
        let said = heard.split(whereSeparator: \.isWhitespace).flatMap { Self.sounds(String($0)) }.filter { s in !Self.pauses.contains(s) || units.contains { $0.sound == s } }
        let n = said.count, m = units.count
        guard n > 0, m > 0 else { return Found() }
        let near = said.map(row)
        var out = Found()
        if n > 1, m > 1 { out.isOnIt = (1..<m).contains { near[n - 1][$0] > 0 && near[n - 2][$0 - 1] > 0 } }

        enum Step: UInt8 { case none, extra, skip, swap, one, twoSaid, twoRead }
        // best[i * w + j]: what fits best of the first i sounds, with the reader then at the first j of the verse.
        let w = m + 1
        var best = [Double](repeating: -.infinity, count: (n + 1) * w), steps = [Step](repeating: .none, count: (n + 1) * w)
        // Where the reader went back from, if they did just after the first i sounds.
        var from = [Int32](repeating: -1, count: (n + 1) * w)
        // Beginning partway in is allowed, and has to earn it.
        for j in 0...m { best[j] = -min(0.4 * Double(j), 5) }
        var end = 0
        for i in 1...n {
            let now = i * w, was = now - w, row = near[i - 1], rowBefore = near[max(i - 2, 0)]
            let joined = i > 1 ? joined(said[i - 2], said[i - 1]) : [], parted = parted(said[i - 1])
            for j in 0...m {
                var top = best[was + j] - 0.25, step = Step.extra
                func offer(_ score: Double, _ s: Step) { if score > top + 1e-9 { top = score; step = s } }
                if j > 0 {
                    if row[j - 1] > 0 { offer(best[was + j - 1] + 2 * row[j - 1], .one) } else { offer(best[was + j - 1] - 0.2, .swap) }
                    offer(best[now + j - 1] - 0.35, .skip)
                    // "Abed nego" for Abednego, and "forever" for "for ever".
                    if i > 1, joined[j - 1] > 0, row[j - 1] < 1, rowBefore[j - 1] < 1 { offer(best[was - w + j - 1] + 2, .twoSaid) }
                    if j > 1, parted[j - 1] > 0, row[j - 2] < 1, row[j - 1] < 1 { offer(best[was + j - 2] + 3, .twoRead) }
                }
                best[now + j] = top
                steps[now + j] = step
            }
            if i == n { end = (0...m).max { best[now + $0] < best[now + $1] || (best[now + $0] == best[now + $1] && $0 > $1) }! }
            // Going back costs so much that one small word does not do it.
            var far = m
            for j in stride(from: m - 1, through: 0, by: -1) {
                if best[now + far] - Self.back > best[now + j] {
                    best[now + j] = best[now + far] - Self.back
                    from[now + j] = Int32(far)
                } else if best[now + j] > best[now + far] { far = j }
            }
        }

        var i = n, j = end, pass = 0
        /// A word of the verse again, or one that only fills a pause.
        func isNothingNew(_ s: Int) -> Bool {
            let b = Self.frame(said[s]), g = Self.groups[said[s]] ?? []
            return Self.waits.contains(said[s]) || units.contains { Self.nearness(said[s], $0.sound, b, $0.bones, areSame: !g.isDisjoint(with: $0.groups), isName: false) > 0 }
        }
        // What fits, from the last back to the first, with how many of the verse's words were passed over just before it.
        var fits: [(units: ClosedRange<Int>, pass: Int, isLong: Bool, passed: Int)] = [], after: [Int] = []
        while i > 0, steps[i * w + j] != .none {
            let step = steps[i * w + j]
            switch step {
            case .none: break
            case .extra:
                if fits.isEmpty { after.append(i - 1) }
                i -= 1
            case .skip:
                if !fits.isEmpty { fits[fits.count - 1].passed += 1 }
                j -= 1
            case .swap:
                // Something was said where a name stands: that was the name. The last word of all takes one word, and not a remark.
                let isRemark = fits.isEmpty && j == m && (!after.isEmpty || steps[(i - 1) * w + j - 1] == .extra)
                if units[j - 1].isName, !isRemark, !isNothingNew(i - 1) { fits.append((j - 1...j - 1, pass, false, 0)) } else if fits.isEmpty { after.append(i - 1) }
                i -= 1; j -= 1
            case .one, .twoSaid:
                fits.append((j - 1...j - 1, pass, units[j - 1].sound.count > 4 || step == .twoSaid, 0))
                i -= step == .one ? 1 : 2
                j -= 1
            case .twoRead:
                fits.append((j - 2...j - 1, pass, true, 0))
                i -= 1; j -= 2
            }
            if step != .skip, from[i * w + j] >= 0 {
                j = Int(from[i * w + j])
                pass += 1
            }
        }
        if !fits.isEmpty { fits[fits.count - 1].passed += j }
        // One small word far ahead says nothing: it takes a long one, or two together.
        while let f = fits.first, f.passed > 2, !f.isLong { fits.removeFirst() }
        // A number of several words, or a joined word, counts when half of it was heard.
        let lit = Set(fits.flatMap { Array($0.units) }), all = Dictionary(grouping: units.indices) { units[$0].word }
        for (word, parts) in all where parts.filter(lit.contains).count * 2 >= parts.count { out.words.insert(word) }
        guard let last = fits.first else { return out }
        // Words said after the last that fits are, most likely, the next few misheard. But the
        // verse is at its end only when its last word was said, or one other in that very place.
        let at = last.units.upperBound, new = after.filter { !isNothingNew($0) }.count
        let place = at == m - 1 || (at == m - 2 && after.count == 1 && new == 1) ? m - 1 : min(m - 2, at + min(new, 3))
        out.reached = units[max(at, place)].word
        // After the end, a few words that also stand earlier are not yet the verse once more.
        out.isOver = place == m - 1 || (lit.contains(m - 1) && fits.prefix { $0.pass == last.pass }.count < 4)
        return out
    }

    private func row(_ word: String) -> [Double] {
        known.row(word) {
            let bones = Self.frame(word), groups = Self.groups[word] ?? []
            return units.map { Self.nearness(word, $0.sound, bones, $0.bones, areSame: !groups.isDisjoint(with: $0.groups), isName: $0.isName) }
        }
    }

    /// Which words of the verse two heard words are together.
    private func joined(_ a: String, _ b: String) -> [Double] {
        known.row("\(a) \(b)") {
            units.map { u in
                let size = u.sound.utf8.count
                return size > 4 && abs(a.utf8.count + b.utf8.count - size) <= 2 && Self.isJoined(a + b, u.sound, isName: u.isName) ? 1 : 0
            }
        }
    }

    /// Where the verse has two words for one that was heard, by the second of them.
    private func parted(_ word: String) -> [Double] {
        known.row(" \(word)") {
            let size = word.utf8.count
            return units.indices.map { j in
                j > 0 && size > 4 && abs(size - units[j - 1].sound.utf8.count - units[j].sound.utf8.count) <= 2 && Self.isJoined(word, units[j - 1].sound + units[j].sound, isName: false) ? 1 : 0
            }
        }
    }

    /// What it costs to go back, where a word that fits brings 2.
    private static let back = 3.6
    private static let pauses: Set<String> = ["um", "umm", "uhm", "uh", "er", "erm", "hm", "hmm", "mm"]
    /// Said while looking for the next word.
    private static let waits: Set<String> = ["wait", "sorry", "oh", "ah", "no", "yes", "yeah", "what", "whats", "okay", "ok", "well", "like", "let", "lets", "think", "hold", "hang", "again", "right", "so", "now", "how", "help", "next"]

    // MARK: Sounds

    /// A word as it is said: small letters, no marks, and numbers in words.
    static func sounds(_ word: String) -> [String] {
        let plain = word.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
        return plain.split(whereSeparator: { "-—–/".contains($0) }).flatMap { part -> [String] in
            let s = part.filter { $0.isLetter || $0.isNumber }
            let digits = s.prefix(while: \.isNumber), tail = String(s.dropFirst(digits.count))
            guard let n = Int(digits), !digits.isEmpty else { return s.isEmpty ? [] : [s] }
            if ["st", "nd", "rd", "th"].contains(tail), (1...ordinals.count).contains(n) { return [ordinals[n - 1]] }
            let f = NumberFormatter()
            f.locale = Locale(identifier: "en_US")
            f.numberStyle = .spellOut
            let words = f.string(from: n as NSNumber) ?? s
            return words.split(whereSeparator: { $0 == " " || $0 == "-" }).map(String.init) + (tail.isEmpty ? [] : [tail])
        }
    }

    private static let ordinals = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh", "twelfth"]

    /// Short words that cannot be told apart by ear.
    private static let same: [Set<String>] = [["to", "too", "two"], ["for", "four"], ["in", "and", "an"], ["a", "the", "uh"], ["o", "oh"], ["their", "there", "theyre"], ["his", "is"], ["him", "them"], ["by", "buy", "bye"], ["no", "know"], ["son", "sun"], ["one", "won"], ["or", "are", "our"], ["i", "eye"], ["you", "ye", "your"], ["be", "bee"], ["whose", "whos"], ["its", "it"], ["on", "own"], ["of", "off"], ["at", "that"],
        ["here", "hear"], ["see", "sea"], ["right", "write"], ["peace", "piece"], ["knew", "new"], ["whole", "hole"], ["led", "lead"], ["ate", "eight"], ["heir", "air"], ["hour", "our"], ["bear", "bare"], ["holy", "wholly"], ["plow", "plough"], ["plows", "ploughs"], ["plowed", "ploughed"], ["gray", "grey"],
        ["heel", "heal"], ["meet", "meat"], ["pray", "prey"], ["reign", "rain"], ["sow", "sew", "so"], ["blew", "blue"], ["threw", "through"], ["pour", "poor"], ["weak", "week"], ["way", "weigh"], ["sent", "scent"], ["read", "red"], ["road", "rode"], ["seen", "scene"], ["steal", "steel"], ["wait", "weight"], ["would", "wood"], ["dew", "due", "do"], ["night", "knight"], ["throne", "thrown"], ["prophet", "profit"], ["isle", "aisle"], ["made", "maid"], ["days", "daze"], ["feet", "feat"], ["root", "route"]]

    /// Which of these a word is in.
    private static let groups: [String: Set<Int>] = {
        var out: [String: Set<Int>] = [:]
        for (i, words) in same.enumerated() { for w in words { out[w, default: []].insert(i) } }
        return out
    }()

    /// 1 for the same word, less for one that sounds like it, 0 for another word.
    private static func nearness(_ a: String, _ b: String, _ aBones: String, _ bBones: String, areSame: Bool = false, isName: Bool) -> Double {
        if a == b { return 1 }
        if areSame { return 0.7 }
        // The end of a word is the part that is lost: "king" for "kings", "bless" for "blessed".
        let (short, long) = a.count < b.count ? (a, b) : (b, a)
        if short.count >= 3, long.hasPrefix(short), ["s", "es", "d", "ed", "ing", "ly", "eth", "n"].contains(String(long.dropFirst(short.count))) { return 0.8 }
        let bones = (aBones, bBones)
        if isName { return bones.0 == bones.1 || distance(bones.0, bones.1) * 3 <= max(bones.0.count, bones.1.count) ? 0.7 : 0 }
        if short.count >= 6, distance(a, b) == 1 { return 0.7 }
        guard a.first == b.first || bones.0 == bones.1 else { return 0 }
        if short.count >= 5, distance(a, b) * 4 <= long.count { return 0.7 }
        return bones.0.count >= 3 && bones.0 == bones.1 ? 0.7 : 0
    }

    /// Two sounds that are one word when put together.
    private static func isJoined(_ two: String, _ one: String, isName: Bool) -> Bool {
        abs(two.count - one.count) <= 2 && (distance(two, one) <= 1 || (isName && nearness(two, one, frame(two), frame(one), isName: true) > 0))
    }

    /// What is left of a word without its vowels, with letters that sound the same made one.
    private static func frame(_ word: String) -> String {
        var s = word
        for (from, to) in [("ph", "f"), ("ch", "k"), ("sh", "s"), ("th", "t"), ("wr", "r"), ("kn", "n"), ("x", "ks"), ("c", "k"), ("q", "k"), ("z", "s"), ("j", "g"), ("v", "f"), ("b", "p"), ("d", "t")] { s = s.replacingOccurrences(of: from, with: to) }
        var out = ""
        for c in s where !"aeiouyhw".contains(c) && out.last != c { out.append(c) }
        return out
    }

    private static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty || b.isEmpty { return max(a.count, b.count) }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var corner = row[0]
            row[0] = i
            for j in 1...b.count {
                let next = min(row[j] + 1, row[j - 1] + 1, corner + (a[i - 1] == b[j - 1] ? 0 : 1))
                corner = row[j]
                row[j] = next
            }
        }
        return row[b.count]
    }
}
