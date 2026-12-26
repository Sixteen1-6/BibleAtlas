// Ask the Bible's meaning matcher: which prepared question someone most likely
// means, though they share no word with it. "car got repossessed this morning"
// means "I'm drowning in debt". A port of web/src/ui/ask/meaning.ts and
// pieces.ts, tested against them.
//
// The weights are learned when the site is built, from thousands of examples of
// how people say each question, and the examples closest to what was typed have
// an equal say. The texts a small word-meaning model finds closest in meaning
// have as much say as those two together.

import Foundation

/// What was learned (ask/meaning.json).
final class AskMeaning: Sendable {
    /// How the closest examples count: how many, how much closeness counts (a
    /// power), and their share beside the weights.
    private static let near = 20, nearPower = 4.0, nearShare = 0.5

    /// The trainer's key: the model that was made with these weights carries the same one.
    let key: String
    /// The fingerprint of the question ids the weights were learned for.
    let ids: String
    private let scale: Double
    /// For each word, its run of (question, weight) in `weights`.
    private let runs: [String: Range<Int>]
    private let weights: [(question: UInt16, weight: Int32)]
    /// Each example's question.
    private let of: [UInt16]
    private let idf: [String: Double]
    /// For each word, the examples that hold it, and its weight in each.
    private let holding: [String: Range<Int>]
    private let held: [(text: Int32, weight: Double)]

    /// The file is four megabytes of numbers, so it is read as it stands rather than through a decoder.
    init(_ json: Data) throws {
        var r = Reader(json)
        var key = "", ids = "", scale = 1.0
        var runs: [String: Range<Int>] = [:], weights: [(UInt16, Int32)] = []
        var words: [String] = [], of: [UInt16] = []
        /// Every example's words, one after another, and where each example ends.
        var said: [Int32] = [], ends: [Int] = []
        weights.reserveCapacity(400_000)
        try r.object { name, r in
            switch name {
            case "key": key = try r.string()
            case "ids": ids = try r.string()
            case "scale": scale = Double(try r.number())
            case "w":
                try r.object { term, r in
                    let from = weights.count
                    try r.array { r in
                        let q = try r.number()
                        try r.expect(",")
                        weights.append((UInt16(q), Int32(try r.number())))
                    }
                    runs[term] = from..<weights.count
                }
            case "texts":
                try r.object { name, r in
                    var c = 0
                    try r.array { r in
                        if name == "terms" { words.append(try r.string()); return }
                        // "a 1f 3|0 2": the examples of one question, each its words' places in base 36.
                        var n: Int32 = 0, any = false
                        try r.bytes { b in
                            switch b {
                            case 48...57: n = n * 36 + Int32(b - 48); any = true
                            case 97...122: n = n * 36 + Int32(b - 87); any = true
                            default:
                                said.append(n)
                                n = 0
                                if b == UInt8(ascii: "|") { ends.append(said.count); of.append(UInt16(c)) }
                            }
                        }
                        if any { said.append(n); ends.append(said.count); of.append(UInt16(c)) }
                        c += 1
                    }
                }
            default: try r.skip()
            }
        }
        guard !key.isEmpty, !words.isEmpty, said.allSatisfy({ $0 < Int32(words.count) }) else { throw AtlasError("ask/meaning.json is not a file this app reads") }

        // A rarer word weighs more, and each example's weights have length 1.
        var uses = [Int](repeating: 0, count: words.count)
        for w in said { uses[Int(w)] += 1 }
        let rare = uses.map { $0 == 0 ? 0 : log(1 + Double(ends.count) / Double($0)) }
        var starts = [0]
        for u in uses { starts.append(starts.last! + u) }
        var next = starts, held = [(text: Int32, weight: Double)](repeating: (0, 0), count: said.count), from = 0
        for (i, end) in ends.enumerated() {
            let length = Self.hypot(said[from..<end].lazy.map { rare[Int($0)] })
            for w in said[from..<end] {
                held[next[Int(w)]] = (Int32(i), rare[Int(w)] / (length == 0 ? 1 : length))
                next[Int(w)] += 1
            }
            from = end
        }
        self.key = key
        self.ids = ids
        self.scale = scale
        self.runs = runs
        self.weights = weights
        self.of = of
        self.held = held
        idf = Dictionary(uniqueKeysWithValues: words.indices.filter { uses[$0] > 0 }.map { (words[$0], rare[$0]) })
        holding = Dictionary(uniqueKeysWithValues: words.indices.filter { uses[$0] > 0 }.map { (words[$0], starts[$0]..<starts[$0 + 1]) })
    }

    /// As the browser adds up Math.hypot, so that two examples as near as each other stay so.
    private static func hypot(_ xs: some Sequence<Double>) -> Double {
        var top = 0.0
        for x in xs { top = max(top, abs(x)) }
        if top == 0 { return 0 }
        var sum = 0.0, over = 0.0
        for x in xs {
            let n = abs(x) / top, y = n * n - over, next = sum + y
            over = (next - sum) - y
            sum = next
        }
        return sum.squareRoot() * top
    }

    /// FNV-1a over the ids, one per line, as the build writes it.
    static func fingerprint(_ ids: [String]) -> String {
        var h: UInt32 = 0x811C_9DC5
        for c in ids.joined(separator: "\n").unicodeScalars { h = (h ^ c.value) &* 0x0100_0193 }
        return String(h, radix: 16)
    }

    /// How much each question's closest examples resemble `words`, summing to 1; all 0 when none shares a word.
    private func closest(_ words: [String], _ n: Int) -> [Double] {
        var z = [Double](repeating: 0, count: n)
        // A word no example holds is as rare as can be.
        let q = words.map { idf[$0] ?? log(1 + 2 * Double(of.count)) }
        let length = Self.hypot(q)
        var like = [Double](repeating: 0, count: of.count), met: [Int32] = []
        for (t, w) in zip(words, q) {
            let w = w / (length == 0 ? 1 : length)
            for k in holding[t] ?? 0..<0 {
                let i = Int(held[k].text)
                if like[i] == 0 { met.append(held[k].text) }
                like[i] += w * held[k].weight
            }
        }
        var sum = 0.0
        for (i, s) in AskTop.of(met.lazy.map { (Int($0), like[Int($0)]) }, Self.near) {
            let v = pow(s, Self.nearPower)
            z[Int(of[i])] += v
            sum += v
        }
        if sum > 0 { for k in 0..<n { z[k] /= sum } }
        return z
    }

    /// How likely each of `n` questions is what `text` means, and whether the model
    /// had its say; nil when none of its words is known.
    func weigh(_ text: String, _ n: Int, model: AskModel?) -> (likely: [Double], byModel: Bool)? {
        var z = [Double](repeating: 0, count: n)
        let words = AskWords.terms(text)
        var known = false
        for t in words {
            guard let run = runs[t] else { continue }
            known = true
            for k in run { z[Int(weights[k].question)] += Double(weights[k].weight) / scale }
        }
        guard known, let most = z.max() else { return nil }
        var sum = 0.0
        for k in 0..<n {
            z[k] = exp(z[k] - most)
            sum += z[k]
        }
        let c = closest(words, n)
        for k in 0..<n { z[k] = (1 - Self.nearShare) * (z[k] / sum) + Self.nearShare * c[k] }
        guard let meant = model?.closest(text, n) else { return (z, false) }
        for k in 0..<n { z[k] = (1 - AskModel.share) * z[k] + AskModel.share * meant[k] }
        return (z, true)
    }

    /// Just enough of a reader for this one file: no space between its marks and no escapes but in words.
    private struct Reader {
        let data: [UInt8]
        var at = 0
        init(_ d: Data) { data = [UInt8](d) }

        var next: UInt8 { at < data.count ? data[at] : 0 }

        mutating func expect(_ c: Unicode.Scalar) throws {
            guard next == UInt8(ascii: c) else { throw AtlasError("ask/meaning.json is not as expected at \(at)") }
            at += 1
        }

        mutating func string() throws -> String {
            var out: [UInt8] = []
            try bytes { out.append($0) }
            return String(decoding: out, as: UTF8.self)
        }

        mutating func bytes(_ each: (UInt8) -> Void) throws {
            try expect("\"")
            while next != UInt8(ascii: "\"") {
                guard at < data.count, next != UInt8(ascii: "\\") else { throw AtlasError("ask/meaning.json is not as expected at \(at)") }
                each(data[at])
                at += 1
            }
            at += 1
        }

        mutating func number() throws -> Int {
            let from = at, minus = next == UInt8(ascii: "-")
            if minus { at += 1 }
            var n = 0
            while next >= 48, next <= 57 { n = n * 10 + Int(next - 48); at += 1 }
            guard at > from + (minus ? 1 : 0) else { throw AtlasError("ask/meaning.json is not as expected at \(at)") }
            return minus ? -n : n
        }

        mutating func object(_ each: (String, inout Reader) throws -> Void) throws {
            try expect("{")
            while next != UInt8(ascii: "}") {
                let name = try string()
                try expect(":")
                try each(name, &self)
                if next == UInt8(ascii: ",") { at += 1 }
            }
            at += 1
        }

        mutating func array(_ each: (inout Reader) throws -> Void) throws {
            try expect("[")
            while next != UInt8(ascii: "]") {
                try each(&self)
                if next == UInt8(ascii: ",") { at += 1 }
            }
            at += 1
        }

        mutating func skip() throws { if next == UInt8(ascii: "\"") { _ = try string() } else { _ = try number() } }
    }
}

/// The best few of a list. Of two as good, the one that came first, as a stable sort would have it.
enum AskTop {
    static func of(_ list: some Sequence<(Int, Double)>, _ k: Int) -> [(Int, Double)] {
        var best: [(Int, Double)] = []
        for x in list {
            if best.count == k, x.1 <= best[k - 1].1 { continue }
            if best.count == k { best.removeLast() }
            var i = best.count
            while i > 0, best[i - 1].1 < x.1 { i -= 1 }
            best.insert(x, at: i)
        }
        return best
    }
}

/// The word-meaning model (ask/model.bin): a direction for each of 29,528 word
/// pieces, and the examples as it reads them.
final class AskModel: Sendable {
    /// How many examples are compared in full (those whose codes are nearest), how
    /// many of the closest have a say, how much closeness counts, and their share.
    private static let compared = 1000, near = 20, power = 8.0
    static let share = 0.5

    let key: String, ids: String
    private let dims: Int, bits: Int, unknown: Int
    private let vocabulary: Lexicon
    private let scales: [Float]
    /// Each piece's direction in whole numbers, two to a byte: low half first, stored plus 8.
    private let table: [UInt8]
    private let mean: [Double], directions: [Double]
    /// Where each example's pieces start, and where the last one's end.
    private let starts: [Int32]
    private let pieces: [UInt16], codes: [UInt32], of: [UInt16]

    private struct Header: Decodable {
        let format: Int, key: String, ids: String, dims: Int, q: Int, bits: Int, unk: Int, vocab: Int, texts: Int, size: Int
        let sections: [String: [Int]]
    }

    init(_ file: Data) throws {
        func bad(_ why: String) -> AtlasError { AtlasError("ask/model.bin: \(why)") }
        guard file.count > 4 else { throw bad("too short") }
        let size = file.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))) }
        guard 4 + size <= file.count else { throw bad("cut short") }
        let h = try JSONDecoder().decode(Header.self, from: file.subdata(in: file.startIndex + 4..<file.startIndex + 4 + size))
        guard h.format == 2, h.size == file.count, h.q == 4, h.dims % 2 == 0, h.bits % 32 == 0 else { throw bad("not a file this app reads") }
        func part<T: BitwiseCopyable>(_ name: String, _ type: T.Type, _ count: Int? = nil) throws -> [T] {
            guard let s = h.sections[name], s.count == 2, count ?? s[1] == s[1], s[0] + s[1] * MemoryLayout<T>.stride <= file.count else { throw bad("\(name) is out of place") }
            return [T](unsafeUninitializedCapacity: s[1]) { out, n in
                file.withUnsafeBytes { UnsafeMutableRawBufferPointer(out).copyMemory(from: UnsafeRawBufferPointer(rebasing: $0[s[0]..<s[0] + s[1] * MemoryLayout<T>.stride])) }
                n = s[1]
            }
        }
        var words = Lexicon(capacity: h.vocab)
        try part("vocab", UInt8.self).split(separator: 10, omittingEmptySubsequences: false).forEach { $0.withUnsafeBufferPointer { _ = words.add($0) } }
        guard words.count == h.vocab else { throw bad("vocabulary length") }
        vocabulary = words
        scales = try part("scales", Float.self, h.vocab)
        table = try part("table", UInt8.self, h.vocab * h.dims / 2)
        mean = try part("mean", Float.self, h.dims).map(Double.init)
        directions = try part("proj", Float.self, h.bits * h.dims).map(Double.init)
        var starts: [Int32] = [0]
        starts.reserveCapacity(h.texts + 1)
        for n in try part("lengths", UInt8.self, h.texts) { starts.append(starts.last! + Int32(n)) }
        self.starts = starts
        pieces = try part("pieces", UInt16.self, Int(starts.last!))
        codes = try part("codes", UInt32.self, h.texts * h.bits / 32)
        var of: [UInt16] = []
        of.reserveCapacity(h.texts)
        for (c, n) in try part("counts", UInt16.self).enumerated() { of.append(contentsOf: repeatElement(UInt16(c), count: Int(n))) }
        guard of.count == h.texts, pieces.allSatisfy({ Int($0) < h.vocab }) else { throw bad("its examples do not fit together") }
        self.of = of
        (key, ids, dims, bits, unknown) = (h.key, h.ids, h.dims, h.bits, h.unk)
    }

    // MARK: Text as its pieces

    private static func isMark(_ c: Unicode.Scalar) -> Bool {
        if c.isASCII { return (33...47).contains(c.value) || (58...64).contains(c.value) || (91...96).contains(c.value) || (123...126).contains(c.value) }
        switch c.properties.generalCategory {
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation, .finalPunctuation, .otherPunctuation: return true
        default: return false
        }
    }

    private static func isChinese(_ c: Unicode.Scalar) -> Bool {
        switch c.value {
        case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0x20000...0x2A6DF, 0x2A700...0x2B73F, 0x2B740...0x2B81F, 0x2B920...0x2CEAF, 0xF900...0xFAFF, 0x2F800...0x2FA1F: true
        default: false
        }
    }

    /// The words the model's tokenizer makes of `text`: control characters dropped,
    /// accents stripped, lowercased, split at spaces and around every mark.
    static func words(_ text: String) -> [[Unicode.Scalar]] {
        var plain = String.UnicodeScalarView()
        for c in text.unicodeScalars {
            if c.isASCII, c.value >= 32, c.value != 127 { plain.append(c); continue }
            if c.value == 0 || c.value == 0xFFFD { continue }
            if c == "\t" || c == "\n" || c == "\r" { plain.append(" "); continue }
            switch c.properties.generalCategory {
            case .spaceSeparator, .lineSeparator, .paragraphSeparator: plain.append(" ")
            case .control, .format, .unassigned, .privateUse, .surrogate: continue
            default:
                if isChinese(c) { plain.append(contentsOf: [" ", c, " "]) } else { plain.append(c) }
            }
        }
        // Accents first, then each character lowercased on its own.
        var out: [[Unicode.Scalar]] = [], now: [Unicode.Scalar] = []
        func end() { if !now.isEmpty { out.append(now); now = [] } }
        for c in String(plain).decomposedStringWithCanonicalMapping.unicodeScalars {
            if c.isASCII {
                if c == " " { end() } else if isMark(c) { end(); out.append([c]) } else { now.append(c.value >= 65 && c.value <= 90 ? Unicode.Scalar(c.value | 32)! : c) }
                continue
            }
            if c.properties.generalCategory == .nonspacingMark { continue }
            for l in c.properties.lowercaseMapping.unicodeScalars { if isMark(l) { end(); out.append([l]) } else { now.append(l) } }
        }
        end()
        return out
    }

    /// The known pieces of `text`, longest first from the left ("repossessed" is rep, ##oss, ##essed).
    private func pieces(_ text: String) -> [Int] {
        var out: [Int] = []
        for w in Self.words(text) where w.count <= 100 {
            var found: [Int] = [], bytes: [UInt8] = [35, 35], ends = [2]
            for c in w { bytes.append(contentsOf: UTF8.encode(c)!); ends.append(bytes.count) }
            var start = 0
            while start < w.count {
                var end = w.count, id: Int?
                while start < end {
                    // What goes on a word starts with ##.
                    if start > 0 { bytes[ends[start] - 1] = 35; bytes[ends[start] - 2] = 35 }
                    id = bytes[(start > 0 ? ends[start] - 2 : 2)..<ends[end]].withUnsafeBufferPointer { vocabulary.find($0) }
                    if id != nil { break }
                    end -= 1
                }
                guard let id else { found = [unknown]; break }
                found.append(id)
                start = end
            }
            out += found.filter { $0 != unknown }
        }
        return out
    }

    // MARK: Directions

    /// Adds the pieces' directions into `out` and gives it length 1; false for no pieces.
    private func embed(_ ids: some Sequence<Int>, _ out: UnsafeMutablePointer<Double>) -> Bool {
        let half = dims / 2
        for d in 0..<dims { out[d] = 0 }
        table.withUnsafeBufferPointer { table in
            withUnsafeTemporaryAllocation(of: Double.self, capacity: 16) { times in
                for r in ids {
                    let s = Double(scales[r])
                    for k in 0..<16 { times[k] = Double(k - 8) * s }
                    let row = table.baseAddress! + r * half
                    for d in 0..<half {
                        out[2 * d] += times[Int(row[d] & 15)]
                        out[2 * d + 1] += times[Int(row[d] >> 4)]
                    }
                }
            }
        }
        var n = 0.0
        for d in 0..<dims { n += out[d] * out[d] }
        if n == 0 { return false }
        n = 1 / n.squareRoot()
        for d in 0..<dims { out[d] *= n }
        return true
    }

    /// The direction of `text` as the model reads it, with length 1.
    func direction(_ text: String) -> [Double]? {
        var out = [Double](repeating: 0, count: dims)
        let ids = pieces(text)
        return out.withUnsafeMutableBufferPointer { embed(ids, $0.baseAddress!) } ? out : nil
    }

    /// The examples that mean most nearly what `vec` does, closest first: of those whose
    /// codes share most bits with its code, those whose own directions are closest.
    private func nearest(_ vec: [Double]) -> [(Int, Double)] {
        let wide = bits / 32, n = starts.count - 1
        var code = [UInt32](repeating: 0, count: wide)
        for b in 0..<bits {
            var s = 0.0
            for d in 0..<dims { s += directions[b * dims + d] * (vec[d] - mean[d]) }
            if s > 0 { code[b / 32] |= 1 << UInt32(b % 32) }
        }
        var far = [UInt16](repeating: 0, count: n), count = [Int](repeating: 0, count: bits + 1)
        codes.withUnsafeBufferPointer { codes in
            for t in 0..<n {
                var h = 0
                for w in 0..<wide { h += (code[w] ^ codes[t * wide + w]).nonzeroBitCount }
                far[t] = UInt16(h)
                count[h] += 1
            }
        }
        // Every example at least as near as `cut` bits, the smallest cut that takes enough of them.
        var cut = 0, nearer = count[0]
        while cut < bits, nearer < Self.compared {
            cut += 1
            nearer += count[cut]
        }
        return withUnsafeTemporaryAllocation(of: Double.self, capacity: dims) { e in
            AskTop.of((0..<n).lazy.filter { far[$0] <= cut }.compactMap { t -> (Int, Double)? in
                guard self.embed((Int(self.starts[t])..<Int(self.starts[t + 1])).lazy.map { Int(self.pieces[$0]) }, e.baseAddress!) else { return nil }
                var s = 0.0
                for d in 0..<self.dims { s += vec[d] * e[d] }
                return (t, s)
            }, Self.near)
        }
    }

    /// How much each question's examples closest to `text` resemble it, summing to 1; nil when the model knows none of its pieces.
    fileprivate func closest(_ text: String, _ n: Int) -> [Double]? {
        guard let vec = direction(text) else { return nil }
        var z = [Double](repeating: 0, count: n), sum = 0.0
        for (t, s) in nearest(vec) {
            let v = pow(max(0, s), Self.power)
            z[Int(of[t])] += v
            sum += v
        }
        if sum == 0 { return nil }
        for k in 0..<n { z[k] /= sum }
        return z
    }
}
