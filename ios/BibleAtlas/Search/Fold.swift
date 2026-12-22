// One spelling for things the Bible text and people write several ways, so
// search treats them as the same word. A port of web/src/data/fold.ts, and
// applied the same way to a query and to every verse:
//
// - Numbers: "7000", "7,000", "seven thousand", "7 thousand" and King James
//   counting like "threescore and ten" become one word ("#7000", "#70").
//   Ordinals too: "first", "1st" -> "#1th".
// - Words joined, split or hyphenated: "first-born", "first born" -> "firstborn".
// - Short forms: "don't" -> "do not".
// - Spellings: "honour" -> "honor", "Elias" -> "elijah".
//
// The rules read only `Facts` about each word, worked out once per word, so
// folding three whole Bibles handles no strings.

import Foundation

enum Fold {
    /// What the rules need to know about one normalized word.
    struct Facts {
        /// "seven" is 7; -1 when it is not such a word. Ordinals ("seventh") apart.
        var unit: Int16 = -1
        var ordinal: Int16 = -1
        /// 100, 1000 or 1,000,000 for "hundred", "thousand", "million".
        var scale: Int32 = 0
        /// The number written in digits, "7" or "7th".
        var value = 0.0
        var isDigits = false
        var isThreeDigits = false
        var isOrdinalDigits = false
        var isArticle = false
        var isAnd = false
        var isOne = false
        var isAnother = false
        var isScore = false
        /// Its place among the words that begin or end a joined word, or -1.
        var first: Int16 = -1
        var second: Int16 = -1
        /// What it is written as instead, as indexes into `texts`: none, one or two words.
        var out: Int16 = -1
        var out2: Int16 = -1

        var isNumberWord: Bool { unit >= 0 || (ordinal >= 0 && ordinal < 100) }
        var canStartNumber: Bool { isDigits || isOrdinalDigits || unit >= 0 || ordinal >= 0 || scale > 0 || isArticle }
    }

    /// A folded word and the input words `from..<to` it stands for.
    struct Token {
        enum Kind {
            /// The input word as it was.
            case same
            /// `texts[i]`
            case text(Int)
            case number(Double, ordinal: Bool)
        }
        let kind: Kind
        let from: Int
        let to: Int
        var count: Int { to - from }
    }

    // MARK: Words

    /// In the site's order, which decides nothing but keeps the two easy to compare.
    private static let unitList: [(String, Int16)] = [
        ("zero", 0), ("one", 1), ("two", 2), ("three", 3), ("four", 4), ("five", 5), ("six", 6), ("seven", 7), ("eight", 8), ("nine", 9), ("ten", 10),
        ("eleven", 11), ("twelve", 12), ("thirteen", 13), ("fourteen", 14), ("fifteen", 15), ("sixteen", 16), ("seventeen", 17), ("eighteen", 18), ("nineteen", 19),
        ("twenty", 20), ("thirty", 30), ("forty", 40), ("fourty", 40), ("fifty", 50), ("sixty", 60), ("seventy", 70), ("eighty", 80), ("ninety", 90),
        // King James counting in scores.
        ("score", 20), ("twoscore", 40), ("threescore", 60), ("fourscore", 80), ("sixscore", 120), ("twain", 2),
    ]
    private static let ordinalList: [(String, Int16)] = [
        ("first", 1), ("second", 2), ("third", 3), ("fourth", 4), ("fifth", 5), ("sixth", 6), ("seventh", 7), ("eighth", 8), ("ninth", 9), ("tenth", 10),
        ("eleventh", 11), ("twelfth", 12), ("thirteenth", 13), ("fourteenth", 14), ("fifteenth", 15), ("sixteenth", 16), ("seventeenth", 17), ("eighteenth", 18), ("nineteenth", 19),
        ("twentieth", 20), ("thirtieth", 30), ("fortieth", 40), ("fiftieth", 50), ("sixtieth", 60), ("seventieth", 70), ("eightieth", 80), ("ninetieth", 90),
        ("hundredth", 100), ("thousandth", 1000),
    ]
    private static let scales: [String: Int32] = ["hundred": 100, "thousand": 1000, "million": 1_000_000]
    private static let units = Dictionary(uniqueKeysWithValues: unitList)
    private static let ordinals = Dictionary(uniqueKeysWithValues: ordinalList)

    /// Number words, for finishing one that is still being typed.
    static let numberWords = unitList.map(\.0) + ordinalList.map(\.0) + ["hundred", "thousand", "million"]

    private struct Tables {
        var texts: [String] = []
        var textIndex: [String: Int16] = [:]
        /// A word spelled another way -> the spelling search uses.
        var spell: [String: String] = [:]
        var expand: [String: [String]] = [:]
        /// Words that take part in a joined word.
        var parts: [String: Int16] = [:]
        var firsts: Set<String> = []
        /// first part << 16 | second part -> the joined word, in `texts`.
        var joined: [Int32: Int16] = [:]

        mutating func text(_ s: String) -> Int16 {
            if let i = textIndex[s] { return i }
            let i = Int16(texts.count)
            texts.append(s)
            textIndex[s] = i
            return i
        }

        mutating func part(_ s: String) -> Int16 {
            if let i = parts[s] { return i }
            let i = Int16(parts.count)
            parts[s] = i
            return i
        }

        init() {
            func groups(_ list: String, _ separator: Character) -> [[String]] {
                list.split(separator: "|").map { $0.split(separator: separator).map(String.init) }
            }
            for g in groups(FoldWords.spellings, " ") { for w in g.dropFirst() { spell[w] = g[0] } }
            for g in groups(FoldWords.compounds, ",") {
                for w in g.dropFirst() {
                    let two = w.split(separator: " ").map { spell[String($0)] ?? String($0) }
                    if two.count == 2 {
                        let key = Int32(part(two[0])) << 16 | Int32(part(two[1]))
                        firsts.insert(two[0])
                        joined[key] = text(g[0])
                    } else {
                        spell[w] = g[0]
                    }
                }
            }
            for g in groups(FoldWords.shortForms, ",") { expand[g[0]] = g[1].split(separator: " ").map(String.init) }
            for w in Array(spell.values) + expand.values.joined() { _ = text(w) }
        }
    }
    private static let tables = Tables()

    /// Every word folding can write in place of another.
    static var texts: [String] { tables.texts }

    static func facts(of w: String) -> Facts {
        var f = Facts()
        let t = tables
        f.unit = units[w] ?? -1
        f.ordinal = ordinals[w] ?? -1
        f.scale = scales[w] ?? 0
        f.isArticle = w == "a" || w == "an"
        f.isAnd = w == "and"
        f.isOne = w == "one"
        f.isAnother = w == "another"
        f.isScore = w == "score"
        let digits = w.utf8.prefix { $0 >= 48 && $0 <= 57 }
        if !digits.isEmpty {
            let rest = w.utf8.dropFirst(digits.count)
            f.isDigits = rest.isEmpty
            f.isThreeDigits = rest.isEmpty && digits.count == 3
            f.isOrdinalDigits = ["st", "nd", "rd", "th"].contains { rest.elementsEqual($0.utf8) }
            f.value = Double(String(digits)!) ?? 0
        }
        let spelled = t.spell[w] ?? w
        if let p = t.parts[spelled] {
            f.second = p
            if t.firsts.contains(spelled) { f.first = p }
        }
        if let words = t.expand[spelled] {
            f.out = t.textIndex[words[0]]!
            f.out2 = t.textIndex[words[1]]!
        } else if spelled != w {
            f.out = t.textIndex[spelled]!
        }
        return f
    }

    // MARK: Rules

    /// Whether number word `w` adds to the number read so far.
    private static func continues(_ current: Double, _ w: Facts, joined: Bool) -> Bool {
        if w.isScore { return true }
        let v = Double(w.unit >= 0 ? w.unit : w.ordinal)
        let rem = current.truncatingRemainder(dividingBy: 100)
        if rem >= 10, v >= 10, v >= rem { return false }
        // A unit never follows a unit ("two and two"); a tens word follows one
        // only with "and" ("five and twenty", not "seven seventy").
        if rem.truncatingRemainder(dividingBy: 10) != 0, v < 10 || !joined { return false }
        return true
    }

    /// Read a number starting at word `i`, or nil when none starts there.
    /// `breaks[j]` says punctuation stood before word j: "a thousand, and two"
    /// is two numbers.
    private static func readNumber(_ w: UnsafeBufferPointer<Facts>, _ i: Int, _ breaks: UnsafeBufferPointer<Bool>) -> (value: Double, used: Int, ordinal: Bool)? {
        guard w[i].canStartNumber else { return nil }
        let n = w.count
        func broken(_ j: Int) -> Bool { j < breaks.count && breaks[j] }
        var total = 0.0, current = 0.0
        var j = i
        var any = false, ordinal = false
        func scale(_ s: Double) {
            if s == 100 {
                current = (current == 0 ? 1 : current) * 100
            } else if current == 0, total != 0, w[j - 1].scale > 0 {
                total *= s // "a thousand thousand"
            } else {
                total += (current == 0 ? 1 : current) * s
                current = 0
            }
        }
        while j < n {
            if j > i, broken(j) { break }
            let t = w[j]
            let next: Facts? = j + 1 < n && !broken(j + 1) ? w[j + 1] : nil
            if t.isDigits {
                // "7,000" arrives as "7", "000"; "144,000" as "144", "000".
                var d = t.value
                while j + 1 < n, w[j + 1].isThreeDigits {
                    d = d * 1000 + w[j + 1].value
                    j += 1
                }
                // Digits start a number ("7 thousand") but never continue one: "1 2 3" is three.
                if any { break }
                current += d
                any = true
                j += 1
            } else if t.isOrdinalDigits {
                if any { break }
                current += t.value
                any = true
                ordinal = true
                j += 1
                break
            } else if t.unit >= 0 {
                // "twenty two", "threescore and ten" and "five and twenty" add up;
                // "twenty thirty" and "two and two" are not one number.
                if any, !continues(current, t, joined: w[j - 1].isAnd) { break }
                if t.isScore { current = (current == 0 ? 1 : current) * 20 } else { current += Double(t.unit) }
                any = true
                j += 1
            } else if t.ordinal >= 0 {
                if t.ordinal >= 100, any {
                    // "six hundredth", and King James "six hundredth and first" (601st).
                    scale(Double(t.ordinal))
                    j += 1
                    if j + 1 < n, w[j].isAnd, !broken(j), !broken(j + 1), w[j + 1].isNumberWord, w[j + 1].ordinal >= 0 {
                        current += Double(w[j + 1].ordinal)
                        j += 2
                    }
                } else {
                    // "twenty-fourth", King James "four and twentieth".
                    if any, !continues(current, t, joined: w[j - 1].isAnd) { break }
                    current += Double(t.ordinal)
                    j += 1
                }
                any = true
                ordinal = true
                break
            } else if t.scale > 0 {
                // A scale on its own is one of it, as "a hundred" is.
                if !any {
                    current = 1
                    any = true
                } else if current == 0, total == 0 {
                    break
                }
                scale(Double(t.scale))
                j += 1
            } else if t.isArticle, !any, let next, next.scale > 0 {
                // "a thousand", "an hundred"
                current = 1
                any = true
                j += 1
            } else if t.isAnd, any, let next, next.isNumberWord, continues(current, next, joined: true), !(next.isOne && j + 2 < n && w[j + 2].isAnother) {
                // "two hundred and fifty", "threescore and ten", "four and twentieth"
                j += 1
            } else {
                break
            }
        }
        if !any { return nil }
        // A bare "one" is usually a pronoun ("the one who").
        if j - i == 1, w[i].isOne { return nil }
        return (total + current, j - i, ordinal)
    }

    /// Fold words, adding to `out`.
    static func spans(_ w: UnsafeBufferPointer<Facts>, breaks: UnsafeBufferPointer<Bool>, into out: inout [Token]) {
        var i = 0
        while i < w.count {
            let f = w[i]
            // Joined words first, so "first-born" is "firstborn", not a number.
            if f.first >= 0, i + 1 < w.count, w[i + 1].second >= 0, !(i + 1 < breaks.count && breaks[i + 1]),
               let joined = tables.joined[Int32(f.first) << 16 | Int32(w[i + 1].second)] {
                out.append(Token(kind: .text(Int(joined)), from: i, to: i + 2))
                i += 2
                continue
            }
            if let n = readNumber(w, i, breaks) {
                out.append(Token(kind: .number(n.value, ordinal: n.ordinal), from: i, to: i + n.used))
                i += n.used
                continue
            }
            out.append(Token(kind: f.out >= 0 ? .text(Int(f.out)) : .same, from: i, to: i + 1))
            if f.out2 >= 0 { out.append(Token(kind: .text(Int(f.out2)), from: i, to: i + 1)) }
            i += 1
        }
    }

    /// Fold a query's words.
    static func spans(_ words: [String], breaks: [Bool]) -> [Token] {
        var out: [Token] = []
        words.map(facts).withUnsafeBufferPointer { w in breaks.withUnsafeBufferPointer { spans(w, breaks: $0, into: &out) } }
        return out
    }

    /// A folded word as search stores it.
    static func text(_ t: Token, in words: [String]) -> String {
        switch t.kind {
        case .same: words[t.from]
        case .text(let i): texts[i]
        case .number(let value, let ordinal): numberText(value, ordinal: ordinal)
        }
    }

    static func numberText(_ value: Double, ordinal: Bool) -> String {
        let digits = value < 1e15 ? String(Int(value)) : String(value)
        return ordinal ? "#\(digits)th" : "#\(digits)"
    }
}
