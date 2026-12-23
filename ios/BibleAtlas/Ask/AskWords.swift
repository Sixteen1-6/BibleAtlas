// The words a question is matched by: a port of web/src/ui/ask/words.ts, tested
// against it (ask-fixtures.json). Change that file first, then this one.

import Foundation

enum AskWords {
    static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }

    static let question = set(AskTables.question)
    static let stop = set(AskTables.stop)
    private static let plain = set(AskTables.plain)
    private static let other = set(AskTables.other)
    private static let same: [String: String] = AskTables.same.split(separator: "|").reduce(into: [:]) { out, pair in
        let kv = pair.split(separator: "=")
        out[String(kv[0])] = String(kv[1])
    }

    static func isWord(_ s: Unicode.Scalar) -> Bool {
        if s.isASCII { return (s.value | 32) >= 97 && (s.value | 32) <= 122 || s.value >= 48 && s.value <= 57 }
        switch s.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber, .letterNumber, .otherNumber: return true
        default: return false
        }
    }

    /// Runs of letters and numbers, as they are written.
    static func split(_ s: String) -> [String] {
        var out: [String] = [], now = ""
        for c in s.unicodeScalars {
            if isWord(c) { now.unicodeScalars.append(c) } else if !now.isEmpty {
                out.append(now)
                now = ""
            }
        }
        if !now.isEmpty { out.append(now) }
        return out
    }

    /// Without the apostrophes that stand inside words.
    static func joined(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for c in s.unicodeScalars where c != "'" && c != "\u{2019}" && c != "\u{2018}" { out.append(c) }
        return String(out)
    }

    static func words(_ s: String) -> [String] { split(joined(s.lowercased())) }

    /// How long a word is, as JavaScript counts it.
    @inline(__always) static func length(_ w: String) -> Int { w.utf16.count }

    static func ends(_ w: String, _ end: String) -> Bool {
        let n = end.utf8.count, all = w.utf8.count
        return all >= n && w.utf8.dropFirst(all - n).elementsEqual(end.utf8)
    }

    static func cut(_ w: String, _ n: Int) -> String { String(decoding: w.utf8.dropLast(n), as: UTF8.self) }

    private static let endings = ["ness", "ing", "ies", "ied", "es", "ed", "ly", "s", "y", "e"]

    /// A rough stem, so "prayers", "praying" and "prayed" meet "prayer" and "pray".
    static func stem(_ w: String) -> String {
        let n = length(w)
        for end in endings where n > end.utf8.count + 2 && ends(w, end) { return cut(w, end.utf8.count) }
        return w
    }

    /// The words of a question that carry it: "what happens when we die" is die.
    static func content(_ s: String) -> [String] { words(s).filter { !stop.contains($0) } }

    static func isNumber(_ w: String) -> Bool { !w.isEmpty && w.utf8.allSatisfy { $0 >= 48 && $0 <= 57 } }

    /// A content word as the matcher reads it: its group's word or its stem, or nil when it is too plain to tell.
    static func term(_ w: String) -> String? {
        if stop.contains(w) || plain.contains(w) || isNumber(w) { return nil }
        let s = stem(w)
        if plain.contains(s) { return nil }
        return same[w] ?? (other.contains(w) ? nil : same[s]) ?? s
    }

    private static let kinds = AskTables.asking.map { (kind: $0.0, words: $0.0 == "?why" ? ["why", "how come"] : $0.0 == "?age" ? ["how old", "what age"] : $0.0 == "?many" ? ["how "] : $0.0 == "?when" ? ["when", "what", "how long"] : [String($0.0.dropFirst())], pattern: AskPattern($0.1)) }

    /// The kinds of thing `s` asks for ("?where", "?why").
    static func asking(_ s: String) -> [String] {
        let low = joined(s.lowercased())
        // Most phrasings ask for none of them, and a pattern costs more than a look.
        guard ["wh", "how"].contains(where: { has(low, $0) }) else { return [] }
        let t = low.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return kinds.filter { k in k.words.contains { has(t, $0) } && k.pattern.test(t) }.map(\.kind)
    }

    private static func has(_ s: String, _ part: String) -> Bool {
        var s = s, part = part
        return s.withUTF8 { a in part.withUTF8 { b in memmem(a.baseAddress!, a.count, b.baseAddress!, b.count) != nil } }
    }

    /// A term that tells what is asked for, not a word said.
    static func isAsking(_ t: String) -> Bool { t.utf8.first == UInt8(ascii: "?") }

    /// What `s` says, as Ask the Bible matches it: its terms, each once, in the order they come.
    static func terms(_ s: String) -> [String] { unique(words(s).compactMap(term) + asking(s)) }

    static func unique<T: Hashable>(_ list: [T]) -> [T] {
        if list.count < 2 { return list }
        var seen = Set<T>(minimumCapacity: list.count)
        return list.filter { seen.insert($0).inserted }
    }

    static func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// JavaScript's slice(0, n): the first n units of a text.
    static func first(_ s: String, _ n: Int) -> String {
        guard s.utf16.count > n else { return s }
        return String(s.utf16.prefix(n)) ?? String(s.utf16.prefix(n - 1)) ?? ""
    }
}

/// One of the site's patterns, read as JavaScript reads it: its \b, \w and \d
/// know only plain letters and digits, and its $ is the very end.
struct AskPattern: @unchecked Sendable {
    private let pattern: NSRegularExpression
    /// "Only after a word such as praying on the same line": JavaScript can look
    /// back any distance, and this engine cannot, so it is looked for by itself.
    private let after: NSRegularExpression?

    private static let lookBack = #"(?<=\bpray\w*\b.*)"#

    init(_ js: String, ignoreCase: Bool = false) {
        var js = js, after: NSRegularExpression?
        if js.hasPrefix(Self.lookBack) {
            js = String(js.dropFirst(Self.lookBack.count))
            after = try! NSRegularExpression(pattern: Self.plain(#"\bpray\w*\b"#))
        }
        self.after = after
        pattern = try! NSRegularExpression(pattern: Self.plain(js), options: ignoreCase ? .caseInsensitive : [])
    }

    private static func plain(_ js: String) -> String {
        let word = "A-Za-z0-9_"
        var out = "", inSet = false, escaped = false
        for c in js {
            if escaped {
                escaped = false
                switch c {
                case "b": out += "(?:(?<=[\(word)])(?![\(word)])|(?<![\(word)])(?=[\(word)]))"
                case "w": out += inSet ? word : "[\(word)]"
                case "d": out += inSet ? "0-9" : "[0-9]"
                default: out += "\\\(c)"
                }
            } else if c == "\\" { escaped = true } else {
                if c == "[" { inSet = true } else if c == "]" { inSet = false }
                out += c == "$" && !inSet ? "\\z" : String(c)
            }
        }
        return out
    }

    private func match(_ s: String) -> NSTextCheckingResult? {
        let all = NSRange(s.startIndex..., in: s)
        guard let after else { return pattern.firstMatch(in: s, range: all) }
        let text = s as NSString
        for m in after.matches(in: s, range: all) {
            let from = m.range.upperBound
            let line = text.rangeOfCharacter(from: .newlines, range: NSRange(location: from, length: text.length - from)).location
            let range = NSRange(location: from, length: (line == NSNotFound ? text.length : line) - from)
            if let hit = pattern.firstMatch(in: s, options: [.withTransparentBounds, .withoutAnchoringBounds], range: range) { return hit }
        }
        return nil
    }

    func test(_ s: String) -> Bool { match(s) != nil }

    /// The first match: its words, and the text with `with` in its place.
    func taken(from s: String, with: String) -> (words: String, rest: String)? {
        guard let m = match(s) else { return nil }
        let text = s as NSString
        return (text.substring(with: m.range), text.replacingCharacters(in: m.range, with: with))
    }

    /// Every match changed by `change`, which is given its groups.
    func replacing(_ s: String, _ change: ([String?]) -> String) -> String {
        let text = s as NSString
        var out = "", at = 0
        for m in pattern.matches(in: s, range: NSRange(location: 0, length: text.length)) {
            out += text.substring(with: NSRange(location: at, length: m.range.location - at))
            out += change((0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? nil : text.substring(with: m.range(at: $0)) })
            at = m.range.upperBound
        }
        return at == 0 ? s : out + text.substring(from: at)
    }
}
