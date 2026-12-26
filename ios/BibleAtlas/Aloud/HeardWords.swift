// Which words of a verse were in what the phone heard. The phone mishears names, drops
// small words and writes numbers its own way, so a word counts when it sounds near
// enough. This is there to help and never to grade: when unsure, the reader had it.

import Foundation

struct HeardWords: Sendable {
    struct Found: Equatable, Sendable {
        var words: Set<Int> = []
        /// How far into the verse the reader is: the word they last came to, or -1.
        var reached = -1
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
        let said = heard.split(whereSeparator: \.isWhitespace).flatMap { Self.sounds(String($0)) }
        let bones = said.map(Self.frame), n = said.count, m = units.count
        guard n > 0, m > 0 else { return Found() }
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
        var out = Found(), units = Set<Int>(), end = -1, after = 0
        while i > 0, steps[i][j] != .none {
            switch steps[i][j] {
            case .none: break
            case .extra:
                if end < 0 { after += 1 }
                i -= 1
            case .skip: j -= 1
            case .swap:
                // Something was said where a name stands: that was the name.
                if self.units[j - 1].isName { units.insert(j - 1) }
                if end < 0 { end = j - 1 }
                i -= 1; j -= 1
            case .one, .twoSaid:
                units.insert(j - 1)
                if end < 0 { end = j - 1 }
                i -= steps[i][j] == .one ? 1 : 2
                j -= 1
            case .twoRead:
                units.formUnion([j - 1, j - 2])
                if end < 0 { end = j - 1 }
                i -= 1; j -= 2
            }
        }
        // A number of several words, or a joined word, counts when half of it was heard.
        let all = Dictionary(grouping: self.units.indices) { self.units[$0].word }
        for (w, parts) in all where parts.filter(units.contains).count * 2 >= parts.count { out.words.insert(w) }
        guard !out.words.isEmpty else { return Found() }
        // Words said after the last that fits are, most likely, the next few misheard.
        out.reached = self.units[min(m - 1, end + min(after, 3))].word
        return out
    }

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
    private static let same: [Set<String>] = [["to", "too", "two"], ["for", "four"], ["in", "and", "an"], ["a", "the", "uh"], ["o", "oh"], ["their", "there", "theyre"], ["his", "is"], ["him", "them"], ["by", "buy", "bye"], ["no", "know"], ["son", "sun"], ["one", "won"], ["or", "are", "our"], ["i", "eye"], ["you", "ye", "your"], ["be", "bee"], ["whose", "whos"], ["its", "it"], ["on", "own"], ["of", "off"], ["at", "that"]]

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
