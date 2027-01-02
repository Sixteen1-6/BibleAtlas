// A verse cut into phrases short enough to hear once and say back. They end where the
// verse breathes: at its marks and its lines, and a long one before a joining word.

import Foundation

struct Phrase: Equatable, Sendable {
    /// Its words, by their numbers in the verse (ByHeart).
    let words: Range<Int>
    /// How it is read out.
    let spoken: String
}

extension ByHeart {
    /// The words themselves, in order.
    var said: [String] { lines.flatMap(\.pieces).filter { $0.word != nil }.map(\.text) }

    /// Words of the verse as they are read out: `LORD` is a word, not four letters.
    func spoken(_ range: Range<Int>) -> String {
        var out = ""
        for line in lines where !line.isTitle {
            var at = -1, text = ""
            for p in line.pieces {
                at = p.word ?? at
                if range.contains(at) { text += p.text }
            }
            if !text.isEmpty { out += (out.isEmpty || out.last == " " ? "" : " ") + text }
        }
        return out.replacing(/[A-Z]{2,}/) { $0.output.prefix(1) + $0.output.dropFirst().lowercased() }.trimmingCharacters(in: .whitespaces)
    }

    static let longest = 9
    /// A new thought begins with the first of these, and only a part of one with the others.
    private static let thoughts: Set<String> = ["and", "but", "that", "who", "whom", "which", "for", "as", "so", "when", "because", "if", "than", "or", "nor", "before", "after", "until", "where", "while"]
    private static let joining = thoughts.union(["from", "with", "in", "into", "to", "of", "on", "by", "through"])

    var phrases: [Phrase] {
        // How firmly the verse pauses after each word: 2 at a stop or a line's end, 1 at a comma, 3 where the next verse begins.
        var rests: [Int] = []
        for line in lines where !line.isTitle {
            for p in line.pieces {
                if p.word != nil { rests.append(0) } else if let i = rests.indices.last {
                    rests[i] = max(rests[i], p.text.contains(where: { ".;:?!—".contains($0) }) ? 2 : p.text.contains(",") ? 1 : 0)
                }
            }
            if let i = rests.indices.last { rests[i] = 2 }
        }
        guard !rests.isEmpty else { return [] }
        for p in parts where !p.words.isEmpty { rests[p.words.upperBound - 1] = 3 }
        var cuts: [Range<Int>] = [], from = 0
        for i in rests.indices where rests[i] > 0 || i == rests.count - 1 {
            let next = from..<(i + 1)
            // A word or two alone are said with their neighbors, and so are short phrases a comma apart.
            if let last = cuts.last, rests[last.upperBound - 1] < 3, last.count + next.count <= Self.longest, min(last.count, next.count) < 3 || (rests[last.upperBound - 1] < 2 && last.count + next.count <= 6) {
                cuts[cuts.count - 1] = last.lowerBound..<next.upperBound
            } else {
                cuts.append(next)
            }
            from = i + 1
        }
        let words = said
        func split(_ r: Range<Int>) -> [Range<Int>] {
            guard r.count > Self.longest else { return [r] }
            let middle = Double(r.lowerBound + r.upperBound) / 2
            let places = (r.lowerBound + 3)...(r.upperBound - 3)
            let good = places.filter { Self.joining.contains(words[$0].lowercased()) && !Self.joining.contains(words[$0 - 1].lowercased()) }
            func cost(_ i: Int) -> Double { abs(Double(i) - middle) + (Self.thoughts.contains(words[i].lowercased()) ? 0 : 1.5) }
            let at = (good.isEmpty ? Array(places) : good).min { cost($0) < cost($1) }!
            return split(r.lowerBound..<at) + split(at..<r.upperBound)
        }
        return cuts.flatMap(split).map { Phrase(words: $0, spoken: spoken($0)) }
    }
}
