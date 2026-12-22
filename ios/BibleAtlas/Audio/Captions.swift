// The lines of a caption file (WebVTT or SubRip), in the order they are said.
// A port of captions() in web/src/data/own-audio.ts.

import Foundation

enum Captions {
    private static let time = try! NSRegularExpression(pattern: #"(?:([0-9]+):)?([0-9]{1,2}):([0-9]{2})[.,]([0-9]{1,3})"#)
    /// "3:16", or "3:16.2" for a verse's second line. A bare number is only a count.
    private static let verse = try! NSRegularExpression(pattern: #"^[0-9]+:([0-9]{1,3})(?:\.[0-9]+)?\z"#)
    private static let tag = try! NSRegularExpression(pattern: "<[^>]*>")
    private static let entity = try! NSRegularExpression(pattern: "&(amp|lt|gt|nbsp|quot|#39);")
    private static let entities = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&nbsp;": " ", "&quot;": "\"", "&#39;": "'"]
    private static let blank = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}"))

    private static func groups(_ p: NSRegularExpression, _ s: String) -> [String?]? {
        let ns = s as NSString
        return p.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? nil : ns.substring(with: m.range(at: $0)) }
        }
    }

    private static func seconds(_ s: String) -> Double? {
        guard let g = groups(time, s) else { return nil }
        let part = g[4]!.padding(toLength: 3, withPad: "0", startingAt: 0)
        return Double(g[1] ?? "0")! * 3600 + Double(g[2]!)! * 60 + Double(g[3]!)! + Double(part)! / 1000
    }

    /// The text without its tags, with each run of spaces made one.
    private static func clean(_ s: String) -> String {
        var t = tag.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "")
        // Last to first, and once: "&amp;lt;" is "&lt;", not "<".
        for m in entity.matches(in: t, range: NSRange(location: 0, length: (t as NSString).length)).reversed() {
            t = (t as NSString).replacingCharacters(in: m.range, with: entities[(t as NSString).substring(with: m.range)]!)
        }
        return t.components(separatedBy: blank).filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func lines(_ text: String) -> [CaptionLine] {
        // Swift counts a Windows line end as one character: make every end the same first.
        let rows = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var out: [CaptionLine] = []
        var i = 0
        while i < rows.count {
            defer { i += 1 }
            guard let arrow = rows[i].range(of: "-->") else { continue }
            let from = seconds(String(rows[i][..<arrow.lowerBound])), to = seconds(String(rows[i][arrow.upperBound...]))
            let named = i > 0 ? groups(verse, rows[i - 1].trimmingCharacters(in: blank)) : nil
            var said: [String] = []
            while i + 1 < rows.count, !rows[i + 1].trimmingCharacters(in: blank).isEmpty {
                i += 1
                said.append(rows[i])
            }
            let words = clean(said.joined(separator: " "))
            if let from, let to, to >= from, !words.isEmpty { out.append(CaptionLine(from: from, to: to, text: words, verse: named?[1].flatMap { Int($0) })) }
        }
        return out.enumerated().sorted { ($0.element.from, $0.offset) < ($1.element.from, $1.offset) }.map(\.element)
    }

    /// A caption file's text. Most are UTF-8; some editors save UTF-16 or an old Windows form.
    static func read(_ data: Data) -> [CaptionLine] {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { return lines(String(data: data, encoding: .utf16) ?? "") }
        return lines(String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? String(decoding: data, as: UTF8.self))
    }

    /// The line being said at `t`: the last one that has begun, or -1.
    static func line(in lines: [CaptionLine], at t: Double) -> Int {
        var lo = 0, hi = lines.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if lines[mid].from <= t + 0.15 { lo = mid + 1 } else { hi = mid }
        }
        return lo - 1
    }

    /// The verse of that line. A heading, which has none, keeps the verse before it.
    static func verse(in lines: [CaptionLine], line: Int) -> Int? {
        guard lines.indices.contains(line) else { return nil }
        return lines[...line].last { ($0.verse ?? 0) > 0 }?.verse
    }
}
