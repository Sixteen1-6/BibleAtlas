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
    }

    private struct Unit: Sendable {
        let word: Int
        let sound: String
        let bones: String
        let isName: Bool
    }

    private let units: [Unit]
    let count: Int

    init(_ words: [String]) {
        count = words.count
        // A name has a capital in the middle of a sentence. God, He and the like are heard well.
        let plain: Set<String> = ["i", "god", "lord", "he", "him", "his", "my", "me", "you", "your", "son", "father", "spirit", "who", "whom"]
        units = words.enumerated().flatMap { i, w in
            let parts = Self.sounds(w)
            let isName = i > 0 && w.first?.isUppercase == true && !plain.contains(parts.first ?? "")
            return parts.map { Unit(word: i, sound: $0, bones: Self.frame($0), isName: isName) }
        }
    }

    /// Lay what was heard along the verse, in order, so that the most of it fits.
    func find(_ heard: String) -> Found {
        let said = heard.split(whereSeparator: \.isWhitespace).flatMap { Self.sounds(String($0)) }.filter { s in !Self.pauses.contains(s) || units.contains { $0.sound == s } }
        let bones = said.map(Self.frame), n = said.count, m = units.count
        guard n > 0, m > 0 else { return Found() }
        var out = Found()
        if n > 1, m > 1 {
            func isNear(_ s: Int, _ u: Unit) -> Bool { Self.nearness(said[s], u.sound, bones[s], u.bones, isName: u.isName) > 0 }
            out.isOnIt = (1..<m).contains { isNear(n - 1, units[$0]) && isNear(n - 2, units[$0 - 1]) }
        }
        enum Step: UInt8 { case none, extra, skip, swap, one, twoSaid, twoRead }
        // best[i][j]: what fits best of the first i sounds in the first j of the verse.
        var best = [[Double]](repeating: [Double](repeating: -.infinity, count: m + 1), count: n + 1)
        var steps = [[Step]](repeating: [Step](repeating: .none, count: m + 1), count: n + 1)
        // Beginning partway in is allowed, and has to earn it.
        for j in 0...m { best[0][j] = -min(0.4 * Double(j), 5) }
        for i in 1...n {
            for j in 0...m {
                var top = best[i - 1][j] - 0.25, step = Step.extra
                func offer(_ score: Double, _ s: Step) { if score > top + 1e-9 { top = score; step = s } }
                if j > 0 {
                    let u = units[j - 1], near = Self.nearness(said[i - 1], u.sound, bones[i - 1], u.bones, isName: u.isName)
                    if near > 0 { offer(best[i - 1][j - 1] + 2 * near, .one) } else { offer(best[i - 1][j - 1] - 0.2, .swap) }
                    offer(best[i][j - 1] - 0.35, .skip)
                    // "Abed nego" for Abednego, and "forever" for "for ever".
                    if i > 1, u.sound.count > 4 {
                        if Self.isJoined(said[i - 2] + said[i - 1], u.sound, isName: u.isName) { offer(best[i - 2][j - 1] + 2, .twoSaid) }
                    }
                    if j > 1, said[i - 1].count > 4, Self.isJoined(said[i - 1], units[j - 2].sound + u.sound, isName: false) { offer(best[i - 1][j - 2] + 3, .twoRead) }
                }
                best[i][j] = top
                steps[i][j] = step
            }
        }
        var i = n, j = (0...m).max { best[n][$0] < best[n][$1] || (best[n][$0] == best[n][$1] && $0 > $1) }!
        /// A word of the verse again, or one that only fills a pause.
        func isNothingNew(_ s: Int) -> Bool { Self.waits.contains(said[s]) || units.contains { Self.nearness(said[s], $0.sound, bones[s], $0.bones, isName: false) > 0 } }
        // What fits, from the last back to the first, with how many of the verse's words were passed over just before it.
        var fits: [(units: ClosedRange<Int>, said: Int, isLong: Bool, passed: Int)] = [], after: [Int] = []
        while i > 0, steps[i][j] != .none {
            switch steps[i][j] {
            case .none: break
            case .extra:
                if fits.isEmpty { after.append(i - 1) }
                i -= 1
            case .skip:
                if !fits.isEmpty { fits[fits.count - 1].passed += 1 }
                j -= 1
            case .swap:
                // Something was said where a name stands: that was the name.
                if units[j - 1].isName, !isNothingNew(i - 1) { fits.append((j - 1...j - 1, i - 1, false, 0)) } else if fits.isEmpty { after.append(i - 1) }
                i -= 1; j -= 1
            case .one, .twoSaid:
                fits.append((j - 1...j - 1, i - 1, units[j - 1].sound.count > 4 || steps[i][j] == .twoSaid, 0))
                i -= steps[i][j] == .one ? 1 : 2
                j -= 1
            case .twoRead:
                fits.append((j - 2...j - 1, i - 1, true, 0))
                i -= 1; j -= 2
            }
        }
        if !fits.isEmpty { fits[fits.count - 1].passed += j }
        /// How many at the end do not show where the reader is.
        func doubtful() -> Int? {
            // The words just said, again. They are not the same words where the verse has them later,
            // unless they fit there without a gap.
            for k in 1...6 where 2 * k <= n && said[(n - k)...] == said[(n - 2 * k)..<(n - k)] {
                let again = fits.prefix { $0.said >= n - k }
                if !again.isEmpty, again.count < k || again.contains(where: { $0.passed > 0 }) { return again.count }
            }
            // One small word far ahead says nothing: it takes a long one, or two together.
            return fits.first.map { $0.passed > 2 && !$0.isLong } == true ? 1 : nil
        }
        while let k = doubtful() { fits.removeFirst(k) }
        // A number of several words, or a joined word, counts when half of it was heard.
        let heard = Set(fits.flatMap { Array($0.units) }), all = Dictionary(grouping: units.indices) { units[$0].word }
        for (w, parts) in all where parts.filter(heard.contains).count * 2 >= parts.count { out.words.insert(w) }
        guard let end = fits.first?.units.upperBound else { return out }
        // Words said after the last that fits are, most likely, the next few misheard. But the
        // verse is at its end only when its last word was said, or another in that very place.
        let more = min(after.filter { !isNothingNew($0) }.count, 3)
        out.reached = units[end + more < m - 1 || end >= m - 2 ? min(m - 1, end + more) : m - 2].word
        return out
    }

    /// Said while looking for the next word.
    private static let pauses: Set<String> = ["um", "umm", "uhm", "uh", "er", "erm", "hm", "hmm", "mm"], waits: Set<String> = ["wait", "sorry"]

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

    /// 1 for the same word, less for one that sounds like it, 0 for another word.
    private static func nearness(_ a: String, _ b: String, _ aBones: String, _ bBones: String, isName: Bool) -> Double {
        if a == b { return 1 }
        if same.contains(where: { $0.contains(a) && $0.contains(b) }) { return 0.7 }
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
